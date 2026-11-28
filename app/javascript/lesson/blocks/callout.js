// callout: a box with a big icon, a small fixed label (Consiglio, Attenzione, Ricorda, Regola), an optional title on its own line and a short text.
import { el, icon } from "lesson/dom"
import { insideControl, renderInlineRich, renderRich } from "lesson/text"

const ICONS = { tip: "tip", warning: "warning", remember: "remember", rule: "rule" }

export function render(block, ctx) {
  const kind = block.kind
  const label = ctx.t.callout[kind]
  return el("aside", { class: `block callout callout-${kind}`, "aria-label": label },
    icon(ICONS[kind] ?? "info", "callout-ic"),
    el("div", { class: "callout-main" },
      el("p", { class: "callout-head" }, el("strong", { text: label })),
      // the title holds the same inline markup as the text (a formula: D-310); it is a line of its own under the label, never «Consiglio: Stanze: in cucina» (D-412)
      block.title_it ? el("p", { class: "callout-title" }, renderInlineRich(block.title_it, el("span"), insideControl(ctx))) : null,
      el("div", { class: "callout-body" }, renderRich(block.text_it, ctx))))
}
