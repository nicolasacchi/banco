// cartesian (A7): a coordinate plane with a window, a grid, lines (y = mx + q, x = k, ax + by = c with
// rational coefficients), points and segments. A point that names lines in `on_lines` lies exactly on each
// of them (checked with exact rationals). Tick labels thin out; point and line labels go next to their mark.
// `functions` (D-414): y = ax^2 + bx + c between x bounds (a parabola, a line), drawn smooth, with points on it whose x is written and whose y is computed exactly.
import * as N from "lesson/num"
import { effectiveState, finish, label, listIt, labelNear, plain, roleInfo, shape, stateCount } from "lesson/diagrams/common"
import { run } from "lesson/diagrams/run"

export const states = stateCount

// a label of at most 6 words, a $...$ counting as one (Lessons::Diagrams.label_words)
const labelWords = (text) => String(text).replace(/\$[^$]*\$/g, "M").split(/\s+/).filter(Boolean).length

// "y = 2x + 1", "x + y = 7", "x = 3", "1/2x - 1,5" (y = is implied) -> { a, b, c } meaning a x + b y = c, or null.
export function parseLine(eq) {
  const text = String(eq).replace(/\s+/g, "").replace(/−/g, "-")
  const [lhs, rhs] = text.includes("=") ? text.split("=") : ["y", text]
  const side = (s) => {
    if (s === undefined || s === "") return null
    const terms = s.match(/[+-]?[^+-]+/g)
    if (!terms || terms.join("") !== s) return null
    const acc = { x: N.int(0), y: N.int(0), c: N.int(0) }
    for (const t of terms) {
      const m = t.match(/^([+-]?)(\d+(?:,\d+)?(?:\/\d+)?)?(x|y)?$/)
      if (!m || (m[2] === undefined && m[3] === undefined)) return null
      const coef = m[2] === undefined ? N.int(1) : N.parse(m[2])
      if (!coef) return null
      const signed = m[1] === "-" ? N.neg(coef) : coef
      const key = m[3] ?? "c"
      acc[key] = N.add(acc[key], signed)
    }
    return acc
  }
  const L = side(lhs)
  const R = side(rhs)
  if (!L || !R) return null
  const a = N.sub(L.x, R.x)
  const b = N.sub(L.y, R.y)
  const c = N.sub(R.c, L.c)
  if (N.isZero(a) && N.isZero(b)) return null
  return { a, b, c }
}

// "y = x^2 - 4x + 3", "-1/2x^2 + 2", "2x - 1", "x^2" (the "y =" may be left out) -> { a, b, c } exact numbers (degree 2 at most), or null.
export function parsePoly(eq) {
  const text = String(eq).replace(/\s+/g, "").replace(/\u2212/g, "-")
  const parts = text.split("=")
  if (parts.length > 2) return null
  const expr = parts.length === 1 ? parts[0] : parts[0] === "y" ? parts[1] : null
  if (!expr) return null
  const terms = expr.match(/[+-]?[^+-]+/g)
  if (!terms || terms.join("") !== expr) return null
  const sums = [N.int(0), N.int(0), N.int(0)] // x^2, x, 1
  for (const t of terms) {
    const m = t.match(/^([+-]?)(\d+(?:,\d+)?(?:\/\d+)?)?(x(?:\^2|\u00b2)?)?$/)
    if (!m || (m[2] === undefined && m[3] === undefined)) return null
    const coef = m[2] === undefined ? N.int(1) : N.parse(m[2])
    if (!coef) return null
    const signed = m[1] === "-" ? N.neg(coef) : coef
    const degree = m[3] === undefined ? 2 : m[3].length > 1 ? 0 : 1
    sums[degree] = N.add(sums[degree], signed)
  }
  return { a: sums[0], b: sums[1], c: sums[2] }
}
// The equation of a function as it is said: "y uguale x al quadrato meno 4 x più 3".
function sayPoly(p) {
  const terms = [[p.a, "x al quadrato"], [p.b, "x"], [p.c, ""]].filter(([coef]) => !N.isZero(coef))
  if (terms.length === 0) return "y uguale 0"
  const text = terms.map(([coef, unit], k) => {
    const negative = N.compare(coef, N.int(0)) < 0
    const size = negative ? N.neg(coef) : coef
    const body = unit === "" ? N.format(size) : N.eq(size, N.int(1)) ? unit : `${N.format(size)} ${unit}`
    return k === 0 ? `${negative ? "meno " : ""}${body}` : `${negative ? "meno" : "più"} ${body}`
  })
  return `y uguale ${text.join(" ")}`
}
const polyAt = (p, x) => N.add(N.add(N.mul(p.a, N.mul(x, x)), N.mul(p.b, x)), p.c)

const onLine = (line, x, y) => N.eq(N.add(N.mul(line.a, x), N.mul(line.b, y)), line.c)

export function semantic(data) {
  const check = (src, base) => {
    const ids = new Set()
    const lines = new Map()
    for (let i = 0; i < (src.lines ?? []).length; i++) {
      const l = src.lines[i]
      if (ids.has(l.id)) return { path: `${base}/lines/${i}/id`, message: "line ids are unique" }
      ids.add(l.id)
      const parsed = parseLine(l.eq)
      if (!parsed) return { path: `${base}/lines/${i}/eq`, message: "eq is y = mx + q, x = k or ax + by = c" }
      lines.set(l.id, parsed)
    }
    const [xlo, xhi] = [N.parse(data.x[0]), N.parse(data.x[1])]
    const [ylo, yhi] = [N.parse(data.y[0]), N.parse(data.y[1])]
    for (let i = 0; i < (src.points ?? []).length; i++) {
      const p = src.points[i]
      const px = N.parse(p.x)
      const py = N.parse(p.y)
      if (N.compare(px, xlo) < 0 || N.compare(px, xhi) > 0 || N.compare(py, ylo) < 0 || N.compare(py, yhi) > 0) return { path: `${base}/points/${i}`, message: "a point lies outside the window" }
      for (const id of p.on_lines ?? []) {
        const line = lines.get(id)
        if (!line || !onLine(line, px, py)) return { path: `${base}/points/${i}/on_lines`, message: "a point lies on each line it names" }
      }
    }
    for (let i = 0; i < (src.segments ?? []).length; i++) {
      for (const end of [src.segments[i].from, src.segments[i].to]) {
        const ex = N.parse(end[0])
        const ey = N.parse(end[1])
        if (N.compare(ex, xlo) < 0 || N.compare(ex, xhi) > 0 || N.compare(ey, ylo) < 0 || N.compare(ey, yhi) > 0) return { path: `${base}/segments/${i}`, message: "a segment lies outside the window" }
      }
    }
    const fnIds = new Set(lines.keys())
    for (let i = 0; i < (src.functions ?? []).length; i++) {
      const f = src.functions[i]
      const at = `${base}/functions/${i}`
      if (fnIds.has(f.id)) return { path: `${at}/id`, message: "line and function ids are unique" }
      fnIds.add(f.id)
      const p = parsePoly(f.eq)
      if (!p) return { path: `${at}/eq`, message: "eq is a polynomial of degree 2 at most with exact numbers, as y = x^2 - 4x + 3" }
      const lo = f.from === undefined ? xlo : N.parse(f.from)
      const hi = f.to === undefined ? xhi : N.parse(f.to)
      if (N.compare(lo, hi) >= 0) return { path: `${at}/to`, message: "from is smaller than to" }
      if (f.label_it !== undefined && labelWords(f.label_it) > 6) return { path: `${at}/label_it`, message: `a label has ${labelWords(f.label_it)} words (at most 6)` }
      for (let j = 0; j < (f.points ?? []).length; j++) {
        const q = f.points[j]
        const x = N.parse(q.x)
        const y = polyAt(p, x)
        if (N.compare(x, lo) < 0 || N.compare(x, hi) > 0) return { path: `${at}/points/${j}/x`, message: "the point lies outside the bounds of the function" }
        if (N.compare(x, xlo) < 0 || N.compare(x, xhi) > 0 || N.compare(y, ylo) < 0 || N.compare(y, yhi) > 0) return { path: `${at}/points/${j}`, message: "the point lies outside the window" }
        if (q.label_it !== undefined && labelWords(q.label_it) > 6) return { path: `${at}/points/${j}/label_it`, message: `a label has ${labelWords(q.label_it)} words (at most 6)` }
      }
    }
    return null
  }
  if (N.compare(N.parse(data.x[0]), N.parse(data.x[1])) >= 0) return { path: "/x", message: "the window runs from a smaller to a larger number" }
  if (N.compare(N.parse(data.y[0]), N.parse(data.y[1])) >= 0) return { path: "/y", message: "the window runs from a smaller to a larger number" }
  const bad = check(data, "")
  if (bad) return bad
  for (let j = 0; j < (data.states ?? []).length; j++) {
    const merged = effectiveState(data, j)
    const err = check(merged, `/states/${j}`)
    if (err) return err
  }
  return null
}

function niceStep(span, slots) {
  for (const s of [1, 2, 5, 10, 20, 50, 100]) if (span / s <= slots) return s
  return 100
}

// A role whose carrier is a tint (`highlight`) has a background colour but no mark colour. The palette still gives it
// `.st-`/`.mk-` classes (a pale marker stroke, bin/build-palette), but a pale stroke is weak on the plot, so here it is
// drawn as a marker pen: a wide tint band (`dg-halo`, `fl-ROLE`) under the mark, which keeps the ink colour.
const tinted = (ctx, role) => !!role && roleInfo(ctx.palette, ctx.subject, role)?.carrier === "tint"

function build(data, ctx) {
  const eff = effectiveState(data, ctx.state)
  const W = ctx.width
  const f = ctx.fontPx
  const xlo = N.toNumber(N.parse(data.x[0]))
  const xhi = N.toNumber(N.parse(data.x[1]))
  const ylo = N.toNumber(N.parse(data.y[0]))
  const yhi = N.toNumber(N.parse(data.y[1]))
  // margins for the tick labels
  const yTickText = (v) => N.format(N.parse(String(v)))
  const widest = Math.max(...[ylo, yhi].map((v) => ctx.measure(yTickText(Math.round(v)), f).w))
  // the names of the axes (D-412): the y name stands over the top left corner of the plot, the x name under the tick numbers at the right end of the axis
  const yName = data.y_label_it ? plain(data.y_label_it) : null
  const xName = data.x_label_it ? plain(data.x_label_it) : null
  const left = Math.ceil(widest) + 12
  const right = 12
  const top = 10 + (yName ? ctx.lineH + 4 : 0)
  const bottom = ctx.lineH + 10 + (xName ? ctx.lineH + 4 : 0)
  const pw = W - left - right
  const ph = Math.round(Math.max(160, Math.min(pw * ((yhi - ylo) / (xhi - xlo)), 340)))
  const X = (v) => left + ((v - xlo) / (xhi - xlo)) * pw
  const Y = (v) => top + ph - ((v - ylo) / (yhi - ylo)) * ph
  const num = (s) => N.toNumber(N.parse(s))

  shape(ctx, "rect", { x: left, y: top, w: pw, h: ph, r: 0, cls: "dg-plot" })
  if (yName) label(ctx, yName, 6, 8, { anchor: "start", maxW: W - 12, cls: "dg-axis-name" })
  if (xName) label(ctx, xName, left + pw, top + ph + ctx.lineH + 8, { anchor: "end", maxW: W - 12, cls: "dg-axis-name" })
  // a tick label at the edge of the frame is nudged inside it (its box ends at the frame edge, never straddles it), so the step is
  // the first nice one from the slots' count on whose nudged labels stand clear of each other
  const tickText = (v) => N.format(N.parse(String(Math.round(v))))
  const ticksOf = (lo, hi, step) => {
    const out = []
    for (let v = Math.ceil(lo / step) * step; v <= hi + 1e-9; v += step) out.push(v)
    return out
  }
  const xBox = (v) => {
    const w = Math.ceil(ctx.measure(tickText(v), f).w)
    return { a: Math.max(left, Math.min(Math.round(X(v) - w / 2), left + pw - w)), size: w }
  }
  const yBox = (v) => {
    const h = Math.ceil(ctx.measure(tickText(v), f).h)
    return { a: Math.max(top, Math.min(Math.round(Y(v) - h / 2), top + ph - h)), size: h }
  }
  const apart = (boxes, gap) => boxes.every((b, i) => i === 0 || b.a - (boxes[i - 1].a + boxes[i - 1].size) >= gap)
  const stepFor = (lo, hi, slots, boxOf, gap, ascending) => {
    const first = niceStep(hi - lo, slots)
    const steps = [1, 2, 5, 10, 20, 50, 100].filter((s) => s >= first)
    const fits = (s) => { const boxes = ticksOf(lo, hi, s).map(boxOf); return apart(ascending ? boxes : boxes.reverse(), gap) }
    return Math.max(1, steps.find(fits) ?? 100)
  }
  const xs = stepFor(xlo, xhi, Math.max(2, Math.floor(pw / (f * 2.4))), xBox, Math.round(f / 4), true)
  const ys = stepFor(ylo, yhi, Math.max(2, Math.floor(ph / (f * 1.9))), yBox, 2, false)
  for (const v of ticksOf(xlo, xhi, xs)) {
    if (data.grid && v > xlo && v < xhi) shape(ctx, "line", { x1: X(v), y1: top, x2: X(v), y2: top + ph, cls: "dg-grid" })
    const l = label(ctx, tickText(v), X(v), top + ph + 4, { cls: "dg-tick-label" })
    l.x = xBox(v).a
  }
  for (const v of ticksOf(ylo, yhi, ys)) {
    if (data.grid && v > ylo && v < yhi) shape(ctx, "line", { x1: left, y1: Y(v), x2: left + pw, y2: Y(v), cls: "dg-grid" })
    const l = label(ctx, tickText(v), left - 6, Y(v), { anchor: "end", valign: "middle", cls: "dg-tick-label" })
    l.y = yBox(v).a
  }
  // what a label must not sit on: the axes, the lines and the segments
  const drawn = []
  if (xlo <= 0 && xhi >= 0) {
    shape(ctx, "line", { x1: X(0), y1: top, x2: X(0), y2: top + ph, cls: "dg-axis" })
    drawn.push({ x1: X(0), y1: top, x2: X(0), y2: top + ph })
  }
  if (ylo <= 0 && yhi >= 0) {
    shape(ctx, "line", { x1: left, y1: Y(0), x2: left + pw, y2: Y(0), cls: "dg-axis" })
    drawn.push({ x1: left, y1: Y(0), x2: left + pw, y2: Y(0) })
  }

  // lines clipped to the window
  const box = { x0: left + 2, y0: top + 2, x1: left + pw - 2, y1: top + ph - 2 }
  const ends = []
  for (const l of eff.lines ?? []) {
    const { a, b, c } = parseLine(l.eq)
    const fa = N.toNumber(a)
    const fb = N.toNumber(b)
    const fc = N.toNumber(c)
    let p1
    let p2
    if (fb === 0) {
      const x = fc / fa
      p1 = [x, ylo]
      p2 = [x, yhi]
    } else {
      const yAt = (x) => (fc - fa * x) / fb
      const pts = []
      for (const x of [xlo, xhi]) {
        const y = yAt(x)
        if (y >= ylo - 1e-9 && y <= yhi + 1e-9) pts.push([x, y])
      }
      if (fa !== 0) {
        for (const y of [ylo, yhi]) {
          const x = (fc - fb * y) / fa
          if (x > xlo + 1e-9 && x < xhi - 1e-9) pts.push([x, y])
        }
      }
      if (pts.length < 2) continue
      pts.sort((u, v) => u[0] - v[0])
      ;[p1, p2] = [pts[0], pts[pts.length - 1]]
    }
    const role = l.role ?? "muted"
    const band = tinted(ctx, role)
    if (band) shape(ctx, "line", { x1: X(p1[0]), y1: Y(p1[1]), x2: X(p2[0]), y2: Y(p2[1]), cls: "dg-halo" })
    shape(ctx, "line", { x1: X(p1[0]), y1: Y(p1[1]), x2: X(p2[0]), y2: Y(p2[1]), cls: `dg-line ${band ? "dg-ink" : `st-${role}`}` })
    drawn.push({ x1: X(p1[0]), y1: Y(p1[1]), x2: X(p2[0]), y2: Y(p2[1]) })
    ends.push({ l, at: [X(p2[0]), Y(p2[1])], role })
  }
  const segment = (s, cls) => shape(ctx, "line", { x1: X(num(s.from[0])), y1: Y(num(s.from[1])), x2: X(num(s.to[0])), y2: Y(num(s.to[1])), cls })
  for (const s of eff.segments ?? []) if (tinted(ctx, s.role)) segment(s, "dg-halo")
  for (const s of eff.segments ?? []) {
    segment(s, `dg-segment ${tinted(ctx, s.role) ? "dg-ink" : `st-${s.role ?? "muted"}`}`)
    drawn.push({ x1: X(num(s.from[0])), y1: Y(num(s.from[1])), x2: X(num(s.to[0])), y2: Y(num(s.to[1])) })
  }
  // functions (D-414): sampled finely, cut where the curve leaves the window (the cut is found by bisection), drawn as one smooth path
  const curveEnds = []
  const curvePoints = []
  for (const f of eff.functions ?? []) {
    const p = parsePoly(f.eq)
    const [fa, fb, fc] = [N.toNumber(p.a), N.toNumber(p.b), N.toNumber(p.c)]
    const at = (x) => (fa * x + fb) * x + fc
    const lo = Math.max(f.from === undefined ? xlo : num(f.from), xlo)
    const hi = Math.min(f.to === undefined ? xhi : num(f.to), xhi)
    const inside = (x) => at(x) >= ylo - 1e-9 && at(x) <= yhi + 1e-9
    const cut = (a, b) => { // a is inside, b is outside: the last x inside
      let [u, v] = [a, b]
      for (let i = 0; i < 40; i++) {
        const m = (u + v) / 2
        if (inside(m)) u = m
        else v = m
      }
      return u
    }
    const steps = Math.max(80, Math.round(pw / 2.5))
    const runs = []
    let current = null
    let prev = null
    for (let k = 0; k <= steps; k++) {
      const x = lo + ((hi - lo) * k) / steps
      if (inside(x)) {
        if (!current) {
          current = []
          runs.push(current)
          if (prev !== null) current.push(cut(x, prev))
        }
        current.push(x)
      } else if (current) {
        current.push(cut(prev, x))
        current = null
      }
      prev = x
    }
    const role = f.role ?? "muted"
    const band = tinted(ctx, role)
    const d = runs.map((run) => run.map((x, k) => `${k === 0 ? "M" : "L"} ${Math.round(X(x) * 10) / 10} ${Math.round(Y(at(x)) * 10) / 10}`).join(" ")).join(" ")
    if (runs.length === 0) continue
    if (band) shape(ctx, "path", { d, cls: "dg-halo dg-curve-halo" })
    shape(ctx, "path", { d, cls: `dg-curve ${band ? "dg-ink" : `st-${role}`}${f.dashed ? " dg-dashed" : ""}` })
    for (const run of runs) for (let k = 1; k < run.length; k += 2) drawn.push({ x1: X(run[k - 1]), y1: Y(at(run[k - 1])), x2: X(run[k]), y2: Y(at(run[k])) })
    const last = runs[runs.length - 1]
    curveEnds.push({ f, at: [X(last[last.length - 1]), Y(at(last[last.length - 1]))], role })
    for (const q of f.points ?? []) curvePoints.push({ q, role: q.role ?? role, x: num(q.x), y: N.toNumber(polyAt(p, N.parse(q.x))) })
  }
  for (const c of curvePoints) {
    const band = tinted(ctx, c.role)
    if (band) shape(ctx, "circle", { cx: X(c.x), cy: Y(c.y), r: 13, cls: `fl-${c.role} dg-halo-dot` })
    shape(ctx, "circle", { cx: X(c.x), cy: Y(c.y), r: 7, cls: `${band ? "dg-ink" : `mk-${c.role}`} dg-point` })
  }
  for (const p of eff.points ?? []) {
    const band = tinted(ctx, p.role)
    if (band) shape(ctx, "circle", { cx: X(num(p.x)), cy: Y(num(p.y)), r: 13, cls: `fl-${p.role} dg-halo-dot` })
    shape(ctx, "circle", { cx: X(num(p.x)), cy: Y(num(p.y)), r: 7, cls: `${band ? "dg-ink" : `mk-${p.role ?? "muted"}`} dg-point` })
  }
  // labels next to their marks (inside the plot, not over another label)
  for (const p of eff.points ?? []) {
    if (!p.label_it) continue
    const placed = labelNear(ctx, p.label_it, X(num(p.x)), Y(num(p.y)), 10, box, { cls: `dg-note role-${p.role ?? "muted"}`, role: p.role, avoid: drawn })
    if (!placed) return { error: { path: "/points", message: "no room for the label of a point", code: "E-DIAGRAM-LAYOUT" } }
  }
  for (const c of curvePoints) {
    if (!c.q.label_it) continue
    const placed = labelNear(ctx, c.q.label_it, X(c.x), Y(c.y), 10, box, { cls: `dg-note role-${c.role}`, role: c.role, avoid: drawn })
    if (!placed) return { error: { path: "/functions", message: "no room for the label of a point of a function", code: "E-DIAGRAM-LAYOUT" } }
  }
  for (const e of curveEnds) {
    if (!e.f.label_it) continue
    const placed = labelNear(ctx, e.f.label_it, e.at[0], e.at[1], 6, box, { cls: `dg-note role-${e.role}`, role: e.role, avoid: drawn })
    if (!placed) return { error: { path: "/functions", message: "no room for the label of a function", code: "E-DIAGRAM-LAYOUT" } }
  }
  for (const e of ends) {
    if (!e.l.label_it) continue
    const placed = labelNear(ctx, e.l.label_it, e.at[0], e.at[1], 6, box, { cls: `dg-note role-${e.role}`, role: e.role, avoid: drawn })
    if (!placed) return { error: { path: "/lines", message: "no room for the label of a line", code: "E-DIAGRAM-LAYOUT" } }
  }
  return finish(ctx, top + ph + bottom, { states: stateCount(data), state: ctx.state, op: eff.op_it ?? null })
}

export function describe(data) {
  const n = stateCount(data)
  const out = []
  for (let i = 0; i < n; i++) {
    const e = effectiveState(data, i)
    const names = [data.x_label_it ? ` (${plain(data.x_label_it)})` : "", data.y_label_it ? ` (${plain(data.y_label_it)})` : ""]
    const bits = [`Un piano cartesiano: la x${names[0]} va da ${N.format(N.parse(data.x[0]))} a ${N.format(N.parse(data.x[1]))}, la y${names[1]} da ${N.format(N.parse(data.y[0]))} a ${N.format(N.parse(data.y[1]))}.`]
    for (const l of e.lines ?? []) bits.push(`C'è la retta ${plain(l.label_it ?? l.eq)}.`)
    for (const f of e.functions ?? []) {
      const poly = parsePoly(f.eq)
      const named = f.label_it && !/[=^]/.test(f.label_it) ? ` ${plain(f.label_it)}, ` : " "
      bits.push(`C'è la curva${named}di equazione ${sayPoly(poly)}, tra x = ${N.format(f.from === undefined ? N.parse(data.x[0]) : N.parse(f.from))} e x = ${N.format(f.to === undefined ? N.parse(data.x[1]) : N.parse(f.to))}.`)
      for (const q of f.points ?? []) bits.push(`C'è il punto (${N.format(N.parse(q.x))}, ${N.format(polyAt(poly, N.parse(q.x)))}) sulla curva${q.label_it ? `, ${plain(q.label_it)}` : ""}.`)
    }
    for (const p of e.points ?? []) bits.push(`C'è il punto (${N.format(N.parse(p.x))}, ${N.format(N.parse(p.y))})${p.on_lines ? `, sulle rette ${listIt(p.on_lines)}` : ""}.`)
    for (const s of e.segments ?? []) bits.push(`C'è un segmento da (${N.format(N.parse(s.from[0]))}, ${N.format(N.parse(s.from[1]))}) a (${N.format(N.parse(s.to[0]))}, ${N.format(N.parse(s.to[1]))}).`)
    out.push(`${n > 1 ? `Passo ${i + 1}${e.op_it ? ` (${plain(e.op_it)})` : ""}. ` : ""}${bits.join(" ")}`)
  }
  return out.join(" ")
}

export const layout = (data, opts) => run(data, opts, { semantic, build })
