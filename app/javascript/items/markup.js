// Renders agent text with the restricted markup (markup_parser.js) into DOM nodes.
// Text goes in with createTextNode: nothing an agent writes can become HTML.
// Formulas go through KaTeX with trust: false (no \href, \url, \includegraphics).
import katex from "katex"
import { parse } from "items/markup_parser"
import { glueFormulas } from "items/formula_punct"
import { formulaNodes } from "items/formula_text"
import { glueUnits, numberBefore, unitAfter } from "items/number_units"
import { decimalCommas } from "items/decimal_comma"

const OPTIONS = { trust: false, strict: "ignore", output: "htmlAndMathml" }

// \ce{} and \pu{} (D-282) are macros of KaTeX's contrib/mhchem, which only the pages that draw chemistry need. Loaded once, on the
// first formula that uses them (or by a caller that knows it will, through ensureChem()).
let chemLoading = null
export function ensureChem() {
  chemLoading ??= import("katex/mhchem").catch((error) => { chemLoading = null; throw error })
  return chemLoading
}

// Targets whose \ce formula waits for mhchem: target -> latex. A target that is drawn again meanwhile (an expression preview that
// changes) leaves the map, so the late draw never overwrites newer content.
const waiting = new WeakMap()

function draw(latex, target, throwOnError) {
  katex.render(latex, target, { ...OPTIONS, throwOnError })
}

function undefinedChem(error) {
  return error instanceof katex.ParseError && /Undefined control sequence: \\(ce|pu)\b/.test(error.message)
}

// Synchronous, like every caller: a formula that needs mhchem before it is loaded shows as plain text for the moment (never as an
// error), and is drawn once mhchem arrives. If mhchem fails to load it stays plain text.
export function renderMath(latex, target) {
  waiting.delete(target)
  try {
    try {
      draw(latex, target, true)
    } catch (error) {
      if (undefinedChem(error)) {
        target.textContent = latex
        waiting.set(target, latex)
        ensureChem().then(() => {
          if (waiting.get(target) !== latex) return
          waiting.delete(target)
          renderMath(latex, target)
        }, () => {})
        return target
      }
      draw(latex, target, false)
    }
  } catch (_error) {
    target.textContent = latex
  }
  return target
}

const UNITS = { before: numberBefore, after: unitAfter }

function inlineNodes(nodes, parent, glued = false) {
  for (const node of glued ? nodes : glueUnits(glueFormulas(nodes, UNITS))) {
    if (node.t === "text") {
      parent.appendChild(document.createTextNode(node.v))
    } else if (node.t === "bold") {
      const strong = document.createElement("strong")
      inlineNodes(node.children, strong)
      parent.appendChild(strong)
    } else if (node.t === "nowrap") {
      // a formula with the mark next to it (D-335), a number with its unit (D-445): kept on one line
      const span = document.createElement("span")
      span.className = "nowrap"
      inlineNodes(node.children, span, true)
      parent.appendChild(span)
    } else if (node.t === "code") {
      const code = document.createElement("code")
      code.className = "code-span"
      code.textContent = node.v
      parent.appendChild(code)
    } else if (node.t === "lang") {
      // Italian words quoted inside target-language text (D-402): lang="it" is the voice's cue, as in a lesson's language span
      const span = document.createElement("span")
      span.className = `lang lang-${node.lang}`
      span.setAttribute("lang", node.lang)
      span.textContent = node.v
      parent.appendChild(span)
    } else if (node.t === "math") {
      const span = document.createElement("span")
      span.className = "math"
      parent.appendChild(renderMath(decimalCommas(node.v), span)) // a bare decimal comma is drawn «1, 5» by KaTeX: written {,} (D-411)
    }
  }
}

// Blocks (paragraphs, numbered lists) as a fragment. options.lists "v2" (lessons only) also
// renders "- " lists and one nested level.
export function renderMarkup(text, options = {}) {
  const fragment = document.createDocumentFragment()
  for (const block of parse(text, options)) {
    if (options.lists === "v2" && block.type !== "p") {
      const list = document.createElement(block.type)
      if (block.start) list.setAttribute("start", String(block.start))
      for (const item of block.items) {
        const li = document.createElement("li")
        inlineNodes(item.children, li)
        if (item.sub.length > 0) {
          const nested = document.createElement("ul")
          for (const sub of item.sub) {
            const subItem = document.createElement("li")
            inlineNodes(sub, subItem)
            nested.appendChild(subItem)
          }
          li.appendChild(nested)
        }
        list.appendChild(li)
      }
      fragment.appendChild(list)
    } else if (block.type === "ol") {
      const ol = document.createElement("ol")
      for (const item of block.items) {
        const li = document.createElement("li")
        inlineNodes(item, li)
        ol.appendChild(li)
      }
      fragment.appendChild(ol)
    } else {
      const p = document.createElement("p")
      inlineNodes(block.children, p)
      fragment.appendChild(p)
    }
  }
  return fragment
}

// Inline only, into an existing element (labels, table cells, options): the first
// paragraph's inline content, further blocks appended after it.
export function renderInline(text, target) {
  const blocks = parse(text)
  if (blocks.length === 1 && blocks[0].type === "p") {
    inlineNodes(blocks[0].children, target)
  } else {
    target.appendChild(renderMarkup(text))
  }
  return target
}

// The fields of a solution that hold a formula or words, a step's `math` and the `final` (D-432): bare LaTeX is drawn as the formula it is, everything else as
// renderInline draws it. A piece KaTeX does not know (a program's text that looks like a command) stays as it is written.
export function renderFormula(text, target) {
  const nodes = formulaNodes(text)
  if (!nodes) return renderInline(text, target)
  inlineNodes(nodes.map((node) => (node.bare && !drawable(node.v) ? { t: "text", v: node.bare } : node)), target)
  return target
}

function drawable(tex) {
  try {
    katex.renderToString(decimalCommas(tex), { ...OPTIONS, throwOnError: true })
    return true
  } catch (error) {
    return undefinedChem(error)
  }
}

// Agent text that the server put in the page as plain text, marked `data-markup`, drawn again under +root+ with the reader of the items: `data-markup="block"` is
// the item page's own (renderMarkup: paragraphs and numbered lists, as the stem of an item is drawn), "formula" the reader of a solution's formula fields
// (renderFormula), any other value the inline one (renderInline).
// The text is read with textContent and rebuilt as DOM nodes.
export function drawMarked(root) {
  for (const node of root.querySelectorAll("[data-markup]")) {
    const text = node.textContent
    node.textContent = ""
    const kind = node.getAttribute("data-markup")
    if (kind === "block") node.appendChild(renderMarkup(text))
    else if (kind === "formula") renderFormula(text, node)
    else renderInline(text, node)
  }
}
