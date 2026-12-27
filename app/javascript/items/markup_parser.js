// The restricted markup of agent text (X-02). Agent text is plain text: no HTML.
// Five things are recognised and nothing else:
//
//   **bold**            a keyword
//   $latex$             a formula, rendered by KaTeX with trust: false (\$ is a dollar)
//   [[code:x = 1]]      a program line, literal, up to the first "]]" and 40 characters (as in lessons, D-335)
//   [[it:parole]]       Italian words quoted inside target-language text (D-402), as the lessons read the span: {t: "lang", lang: "it"}
//   blank line          a new paragraph
//   1. 2. 3. lines      a numbered list (every line of the block starts with "n. ")
//
// parse() returns plain data, so it runs under Node in the tests; markup.js turns
// the data into DOM nodes with textContent, never innerHTML.

const LIST_LINE = /^\s*\d+[.)]\s+(.*)$/

export function parse(text, options = {}) {
  if (options.lists === "v2") return parseV2(text, options)
  const source = String(text ?? "").replace(/\r\n?/g, "\n").trim()
  if (source === "") return []
  return source.split(/\n\s*\n/).map((block) => {
    const lines = block.split("\n").filter((line) => line.trim() !== "")
    if (lines.length > 0 && lines.every((line) => LIST_LINE.test(line))) {
      return { type: "ol", items: lines.map((line) => inline(line.match(LIST_LINE)[1])) }
    }
    return { type: "p", children: inline(lines.map((line) => line.trim()).join(" ")) }
  })
}

// The words of a text with no markup, for a name that is text only (an aria-label): the characters of bold, code and quoted words, a formula as it is written.
export function plainText(text) {
  const words = (nodes) => nodes.map((node) => (node.children ? words(node.children) : node.v)).join("")
  return parse(text).flatMap((block) => (block.type === "ol" ? block.items : [block.children])).map(words).join(" ")
}

// Markup v2, for lessons only: also "- " lists and one nested level ("  - ", 2 to 4 spaces).
// Blocks: {type: "p", children} or {type: "ol" | "ul", items: [{children, sub: [[node]]}]}; an "ol" whose first
// number is not 1 also has start: n (a cell «2. Sinalefe» shows 2, D-335).
// The server refuses what is not valid (Lessons::Markup); this reader is lenient.
const ORDERED_V2 = /^(\d+)\.\s+(.*)$/
const BULLET_V2 = /^-\s+(.*)$/
const SUB_V2 = /^ {2,4}-\s+(.*)$/

// options.inline: the text is one run of inline markup (the text around the box of a typed gap): one paragraph, never a list, so «14.» or «- cm» is its text.
function parseV2(text, options) {
  if (options.inline) {
    const joined = String(text ?? "").replace(/\r\n?/g, "\n").split("\n").map((line) => line.trim()).filter(Boolean).join(" ")
    return joined === "" ? [] : [{ type: "p", children: inline(joined, options) }]
  }
  const lines = String(text ?? "").replace(/\r\n?/g, "\n").split("\n")
  const blocks = []
  let current = []
  const close = () => {
    if (current.length > 0) blocks.push(blockV2(current, options))
    current = []
  }
  for (const line of lines) {
    if (line.trim() === "") close()
    else current.push(line)
  }
  close()
  return blocks
}

function blockV2(lines, options) {
  const first = lines[0]
  const type = ORDERED_V2.test(first) ? "ol" : BULLET_V2.test(first) ? "ul" : "p"
  if (type === "p") return { type, children: inline(lines.map((line) => line.trim()).join(" "), options) }
  const marker = type === "ol" ? ORDERED_V2 : BULLET_V2
  const items = []
  for (const line of lines) {
    let m
    if ((m = line.match(marker))) items.push({ text: m[m.length - 1].trim(), subs: [] })
    else if ((m = line.match(SUB_V2)) && items.length > 0) items[items.length - 1].subs.push(m[1].trim())
    else if (items.length > 0) {
      const last = items[items.length - 1]
      if (last.subs.length > 0) last.subs[last.subs.length - 1] += ` ${line.trim()}`
      else last.text += ` ${line.trim()}`
    }
  }
  const block = { type, items: items.map((i) => ({ children: inline(i.text, options), sub: i.subs.map((s) => inline(s, options)) })) }
  const start = type === "ol" ? Number(first.match(ORDERED_V2)[1]) : 1
  if (start !== 1) block.start = start
  return block
}

// Lessons only (options.roles, A5): colour role spans [[role:text]] -> {t: "role", role, children}, links
// [text](scheda:SLUG) and [text](argomento:KEY) -> {t: "link", kind, target, children}, and the formula
// commands that an agent may not type (\htmlClass, \href, \def...) are refused. Ruby refuses far more
// (Lessons::Markup); this reader refuses what would open a hole in the browser and is lenient otherwise.
export class Refused extends Error {}

const FORBIDDEN_TEX = /\\(htmlClass|htmlId|htmlStyle|htmlData|href|url|includegraphics|def|gdef|edef|xdef|newcommand|renewcommand|providecommand|let|futurelet|global|char)(?![A-Za-z])/
const ROLE_NAME = /^[a-z]+([_-][a-z]+)*$/
const SPAN_HEAD = /^\[\[([a-z]+(?:[_-][a-z]+)*)(\|it)?:/
const LANG_SPANS = ["en", "es", "la", "it"] // D-402: [[it:..]] is Italian quoted inside target-language text
const RESERVED_SPANS = [...LANG_SPANS, "code", "g"]
const CODE_MAX = 40
const ITEM_SPAN = /^\[\[(?:code|it):/
const TERM = /^-?\p{L}[\p{L} '’()-]*$/u
const LINK = /^\[([^\]\[]+)\]\((scheda|argomento):([a-z0-9._-]*)\)/

export function checkTex(tex) {
  const hit = tex.match(FORBIDDEN_TEX)
  if (hit) throw new Refused(`a command that is not allowed in a formula (\\${hit[1]})`)
  let from = 0
  for (;;) {
    const at = tex.indexOf("\\role", from)
    if (at < 0) break
    from = at + 5
    if (/[A-Za-z]/.test(tex[at + 5] ?? "")) continue
    const m = tex.slice(at).match(/^\\role\{([^{}]*)\}\{/)
    if (!m) throw new Refused("\\role takes a role name and a formula")
    if (!ROLE_NAME.test(m[1])) throw new Refused("a colour role name that is not lowercase letters, hyphens and underscores")
  }
}

// Inline nodes: {t: "text", v}, {t: "bold", children}, {t: "math", v}, {t: "code", v}, {t: "lang", lang, v}.
export function inline(text, options = {}) {
  const roles = options.roles === true
  const nodes = []
  let buffer = ""
  const flush = () => {
    if (buffer !== "") nodes.push({ t: "text", v: buffer })
    buffer = ""
  }
  let i = 0
  while (i < text.length) {
    const ch = text[i]
    if (ch === "\\" && text[i + 1] === "$") {
      buffer += "$"
      i += 2
    } else if (ch === "$") {
      const end = closing(text, i + 1)
      if (end > i + 1) {
        flush()
        const tex = text.slice(i + 1, end).replace(/\\\$/g, "$")
        if (roles) checkTex(tex)
        nodes.push({ t: "math", v: tex })
        i = end + 1
      } else {
        buffer += ch
        i += 1
      }
    } else if (ch === "*" && text[i + 1] === "*") {
      const end = text.indexOf("**", i + 2)
      if (end > i + 2) {
        flush()
        nodes.push({ t: "bold", children: inline(text.slice(i + 2, end), options) })
        i = end + 2
      } else {
        buffer += "**"
        i += 2
      }
    } else if (roles && !options.inRole && ch === "[" && text[i + 1] === "[" && SPAN_HEAD.test(text.slice(i))) {
      const head = text.slice(i).match(SPAN_HEAD)
      const name = head[1]
      const start = i + head[0].length
      if (!head[2] && (LANG_SPANS.includes(name) || name === "code" || name === "g")) {
        // [[en:..]] [[es:..]] [[la:..]] [[it:..]] plain words; [[code:..]] literal, up to the first "]]"; [[g:term]] or [[g:term|words]] a glossary word (D-266, D-412)
        const span = plainSpan(text, start, name)
        if (span) {
          flush()
          if (name === "code") nodes.push({ t: "code", v: span.body })
          else if (name === "g") nodes.push({ t: "gloss", ...glossParts(span.body) })
          else nodes.push({ t: "lang", lang: name, v: span.body })
          i = span.end + 2
          continue
        }
        buffer += ch
        i += 1
        continue
      }
      const end = text.indexOf("]]", start)
      if (end > start && !RESERVED_SPANS.includes(name)) {
        flush()
        const node = { t: "role", role: name, children: inline(text.slice(start, end), { ...options, inRole: true }) }
        const lang = head[2] ? "it" : options.target
        if (lang) node.lang = lang
        nodes.push(node)
        i = end + 2
      } else {
        buffer += ch
        i += 1
      }
    } else if (!roles && ch === "[" && ITEM_SPAN.test(text.slice(i, i + 8))) {
      // items (no roles) know two spans, drawn as the lessons draw them: a program line ([[code:..]], D-335) and Italian quoted inside target text ([[it:..]], D-402)
      const name = text.slice(i + 2, text.indexOf(":", i))
      const span = plainSpan(text, i + name.length + 3, name)
      if (span) {
        flush()
        nodes.push(name === "code" ? { t: "code", v: span.body } : { t: "lang", lang: name, v: span.body })
        i = span.end + 2
      } else {
        buffer += ch
        i += 1
      }
    } else if (roles && ch === "[" && LINK.test(text.slice(i))) {
      const m = text.slice(i).match(LINK)
      flush()
      nodes.push({ t: "link", kind: m[2], target: m[3], children: inline(m[1], options) })
      i += m[0].length
    } else {
      buffer += ch
      i += 1
    }
  }
  flush()
  return nodes
}

// [[g:term]] or [[g:term|words]] (D-412: the words drawn, an inflected form of the term): {term, text?}, null when either is not a word.
function glossParts(body) {
  const [term, shown] = body.split("|", 2).map((s) => s.trim())
  if (!TERM.test(term) || (body.includes("|") && !TERM.test(shown ?? ""))) return null
  return shown ? { term, text: shown } : { term }
}

// { body, end } of the plain span [[name:body]] whose head ends at +start+ (name: code, g or a language), where +end+ is the index of its "]]"; null when it is
// empty, not closed, a code span longer than CODE_MAX or a glossary term that is not a word. Roles (lessons) and items read the spans through this one place.
function plainSpan(text, start, name) {
  const end = text.indexOf("]]", start)
  const body = end > start ? text.slice(start, end) : ""
  const valid = end > start && body.trim() !== "" && (name !== "code" || body.length <= CODE_MAX) && (name !== "g" || glossParts(body))
  return valid ? { body, end } : null
}

// Index of the next unescaped "$" at or after +from+, or -1.
function closing(text, from) {
  for (let i = from; i < text.length; i++) {
    if (text[i] === "\\") i += 1
    else if (text[i] === "$") return i
  }
  return -1
}
