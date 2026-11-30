// geometry (D-414; round 12b): plane geometry in a local frame. Points are named (`points: [[A, 0, 0], ...]`, and `polar` for a point at a distance and an
// angle from another one); shapes refer to the points (`polygon: ABC`, `segment: AB`, `line: AB`, `circle: O` with `through: A` or `radius`, `arc: AB` and
// `sector: AB` with `centre: O`, `chord: AB`, `height: CH` with `base: AB`); marks refer to sides and angles (`side: AB` with a label and ticks, `angle: ABC`
// with a label, arcs or `right: true`, `parallel: [AB, CD]`). The drawing cannot lie: sides with the same ticks are equal, a right angle measures 90 degrees,
// parallels are parallel, a height stands on its base at a right angle, an arc has its two ends on its circle. A point is drawn (a dot and its name) when a shape
// or a mark of the state names it, unless it is `silent`. The figure scales to its box with one scale for every state (the frame is the union of the states),
// so a proof that steps through states never jumps. The Ruby twin is Lessons::Diagrams::Geometry (the same checks in the same order); both run
// test/fixtures/diagrams/types/geometry.json.
import schema from "lesson/diagram_schemas/geometry"
import * as N from "lesson/num"
import { crosses, effectiveState, finish, label, listIt, overlaps, plain, roleInfo, shape, stateCount } from "lesson/diagrams/common"
import { run } from "lesson/diagrams/run"

export const type = "geometry"
export { schema }

const LABEL_WORDS = 6
// a $...$ counts as one word (Lessons::Diagrams.label_words)
const labelWords = (text) => String(text).replace(/\$[^$]*\$/g, "M").split(/\s+/).filter(Boolean).length
const POINT_CAP = 24
const TOL = 1e-6
const TAU = Math.PI * 2
const KINDS = ["polygon", "segment", "line", "circle", "arc", "sector", "chord", "height"]
const MARK_KINDS = ["side", "angle", "parallel"]
const SHAPE_FIELDS = {
  polygon: ["fill", "dashed", "role"], segment: ["dashed", "role"], line: ["dashed", "role"], circle: ["through", "radius", "fill", "dashed", "role"],
  arc: ["centre", "major", "dashed", "role"], sector: ["centre", "major", "fill", "dashed", "role"], chord: ["dashed", "role"], height: ["base", "role"]
}
const MARK_FIELDS = { side: ["ticks", "role"], angle: ["arcs", "right", "role"], parallel: ["arrows", "role"] }

// ---- plane arithmetic (Lessons::Diagrams::Geometry does the same operations) -------------------------------------------------------------------

const NAME = /[A-Z](?:[0-9]|'{1,2})?/g
export const names = (text) => String(text ?? "").match(NAME) ?? []
const num = (value) => {
  const q = N.parse(String(value))
  return q ? Number(q.n) / Number(q.d) : null
}
const sub = (p, q) => [p[0] - q[0], p[1] - q[1]]
const add = (p, q) => [p[0] + q[0], p[1] + q[1]]
const scale = (p, k) => [p[0] * k, p[1] * k]
const dot = (u, v) => u[0] * v[0] + u[1] * v[1]
const cross = (u, v) => u[0] * v[1] - u[1] * v[0]
const norm = (u) => Math.sqrt(dot(u, u))
const dist = (p, q) => norm(sub(p, q))
const unit = (u) => {
  const n = norm(u)
  return n === 0 ? [0, 0] : [u[0] / n, u[1] / n]
}
const isRight = (u, v) => Math.abs(dot(u, v)) <= 1e-9 * norm(u) * norm(v)
const lineDist = (p, a, b) => Math.abs(cross(sub(b, a), sub(p, a))) / norm(sub(b, a))
function segmentDist(p, a, b) {
  const d = sub(b, a)
  const t = Math.min(Math.max(dot(sub(p, a), d) / dot(d, d), 0), 1)
  return dist(p, [a[0] + t * d[0], a[1] + t * d[1]])
}
const area = (ring) => ring.reduce((sum, p, k) => sum + cross(p, ring[(k + 1) % ring.length]), 0) / 2
const extentOf = (points) => {
  const xs = points.map((p) => p[0])
  const ys = points.map((p) => p[1])
  return Math.max(Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys), 1e-9)
}
function segmentsMeet(a, b, c, d, ext) {
  if ([[c, a, b], [d, a, b], [a, c, d], [b, c, d]].some(([p, s, e]) => segmentDist(p, s, e) <= TOL * ext)) return true
  const d1 = cross(sub(b, a), sub(c, a))
  const d2 = cross(sub(b, a), sub(d, a))
  const d3 = cross(sub(d, c), sub(a, c))
  const d4 = cross(sub(d, c), sub(b, c))
  return d1 * d2 < 0 && d3 * d4 < 0
}
function crossing(ring, ext) {
  const n = ring.length
  for (let i = 0; i < n; i++) {
    for (let j = i + 2; j < n; j++) {
      if (i === 0 && j === n - 1) continue
      if (segmentsMeet(ring[i], ring[(i + 1) % n], ring[j], ring[(j + 1) % n], ext)) return true
    }
  }
  return false
}
const fmt = (value) => String(Math.round(value * 1000) / 1000)
const kindOf = (s) => KINDS.find((k) => s[k] !== undefined)
const sideLength = (text, pts) => {
  const [a, b] = names(text)
  return dist(pts.get(a), pts.get(b))
}
const angleOf = (text, pts) => {
  const [a, v, z] = names(text)
  const u = sub(pts.get(a), pts.get(v))
  const w = sub(pts.get(z), pts.get(v))
  return (Math.atan2(Math.abs(cross(u, w)), dot(u, w)) * 180) / Math.PI
}

// The points of a state in the frame of the author: Map name -> [x, y], or null when the points are not sound (semantic() says why).
function resolve(eff) {
  const pts = new Map()
  for (const [name, x, y] of eff.points) pts.set(name, [num(x), num(y)])
  for (const [name, about, r, deg] of eff.polar ?? []) {
    const c = pts.get(about)
    const a = (num(deg) * Math.PI) / 180
    pts.set(name, [c[0] + num(r) * Math.cos(a), c[1] + num(r) * Math.sin(a)])
  }
  return pts
}

// [centre, radius] of a circle, an arc or a sector
function circleOf(s, pts) {
  if (kindOf(s) === "circle") {
    const o = pts.get(s.circle)
    return [o, s.through !== undefined ? dist(o, pts.get(s.through)) : num(s.radius)]
  }
  const o = pts.get(s.centre)
  return [o, dist(o, pts.get(names(s[kindOf(s)])[0]))]
}

// The strokes a side can lie on: both ends on one segment of a polygon, a segment, a chord, a height or a radius of a sector, or on one drawn line.
function drawnOf(shapes, pts) {
  const strokes = []
  for (const s of shapes) {
    const kind = kindOf(s)
    const list = names(s[kind])
    if (kind === "polygon") list.forEach((n, k) => strokes.push({ line: false, a: pts.get(n), b: pts.get(list[(k + 1) % list.length]) }))
    else if (["segment", "chord", "height"].includes(kind)) strokes.push({ line: false, a: pts.get(list[0]), b: pts.get(list[1]) })
    else if (kind === "line") strokes.push({ line: true, a: pts.get(list[0]), b: pts.get(list[1]) })
    else if (kind === "sector") for (const n of list) strokes.push({ line: false, a: pts.get(s.centre), b: pts.get(n) })
  }
  const ext = extentOf([...pts.values()])
  return (x, y) => strokes.some(({ line, a, b }) => {
    const on = (p) => (line ? lineDist(p, a, b) : segmentDist(p, a, b)) <= TOL * ext
    return on(pts.get(x)) && on(pts.get(y))
  })
}

// The points a state draws: every one a shape or a mark names, but the silent ones.
export function drawnNames(eff) {
  const used = []
  for (const s of eff.shapes ?? []) {
    for (const k of KINDS) if (s[k] !== undefined) used.push(...names(s[k]))
    for (const k of ["centre", "through", "base"]) if (s[k] !== undefined) used.push(...names(s[k]))
  }
  for (const m of eff.marks ?? []) {
    if (m.side !== undefined) used.push(...names(m.side))
    if (m.angle !== undefined) used.push(...names(m.angle))
    for (const t of m.parallel ?? []) used.push(...names(t))
  }
  const silent = eff.silent ?? []
  return [...new Set(used.filter((n) => !silent.includes(n)))]
}

// ---- semantics: the first finding, in the order of Lessons::Diagrams::Geometry ----------------------------------------------------------------

// the path of a field of state i: a figure with states reports by its effective states, as cartesian does (a state without the key inherits it)
const where = (data, i, key) => (data.states?.length ? `/states/${i}/${key}` : `/${key}`)
const problem = (path, message) => ({ path, message })

function checkShape(s, base, pts, ext, out) {
  const own = KINDS.filter((k) => s[k] !== undefined)
  if (own.length !== 1) return out.push(problem(base, `a shape is one thing: it has ${own.join(" and ")}`))
  const kind = own[0]
  const allowed = [kind, "id", "label_it", ...SHAPE_FIELDS[kind]]
  const stray = Object.keys(s).find((k) => !allowed.includes(k))
  if (stray) return out.push(problem(`${base}/${stray}`, `${stray} does not belong to a ${kind}`))
  const list = names(s[kind])
  const missing = list.find((n) => !pts.has(n))
  if (missing) return out.push(problem(`${base}/${kind}`, `the point ${missing} is not named in points`))
  if (kind === "polygon") {
    const again = list.find((n) => list.filter((x) => x === n).length > 1)
    if (again) return out.push(problem(`${base}/polygon`, `${again} appears twice in ${s.polygon}`))
    const ring = list.map((n) => pts.get(n))
    if (Math.abs(area(ring)) <= 1e-9 * ext * ext) return out.push(problem(`${base}/polygon`, `${s.polygon} is flat: its points are on one line`))
    if (crossing(ring, ext)) return out.push(problem(`${base}/polygon`, `the sides of ${s.polygon} cross each other`))
  } else if (["segment", "line", "chord"].includes(kind)) {
    if (list[0] === list[1]) out.push(problem(`${base}/${kind}`, `a ${kind} needs two different points`))
  } else if (kind === "circle") {
    if ((s.through !== undefined) === (s.radius !== undefined)) return out.push(problem(base, "a circle has a through point or a radius, not both and not neither"))
    if (!pts.has(s.circle)) return out.push(problem(`${base}/circle`, `the centre ${s.circle} is not named in points`))
    if (s.through !== undefined) {
      if (!pts.has(s.through)) return out.push(problem(`${base}/through`, `the point ${s.through} is not named in points`))
      if (s.through === s.circle) out.push(problem(`${base}/through`, "the circle cannot pass through its own centre"))
    } else if ((num(s.radius) ?? 0) <= 0) out.push(problem(`${base}/radius`, "the radius is more than 0"))
  } else if (kind === "arc" || kind === "sector") {
    if (list[0] === list[1]) return out.push(problem(`${base}/${kind}`, `a ${kind} needs two different points`))
    if (s.centre === undefined) return out.push(problem(base, `a ${kind} needs its centre: centre: O`))
    if (!pts.has(s.centre)) return out.push(problem(`${base}/centre`, `the point ${s.centre} is not named in points`))
    const o = pts.get(s.centre)
    const ra = dist(o, pts.get(list[0]))
    const rb = dist(o, pts.get(list[1]))
    if (Math.abs(ra - rb) > TOL * ext) return out.push(problem(`${base}/${kind}`, `${s[kind]} has its ends at different distances from ${s.centre} (${fmt(ra)} and ${fmt(rb)})`))
    if (ra <= TOL * ext) return out.push(problem(`${base}/centre`, `${list[0]} and ${list[1]} cannot be the centre ${s.centre}`))
  } else if (kind === "height") {
    if (s.base === undefined) return out.push(problem(base, "a height needs its base: base: AB"))
    const foot = names(s.base)
    const lost = foot.find((n) => !pts.has(n))
    if (lost) return out.push(problem(`${base}/base`, `the point ${lost} is not named in points`))
    if (foot[0] === foot[1]) return out.push(problem(`${base}/base`, "a base needs two different points"))
    const [apex, h] = list
    if (apex === h) return out.push(problem(`${base}/height`, "a height joins two different points"))
    const [a, b] = foot.map((n) => pts.get(n))
    if (lineDist(pts.get(h), a, b) > TOL * ext) return out.push(problem(`${base}/height`, `${h} is not on the line ${s.base}`))
    if (!isRight(sub(pts.get(apex), pts.get(h)), sub(b, a))) return out.push(problem(`${base}/height`, `${s.height} is not at a right angle to ${s.base}`))
  }
  return null
}

function checkLabel(item, base, out) {
  if (item.label_it === undefined) return
  const n = labelWords(item.label_it)
  if (n > LABEL_WORDS) out.push(problem(`${base}/label_it`, `a label has ${n} words (at most ${LABEL_WORDS})`))
}

function checkMark(m, base, pts, ext, drawn, out) {
  const own = MARK_KINDS.filter((k) => m[k] !== undefined)
  if (own.length !== 1) return out.push(problem(base, `a mark is one thing: it has ${own.join(" and ")}`))
  const kind = own[0]
  const allowed = [kind, "label_it", ...MARK_FIELDS[kind]]
  let stray = Object.keys(m).find((k) => !allowed.includes(k))
  if (kind === "parallel" && m.label_it !== undefined) stray = "label_it"
  if (stray) return out.push(problem(`${base}/${stray}`, `${stray} does not belong to ${kind === "angle" ? "an angle" : `a ${kind}`} mark`))
  const sides = kind === "parallel" ? m.parallel : [m[kind]]
  for (let k = 0; k < sides.length; k++) {
    const text = sides[k]
    const at = kind === "parallel" ? `${base}/parallel/${k}` : `${base}/${kind}`
    const list = names(text)
    const lost = list.find((n) => !pts.has(n))
    if (lost) return out.push(problem(at, `the point ${lost} is not named in points`))
    if (new Set(list).size !== list.length) return out.push(problem(at, `${kind === "angle" ? "an angle" : "a side"} needs different points`))
    if (kind === "angle") {
      const [a, v, z] = list
      if (!(drawn(v, a) && drawn(v, z))) return out.push(problem(at, `${v} is not a vertex of ${text}: the sides ${v}${a} and ${v}${z} are not both drawn`))
      const u = sub(pts.get(a), pts.get(v))
      const w = sub(pts.get(z), pts.get(v))
      if (Math.abs(cross(u, w)) <= 1e-9 * norm(u) * norm(w)) return out.push(problem(at, `the angle ${text} is flat: its sides are on one line`))
      if (m.right && !isRight(u, w)) return out.push(problem(`${base}/right`, `the angle ${text} is not a right angle (it measures ${fmt(angleOf(text, pts))} degrees)`))
      if (m.right && m.arcs !== undefined) return out.push(problem(`${base}/right`, "a right angle has no arcs"))
    } else if (!drawn(list[0], list[1])) return out.push(problem(at, `${text} is not drawn: no shape has it as a side`))
  }
  if (kind !== "parallel") return null
  const [p, q] = m.parallel.map((t) => names(t).map((n) => pts.get(n)))
  const u = sub(p[1], p[0])
  const w = sub(q[1], q[0])
  if (Math.abs(cross(u, w)) > 1e-9 * norm(u) * norm(w)) return out.push(problem(`${base}/parallel`, `${m.parallel[0]} and ${m.parallel[1]} are not parallel`))
  if (lineDist(q[0], p[0], p[1]) <= TOL * ext) out.push(problem(`${base}/parallel`, `${m.parallel[0]} and ${m.parallel[1]} are on the same line`))
  return null
}

// Marks of one kind with the same explicit count (ticks, arcs) stand for equal things: they must be equal.
function checkGroups(marks, kind, field, base, valueOf, out) {
  const first = new Map()
  for (const [index, m] of marks) {
    if (m[kind] === undefined || m[field] === undefined) continue
    const value = valueOf(m)
    const earlier = first.get(m[field])
    if (!earlier) first.set(m[field], [m[kind], value])
    else if (Math.abs(value - earlier[1]) > TOL * Math.max(Math.abs(value), Math.abs(earlier[1]), 1)) {
      out.push(problem(`${base}/${index}/${field}`, `${earlier[0]} and ${m[kind]} carry the same ${field} but are not equal (${fmt(earlier[1])} and ${fmt(value)})`))
      return
    }
  }
}

// The findings of one effective state, in order; [] when the state is sound.
function stateProblems(data, i, eff) {
  const at = (key) => where(data, i, key)
  const out = []
  const list = []
  const pts = new Map()
  const known = []
  eff.points.forEach(([name, x, y], k) => {
    if (known.includes(name)) out.push(problem(`${at("points")}/${k}/0`, `the point ${name} is named twice`))
    else {
      known.push(name)
      pts.set(name, [num(x), num(y)])
      list.push([name, `${at("points")}/${k}`])
    }
  })
  ;(eff.polar ?? []).forEach(([name, about, r, deg], k) => {
    const base = `${at("polar")}/${k}`
    if (known.includes(name)) out.push(problem(`${base}/0`, `the point ${name} is named twice`))
    else if (!known.includes(about)) out.push(problem(`${base}/1`, `${about} is not a point named before ${name}`))
    else if ((num(r) ?? 0) <= 0) out.push(problem(`${base}/2`, `the distance of ${name} from ${about} is more than 0`))
    else {
      known.push(name)
      const a = (num(deg) * Math.PI) / 180
      const c0 = pts.get(about)
      pts.set(name, [c0[0] + num(r) * Math.cos(a), c0[1] + num(r) * Math.sin(a)])
      list.push([name, base])
    }
  })
  if (out.length === 0 && list.length > POINT_CAP) out.push(problem(at("points"), `a figure has at most ${POINT_CAP} points`))
  const ext = extentOf([...pts.values()])
  if (out.length === 0) {
    list.forEach(([b], k) => {
      for (const [a] of list.slice(0, k)) if (out.length === 0 && dist(pts.get(a), pts.get(b)) <= TOL * ext) out.push(problem(list[k][1], `${a} and ${b} are at the same place`))
    })
  }
  if (out.length) return out
  ;(eff.silent ?? []).forEach((name, k) => {
    if (!pts.has(name)) out.push(problem(`${at("silent")}/${k}`, `the point ${name} is not named in points`))
  })
  if (out.length) return out

  const shapes = eff.shapes ?? []
  if (shapes.length === 0) return [problem(at("shapes"), "a figure draws at least one shape")]
  const good = []
  const ids = []
  const circles = []
  shapes.forEach((s, k) => {
    const base = `${at("shapes")}/${k}`
    const before = out.length
    checkShape(s, base, pts, ext, out)
    let idProblem = null
    if (s.id !== undefined) {
      if (ids.includes(s.id)) idProblem = problem(`${base}/id`, `the id ${s.id} is used twice`)
      ids.push(s.id)
    }
    if (idProblem && out.length === before) out.push(idProblem)
    if (out.length === before) checkLabel(s, base, out)
    if (out.length === before) {
      good.push(s)
      if (["circle", "arc", "sector"].includes(kindOf(s))) circles.push(circleOf(s, pts))
    }
  })
  shapes.forEach((s, k) => {
    if (kindOf(s) !== "chord") return
    const [a, b] = names(s.chord)
    if (!pts.has(a) || !pts.has(b) || a === b) return
    const ok = circles.some(([o, r]) => Math.abs(dist(o, pts.get(a)) - r) <= TOL * ext && Math.abs(dist(o, pts.get(b)) - r) <= TOL * ext)
    if (!ok) out.push(problem(`${at("shapes")}/${k}/chord`, `${s.chord} is not a chord of a circle in the figure`))
  })
  if (out.length) return out

  ;(eff.highlight ?? []).forEach((id, k) => {
    if (!ids.includes(id)) out.push(problem(`${at("highlight")}/${k}`, `no shape has the id ${id}`))
  })
  if (out.length) return out

  const drawn = drawnOf(good, pts)
  const marks = eff.marks ?? []
  marks.forEach((m, k) => {
    const before = out.length
    checkMark(m, `${at("marks")}/${k}`, pts, ext, drawn, out)
    if (out.length === before) checkLabel(m, `${at("marks")}/${k}`, out)
  })
  if (out.length === 0) {
    const numbered = marks.map((m, k) => [k, m])
    checkGroups(numbered, "side", "ticks", at("marks"), (m) => sideLength(m.side, pts), out)
    checkGroups(numbered.filter(([, m]) => !m.right), "angle", "arcs", at("marks"), (m) => angleOf(m.angle, pts), out)
  }
  return out
}

export function semantic(data) {
  const count = stateCount(data)
  for (let i = 0; i < count; i++) {
    const found = stateProblems(data, i, effectiveState(data, i))
    if (found.length) return found[0]
  }
  return null
}

// ---- the model of a state: what is drawn, in the author's frame --------------------------------------------------------------------------------

const centreOf = (ring) => [ring.reduce((a, p) => a + p[0], 0) / ring.length, ring.reduce((a, p) => a + p[1], 0) / ring.length]
const polygonKind = (ring) => {
  const n = ring.length
  const sides = ring.map((p, k) => dist(p, ring[(k + 1) % n]))
  const corner = (k) => isRight(sub(ring[(k + n - 1) % n], ring[k]), sub(ring[(k + 1) % n], ring[k]))
  const same = (a, b) => Math.abs(a - b) <= TOL * Math.max(a, b, 1)
  if (n === 3) {
    if (ring.some((_, k) => corner(k))) return "triangolo rettangolo"
    if (same(sides[0], sides[1]) && same(sides[1], sides[2])) return "triangolo equilatero"
    if (same(sides[0], sides[1]) || same(sides[1], sides[2]) || same(sides[0], sides[2])) return "triangolo isoscele"
    return "triangolo"
  }
  if (n === 4) {
    const equal = same(sides[0], sides[1]) && same(sides[1], sides[2]) && same(sides[2], sides[3])
    const rights = ring.every((_, k) => corner(k))
    if (rights && equal) return "quadrato"
    if (rights) return "rettangolo"
    const par = (a, b) => Math.abs(cross(sub(ring[(a + 1) % 4], ring[a]), sub(ring[(b + 1) % 4], ring[b]))) <= 1e-9 * sides[a] * sides[b]
    if (par(0, 2) && par(1, 3)) return equal ? "rombo" : "parallelogramma"
    if (par(0, 2) || par(1, 3)) return "trapezio"
    return "quadrilatero"
  }
  return { 5: "pentagono", 6: "esagono", 7: "ettagono", 8: "ottagono" }[n]
}
const withArticle = (kind) => `${/^[aeiou]/.test(kind) ? "L'" : /^[xz]|^s[^aeiou]|^gn|^ps/.test(kind) ? "Lo " : "Il "}${kind}`

// The arc from A to B about O, the shorter one (counter clockwise from A when it is a half circle) or, with `major`, the other: { a0, sweep } in radians.
function arcAngles(o, pa, pb, major) {
  const aA = Math.atan2(pa[1] - o[1], pa[0] - o[0])
  const aB = Math.atan2(pb[1] - o[1], pb[0] - o[0])
  const d = (((aB - aA) % TAU) + TAU) % TAU
  let a0 = aA
  let sweep = d
  if (d > Math.PI + 1e-9) {
    a0 = aB
    sweep = TAU - d
  }
  if (major) {
    a0 += sweep
    sweep = TAU - sweep
  }
  return { a0, sweep }
}
const onCircle = (o, r, a) => [o[0] + r * Math.cos(a), o[1] + r * Math.sin(a)]

// One state as drawn things in the author's frame (y up): points, shapes with what each needs to be drawn, marks.
function modelOf(eff) {
  const pts = resolve(eff)
  const lit = new Set(eff.highlight ?? [])
  const shown = drawnNames(eff).filter((n) => pts.has(n))
  const shapes = (eff.shapes ?? []).map((s, k) => {
    const kind = kindOf(s)
    const list = names(s[kind])
    const item = { kind, k, id: s.id, role: s.role, fill: !!s.fill, dashed: !!s.dashed, label: s.label_it, lit: s.id !== undefined && lit.has(s.id), names: list, text: s[kind] }
    if (kind === "polygon") Object.assign(item, { ring: list.map((n) => pts.get(n)) })
    else if (kind === "segment" || kind === "chord" || kind === "line") Object.assign(item, { a: pts.get(list[0]), b: pts.get(list[1]) })
    else if (kind === "height") Object.assign(item, { a: pts.get(list[0]), b: pts.get(list[1]), base: names(s.base).map((n) => pts.get(n)), baseText: s.base })
    else if (kind === "circle") {
      const [c, r] = circleOf(s, pts)
      Object.assign(item, { c, r, through: s.through, centreName: s.circle })
    } else {
      const [c, r] = circleOf(s, pts)
      const pa = pts.get(list[0])
      const pb = pts.get(list[1])
      Object.assign(item, { c, r, ...arcAngles(c, pa, pb, !!s.major), major: !!s.major, centreName: s.centre })
    }
    return item
  })
  const marks = (eff.marks ?? []).map((m) => {
    const kind = MARK_KINDS.find((k) => m[k] !== undefined)
    const item = { kind, label: m.label_it, role: m.role, ticks: m.ticks, arcs: m.arcs, right: !!m.right, arrows: m.arrows ?? 1 }
    if (kind === "side") Object.assign(item, { text: m.side, a: pts.get(names(m.side)[0]), b: pts.get(names(m.side)[1]) })
    else if (kind === "angle") {
      const [a, v, z] = names(m.angle)
      Object.assign(item, { text: m.angle, a: pts.get(a), v: pts.get(v), z: pts.get(z), vName: v })
    } else Object.assign(item, { sides: m.parallel.map((t) => names(t).map((n) => pts.get(n))), texts: m.parallel })
    return item
  })
  return { pts, shown, shapes, marks, silent: eff.silent ?? [] }
}

// The extent of a state in the author's frame: the points it draws and everything its shapes cover.
const LINE_EXT = 0.15
function boxOf(model) {
  const all = model.shown.map((n) => model.pts.get(n))
  for (const s of model.shapes) {
    if (s.ring) all.push(...s.ring)
    else if (s.kind === "line") {
      const d = sub(s.b, s.a)
      all.push(sub(s.a, scale(d, LINE_EXT)), add(s.b, scale(d, LINE_EXT)))
    } else if (s.kind === "circle") all.push([s.c[0] - s.r, s.c[1] - s.r], [s.c[0] + s.r, s.c[1] + s.r])
    else if (s.sweep !== undefined) {
      all.push(onCircle(s.c, s.r, s.a0), onCircle(s.c, s.r, s.a0 + s.sweep))
      if (s.kind === "sector") all.push(s.c)
      for (let q = 0; q < 4; q++) {
        const t = (q * Math.PI) / 2
        const rel = (((t - s.a0) % TAU) + TAU) % TAU
        if (rel <= s.sweep) all.push(onCircle(s.c, s.r, t))
      }
    } else {
      all.push(s.a, s.b)
      if (s.kind === "height") for (const p of s.base) all.push(p)
    }
  }
  const xs = all.map((p) => p[0])
  const ys = all.map((p) => p[1])
  return { x0: Math.min(...xs), x1: Math.max(...xs), y0: Math.min(...ys), y1: Math.max(...ys) }
}

// ---- layout ------------------------------------------------------------------------------------------------------------------------------------

const PRIMARY = (ctx, role) => !!role && roleInfo(ctx.palette, ctx.subject, role)?.carrier !== "tint"
const tinted = (ctx, role) => !!role && roleInfo(ctx.palette, ctx.subject, role)?.carrier === "tint"
const fix = (v) => Math.round(v * 10) / 10

// The strokes and fills of a state in pixels, then its labels. `F` is the frame of the figure: { X, Y, s, W, H, maxW }; `sink` collects what the caller needs to know
// ({ bad }: a label found no free place).
function drawState(ctx, model, F, sink) {
  const S = (p) => [F.X(p[0]), F.Y(p[1])]
  const strokes = [] // what a label must keep off: { x1, y1, x2, y2 } in pixels
  const dots = []
  const edge = (a, b) => strokes.push({ x1: a[0], y1: a[1], x2: b[0], y2: b[1] })
  const cls = (s, extra = "") => {
    const parts = ["dg-gline"]
    if (s.role && PRIMARY(ctx, s.role)) parts.push(`st-${s.role}`)
    else parts.push("dg-gink")
    if (s.dashed) parts.push("dg-gdash")
    if (s.lit) parts.push("dg-glit")
    return `${parts.join(" ")}${extra ? ` ${extra}` : ""}`
  }
  const fillCls = (s) => {
    if (s.lit) return "dg-gfill-tint fl-highlight"
    if (!s.fill) return null
    const role = s.role ?? "muted"
    return tinted(ctx, role) ? `dg-gfill-tint fl-${role}` : `dg-gfill mk-${role}`
  }
  const key = (s, part = "") => (s.id !== undefined ? { key: `g:${s.id}${part}` } : {})
  const arcPath = (s, closed) => {
    const [cx, cy] = S(s.c)
    const rr = s.r * F.s
    const p0 = S(onCircle(s.c, s.r, s.a0))
    const p1 = S(onCircle(s.c, s.r, s.a0 + s.sweep))
    const big = s.sweep > Math.PI + 1e-9 ? 1 : 0
    const arc = `A ${fix(rr)} ${fix(rr)} 0 ${big} 0 ${fix(p1[0])} ${fix(p1[1])}`
    return closed ? `M ${fix(cx)} ${fix(cy)} L ${fix(p0[0])} ${fix(p0[1])} ${arc} Z` : `M ${fix(p0[0])} ${fix(p0[1])} ${arc}`
  }
  const sample = (s, steps = 36) => Array.from({ length: steps + 1 }, (_, k) => S(onCircle(s.c, s.r, s.kind === "circle" ? (k / steps) * TAU : s.a0 + (k / steps) * s.sweep)))

  // fills first, then outlines
  for (const s of model.shapes) {
    const fc = fillCls(s)
    if (!fc) continue
    if (s.kind === "polygon") shape(ctx, "polygon", { points: s.ring.map(S), cls: fc, ...key(s, ":fill") })
    else if (s.kind === "circle") shape(ctx, "circle", { cx: fix(S(s.c)[0]), cy: fix(S(s.c)[1]), r: fix(s.r * F.s), cls: fc, ...key(s, ":fill") })
    else if (s.kind === "sector") shape(ctx, "path", { d: arcPath(s, true), cls: fc, ...key(s, ":fill") })
  }
  for (const s of model.shapes) {
    if (s.kind === "polygon") {
      const ring = s.ring.map(S)
      shape(ctx, "polygon", { points: ring, cls: cls(s), ...key(s) })
      ring.forEach((p, k) => edge(p, ring[(k + 1) % ring.length]))
    } else if (s.kind === "segment" || s.kind === "chord") {
      const [a, b] = [S(s.a), S(s.b)]
      shape(ctx, "line", { x1: fix(a[0]), y1: fix(a[1]), x2: fix(b[0]), y2: fix(b[1]), cls: cls(s), ...key(s) })
      edge(a, b)
    } else if (s.kind === "line") {
      const d = sub(s.b, s.a)
      const [a, b] = [S(sub(s.a, scale(d, LINE_EXT))), S(add(s.b, scale(d, LINE_EXT)))]
      shape(ctx, "line", { x1: fix(a[0]), y1: fix(a[1]), x2: fix(b[0]), y2: fix(b[1]), cls: cls(s), ...key(s) })
      edge(a, b)
    } else if (s.kind === "height") {
      const [a, b] = [S(s.a), S(s.b)]
      shape(ctx, "line", { x1: fix(a[0]), y1: fix(a[1]), x2: fix(b[0]), y2: fix(b[1]), cls: cls({ ...s, dashed: true }), ...key(s) })
      edge(a, b)
      // the base reaches the foot when the foot lies beyond it (an obtuse triangle's height)
      const [p, q] = s.base
      const foot = s.b
      const t = dot(sub(foot, p), sub(q, p)) / dot(sub(q, p), sub(q, p))
      if (t < -TOL || t > 1 + TOL) {
        const near = t < 0 ? p : q
        const [e1, e2] = [S(near), S(foot)]
        shape(ctx, "line", { x1: fix(e1[0]), y1: fix(e1[1]), x2: fix(e2[0]), y2: fix(e2[1]), cls: "dg-gline dg-gink dg-gdash dg-gthin" })
        edge(e1, e2)
      }
    } else if (s.kind === "circle") {
      const [cx, cy] = S(s.c)
      shape(ctx, "circle", { cx: fix(cx), cy: fix(cy), r: fix(s.r * F.s), cls: cls(s), ...key(s) })
      const ring = sample(s)
      ring.slice(1).forEach((p, k) => edge(ring[k], p))
    } else if (s.kind === "arc") {
      shape(ctx, "path", { d: arcPath(s, false), cls: cls(s), ...key(s) })
      const ring = sample(s)
      ring.slice(1).forEach((p, k) => edge(ring[k], p))
    } else if (s.kind === "sector") {
      shape(ctx, "path", { d: arcPath(s, true), cls: cls(s), ...key(s) })
      const ring = sample(s)
      ring.slice(1).forEach((p, k) => edge(ring[k], p))
      edge(S(s.c), ring[0])
      edge(S(s.c), ring[ring.length - 1])
    }
  }

  // marks: ticks, parallel arrows, angle arcs and right angles
  const pxLen = (a, b) => dist(S(a), S(b))
  const markCls = (m, extra) => `${extra} ${m.role && PRIMARY(ctx, m.role) ? `st-${m.role}` : "dg-gink"}`
  const marks = []
  for (const m of model.marks) {
    if (m.kind === "side" && m.ticks) {
      const [a, b] = [S(m.a), S(m.b)]
      const mid = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
      const d = unit(sub(b, a))
      const nrm = [-d[1], d[0]]
      for (let k = 0; k < m.ticks; k++) {
        const off = (k - (m.ticks - 1) / 2) * 5
        const c = add(mid, scale(d, off))
        const p = add(c, scale(nrm, 5.5))
        const q = sub(c, scale(nrm, 5.5))
        shape(ctx, "line", { x1: fix(p[0]), y1: fix(p[1]), x2: fix(q[0]), y2: fix(q[1]), cls: markCls(m, "dg-gtick") })
        edge(p, q)
      }
    } else if (m.kind === "parallel") {
      const dirs = m.sides.map(([a, b]) => unit(sub(S(b), S(a))))
      const first = dirs[0]
      m.sides.forEach(([pa, pb], k) => {
        const [a, b] = [S(pa), S(pb)]
        const mid = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
        const d = dot(dirs[k], first) < 0 ? scale(dirs[k], -1) : dirs[k]
        const nrm = [-d[1], d[0]]
        for (let r = 0; r < m.arrows; r++) {
          const tip = add(mid, scale(d, 3 + r * 6 - (m.arrows - 1) * 3))
          const l = add(sub(tip, scale(d, 6)), scale(nrm, 5))
          const rr = sub(sub(tip, scale(d, 6)), scale(nrm, 5))
          shape(ctx, "path", { d: `M ${fix(l[0])} ${fix(l[1])} L ${fix(tip[0])} ${fix(tip[1])} L ${fix(rr[0])} ${fix(rr[1])}`, cls: markCls(m, "dg-gpar") })
          edge(l, tip)
          edge(tip, rr)
        }
      })
    } else if (m.kind === "angle") {
      const v = S(m.v)
      const u = unit(sub(S(m.a), v))
      const w = unit(sub(S(m.z), v))
      const shortest = Math.min(pxLen(m.v, m.a), pxLen(m.v, m.z))
      if (m.right) {
        const q = Math.min(Math.max(shortest * 0.22, 9), 18)
        const c1 = add(v, scale(u, q))
        const c2 = add(add(v, scale(u, q)), scale(w, q))
        const c3 = add(v, scale(w, q))
        shape(ctx, "path", { d: `M ${fix(c1[0])} ${fix(c1[1])} L ${fix(c2[0])} ${fix(c2[1])} L ${fix(c3[0])} ${fix(c3[1])}`, cls: markCls(m, "dg-gangle") })
        edge(c1, c2)
        edge(c2, c3)
        marks.push({ m, v, u, w, rr: q * 1.6, arcs: 1 })
      } else {
        const base = Math.min(Math.max(shortest * 0.3, 16), 34)
        const sweep = cross(u, w) > 0 ? 1 : 0
        const count = m.arcs ?? 1
        for (let k = 0; k < count; k++) {
          const rr = base + k * 4.5
          const p = add(v, scale(u, rr))
          const q = add(v, scale(w, rr))
          shape(ctx, "path", { d: `M ${fix(p[0])} ${fix(p[1])} A ${fix(rr)} ${fix(rr)} 0 0 ${sweep} ${fix(q[0])} ${fix(q[1])}`, cls: markCls(m, "dg-gangle") })
          // the arc as a few chords: what a label must keep off
          const ang = Math.atan2(cross(u, w), dot(u, w))
          let prev = p
          for (let step = 1; step <= 6; step++) {
            const t = (ang * step) / 6
            const next = add(v, scale([u[0] * Math.cos(t) - u[1] * Math.sin(t), u[0] * Math.sin(t) + u[1] * Math.cos(t)], rr))
            edge(prev, next)
            prev = next
          }
        }
        marks.push({ m, v, u, w, rr: base + (count - 1) * 4.5, arcs: count })
      }
    }
  }

  // the foot of a height: the right angle between the height and the base, on the side of the base end that is farther from the foot
  for (const s of model.shapes) {
    if (s.kind !== "height") continue
    const foot = S(s.b)
    const ends = s.base.map(S)
    const far = ends.reduce((best, q) => (dist(q, foot) > dist(best, foot) ? q : best))
    const u = unit(sub(S(s.a), foot))
    const w = unit(sub(far, foot))
    const q = Math.min(Math.max(Math.min(dist(S(s.a), foot), dist(far, foot)) * 0.22, 9), 18)
    const c1 = add(foot, scale(u, q))
    const c2 = add(c1, scale(w, q))
    const c3 = add(foot, scale(w, q))
    shape(ctx, "path", { d: `M ${fix(c1[0])} ${fix(c1[1])} L ${fix(c2[0])} ${fix(c2[1])} L ${fix(c3[0])} ${fix(c3[1])}`, cls: "dg-gangle dg-gink" })
    edge(c1, c2)
    edge(c2, c3)
  }

  // the dots of the points
  const placed = []
  for (const name of model.shown) {
    const [x, y] = S(model.pts.get(name))
    dots.push({ x, y, name })
    shape(ctx, "circle", { cx: fix(x), cy: fix(y), r: 3.8, cls: "dg-gpt" })
  }

  // ---- labels ----
  const W = F.W
  const H = F.H
  const centroid = (() => {
    const list = model.shown.map((n) => S(model.pts.get(n)))
    return list.length ? [list.reduce((a, p) => a + p[0], 0) / list.length, list.reduce((a, p) => a + p[1], 0) / list.length] : [W / 2, H / 2]
  })()
  const maxW = F.maxW
  const sized = (text, px, cls) => {
    const m = ctx.measure(text, px, maxW, cls)
    return { w: Math.ceil(Math.min(m.w, maxW)), h: Math.ceil(m.h) }
  }
  const strokeBoxes = strokes
  // the tiers of a candidate: inside the canvas, clear of the other labels, clear of the strokes and the dots
  const verdicts = (c, own) => {
    const inside = c.x >= 1 && c.y >= 1 && c.x + c.w <= W - 1 && c.y + c.h <= H - 1
    const apart = !placed.some((l) => overlaps({ x: c.x - 2, y: c.y - 1, w: c.w + 4, h: c.h + 2 }, l))
    const off = !strokeBoxes.some((s) => crosses(s, { x: c.x + 1, y: c.y + 4, w: c.w - 2, h: Math.max(c.h - 8, 2) }, 0))
    const clear = !dots.some((d) => d.name !== own && d.x > c.x - 5 && d.x < c.x + c.w + 5 && d.y > c.y + 2 && d.y < c.y + c.h - 2)
    return { inside, apart, off, clear }
  }
  const TIERS = [
    (v) => v.inside && v.apart && v.off && v.clear,
    (v) => v.inside && v.apart && v.clear,
    (v) => v.inside && v.apart,
    (v) => v.apart && v.clear,
    (v) => v.apart
  ]
  const put = (text, cands, opts) => {
    const { w, h } = opts.size
    // the last resort: a ring of places round the anchor, nearer ones first
    if (opts.anchor) {
      for (const gap of [14, 28, 48, 76]) {
        for (let k = 0; k < 16; k++) {
          const t = (k * TAU) / 16
          cands = cands.concat([around(opts.anchor[0], opts.anchor[1], w, h, Math.cos(t), Math.sin(t), gap)])
        }
      }
    }
    const boxes = cands.map(([x, y]) => ({ x: Math.round(x), y: Math.round(y), w, h }))
    // the first candidate is where the label belongs: kept when it is free, even a little outside the canvas (the margin then grows to hold it)
    let chosen = boxes.slice(0, 1).find((b) => {
      const v = verdicts(b, opts.own)
      return v.apart && v.off && v.clear
    }) ?? null
    for (const tier of TIERS) {
      if (chosen) break
      chosen = boxes.find((b) => tier(verdicts(b, opts.own)))
    }
    if (!chosen) {
      chosen = boxes[0]
      sink.bad = true
    }
    const item = label(ctx, text, chosen.x, chosen.y, { anchor: "start", cls: opts.cls, role: opts.role, key: opts.key, maxW, measureCls: true, px: opts.px })
    item.w = Math.max(item.w, w)
    placed.push({ x: item.x, y: item.y, w: item.w, h: item.h })
    return item
  }
  // a box whose nearest side stands `gap` from (px, py) in the direction (dx, dy)
  const around = (px, py, w, h, dx, dy, gap) => {
    const d = gap + (Math.abs(dx) * w) / 2 + (Math.abs(dy) * h) / 2
    return [px + dx * d - w / 2, py + dy * d - h / 2]
  }
  const turn = (u, deg) => {
    const t = (deg * Math.PI) / 180
    return [u[0] * Math.cos(t) - u[1] * Math.sin(t), u[0] * Math.sin(t) + u[1] * Math.cos(t)]
  }
  const fan = (px, py, w, h, u, gaps, angles = [0, 25, -25, 50, -50, 80, -80, 110, -110, 140, -140, 180]) => {
    const out = []
    for (const g of gaps) for (const a of angles) {
      const d = turn(u, a)
      out.push(around(px, py, w, h, d[0], d[1], g))
    }
    return out
  }
  const roleCls = (role) => (role ? ` role-${role}` : "")

  // the names of the points
  const neighbours = (name) => {
    const out = []
    const link = (a, b) => {
      if (a === name && b !== name) out.push(b)
      if (b === name && a !== name) out.push(a)
    }
    for (const s of model.shapes) {
      if (s.kind === "polygon") s.names.forEach((n, k) => link(n, s.names[(k + 1) % s.names.length]))
      else if (["segment", "chord", "height", "line"].includes(s.kind)) link(s.names[0], s.names[1])
      else if (s.kind === "sector") s.names.forEach((n) => link(s.centreName, n))
    }
    return out
  }
  for (const name of model.shown) {
    const p = S(model.pts.get(name))
    let away = [0, 0]
    for (const n of neighbours(name)) away = sub(away, unit(sub(S(model.pts.get(n)), p)))
    for (const s of model.shapes) {
      if (s.sweep === undefined && s.kind !== "circle") continue
      const c = S(s.c)
      if (Math.abs(dist(c, p) - s.r * F.s) <= 1.5 && name !== s.centreName) away = add(away, unit(sub(p, c)))
    }
    let u = unit(away)
    if (norm(away) < 0.35) u = norm(sub(p, centroid)) > 1 ? unit(sub(p, centroid)) : [0.7071, -0.7071]
    const size = sized(name, ctx.fontPx, "dg-pname")
    put(name, fan(p[0], p[1], size.w, size.h, u, [5, 10]), { size, cls: "dg-pname", own: name, key: `pt:${name}`, anchor: p })
  }

  // the labels of the angles
  for (const a of marks) {
    if (!a.m.label) continue
    const b = unit(add(a.u, a.w))
    const bis = norm(add(a.u, a.w)) < 1e-6 ? [-a.u[1], a.u[0]] : b
    const size = sized(plain(a.m.label), ctx.fontPx, "dg-gangle-label")
    const cands = []
    for (const extra of [4, 12, 22, 34]) for (const ang of [0, 12, -12, 24, -24]) {
      const d = turn(bis, ang)
      cands.push(around(a.v[0], a.v[1], size.w, size.h, d[0], d[1], a.rr + extra))
    }
    for (const ang of [180]) {
      const d = turn(bis, ang)
      cands.push(around(a.v[0], a.v[1], size.w, size.h, d[0], d[1], a.rr + 6))
    }
    put(a.m.label, cands, { size, cls: `dg-gnote dg-gangle-label${roleCls(a.m.role)}`, role: a.m.role, own: null, anchor: a.v })
  }

  // the labels of the sides and of the lone strokes
  const ownerRing = (a, b) => model.shapes.find((s) => s.ring && s.names.some((n, k) => {
    const next = s.names[(k + 1) % s.names.length]
    return (n === a && next === b) || (n === b && next === a)
  }))
  const sideLabel = (text, a, b, hasTicks, item, ringOwner, role) => {
    const [pa, pb] = [S(a), S(b)]
    const d = unit(sub(pb, pa))
    const out = [-d[1], d[0]]
    const mid = [(pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2]
    const ref = ringOwner ? (() => {
      const r = ringOwner.ring.map(S)
      return [r.reduce((s, q) => s + q[0], 0) / r.length, r.reduce((s, q) => s + q[1], 0) / r.length]
    })() : centroid
    const n1 = dot(out, sub(mid, ref)) >= 0 ? out : scale(out, -1)
    const size = sized(plain(text), ctx.fontPx, "dg-gnote")
    const cands = []
    for (const extra of [0, 10, 24]) {
      for (const t of [0.5, 0.35, 0.65, 0.2, 0.8]) {
        const at = add(pa, scale(sub(pb, pa), t))
        for (const n of [n1, scale(n1, -1)]) cands.push(around(at[0], at[1], size.w, size.h, n[0], n[1], (hasTicks ? 13 : 5) + extra))
      }
    }
    return put(text, cands, { size, cls: `dg-gnote${roleCls(role)}`, role, own: null, key: item, anchor: mid })
  }
  for (const m of model.marks) {
    if (m.kind !== "side" || !m.label) continue
    sideLabel(m.label, m.a, m.b, !!m.ticks, undefined, ownerRing(...names(m.text)), m.role)
  }
  for (const s of model.shapes) {
    if (!s.label) continue
    if (s.kind === "segment" || s.kind === "chord" || s.kind === "height") sideLabel(s.label, s.a, s.b, false, s.id !== undefined ? `g:${s.id}:label` : undefined, null, s.role)
    else if (s.kind === "line") {
      const d = sub(s.b, s.a)
      const end = S(add(s.b, scale(d, LINE_EXT)))
      const dir = unit(sub(S(s.b), S(s.a)))
      const size = sized(plain(s.label), ctx.fontPx, "dg-gnote")
      const cands = fan(end[0], end[1], size.w, size.h, dir, [3, 8], [0, 40, -40, 80, -80])
      put(s.label, cands, { size, cls: `dg-gnote${roleCls(s.role)}`, role: s.role, own: null, key: s.id !== undefined ? `g:${s.id}:label` : undefined, anchor: end })
    }
  }

  // the labels inside the polygons, the sectors and the circles; on an arc, outside it
  const pole = (ring) => {
    const xs = ring.map((p) => p[0])
    const ys = ring.map((p) => p[1])
    const [x0, x1, y0, y1] = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)]
    const inside = (p) => {
      let c = false
      for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        if ((ring[i][1] > p[1]) !== (ring[j][1] > p[1]) && p[0] < ((ring[j][0] - ring[i][0]) * (p[1] - ring[i][1])) / (ring[j][1] - ring[i][1]) + ring[i][0]) c = !c
      }
      return c
    }
    const found = []
    for (let i = 0; i <= 14; i++) for (let j = 0; j <= 14; j++) {
      const p = [x0 + ((x1 - x0) * i) / 14, y0 + ((y1 - y0) * j) / 14]
      if (!inside(p)) continue
      const clearance = Math.min(...ring.map((q, k) => segmentDist(p, q, ring[(k + 1) % ring.length])))
      found.push({ p, clearance })
    }
    return found.sort((a, b) => b.clearance - a.clearance || a.p[1] - b.p[1] || a.p[0] - b.p[0]).slice(0, 12).map((f) => f.p)
  }
  for (const s of model.shapes) {
    if (!s.label || ["segment", "chord", "height", "line"].includes(s.kind)) continue
    const size = sized(plain(s.label), ctx.fontPx, "dg-gshape")
    const cls2 = `dg-gnote dg-gshape${roleCls(s.role)}`
    const keyed = s.id !== undefined ? `g:${s.id}:label` : undefined
    const cands = []
    if (s.kind === "polygon") {
      for (const p of pole(s.ring.map(S))) cands.push([p[0] - size.w / 2, p[1] - size.h / 2])
      const c = [s.ring.reduce((a, p) => a + p[0], 0) / s.ring.length, s.ring.reduce((a, p) => a + p[1], 0) / s.ring.length]
      const cp = S(c)
      cands.push([cp[0] - size.w / 2, cp[1] - size.h / 2])
    } else if (s.kind === "circle") {
      const [cx, cy] = S(s.c)
      const rr = s.r * F.s
      for (const [fx, fy] of [[0, -0.45], [0, 0.45], [-0.5, 0], [0.5, 0], [0.4, -0.4], [-0.4, -0.4], [0.4, 0.4], [-0.4, 0.4]]) cands.push([cx + fx * rr - size.w / 2, cy + fy * rr - size.h / 2])
    } else if (s.kind === "sector") {
      const mid = s.a0 + s.sweep / 2
      for (const f of [0.6, 0.5, 0.7, 0.4, 0.8]) {
        const p = S(onCircle(s.c, s.r * f, mid))
        cands.push([p[0] - size.w / 2, p[1] - size.h / 2])
      }
    }
    if (s.sweep !== undefined) {
      const mid = s.a0 + s.sweep / 2
      for (const ang of [0, 0.15, -0.15, 0.3, -0.3]) {
        const q = S(onCircle(s.c, s.r, mid + ang))
        const dir = unit(sub(q, S(s.c)))
        cands.push(around(q[0], q[1], size.w, size.h, dir[0], dir[1], 5))
      }
    } else if (s.kind === "circle") {
      const c = S(s.c)
      for (const a of [45, 135, -45, -135, 90, -90, 0, 180]) {
        const t = (a * Math.PI) / 180
        const dir = [Math.cos(t), -Math.sin(t)]
        const q = add(c, scale(dir, s.r * F.s))
        cands.push(around(q[0], q[1], size.w, size.h, dir[0], dir[1], 5))
      }
    }
    put(s.label, cands, { size, cls: cls2, role: s.role, own: null, key: keyed, anchor: s.ring ? S(centreOf(s.ring)) : S(s.c) })
  }
}

// The scene: one frame for every state (the union of their extents), the margins that the labels ask for, found by drawing every state until no label
// leaves the canvas; a label too wide for the room is wrapped narrower and the margins are found again.
function build(data, ctx) {
  const count = stateCount(data)
  const models = Array.from({ length: count }, (_, i) => modelOf(effectiveState(data, i)))
  const boxes = models.map(boxOf)
  const box = { x0: Math.min(...boxes.map((b) => b.x0)), x1: Math.max(...boxes.map((b) => b.x1)), y0: Math.min(...boxes.map((b) => b.y0)), y1: Math.max(...boxes.map((b) => b.y1)) }
  const bw = Math.max(box.x1 - box.x0, 1e-9)
  const bh = Math.max(box.y1 - box.y0, 1e-9)
  const W = ctx.width
  const cap = Math.round(Math.min(W * 1.05, 440))
  const m0 = ctx.lineH + 8
  let found = null
  for (const share of [0.36, 0.27, 0.2]) {
    const maxW = Math.max(Math.round(W * share), 64)
    const margins = { l: m0, r: m0, t: m0, b: m0 }
    const room = { l: Math.round(W * 0.42), r: Math.round(W * 0.42), t: Math.round(cap * 0.35), b: Math.round(cap * 0.35) }
    for (let round = 0; round < 10; round++) {
      const availW = Math.max(W - margins.l - margins.r, 60)
      const availH = Math.max(cap - margins.t - margins.b, 60)
      const s = Math.min(availW / bw, availH / bh)
      const ox = margins.l + (availW - bw * s) / 2
      const oy = margins.t + (availH - bh * s) / 2
      const F = { s, W, maxW, H: Math.round(margins.t + margins.b + bh * s), X: (x) => ox + (x - box.x0) * s, Y: (y) => oy + (box.y1 - y) * s }
      let over = { l: 0, r: 0, t: 0, b: 0 }
      let bad = false
      for (let i = 0; i < count; i++) {
        const scratch = { ...ctx, shapes: [], labels: [] }
        const sink = { bad: false }
        drawState(scratch, models[i], F, sink)
        bad = bad || sink.bad
        for (const l of scratch.labels) over = { l: Math.max(over.l, -l.x), r: Math.max(over.r, l.x + l.w - F.W), t: Math.max(over.t, -l.y), b: Math.max(over.b, l.y + l.h - F.H) }
      }
      const grow = ["l", "r", "t", "b"].filter((k) => over[k] > 0.5)
      if (grow.length === 0 && !bad) {
        found = F
        break
      }
      let moved = false
      for (const k of grow) {
        const next = Math.min(margins[k] + Math.ceil(over[k]) + 3, room[k])
        moved = moved || next > margins[k]
        margins[k] = next
      }
      if (grow.length === 0) {
        // a label found no free place: a little more room on every side
        for (const k of ["l", "r", "t", "b"]) {
          const next = Math.min(margins[k] + 6, room[k])
          moved = moved || next > margins[k]
          margins[k] = next
        }
      }
      if (!moved) break
    }
    if (found) break
  }
  if (!found) return { error: { path: "", message: "no room for the labels of the figure", code: "E-DIAGRAM-LAYOUT" } }
  drawState(ctx, models[Math.min(ctx.state, count - 1)], found, { bad: false })
  const eff = effectiveState(data, ctx.state)
  const out = finish(ctx, found.H, { states: count, state: ctx.state, op: eff.op_it ?? null })
  return out
}

export const layout = (data, opts) => run(data, opts, { schema, semantic, build })

// ---- description, printed ------------------------------------------------------------------------------------------------------------------------

function nameOfShape(eff, id) {
  const s = (eff.shapes ?? []).find((x) => x.id === id)
  if (!s) return id
  const model = modelOf({ ...eff, shapes: [s], marks: [], highlight: [] })
  return shapeName(model.shapes[0])
}

function shapeName(s) {
  if (s.kind === "polygon") return `${withArticle(polygonKind(s.ring)).toLowerCase()} ${s.text}`
  if (s.kind === "segment") return `il segmento ${s.text}`
  if (s.kind === "line") return `la retta ${s.text}`
  if (s.kind === "chord") return `la corda ${s.text}`
  if (s.kind === "height") return `l'altezza ${s.text}`
  if (s.kind === "circle") return `la circonferenza di centro ${s.centreName}`
  if (s.kind === "arc") return `l'arco ${s.major ? "maggiore " : ""}${s.text}`
  return `il settore circolare ${s.text}`
}

// what the voice says of a label: a formula as words (c^2 is «c al quadrato»)
const spoken = (text) => plain(String(text).replace(/\\sqrt\{([^{}]*)\}/g, " radice di $1 ").replace(/\^2(?![0-9])/g, " al quadrato").replace(/\^3(?![0-9])/g, " al cubo")).replace(/\s+/g, " ").trim()
const say = (label) => ` «${spoken(label)}»`

function describeState(data, i) {
  const eff = effectiveState(data, i)
  const model = modelOf(eff)
  const out = ["Una figura di geometria."]
  const sides = model.marks.filter((m) => m.kind === "side")
  const same = (a, b) => a === b || names(a).reverse().join("") === names(b).join("")
  const said = new Set() // the labelled side marks that a lone stroke says with itself
  for (const s of model.shapes) {
    let text
    if (s.kind === "polygon") text = `${withArticle(polygonKind(s.ring))} ${s.text}`
    else if (s.kind === "segment") text = `Il segmento ${s.text}`
    else if (s.kind === "line") text = `La retta ${s.text}`
    else if (s.kind === "chord") text = `La corda ${s.text}`
    else if (s.kind === "height") text = `L'altezza ${s.text} sulla base ${s.baseText}, ad angolo retto in ${names(s.text)[1]}`
    else if (s.kind === "circle") text = `La circonferenza di centro ${s.centreName}${s.through ? `, per il punto ${s.through}` : `, di raggio ${N.format(N.parse(String(eff.shapes[s.k].radius)))}`}`
    else if (s.kind === "arc") text = `L'arco ${s.major ? "maggiore " : ""}${s.text} della circonferenza di centro ${s.centreName}`
    else text = `Il settore circolare di centro ${s.centreName}, tra i punti ${names(s.text)[0]} e ${names(s.text)[1]}`
    if (s.dashed && s.kind !== "height") text += ["circle", "line", "chord"].includes(s.kind) ? ", tratteggiata" : ", tratteggiato"
    const own = ["segment", "chord", "height"].includes(s.kind) ? sides.find((m) => m.label && same(m.text, s.text)) : null
    if (own) said.add(own)
    const label = s.label ?? own?.label
    if (label) text += `, con la scritta${say(label)}`
    out.push(`${text}.`)
  }
  for (const m of sides) if (m.label && !said.has(m)) out.push(`Il segmento ${m.text}:${say(m.label)}.`)
  for (const t of [1, 2, 3]) {
    const group = sides.filter((m) => m.ticks === t).map((m) => m.text)
    if (group.length > 1) out.push(`Sono uguali i segmenti ${listIt(group)}.`)
  }
  const angles = model.marks.filter((m) => m.kind === "angle")
  for (const m of angles) {
    const base = m.right ? `L'angolo in ${m.vName} è retto` : `Un angolo in ${m.vName} (${m.text})`
    out.push(`${base}${m.label ? `:${say(m.label)}` : ""}.`)
  }
  for (const t of [1, 2, 3]) {
    const group = angles.filter((m) => m.arcs === t && !m.right).map((m) => `in ${m.vName}`)
    if (group.length > 1) out.push(`Sono uguali gli angoli ${listIt(group)}.`)
  }
  for (const m of model.marks) if (m.kind === "parallel") out.push(`I segmenti ${m.texts[0]} e ${m.texts[1]} sono paralleli.`)
  if (eff.highlight?.length) out.push(`In evidenza: ${eff.highlight.map((id) => nameOfShape(eff, id)).join(", ")}.`)
  return out.join(" ")
}

export function describe(data, ctx) {
  const single = ctx?.state
  const count = stateCount(data)
  const one = (i) => `${count > 1 ? `Passo ${i + 1}. ${data.states[i]?.op_it ? `${plain(data.states[i].op_it)}. ` : ""}` : ""}${describeState(data, i)}`
  if (single !== undefined || count === 1) return one(Math.min(single ?? 0, count - 1))
  return Array.from({ length: count }, (_, i) => one(i)).join(" ")
}

// Every string the state prints (L4); Ruby's printed() returns the same set.
export function printed(data, state = 0) {
  const eff = effectiveState(data, state)
  const out = new Set(drawnNames(eff))
  for (const item of [...(eff.shapes ?? []), ...(eff.marks ?? [])]) if (item.label_it) out.add(item.label_it)
  const op = data.states?.[state]?.op_it
  if (op) out.add(op)
  return out
}
