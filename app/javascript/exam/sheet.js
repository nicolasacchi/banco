// The sheet of an exam paper (D-436, exams/_sheet): the server has written it whole, this draws what HTML cannot, with the lesson's own renderers: the
// texts with a formula (`data-exam-text`, the source in `data-source` or the text itself), the tables and the figures (data in script.exam-draws).
// Used by the page (exam_sheet_controller.js) and by the render host that collects what the paper says aloud.
import { preloadFor } from "lesson/preload"
import { renderInlineRich, renderRich } from "lesson/text"

// ink on paper: no colour of the subject in the running text, no voice, no link
const TEXT = { subject: null, noSpeech: true, noLinks: true, glossary: null }

// What the sheet's own script holds: { subject, lang, figures, tables, labels, voice }.
export function drawsOf(article) {
  const source = article.querySelector("script.exam-draws")
  return source ? JSON.parse(source.textContent) : { figures: [], tables: [] }
}

// drawSheet(article) -> { destroy() }, once every figure is settled.
export async function drawSheet(article) {
  const draws = drawsOf(article)
  await preloadFor({ subject: draws.subject, cards: [{ blocks: draws.figures.map((diagram) => ({ type: "diagram", diagram })) }] })
  for (const node of article.querySelectorAll("[data-exam-text]")) {
    const written = large(node.dataset.source ?? node.textContent)
    if (node.dataset.examText === "inline") {
      node.replaceChildren()
      renderInlineRich(written, node, TEXT)
    } else node.replaceChildren(renderRich(written, TEXT))
  }
  if (draws.tables.length > 0) {
    const { render } = await import("lesson/blocks/table")
    for (const node of article.querySelectorAll("[data-exam-table]")) {
      const table = render(draws.tables[node.dataset.examTable], TEXT)
      node.className = table.className
      node.replaceChildren(...table.childNodes)
    }
  }
  const figures = draws.figures.length > 0 ? await drawFigures(article, draws) : null
  // another width, or a box that opened; in the next frame, because it changes the height it is told about
  const size = new ResizeObserver(() => requestAnimationFrame(() => widen(article)))
  size.observe(article)
  return { destroy() { size.disconnect(); figures?.destroy() } }
}

// An answer or a sub-item that is a formula alone is written in full size, as on a printed sheet.
function large(text) {
  const alone = text.trim().match(/^\$((?:[^$\\]|\\.)+)\$$/)
  return alone ? `$\\displaystyle ${alone[1]}$` : text
}

// How each formula sits in its line, looked at again when the sheet changes width. `is-wide`: a piece that cannot break is wider than the line (a root or a table of
// bits on a phone): it scrolls in a line of its own, faded where it goes on. `is-broken`: it is longer than a whole line (a shorter one goes to the next line in one
// piece, exams.css), so it goes on over a second line, and what follows it stays close to its end.
function widen(article) {
  const formulas = [...article.querySelectorAll(".exam-text .math")]
  formulas.forEach((node) => node.classList.remove("is-wide", "is-broken"))
  const seen = formulas.map((node) => {
    const line = node.closest("p, li, div, td, th").getBoundingClientRect()
    const pieces = [...node.querySelectorAll(".katex-base")].map((piece) => piece.getBoundingClientRect())
    return { node, wide: line.width > 0 && pieces.some((piece) => piece.right > line.right + 1), broken: pieces.some((piece, i) => i > 0 && piece.left < pieces[i - 1].right - 1) }
  })
  for (const { node, wide, broken } of seen) {
    node.classList.toggle("is-wide", wide)
    node.classList.toggle("is-broken", broken && !wide)
    if (!wide) continue
    fade({ target: node })
    node.addEventListener("scroll", fade, { passive: true })
  }
}

const fade = ({ target }) => target.classList.toggle("goes-on", target.scrollLeft + target.clientWidth < target.scrollWidth - 2)

async function drawFigures(article, draws) {
  const { figureFor } = await import("lesson/blocks/diagram")
  const reduced = matchMedia("(prefers-reduced-motion: reduce)")
  const drawn = []
  for (const node of article.querySelectorAll("[data-exam-figure]")) {
    const data = draws.figures[node.dataset.examFigure]
    const mounts = []
    const ctx = {
      subject: draws.subject, t: draws.labels, noSpeech: true, noLinks: true, glossary: null,
      // the Italian of a figure in another language comes with the solutions only, as the figure's own `tr`
      lang: data.tr ? draws.lang : null, trScopes: data.tr ? [data] : null,
      // at the largest text on a phone the letters of a drawing stop growing: past a fifteenth of the sheet they have no room, and the drawing gives way to words
      fontPx: () => Math.min(parseFloat(getComputedStyle(article).fontSize), article.clientWidth / 15),
      reduced: () => reduced.matches || article.dataset.motion === "reduced" || "printing" in article.dataset, // on paper nothing is on its way to its place
      mount: (fn) => mounts.push(fn), track: (figure) => drawn.push(figure)
    }
    const figure = figureFor(data, ctx).node
    // before the end the figure is the drawing alone, as on a printed sheet: its description, its numbers and its controls say what the question asks
    if (article.dataset.solved === "false") figure.querySelectorAll(".dg-desc, .dg-values, .dg-side").forEach((part) => part.remove())
    // and the voice says its reviewed text (`alt_it`), before the end and after it
    figure.speechSegments = () => [{ lang: draws.lang ?? "it", text: data.alt_it }]
    node.replaceChildren(figure)
    mounts.forEach((fn) => fn())
  }
  // a figure is laid out for the width it has: before a print the sheet takes the width it has on A4 (exams.css), and leaves it after
  const relayout = () => drawn.forEach((figure) => figure.relayout())
  const toPaper = () => { article.dataset.printing = ""; relayout() }
  const toScreen = () => { delete article.dataset.printing; relayout() }
  window.addEventListener("beforeprint", toPaper)
  window.addEventListener("afterprint", toScreen)
  await Promise.all(drawn.map((figure) => figure.settled))
  return {
    destroy() {
      window.removeEventListener("beforeprint", toPaper)
      window.removeEventListener("afterprint", toScreen)
      drawn.forEach((figure) => figure.destroy?.())
    }
  }
}
