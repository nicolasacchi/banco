// The render host of one instance of an item revision (D-336). Loaded by the harness listener's item-render.html, which Chrome opens at one
// viewport and theme. It draws the instance with the student's own renderer (items/render.js: the templates, KaTeX, MathLive, the figure's <img>),
// unanswered, in the frame the page already holds, and answers the server's Chrome through window.bancoItemRender:
//
//   ready       Promise { ok, error?, findings: [{ code, message, where }], height, exceptions }   (the instance drawn and measured)
//   measure()   the page's height now (the runner calls it after it has made the window as tall as the page, to take the whole instance)
//
// Findings (aids for the reviewer, never a verdict of the item): E-ITEM-OVERFLOW (the page wider than the window, something wider than its box,
// a long formula that scrolls sideways inside its box), E-ITEM-RENDER (an exception or a console error, a KaTeX error, markup printed as text,
// a figure that did not draw). The item is what the student is told: the page holds no key, and nothing here is sent anywhere (the CSP of the
// host allows no connection).
import { renderItem } from "items/render"
import { drawMarked, ensureChem } from "items/markup"
import { boundedWait, drawingFindings, fontsReady, overflowFindings, pageHeight, settle, watchErrors } from "items/host_checks"
import { refresh } from "items/translation"
import { reveal } from "items/bilingual"

const errors = watchErrors()

const presentation = JSON.parse(document.getElementById("item-presentation").textContent)
const config = JSON.parse(document.getElementById("item-config").textContent)
const box = document.getElementById("item-box")
// ?tr=1 (D-402): the item as the student sees it with «Traduzione» open: the item box is a translation scope that is on. Without it the Italian is drawn but
// hidden, as the student first sees the exercise.
const translationOpen = new URLSearchParams(location.search).get("tr") === "1"
// ?answered=1 (D-408): the item as the page shows it after the answer: the passage's Italian (config.passage_it, sent for this request only) is added under the passage.
const answered = new URLSearchParams(location.search).get("answered") === "1"

const waitFor = boundedWait(Math.min(Number(new URLSearchParams(location.search).get("ready_ms")) || 20000, 20000))

const uses = (pattern) => pattern.test(JSON.stringify(presentation))
const withExpression = () => presentation.component === "expression" || (presentation.sub_items || []).some((sub) => sub.component === "expression")

// The findings of the instance: what every host reads, and a figure's <img> that has no picture.
function findingsOf() {
  const out = [...overflowFindings("E-ITEM-OVERFLOW"), ...drawingFindings(box, "E-ITEM-RENDER", errors, "item")]
  for (const image of box.querySelectorAll("img")) {
    if (!image.complete || image.naturalWidth === 0)
      out.push({ code: "E-ITEM-RENDER", message: `a figure did not draw (${image.getAttribute("src") || "no source"})`, where: image.getAttribute("alt") || "figure" })
  }
  return out
}

const ready = (async () => {
  try {
    await fontsReady(waitFor)
    // The shots are the solver's pictures too: the passage's Italian (withheld from the student until the answer) is not in the presentation, so it is drawn only in the answered state.
    // A writing task (D-410) is «Scrivi tu», which the server drew (topics/_writing_prompt) and the page's markup reader draws; the item's own template is not used.
    const writing = box.getAttribute("data-frame") === "writing"
    const handle = writing ? null : await waitFor("the item", renderItem(presentation, { t: config.texts }))
    box.setAttribute("data-tr-scope", "item")
    box.setAttribute("data-translation", translationOpen ? "on" : "off")
    if (handle) {
      box.appendChild(handle.element)
      handle.mounted()
    } else drawMarked(box)
    if (answered && config.passage_it) reveal(box, config.passage_it)
    refresh(box)
    // a chemistry formula is drawn as plain text until mhchem arrives (items/markup.js); the redraw is queued on the same promise
    if (uses(/\\(?:ce|pu)\{/)) await waitFor("mhchem", ensureChem().catch(() => {}))
    // MathLive's field is a custom element that draws once defined; its fonts come from the app origin
    if (withExpression()) await waitFor("the maths field", customElements.whenDefined("math-field"))
    // a figure is an <img> of the stored copy: drawn when the bytes are here
    await waitFor("the figure", Promise.all([...box.querySelectorAll("img")].map((image) => image.decode().catch(() => {}))))
    await settle()
    return { ok: true, findings: findingsOf(), height: pageHeight(), exceptions: [] }
  } catch (error) {
    return { ok: false, error: String(error?.message ?? error).slice(0, 300), findings: [], height: pageHeight(), exceptions: errors.splice(0) }
  }
})()

window.bancoItemRender = { ready, measure: pageHeight }
