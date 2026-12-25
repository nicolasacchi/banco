// The render host of an exam revision (D-437), loaded by the harness listener's exam-render.html, which the server's Chrome opens. It draws the sheet with the
// student's own modules and answers through window.bancoExamRender:
//
//   ready   Promise { ok, error?, segments: [{ lang, text, voice }], findings: [{ code, message, where }], height, cuts: [px] }
//
// `segments` is what any «Ascolta» of this sheet can ask for (exam/speech, the function its buttons use), so that the clips are made ahead of time. Then every
// closed part is opened, for the picture. `cuts` are the tops of the questions and of the boxes of their solutions, where a picture may end.
import { drawSheet } from "exam/sheet"
import { segmentsOf } from "exam/speech"
import { boundedWait, drawingFindings, fontsReady, overflowFindings, pageHeight, settle, watchErrors } from "items/host_checks"

const errors = watchErrors()
const sheet = document.getElementById("exam-sheet")

const ready = (async () => {
  try {
    const waitFor = boundedWait(35000)
    await fontsReady(waitFor)
    const drawing = await waitFor("the sheet", drawSheet(sheet))
    const segments = segmentsOf(sheet).map(({ lang, text, voice }) => ({ lang, text, voice: voice ?? 1 }))
    sheet.querySelectorAll("details").forEach((closed) => { closed.open = true })
    await settle()
    drawing.destroy() // it stops following the size of the page: a picture of a piece changes it for a moment, and every figure would be laid out again each time
    const cuts = [...sheet.querySelectorAll(".exam-question, .exam-part, .exam-solution, .explain-part, .example-step, .example-result, .callout")].map((node) => Math.floor(node.getBoundingClientRect().top + window.scrollY))
    return { ok: true, segments, findings: [...overflowFindings("E-EXAM-OVERFLOW"), ...drawingFindings(sheet, "E-EXAM-RENDER", errors, "sheet")], height: pageHeight(), cuts }
  } catch (error) {
    return { ok: false, error: [String(error?.message ?? error), ...errors.splice(0)].join("; ").slice(0, 300), findings: [] }
  }
})()

window.bancoExamRender = { ready }
