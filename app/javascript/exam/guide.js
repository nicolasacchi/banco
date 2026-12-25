// The solutions of an exam paper one question at a time (D-437): the index, «Avanti» and «Indietro», the address of each question (#exam-b2), and in each
// explanation the steps one at a time, with the controls of the lessons' worked example. The server has written everything open and in order, so without
// script it is one page. What is not shown has the class `is-away`, which only the screen obeys: on paper everything is there.
import { button, el, icon } from "lesson/dom"
import { paintControls, paintSteps, stepControls } from "lesson/blocks/steps"
import { stopAll } from "lesson/speech"
import { bringIntoView, settle } from "items/view"

export function startGuide(article, labels) {
  const t = labels.guide
  const questions = [...article.querySelectorAll(".exam-question")]
  const parts = [...article.querySelectorAll(".exam-part")]
  const index = article.querySelector(".exam-index")
  const links = new Map([...index.querySelectorAll("a")].map((a) => [a.hash.slice(1), a]))
  const whole = article.querySelector(".exam-whole")
  const print = article.querySelector(".exam-print-explained span")
  const printAll = print.textContent
  const folds = [...article.querySelectorAll("details.exam-fold")]
  const seenKey = `exam-seen:${article.dataset.exam}`
  const seen = new Set(JSON.parse(sessionStorage.getItem(seenKey) ?? "[]"))
  const explanations = [...article.querySelectorAll(".exam-explain")].map((node) => explain(node, labels, mark))
  let current = null
  let all = false

  // A question or a part he has been through: a check, and the word for a screen reader.
  function mark(node) {
    if (node.dataset.seen) return
    node.dataset.seen = "true"
    node.append(icon("check", "exam-seen"), el("span", { class: "sr-only", text: ` ${t.seen}` }))
  }

  const turn = el("nav", { class: "exam-turn no-print", "aria-label": t.turn, lang: document.documentElement.lang })
  const back = el("a", { class: "button secondary", id: "exam-back" })
  const next = el("a", { class: "button", id: "exam-next" })
  turn.append(back, next)
  article.appendChild(turn)

  const nameOf = (question) => links.get(question.id).querySelector("strong").textContent
  // The question the address names: its own, the first of a part (#exam-part-b), else the first of the paper.
  const named = () => {
    const place = location.hash.slice(1) && document.getElementById(decodeURIComponent(location.hash.slice(1)))
    return place && article.contains(place) ? (place.closest(".exam-question") ?? place.closest(".exam-part")?.querySelector(".exam-question")) : null
  }

  function paint() {
    for (const question of questions) question.classList.toggle("is-away", !all && question !== current)
    for (const part of parts) part.classList.toggle("is-away", !all && !part.contains(current))
    const at = questions.indexOf(current)
    for (const [link, to, text] of [[back, questions[at - 1], t.back], [next, questions[at + 1], t.next]]) {
      link.hidden = !to
      if (to) { link.href = `#${to.id}`; link.textContent = text.replace("%{n}", nameOf(to)) }
    }
    turn.hidden = all
    for (const link of links.values()) link.removeAttribute("aria-current")
    if (!all) links.get(current.id).setAttribute("aria-current", "true")
    whole.textContent = all ? t.one : t.whole
    print.textContent = all ? printAll : t.print // exam_sheet_controller.js prints what is on the screen
    article.dataset.view = all ? "all" : "one"
  }

  // Where a question starts: the first of a part with the part's title, its instructions and its passage.
  const startOf = (question) => {
    const part = question.closest(".exam-part")
    return part.querySelector(".exam-question") === question ? part : question
  }

  // +move+: he went there, so the question starts at the top of the screen and the keyboard goes on from it.
  function show(question, { move = true } = {}) {
    if (question !== current) stopAll()
    current = question
    seen.add(question.id)
    sessionStorage.setItem(seenKey, JSON.stringify([...seen]))
    mark(links.get(question.id))
    paint()
    if (!move) return
    question.tabIndex = -1
    question.focus({ preventScroll: true })
    settle(() => bringIntoView(startOf(question), [], { top: true }))
  }

  const follow = (event) => {
    const link = event.target.closest?.("a[href^='#exam-']")
    const question = link && document.getElementById(link.hash.slice(1))
    if (!question || event.ctrlKey || event.metaKey || event.shiftKey) return
    event.preventDefault()
    if (location.hash !== link.hash) history.pushState(null, "", link.hash)
    // on a phone the index closes behind him: the question is what he asked for
    if (index.contains(link) && matchMedia("(max-width: 600px)").matches) index.querySelector("details").open = false
    show(question)
  }
  const toAddress = () => show(named() ?? questions[0], { move: named() !== null })
  const toggleAll = () => {
    all = !all
    explanations.forEach((explanation) => explanation.whole(all))
    folds.forEach((fold) => { fold.open = all })
    paint()
    settle(() => bringIntoView(all ? article : startOf(current), [], { top: true }))
  }
  article.addEventListener("click", follow)
  whole.addEventListener("click", toggleAll)
  window.addEventListener("popstate", toAddress)
  whole.hidden = false
  // the question is what the keyboard lands on: a screen reader says its part too
  for (const part of parts) part.querySelector(".exam-question").setAttribute("aria-describedby", part.getAttribute("aria-labelledby"))
  // the passage and what comes under the explanation are closed until he wants them
  for (const fold of folds) fold.open = false
  if (named() && matchMedia("(max-width: 600px)").matches) index.querySelector("details").open = false
  for (const id of seen) if (links.has(id)) mark(links.get(id))
  toAddress()

  // a text he keeps closed is on the paper all the same
  const toPaper = () => {
    const closed = folds.filter((fold) => !fold.open)
    closed.forEach((details) => { details.open = true })
    window.addEventListener("afterprint", () => closed.forEach((details) => { details.open = false }), { once: true })
  }
  window.addEventListener("beforeprint", toPaper)

  return { destroy() { window.removeEventListener("popstate", toAddress); window.removeEventListener("beforeprint", toPaper) } }
}

// The name of a part may hold a formula: exam/sheet.js draws it with the other texts of the sheet.
const named = (text) => el("span", { class: "exam-text", "data-exam-text": "inline", text })

// The explanation of one question. Its parts are a list with one open at a time; «Avanti» at the end of a part closes it and opens the next.
function explain(node, labels, mark) {
  const parts = [...node.querySelectorAll(".explain-part")]
  let whole = false
  const open = (part) => {
    stopAll()
    parts.forEach((other) => { other.open = other === part })
  }
  const steppers = parts.map((part, i) => {
    const after = parts[i + 1]
    const go = after && button(named(labels.guide.next_part.replace("%{part}", after.dataset.speakName)), { class: "button explain-next" }, () => {
      open(after)
      const title = after.querySelector("summary")
      title.focus({ preventScroll: true })
      settle(() => bringIntoView(title, [], { top: true }))
    })
    const stepper = stepThrough(part, labels, { go, onDone: () => { if (parts.length > 1) mark(part.querySelector("summary")) } })
    // opened by hand: the others close, and the one he asked for stays under his eyes
    part.querySelector("summary")?.addEventListener("click", (event) => {
      if (whole || part.open) return
      event.preventDefault()
      open(part)
      settle(() => bringIntoView(part.querySelector("summary"), [], { top: true }))
    })
    return stepper
  })
  if (parts.length > 1) open(parts[0])
  return {
    whole(on) {
      whole = on
      if (on) steppers.forEach((stepper) => stepper.showAll())
      if (parts.length > 1) parts.forEach((part, i) => { part.open = on || i === 0 })
    }
  }
}

// The steps of a part: its rows from the server, one more at each press, the result at the end, then +go+ (the button to the next part).
function stepThrough(part, labels, { go, onDone }) {
  const rows = [...part.querySelectorAll(".example-step")]
  const result = part.querySelector(".example-result")
  const listen = part.querySelector(".speak-slot")
  const list = part.querySelector(".example-steps")
  list.setAttribute("aria-live", "polite") // as in the lessons: a screen reader says the step that opened
  let shown = 0
  const bar = stepControls({ ...labels, all_steps: labels.guide.all_steps }, { onNext: () => reveal(shown + 1), onAll: () => reveal(rows.length) })
  bar.node.dataset.nospeech = ""
  result.before(bar.node)
  if (go) result.after(go)
  const paint = () => {
    const complete = shown >= rows.length
    paintSteps(rows, shown, { ghost: shown === 0 })
    paintControls(bar, labels, { shown, total: rows.length })
    bar.node.hidden = complete
    listen.hidden = shown === 0 // it reads the steps he sees
    result.hidden = !complete
    if (go) go.hidden = !complete
    if (complete) onDone()
  }
  const reveal = (upTo) => {
    const first = rows[upTo > shown + 1 ? shown : upTo - 1]
    shown = upTo
    paint()
    if (shown === rows.length) { // the buttons are gone: the keyboard goes on from the step that opened
      first.tabIndex = -1
      first.focus({ preventScroll: true })
    }
    settle(() => bringIntoView(first, upTo === rows.length ? [result, go] : [bar.node]))
  }
  paint()
  return { showAll() { list.setAttribute("aria-live", "off"); shown = rows.length; paint() } } // the whole paper at once is not news to read out
}
