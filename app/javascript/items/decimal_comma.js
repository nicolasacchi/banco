// A decimal comma inside a formula (D-411). KaTeX draws a plain comma between two digits as punctuation with a space after it, so `$1,5$` reads «1, 5»,
// two numbers; the decimal comma is written `1{,}5`. Authors are asked to write it so (W-MATH-DECIMAL-COMMA, lib/validation/decimal_comma.rb, which mirrors this
// file), but the texts that are stored already hold the bare comma: the pages rewrite a comma between two digits, with no space around it, to `{,}` before
// KaTeX (items/markup.js for an item, lesson/text.js for a lesson, the render check and the item shots draw through the same two). In our course a list inside a
// formula uses «;» («(2; 4)»), and a comma followed by a space is a list: only digit, comma, digit is a decimal. A \ce{} or \pu{} group is left alone (mhchem
// reads its own text). Pure.
const CHEM = /\\(?:ce|pu)\s*\{/g

// The index after the brace that closes the group opened just before +from+ (the end of the text when it never closes).
function groupEnd(tex, from) {
  let depth = 1
  for (let i = from; i < tex.length; i++) {
    if (tex[i] === "\\") i += 1
    else if (tex[i] === "{") depth += 1
    else if (tex[i] === "}" && --depth === 0) return i + 1
  }
  return tex.length
}

const decimal = (piece) => piece.replace(/(\d),(?=\d)/g, "$1{,}")

export function decimalCommas(tex) {
  const text = String(tex)
  if (!text.includes(",")) return text
  let out = ""
  let at = 0
  CHEM.lastIndex = 0
  for (let m = CHEM.exec(text); m; m = CHEM.exec(text)) {
    if (m.index < at) continue
    const end = groupEnd(text, m.index + m[0].length)
    out += decimal(text.slice(at, m.index)) + text.slice(m.index, end)
    at = end
    CHEM.lastIndex = end
  }
  return out + decimal(text.slice(at))
}
