// example: a worked example with step reveal ("Mostra il passo successivo", "Mostra tutto"). Each step
// has its tag's verb and icon, what to do, and why. A step with a blank is a check (a faded example): the
// page has the step's reason and the question, not its result nor the steps after it; the server sends them
// after a right answer or the second try (A2, A9). With a `diagram` whose states match the steps one to one,
// revealing step i shows state i.
import { button, el, icon } from "lesson/dom"
import { renderCheck } from "lesson/blocks/check"
import { figureFor } from "lesson/blocks/diagram"
import { tagInfo } from "lesson/blocks/procedure"
import { renderInlineRich, renderMath, renderRich, scoped } from "lesson/text"
import { bringIntoView, settle } from "items/view"

// "Risolvi $(x - 1)^2 = x^2 + 5$." -> the lead word and the formula, so that the formula can be the big picture of the card.
export function splitProblem(text) {
  const m = String(text ?? "").trim().match(/^([^$\n]*?)\s*\$([^$]+)\$\s*[.!?:]?\s*$/)
  return m && m[2].includes("=") ? { lead: m[1], tex: m[2] } : null
}

function problemNode(text, ctx) {
  // in a bilingual lesson the problem is a sentence with its translation, never the lead word of a big formula (the lead is a string code cut out)
  const split = ctx.lang ? null : splitProblem(text)
  if (!split) return renderRich(text, ctx, { tiles: true })
  const box = el("div", { class: "problem-big" })
  if (split.lead) box.appendChild(el("p", { class: "problem-lead", text: split.lead }))
  box.appendChild(renderMath(split.tex, el("div", { class: "problem-eq" }), ctx, true))
  return box
}

export function render(block, ctx, loc) {
  const root = el("section", { class: "block example" })
  root.appendChild(el("div", { class: "example-problem" }, el("p", { class: "example-label" }, el("strong", { text: ctx.t.problem })), problemNode(block.problem_it, ctx)))
  const list = el("ol", { class: "example-steps", "aria-live": "polite" })
  const steps = block.steps.map((s) => ({ ...s }))
  let figure = null
  if (block.diagram) {
    const made = figureFor(block.diagram, ctx, { linked: true })
    figure = made.api
    root.appendChild(el("div", { class: "block-diagram" }, made.node))
  }
  const result = el("div", { class: "example-result", hidden: "" })
  let shown = ctx.showAll ? steps.length : 0
  let resultText = block.result_it ?? null
  // the table of the server's last answer to a blank: its steps and result are drawn with it in front of the block's (D-402)
  let answered = null
  const said = () => (ctx.lang && answered?.tr ? scoped(ctx, answered) : ctx)
  const rows = []
  const next = button(ctx.t.first_step, { class: "button" }, () => reveal(shown + 1))
  const all = button(ctx.t.all_steps, { class: "button secondary" }, () => reveal(steps.length))
  const count = el("span", { class: "reveal-count", "aria-live": "polite" })
  const note = el("p", { class: "hint example-note", role: "status" })
  const controls = el("p", { class: "example-controls" }, next, all, count)

  const stepNode = (step, i) => {
    const ctx = said()
    const info = step.tag ? tagInfo(ctx.subject, step.tag) : null
    const li = el("li", { class: "example-step", hidden: "" })
    li.appendChild(el("p", { class: "step-tag" }, info ? icon(info.icon, "step-ic") : null, el("strong", { text: info ? info.label_it : `${ctx.t.step} ${i + 1}` })))
    li.dataset.step = String(i + 1)
    const body = el("div", { class: "step-body" })
    if (step.do_it) body.appendChild(el("div", { class: "step-do" }, renderRich(step.do_it, ctx, { tiles: true })))
    li.appendChild(body)
    if (step.why_it) li.appendChild(el("div", { class: "step-why" }, el("span", { class: "why-label", text: `${ctx.t.why}: ` }), renderInlineRich(step.why_it, el("span"), ctx)))
    if (step.blank) {
      const gate = renderCheck(step.blank, ctx, { ...loc, step: i + 1 }, {
        onDone: (reply) => resolve(i, reply)
      })
      body.appendChild(el("div", { class: "step-blank" }, el("p", { class: "blank-label" }, icon("circle-help", "blank-ic"), el("strong", { text: ctx.t.your_turn })), gate.element))
    }
    return li
  }
  steps.forEach((s, i) => {
    const li = stepNode(s, i)
    rows.push(li)
    list.appendChild(li)
  })

  // the server's answer to a blank: the blank step's do_it and the steps after it
  const resolve = (index, reply) => {
    if (!Array.isArray(reply.steps)) return
    answered = reply
    const tail = reply.steps
    steps.splice(index, steps.length - index, ...tail.map((s) => ({ ...s })))
    for (const row of rows.splice(index)) row.remove()
    steps.slice(index).forEach((s, k) => {
      const li = stepNode(s, index + k)
      li.hidden = false
      // a blank sent to the teacher with «Per me va bene così» (D-396) is not «Sì.»: it says it was sent
      if (k === 0) li.appendChild(el("p", { class: "verdict verdict-right" }, icon("circle-check", "verdict-ic"), el("strong", { text: reply.status === "contested" ? ctx.t.checks.contested : ctx.t.right })))
      rows.push(li)
      list.appendChild(li)
    })
    if (reply.result_it) resultText = reply.result_it
    // the linked figure: the server's figure has the states of the steps now open (until now it stopped before the blank)
    if (reply.diagram && figure?.replaceData) figure.replaceData(reply.diagram)
    // the revealed steps after the blank stay hidden until asked, except the blank step itself
    for (let k = index + 1; k < rows.length; k++) rows[k].hidden = true
    shown = index + 1
    update()
    // the answered step takes the place of its question: its own verdict is the one to see (D-432)
    settle(() => bringIntoView(rows[index]?.querySelector(".verdict"), [controls, result], { with: rows[index] }))
  }

  function reveal(upTo) {
    const gate = steps.findIndex((s) => s.blank && !s.do_it)
    shown = gate >= 0 ? Math.min(upTo, gate + 1) : Math.min(upTo, steps.length)
    update()
  }
  function update() {
    // before the first step is asked for, a greyed preview of it (not a step with a question): what comes next
    const ghost = shown === 0 && steps.length > 0 && !steps[0].blank
    rows.forEach((row, i) => {
      const wasHidden = row.hidden
      const isGhost = ghost && i === 0
      row.classList.toggle("is-ghost", isGhost)
      if (isGhost) row.setAttribute("aria-hidden", "true")
      else row.removeAttribute("aria-hidden")
      row.hidden = i >= shown && !isGhost
      row.classList.toggle("is-current", i === shown - 1)
      row.classList.toggle("is-new", i === shown - 1 && wasHidden && !row.hidden && !isGhost)
    })
    next.firstChild.textContent = shown === 0 ? ctx.t.first_step : ctx.t.next_step_example
    count.textContent = ctx.t.steps_count.replace("%{n}", Math.min(shown, steps.length)).replace("%{total}", Math.max(block.steps_total ?? 0, steps.length))
    const gate = steps.findIndex((s) => s.blank && !s.do_it)
    const waiting = gate >= 0 && shown > gate
    const complete = shown >= steps.length && gate < 0
    next.disabled = waiting || complete
    all.disabled = waiting || complete
    note.textContent = waiting ? ctx.t.answer_first : ""
    if (resultText && complete) {
      result.hidden = false
      result.replaceChildren(el("p", { class: "example-label" }, icon("circle-check", "ex-ic"), el("strong", { text: ctx.t.result })), renderRich(resultText, said(), { tiles: true }))
    } else result.hidden = true
    if (figure?.setState && shown > 0) figure.setState(Math.min(shown, figure.total ?? shown) - 1)
  }
  root.append(list, controls, note, result)
  update()
  return root
}
