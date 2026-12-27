// A number and its unit stay on one line in an exercise (D-445): «12 €», «€ 12», «35 %», «300 km/h», «1 500 000 km²», and a formula with the unit beside it, «$2,5$ kg»
// or «25 $m^2$». They become one {t: "nowrap"} node, as a formula with its mark is (items/formula_punct.js): the characters are the ones written, so a copy and
// a screen reader have the same text. A long number written with spaces is kept whole with no unit too. Pure, like the parser.
const SPACE = "[ \\u00a0\\u202f]"
const AMOUNT = `[-\u2212\u2013+±≈]?(?:\\d{1,3}(?:${SPACE}\\d{3})+(?!\\d)(?:,\\d+)?|\\d+(?:[.,/]\\d+)*)`
const CURRENCY = "[€$£¥]|euro|EUR|USD|GBP"
const METRIC = "(?:da|[pnµμmcdhkKMGT])?(?:mol|cal|bar|eV|Wh|Pa|Hz|bit|byte|[mglLstJNWVAFCKBΩ])|min|h|ha|px|dB|°\\s?[CF]?"
// a unit, or two with a bar: «km/h», «€/kg», «g/cm³»; an exponent as a small digit or a plain one
const UNIT = `(?:[%‰]|(?:${CURRENCY}|${METRIC})[²³23]?(?:/(?:${METRIC})[²³23]?)?)(?![\\p{L}\\d'’])`

const PIECE = new RegExp(`(?<![\\p{L}\\d.,/])(?:(?:[€$£¥]${SPACE}+)?${AMOUNT}(?:${SPACE}+${UNIT})?)`, "gu")
const AFTER = new RegExp(`^${SPACE}+${UNIT}`, "u")
const BEFORE = new RegExp(`(?<![\\p{L}\\d.,/])${AMOUNT}${SPACE}+$`, "u")
const ALONE = new RegExp(`^${AMOUNT}$`, "u")
// a formula that is only a unit: «m^2», «\text{ km}», «\%», «^\circ C»
const UNIT_TEX = new RegExp(`^\\s*(?:\\\\[,;: ]\\s*)?(?:\\\\(?:text|mathrm|textrm|rm)\\s*\\{?\\s*${UNIT}.{0,12}|\\\\(?:%|degree|euro|Omega).{0,6}|(?:\\{\\})?\\^\\{?\\\\circ.{0,12}|${UNIT}(?:\\^\\{?[23]\\}?)?)\\s*$`, "u")

const isSpaced = (text) => new RegExp(SPACE).test(text)

// The unit written right after a formula: « km» of « km, poi», else "".
export const unitAfter = (text) => text.match(AFTER)?.[0] ?? ""

// The number written right before a formula that is only a unit: «25 » of «misura 25 », else "".
export const numberBefore = (text, tex) => (UNIT_TEX.test(tex) ? text.match(BEFORE)?.[0] ?? "" : "")

// The text nodes of +nodes+ cut around each number with its unit, and a bold number joined to the unit after it («**12** km»).
export function glueUnits(nodes) {
  const out = []
  for (let i = 0; i < nodes.length; i++) {
    const node = nodes[i]
    if (node.t === "bold" && nodes[i + 1]?.t === "text" && node.children.length === 1 && node.children[0].t === "text" && ALONE.test(node.children[0].v)) {
      const text = nodes[i + 1].v
      const unit = unitAfter(text)
      if (unit) {
        out.push({ t: "nowrap", children: [node, { t: "text", v: unit }] })
        nodes = [...nodes.slice(0, i + 1), { t: "text", v: text.slice(unit.length) }, ...nodes.slice(i + 2)]
        continue
      }
    }
    if (node.t !== "text") { out.push(node); continue }
    let last = 0
    for (const m of node.v.matchAll(PIECE)) {
      if (!isSpaced(m[0])) continue // «12%» or «7» has no place to break
      if (m.index > last) out.push({ t: "text", v: node.v.slice(last, m.index) })
      out.push({ t: "nowrap", children: [{ t: "text", v: m[0] }] })
      last = m.index + m[0].length
    }
    if (last === 0) out.push(node)
    else if (last < node.v.length) out.push({ t: "text", v: node.v.slice(last) })
  }
  return out
}
