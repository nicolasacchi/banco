// A decimal comma inside a formula (D-411): KaTeX draws `1,5` as «1, 5» (the comma is punctuation and takes a space after it), so the pages rewrite a comma
// between two digits to `{,}` before KaTeX, in an item (items/markup.js) and in a lesson (lesson/text.js). Pure rewrite, then the real KaTeX.
import "./setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

const { decimalCommas } = await import("items/decimal_comma")
const { default: katex } = await import("katex")

test("a comma between two digits becomes {,}", () => {
  assert.equal(decimalCommas("1,5"), "1{,}5")
  assert.equal(decimalCommas("6 \\cdot 2,5 = 15"), "6 \\cdot 2{,}5 = 15")
  assert.equal(decimalCommas("\\frac{3,25}{4}"), "\\frac{3{,}25}{4}")
  assert.equal(decimalCommas("12,5 + 0,75"), "12{,}5 + 0{,}75")
  assert.equal(decimalCommas("\\role{known}{1,5}"), "\\role{known}{1{,}5}")
})

test("a list, a comma with a space, a written {,} and a formula with no comma are left as they are", () => {
  assert.equal(decimalCommas("(2; 4)"), "(2; 4)")
  assert.equal(decimalCommas("1, 2"), "1, 2")
  assert.equal(decimalCommas("a,b"), "a,b")
  assert.equal(decimalCommas("1{,}5"), "1{,}5")
  assert.equal(decimalCommas("x + 2 = 9"), "x + 2 = 9")
})

test("\\ce{} and \\pu{} are left alone, the rest of the formula is not", () => {
  assert.equal(decimalCommas("\\ce{Na2O, 1,5 mol}"), "\\ce{Na2O, 1,5 mol}")
  assert.equal(decimalCommas("\\pu{1,5 mol}"), "\\pu{1,5 mol}")
  assert.equal(decimalCommas("\\ce{H2O} = 1,5"), "\\ce{H2O} = 1{,}5")
  assert.equal(decimalCommas("2,5 \\ce{{a}b,1,2} 3,5"), "2{,}5 \\ce{{a}b,1,2} 3{,}5")
})

test("KaTeX draws the rewritten decimal as one number, the bare comma as punctuation with a space after it", () => {
  const html = (tex) => katex.renderToString(tex, { strict: "ignore", output: "html" })
  const spaced = /mpunct">[,;]<\/span><span class="mspace"/ // the punctuation and the gap KaTeX puts after it
  assert.match(html("1,5"), spaced)
  assert.doesNotMatch(html(decimalCommas("1,5")), spaced)
  assert.doesNotMatch(html(decimalCommas("6 \\cdot 2,5 = 15")), spaced)
  assert.match(html(decimalCommas("(2; 4)")), spaced) // the list is drawn as it was: «;» is punctuation with its space
  assert.match(html(decimalCommas("1, 2")), spaced)
})

// ---- the two renderers hand KaTeX the rewritten formula (a recording stand-in for katex.render, a minimal DOM) ------------------------------------

class Fake {
  constructor(tag) { this.tag = tag; this.attrs = {}; this.children = []; this.own = "" }
  set className(v) { this.attrs.class = v }
  get className() { return this.attrs.class ?? "" }
  set textContent(v) { this.children = []; this.own = String(v) }
  get textContent() { return this.own + this.children.map((c) => c.textContent).join("") }
  setAttribute(name, value) { this.attrs[name] = String(value) }
  getAttribute(name) { return this.attrs[name] ?? null }
  appendChild(child) {
    if (child instanceof Fake && child.tag === "#fragment") { for (const c of child.children) this.appendChild(c); child.children = []; return child }
    this.children.push(child)
    return child
  }
  append(...nodes) { for (const node of nodes) this.appendChild(node) }
}

function drawn(draw) {
  const real = katex.render
  const seen = []
  katex.render = (tex) => { seen.push(tex) }
  globalThis.document = {
    createElement: (tag) => new Fake(tag),
    createElementNS: (_ns, tag) => new Fake(tag),
    createDocumentFragment: () => new Fake("#fragment"),
    createTextNode: (text) => ({ nodeType: 3, textContent: String(text) })
  }
  globalThis.window = {}
  try { draw(); return seen } finally { katex.render = real; delete globalThis.document; delete globalThis.window }
}

test("an item's formula and a lesson's formula reach KaTeX with {,} for a bare decimal comma", async () => {
  const markup = await import("items/markup")
  const { renderRich } = await import("lesson/text")
  const item = drawn(() => markup.renderInline("Quanto fa $6 \\cdot 2,5$? E $(2; 4)$?", new Fake("p")))
  assert.deepEqual(item, ["6 \\cdot 2{,}5", "(2; 4)"])
  const lesson = drawn(() => renderRich("Vale $1,5$ e $(2; 4)$, non $1, 2$.", { subject: "history", t: {} }))
  assert.deepEqual(lesson, ["1{,}5", "(2; 4)", "1, 2"])
  const maths = drawn(() => renderRich("Vale $1,5$.", { subject: "math", t: {} }))
  assert.deepEqual(maths, ["\\role{known}{1{,}5}"])
})
