// What the sheet of an exam paper says aloud (D-437). One «Ascolta» for each block marked `data-speak` (its value is the language that must have a voice): a
// question, the reading passage, each block of the explanation. The page's buttons and the render host, which makes the server's clips ahead of time, read
// the same blocks with the same function, so that what is pressed has its clip. The words of the interface are `data-nospeech`.
import { speechOf } from "lesson/speech"
import { plainText } from "lesson/text"
import { hasSpeech } from "lesson/speech_math"
import { bindEscape, blockListen, slowerButton } from "lesson/speech_ui"
import { onChange, setPreferences } from "lesson/speech_device"
import { clipFor } from "lesson/speech_clips"
import { savePreferences } from "lesson/save_preferences"

const blocksOf = (article) => [...article.querySelectorAll("[data-speak]")]

// What is marked while it is read: the whole step, item or box, so that the eye finds the place.
const unitOf = (node) => node.closest?.(".example-step, .example-result, .callout, .explain-rule, .exam-items > li, .exam-options > li") ?? node

// Runs +read+ with everything in the sheet open, whatever is closed or not yet shown on the page. The DOM is as it was when it returns.
function opened(article, read) {
  const undo = []
  const open = (node, name) => {
    const was = node.getAttribute(name)
    undo.push(() => (was === null ? node.removeAttribute(name) : node.setAttribute(name, was)))
  }
  for (const details of article.querySelectorAll("details:not([open])")) { open(details, "open"); details.setAttribute("open", "") }
  for (const step of article.querySelectorAll(".example-step, .example-result")) {
    open(step, "hidden"); step.removeAttribute("hidden")
    open(step, "aria-hidden"); step.removeAttribute("aria-hidden")
  }
  for (const away of article.querySelectorAll(".is-away")) { open(away, "class"); away.classList.remove("is-away") }
  const out = read()
  undo.reverse().forEach((put) => put())
  return out
}

// segmentsOf(article) -> [{ lang, text, voice }]: every segment any «Ascolta» of the sheet can say, each once.
export function segmentsOf(article) {
  const said = new Map()
  for (const { lang, text } of opened(article, () => blocksOf(article).flatMap(speechOf))) if (hasSpeech(text)) said.set(`${lang}|${text}`, { lang, text, voice: 1 })
  return [...said.values()]
}

// The blocks that say something the server has no clip of. +clips+ is what the page knows (exams_helper, exam_clips): true, false, or the keys that are missing.
function withoutClips(article, clips) {
  if (!Array.isArray(clips)) return new Set(clips ? [] : blocksOf(article))
  const missing = new Set(clips)
  const absent = (segment) => missing.has(clipFor(segment)?.key.slice(0, 12))
  return opened(article, () => new Set(blocksOf(article).filter((block) => speechOf(block).some(absent))))
}

// Puts the buttons in the sheet: the word «Ascolta» on a question, a round icon at the end of the title of every other block; none where nothing can say all of the
// block. voice: { listen, slower, url, clips } (his switches, where «Più lento» is kept, the clips there are), labels: the lesson's texts.
export function addSpeakers(article, { labels, voice }) {
  setPreferences({ listen: voice.listen !== false, slower: voice.slower === true })
  bindEscape()
  const ctx = { t: labels, preview: false, savePreferences: (change) => savePreferences(voice.url, change) }
  const silent = withoutClips(article, voice.clips)
  const buttons = blocksOf(article).map((block) => {
    const button = blockListen(ctx, {
      lang: block.dataset.speak, name: `${labels.speech.listen}: ${plainText(block.dataset.speakName)}`,
      segments: () => speechOf(block), unitOf, words: block.matches(".exam-ask"), clips: !silent.has(block)
    })
    ;(block.querySelector(".speak-slot") ?? block).appendChild(button)
    return button
  })
  const slot = article.querySelector(".exam-slower")
  if (!slot) return
  slot.replaceChildren(slowerButton(ctx))
  const refresh = () => { slot.hidden = buttons.every((button) => button.hidden) } // after each button's own
  onChange(refresh)
  refresh()
}
