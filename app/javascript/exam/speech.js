// What the sheet of an exam paper says aloud (D-437). One «Ascolta» for each block marked `data-speak` (its value is the language that must have a voice): a
// question, the reading passage, each block of the explanation. The page's buttons and the render host, which makes the server's clips ahead of time, read
// the same blocks with the same function, so that what is pressed has its clip. The words of the interface are `data-nospeech`.
import { speechOf } from "lesson/speech"
import { plainText } from "lesson/text"
import { hasSpeech } from "lesson/speech_math"
import { bindEscape, blockListen, slowerButton } from "lesson/speech_ui"
import { hasVoice, onChange, setPreferences } from "lesson/speech_device"
import { savePreferences } from "lesson/save_preferences"

const blocksOf = (article) => [...article.querySelectorAll("[data-speak]")]

// What is marked while it is read: the whole step, item or box, so that the eye finds the place.
const unitOf = (node) => node.closest?.(".example-step, .example-result, .callout, .explain-rule, .exam-items > li, .exam-options > li") ?? node

// segmentsOf(article) -> [{ lang, text, voice }]: every segment any «Ascolta» of the sheet can say, whatever is closed or not yet shown on the page, each once.
// The DOM is as it was when it returns.
export function segmentsOf(article) {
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
  const said = new Map()
  for (const block of blocksOf(article)) {
    for (const { lang, text } of speechOf(block)) if (hasSpeech(text)) said.set(`${lang}|${text}`, { lang, text, voice: 1 })
  }
  undo.reverse().forEach((put) => put())
  return [...said.values()]
}

// Puts the buttons in the sheet: the word «Ascolta» on a question, a round icon at the end of the title of every other block. voice: { listen, slower, url } (his switches, and where «Più lento» is kept), labels: the lesson's texts.
export function addSpeakers(article, { labels, voice }) {
  setPreferences({ listen: voice.listen !== false, slower: voice.slower === true })
  bindEscape()
  const ctx = { t: labels, preview: false, savePreferences: (change) => savePreferences(voice.url, change) }
  for (const block of blocksOf(article)) {
    const button = blockListen(ctx, { lang: block.dataset.speak, name: `${labels.speech.listen}: ${plainText(block.dataset.speakName)}`, segments: () => speechOf(block), unitOf, words: block.matches(".exam-ask") })
    ;(block.querySelector(".speak-slot") ?? block).appendChild(button)
  }
  const slot = article.querySelector(".exam-slower")
  if (!slot) return
  slot.replaceChildren(slowerButton(ctx))
  const refresh = () => { slot.hidden = !blocksOf(article).some((block) => hasVoice(block.dataset.speak)) }
  onChange(refresh)
  refresh()
}
