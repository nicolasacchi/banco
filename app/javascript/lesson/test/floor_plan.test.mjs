// floor_plan (D-420, round 14c): the browser side of test/fixtures/diagrams/types/floor_plan.json (the Ruby side is test/content/floor_plan_type_test.rb) and what
// vectors cannot say: names and keys, doors, lit pieces, a select figure that names only what it is given.
import "./setup.mjs"
import test from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const root = new URL("../../../../", import.meta.url)
const vectors = JSON.parse(readFileSync(new URL("test/fixtures/diagrams/types/floor_plan.json", root), "utf8")).vectors
const { validate } = await import("lesson/schema")
const { checkModule } = await import("lesson/diagrams/contract")
const registry = await import("lesson/diagrams/registry")
const mod = await import("lesson/diagrams/maps/floor_plan")
const WIDTHS = [290, 360, 738, 1250]
const SIZES = [18, 20, 26]
const lay = (data, over = {}) => mod.layout(data, { width: 360, fontPx: 20, subject: "english", state: 0, ...over })
const named = (name) => vectors.find((v) => v.name === name).data
const texts = (scene) => scene.labels.map((l) => l.text_it)
const apart = (p, q) => p.x + p.w <= q.x + 0.5 || q.x + q.w <= p.x + 0.5 || p.y + p.h <= q.y + 0.5 || q.y + q.h <= p.y + 0.5

test("the type is an available module of the maps family that keeps the contract", async () => {
  assert.equal(registry.STATUS.floor_plan, "available")
  assert.equal(registry.FAMILY.floor_plan, "maps")
  assert.equal(registry.HOME_PALETTE.floor_plan, undefined, "it draws in its lesson's palette")
  assert.equal(await registry.load("floor_plan"), mod)
  assert.deepEqual(checkModule(mod), [])
})

test("the schema and semantic columns: layout reports the first finding the file names", () => {
  for (const v of vectors) {
    const schemaErrors = validate(mod.schema, v.data)
    if (v.schema === "invalid") {
      assert.ok(schemaErrors, `${v.name} is refused by the schema`)
      continue
    }
    assert.equal(schemaErrors, null, `${v.name} passes the schema`)
    const out = lay(v.data, { subject: v.subject })
    if (v.semantic === "ok") assert.equal(out.error, undefined, `${v.name}: ${JSON.stringify(out.error)}`)
    else assert.deepEqual({ code: out.error?.code, path: out.error?.path }, v.semantic, `${v.name}: ${out.error?.message}`)
  }
})

test("the layout column: every good case is drawn at four widths and three text sizes, in every state, inside its width with no label over another", () => {
  for (const v of vectors) {
    if (v.schema !== "valid" || v.semantic !== "ok") continue
    assert.equal(v.layout, "ok", v.name)
    const count = Math.max(1, v.data.states?.length ?? 1)
    for (const width of WIDTHS) for (const fontPx of SIZES) for (let state = 0; state < count; state++) {
      const out = lay(v.data, { width, fontPx, state, subject: v.subject })
      assert.equal(out.error, undefined, `${v.name} ${width}px ${fontPx}px state ${state}: ${JSON.stringify(out.error)}`)
      assert.ok(out.height > 40 && out.width === width, `${v.name}: a scene`)
      for (const l of out.labels) assert.ok(l.x >= -0.5 && l.x + l.w <= width + 0.5, `${v.name} ${width}/${fontPx}: ${l.text_it} inside`)
    }
  }
})

test("the printed column: the same strings as Ruby, for the first and the last state", () => {
  for (const v of vectors) {
    if (v.schema !== "valid" || v.semantic !== "ok") continue
    assert.deepEqual([...mod.printed(v.data, 0)].sort(), v.printed, v.name)
    const last = (v.data.states?.length ?? 1) - 1
    if (v.printed_last) assert.deepEqual([...mod.printed(v.data, last)].sort(), v.printed_last, `${v.name} last`)
  }
})

test("the targets column: ids in reading order, boxes of at least 24 px and apart, neutral words, nothing that names a candidate in the select scene", () => {
  for (const v of vectors) {
    for (const [set, ids] of Object.entries(v.targets ?? {})) {
      for (const width of WIDTHS) for (const fontPx of SIZES) {
        const list = mod.targets(v.data, set, { width, fontPx, subject: v.subject })
        assert.deepEqual(list.map((t) => t.key), ids, `${v.name} ${set}`)
        for (const t of list) {
          assert.ok(t.bbox.w >= 24 && t.bbox.h >= 24 && t.bbox.x >= -0.5 && t.bbox.x + t.bbox.w <= width + 0.5, `${v.name} ${t.key} at ${width}/${fontPx}: ${JSON.stringify(t.bbox)}`)
          assert.match(t.neutral_it, /^\S+ \d+ di \d+$/, "no content in the words of a target")
        }
        for (let a = 0; a < list.length; a++) for (let b = a + 1; b < list.length; b++) assert.ok(apart(list[a].bbox, list[b].bbox), `${v.name} ${width}/${fontPx}: ${list[a].key} and ${list[b].key} overlap`)
      }
      const scene = lay(v.data, { mode: "select", set, subject: v.subject })
      assert.deepEqual(scene.targets.map((t) => t.target), ids.map((_, i) => `t${i + 1}`))
      assert.ok(!scene.shapes.some((s) => /(?:^| )(?:st|mk|fl)-/.test(s.cls ?? "") || /dg-fp-lit/.test(s.cls ?? "")), `${v.name}: a candidate carries a role or a light`)
      assert.ok(!scene.shapes.some((s) => s.key) && !scene.labels.some((l) => l.key || l.role), `${v.name}: no key and no role (they would name a part in the page)`)
      const given = new Set(v.data.given ?? [])
      const allowed = [...v.data.rooms, ...(v.data.items ?? [])].filter((x) => given.has(x.id)).map((x) => x.label_it)
      for (const x of [...v.data.rooms, ...(v.data.items ?? [])]) if (!given.has(x.id)) assert.ok(!texts(scene).includes(x.label_it), `${v.name}: the select scene names ${x.label_it}`)
      for (const t of texts(scene)) assert.ok(allowed.includes(t) || /^[A-L1-9]\d?$/.test(t), `${v.name}: ${t} in the select scene`)
    }
  }
})

test("names, and keys with a list when a name does not fit its place: the same plan at every width", () => {
  const data = named("floor-plan-four-by-four")
  const phone = lay(data, { width: 360 })
  const keys = texts(phone)
  assert.ok(keys.includes("A") && keys.includes("1"), "a key for a room and for an object")
  assert.equal(keys.filter((t) => t === "entrance hall").length, 1, "each name once, in the list under the plan")
  const wide = lay(data, { width: 1250 })
  assert.ok(texts(wide).includes("entrance hall") && !texts(wide).includes("A"), "names in the drawing on a wide page")
  const flat = lay(named("floor-plan-flat"), { width: 390, fontPx: 18 })
  assert.deepEqual(texts(flat).slice(0, 4), ["kitchen", "living room", "bedroom", "bathroom"], "a plan of three columns keeps its names on a phone")
})

test("a door is a gap in a wall with its swing: one path for each door, and the wall pieces beside it", () => {
  for (const name of ["floor-plan-flat", "floor-plan-l-shape", "floor-plan-four-by-four"]) {
    const data = named(name)
    const scene = lay(data, { width: 738 })
    assert.equal(scene.shapes.filter((s) => s.cls === "dg-fp-door").length, data.doors.length, name)
  }
  const none = lay(named("floor-plan-rooms-only"), { width: 738 })
  assert.equal(none.shapes.filter((s) => s.cls === "dg-fp-door").length, 0)
  const walls = none.shapes.filter((s) => s.cls === "dg-fp-wall").length
  assert.equal(walls, 3 * 2 + 2 + 2, "three rooms in a row: the top and bottom of each, the two ends, each shared wall once")
})

test("a lit piece has a thick outline and a tint besides its underlined name, a role fills its room, a lit room does not keep its role", () => {
  const data = named("floor-plan-flat")
  const first = lay(data, { state: 0 })
  assert.ok(!first.shapes.some((s) => /dg-fp-lit/.test(s.cls ?? "")), "nothing lit in the first state")
  const bed = lay(data, { state: 1 })
  assert.ok(bed.shapes.some((s) => s.cls === "dg-fp-lit-item"), "the bed has its plate")
  assert.ok(bed.labels.some((l) => l.text_it === "bed" && /dg-fp-lit-name/.test(l.cls)), "and its name underlined")
  assert.equal(bed.live, "In evidenza: bed.")
  const kitchen = lay(data, { state: 2 })
  assert.ok(kitchen.shapes.some((s) => s.cls === "dg-fp-lit"), "a lit room has its thick outline")
  assert.ok(kitchen.shapes.some((s) => s.cls === "dg-fp-fill-tint fl-highlight"), "and its tint")
  const roles = lay(named("floor-plan-roles"))
  assert.ok(roles.shapes.some((s) => s.cls === "dg-fp-fill mk-muted"), "a role fills a room")
  assert.ok(roles.shapes.some((s) => s.cls === "dg-fp-fill-tint fl-highlight"), "a tint role is the tint")
})

test("an object with no icon is a plain block; the keys of a figure with a given name are only those of the given ones", () => {
  const four = lay(named("floor-plan-four-by-four"), { width: 738 })
  assert.equal(four.shapes.filter((s) => s.cls === "dg-fp-block").length, 1, "the table")
  const given = lay(named("floor-plan-given-room"), { mode: "select", set: "rooms", width: 360 })
  assert.deepEqual(texts(given), ["kitchen"], "only the given room keeps its name")
})

test("the descriptions: the plan in words with its doors and lit pieces; a select figure names only what it is given and never which room is which", () => {
  const data = named("floor-plan-flat")
  const text = mod.describe(data, { state: 1 })
  assert.match(text, /^Passo 2\. The bed\. Pianta di 4 stanze\. kitchen, in alto a sinistra, con fridge\./)
  assert.match(text, /Porte: kitchen e living room; living room e bedroom; living room e l'esterno; living room e bathroom\./)
  assert.match(text, /In evidenza: bed\.$/)
  const select = mod.describe(named("floor-plan-given-room"), { mode: "select", set: "rooms" })
  assert.match(select, /^Una pianta di 4 stanze con 6 oggetti, senza i nomi: tocca una stanza\. Hanno il nome: kitchen\./)
  assert.ok(!/living room|bedroom|bathroom|sofa|fridge/.test(select), select)
})

test("the select figure the server serves draws as the stored one does, with its positional ids", () => {
  const served = JSON.parse(readFileSync(new URL("test/fixtures/lesson2/floor_plan_select.json", root), "utf8"))
  for (const [name, set] of [["floor-plan-given-room", "rooms"], ["floor-plan-given-items", "items"]]) {
    const scene = lay(served[name], { mode: "select", set })
    assert.equal(scene.error, undefined, `${name}: ${JSON.stringify(scene.error)}`)
    const stored = lay(named(name), { mode: "select", set })
    assert.deepEqual(scene.targets.map((t) => t.bbox), stored.targets.map((t) => t.bbox), `${name}: the same zones`)
    assert.deepEqual(texts(scene), texts(stored), `${name}: the same words`)
  }
})
