// A number and its unit stay on one line in an exercise (D-445): the pure cut of the text (items/number_units.js) and what the exercises' renderer reads of it.
import "../../../app/javascript/lesson/test/setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"
const { inline } = await import("items/markup_parser")
const { glueFormulas } = await import("items/formula_punct")
const { glueUnits, numberBefore, unitAfter } = await import("items/number_units")

const words = (nodes) => nodes.map((n) => (n.t === "nowrap" ? `[${words(n.children)}]` : n.t === "bold" ? `**${words(n.children)}**` : n.t === "math" ? `$${n.v}$` : n.v)).join("")
const cut = (text) => words(glueUnits(glueFormulas(inline(text), { before: numberBefore, after: unitAfter })))

test("a number is one piece with its unit, before or after it, and a long number with its own spaces", () => {
  const cases = {
    "Costa 12 € al chilo e il 35 % in più.": "Costa [12 €] al chilo e il [35 %] in più.",
    "Paga € 12,50 a 300 km/h, 5 °C, 12 €/kg.": "Paga [€ 12,50] a [300 km/h], [5 °C], [12 €/kg].",
    "1 500 000 km² e 25 000 persone": "[1 500 000 km²] e [25 000] persone",
    "tra 100 g e 2,5 kg (3 m²)": "tra [100 g] e [2,5 kg] ([3 m²])",
    "vale 20 euro": "vale [20 euro]",
    "**12** km di strada": "[**12** km] di strada"
  }
  for (const [text, wanted] of Object.entries(cases)) assert.equal(cut(text), wanted)
})

test("a formula keeps the unit beside it, with its mark, and the number before a formula that is only a unit", () => {
  assert.equal(cut("Pesa $2,5$ kg, poi basta."), "Pesa [$2,5$ kg,] poi basta.")
  assert.equal(cut("Misura 25 $m^2$."), "Misura [25 $m^2$.]")
  assert.equal(cut("Misura 25 $\\text{ km}$ in tutto"), "Misura [25 $\\text{ km}$] in tutto")
  assert.equal(cut("Vale $x$ e ($y$) come prima"), "Vale $x$ e [($y$)] come prima")
})

test("a number with no unit, a year, a date and a word are left as they are, and nothing is cut where nothing can break", () => {
  for (const text of ["5 mele e 3 anni", "nel 1914 e nel 1918", "il 5 maggio", "12% e 7", "4 l'anno", "x2 cm", "sono 5 (km)"]) assert.equal(cut(text), text)
})

test("the characters are the ones written: a copy gives the same text", () => {
  const text = "Da 1 000 a 2 000 € e **12** km, $3$ kg."
  assert.equal(cut(text).replace(/[[\]]/g, ""), text)
})
