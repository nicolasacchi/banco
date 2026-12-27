// number: one text box. The decimal comma is the only separator; the server reads
// the text exactly (E-03). The unit, when the item has one, is a suffix on screen. The keys «−» and «,» sit after the box:
// the phone's decimal pad has no minus.
import { announceChange, el, handle, uid } from "items/dom"
import { commaKey, helperKeys, minusKey } from "items/helper_keys"
import { langOf, sides } from "items/bilingual"
import { plainText } from "items/markup_parser"

// The help line of the box: a whole-number check (`integer`, set by Lessons::StudentBody when the key and every accepted value are whole) says
// nothing about decimals, since no decimal is ever the answer (D-335).
const labelOf = (part, t) => (part.scientific ? t.number_scientific_label : part.integer ? t.number_integer_label : t.number_label)

// An exercise that says itself how to answer («Scrivi l'anno con quattro cifre.», the line under the box) is not told it twice (D-445): that sentence is the name of the
// box too, and the page's own line stays out.
export function render(part, ctx) {
  const id = uid("number")
  const format = sides(part, "answer_format", langOf(part))
  const label = format?.text ? plainText(format.text) : labelOf(part, ctx.t)
  const input = el("input", {
    id, type: "text", inputmode: part.scientific ? "text" : "decimal", autocomplete: "off", autocapitalize: "off", spellcheck: "false",
    class: "answer-input", "aria-label": label, lang: format?.text ? format.lang : null
  })
  const field = () => input
  const keys = helperKeys([minusKey(field, ctx.t), commaKey(field, ctx.t)], ctx.t)
  const row = el("div", { class: "field" }, input, keys, part.unit ? el("span", { class: "unit", text: part.unit }) : null)
  const wrapper = el("div", { class: "answer" }, format?.text ? null : el("label", { for: id, class: "hint", text: label }), row)
  // The helper keys write into the box without an input event.
  input.addEventListener("input", () => announceChange(wrapper))
  keys.addEventListener("click", () => announceChange(wrapper))
  return handle(wrapper, {
    raw: () => input.value.trim(),
    isEmpty: () => input.value.trim() === "",
    focus: () => input.focus(),
    draft: () => (input.value.trim() === "" ? "" : input.value),
    // A draft of another component (JSON text) is not a number.
    restore: (draft) => { if (typeof draft === "string" && !/^\s*[{[]/.test(draft)) input.value = draft }
  })
}
