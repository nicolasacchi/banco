// page (release 2, D-290, SPEC B4): a free page, a sandboxed scene on its own origin. Inside the card the student sees the poster
// (the validation screenshot of its first state), the caption, the page's instructions and a button "Apri la parte interattiva (circa
// N KB)": nothing heavy loads until asked. On the click the iframe is inserted with the production attributes (sandbox
// "allow-scripts", no allow-same-origin, credentialless, no referrer) by lesson/page_frame, with its bridge and its watchdog. A page that
// does not start is taken away and its poster and fallback text come back. Print shows the poster. Never counted for a skill state.
import { el, icon, button } from "lesson/dom"
import { renderInlineRich } from "lesson/text"
import { startFrame } from "lesson/page_frame"

export const type = "page"

const t = (ctx, key, values = {}) => Object.entries(values).reduce((s, [k, v]) => s.replace(`%{${k}}`, v), ctx.t.pages[key])

// The picture has the width of the card and its own ratio (a validation shot is as tall as the page was); until it is there, the ratio the page declares.
function poster(view) {
  const ratio = String(view.aspect ?? "16:9").replace(":", " / ")
  if (view.poster) return el("img", { class: "free-page-poster", src: view.poster, alt: view.alt_it, loading: "lazy", style: `aspect-ratio: auto ${ratio}` })
  return el("p", { class: "free-page-poster free-page-noposter", role: "img", "aria-label": view.alt_it, text: view.alt_it })
}

// The caption and the instructions that share most of their words are shown once (the caption).
const wordsOf = (s) => [...new Set(String(s ?? "").toLowerCase().match(/\p{L}{3,}/gu) ?? [])]
export function repeats(caption, instructions) {
  const a = wordsOf(caption), b = wordsOf(instructions)
  if (a.length < 3 || b.length < 3) return false
  return a.filter((w) => b.includes(w)).length >= 0.5 * Math.min(a.length, b.length)
}

export function render(block, ctx, loc = {}) {
  const view = block.view ?? {}
  const root = el("figure", { class: "block block-page free-page", "data-state": "idle", "data-page": block.page })
  const stage = el("div", { class: "free-page-stage" }, poster(view))
  root.append(stage)
  const caption = block.caption_it ? renderInlineRich(block.caption_it, el("figcaption", { class: "free-page-caption" }), ctx) : null
  if (caption) root.append(caption)
  if (view.instructions_it && !repeats(block.caption_it, view.instructions_it)) root.append(el("p", { class: "free-page-help" }, icon("pick", "free-page-ic"), el("span", { text: view.instructions_it })))
  const status = el("p", { class: "free-page-status", "aria-live": "polite" })
  const actions = el("div", { class: "free-page-actions" })
  root.append(actions, status)
  if (!view.src || ctx.safe) {
    root.dataset.state = "off"
    if (view.fallback_it) root.append(el("p", { class: "free-page-fallback", text: view.fallback_it }))
    return root
  }
  const open = button(t(ctx, "open", { kb: view.transfer_kb ?? "?" }), { class: "primary free-page-open" }, () => start())
  actions.append(open)

  let live = null
  let full = null
  function failMessage() {
    return [el("strong", { text: ctx.t.pages.failed }), el("span", { text: ` ${view.fallback_it ?? ""}` })]
  }

  function start() {
    if (live) return
    root.dataset.state = "loading"
    open.disabled = true
    status.textContent = ctx.t.pages.loading
    live = startFrame({
      view, page: block.page, title: block.caption_it ?? view.title_it, reduced: ctx.reduced, place: (iframe) => stage.after(iframe),
      onReady() {
        root.dataset.state = "running"
        open.hidden = true
        status.textContent = ""
        stage.hidden = true
        ctx.pageEvent?.("page_opened", { ...loc })
        full ??= button(ctx.t.pages.fullscreen, { class: "free-page-full" }, () => live?.iframe.requestFullscreen?.())
        actions.append(full)
      },
      onEvent: (kind, data) => ctx.pageEvent?.("page_event", { ...loc, kind, data }),
      onFail(limit) {
        live = null
        full?.remove()
        stage.hidden = false
        root.dataset.state = "failed"
        open.disabled = false
        open.hidden = false
        open.textContent = ctx.t.pages.again
        status.replaceChildren(...failMessage())
        ctx.pageEvent?.("page_failed", { ...loc, limit })
      }
    })
  }
  return root
}
