import "./setup.mjs"
import test from "node:test"
import assert from "node:assert/strict"

const { makeGuard, makeWatchdog, clampHeight, initMessage, readSaved, writeSaved, BRIDGE, LIMITS } = await import("lesson/free_page")

const frame = { id: "frame" }
const message = (data, source = frame) => ({ source, data: { bridge: BRIDGE, ...data } })

test("the guard accepts only the frame's own, well formed, known messages", () => {
  const guard = makeGuard()
  assert.equal(guard.decide(message({ type: "ready", height: 300 }), frame, 0).ok, true)
  assert.equal(guard.decide(message({ type: "ready" }, { id: "other" }), frame, 0).reason, "source")
  assert.equal(guard.decide(message({ type: "ready" }, null), frame, 0).reason, "source")
  assert.equal(guard.decide({ source: frame, data: { type: "ready" } }, frame, 0).reason, "shape")
  assert.equal(guard.decide({ source: frame, data: "ready" }, frame, 0).reason, "shape")
  assert.equal(guard.decide(message({ type: "navigate" }), frame, 0).reason, "shape")
  assert.equal(guard.decide(message({ type: "error", message: "x".repeat(2100) }), frame, 0).reason, "size")
  assert.equal(guard.decide(message({ type: "event", kind: "won" }), frame, 0).reason, "kind")
  assert.equal(guard.decide(message({ type: "event", kind: "done", data: { text: "x".repeat(1100) } }), frame, 0).reason, "event_size")
  assert.equal(guard.decide(message({ type: "event", kind: "interacted", data: { a: 1 } }), frame, 0).ok, true)
  assert.equal(guard.rejected, 6, "a message from another source is not counted: it is not the page's")
})

test("the guard limits the rate to 20 a second and 300 in any 10 minutes", () => {
  const guard = makeGuard()
  let accepted = 0
  for (let i = 0; i < 40; i++) if (guard.decide(message({ type: "resize", height: 200 }), frame, 100).ok) accepted += 1
  assert.equal(accepted, LIMITS.perSecond)
  assert.equal(guard.rejected, 20)
  assert.equal(guard.decide(message({ type: "resize", height: 200 }), frame, 1200).ok, true, "a new second")
  const busy = makeGuard()
  let total = 0
  for (let t = 0; t < 340; t++) if (busy.decide(message({ type: "resize", height: 200 }), frame, t * 1000).ok) total += 1
  assert.equal(total, LIMITS.perWindow)
  assert.equal(busy.decide(message({ type: "resize" }), frame, 599000).reason, "window")
  assert.equal(busy.decide(message({ type: "resize" }), frame, 600000).ok, true, "the first one is ten minutes old: there is room for one")
  assert.equal(busy.decide(message({ type: "resize" }), frame, 600500).reason, "window", "and for one only")
  const calm = makeGuard()
  for (let t = 0; t < 900; t++) assert.equal(calm.decide(message({ type: "event", kind: "done" }), frame, t * 2001).ok, true, "a long game that speaks every two seconds is never refused")
  assert.equal(calm.rejected, 0)
})

test("a save is one object in a message of at most 4400 bytes, twice what the others may hold", () => {
  const guard = makeGuard()
  const text = (n) => "x".repeat(n)
  assert.equal(guard.decide(message({ type: "save", data: { found: text(4096 - '{"found":""}'.length) } }), frame, 0).ok, true, "4 KB of JSON fits")
  assert.equal(guard.decide(message({ type: "save", data: { found: text(4400) } }), frame, 0).reason, "size")
  assert.equal(guard.decide(message({ type: "event", kind: "done", data: { found: text(3000) } }), frame, 0).reason, "size", "an event keeps its own limit")
  for (const data of [undefined, null, "a", 3, ["a"]]) assert.equal(guard.decide(message({ type: "save", data }), frame, 0).reason, "save")
})

test("the sizes are bytes of UTF-8, as the server counts them", () => {
  const guard = makeGuard()
  const done = (data) => guard.decide(message({ type: "event", kind: "done", data }), frame, 0)
  assert.equal(done({ text: "è".repeat(600) }).reason, "event_size", "600 letters are 1200 bytes")
  assert.equal(done({ text: "è".repeat(500) }).ok, true)
  assert.equal(guard.decide(message({ type: "error", message: "è".repeat(1100) }), frame, 0).reason, "size")
  assert.equal(guard.decide(message({ type: "save", data: { text: "è".repeat(2300) } }), frame, 0).reason, "size")
})

test("what the server could not read is refused: a deep nest, half of a surrogate pair in a text or in a name", () => {
  const guard = makeGuard()
  const nest = (levels) => { let data = {}; for (let i = 1; i < levels; i++) data = { a: data }; return data }
  const done = (data) => guard.decide(message({ type: "event", kind: "done", data }), frame, 0)
  assert.equal(done(nest(LIMITS.maxDepth - 1)).ok, true, "the message is a level too")
  assert.equal(done(nest(LIMITS.maxDepth)).reason, "unreadable")
  assert.equal(done(nest(120)).reason, "unreadable")
  assert.equal(done({ text: "a\ud83d" }).reason, "unreadable")
  assert.equal(done({ list: ["\ude00"] }).reason, "unreadable")
  assert.equal(done({ ["\ud83d"]: 1 }).reason, "unreadable")
  assert.equal(done({ text: "\u{1f600} \\ud83d" }).ok, true, "a whole pair, and a text that only looks like an escape")
  assert.equal(guard.decide(message({ type: "save", data: { text: "a\ud83d", deep: nest(40) } }), frame, 0).ok, true, "a save stays on the device")
})

function store(entries = {}) {
  const map = new Map(Object.entries(entries))
  return { map, getItem: (k) => map.get(k) ?? null, setItem: (k, v) => map.set(k, v) }
}

test("what a page saves is under the student's key and the page's, and only they read it", () => {
  const device = store()
  assert.equal(writeSaved(device, "student", "geography.globe", { found: ["it"] }), true)
  assert.deepEqual([...device.map.keys()], ["banco.page.student.geography.globe"])
  assert.deepEqual(readSaved(device, "student", "geography.globe"), { found: ["it"] })
  assert.equal(readSaved(device, "prova-1", "geography.globe"), null, "another student on the same device")
  assert.equal(readSaved(device, "student", "chemistry.lab"), null, "another page")
  writeSaved(device, "student", "geography.globe", { found: [] })
  assert.deepEqual(readSaved(device, "student", "geography.globe"), { found: [] }, "the last one replaces")
  assert.equal(writeSaved(device, undefined, "geography.globe", { a: 1 }), false, "no owner, nothing kept")
  assert.equal(readSaved(store({ "banco.page.undefined.geography.globe": "{}" }), undefined, "geography.globe"), null)
})

test("a store that throws, is missing or holds something else is a page that starts from nothing", () => {
  const broken = { getItem() { throw new Error("blocked") }, setItem() { throw new Error("full") } }
  assert.equal(readSaved(broken, "student", "math.x"), null)
  assert.equal(writeSaved(broken, "student", "math.x", { a: 1 }), false)
  assert.equal(readSaved(null, "student", "math.x"), null)
  assert.equal(writeSaved(null, "student", "math.x", { a: 1 }), false)
  for (const text of ["{", "[1]", "3", "null"]) assert.equal(readSaved(store({ "banco.page.student.math.x": text }), "student", "math.x"), null, text)
})

test("heights are clamped to 160 to 2400", () => {
  assert.equal(clampHeight(10), 160)
  assert.equal(clampHeight(99999), 2400)
  assert.equal(clampHeight(321.4), 321)
  assert.equal(clampHeight("x"), 160)
  assert.equal(clampHeight(undefined), 160)
})

function timers() {
  const pending = []
  return {
    setTimer: (fn, ms) => { const t = { fn, ms, live: true }; pending.push(t); return t },
    clearTimer: (t) => { if (t) t.live = false },
    fire: (ms) => pending.filter((t) => t.live && t.ms === ms).forEach((t) => { t.live = false; t.fn() }),
    live: () => pending.filter((t) => t.live).map((t) => t.ms)
  }
}

test("the watchdog: no load within 30 s, no ready within 8 s of load, a second load, a flood of rejected messages", () => {
  const cases = [
    ["load", (dog, clock) => clock.fire(LIMITS.loadMs)],
    ["ready", (dog, clock) => { dog.loaded(); clock.fire(LIMITS.readyMs) }],
    ["navigated", (dog) => { dog.loaded(); dog.ready(); dog.loaded() }],
    ["rejected", (dog) => { dog.loaded(); dog.ready(); dog.rejected(LIMITS.rejectedMax + 1) }]
  ]
  for (const [limit, act] of cases) {
    const clock = timers()
    const failed = []
    const dog = makeWatchdog({ onFail: (l) => failed.push(l), setTimer: clock.setTimer, clearTimer: clock.clearTimer })
    act(dog, clock)
    assert.deepEqual(failed, [ limit ], limit)
    dog.loaded()
    clock.fire(LIMITS.readyMs)
    assert.deepEqual(failed, [ limit ], `${limit}: it fails once`)
  }
})

test("a page that starts in time is left alone; the timers stop at ready and at stop()", () => {
  const clock = timers()
  const failed = []
  const dog = makeWatchdog({ onFail: (l) => failed.push(l), setTimer: clock.setTimer, clearTimer: clock.clearTimer })
  assert.deepEqual(clock.live(), [ LIMITS.loadMs ])
  dog.loaded()
  assert.deepEqual(clock.live(), [ LIMITS.readyMs ], "the load timer is replaced by the ready timer")
  dog.ready()
  assert.deepEqual(clock.live(), [])
  dog.rejected(LIMITS.rejectedMax)
  assert.deepEqual(failed, [])
  dog.stop()
  dog.loaded()
  assert.deepEqual(failed, [], "a stopped watchdog never fails")
})

test("a page that says it is ready before its frame has loaded (Firefox) is left alone, and still fails when the frame navigates away", () => {
  const clock = timers()
  const failed = []
  const dog = makeWatchdog({ onFail: (l) => failed.push(l), setTimer: clock.setTimer, clearTimer: clock.clearTimer })
  dog.ready()
  dog.loaded()
  assert.deepEqual(clock.live(), [], "no timer waits for a ready that has come")
  dog.loaded()
  assert.deepEqual(failed, [ "navigated" ])
})

test("init carries the seed, the level and the preferences, and nothing about the student", () => {
  const m = initMessage({ seed: 314159265, theme: "dark", size: "large", reduced: 1, visible: true })
  assert.deepEqual(Object.keys(m).sort(), ["bridge", "fill", "level", "reduced_motion", "saved", "seed", "size", "theme", "type", "visible"])
  assert.equal(m.saved, null)
  assert.equal(m.fill, false)
  assert.deepEqual(initMessage({ seed: 1, saved: { a: 1 }, fill: true }).saved, { a: 1 })
  assert.equal(m.theme, "dark")
  assert.equal(m.reduced_motion, true)
  assert.equal(initMessage({ seed: 1, theme: "weird" }).theme, "cream")
})

test("an instruction line that repeats the caption is not shown twice", async () => {
  const { repeats } = await import("lesson/blocks/page")
  assert.equal(repeats("Prova tu: muovi il cursore e guarda cosa cambia.", "Muovi il cursore e guarda dove le due rette si incontrano."), true)
  assert.equal(repeats("Il punto in cui si incrociano le strade.", "Muovi il cursore e guarda dove le due rette si incontrano."), false)
  assert.equal(repeats(null, "Muovi il cursore."), false)
})
