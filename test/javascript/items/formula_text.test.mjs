// The fields of a solution that hold a formula or words (D-432, items/formula_text.js): bare LaTeX becomes a formula; words, blanks, names, code and money stay as they are.
import "../../../app/javascript/lesson/test/setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

const { formulaNodes } = await import("items/formula_text")
const katex = (await import("katex")).default
const said = (text) => (formulaNodes(text) ?? []).map((node) => (node.t === "math" ? `<${node.v}>` : node.v)).join("")

test("a whole value written as LaTeX without dollars is one formula, and KaTeX draws it", () => {
  for (const tex of ["\\dfrac{14}{30} - \\dfrac{25}{30} = -\\dfrac{11}{30}", "16a^2-24a+9", "xy^2", "3ab^3 \\cdot 2a", "-18mn^3", "m^2 + mn", "\\text{mcm}(4, 6) = 12", "14\\pi", "m = 36{,}8 : 1{,}6 = 23", "3 \\cdot 10\\,000 = 30\\,000",
                     "\\begin{aligned}\\sqrt{3} &= \\sqrt[6]{3^{3}} \\\\ \\sqrt[3]{9} &= \\sqrt[6]{9^{2}}\\end{aligned}"]) {
    const nodes = formulaNodes(tex)
    assert.deepEqual(nodes?.map((node) => node.t), ["math"], tex)
    assert.ok(katex.renderToString(nodes[0].v, { throwOnError: true, strict: "ignore" }))
  }
})

test("a sentence keeps its words and gets only its formulas", () => {
  assert.equal(said("$x^2 = 32$ \\to pura"), "<x^2 = 32> <\\to> pura")
  assert.equal(said("2,8 x 10^4 kg, cioè 28000 kg"), "2,8 x <10^4> kg, cioè 28000 kg")
  assert.equal(said("4,7 x 10^-4, cioè 0,00047"), "4,7 x <10^{-4}>, cioè 0,00047")
})

test("an exponent of two digits is read whole", () => {
  assert.equal(said("2^10 = 1024"), "<2^{10} = 1024>")
})

test("a program, a cell and a pattern keep the ^ that is to be typed", () => {
  for (const code of ["r = x ^ 2", "=A1^2", "^[a-z]{2}", "a ^= b", "Dim r As Integer = x ^ 2"]) assert.equal(formulaNodes(code), null, code)
})

test("a step that starts with = or with an exponent, or has a space before one, is still a formula", () => {
  for (const tex of ["= \\dfrac{3}{4}", "= 2x^2 + 3", "^{235}U", "x ^2 + 1", "(a+b) ^2 = a^2 + 2ab + b^2", "2 \\cdot x ^ 2"]) {
    const nodes = formulaNodes(tex)
    assert.deepEqual(nodes?.map((node) => node.t), ["math"], tex)
    assert.ok(katex.renderToString(nodes[0].v, { throwOnError: true, strict: "ignore" }))
  }
})

test("what has no bare formula is left to the reader of the markup", () => {
  for (const text of ["perciò", "3 euro", "45 km/h", "x = 14", "-6(a-3) = -6a+18", "$x = \\frac{3}{4}$", "«Yo ___ mucho.»: leo", "Validi: voli_oggi, peso_max.", "Dim min As Integer = s \\ 60",
                      "=A4*\\$B\\$1", "[[code:x^2]]", "**verbo**", "", null]) assert.equal(formulaNodes(text), null, String(text))
})
