// One table of messages for the three that must agree (D-429): the kit (what a page may send), the guard of the app (what the page around it
// takes) and the host of the validation. A message the kit sends and the guard refuses is lost without a word, and 51 of them take the page away.
import { registerHooks } from "node:module"
import test from "node:test"
import assert from "node:assert/strict"

const GUARD = new URL("../../../app/javascript/lesson/free_page.js", import.meta.url).href
registerHooks({ resolve: (spec, context, next) => (spec === "./free-page.mjs" ? { url: GUARD, format: "module", shortCircuit: true } : next(spec, context)) })

const nest = (levels) => { let data = {}; for (let i = 1; i < levels; i++) data = { a: data }; return data }
const HALF = "a\ud83d"
// name, type, data; kit: "sent" as it is, "cut" (the event goes without its data) or "kept" (nothing goes, and save() says false); then the word of the
// guard and of the host about the same message sent by hand.
const CASES = [
  ["a small event", "event", { turn: 3 }, "sent", "ok"],
  ["an event of 1 KB", "event", { text: "x".repeat(1013) }, "sent", "ok"],
  ["an event one byte over", "event", { text: "x".repeat(1014) }, "cut", "event_size"],
  ["600 letters of two bytes in an event", "event", { text: "è".repeat(600) }, "cut", "event_size"],
  ["an event of 15 levels", "event", nest(15), "sent", "ok"],
  ["an event of 16 levels", "event", nest(16), "cut", "unreadable"],
  ["half an emoji in an event", "event", { text: HALF }, "cut", "unreadable"],
  ["half an emoji in a key of an event", "event", { [HALF]: 1 }, "cut", "unreadable"],
  ["a small save", "save", { found: ["it"] }, "sent", "ok"],
  ["a save of 4 KB", "save", { text: "x".repeat(4085) }, "sent", "ok"],
  ["a save of 4 KB in letters of two bytes", "save", { text: "è".repeat(2042) }, "sent", "ok"],
  ["a save far too large", "save", { text: "è".repeat(2300) }, "kept", "size"],
  ["a save of 40 levels: it never reaches the server", "save", nest(40), "sent", "ok"],
  ["half an emoji in a save", "save", { text: HALF }, "sent", "ok"],
  ["a list instead of an object", "save", [1], "kept", "save"]
]
const messageOf = (type, data) => (type === "event" ? { type, kind: "done", data } : { type, data })

let copies = 0
async function kit() {
  const sent = []
  const listeners = {}
  const parent = { postMessage: (m) => sent.push(structuredClone(m)) }
  globalThis.window = { parent, addEventListener: (type, fn) => { listeners[type] = fn }, setTimeout, clearTimeout, requestAnimationFrame() {}, cancelAnimationFrame() {} }
  globalThis.document = { body: { scrollHeight: 500 }, documentElement: { scrollHeight: 900, setAttribute() {} } }
  globalThis.ResizeObserver = class { observe() {} }
  const { banco } = await import(`../../../lib/pages_kit/1.1/bridge.mjs?m${copies++}`)
  const ready = banco.init()
  listeners.message({ source: parent, data: { bridge: "banco-page/1", type: "init", seed: 1, theme: "cream", size: "normal", visible: true } })
  await ready
  sent.length = 0
  return { banco, sent }
}
async function host() {
  let hear
  const frame = { postMessage() {} }
  globalThis.location = { search: "" }
  globalThis.window = { addEventListener: (_type, fn) => { hear = fn } }
  globalThis.document = {
    getElementById: () => ({ dataset: { src: "about:blank" }, appendChild() {} }),
    createElement: () => ({ setAttribute() {}, addEventListener() {}, style: {}, contentWindow: frame })
  }
  await import(`../../../lib/harness/page_host.mjs?m${copies++}`)
  const { log } = globalThis.window.bancoPageHost
  return { log, hear: (data) => hear({ source: frame, data: { bridge: "banco-page/1", ...data } }) }
}
const { makeGuard } = await import(GUARD)
const verdict = (data) => {
  const frame = {}
  const said = makeGuard().decide({ source: frame, data: { bridge: "banco-page/1", ...data } }, frame, 0)
  return said.ok ? "ok" : said.reason
}

for (const [name, type, data, sent, word] of CASES) {
  test(`${name}: kit ${sent}, guard and validation ${word}`, async (t) => {
    t.mock.method(console, "error", () => {})
    const page = await kit()
    const answer = type === "event" ? page.banco.event("done", data) : page.banco.save(data)
    if (type === "save") assert.equal(answer, sent === "sent")
    assert.deepEqual(page.sent.map((m) => m.data), sent === "kept" ? [] : [sent === "cut" ? {} : data])
    page.sent.forEach((m) => assert.equal(verdict(m), "ok", "what the kit sends is taken"))

    const raw = messageOf(type, data)
    assert.equal(verdict(raw), word)
    const { log, hear } = await host()
    hear(raw)
    assert.deepEqual(log.rejected, word === "ok" ? [] : [word])
  })
}

test("data that is no JSON is left out of the event too", async () => {
  const { banco, sent } = await kit()
  const round = {}
  round.again = round
  banco.event("done", round)
  banco.event("done", { n: 1n })
  banco.event("done", () => {})
  assert.deepEqual(sent.map((m) => [m.type, m.kind, m.data]), Array(3).fill(["event", "done", {}]))
})

test("the validation refuses a flood and an unknown message like the app, and hears the fallback", async () => {
  const { log, hear } = await host()
  for (let i = 0; i < 25; i++) hear({ type: "resize", height: 300 })
  assert.deepEqual(log.rejected, Array(5).fill("rate"))
  const calm = await host()
  calm.hear({ type: "navigate" })
  assert.deepEqual([calm.log.rejected, calm.log.fallback], [["shape"], false])
  calm.hear({ type: "event", kind: "interacted", data: { fallback: true } })
  assert.equal(calm.log.fallback, true)
})
