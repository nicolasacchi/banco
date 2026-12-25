import { Controller } from "@hotwired/stimulus"

// The sheet of an exam paper (D-436, exams/_sheet), on the student's page and the teacher's: exam/sheet.js draws formulas, tables and figures; exam/speech.js puts
// the «Ascolta» of each block where the page gives his switches (`voice`); exam/guide.js shows the solutions one question at a time (`data-guide`).
export default class extends Controller {
  async connect() {
    const { drawSheet, drawsOf } = await import("exam/sheet")
    const { labels, voice } = drawsOf(this.element)
    if ("guide" in this.element.dataset) {
      const { startGuide } = await import("exam/guide")
      this.guide = startGuide(this.element, labels)
    }
    this.sheet = await drawSheet(this.element)
    if (voice) {
      const { addSpeakers } = await import("exam/speech")
      addSpeakers(this.element, { labels, voice })
    }
    this.element.dataset.ready = "1"
  }

  disconnect() {
    this.guide?.destroy()
    this.sheet?.destroy()
  }

  // «Stampa questa spiegazione»: the question on the screen, with everything open; «Stampa tutte le spiegazioni», the whole paper (exams.css reads `data-print` and
  // the guide's `data-view`). The browser's own print, and «Stampa», print the whole paper without explanations.
  printExplained() {
    const closed = [...this.element.querySelectorAll("details:not([open])")]
    this.element.dataset.print = "explained"
    closed.forEach((details) => { details.open = true })
    window.addEventListener("afterprint", () => {
      delete this.element.dataset.print
      closed.forEach((details) => { details.open = false })
    }, { once: true })
    window.print()
  }
}
