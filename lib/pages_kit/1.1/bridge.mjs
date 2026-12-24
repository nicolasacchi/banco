// banco-page kit 1.1: the bridge, version 1 (SPEC B5, B6; 1.1: D-429). The one door of a free page to the page around it.
// A page imports { banco } from "banco" and never touches window.parent: the scan refuses that.
import { makeRng } from "./rng.mjs"

const BRIDGE = "banco-page/1"
const KINDS = ["interacted", "answered", "hint", "solution", "done"]
export const SAVE_BYTES = 4096 // of JSON, what banco.save takes
const EVENT = { bytes: 1024, levels: 15 } // of the data of an event: what the page around it passes on (app/javascript/lesson/free_page.js)
const SAVE = { gapMs: 1000, slowGapMs: 6000, quick: 100, windowMs: 600000 }

let init = null
let initPromise = null
let resolveInit = () => {}
let rng = null
let startedAt = 0
let visible = true
let loops = []
let fallbackShown = false
const handlers = { prefs: [], visibility: [] }

function post(message) {
  window.parent.postMessage({ bridge: BRIDGE, ...message }, "*")
}

const bytesOf = (text) => new TextEncoder().encode(text).length
// The data of an event as it can be passed on. What cannot (too large, too deep, half an emoji, not JSON) is left out: the event itself still counts.
const readable = (value, levels) => {
  if (typeof value === "string") return !/\p{Surrogate}/u.test(value)
  if (value === null || typeof value !== "object") return true
  return levels > 0 && Object.entries(value).every(([key, inner]) => readable(key, 0) && readable(inner, levels - 1))
}
function passable(data) {
  try {
    const text = JSON.stringify(data) ?? "{}"
    const copy = JSON.parse(text)
    return bytesOf(text) <= EVENT.bytes && readable(copy, EVENT.levels) ? copy : {}
  } catch (_e) {
    return {}
  }
}

const plain = (value) => value !== null && typeof value === "object" && !Array.isArray(value)

function apply(prefs) {
  const root = document.documentElement
  if (prefs.theme) root.setAttribute("data-theme", prefs.theme === "dark" ? "dark" : "cream")
  if (prefs.size) root.setAttribute("data-size", prefs.size)
  if (prefs.reduced_motion !== undefined) root.setAttribute("data-reduced-motion", prefs.reduced_motion ? "true" : "false")
  if (prefs.fill) root.setAttribute("data-fill", "")
}

window.addEventListener("message", (event) => {
  const data = event.data
  if (event.source !== window.parent || !data || data.bridge !== BRIDGE) return
  if (data.type === "init" && !init) {
    init = { seed: data.seed >>> 0, level: Math.min(3, Math.max(1, Number(data.level) || 1)), theme: data.theme === "dark" ? "dark" : "cream", size: data.size || "normal",
             reducedMotion: !!data.reduced_motion, saved: plain(data.saved) ? data.saved : null, fill: data.fill === true }
    visible = data.visible !== false
    rng = makeRng(init.seed)
    startedAt = performance.now()
    apply({ theme: init.theme, size: init.size, reduced_motion: init.reducedMotion, fill: init.fill })
    resolveInit(init)
  } else if (data.type === "prefs" && init) {
    if (data.theme) init.theme = data.theme === "dark" ? "dark" : "cream"
    if (data.size) init.size = data.size
    if (data.reduced_motion !== undefined) init.reducedMotion = !!data.reduced_motion
    apply(data)
    handlers.prefs.forEach((fn) => fn({ ...init }))
  } else if (data.type === "visibility") {
    visible = !!data.visible
    if (!visible) sendSaved()
    handlers.visibility.forEach((fn) => fn(visible))
    if (visible) loops.forEach((l) => l.wake())
  }
})

function requireInit(name) {
  if (!init) throw new Error(`banco.${name}() before banco.init()`)
}

// ---- the height -----------------------------------------------------------------------------------------------------------
// The content's own height, so that the frame also shrinks: the height of the root element is never less than the frame's.
// In fill the frame has the height of the window and nothing is reported.
const height = () => (document.body ? document.body.scrollHeight : 0)
let lastHeight = 0
function reportHeight() {
  const h = height()
  if (h === lastHeight || (init && init.fill)) return
  lastHeight = h
  post({ type: "resize", height: h })
}
if (typeof ResizeObserver === "function") new ResizeObserver(reportHeight).observe(document.body)

// ---- what the page saves on this device --------------------------------------------------------------------------------------
// The first save goes at once, the ones that follow within a second are joined into the last. The page around counts messages, so a page
// that saves all the time gets a longer wait instead of a refusal.
let toSave = null
let saveTimer = 0
let sentAt = []
function sendSaved() {
  window.clearTimeout(saveTimer)
  saveTimer = 0
  if (!toSave) return
  const now = performance.now()
  sentAt = sentAt.filter((t) => now - t < SAVE.windowMs)
  sentAt.push(now)
  post({ type: "save", data: toSave })
  toSave = null
}
function save(object) {
  requireInit("save")
  const text = plain(object) ? JSON.stringify(object) : ""
  const bytes = bytesOf(text)
  if (!bytes || bytes > SAVE_BYTES) {
    console.error(bytes ? `banco.save(): ${bytes} bytes, at most ${SAVE_BYTES}: nothing was saved` : "banco.save() takes an object")
    return false
  }
  toSave = JSON.parse(text)
  if (saveTimer) return true
  const gap = sentAt.length < SAVE.quick ? SAVE.gapMs : SAVE.slowGapMs
  const wait = sentAt.length ? sentAt[sentAt.length - 1] + gap - performance.now() : 0
  if (wait > 0) saveTimer = window.setTimeout(sendSaved, wait)
  else sendSaved()
  return true
}
window.addEventListener("pagehide", sendSaved)

// ---- WebGL -----------------------------------------------------------------------------------------------------------------
// Whether this browser gives a context (validation makes getContext refuse, to see what the page does). The test canvas gives it back
// at once: a phone has few of them.
const known = {}
function context(...kinds) {
  const key = kinds.join()
  if (known[key] === undefined) {
    let gl = null
    try {
      const canvas = document.createElement("canvas")
      for (const kind of kinds) gl = gl || canvas.getContext(kind)
      gl?.getExtension("WEBGL_lose_context")?.loseContext()
    } catch (_e) { /* no WebGL */ }
    known[key] = !!gl
  }
  return known[key]
}

// A number from the seed and a label (FNV-1a): the same label gives the same numbers, whatever was drawn before.
function labelled(seed, label) {
  let h = (2166136261 ^ seed) >>> 0
  for (const byte of new TextEncoder().encode(String(label))) h = Math.imul(h ^ byte, 16777619) >>> 0
  return h
}

export const banco = {
  // Tells the parent the page has started and waits for the seed, the level, the preferences, what was saved and the kind of frame.
  init() {
    if (!initPromise) {
      initPromise = new Promise((resolve) => { resolveInit = resolve })
      post({ type: "ready", height: height() })
    }
    return initPromise
  },

  // The seeded generator: the same code as the generators of the items (lib/harness/rng.mjs).
  random() {
    requireInit("random")
    return rng.next()
  },
  // With a label: a generator of its own.
  rng(label) {
    requireInit("rng")
    return label === undefined ? rng : makeRng(labelled(init.seed, label))
  },

  // Milliseconds since init, monotonic: the only clock a page has.
  now() {
    requireInit("now")
    return performance.now() - startedAt
  },

  // The content is drawn: tell the parent its height.
  ready() {
    lastHeight = 0
    reportHeight()
  },
  resize() {
    lastHeight = 0
    reportHeight()
  },

  // Keeps an object (at most 4 KB of JSON) on this device: `saved` of the next init. It replaces the last one. False when it was refused.
  save,

  event(kind, data = {}) {
    if (!KINDS.includes(kind)) throw new Error(`banco.event: kind must be one of ${KINDS.join(", ")}`)
    post({ type: "event", kind, data: passable(data) })
  },

  onPrefs(fn) { handlers.prefs.push(fn) },
  onVisibility(fn) { handlers.visibility.push(fn) },
  get visible() { return visible },

  webgl() { return context("webgl2", "webgl") },
  // three 0.186.1 needs WebGL 2.
  webgl2() { return context("webgl2") },

  // Shows the text for a browser that cannot run the page (the manifest's fallback_it, put in the shell).
  fallback() {
    if (fallbackShown) return
    fallbackShown = true
    const app = document.getElementById("app")
    const text = (app && app.getAttribute("data-fallback-it")) || ""
    if (app) {
      const box = document.createElement("p")
      box.className = "banco-fallback"
      box.setAttribute("role", "status")
      box.textContent = text
      app.replaceChildren(box)
    }
    post({ type: "event", kind: "interacted", data: { fallback: true } })
    banco.resize()
  },

  // A requestAnimationFrame loop that stops when the page is not visible, runs one frame under reduced motion,
  // and rests when fn returns false (render on demand: call wake() after the next change). fn gets banco.now().
  // wake() inside fn asks for one more frame, never for two; after stop() it starts the loop again.
  loop(fn) {
    requireInit("loop")
    let frame = 0
    let inside = false
    let again = false
    let stopped = false
    const ask = () => { if (!frame) frame = window.requestAnimationFrame(step) }
    function step() {
      frame = 0
      if (!visible) return
      inside = true
      again = false
      let more
      try { more = fn(banco.now()) } finally { inside = false }
      if (!stopped && (again || (more !== false && !init.reducedMotion))) ask()
    }
    const handle = {
      wake() {
        stopped = false
        if (!loops.includes(handle)) loops.push(handle)
        if (inside) again = true
        else if (visible) ask()
      },
      stop() {
        if (frame) window.cancelAnimationFrame(frame)
        frame = 0
        stopped = true
        loops = loops.filter((l) => l !== handle)
      }
    }
    handle.wake()
    return handle
  }
}
