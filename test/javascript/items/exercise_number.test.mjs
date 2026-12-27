// The box of a number answer (D-445): an exercise that says itself how to answer is not told it twice, and the box keeps a name. Drawn over a tiny document.
import "../../../app/javascript/lesson/test/setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

class Node {
  constructor(tag) { this.tag = tag; this.attrs = {}; this.kids = []; this.listeners = {}; this.dataset = {}; this.text = "" }
  set className(v) { this.attrs.class = v }
  set textContent(v) { this.text = v }
  setAttribute(k, v) { this.attrs[k] = String(v) }
  appendChild(kid) { this.kids.push(kid); return kid }
  addEventListener() {}
  find(tag) { return this.tag === tag ? this : this.kids.map((k) => k.find?.(tag)).find(Boolean) }
}
globalThis.document = { createElement: (tag) => new Node(tag), createTextNode: (text) => ({ text }) }

const { render } = await import("items/number")
const { plainText } = await import("items/markup_parser")
const t = { number_label: "Scrivi il numero con le cifre.", number_integer_label: "Scrivi il numero intero con le cifre.", helper_keys: "Tasti", key_minus: "Meno", key_comma: "Virgola" }
const drawn = (part) => {
  const { element } = render({ component: "number", ...part }, { t })
  return { label: element.find("label")?.text, name: element.find("input").attrs["aria-label"], lang: element.find("input").attrs.lang }
}

test("the page's own line stands above the box, and names it, when the exercise says nothing about the form of the answer", () => {
  assert.deepEqual(drawn({ integer: true }), { label: t.number_integer_label, name: t.number_integer_label, lang: undefined })
  assert.deepEqual(drawn({}), { label: t.number_label, name: t.number_label, lang: undefined })
})

test("an exercise with its own line has that one only, and it is the name of the box, in its language", () => {
  assert.deepEqual(drawn({ integer: true, answer_format_it: "Scrivi l'**anno** con quattro cifre." }), { label: undefined, name: "Scrivi l'anno con quattro cifre.", lang: undefined })
  assert.deepEqual(drawn({ lang: "en", answer_format_en: "Write the year.", answer_format_it: "Scrivi l'anno." }), { label: undefined, name: "Write the year.", lang: "en" })
})

test("plainText is the words with no markup", () => {
  assert.equal(plainText("Usa **solo** [[code:x = 1]] e $2,5$ [[it:oggi]]"), "Usa solo x = 1 e 2,5 oggi")
  assert.equal(plainText(""), "")
})
