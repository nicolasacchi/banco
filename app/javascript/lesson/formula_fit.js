// How a formula sits in its line, which only the drawn page can say (D-335, D-437). A formula shorter than a line goes to the next line whole (lesson.css); what is left
// are three cases, found here and drawn by the stylesheet:
//   is-snug    a little longer than a whole line, alone or with the mark after it: a little smaller (`--fit`, never under SNUG) and it stays whole.
//   is-broken  longer than that: it goes on over a second line, between two brackets or two terms and never inside a bracket that fits on a line, and the words after it start where it ends. As a box of its own it would leave them a hole,
//              or be printed over them.
//   is-wide    a piece that cannot break (a root, a column of digits, a table of signs) is wider than the line: it stands on a line of its own, smaller as far as it
//              still reads (`--fit`, never under FLOOR), and scrolls only if that is not enough (`goes-on` fades the end while there is more).
// The smallest a formula or a table gets: 13 px where the text of a lesson or of a paper is 19.
const FLOOR = 0.7
// The smallest a formula in a sentence gets to stay on one line, and never under MIN_PX.
const SNUG = 0.85
const MIN_PX = 13
// Glyphs and borders do not shrink in proportion: a second look takes away the last pixels.
const PASSES = 3

// Makes each box small enough for what it holds (`--fit`, which the stylesheet multiplies its letters by), never under the floor.
export function shrink(boxes) {
  let left = boxes.map((node) => ({ node, fit: 1 }))
  for (let pass = 0; pass < PASSES && left.length > 0; pass += 1) {
    left = left.map((box) => ({ ...box, room: box.node.clientWidth, content: box.node.scrollWidth })).filter(({ room, content, fit }) => content > room + 1 && fit > FLOOR)
      .map(({ node, fit, room, content }) => ({ node, fit: Math.max(FLOOR, fit * (room / content) * 0.99) }))
    for (const { node, fit } of left) node.style.setProperty("--fit", fit.toFixed(3))
  }
}

const fade = ({ target }) => target.classList.toggle("goes-on", target.scrollLeft + target.clientWidth < target.scrollWidth - 2)

// The line the formula is on: the first parent that is not inline. +room+: what its padding leaves.
function lineOf(node) {
  let up = node.parentElement
  while (up.parentElement && getComputedStyle(up).display === "inline") up = up.parentElement
  const { paddingLeft, paddingRight } = getComputedStyle(up)
  const { width, right } = up.getBoundingClientRect()
  return { width, right, room: up.clientWidth - parseFloat(paddingLeft) - parseFloat(paddingRight) }
}

const piecesOf = (node) => [...node.querySelectorAll(".katex-base")]

// The box of the mark that is written right after the formula (span.nowrap), or null.
function markOf(node) {
  const mark = node.nextSibling
  if (mark?.nodeType !== Node.TEXT_NODE || !node.closest(".nowrap")) return null
  const range = document.createRange()
  range.selectNodeContents(mark)
  return range.getBoundingClientRect()
}

// Whether the mark after a formula that goes on over a second line has a line of its own: the last piece just fits, and Chrome breaks after it.
const markIsAlone = (node) => {
  const mark = markOf(node)
  return mark !== null && mark.top >= piecesOf(node).at(-1).getBoundingClientRect().bottom - 1
}

// How a formula stands now: too wide for its line in one piece, or on more than one line (with its mark, when it has one).
function look(node) {
  const line = lineOf(node)
  const pieces = piecesOf(node).map((piece) => piece.getBoundingClientRect())
  const withMark = node.closest(".nowrap")?.getBoundingClientRect().right ?? 0
  return {
    node, line,
    length: pieces.reduce((sum, piece) => sum + piece.width, 0),
    wide: line.width > 0 && (pieces.some((piece) => piece.right > line.right + 1) || (pieces.length === 1 && withMark > line.right + 1)),
    broken: pieces.length > 1 && (withMark > line.right + 1 || pieces.some((piece, i) => i > 0 && piece.left < pieces[i - 1].right - 1))
  }
}

// Makes each formula that is on two lines a little smaller, so that it stays whole with its mark; gives back those that did it.
function snug(broken) {
  const done = new Set()
  let left = broken.map((formula) => ({ ...formula, fit: 1, px: parseFloat(getComputedStyle(formula.node).fontSize) }))
  for (let pass = 0; pass < PASSES && left.length > 0; pass += 1) {
    const next = left.map((formula) => ({ ...formula, fit: formula.fit * Math.min(1, (formula.line.room - (markOf(formula.node)?.width ?? 0)) / formula.length) * 0.99 }))
    left = []
    for (const formula of next) {
      const reads = formula.fit >= SNUG && formula.fit * formula.px >= MIN_PX
      formula.node.classList.toggle("is-snug", reads)
      if (!reads) { formula.node.style.removeProperty("--fit"); continue }
      formula.node.style.setProperty("--fit", formula.fit.toFixed(3))
      left.push(formula)
    }
    left = left.map((formula) => ({ ...formula, ...look(formula.node) })).filter((formula) => {
      if (!formula.wide && !formula.broken) done.add(formula.node)
      return formula.wide || formula.broken
    })
  }
  for (const { node } of left) {
    node.classList.remove("is-snug")
    node.style.removeProperty("--fit")
  }
  return done
}

const isOpen = (atom) => atom.classList.contains("mopen")
const isClose = (atom) => atom.classList.contains("mclose")

// KaTeX lets a line break after every sign, also inside a bracket: (x + 4)(x − | 2). Here the formula may break between two brackets too, and what is inside a bracket is kept
// together (span.kept). Done once, to a formula that has to break; one whose brackets do not match (an interval ]1; 2[) is left as it is.
function keepBrackets(html) {
  if (html.dataset.brackets) return
  html.dataset.brackets = "1"
  const atoms = [...html.children].flatMap((base) => [...base.children])
  if (!atoms.some(isOpen)) return
  let depth = 0
  for (const atom of atoms) {
    depth += isOpen(atom) ? 1 : isClose(atom) ? -1 : 0
    if (depth < 0) return
  }
  if (depth !== 0) return
  for (const base of [...html.children]) {
    for (const atom of [...base.children]) {
      depth += isOpen(atom) ? 1 : isClose(atom) ? -1 : 0
      if (depth !== 0 || !isClose(atom) || !atom.nextElementSibling || !isOpen(atom.nextElementSibling)) continue
      const before = base.cloneNode(false)
      before.append(base.querySelector(":scope > .katex-strut").cloneNode(true)) // the height of the line
      while (atom.parentElement === base) {
        const first = [...base.children].find((child) => !child.classList.contains("katex-strut"))
        before.append(first)
      }
      base.before(before)
    }
  }
  let group = null
  for (const base of [...html.children]) {
    const inside = depth > 0
    for (const atom of base.children) depth += isOpen(atom) ? 1 : isClose(atom) ? -1 : 0
    if (!inside && depth > 0) {
      group = document.createElement("span")
      group.className = "kept"
      base.before(group)
    }
    if (group) group.append(base)
    if (depth === 0) group = null
  }
}

const CASES = ["is-wide", "is-snug", "is-broken", "is-tight", "goes-on"]

export function fitFormulas(root, selector) {
  const formulas = [...root.querySelectorAll(selector)]
  for (const node of formulas) {
    node.classList.remove(...CASES)
    node.style.removeProperty("--fit")
    node.querySelectorAll(".kept.is-loose").forEach((group) => group.classList.remove("is-loose"))
  }
  const first = formulas.map(look)
  const whole = snug(first.filter((formula) => formula.broken))
  const seen = first.filter(({ node }) => !whole.has(node))
  const wide = seen.filter((formula) => formula.wide).map(({ node }) => node)
  const broken = seen.filter((formula) => formula.broken && !formula.wide)
  wide.forEach((node) => node.classList.add("is-wide"))
  for (const { node } of broken) {
    keepBrackets(node.querySelector(".katex-html"))
    node.classList.add("is-broken")
  }
  // a bracket longer than a line breaks where it can
  const long = broken.flatMap(({ node, line }) => [...node.querySelectorAll(".kept")].filter((group) => [...group.children].reduce((sum, base) => sum + base.getBoundingClientRect().width, 0) > line.room))
  long.forEach((group) => group.classList.add("is-loose"))
  shrink(wide)
  broken.filter(({ node }) => markIsAlone(node)).forEach(({ node }) => node.classList.add("is-tight"))
  for (const node of wide) {
    fade({ target: node })
    node.addEventListener("scroll", fade, { passive: true })
  }
}

// Runs +fit+ now and again whenever +root+ changes size (another width, a box that opened): in the next frame, because it changes the height it is told about.
export function keepFitted(root, fit) {
  if (typeof ResizeObserver !== "function") return { destroy() {} }
  const observer = new ResizeObserver(() => requestAnimationFrame(fit))
  observer.observe(root)
  return { destroy() { observer.disconnect() } }
}
