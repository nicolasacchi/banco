// The buttons of "Ascolta" (D-283): a speaker for one piece of text (tap to hear), and the card's "Ascolta" with "Più lento". A speaker is hidden until
// the voice gate lets a voice through for its language and the student's switch is on (the device's voice list can arrive late), and the teacher's
// preview, which may try any local voice, says so. Nothing here plays by itself: every sound starts with a tap (Safari insists, and so does A10).
import { el, icon } from "lesson/dom"
import { speak, stopAll, speechOf } from "lesson/speech"
import { hasVoice, onChange, preferences, setPreferences } from "lesson/speech_device"

const clip = (text, n = 60) => (text.length > n ? `${text.slice(0, n - 1)}…` : text)

// Marks the node being read (a class the stylesheet turns into a calm highlight, never colour alone).
function mark(node, on) {
  node?.classList?.toggle("speaking", on)
}

// Keeps a button in step with the device: shown when a voice can be used, labelled when it is only the preview's.
function follow(button, lang, ctx, labelled, clips = true) {
  let seen = false
  const refresh = () => {
    if (button.isConnected) seen = true
    else if (seen) { stop(); return }
    const approved = hasVoice(lang, { clips })
    const tried = !approved && ctx.preview && hasVoice(lang, { preview: true })
    button.hidden = !(approved || tried)
    button.classList.toggle("speak-unapproved", tried)
    labelled(tried)
  }
  const stop = onChange(refresh)
  refresh()
}

// speakerButton(ctx, { lang, text, node }) : a small speaker that reads +text+ in +lang+ and highlights +node+ while it does.
export function speakerButton(ctx, { lang, text, node }) {
  const t = ctx.t.speech
  const name = t.languages[lang] ?? lang
  const button = el("button", { type: "button", class: "speak speak-inline", hidden: "", "aria-pressed": "false" }, icon("listen", "speak-ic"))
  const label = (tried) => {
    button.setAttribute("aria-label", `${t.listen_text_in.replace("%{language}", name).replace("%{text}", clip(text))}${tried ? `. ${t.unapproved}` : ""}`)
    button.title = tried ? t.unapproved : ""
  }
  label(false)
  let handle = null
  const idle = () => {
    handle = null
    button.setAttribute("aria-pressed", "false")
    mark(node, false)
    button.replaceChildren(icon("listen", "speak-ic"))
  }
  button.addEventListener("click", () => {
    if (handle) { stopAll(); return }
    button.setAttribute("aria-pressed", "true")
    button.replaceChildren(icon("listen-stop", "speak-ic"))
    mark(node, true)
    handle = speak([{ lang, text }], { preview: ctx.preview, slower: preferences().slower, onEnd: idle })
  })
  follow(button, lang, ctx, label)
  return button
}

// Makes +button+ read +segments()+ (asked at the tap: what is on the page then), with the word +t.listen+, and «Ferma» while it reads; without +words+ the icon
// alone says it. What is being read is marked: the node of the segment, or what +unitOf(node)+ gives (the whole step). Returns whether it is reading.
function reads(button, ctx, segments, { unitOf = (node) => node, words = true } = {}) {
  const t = ctx.t.speech
  const face = (name, word) => button.replaceChildren(icon(name, "speak-ic"), ...(words ? [el("span", { text: word })] : []))
  let handle = null
  let marked = null
  const idle = () => {
    handle = null
    button.setAttribute("aria-pressed", "false")
    face("listen", t.listen)
    mark(marked, false)
    marked = null
  }
  button.addEventListener("click", () => {
    if (handle) { stopAll(); return }
    const said = segments()
    if (said.length === 0) return
    button.setAttribute("aria-pressed", "true")
    face("listen-stop", t.stop)
    handle = speak(said, {
      preview: ctx.preview,
      slower: preferences().slower,
      onSegment: (i, segment) => { mark(marked, false); marked = unitOf(segment.node); mark(marked, true) },
      onEnd: idle
    })
  })
  face("listen", t.listen)
  return () => handle !== null
}

// blockListen(ctx, { lang, name, segments, unitOf, words, clips }) : the «Ascolta» of one block of a page (a question, a step by step part): the word, or a round icon when
// +words+ is false. +name+ says of what: the tooltip, and the name of the icon. +clips+: whether the
// server has what it says; without them only a voice of the device shows the button.
export function blockListen(ctx, { lang, name, segments, unitOf, words = true, clips = true }) {
  const button = el("button", { type: "button", class: `${words ? "button secondary small" : "speak"} speak-block`, hidden: "", "aria-pressed": "false", "data-nospeech": "" })
  if (!words) button.setAttribute("aria-label", name)
  reads(button, ctx, segments, { unitOf, words })
  const label = (tried) => { button.title = tried ? ctx.t.speech.unapproved : name }
  follow(button, lang, ctx, label, clips)
  return button
}

// slowerButton(ctx) : the «Più lento» switch, kept on the server by the page.
export function slowerButton(ctx) {
  const button = el("button", { type: "button", class: "button secondary small speak-slower", "aria-pressed": String(preferences().slower) }, icon("slower", "speak-ic"), el("span", { text: ctx.t.speech.slower }))
  button.addEventListener("click", () => {
    const on = button.getAttribute("aria-pressed") !== "true"
    button.setAttribute("aria-pressed", String(on))
    setPreferences({ slower: on })
    ctx.savePreferences?.({ slower: on })
  })
  return button
}

// cardListen(article, ctx) : the card's "Ascolta" (it reads the rendered card) and its "Più lento" switch. Hidden until the voice of the card's language (Italian, or the target of a bilingual lesson) can be used.
export function cardListen(article, ctx) {
  const t = ctx.t.speech
  const play = el("button", { type: "button", class: "button secondary speak-card", "aria-pressed": "false" })
  const box = el("div", { class: "card-listen", hidden: "", "data-nospeech": "" }, play, slowerButton(ctx))
  const reading = reads(play, ctx, () => speechOf(article))
  // a bilingual card is read in its own language (D-402): the voice that gates the button is the target's, the translation is never read
  follow(box, ctx.lang ?? "it", ctx, (tried) => { play.title = tried ? t.unapproved : "" }) // the teacher's preview may try a voice nobody accepted yet, and says so
  // it stops when the focus leaves the card
  article.addEventListener("focusout", (event) => {
    if (reading() && event.relatedTarget && !article.contains(event.relatedTarget)) stopAll()
  })
  return box
}

// Escape stops the voice, wherever the focus is; one listener for the page.
let escapeBound = false
export function bindEscape() {
  if (escapeBound || typeof document === "undefined") return
  escapeBound = true
  document.addEventListener("keydown", (event) => { if (event.key === "Escape") stopAll() })
}
