// The round of a game on a small document (kit 1.1, D-429): what it does with what an earlier revision saved, and with too much to save.
import { registerHooks } from "node:module"
import test, { beforeEach } from "node:test"
import assert from "node:assert/strict"
import { install } from "../../../app/javascript/lesson/test/fake_dom.mjs"

// "banco" as the page sees it, without a parent page; "three" and its add-ons as they are vendored.
const BANCO = `data:text/javascript,${encodeURIComponent("export const SAVE_BYTES = 4096; export const banco = globalThis.fakeBanco")}`
const THREE = new URL("../../../vendor/pages/three@0.186.1/", import.meta.url)
registerHooks({
  resolve(spec, context, next) {
    if (spec === "banco") return { url: BANCO, shortCircuit: true }
    if (spec === "three") return { url: new URL("three.module.js", THREE).href, format: "module", shortCircuit: true }
    if (spec.startsWith("three/addons/")) return { url: new URL(spec.replace("three/", ""), THREE).href, format: "module", shortCircuit: true }
    return next(spec, context)
  }
})
const { makeRng } = await import("../../../lib/pages_kit/1.1/rng.mjs")
let prefs, sent, app
globalThis.fakeBanco = {
  init: async () => prefs, webgl2: () => true, onPrefs() {}, ready() {}, event: (kind) => sent.events.push(kind), fallback: () => { sent.fallbacks += 1 }, rng: (label) => makeRng([...label].reduce((h, c) => h * 31 + c.charCodeAt(0), 7)),
  save: (state) => { sent.saves.push(JSON.parse(JSON.stringify(state))); return true }
}
const { button, createGame } = await import("../../../lib/pages_kit/1.1/game.mjs")

beforeEach(() => {
  install()
  app = document.createElement("main")
  document.getElementById = () => app
  globalThis.window.setTimeout = (fn) => fn()
  globalThis.window.getComputedStyle = () => ({ getPropertyValue: () => "" })
  sent = { events: [], saves: [], fallbacks: 0 }
})
const questions = ["1-2", "1-3", "2-3", "1-4", "3-4", "2-5"].map((id) => ({ id }))
const enter = (saved, more = {}) => {
  prefs = { saved }
  return createGame({
    title: "Prova", subject: "math", questions, world: { shelf: [], name: "a", left: 3, any: null },
    turn: (q, t) => { t.ask(q.id); return { show: () => "Così." } }, ...more
  })
}
const buttons = () => app.querySelectorAll("button").map((b) => b.textContent)

test("a saved value of another kind than its start value is not taken, the others are", async () => {
  for (const shelf of [null, {}, "x", 7]) assert.deepEqual((await enter({ world: { shelf } })).world.shelf, [])
  const { world } = await enter({ world: { shelf: ["1-2"], name: "b", left: null, any: [1], more: { x: 1 } } })
  assert.deepEqual(world, { shelf: ["1-2"], name: "b", left: 3, any: [1], more: { x: 1 } })
  assert.deepEqual((await enter({ world: [1] })).world, { shelf: [], name: "a", left: 3, any: null })
  assert.ok(buttons().includes("Mostra come si fa"))
})

test("a game that fails with what an older revision saved starts again from the first world, and says so", async (t) => {
  const errors = t.mock.method(console, "error", () => {})
  const start = { shelf: [] }
  const scenes = []
  // the mistake an author makes: an id that is no longer in the pool
  const scene = (host, { world }) => { scenes.push([...world.shelf]); world.shelf.push("half done"); world.shelf.slice(0, -1).forEach((id) => questions.find((q) => q.id === id).id); return {} }
  const game = await enter({ round: 4, world: { shelf: ["1-2", "5-8"] } }, { world: start, scene })
  assert.deepEqual(scenes, [["1-2", "5-8"], ["1-2", "5-8"], []], "twice with what was saved, as it was saved")
  assert.deepEqual(game.world.shelf, ["half done"])
  assert.deepEqual(start, { shelf: [] }, "the start value of the author is never touched")
  assert.equal(app.children.length, 1, "nothing of the failed start is left")
  assert.deepEqual(buttons(), ["Mostra come si fa"])
  assert.match(errors.mock.calls[0].arguments[0], /starts from the first world/)
})

const press = (name) => app.querySelectorAll("button").find((b) => b.textContent === name).click()
const failing = (times) => () => { if (times-- > 0) throw new Error("Error creating WebGL context"); return {} }
const SAVED = { kind: "round", rounds: { round: { round: 2, ids: ["1-2", "1-3", "2-3", "1-4", "3-4"], at: 2, missed: ["1-2"], again: ["1-2"], past: ["2-5"] } }, world: { shelf: ["a", "b", "c"] } }

test("a scene that fails once finds what he had built, and validation hears nothing", async (t) => {
  const errors = t.mock.method(console, "error", () => {})
  const { world } = await enter(structuredClone(SAVED), { scene: failing(1) })
  assert.deepEqual(world.shelf, ["a", "b", "c"])
  assert.deepEqual([errors.mock.callCount(), sent.fallbacks], [0, 0])
})

test("a first world after two failures is not stored before he has finished a turn, and the rounds stay", async (t) => {
  t.mock.method(console, "error", () => {})
  let now
  const game = await enter(structuredClone(SAVED), { scene: failing(2), turn: (q, turn) => { now = turn; turn.ask(q.id); return {} } })
  assert.deepEqual(game.world.shelf, [])
  assert.equal(app.querySelector(".g-ask").textContent, "2-3", "the third question of the second round, where he was")
  now.wrong("No.")
  game.save()
  assert.deepEqual(sent.saves, [], "what he had built is still there for the next visit")
  now.right("Sì.")
  assert.deepEqual([sent.saves.length, sent.saves[0].rounds.round.round, sent.saves[0].world.shelf], [1, 2, []])
})

test("a game that cannot start says it with its own text: at the first visit and after", async (t) => {
  t.mock.method(console, "error", () => {})
  for (const saved of [null, structuredClone(SAVED)]) {
    sent.fallbacks = 0
    await assert.rejects(enter(saved, { scene: failing(9) }), /WebGL context/)
    assert.deepEqual([sent.fallbacks, sent.saves.length, app.children.length], [1, 0, 0])
  }
})

test("what is said in the end panel is seen", async () => {
  await enter(null, { turn: (_q, t) => { t.right("Sì.") }, end: (t) => [button("Guarda", () => t.say("È la più alta."))] })
  for (let i = 0; i < 5; i++) press("Avanti")
  const words = app.querySelector(".g-say")
  assert.equal(words.hidden, true)
  press("Guarda")
  assert.deepEqual([words.hidden, words.textContent], [false, "È la più alta."])
})

test("the same for a first turn that fails; without a saved state an error of the game stays an error", async (t) => {
  t.mock.method(console, "error", () => {})
  const turn = (q, t2) => { t2.ask(t2.world.shelf.map((x) => x.name.trim()).join()); return {} }
  assert.ok(await enter({ world: { shelf: [1] } }, { turn }))
  await assert.rejects(enter(null, { turn: () => { throw new Error("mine") } }), /mine/)
})

test("the line of words leaves its room to the end panel and is back in the next round", async () => {
  await enter(null, { turn: (_q, t) => { t.right("Sì.") } })
  const words = app.querySelector(".g-say")
  for (let i = 0; i < 5; i++) { assert.equal(words.hidden, false); press("Avanti") }
  assert.match(app.textContent, /Partita finita/)
  assert.equal(words.hidden, true)
  press("Un'altra partita")
  assert.equal(words.hidden, false)
})

test("a long history never stops the saving: the oldest questions are forgotten, the world is whole", async () => {
  const pool = (kind) => Array.from({ length: 90 }, (_, i) => ({ id: `${kind}-domanda-${String(i).padStart(3, "0")}` }))
  const past = (kind) => pool(kind).slice(0, 80).map((q) => q.id)
  const rounds = ["uno", "due", "tre"].map((id) => ({ id, name: id, questions: pool(id), turn: (_q, t) => { t.right("Sì.") } }))
  const world = { found: Array.from({ length: 60 }, (_, i) => `cosa-${i}`) }
  await enter({ rounds: Object.fromEntries(rounds.map(({ id }) => [id, { past: past(id) }])), world }, { rounds, world: { found: [] } })
  const last = sent.saves.at(-1)
  assert.ok(new TextEncoder().encode(JSON.stringify(last)).length <= 4096)
  assert.deepEqual(last.world, world)
  assert.equal(last.rounds.due.past.at(-1), past("due").at(-1), "the newest stay")
  assert.ok(last.rounds.uno.past.length > 10)
})

test("a world that does not fit by itself is given to banco.save whole, which refuses it aloud", async () => {
  const world = { text: "x".repeat(5000) }
  await enter(null, { world, turn: (_q, t) => { t.right("Sì.") } })
  assert.equal(sent.saves.at(-1).world.text.length, 5000)
})

test("free gives back an object with several materials, and never the shared ones", async () => {
  const { free, mesh, box } = await import("../../../lib/pages_kit/1.1/shapes.mjs")
  const { Group, Mesh, MeshBasicMaterial, BoxGeometry } = await import("three")
  const gone = []
  const own = ["a", "b"].map((name) => { const m = new MeshBasicMaterial(); m.addEventListener("dispose", () => gone.push(name)); return m })
  const geometry = new BoxGeometry()
  geometry.addEventListener("dispose", () => gone.push("geometry"))
  const shared = mesh(box(1, 1, 1), "#ff0000")
  shared.material.addEventListener("dispose", () => gone.push("shared"))
  free(new Group().add(new Mesh(geometry, own), shared))
  assert.deepEqual(gone, ["geometry", "a", "b"])
})
