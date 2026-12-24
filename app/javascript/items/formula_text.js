// The fields of a solution that hold a formula or words (D-432): a step's `math` and the solution's `final`. The ledger has both ways of writing them: with the
// markup of the items («$x = 3$», «$x^2 = 4$ \to pura», «perciò», a line of code) and as bare LaTeX with no dollar («\dfrac{14}{30} - \dfrac{25}{30}», «16a^2-24a+9»).
// A reader of markup prints the second one as code. This reads both: formulaNodes() takes the text and gives the inline nodes of markup_parser.js, or null when the text has
// nothing bare in it and is drawn as it always was. Only a sign that is never a word marks a bare formula: a LaTeX command, `^`, `{,}`, a thin space between digits.
// An underscore alone is not one (a blank «___», a name «peso_max»), nor is a lone backslash (the whole division of a program). Pure: markup.js draws.
import { inline } from "items/markup_parser"

const COMMAND = /\\[A-Za-z]{2,}/
const MARK = /\\[A-Za-z]{2,}|\^|\{,\}|\d\\[,;%]/
// a program, a cell or a pattern, where the `^` is a character to type: «=A1^2», «r = x ^ 2», «^[a-z]{2}»; «= 2x^2 + 3», «^{235}U» and «x ^2» are formulas, and so is any LaTeX command
const CODE = /^=[A-Z]|^\^(?!\{)|\s\^\s|\^=/
const GROUP = "\\{(?:[^{}]|\\{(?:[^{}]|\\{[^{}]*\\})*\\})*\\}"
// what stands for words or a name inside a formula, and the environments
const WORDS_IN_TEX = new RegExp(`\\\\(?:text[a-z]*|mathrm|operatorname|begin|end|ce|pu)\\s*${GROUP}`, "g")
// a word: four letters, an accented letter, or a run of two letters or more (or the Italian «e», «o») set beside a number or a letter with only a space between: «10^4 kg», «se x^2»
const WORD = /\p{L}{4}|[À-ÖØ-öø-ÿ]|[\p{L}\d)\]}]\s+(?:\p{L}{2,}|[eo](?=\s))|(?<!\p{L})\p{L}{2,}\s+[\p{L}\d(]/u
// the bare pieces of a sentence: a command with its groups, a power of a number or of one letter
const PIECE = new RegExp(`\\\\[A-Za-z]{2,}(?:\\s*${GROUP})*|(?<![\\p{L}\\d_])(?:\\d+|\\p{L})\\^(?:${GROUP}|[-−]?\\d+|\\p{L})(?![\\p{L}\\d_])`, "gu")

// «10^-4» and «2^10» written without braces: the whole number is the exponent, as it reads.
const exponents = (tex) => tex.replace(/\^([-−]\d+|\d{2,})/g, (_all, n) => `^{${n.replace("−", "-")}}`)

function isFormula(text) {
  return MARK.test(text) && !WORD.test(text.replace(WORDS_IN_TEX, "·").replace(new RegExp(COMMAND.source, "g"), " · "))
}

function pieces(text) {
  const out = []
  let last = 0
  for (const m of text.matchAll(PIECE)) {
    if (m.index > last) out.push({ t: "text", v: text.slice(last, m.index) })
    out.push({ t: "math", v: exponents(m[0]), bare: m[0] })
    last = m.index + m[0].length
  }
  if (last === 0) return [{ t: "text", v: text }]
  if (last < text.length) out.push({ t: "text", v: text.slice(last) })
  return out
}

export function formulaNodes(value) {
  const text = String(value ?? "").trim()
  if (!MARK.test(text) || (CODE.test(text) && !COMMAND.test(text))) return null
  if (!/\$|\*\*|\[\[/.test(text) && isFormula(text)) return [{ t: "math", v: exponents(text), bare: text }]
  const nodes = inline(text)
  const read = nodes.flatMap((node) => (node.t === "text" ? pieces(node.v) : [node]))
  return read.length === nodes.length && read.every((node) => !node.bare) ? null : read
}
