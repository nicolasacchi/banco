import { Controller } from "@hotwired/stimulus"

// The sheet of an exam paper (D-436, exams/_sheet): the server has written it whole, this draws what HTML cannot, with the lesson's own renderers: the
// texts with a formula (`data-exam-text`, the source in `data-source` or the text itself), the tables and the figures (data in script.exam-draws).
export default class extends Controller {
  async connect() {
    const source = this.element.querySelector("script.exam-draws")
    const draws = source ? JSON.parse(source.textContent) : { figures: [], tables: [] }
    const { preloadFor } = await import("lesson/preload")
    const { renderInlineRich, renderRich } = await import("lesson/text")
    await preloadFor({ subject: draws.subject, cards: [{ blocks: draws.figures.map((diagram) => ({ type: "diagram", diagram })) }] })
    // ink on paper: no colour of the subject in the running text, no voice, no link
    const text = { subject: null, noSpeech: true, noLinks: true, glossary: null }

    for (const node of this.element.querySelectorAll("[data-exam-text]")) {
      const written = this.large(node.dataset.source ?? node.textContent)
      node.replaceChildren(...(node.dataset.examText === "inline" ? [] : [renderRich(written, text)]))
      if (node.dataset.examText === "inline") renderInlineRich(written, node, text)
    }
    if (draws.tables.length > 0) {
      const { render } = await import("lesson/blocks/table")
      for (const node of this.element.querySelectorAll("[data-exam-table]")) {
        const table = render(draws.tables[node.dataset.examTable], text)
        node.className = table.className
        node.replaceChildren(...table.childNodes)
      }
    }
    if (draws.figures.length > 0) await this.figures(draws)
    this.width = new ResizeObserver(() => this.widen())
    this.width.observe(this.element)
    this.element.dataset.ready = "1"
  }

  disconnect() {
    this.width?.disconnect()
    window.removeEventListener("beforeprint", this.toPaper)
    window.removeEventListener("afterprint", this.toScreen)
    this.drawn?.forEach((figure) => figure.destroy?.())
  }

  // An answer or a sub-item that is a formula alone is written in full size, as on a printed sheet.
  large(text) {
    const alone = text.trim().match(/^\$((?:[^$\\]|\\.)+)\$$/)
    return alone ? `$\\displaystyle ${alone[1]}$` : text
  }

  // Marks the formulas whose longest unbreakable piece is wider than their line: at the largest text on a phone a root or a reaction is.
  widen() {
    const formulas = [...this.element.querySelectorAll(".exam-text .math")]
    formulas.forEach((node) => node.classList.remove("is-wide"))
    const wide = formulas.filter((node) => {
      const line = node.closest("p, li, div, td, th").getBoundingClientRect()
      return [...node.querySelectorAll(".katex-base")].some((piece) => piece.getBoundingClientRect().right > line.right + 1)
    })
    wide.forEach((node) => node.classList.add("is-wide"))
  }

  async figures(draws) {
    const { figureFor } = await import("lesson/blocks/diagram")
    const reduced = matchMedia("(prefers-reduced-motion: reduce)")
    this.drawn = []
    for (const node of this.element.querySelectorAll("[data-exam-figure]")) {
      const data = draws.figures[node.dataset.examFigure]
      const mounts = []
      const ctx = {
        subject: draws.subject, t: draws.labels, noSpeech: true, noLinks: true, glossary: null,
        // the Italian of a figure in another language comes with the solutions only, as the figure's own `tr`
        lang: data.tr ? draws.lang : null, trScopes: data.tr ? [data] : null,
        fontPx: () => parseFloat(getComputedStyle(this.element).fontSize), reduced: () => reduced.matches || "printing" in this.element.dataset, // on paper nothing is on its way to its place
        mount: (fn) => mounts.push(fn), track: (figure) => this.drawn.push(figure)
      }
      const figure = figureFor(data, ctx).node
      // before the end the figure is the drawing alone, as on a printed sheet: its description, its numbers and its controls say what the question asks
      if (this.element.dataset.solved === "false") figure.querySelectorAll(".dg-desc, .dg-values, .dg-side").forEach((part) => part.remove())
      node.replaceChildren(figure)
      mounts.forEach((fn) => fn())
    }
    // a figure is laid out for the width it has: before a print the sheet takes the width it has on A4 (exams.css), and leaves it after
    this.toPaper = () => { this.element.dataset.printing = ""; this.drawn.forEach((figure) => figure.relayout()) }
    this.toScreen = () => { delete this.element.dataset.printing; this.drawn.forEach((figure) => figure.relayout()) }
    window.addEventListener("beforeprint", this.toPaper)
    window.addEventListener("afterprint", this.toScreen)
    await Promise.all(this.drawn.map((figure) => figure.settled))
  }
}
