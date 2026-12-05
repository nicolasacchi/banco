// The picture first: a callout written before a figure is moved after it. The problem of a worked example is
// split into its lead word and the formula, so that the formula can be drawn as the big pair of member tiles.
import "./setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

const { visualFirst, isSplit, isPicture } = await import("lesson/cards")
const { splitProblem } = await import("lesson/blocks/example")
const { layout } = await import("lesson/diagrams/registry")

test("a callout before the first figure comes after it; other orders stay", () => {
  const callout = { type: "callout" }
  const diagram = { type: "diagram" }
  const text = { type: "text" }
  assert.deepEqual(visualFirst([callout, diagram, text]), [diagram, callout, text])
  assert.deepEqual(visualFirst([text, diagram, callout]), [text, diagram, callout])
  assert.deepEqual(visualFirst([text, callout, diagram]), [text, callout, diagram])
  assert.deepEqual(visualFirst([callout, text]), [callout, text])
})

test("a card of one text and one figure is split (the figure drawn first); with a check or a second text it is not", () => {
  const text = { type: "text" }
  const diagram = { type: "diagram" }
  const check = { type: "check" }
  assert.equal(isSplit([text, diagram]), true)
  assert.equal(isSplit([diagram, text]), true)
  assert.equal(isSplit([text, { type: "schema" }]), true)
  assert.equal(isSplit([text, diagram, check]), false)
  assert.equal(isSplit([text, text]), false)
  assert.equal(isSplit([diagram, check]), false)
})

// D-415: a `table` figure is text in rows, read in the order it was written; only a picture is drawn before its sentence.
test("a table figure written after its sentence stays after it: such a card is not split, and a callout before it does not move", () => {
  const text = { type: "text" }
  const callout = { type: "callout" }
  const tableFigure = { type: "schema", schema: { type: "table" } }
  const tableDiagram = { type: "diagram", diagram: { type: "table" } }
  const picture = { type: "diagram", diagram: { type: "balance" } }
  const flow = { type: "schema", schema: { type: "flow" } }
  assert.equal(isSplit([text, tableFigure]), false)
  assert.equal(isSplit([tableFigure, text]), false)
  assert.equal(isSplit([text, tableDiagram]), false)
  assert.equal(isSplit([text, picture]), true)
  assert.equal(isSplit([text, flow]), true)
  assert.deepEqual(visualFirst([callout, tableFigure, text]), [callout, tableFigure, text])
  assert.deepEqual(visualFirst([callout, picture, text]), [picture, callout, text])
  assert.equal(isPicture(tableFigure), false)
  assert.equal(isPicture(tableDiagram), false)
  assert.equal(isPicture(picture), true)
  assert.equal(isPicture(text), false)
})

// Round 13b (D-417), lesson 1237 card 4 (balance-sheet): the card as the lesson stores it, a text and then a `schema table` with its header and rows, is drawn text first
// at every width: it is not split, whatever else the figure carries. (The reviewer's shot of it was made before D-415; the current renderer draws it in the written order.)
test("a text followed by a schema table, as a lesson stores it, is not split", () => {
  const text = { n: 1, type: "text", text_it: "Ogni tipo di dato nasce da un documento.", line: 12 }
  const table = { n: 2, type: "schema", schema: { type: "table", alt_it: "Tabella con tre righe.", caption_it: "Il documento di origine di ogni dato.", header: ["Dato", "Dove lo trovi"], rows: [["Vendite", "Fatture"]] }, line: 14 }
  assert.equal(isSplit([text, table]), false)
  assert.equal(isSplit([table, text]), false)
  assert.deepEqual(visualFirst([text, table]), [text, table])
})

test("the problem of an example: the lead word and the equation", () => {
  assert.deepEqual(splitProblem("Risolvi $(x - 1)^2 = x^2 + 5$."), { lead: "Risolvi", tex: "(x - 1)^2 = x^2 + 5" })
  assert.deepEqual(splitProblem("$3x = 6$"), { lead: "", tex: "3x = 6" })
  assert.equal(splitProblem("Calcola $3 + 4$."), null)
  assert.equal(splitProblem("Un testo senza formule."), null)
})

test("the parts of an equation are drawn big: chips at least 1.3 times the body size when the figure is wide", () => {
  const data = { type: "equation_parts", alt_it: "L'equazione tre x meno sette uguale due divisa in pezzi.", parts: [{ tex: "3x", role: "left" }, { tex: "-7", role: "left" }, { tex: "=", role: "muted" }, { tex: "2", role: "right" }] }
  const scene = layout(data, { width: 800, fontPx: 20, subject: "math", state: 0, measure: (text, px) => ({ w: Math.round(String(text).length * px * 0.6), h: Math.round(px * 1.3) }) })
  assert.ok(!scene.error, scene.error?.message)
  const chip = scene.labels.find((l) => /dg-chiptext/.test(l.cls))
  assert.ok(chip.px >= 26, `chip text at ${chip.px}`)
})
