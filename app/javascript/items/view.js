// Where the page stands after each step (D-432). The focus never moves the page (items/dom.js, handle): the page says what must be on the screen, here.
// A sticky or fixed bar covers what is under it, so «on the screen» is the band between the bars. Practice, the sitting, the warm-up and the checks of a lesson use this one place.
const TOP_BARS = ".topbar, .comment-banner, .l2-top"
const BOTTOM_BARS = ".sticky-actions, .l2-bar"
const GAP = 8
// how long a step keeps its place while the page is still drawing (a font, the list of exercises, a figure), unless he touches the page first
const SETTLE_MS = 3000
const HANDS = ["pointerdown", "wheel", "touchstart", "keydown"]

const shown = (node) => !!node && node.isConnected && node.getClientRects().length > 0
const held = (node) => ["sticky", "fixed"].includes(getComputedStyle(node).position)
const holding = (selector) => Array.from(document.querySelectorAll(selector)).filter((bar) => shown(bar) && held(bar))

// The part of the window that no bar covers, in window pixels: { top, bottom }.
export function visibleBand() {
  const px = (value) => parseFloat(value) || 0
  const top = holding(TOP_BARS).map((bar) => px(getComputedStyle(bar).top) + bar.offsetHeight)
  const maths = window.mathVirtualKeyboard // MathLive's own, at the bottom of the window while it is open
  const keyboard = maths?.visible ? Math.round(maths.boundingRect.height) : 0
  const bottom = holding(BOTTOM_BARS).map((bar) => px(getComputedStyle(bar).bottom) + bar.offsetHeight)
  return { top: Math.max(0, ...top), bottom: window.innerHeight - Math.max(keyboard, ...bottom) }
}

// Puts `first` on the screen from its first line, with what follows it (`after`). When all of it fits between the bars the page moves as little as it can, so the answer above stays in
// sight; when it does not, `first` starts at the top, so that as much as possible of what follows is there to read. `top: true` always starts `first` at the top; `with`: a part
// above `first` (the row the message is about) that is shown too when there is room. A line inside a bar that stays on the screen is always there: only `with` is brought.
export function bringIntoView(first, after = [], { top = false, with: above = null } = {}) {
  if (!shown(first)) return
  if (holding(BOTTOM_BARS).some((bar) => bar.contains(first))) return above ? bringIntoView(above) : undefined
  const band = visibleBand()
  const [ceiling, floor] = [band.top + GAP, band.bottom - GAP]
  const room = floor - ceiling
  const box = first.getBoundingClientRect()
  const follows = after.filter((node) => shown(node) && !held(node)).map((node) => node.getBoundingClientRect()).filter((r) => r.top >= box.top)
  const end = Math.max(box.bottom, ...follows.map((r) => r.bottom))
  const higher = shown(above) ? Math.min(above.getBoundingClientRect().top, box.top) : box.top
  const start = end - higher <= room ? higher : box.top
  let by = 0
  if (top || end - start > room || start < ceiling) by = start - ceiling
  else if (end > floor) by = end - floor
  if (Math.abs(by) >= 1) window.scrollBy({ top: by, behavior: "instant" })
}

// Whether the whole of `node` is on the screen.
export function inView(node) {
  if (!shown(node)) return false
  const band = visibleBand()
  const box = node.getBoundingClientRect()
  return box.top >= band.top && box.bottom <= band.bottom
}

let release = () => {}

// Runs `place` now, and again whenever the page changes height in the next moments; his first touch, key or wheel ends it, and so does the next step.
export function settle(place) {
  release()
  place()
  const observer = new ResizeObserver(place)
  observer.observe(document.body)
  const end = () => {
    observer.disconnect()
    clearTimeout(timer)
    for (const type of HANDS) window.removeEventListener(type, end, true)
  }
  const timer = setTimeout(end, SETTLE_MS)
  for (const type of HANDS) window.addEventListener(type, end, { capture: true, passive: true })
  release = end
}

// An exercise opens: +start+ (its number, or its card) goes to the top of the band. On a page he has just reached (`arriving`) the page stays where it is when the
// whole question is on the screen already, under the page's own title.
export function openAt(start, question, { arriving = false } = {}) {
  closeMathsKeyboard()
  settle(() => { if (!(arriving && inView(question))) bringIntoView(start, [], { top: true }) })
}

// The maths keyboard goes with the exercise it was opened for; left open it would cover the verdict and the next question.
export function closeMathsKeyboard() {
  if (window.mathVirtualKeyboard?.visible) window.mathVirtualKeyboard.hide()
}

// A device with a finger and no mouse: the focus in a typed answer opens its keyboard over half the screen, so there it waits for his tap.
export const touchOnly = () => window.matchMedia("(hover: none) and (pointer: coarse)").matches
