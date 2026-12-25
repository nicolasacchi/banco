// The sheet of an exam paper (D-436, exams/_sheet): the server has written it whole, this draws what HTML cannot, with the lesson's own renderers: the
// texts with a formula (`data-exam-text`, the source in `data-source` or the text itself), the tables and the figures (data in script.exam-draws).
// Used by the page (exam_sheet_controller.js) and by the render host that collects what the paper says aloud.
import { fitFormulas, keepFitted, shrink } from "lesson/formula_fit"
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
  const kept = [] // the tables that are a grid on a phone too
  if (draws.tables.length > 0) {
    const { render } = await import("lesson/blocks/table")
    for (const node of article.querySelectorAll("[data-exam-table]")) {
      const data = draws.tables[node.dataset.examTable]
      const drawn = render(data, TEXT)
      node.className = drawn.className
      node.replaceChildren(...drawn.childNodes)
      const table = node.querySelector("table")
      if (table.classList.contains("dg-keep")) kept.push({ box: node, table, aligned: isAligned(data) })
    }
  }
  const figures = draws.figures.length > 0 ? await drawFigures(article, draws) : null
  const fitted = keepFitted(article, () => {
    fitTables(kept)
    fitFormulas(article, ".exam-text .math")
  })
  return { destroy() { fitted.destroy(); figures?.destroy() } }
}

// An answer or a sub-item that is a formula alone is written in full size, as on a printed sheet.
function large(text) {
  const alone = text.trim().match(/^\$((?:[^$\\]|\\.)+)\$$/)
  return alone ? `$\\displaystyle ${alone[1]}$` : text
}

// A cell of a table that says its thing by standing in its column: a sign or a digit.
const ALIGNED = /^\$?[+\-−×0-9]\$?$/
const isAligned = (table) => table.rows.every((row) => row.slice(1).every((cell) => ALIGNED.test(cell.trim())))

// A table that is wider than the sheet: one of signs or digits gets smaller, and scrolls if that is not enough; any other stacks its rows on a phone, each cell with the
// name of its column, as the lessons' tables do (lesson/blocks/table.js guesses it from the text; here it is measured). On paper both are the table as it is.
function fitTables(boxes) {
  for (const { box, table } of boxes) {
    table.classList.add("dg-keep")
    box.style.removeProperty("--fit")
  }
  const wide = boxes.filter(({ box }) => box.scrollWidth > box.clientWidth + 1)
  for (const { table, aligned } of wide) if (!aligned) table.classList.remove("dg-keep")
  shrink(wide.filter(({ aligned }) => aligned).map(({ box }) => box))
}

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
