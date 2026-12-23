// A matching with as many answers as rows (D-411, «nessuna resta fuori»): the label over the rows and the help's second line say that none is left over; with one
// answer more (n+1) they say that one is, and a classification (reuse_right) keeps its own wording. The template runs here on a small stand-in for the document.
import "../../../app/javascript/lesson/test/setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

class Node {
  constructor(tag) {
    this.tag = tag; this.attrs = {}; this.children = []; this.own = ""; this.listeners = {}; this.parent = null; this.value = ""; this.dataset = {}
    const node = this
    this.classList = {
      list: () => node.className.split(/\s+/).filter(Boolean),
      add: (name) => { if (!node.classList.contains(name)) node.className = [...node.classList.list(), name].join(" ") },
      remove: (name) => { node.className = node.classList.list().filter((n) => n !== name).join(" ") },
      contains: (name) => node.classList.list().includes(name)
    }
  }
  set className(v) { this.attrs.class = v }
  get className() { return this.attrs.class ?? "" }
  set textContent(v) { this.children = []; this.own = String(v) }
  get textContent() { return this.own + this.children.map((c) => c.textContent).join("") }
  setAttribute(name, value) { this.attrs[name] = String(value) }
  getAttribute(name) { return this.attrs[name] ?? null }
  removeAttribute(name) { delete this.attrs[name] }
  appendChild(child) {
    if (child instanceof Node) child.parent = this
    this.children.push(child)
    return child
  }
  addEventListener(name, fn) { (this.listeners[name] ??= []).push(fn) }
  all(pred, out = []) {
    for (const child of this.children) if (child instanceof Node) { if (pred(child)) out.push(child); child.all(pred, out) }
    return out
  }
  hint() { return this.all((n) => n.className === "hint")[0]?.textContent }
  get options() { return this.children.filter((c) => c.tag === "option") }
}
globalThis.document = {
  createElement: (tag) => new Node(tag),
  createTextNode: (text) => ({ nodeType: 3, textContent: String(text) }),
  createDocumentFragment: () => new Node("#fragment")
}

const { render: matching } = await import("items/matching")
const { helpSections } = await import("items/help_sections")

const t = {
  matching_label: "Abbina: una resta fuori.", matching_exact_label: "Abbina: nessuna resta fuori.", matching_reuse_label: "Classifica.", matching_blank: "—", missing: "Manca"
}
const rows = (n, prefix) => Array.from({ length: n }, (_, i) => ({ id: `${prefix}${i + 1}`, text: `${prefix} ${i + 1}` }))
const part = (left, right, extra = {}) => ({ component: "matching", left: rows(left, "l"), right: rows(right, "r"), ...extra })
const label = (p) => matching(p, { t }).element.hint()

test("with as many answers as rows the label says that none is left over", () => {
  assert.equal(label(part(4, 4)), "Abbina: nessuna resta fuori.")
})

test("with one answer more the label says that one is left over", () => {
  assert.equal(label(part(4, 5)), "Abbina: una resta fuori.")
})

test("a classification keeps its own label whatever the sizes", () => {
  assert.equal(label(part(4, 4, { reuse_right: true })), "Classifica.")
  assert.equal(label(part(6, 3, { reuse_right: true })), "Classifica.")
})

test("a locale without the exact label falls back to the usual one", () => {
  const { matching_exact_label: _drop, ...older } = t
  assert.equal(matching(part(4, 4), { t: older }).element.hint(), "Abbina: una resta fuori.")
})

test("the help's second line follows the same rule", () => {
  const help = {
    common: ["Premi Invia."], matching: ["Un menu.", "Una avanza."], matching_exact: ["Un menu.", "Nessuna avanza."], matching_reuse: ["Più voci."], component_names: {}
  }
  const lines = (item) => helpSections(item, { help }).flatMap((s) => s.lines)
  assert.ok(lines({ component: "matching", left: rows(4, "l"), right: rows(4, "r") }).includes("Nessuna avanza."))
  assert.ok(lines({ component: "matching", left: rows(4, "l"), right: rows(5, "r") }).includes("Una avanza."))
  assert.ok(lines({ component: "matching", left: rows(4, "l"), right: rows(4, "r"), reuse_right: true }).includes("Più voci."))
})
