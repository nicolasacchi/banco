// The parent side of a free page (D-290, SPEC B4, B5): what the page around it accepts from the sandboxed frame, the watchdog
// that takes a broken page away, and what a page keeps on the device. Pure (no DOM): lesson/page_frame.js wires it to the iframe, the
// tests drive it with fake timers and a fake store.
//
// A message is accepted only if its source is the frame's own window (the origin of a sandboxed frame is the string "null", so the
// source is the check), data.bridge is "banco-page/1", the type is known, the JSON is at most 2 KB in UTF-8 (a `save`: 4400 bytes, D-429), an
// event is something the server can read (at most 16 levels, no half of a surrogate pair; a save never goes there) and the rate is at most 20 per second and 300
// in any 10 minutes. Nothing a page sends changes a state, writes a practice row or reaches another student. The validation host (lib/harness/page_host.mjs)
// runs this same guard, and the kit sends nothing it refuses (test/javascript/pages_kit/messages.test.mjs).
export const BRIDGE = "banco-page/1"
export const KNOWN = ["ready", "resize", "event", "error", "save"]
export const EVENT_KINDS = ["interacted", "answered", "hint", "solution", "done"]
export const LIMITS = {
  maxBytes: 2048, saveBytes: 4400, eventBytes: 1024, maxDepth: 16, perSecond: 20, perWindow: 300, windowMs: 600000, rejectedMax: 50, loadMs: 30000, readyMs: 8000,
  heightMin: 160, heightMax: 2400
}

const encoder = new TextEncoder()
const bytesOf = (text) => encoder.encode(text).length

// Can the server's JSON reader take this value? It refuses a body nested over 100 levels and a string with half of a surrogate pair.
const readable = (value, levels) => {
  if (typeof value === "string") return !/\p{Surrogate}/u.test(value)
  if (!value || typeof value !== "object") return true
  return levels > 0 && Object.entries(value).every(([key, inner]) => readable(key, 0) && readable(inner, levels - 1))
}

const isObject = (value) => !!value && typeof value === "object" && !Array.isArray(value)

// A guard for one load of the frame: decide(event, frameWindow, now) -> { ok, message } or { ok: false, reason }.
export function makeGuard(limits = LIMITS) {
  const accepted = [] // the times of the messages accepted in the last 10 minutes, oldest first (at most perWindow)
  let rejected = 0
  let secondStart = 0
  let inSecond = 0
  const reject = (reason) => {
    rejected += 1
    return { ok: false, reason, rejected }
  }
  return {
    get rejected() { return rejected },
    decide(event, frameWindow, now) {
      if (!frameWindow || event.source !== frameWindow) return { ok: false, reason: "source", rejected }
      const data = event.data
      if (!data || typeof data !== "object" || data.bridge !== BRIDGE || !KNOWN.includes(data.type)) return reject("shape")
      let text
      try { text = JSON.stringify(data) } catch (_e) { return reject("json") }
      if (bytesOf(text) > (data.type === "save" ? limits.saveBytes : limits.maxBytes)) return reject("size")
      if (data.type === "event" && !readable(JSON.parse(text), limits.maxDepth)) return reject("unreadable")
      if (now - secondStart >= 1000) { secondStart = now; inSecond = 0 }
      inSecond += 1
      if (inSecond > limits.perSecond) return reject("rate")
      while (accepted.length > 0 && now - accepted[0] >= limits.windowMs) accepted.shift()
      if (accepted.length >= limits.perWindow) return reject("window")
      accepted.push(now)
      if (data.type === "save" && !isObject(data.data)) return reject("save")
      if (data.type === "event" && !EVENT_KINDS.includes(data.kind)) return reject("kind")
      if (data.type === "event" && bytesOf(JSON.stringify(data.data ?? {})) > limits.eventBytes) return reject("event_size")
      return { ok: true, message: data }
    }
  }
}

export function clampHeight(value, limits = LIMITS) {
  const n = Number(value)
  if (!Number.isFinite(n)) return limits.heightMin
  return Math.min(limits.heightMax, Math.max(limits.heightMin, Math.round(n)))
}

// The watchdog, timed so that a slow phone is not taken for a broken page: no `load` within 30 s of the click (the network), or no
// `ready` within 8 s of `load` (the page's start: module scripts have run by load), or more than one `load` (the frame navigated
// away), or more than 50 rejected messages. onFail(limit) is called once with load, ready, navigated or rejected.
export function makeWatchdog({ onFail, setTimer = setTimeout, clearTimer = clearTimeout, limits = LIMITS }) {
  let loads = 0
  let started = false
  let failed = false
  let stopped = false
  let timer = setTimer(() => fail("load"), limits.loadMs)
  function fail(limit) {
    if (failed || stopped) return
    failed = true
    clearTimer(timer)
    onFail(limit)
  }
  return {
    get failed() { return failed },
    loaded() {
      loads += 1
      if (loads > 1) return fail("navigated")
      clearTimer(timer)
      if (!started) timer = setTimer(() => fail("ready"), limits.readyMs)
    },
    // the page started: the timers are done, but a second load or a flood of rejected messages still fails it. It may say so before `load`:
    // Firefox fires the frame's load after the page's first messages
    ready() {
      if (failed) return
      started = true
      clearTimer(timer)
    },
    rejected(count) { if (count > limits.rejectedMax) fail("rejected") },
    stop() { stopped = true; clearTimer(timer) }
  }
}

// What the page around it tells the frame at ready: the seed (one of eight, chosen by the server), the level, the preferences, what the page
// saved last time on this device (or null) and whether the frame fills the window (D-429). A page of kit 1.0 ignores the last two.
export function initMessage({ seed, theme, size, reduced, visible, saved = null, fill = false }) {
  return {
    bridge: BRIDGE, type: "init", seed, level: 1, theme: theme === "dark" ? "dark" : "cream", size: size || "normal", reduced_motion: !!reduced, visible: visible !== false,
    saved: isObject(saved) ? saved : null, fill: !!fill
  }
}

// What a page keeps (D-429): one object for each student and page, on this device alone. It never goes to the server. The owner comes from the
// server (the student's key; the preview student's in the preview), so two people on one device do not see each other's; without an owner
// nothing is kept. A device that refuses to store is not an error: the page starts from nothing the next time.
export const savedKey = (owner, page) => `banco.page.${owner}.${page}`

export function readSaved(storage, owner, page) {
  if (!owner || !page) return null
  try {
    const value = JSON.parse(storage.getItem(savedKey(owner, page)))
    return isObject(value) ? value : null
  } catch (_error) {
    return null
  }
}

export function writeSaved(storage, owner, page, data) {
  if (!owner || !page) return false
  try {
    storage.setItem(savedKey(owner, page), JSON.stringify(data))
    return true
  } catch (_error) {
    return false
  }
}
