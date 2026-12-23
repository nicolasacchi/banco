// The bridge of kit 1.1 (D-429) against a small window: what it sends and when. node --test 'test/javascript/pages_kit/*.test.mjs'
import test, { mock } from "node:test"
import assert from "node:assert/strict"

let clock = 0
let copies = 0
const FILE = new URL("../../../lib/pages_kit/1.1/bridge.mjs", import.meta.url).href

// A page of its own for each test: the module keeps the state of one page.
async function page(t, init = {}) {
  clock = 0
  mock.timers.reset() // a test may open two pages
  mock.timers.enable({ apis: ["setTimeout"] })
  const sent = []
  const listeners = {}
  const frames = []
  const attributes = {}
  let grown = () => {}
  const parent = { postMessage: (m) => sent.push(structuredClone(m)) }
  globalThis.window = {
    parent, addEventListener: (type, fn) => { listeners[type] = fn }, setTimeout: (fn, ms) => setTimeout(fn, ms), clearTimeout: (id) => clearTimeout(id),
    requestAnimationFrame: (fn) => frames.push(fn), cancelAnimationFrame: () => frames.splice(0)
  }
  globalThis.document = { body: { scrollHeight: 500 }, documentElement: { scrollHeight: 900, setAttribute: (k, v) => { attributes[k] = v } } }
  globalThis.ResizeObserver = class { constructor(fn) { grown = fn } observe() {} }
  performance.now = () => clock
  const { banco } = await import(`${FILE}?${copies++}`)
  const hear = (data) => listeners.message({ source: parent, data: { bridge: "banco-page/1", ...data } })
  const ready = banco.init()
  hear({ type: "init", seed: 7, theme: "cream", size: "tiny", reduced_motion: false, visible: true, ...init })
  const state = await ready
  sent.length = 0
  return { banco, state, sent, attributes, hear, resize: (h) => { document.body.scrollHeight = h; grown() },
    after: (ms) => { clock += ms; mock.timers.tick(ms) }, frame: () => { const now = frames.splice(0); now.forEach((fn) => fn(clock)); return now.length } }
}
const saves = (sent) => sent.filter((m) => m.type === "save").map((m) => m.data)

test("init gives what was saved and the kind of frame; anything but an object is null", async (t) => {
  const p = await page(t, { saved: { n: 1 }, fill: true })
  assert.deepEqual([p.state.saved, p.state.fill, p.attributes["data-fill"], p.attributes["data-size"]], [{ n: 1 }, true, "", "tiny"])
  const q = await page(t, { saved: [1] })
  assert.deepEqual([q.state.saved, q.state.fill, q.attributes["data-fill"]], [null, false, undefined])
})

test("saves closer than a second are joined into the last one, taken as it is at the call", async (t) => {
  const p = await page(t)
  const world = { found: ["it"] }
  p.banco.save(world)
  world.found.push("fr")
  p.banco.save(world)
  world.found.push("es")
  p.banco.save(world)
  world.found.push("not saved")
  assert.deepEqual(saves(p.sent), [{ found: ["it"] }])
  p.after(1000)
  assert.deepEqual(saves(p.sent), [{ found: ["it"] }, { found: ["it", "fr", "es"] }])
  p.after(5000)
  assert.equal(saves(p.sent).length, 2)
})

test("a page that saves all the time stays far under 300 messages in 10 minutes", async (t) => {
  const p = await page(t)
  for (let n = 0; n < 6000; n++) { p.banco.save({ n }); p.after(100) }
  assert.ok(saves(p.sent).length < 250, `${saves(p.sent).length} saves`)
})

test("a hidden page sends at once what waits to be saved", async (t) => {
  const p = await page(t)
  p.banco.save({ n: 1 })
  p.banco.save({ n: 2 })
  p.hear({ type: "visibility", visible: false })
  assert.deepEqual(saves(p.sent), [{ n: 1 }, { n: 2 }])
})

test("more than 4 KB, or no object, is refused with an error of the page and the last save stays", async (t) => {
  const p = await page(t)
  const errors = t.mock.method(console, "error", () => {})
  assert.equal(p.banco.save({ text: "è".repeat(2100) }), false) // 2100 letters, 4200 bytes
  assert.equal(p.banco.save([1, 2]), false)
  assert.equal(errors.mock.callCount(), 2)
  assert.deepEqual(saves(p.sent), [])
})

test("a labelled generator gives the same numbers whatever was drawn before, and other labels others", async (t) => {
  const p = await page(t)
  const once = p.banco.rng("round-3").sample([...Array(50).keys()], 5)
  p.banco.random()
  assert.deepEqual(p.banco.rng("round-3").sample([...Array(50).keys()], 5), once)
  assert.notDeepEqual(p.banco.rng("round-4").sample([...Array(50).keys()], 5), once)
})

test("the frame follows the content up and down, and never in fill", async (t) => {
  const p = await page(t)
  p.resize(700)
  p.resize(300)
  assert.deepEqual(p.sent.map((m) => m.height), [700, 300])
  const q = await page(t, { fill: true })
  q.resize(700)
  q.banco.ready()
  assert.deepEqual(q.sent, [])
})

test("wake inside the loop asks for one more frame, never for two; also under reduced motion", async (t) => {
  for (const reduced_motion of [false, true]) {
    const p = await page(t, { reduced_motion })
    let runs = 0
    const loop = p.banco.loop(() => { runs += 1; if (runs < 4) { loop.wake(); loop.wake() } return false })
    for (let i = 0; i < 6; i++) assert.ok(p.frame() <= 1)
    assert.equal(runs, 4)
    loop.wake()
    assert.equal(p.frame(), 1)
  }
})

test("a loop that was stopped rests, also from inside, and wake starts it again as in kit 1.0", async (t) => {
  const p = await page(t)
  let runs = 0
  const loop = p.banco.loop(() => { runs += 1; if (runs === 3) loop.stop(); return true })
  for (let i = 0; i < 6; i++) p.frame()
  assert.equal(runs, 3)
  p.hear({ type: "visibility", visible: true })
  assert.equal(p.frame(), 0, "a page that is seen again does not wake it")
  loop.wake()
  p.frame()
  p.frame()
  assert.equal(runs, 5)
  loop.stop()
  assert.equal(p.frame(), 0)
})
