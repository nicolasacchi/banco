// banco-page kit 1.1: small helpers for the page around a scene (banco/game and banco/stage use them, banco/game exports them).
// An element is only made here with text and other elements, never with markup.

const kept = (list) => list.flat(Infinity).filter((c) => c !== null && c !== undefined && c !== false && c !== "")

// el("p", { class: "x", onclick: f, "aria-label": "y" }, "text", child)
export function el(tag, props = {}, ...children) {
  const node = document.createElement(tag)
  for (const [key, value] of Object.entries(props)) {
    if (value === null || value === undefined || value === false) continue
    if (key.startsWith("on")) node.addEventListener(key.slice(2), value)
    else if (key === "class") node.className = value
    else if (key === "value") node.value = value
    else node.setAttribute(key, value === true ? "" : value)
  }
  node.append(...kept(children))
  return node
}

export const put = (node, ...children) => { node.replaceChildren(...kept(children)); return node }

export const button = (label, onclick, kind = "", props = {}) => el("button", { type: "button", class: `g-btn ${kind}`.trim(), onclick, ...props }, label)
export const strong = (text) => el("strong", {}, text)
// 3/4 drawn as a fraction, read as "3 fratto 4"
export const fraction = (n, d) => el("span", { class: "g-frac", role: "img", "aria-label": `${n} fratto ${d}` }, el("span", {}, String(n)), el("span", {}, String(d)))

const SHAPES = {
  back: "M15 5l-7 7 7 7", next: "M9 5l7 7-7 7", check: "M5 12.5l4.5 4.5L19 7.5", plus: "M12 5v14M5 12h14", minus: "M5 12h14", close: "M6 6l12 12M18 6L6 18",
  hint: "M9.5 18h5M10.5 21h3M12 3a6 6 0 0 0-3.5 10.9c.7.6 1 1.3 1 2.1h5c0-.8.3-1.5 1-2.1A6 6 0 0 0 12 3z",
  show: "M2.5 12s3.5-6.5 9.5-6.5 9.5 6.5 9.5 6.5-3.5 6.5-9.5 6.5S2.5 12 2.5 12zM12 14.8a2.8 2.8 0 1 0 0-5.6 2.8 2.8 0 0 0 0 5.6z",
  again: "M4 12a8 8 0 1 0 2.5-5.8M4 4v4.5h4.5", left: "M8 7L4 11l4 4M4 11h9a6 6 0 0 1 6 6v1", right: "M16 7l4 4-4 4M20 11h-9a6 6 0 0 0-6 6v1",
  hand: "M9 11.5V5a1.7 1.7 0 0 1 3.4 0v5.5l5 1.2a2.5 2.5 0 0 1 1.9 2.9L18.5 20H10l-4.7-5.2a1.7 1.7 0 0 1 2.5-2.3z",
  star: "M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9L12 16.9l-5.2 2.8 1-5.9L3.5 9.7l5.9-.8z"
}
export function icon(name) {
  const ns = "http://www.w3.org/2000/svg"
  const svg = document.createElementNS(ns, "svg")
  for (const [k, v] of [["viewBox", "0 0 24 24"], ["aria-hidden", "true"], ["class", "g-icon"]]) svg.setAttribute(k, v)
  const path = document.createElementNS(ns, "path")
  path.setAttribute("d", SHAPES[name])
  svg.append(path)
  return svg
}
