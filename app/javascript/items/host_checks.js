// What the render hosts of the server's Chrome share (items/render_host.js, exam/render_host.js): the errors of the page, a bound on every wait, and the
// findings about a layout and about markup that did not draw. Aids for a reviewer, never a verdict of the content.
import { rawMarkupIn } from "lesson/raw_markup"

// The browser's notice that an observer changed a size again in the same frame: it is told in the next one, and nothing is lost.
const HARMLESS = /^ResizeObserver loop /

// The exceptions, the refusals of the page's policy and the console's errors and warnings from now on, as they come: [message].
export function watchErrors() {
  const errors = []
  const note = (message) => errors.push(String(message).slice(0, 300))
  window.addEventListener("error", (event) => { if (!HARMLESS.test(event.message)) note(event.message || event.error) })
  window.addEventListener("unhandledrejection", (event) => note(event.reason?.message ?? event.reason))
  window.addEventListener("securitypolicyviolation", (event) => note(`blocked by the page's policy: ${event.violatedDirective} ${event.blockedURI}`))
  for (const level of ["error", "warn"]) {
    const original = console[level].bind(console)
    console[level] = (...args) => { note(`console.${level}: ${args.map(String).join(" ")}`); original(...args) }
  }
  return errors
}

// waitFor(what, promise): a bound on every wait, so that a page that never settles answers by name instead of leaving the server's Chrome to give up on it.
export function boundedWait(limitMs) {
  const readyBy = performance.now() + limitMs
  return (what, promise) => new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`waited more than ${limitMs / 1000} s for ${what}`)), Math.max(0, readyBy - performance.now()))
    Promise.resolve(promise).then(resolve, reject).finally(() => clearTimeout(timer))
  })
}

// A web font is fetched when text first wears it: every face is loaded before anything is measured, or the text is measured in the fallback.
export async function fontsReady(waitFor) {
  await waitFor("the fonts", document.fonts?.ready)
  if (document.fonts) await waitFor("the fonts", Promise.allSettled([...document.fonts].map((face) => face.load())))
}

export async function settle() {
  await new Promise((resolve) => {
    const timer = setTimeout(resolve, 120)
    requestAnimationFrame(() => requestAnimationFrame(() => { clearTimeout(timer); resolve() }))
  })
  await new Promise((resolve) => setTimeout(resolve, 90))
}

export const pageHeight = () => Math.max(document.documentElement.scrollHeight, document.body.scrollHeight)

const text = (node) => (node.textContent || "").replace(/\s+/g, " ").trim().slice(0, 60)
const describe = (node) => `${node.tagName.toLowerCase()}${typeof node.className === "string" && node.className.trim() ? `.${node.className.trim().split(/\s+/)[0]}` : ""}`
const OVERFLOW_CULPRITS = 4

// What is really cut or pushes the page, not a layout that is meant to bleed (the action bar's negative margins reach the card's edges, so the box
// of its parent holds 30 px more than it shows: nothing is lost there). Three things count, as the lesson render check reads them:
//  - the page wider than the window;
//  - a box that clips or scrolls (overflow-x hidden, clip, auto or scroll) whose content is wider than it: a long formula that scrolls sideways, a
//    box that cuts its text;
//  - something drawn outside the window (its own box crosses the left or right edge) that no such box holds: the culprit of a wide page.
const clips = (style) => style.overflowX !== "visible"
function clipperOf(node) {
  for (let up = node.parentElement; up && up !== document.body && up !== document.documentElement; up = up.parentElement) {
    if (clips(getComputedStyle(up))) return up
  }
  return null
}

// [{ code, message, where }] of the whole page.
export function overflowFindings(code) {
  const out = []
  const doc = document.documentElement
  if (doc.scrollWidth > window.innerWidth + 1) out.push({ code, message: `the page is ${doc.scrollWidth} px wide in a ${window.innerWidth} px window`, where: "page" })
  const wide = []
  for (const node of document.body.querySelectorAll("*")) {
    if (node.closest(".sr-only") || node.namespaceURI !== document.documentElement.namespaceURI) continue // SVG and MathML inside are not boxes
    if (node.clientWidth < 3 || node.closest(".katex-mathml")) continue
    const style = getComputedStyle(node)
    if (clips(style) && node.scrollWidth > node.clientWidth + 3) {
      wide.push({ node, scrolls: style.overflowX === "auto" || style.overflowX === "scroll" })
      continue
    }
    if (clips(style) || clipperOf(node)) continue // a box that holds it clips or scrolls it: that box is the finding, not this
    const rect = node.getBoundingClientRect()
    if (rect.width > 0 && (rect.right > window.innerWidth + 1 || rect.left < -1) && getComputedStyle(node).display !== "inline")
      wide.push({ node, scrolls: false, outside: true })
  }
  // the innermost ones say where the width comes from
  const inner = wide.filter(({ node }) => !wide.some((other) => other.node !== node && node.contains(other.node)))
  for (const { node, scrolls, outside } of inner.slice(0, OVERFLOW_CULPRITS)) {
    const where = text(node) || describe(node)
    let message
    if (outside) message = `${describe(node)} is drawn outside the window (${Math.round(node.getBoundingClientRect().left)} to ${Math.round(node.getBoundingClientRect().right)} px of ${window.innerWidth})`
    else if (scrolls) message = `${describe(node)} scrolls sideways: ${node.scrollWidth} px of content in a ${node.clientWidth} px box`
    else message = `${describe(node)} cuts its content: ${node.scrollWidth} px of content in a ${node.clientWidth} px box`
    out.push({ code, message, where })
  }
  return out
}

// [{ code, message, where }] of what did not draw under +root+: a formula KaTeX refused, markup printed as text, and the errors noted so far (taken out).
export function drawingFindings(root, code, errors, name) {
  const out = []
  for (const bad of root.querySelectorAll(".katex-error"))
    out.push({ code, message: `KaTeX cannot draw "${text(bad)}": ${bad.getAttribute("title") || "parse error"}`, where: "formula" })
  const hit = rawMarkupIn(root)
  if (hit) out.push({ code, message: `markup printed as text: "${hit.text.slice(0, 60)}"`, where: text(hit.where) || name })
  for (const message of errors.splice(0)) out.push({ code, message: `exception: ${message}`, where: "page" })
  return out
}
