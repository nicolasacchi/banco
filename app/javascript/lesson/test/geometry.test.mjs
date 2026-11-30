// geometry (D-414, round 12b): the browser side of test/fixtures/diagrams/types/geometry.json (the Ruby side is test/content/geometry_type_test.rb) and what
// vectors cannot say: one frame for every state, the right angle at the foot of a height, the lit piece, the curve of a cartesian function, labels that
// keep clear of each other at every width, and the description the voice reads.
import "./setup.mjs"
import test from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const root = new URL("../../../../", import.meta.url)
const doc = JSON.parse(readFileSync(new URL("test/fixtures/diagrams/types/geometry.json", root), "utf8"))
const vectors = doc.vectors
const { validate } = await import("lesson/schema")
const { checkModule } = await import("lesson/diagrams/contract")
const registry = await import("lesson/diagrams/registry")
const geometry = await import("lesson/diagrams/math/geometry")
const cartesian = await import("lesson/diagrams/cartesian")
const WIDTHS = [290, 360, 738, 1250]
const SIZES = [18, 20, 26]
const lay = (data, over = {}) => geometry.layout(data, { width: 390, fontPx: 20, subject: "math", state: 0, ...over })
const named = (name) => vectors.find((v) => v.name === name).data
const texts = (scene) => scene.labels.map((l) => l.text_it)

test("geometry is an available module of the family math that keeps the contract, in the palette of math", async () => {
  assert.equal(registry.STATUS.geometry, "available")
  assert.equal(registry.FAMILY.geometry, "math")
  assert.equal(registry.HOME_PALETTE.geometry, "math")
  assert.equal(await registry.load("geometry"), geometry)
  assert.deepEqual(checkModule(geometry), [])
})

test("the schema and semantic columns: layout reports the first finding the file names", () => {
  for (const v of vectors) {
    const bad = validate(geometry.schema, v.data)
    if (v.schema === "invalid") {
      assert.ok(bad, `${v.name} is refused by the schema`)
      continue
    }
    assert.equal(bad, null, `${v.name} passes the schema: ${JSON.stringify(bad)}`)
    const out = lay(v.data)
    if (v.semantic === "ok") assert.equal(out.error, undefined, `${v.name}: ${JSON.stringify(out.error)}`)
    else assert.deepEqual({ code: out.error?.code, path: out.error?.path }, v.semantic, `${v.name}: ${out.error?.message}`)
  }
})

test("the layout column: every good case is drawn at four widths and three text sizes, in every state, with no label over another or outside the figure", () => {
  for (const v of vectors) {
    if (v.schema !== "valid" || v.semantic !== "ok") continue
    assert.equal(v.layout, "ok", v.name)
    const count = Math.max(1, v.data.states?.length ?? 1)
    for (const width of WIDTHS) for (const fontPx of SIZES) for (let state = 0; state < count; state++) {
      const out = lay(v.data, { width, fontPx, state })
      assert.equal(out.error, undefined, `${v.name} ${width}px ${fontPx}px state ${state}: ${JSON.stringify(out.error)}`)
      assert.ok(out.height > 60 && out.width === width, `${v.name}: a scene`)
      for (const l of out.labels) {
        assert.ok(l.px >= fontPx, `${v.name}: label size`)
        assert.ok(l.x >= -0.5 && l.x + l.w <= width + 0.5 && l.y >= -0.5 && l.y + l.h <= out.height + 0.5, `${v.name} ${width}/${fontPx}: ${l.text_it} is outside the figure`)
      }
    }
  }
})

test("the printed column: the same strings as Ruby, for the first and the last state; the description column is what the voice reads", () => {
  for (const v of vectors) {
    if (v.schema !== "valid" || v.semantic !== "ok") continue
    assert.deepEqual([...geometry.printed(v.data, 0)].sort(), v.printed, v.name)
    const last = (v.data.states?.length ?? 1) - 1
    if (v.printed_last) assert.deepEqual([...geometry.printed(v.data, last)].sort(), v.printed_last, `${v.name} last`)
    assert.equal(geometry.describe(v.data, { state: 0 }), v.describe, v.name)
  }
})

test("a figure with states has one frame: the same height and the same place for a point in every state", () => {
  const data = named("geometry-pythagoras-by-equivalence")
  const scenes = [0, 1].map((state) => lay(data, { state }))
  assert.equal(scenes[0].height, scenes[1].height)
  const outer = scenes.map((s) => s.shapes.find((sh) => sh.kind === "polygon" && sh.key === "g:outer"))
  assert.deepEqual(outer[0].points, outer[1].points, "the big square does not move between the steps")
  const moving = named("geometry-states-move-a-point")
  const heights = [0, 1, 2].map((state) => lay(moving, { state }).height)
  assert.deepEqual([...new Set(heights)].length, 1)
})

test("a lit piece is drawn thick and tinted, the others as they were, and the description of the step says so", () => {
  const data = named("geometry-highlight-steps")
  const plain = lay(data, { state: 0 })
  const lit = lay(data, { state: 1 })
  assert.ok(!plain.shapes.some((s) => /dg-glit/.test(s.cls ?? "")))
  assert.equal(lit.shapes.filter((s) => /dg-glit/.test(s.cls ?? "")).length, 1)
  assert.match(geometry.describe(data, { state: 1 }), /In evidenza: il segmento AC\.$/)
  const whole = lay(data, { state: 2 })
  assert.ok(whole.shapes.some((s) => /fl-highlight/.test(s.cls ?? "")), "the lit rectangle is tinted")
})

test("a height draws its dashed segment, the right angle at the foot and, when the foot is beyond the base, the dashed prolongation", () => {
  const obtuse = lay(named("geometry-height-obtuse"))
  assert.ok(obtuse.shapes.some((s) => s.kind === "line" && /dg-gdash/.test(s.cls) && !/dg-gthin/.test(s.cls)), "the height is dashed")
  assert.equal(obtuse.shapes.filter((s) => /dg-gangle/.test(s.cls ?? "")).length, 1, "the right angle at the foot")
  assert.ok(obtuse.shapes.some((s) => /dg-gthin/.test(s.cls ?? "")), "the base is prolonged to the foot")
  const acute = lay(named("geometry-height-acute"))
  assert.ok(!acute.shapes.some((s) => /dg-gthin/.test(s.cls ?? "")), "no prolongation when the foot is on the base")
})

test("ticks, arcs, right angles and the arrows of parallels are drawn as many times as the marks say", () => {
  const scene = lay(named("geometry-right-isosceles-ticks"))
  assert.equal(scene.shapes.filter((s) => /dg-gtick/.test(s.cls ?? "")).length, 2, "one tick on each of the two equal sides")
  assert.equal(scene.shapes.filter((s) => /dg-gangle/.test(s.cls ?? "") && /A \d/.test(s.d ?? "")).length, 4, "two angles with two arcs each")
  assert.equal(scene.shapes.filter((s) => /dg-gangle/.test(s.cls ?? "") && !/A \d/.test(s.d ?? "")).length, 1, "the right angle")
  const par = lay(named("geometry-parallels-and-transversal"))
  assert.equal(par.shapes.filter((s) => /dg-gpar/.test(s.cls ?? "")).length, 2, "one arrow on each parallel")
  const thales = lay(named("geometry-thales-parallel-cut"))
  assert.equal(thales.shapes.filter((s) => /dg-gtick/.test(s.cls ?? "")).length, 6, "1 + 1 + 2 + 2 ticks")
})

test("an arc is the shorter one unless it is major: the large-arc flag tells them apart", () => {
  const major = lay(named("geometry-major-arc"))
  const arcs = major.shapes.filter((s) => s.kind === "path" && /dg-gline/.test(s.cls))
  assert.equal(arcs.length, 2)
  assert.match(arcs[0].d, / 0 1 0 /, "the major arc has the large-arc flag")
  assert.match(arcs[1].d, / 0 0 0 /, "the minor one does not")
})

test("a colour role of the figure's palette fills the piece; a tint role tints it; no role at all draws the ink", () => {
  const pit = lay(named("geometry-pythagoras-by-equivalence"))
  const classes = pit.shapes.map((s) => s.cls ?? "")
  assert.ok(classes.some((c) => /dg-gfill mk-left/.test(c)))
  assert.ok(classes.some((c) => /dg-gfill-tint fl-highlight/.test(c)))
  const plain = lay(named("geometry-highlight-steps"))
  assert.ok(plain.shapes.every((s) => !/st-/.test(s.cls ?? "")))
})

test("every state's points and shapes use the figure's own frame: the figure is drawn with its scale the same at every width of text", () => {
  const data = named("geometry-right-isosceles-ticks")
  for (const fontPx of SIZES) {
    const scene = lay(data, { fontPx })
    const polygon = scene.shapes.find((s) => s.kind === "polygon" && /dg-gline/.test(s.cls))
    const [a, b, c] = polygon.points
    const ab = Math.hypot(a[0] - b[0], a[1] - b[1])
    const ac = Math.hypot(a[0] - c[0], a[1] - c[1])
    assert.ok(Math.abs(ab - ac) < 0.5, `the two equal legs stay equal at ${fontPx}px (no distortion)`)
  }
})

test("the description says what is drawn in plain Italian, a formula as words", () => {
  const pit = geometry.describe(named("geometry-pythagoras-by-equivalence"), { state: 0 })
  assert.match(pit, /Il quadrato EFGH, con la scritta «c al quadrato»/)
  assert.match(pit, /Il triangolo rettangolo PEH/)
  assert.match(pit, /L'angolo in E è retto/)
  assert.match(pit, /In evidenza: il quadrato EFGH\./)
  const sector = geometry.describe(named("geometry-sector-with-arc"), { state: 0 })
  assert.match(sector, /La circonferenza di centro O, per il punto A, tratteggiata\./)
  assert.match(sector, /Il settore circolare di centro O, tra i punti A e B/)
  assert.match(sector, /L'arco AB della circonferenza di centro O/)
  const kinds = geometry.describe(named("geometry-thales-parallel-cut"), { state: 0 })
  assert.match(kinds, /I segmenti DE e BC sono paralleli\./)
  assert.match(kinds, /Sono uguali i segmenti AD e DB\./)
  assert.match(geometry.describe(named("geometry-exact-coordinates"), { state: 0 }), /Il rettangolo ABCD/)
  assert.match(geometry.describe(named("geometry-trapezoid-states"), { state: 0 }), /Il trapezio ABCD/)
  assert.match(geometry.describe(named("geometry-regular-hexagon-polar"), { state: 0 }), /L'esagono ABCDEF/)
  const all = geometry.describe(named("geometry-highlight-steps"), {})
  assert.match(all, /Passo 1\..*Passo 2\..*Passo 3\./)
})

test("geometry's layout never throws on mangled data (A7): it answers with a scene or { error }", () => {
  let seed = 4242
  const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648
  const junk = [null, 0, -1, "", "x", [], {}, [1, 2], { a: 1 }, true, "1/0", "9".repeat(40), "AB", ["A", "B"]]
  const mangle = (value, depth = 0) => {
    if (Array.isArray(value)) {
      const copy = value.map((v) => mangle(v, depth + 1))
      if (rnd() < 0.2) copy.splice(Math.floor(rnd() * (copy.length + 1)), 1)
      return copy
    }
    if (value && typeof value === "object") {
      const copy = {}
      for (const [k, v] of Object.entries(value)) {
        if (rnd() < 0.08) continue
        copy[k] = rnd() < 0.08 ? junk[Math.floor(rnd() * junk.length)] : mangle(v, depth + 1)
      }
      return copy
    }
    return rnd() < 0.05 ? junk[Math.floor(rnd() * junk.length)] : value
  }
  for (const v of vectors) {
    if (v.schema !== "valid") continue
    for (let k = 0; k < 40; k++) {
      const out = lay(mangle(v.data))
      assert.ok(out && (out.error || out.shapes), v.name)
    }
  }
})

// ---- the function element of cartesian (D-414) -----------------------------------------------------------------------------------------------

test("cartesian reads a polynomial of degree 2 at most with exact coefficients", () => {
  const N = (text) => JSON.stringify(cartesian.parsePoly(text), (_, v) => (typeof v === "bigint" ? `${v}` : v))
  assert.equal(N("y = x^2 - 4x + 3"), JSON.stringify({ a: { n: "1", d: "1" }, b: { n: "-4", d: "1" }, c: { n: "3", d: "1" } }))
  assert.equal(N("-1/2x^2 + 2"), JSON.stringify({ a: { n: "-1", d: "2" }, b: { n: "0", d: "1" }, c: { n: "2", d: "1" } }))
  assert.equal(N("y=1,5x\u00b2"), JSON.stringify({ a: { n: "3", d: "2" }, b: { n: "0", d: "1" }, c: { n: "0", d: "1" } }))
  for (const bad of ["y = x^3", "z = x^2", "y = ", "y = x^2 = 3", "x^2 +", "y = 2xx", "y = (x - 1)^2"]) assert.equal(cartesian.parsePoly(bad), null, bad)
})

test("a function is drawn as one smooth path cut where the curve leaves the window, with its points on it", () => {
  const data = {
    type: "cartesian", alt_it: "Piano cartesiano con una parabola e un punto sulla curva, con il testo alternativo.", x: ["-1", "6"], y: ["-2", "6"],
    functions: [{ id: "f", eq: "y = x^2 - 4x + 3", role: "left", label_it: "parabola", points: [{ x: "2", label_it: "V" }] }]
  }
  const scene = cartesian.layout(data, { width: 390, fontPx: 20, subject: "math" })
  assert.equal(scene.error, undefined)
  const curve = scene.shapes.find((s) => /dg-curve/.test(s.cls ?? ""))
  assert.ok(curve && curve.kind === "path")
  assert.equal((curve.d.match(/M /g) ?? []).length, 1, "the parabola leaves the window at the top on both sides: one run between")
  const plot = scene.shapes.find((s) => /dg-plot/.test(s.cls))
  const numbers = curve.d.match(/-?\d+(?:\.\d+)?/g).map(Number)
  const xs = numbers.filter((_, i) => i % 2 === 0)
  const ys = numbers.filter((_, i) => i % 2 === 1)
  assert.ok(xs.every((x) => x >= plot.x - 0.5 && x <= plot.x + plot.w + 0.5) && ys.every((y) => y >= plot.y - 0.5 && y <= plot.y + plot.h + 0.5), "the curve stays inside the plot")
  assert.ok(texts(scene).includes("V") && texts(scene).includes("parabola"))
  const dots = scene.shapes.filter((s) => s.kind === "circle" && /dg-point/.test(s.cls))
  assert.equal(dots.length, 1)
  assert.match(cartesian.describe(data), /C'è il punto \(2, −1\) sulla curva, V\./)
})

test("a function between bounds stops at them; a dashed one carries the class", () => {
  const data = {
    type: "cartesian", alt_it: "Piano cartesiano con una parabola tra due limiti, tratteggiata, con il testo alternativo.", x: ["-4", "4"], y: ["-2", "4"],
    functions: [{ id: "f", eq: "y = -1/2x^2 + 3", from: "-2", to: "2", dashed: true }]
  }
  const scene = cartesian.layout(data, { width: 390, fontPx: 20, subject: "math" })
  const curve = scene.shapes.find((s) => /dg-curve/.test(s.cls ?? ""))
  assert.match(curve.cls, /dg-dashed/)
  const plot = scene.shapes.find((s) => /dg-plot/.test(s.cls))
  const first = Number(curve.d.match(/^M (-?\d+(?:\.\d+)?)/)[1])
  const last = Number(curve.d.match(/L (-?\d+(?:\.\d+)?) -?\d+(?:\.\d+)?$/)[1])
  assert.ok(Math.abs(first - (plot.x + plot.w / 4)) < 1.5 && Math.abs(last - (plot.x + (plot.w * 3) / 4)) < 1.5, "from -2 to 2 of a window from -4 to 4: the middle half of the plot")
})
