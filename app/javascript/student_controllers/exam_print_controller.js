import { Controller } from "@hotwired/stimulus"

// The teacher's two ways to print an exam paper (D-436): «Stampa il foglio», what the student gets, and «Stampa la correzione», with the solutions and the
// notes. The choice is `data-exam-print` on <html> while the dialog is open; the rules are in teacher_exams.css. The browser's own print is the correction.
export default class extends Controller {
  connect() {
    this.done = () => delete document.documentElement.dataset.examPrint
    window.addEventListener("afterprint", this.done)
  }

  disconnect() {
    window.removeEventListener("afterprint", this.done)
    this.done()
  }

  print({ params }) {
    document.documentElement.dataset.examPrint = params.mode
    window.print()
  }
}
