// Round 13b (D-417): a ring's node holds its longest word. «Disinvestimento:» cannot wrap: when it is wider than the text area of the node (box minus padding and
// the number plate), the box grows to it instead of the text running to the border (lessons 975 and 616: 146 px in a 142 px area).
import "./setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

const chain = await import("lesson/diagrams/graph/chain")

const RING = (texts) => ({
  type: "chain",
  alt_it: "Un anello di fasi di un investimento: il denaro esce, il bene viene venduto, il denaro torna all'impresa e si può investire ancora una volta.",
  layout: "ring",
  nodes: texts.map((text_it, i) => ({ id: `n${i}`, kind: "stage", text_it })),
  links: texts.map((_, i) => ({ from: `n${i}`, to: `n${(i + 1) % texts.length}` }))
})
// a measure with fixed words: «Disinvestimento:» is 146 px wide, every other word 40 px, a line is the sum of its words; with a width the lines wrap
const WORDS = { "Disinvestimento:": 146 }
const measure = (text, px, maxW) => {
  const words = String(text).split(/\s+/).filter(Boolean).map((w) => WORDS[w] ?? 40)
  const lineH = Math.ceil(px * 1.4)
  if (!maxW) return { w: words.reduce((a, b) => a + b + 6, -6), h: lineH }
  let lines = 1
  let line = 0
  let widest = 0
  for (const w of words) {
    if (line > 0 && line + 6 + w > maxW) { widest = Math.max(widest, line); lines += 1; line = w } else line = line > 0 ? line + 6 + w : w
  }
  return { w: Math.min(maxW, Math.max(widest, line)), h: lines * lineH }
}
const lay = (data, over = {}) => chain.layout(data, { width: 1280, fontPx: 20, subject: "business", measure, ...over })

test("a ring node wider than its text area grows to hold its longest word, and the text keeps clear of the border", () => {
  const scene = lay(RING(["Denaro", "Disinvestimento: la vendita", "Investimento: il bene"]))
  assert.equal(scene.error, undefined, JSON.stringify(scene.error))
  const nodes = scene.shapes.filter((s) => /dg-chain-node/.test(s.cls ?? ""))
  assert.equal(nodes.length, 3)
  const text = scene.labels.find((l) => l.text_it === "Disinvestimento: la vendita")
  const box = nodes.find((n) => text.x >= n.x && text.x <= n.x + n.w && text.y >= n.y && text.y <= n.y + n.h)
  assert.ok(box.w > 200, `the box grew past the usual 200 px: ${box.w}`)
  assert.ok(box.x + box.w - (text.x + 146) >= 3, "the longest word ends at least 3 px inside the box")
  assert.ok(text.w >= 146, `the label is as wide as its word: ${text.w}`)
})

test("a ring whose words fit keeps its boxes as they were", () => {
  const scene = lay(RING(["Denaro", "Investimento: il bene", "Disinvestimento"]))
  assert.equal(scene.error, undefined)
  assert.deepEqual([...new Set(scene.shapes.filter((s) => /dg-chain-node/.test(s.cls ?? "")).map((s) => s.w))], [200])
})

test("a line or a fan keeps its boxes: only a ring grows", () => {
  const data = { ...RING(["Denaro", "Disinvestimento: la vendita", "Investimento: il bene"]), layout: "line", nodes: RING(["a", "b", "c"]).nodes.map((n, i) => ({ ...n, kind: "cause", text_it: ["Denaro", "Disinvestimento: la vendita", "Investimento: il bene"][i] })), links: [{ from: "n0", to: "n1" }, { from: "n1", to: "n2" }] }
  const scene = lay(data, { width: 390 })
  assert.equal(scene.error, undefined, JSON.stringify(scene.error))
  assert.equal(new Set(scene.shapes.filter((s) => /dg-chain-node/.test(s.cls ?? "")).map((s) => s.w)).size, 1)
})
