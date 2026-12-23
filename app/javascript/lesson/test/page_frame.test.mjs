import "./setup.mjs"
import test from "node:test"
import assert from "node:assert/strict"
import { install, uninstall } from "./fake_dom.mjs"

// The one function that makes the frame of a free page (D-429), driven as the browser drives it: the messages of the frame's window, a store of the
// device, and the block of a lesson and the page of a game as its two callers.
const { startFrame } = await import("lesson/page_frame")
const { makeEventQueue, outcomeOf, pageEvent } = await import("lesson/events")

const VIEW = { src: "https://pages.example.test/p/x/k1.1/", seed: 7, min_height: 640, owner: "student" }

function stand({ fill = false, view = VIEW, saved = null, storage } = {}) {
  const html = install()
  html.dataset.theme = "dark"
  html.dataset.size = "large"
  globalThis.MutationObserver = class { observe() {} disconnect() {} }
  const listeners = new Set()
  globalThis.window = { addEventListener: (_n, fn) => listeners.add(fn), removeEventListener: (_n, fn) => listeners.delete(fn) }
  const device = storage ?? { map: new Map(saved ? [["banco.page.student.math.game", JSON.stringify(saved)]] : []), getItem(k) { return this.map.get(k) ?? null }, setItem(k, v) { this.map.set(k, v) } }
  const place = document.body
  const sent = []
  const log = []
  const frame = startFrame({
    view, page: "math.game", title: "Un gioco", reduced: () => true, fill, storage: device,
    place: (iframe) => { iframe.style ??= {}; iframe.contentWindow = { postMessage: (m) => sent.push(m) }; place.append(iframe) },
    onReady: () => log.push("ready"), onEvent: (kind, data) => log.push([kind, data]), onFail: (limit) => log.push(["failed", limit])
  })
  const say = (data, source = frame.iframe.contentWindow) => [...listeners].forEach((fn) => fn({ source, data: { bridge: "banco-page/1", ...data } }))
  const end = () => { frame.close(); uninstall(); delete globalThis.MutationObserver }
  return { frame, say, sent, log, device, place, listeners, end }
}

// the stand-in elements have no `style`
const { Element } = await import("./fake_dom.mjs")
Object.defineProperty(Element.prototype, "style", { get() { return (this.styles ??= {}) }, set(value) { this.styles = value }, configurable: true })

test("the frame is sandboxed, gets what was saved and says how it is shown; a save is kept and nothing of it goes on", () => {
  const s = stand({ saved: { found: ["it"] } })
  const { iframe } = s.frame
  assert.equal(iframe.getAttribute("sandbox"), "allow-scripts")
  assert.equal(iframe.getAttribute("referrerpolicy"), "no-referrer")
  assert.equal(iframe.hasAttribute("credentialless"), true)
  s.say({ type: "ready", height: 500 }, { other: true })
  assert.deepEqual(s.log, [], "another window is not the frame")
  s.say({ type: "ready", height: 500 })
  s.say({ type: "ready", height: 500 })
  assert.deepEqual(s.log, ["ready"], "it starts once")
  assert.deepEqual(s.sent, [{ bridge: "banco-page/1", type: "init", seed: 7, level: 1, theme: "dark", size: "large", reduced_motion: true, visible: true, saved: { found: ["it"] }, fill: false }])
  assert.equal(iframe.style.height, "500px")
  s.say({ type: "save", data: { found: ["it", "fr"] } })
  s.say({ type: "event", kind: "done", data: { round: 1 } })
  assert.deepEqual(JSON.parse(s.device.map.get("banco.page.student.math.game")), { found: ["it", "fr"] })
  assert.deepEqual(s.log, ["ready", ["done", { round: 1 }]], "a save is told to nobody")
  s.end()
})

test("on its own page the frame keeps the size of its place, whatever the page asks", () => {
  const s = stand({ fill: true })
  s.say({ type: "ready", height: 900 })
  s.say({ type: "resize", height: 1200 })
  assert.equal(s.frame.iframe.style.height, undefined)
  assert.equal(s.sent[0].fill, true)
  assert.equal(s.sent[0].saved, null)
  s.end()
})

test("a device that refuses to store does not stop the page", () => {
  const s = stand({ storage: { getItem() { throw new Error("blocked") }, setItem() { throw new Error("full") } } })
  s.say({ type: "ready", height: 400 })
  assert.doesNotThrow(() => s.say({ type: "save", data: { a: 1 } }))
  s.say({ type: "event", kind: "interacted" })
  assert.equal(s.sent[0].saved, null)
  assert.deepEqual(s.log, ["ready", ["interacted", {}]])
  s.end()
})

test("a flood of refused messages takes the frame away, once, and nothing is heard after", () => {
  const s = stand()
  s.say({ type: "ready", height: 400 })
  for (let i = 0; i < 60; i++) s.say({ type: "navigate" })
  assert.deepEqual(s.log, ["ready", ["failed", "rejected"]])
  assert.equal(s.place.childElementCount, 0)
  assert.equal(s.listeners.size, 0)
  s.end()
})

// A queue whose server is the function `answer(events)`: what it was sent, event by event, as the letters of their data.
function queueWith(answer) {
  globalThis.window = { crypto: globalThis.crypto }
  const batches = []
  const queue = makeEventQueue({ url: "/events", delay: 1e6, send: async (_url, events) => { batches.push(events); return answer(events) } })
  const add = (...names) => names.forEach((name) => queue.push(pageEvent("page_event", { card: 8, block: 2, kind: "done", data: { name } })))
  const end = () => { queue.stop(); delete globalThis.window }
  return { queue, add, batches, end, names: () => batches.map((b) => b.map((e) => e.data?.name).join("")) }
}

test("the events leave in batches with an id each, and a batch that did not arrive comes back in front with the same ids", async () => {
  let up = false
  const { queue, batches, end } = queueWith(() => (up ? "taken" : "later"))
  queue.push(pageEvent("page_opened", { card: 8, block: 2, from: "games" }))
  await queue.flush()
  up = true
  queue.push(pageEvent("page_event", { card: 8, block: 2, from: "games", kind: "done", data: { round: 1 } }))
  await queue.flush()
  await queue.flush()
  assert.equal(batches.length, 2, "an empty queue sends nothing")
  const [opened, done] = batches[1]
  assert.deepEqual(batches[0], [opened])
  assert.match(opened.client_event_id, /^[A-Za-z0-9_-]{8,64}$/)
  assert.deepEqual({ ...opened, client_event_id: 0 }, { kind: "page_opened", card: 8, block: 2, from: "games", client_event_id: 0 })
  assert.deepEqual({ ...done, client_event_id: 0 }, { kind: "page_event", card: 8, block: 2, page_event: "done", data: { round: 1 }, from: "games", client_event_id: 0 })
  end()
})

test("a refused batch is sent again one event at a time: the good ones arrive, the bad one is dropped, and what follows leaves", async () => {
  const taken = []
  const s = queueWith((events) => {
    if (events.some((e) => e.data.name === "x")) return "refused"
    taken.push(...events.map((e) => e.data.name))
    return "taken"
  })
  s.add("a", "x", "b")
  await s.queue.flush()
  assert.deepEqual(s.names(), ["axb", "a", "x", "b"])
  s.add("c")
  await s.queue.flush()
  assert.deepEqual(taken, ["a", "b", "c"])
  assert.equal(s.names().at(-1), "c", "nothing of the refused batch is left")
  s.end()
})

test("the network goes away in the middle of a refused batch: what did not leave is kept, in order", async () => {
  let up = true
  const s = queueWith((events) => {
    if (events.length > 1 && up) return "refused"
    if (events[0].data.name === "b") up = false
    return up ? "taken" : "later"
  })
  s.add("a", "b", "c")
  await s.queue.flush()
  assert.deepEqual(s.names(), ["abc", "a", "b"])
  await s.queue.flush()
  assert.equal(s.names().at(-1), "bc")
  s.end()
})

test("an answer is final only when sending again cannot change it", async () => {
  const answer = (status, type = "application/json") => outcomeOf({ status, headers: new Headers({ "content-type": type }) })
  assert.equal(answer(200), "taken")
  for (const status of [400, 404, 413, 422]) assert.equal(answer(status), "refused", String(status))
  assert.equal(answer(400, "text/html"), "refused", "Rails has no page for a body it cannot read")
  for (const status of [0, 302, 401, 403, 408, 429, 500, 502, 503]) assert.equal(answer(status), "later", String(status))
  assert.equal(answer(200, "text/html"), "later", "a login page")
  assert.equal(answer(404, "text/plain"), "later", "a proxy with no app behind it")
  // the queue itself, over a fetch that fails: the event stays
  const { fetch, document } = globalThis
  globalThis.window = { crypto: globalThis.crypto }
  globalThis.document = { querySelector: () => null }
  let calls = 0
  globalThis.fetch = async () => { calls += 1; if (calls === 1) throw new TypeError("network"); return new Response("{}", { status: 200, headers: { "content-type": "application/json" } }) }
  const queue = makeEventQueue({ url: "/events", delay: 1e6 })
  queue.push(pageEvent("page_opened", { card: 8, block: 2 }))
  for (let i = 0; i < 3; i++) await queue.flush()
  assert.equal(calls, 2, "lost once, taken once, then nothing to send")
  const preview = makeEventQueue({ url: "", delay: 1e6 })
  preview.push(pageEvent("page_opened", { card: 8, block: 2 }))
  await preview.flush()
  assert.equal(calls, 2, "no address, nothing sent")
  for (const q of [queue, preview]) q.stop()
  globalThis.fetch = fetch
  globalThis.document = document
  delete globalThis.window
})
