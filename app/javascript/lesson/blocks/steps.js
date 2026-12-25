// The steps of a worked example shown one at a time: the lesson's `example` block draws its rows with them, the explanation of an exam question (exam/guide.js)
// has its rows from the server. The words are the lesson's: «Mostra il primo passo», «Mostra il passo successivo», «passo 2 di 5».
import { button, el } from "lesson/dom"

// { next, all, count, node }: the row of controls under the steps.
export function stepControls(t, { onNext, onAll }) {
  const next = button(t.first_step, { class: "button" }, onNext)
  const all = button(t.all_steps, { class: "button secondary" }, onAll)
  const count = el("span", { class: "reveal-count", "aria-live": "polite" })
  return { next, all, count, node: el("p", { class: "example-controls" }, next, all, count) }
}

// Shows the first `shown` rows and marks the last of them; `ghost`: before the first is asked for, a greyed preview of it.
export function paintSteps(rows, shown, { ghost = false } = {}) {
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
}

export function paintControls({ next, count }, t, { shown, total }) {
  next.firstChild.textContent = shown === 0 ? t.first_step : t.next_step_example
  count.textContent = t.steps_count.replace("%{n}", shown).replace("%{total}", total)
}
