// The frame of a running free page (D-290, SPEC B4; D-429): one sandboxed iframe on the pages origin, its bridge and its watchdog. The one place
// that makes it, for the block of a lesson (lesson/blocks/page.js) and for a game on its own page (student_controllers/game_controller.js).
// The rules (what is accepted, the limits, the store) are pure and live in lesson/free_page.js; here they meet the DOM.
import { el } from "lesson/dom"
import { makeGuard, makeWatchdog, clampHeight, initMessage, readSaved, writeSaved, BRIDGE } from "lesson/free_page"

// The browser's own store, or null where asking for it already throws (cookies blocked).
function deviceStorage() {
  try { return window.localStorage } catch (_error) { return null }
}

// startFrame({ view, page, title, reduced, place, fill, onReady, onEvent, onFail, storage }) -> { iframe, close }
//   view     what the server says of the page (Pages::Served.view): src, seed, min_height, owner (whose saved state it is)
//   page     the key of the page; title: the frame's accessible name; reduced(): is motion reduced now
//   place    puts the iframe in the document
//   fill     the frame has the size its place gives it (the page of a game): the heights the page asks for are not followed
//   onReady() once, when the page has started; onEvent(kind, data) for each accepted event; onFail(limit) once, after the frame was taken away
export function startFrame({ view, page, title, reduced, place, fill = false, onReady, onEvent, onFail, storage = deviceStorage() }) {
  const iframe = el("iframe", { class: "free-page", title, sandbox: "allow-scripts", referrerpolicy: "no-referrer", loading: "eager", allowfullscreen: "" })
  iframe.setAttribute("credentialless", "")
  const setHeight = (height) => { if (!fill) iframe.style.height = `${height}px` }
  setHeight(view.min_height ?? 320)
  const guard = makeGuard()
  const doc = document.documentElement
  let opened = false
  const post = (message) => iframe.contentWindow?.postMessage({ bridge: BRIDGE, ...message }, "*")
  const dog = makeWatchdog({ onFail: (limit) => { close(); onFail?.(limit) } })
  const onMessage = (event) => {
    const verdict = guard.decide(event, iframe.contentWindow, performance.now())
    if (!verdict.ok) {
      if (verdict.reason !== "source") dog.rejected(guard.rejected)
      return
    }
    const m = verdict.message
    if (m.type === "ready") {
      if (opened) return
      opened = true
      dog.ready()
      post(initMessage({ seed: view.seed, theme: doc.dataset.theme, size: doc.dataset.size, reduced: reduced(), visible: true, fill, saved: readSaved(storage, view.owner, page) }))
      setHeight(clampHeight(m.height ?? view.min_height))
      onReady?.()
    } else if (m.type === "resize") {
      setHeight(clampHeight(m.height))
    } else if (m.type === "event") {
      onEvent?.(m.kind, m.data ?? {})
    } else if (m.type === "save") {
      writeSaved(storage, view.owner, page, m.data)
    }
  }
  window.addEventListener("message", onMessage)
  iframe.addEventListener("load", () => dog.loaded())
  const seen = typeof IntersectionObserver === "function"
    ? new IntersectionObserver((entries) => post({ type: "visibility", visible: entries.some((e) => e.isIntersecting) }), { threshold: 0.05 })
    : null
  const prefs = new MutationObserver(() => post({ type: "prefs", theme: doc.dataset.theme === "dark" ? "dark" : "cream", size: doc.dataset.size, reduced_motion: reduced() }))
  prefs.observe(doc, { attributes: true, attributeFilter: ["data-theme", "data-size"] })
  function close() {
    window.removeEventListener("message", onMessage)
    seen?.disconnect()
    prefs.disconnect()
    dog.stop()
    iframe.remove()
  }
  iframe.src = view.src
  place(iframe)
  seen?.observe(iframe)
  return { iframe, close }
}
