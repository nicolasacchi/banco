import { Controller } from "@hotwired/stimulus"
import { Outbox, PRACTICE_PREFIX, connectionLost, newId } from "items/outbox"
import { practiceUrls } from "items/practice_urls"
import { Refusals } from "items/refusals"
import { showRefusalNotice } from "items/refusal_notice"
import { renderItem } from "items/render"
import { renderFormula, renderInline } from "items/markup"
import { bringIntoView, closeMathsKeyboard, inView, openAt, settle, touchOnly } from "items/view"
import { langOf, reveal, sides, trNode } from "items/bilingual"
import { refresh as refreshTranslation, toggleButton } from "items/translation"
import { spriteUrl } from "lesson/sprite"

// The practice page (A9): one page, no Turbo. It asks the server for a serve as JSON, draws the item with the
// templates in app/javascript/items/, and posts each answer through the practice outbox (banco.poutbox.). The
// server grades and chooses every sentence; this controller only shows what it is told. The feedback sits in a
// polite live region; every step works from the keyboard and the focus goes where the next step is, without moving the page: showStep() and
// openAt() say what is on the screen (D-432, items/view.js).
const SPRITE = spriteUrl()
// The tone of a feedback notice by the grader's outcome (D-307): never red and green; the words come from the server.
const TONES = { correct: "success", correct_aided: "success", near_miss: "nearly", typical_error: "error", unrecognised: "error", form: "error", undetermined: "info" }
const TONE_ICONS = { success: "circle-check", nearly: "triangle-alert", error: "alert", info: "info", hint: "wrong-hint" }
// The statuses of an exercise in the list (D-337): an icon from the sprite, a tone and the word, so colour is never alone.
const ENTRY_STATUS = {
  todo: { icon: "step-practice", tone: "muted" },
  done: { icon: "circle-check", tone: "success" },
  finished: { icon: "circle-check", tone: "muted" },
  finished_solution: { icon: "circle-check", tone: "muted" },
  contested: { icon: "send", tone: "muted" }, // D-389: sent to the teacher with «Per me va bene così»
  unfinished: { icon: "notebook-pen", tone: "nearly" },
  opened: { icon: "show", tone: "muted" },
  now: { icon: "pin", tone: "info" }
}
const FINISHED_STATUSES = ["done", "finished", "finished_solution", "contested"]
const DRAFT_WAIT_MS = 1500
const DRAFT_TIMEOUT_MS = 4000
const STATE_TONES = { demonstrated: "success", consolidated: "success", in_study: "info", to_recover: "nearly", to_review: "nearly", to_learn: "nearly", not_seen: "muted" }

export default class extends Controller {
  static targets = ["scope", "skillState", "skillWhy", "skillMissing", "dots", "reason", "reminder", "work", "itemBox", "hints", "hintList", "controls", "check", "hintButton", "solutionButton",
                    "feedback", "solutionBox", "nextActions", "done", "doneTitle", "doneOffer", "doneActions", "doneExtra", "skip", "list", "listPanel", "listCount", "listBody"]
  static values = { topic: String, skill: String, baseUrl: String, backUrl: String, texts: Object, labels: Object }

  connect() {
    this.labels = this.labelsValue
    this.texts = this.textsValue
    this.urls = practiceUrls(this.baseUrlValue)
    this.outbox = new Outbox({
      url: this.urls.answer, csrf: () => this.csrf(), prefix: PRACTICE_PREFIX,
      fields: ["serve_id", "client_attempt_id", "raw", "source"], statuses: ["graded", "invalid", "same_answer", "closed", "replaced", "not_found"],
      httpStatuses: [200, 404, 409]
    })
    this.serveId = null
    this.itemKey = null
    this.tried = false // the exercise on the page has at least one try on the server (the rating box needs one, D-377)
    this.handle = null
    this.refusals = new Refusals()
    this.busy = false
    this.hintsTotal = 0
    this.hintsShown = 0
    this.itemLang = null // "en" or "es" for a bilingual exercise (D-402), null for a legacy one
    this.trButton = null
    this.serving = false
    this.contesting = false
    // The half-typed answer (D-337): `drafting` while the open exercise may take a draft; `lastSaved` is what the server holds
    // (null after a try: the tried answer then goes up as a newer draft).
    this.drafting = false
    this.lastSaved = ""
    this.draftTimer = null
    this.draftChain = Promise.resolve()
    this.listSeq = 0
    this.doneOpen = new Set() // the skills whose «Già fatti» the student opened
    this.leaveSave = () => { this.saveDraft({ keepalive: true }) }
    this.hiddenSave = () => { if (document.visibilityState === "hidden") this.saveDraft({ keepalive: true }) }
    window.addEventListener("pagehide", this.leaveSave)
    document.addEventListener("visibilitychange", this.hiddenSave)
    // The list is open when the page has two columns and closed on a phone: student.css decides (a container query in rem, so it
    // follows the text size) and the layout's own display says which one is on.
    this.wideLayout = () => window.getComputedStyle(this.listTarget.parentElement).display === "grid"
    this.wasWide = null
    this.sizeList = () => {
      const wide = this.wideLayout()
      if (wide === this.wasWide) return
      this.wasWide = wide
      this.listPanelTarget.open = wide
    }
    this.sizeList()
    this.resizer = new ResizeObserver(this.sizeList)
    this.resizer.observe(this.element)
    this.start()
  }

  disconnect() {
    clearTimeout(this.draftTimer)
    window.removeEventListener("pagehide", this.leaveSave)
    document.removeEventListener("visibilitychange", this.hiddenSave)
    this.resizer?.disconnect()
  }

  csrf() {
    return document.querySelector("meta[name=csrf-token]")?.content || ""
  }

  async start() {
    this.say(this.labels.loading)
    // An answer left in the outbox by an earlier page goes out first, on its own; the page was away, so its verdict is told
    // once the exercise is on the screen.
    const waiting = this.outbox.pending()
    const replies = waiting.length > 0 ? (await this.outbox.flush()).results : {}
    const flushed = Object.values(replies)
    const refused = waiting.filter((entry) => replies[entry.client_attempt_id]?.status === "invalid").pop()
    const left = flushed.filter((reply) => reply?.status === "graded").pop()
    const updated = flushed.filter((reply) => reply?.status === "replaced").pop() // an answer to an exercise that was replaced by a newer version (D-377)
    // `?item=KEY` (a link from the list of another skill) opens that exercise once; a reload then resumes the last one.
    const url = new URL(window.location.href)
    const item = url.searchParams.get("item")
    await this.serve(item ? { item } : {})
    if (item) {
      url.searchParams.delete("item")
      window.history.replaceState(window.history.state, "", url)
    }
    if (refused && !this.workTarget.hidden && String(refused.serve_id) === String(this.serveId) && !(this.draftAt > refused.queued_at)) {
      // refused with nobody on the page: his answer is back in the exercise, with the reason (D-432). Words he typed after it are on the page already: they stay, and the
      // refusal of what he has changed since is not told.
      const hadContest = !!this.feedbackTarget.querySelector("#contest-button")
      this.setControls(false)
      this.handle.restoreRaw(refused.raw)
      this.answered(replies[refused.client_attempt_id], hadContest)
    } else if (left && !this.workTarget.hidden) this.sayEarlier(left)
    else if (updated && !this.workTarget.hidden) {
      this.say(updated.message_it, { tone: "info" })
      this.showStep({ after: [], with: this.scopeTarget })
    }
  }

  // The verdict of the answer the last page left behind, above the exercise now served: the notice with a title of its own.
  sayEarlier(reply) {
    const right = reply.outcome === "correct" || reply.outcome === "correct_aided"
    const tone = right && reply.note_it ? "nearly" : (TONES[reply.outcome] || "info")
    const { text, ...pair } = this.verdict(reply)
    this.say(text, { tone, title: this.labels.earlier, note: [reply.note_it, reply.count_it].filter(Boolean).join(" "), ...pair })
    this.offerContest(this.serveActions) // D-395: what the server allows now on the exercise on the screen, which the line above has just wiped
    this.showStep({ after: [], with: this.scopeTarget })
  }

  // ---- serving -------------------------------------------------------------------------------------

  // `extra` is what the request adds to {topic, skill}: {item}, {advance: true} or {follow}; nothing resumes the last exercise.
  // The half-typed answer of the exercise being left goes up first.
  async serve(extra = {}) {
    if (this.serving) return null
    this.serving = true
    try {
      await this.saveDraft()
      return await this.serveNow(extra)
    } finally {
      this.serving = false
    }
  }

  async serveNow(extra) {
    this.clearPage()
    this.say(this.labels.loading)
    const asked = Date.now()
    const { body } = await this.post(this.urls.serve, { topic: this.topicValue, skill: this.skillValue, ...extra })
    // when the draft was saved, by this device's clock: the reply left the server half way between the question and now
    this.draftAt = body?.draft ? (asked + Date.now()) / 2 - body.draft.age_ms : null
    return this.showBody(body)
  }

  // The page as it is before an exercise is drawn: no exercise, no buttons, no solution, no rating box.
  clearPage() {
    this.drafting = false
    this.workTarget.hidden = true
    this.nextActionsTarget.hidden = true
    this.doneTarget.hidden = true
    this.hideRating()
    this.nextActionsTarget.textContent = ""
    this.solutionBoxTarget.hidden = true
    this.solutionBoxTarget.textContent = ""
    this.endTranslation()
  }

  // ---- the Italian translation (D-402) ---------------------------------------------------------------

  // A bilingual exercise is a translation scope: the card (item, feedback, hints, solution, next actions) opens or closes every Italian line in it, the
  // ones that arrive later included; its «Traduzione» button sits in the action bar next to «Controlla». A legacy exercise has no scope and no button.
  beginTranslation(serveId) {
    this.endTranslation()
    this.scopeTarget.setAttribute("data-tr-scope", "item")
    this.scopeTarget.setAttribute("data-translation", "off")
    this.scopeTarget.setAttribute("data-tr-serve", String(serveId))
    this.trButton = toggleButton({ text: this.texts.translation_toggle })
    this.trButton.id = "translation-button"
    this.checkTarget.after(this.trButton)
  }

  endTranslation() {
    this.trButton?.remove()
    this.trButton = null
    for (const name of ["data-tr-scope", "data-translation", "data-tr-serve"]) this.scopeTarget.removeAttribute(name)
  }

  // Once the exercise is over the action bar is put away; «Traduzione» goes on with the buttons that follow, so the solution and the verdict can still be read.
  keepTranslationButton() {
    if (this.trButton) this.nextActionsTarget.appendChild(this.trButton)
  }

  translatable() { return this.scopeTarget.hasAttribute("data-tr-scope") }

  // The closing screen of a topic whose next topic has a title pair: the card is a scope (no serve), the button goes in the row of the screen's buttons.
  beginClosingTranslation(actions) {
    this.endTranslation()
    this.scopeTarget.setAttribute("data-tr-scope", "block")
    this.scopeTarget.setAttribute("data-translation", "off")
    this.trButton = toggleButton({ text: this.texts.translation_toggle })
    this.trButton.id = "translation-button"
    actions.appendChild(this.trButton)
    refreshTranslation(this.scopeTarget)
  }

  // The passage's Italian (a reading text) reaches the page only now that the exercise is over.
  revealPassage(italian) {
    if (italian && this.translatable() && reveal(this.itemBoxTarget, italian)) refreshTranslation(this.scopeTarget)
  }

  // What POST /practice/serves answers: an exercise, the pool that ran out, or the end of the topic.
  async showBody(body) {
    if (body?.type === "exhausted") return this.showExhausted(body)
    if (body?.type === "topic_done") return this.showTopicDone(body)
    if (!body || body.type !== "item") return this.say(this.labels.error)
    await this.show(body)
    return null
  }

  // D-377: the answer went to an exercise the topic has replaced with a newer version; it was not graded. The server sends the line and the
  // serve that takes its place, which is drawn at once; the line stays on top of it.
  async replaced(reply) {
    this.clearPage()
    if (reply.serve) {
      await this.showBody(reply.serve)
    } else {
      this.serveId = null
      this.handle = null
      this.showActions(["back"])
    }
    this.say(reply.message_it || this.labels.replaced, { tone: "info" })
    this.showStep({ after: [], with: this.scopeTarget })
    this.refreshList()
    return null
  }

  // D-348: every exercise of the skill was seen and none is open, so none is served on its own. The page says it; the list of exercises
  // (a click redoes one) and the way back stay.
  showExhausted(reply) {
    this.serveId = null
    this.hideRating()
    this.handle = null
    this.showSkill(reply.skill)
    this.showReason({})
    this.say(reply.message_it, { tone: "info", note: reply.note_it })
    this.showActions(["back"])
    this.showStep()
    this.refreshList()
    return null
  }

  // D-366: every skill of the topic is demonstrated, so no exercise is served on its own: the page closes the topic. The words, the next topic and the
  // addresses come from the server (the same next topic as Oggi's, the preview's root); it speaks of this topic only. The list of exercises stays
  // (a click redoes one, as before); the slot `#topic-done-extra` after the buttons holds «Vedi lo schema» (D-373) when the reply carries the topic's schema.
  showTopicDone(reply) {
    this.serveId = null
    this.itemKey = null
    this.hideRating()
    this.handle = null
    this.showSkill(reply.skill)
    this.showReason({})
    this.say("")
    this.doneTitleTarget.textContent = reply.title_it
    const offer = this.doneOfferTarget
    offer.textContent = ""
    offer.hidden = !(reply.next && reply.offer_it)
    // the next topic is named in the language it teaches, its Italian under it (D-402); a legacy title is the one `title_it`
    const next = reply.next && sides(reply.next, "title")
    if (!offer.hidden) {
      const name = Object.assign(document.createElement("strong"), { className: "topic-done-next", textContent: next.text })
      if (next.lang) name.setAttribute("lang", next.lang)
      offer.append(`${reply.offer_it} `, name)
      if (next.italian) offer.appendChild(trNode(next.italian, { tag: "span" }))
    }
    const actions = this.doneActionsTarget
    actions.textContent = ""
    const link = (spec, primary) => {
      const a = document.createElement("a")
      a.className = primary ? "button" : "button secondary"
      a.href = spec.url
      a.textContent = spec.label_it
      actions.appendChild(a)
    }
    if (reply.next) link(reply.next, true)
    link(reply.today, !reply.next)
    // with a translation to offer the closing screen is a scope of its own, and its «Traduzione» sits with the other buttons
    if (next?.italian) this.beginClosingTranslation(actions)
    const extra = this.doneExtraTarget
    extra.textContent = ""
    if (reply.schema) {
      const a = Object.assign(document.createElement("a"), { className: "button secondary", id: "topic-done-schema", href: reply.schema.url, textContent: reply.schema.label_it })
      extra.appendChild(a)
    }
    this.doneTarget.hidden = false
    this.doneTitleTarget.focus({ preventScroll: true })
    settle(() => bringIntoView(this.doneTitleTarget, [actions, extra]))
    this.refreshList()
    return null
  }

  async show(reply) {
    this.serveId = reply.serve_id
    this.tried = (reply.next_try_number ?? 1) > 1
    this.serveActions = reply.actions ?? []
    this.ratingCurrent = reply.rating ?? null // his latest rating of this exercise, for the box that opens when it is over (D-365)
    this.hideRating()
    this.itemKey = reply.exercise?.item ?? null // the exercise on the page keeps its place in the list when it is answered and closed
    // "Commenta" (D-304): a comment on this exercise names the serve; the server checks it is this student's.
    this.itemBoxTarget.dataset.commentServeId = String(reply.serve_id)
    this.itemLang = langOf(reply.item)
    this.itemFormat = sides(reply.item, "answer_format", this.itemLang)?.text
    this.itemBoxTarget.inert = false
    this.itemBoxTarget.textContent = ""
    try {
      this.handle = await renderItem(reply.item, { t: this.texts })
    } catch (error) {
      console.error(error)
      return this.say(this.labels.error)
    }
    this.itemBoxTarget.appendChild(this.handle.element)
    this.handle.mounted()
    if (this.itemLang) this.beginTranslation(reply.serve_id)
    else this.endTranslation()
    this.showSkill(reply.skill)
    this.showReason(reply)
    this.showReminder(reply)
    this.hintsTotal = reply.hints.total
    this.hintsShown = 0
    this.hintListTarget.textContent = ""
    reply.hints.shown.forEach((h) => this.addHint(h.n, h))
    this.updateHintButton()
    this.setQuestionServe()
    this.workTarget.hidden = false
    this.controlsTarget.hidden = false
    this.scopeTarget.classList.remove("is-over")
    this.solutionButtonTarget.hidden = false
    this.setControls(true)
    this.say("")
    refreshTranslation(this.scopeTarget)
    const question = this.itemBoxTarget.querySelector(".prompt, .passage-title") || this.itemBoxTarget
    if (touchOnly()) {
      question.tabIndex = -1
      question.focus({ preventScroll: true })
    } else this.handle.focus()
    openAt(this.scopeTarget, question, { arriving: !this.opened })
    this.opened = true
    this.drafting = true
    this.lastSaved = ""
    this.restoreDraft(reply.draft)
    this.offerContest(this.serveActions) // D-395: a resumed exercise whose latest try may go to the teacher offers «Per me va bene così» again; after the draft's line, which wipes it
    this.refreshList()
    return null
  }

  // What the student had typed on this exercise, put back with a word about it.
  restoreDraft(draft) {
    if (!draft || typeof draft.raw !== "string" || draft.raw === "") return
    try {
      this.handle.restore(draft.raw)
    } catch (error) {
      console.error(error)
      return
    }
    this.lastSaved = draft.raw
    this.say(this.labels.draft_restored)
  }

  // The state pill, the three dots (corrections without help, while the skill is "in studio") and the sentence of why.
  showSkill(skill) {
    this.skillStateTarget.textContent = skill.state_it
    this.skillStateTarget.className = `pill ${STATE_TONES[skill.state] || "muted"}`
    this.skillWhyTarget.textContent = skill.why_it
    this.skillMissingTarget.textContent = skill.missing_it || ""
    this.skillMissingTarget.hidden = !skill.missing_it
    const clean = skill.clean
    this.dotsTarget.hidden = clean === null || clean === undefined
    if (!this.dotsTarget.hidden) {
      this.dotsTarget.setAttribute("aria-label", this.labels.clean_of.replace("%{n}", clean))
      Array.from(this.dotsTarget.children).forEach((dot, i) => dot.classList.toggle("on", i < clean))
    }
  }

  showReason(reply) {
    const text = reply.reason_it
    this.reasonTarget.hidden = !text
    this.reasonTarget.querySelector(".notice-body").textContent = text || ""
    this.reasonText = text
  }

  // D-358: «Ricorda: …», one quiet line above the answer when the server sent one (the item's own message for a typical error made lately).
  // Not a hint: it is not counted and not listed with the hints.
  showReminder(reply) {
    const said = sides(reply, "reminder", this.itemLang)
    const text = said?.text
    this.reminderTarget.hidden = !text
    this.reminderTarget.textContent = ""
    if (!text) return
    const label = document.createElement("span")
    label.className = "reminder-label"
    label.textContent = this.labels.reminder_label
    this.reminderTarget.append(label, ` ${text}`)
    if (said.lang) this.reminderTarget.setAttribute("lang", said.lang)
    else this.reminderTarget.removeAttribute("lang")
    if (said.italian && this.translatable()) this.reminderTarget.appendChild(trNode(said.italian, { tag: "span" }))
  }

  setQuestionServe() {
    const question = this.element.querySelector("[data-controller~=question]")
    if (question) question.dataset.questionServeIdValue = String(this.serveId)
  }

  // ---- answering -----------------------------------------------------------------------------------

  async check() {
    if (!this.handle || this.busy || this.refusals.cooling(Date.now())) return
    if (this.handle.isEmpty()) {
      this.say(this.labels.empty)
      return this.showStep({ after: [] })
    }
    // «Fai controllare» may be showing: the "saving" line below wipes it, so remember it for a refusal (see `answered`).
    const hadContest = !!this.feedbackTarget.querySelector("#contest-button")
    this.setControls(false)
    this.say(this.labels.saving)
    clearTimeout(this.draftTimer)
    const entry = this.outbox.add({ serve_id: this.serveId, client_attempt_id: newId(), raw: this.handle.raw(), source: this.handle.source() })
    const reply = await this.deliver(entry)
    if (!reply) return this.serve({ advance: true })
    if (reply.status === "replaced") return this.replaced(reply)
    // The try is on the server: what stays in the box goes up as a newer draft when the student leaves it.
    this.lastSaved = null
    this.answered(reply, hadContest)
    this.refreshList()
    return null
  }

  // Sends the queue until the server has the answer; waits and retries when it cannot be reached. The login is offered only when it is the login that is missing (D-432).
  async deliver(entry) {
    let told = null
    for (;;) {
      const flushed = await this.outbox.flush()
      if (!flushed.blocked) return flushed.results[entry.client_attempt_id]
      const lost = connectionLost(flushed.reason)
      if (told !== lost) {
        this.say(lost ? this.labels.blocked : this.labels.signed_out)
        if (!lost) this.offerLogin()
        this.showStep({ after: [] })
        told = lost
      }
      await new Promise((resolve) => setTimeout(resolve, 8000))
    }
  }

  // «Accedi di nuovo»: a new load of the page goes through the login; the answer is in the outbox and start() sends it.
  offerLogin() {
    const row = Object.assign(document.createElement("div"), { className: "button-row" })
    const button = Object.assign(document.createElement("button"), { type: "button", id: "sign-in-again", className: "button", textContent: this.labels.sign_in_again })
    button.addEventListener("click", () => window.location.reload())
    row.appendChild(button)
    this.feedbackTarget.appendChild(row)
  }

  answered(reply, hadContest = false) {
    if (reply.status === "same_answer") {
      // D-353: the same answer as a try of this serve (nothing stored): said plainly, not a verdict; the box keeps the text
      const serve = this.serveId
      this.refusals.cool(Date.now())
      this.say(reply.message_it)
      this.offerContest(reply.actions)
      this.focusAnswer()
      this.showStep({ after: [] })
      setTimeout(() => { if (this.serveId === serve && this.handle) this.setControls(true) }, this.refusals.cooldownMs)
      return null
    }
    if (reply.status === "invalid") {
      // D-298: inert for a moment, the focus stays in the box, the answer format from the second refusal of the serve
      const serve = this.serveId
      // A refusal is not a verdict: «Fai controllare» stays if it was showing (the server's message points at it).
      const keepContest = hadContest
      this.refusals.record(serve, Date.now())
      // The message always goes where the verdict goes (D-386): from the second refusal the format is added above the box, never instead of it.
      this.say(reply.message_it)
      if (this.refusals.showFormat(serve) && this.itemFormat) showRefusalNotice(this.handle, { message: null, format: this.itemFormat })
      this.offerContest(keepContest ? ["contest"] : reply.actions)
      this.focusAnswer()
      // A matching with a row left empty marks the row (the other templates have nothing to mark): the message and the row are shown together when there is room.
      this.handle.showMissing?.(!touchOnly())
      this.showStep({ after: [], with: this.itemBoxTarget.querySelector(".missing, .refusal-notice") })
      setTimeout(() => { if (this.serveId === serve && this.handle) this.setControls(true) }, this.refusals.cooldownMs)
      return null
    }
    if (reply.status === "closed" || reply.status === "not_found") {
      this.close()
      this.say(reply.message_it || this.labels.closed)
      this.showActions(["next", "back"])
      this.showStep()
      return null
    }
    this.tried = true // a graded reply: the try is stored
    const extra = []
    if (reply.skill) {
      this.showSkill(reply.skill)
      if (reply.skill.changed) extra.push(this.labels.skill_now.replace("%{state}", reply.skill.state_it.toLowerCase()))
    }
    this.sayOutcome(reply, extra)
    if (reply.hint) this.addHint(reply.hint.n, reply.hint)
    this.offerContest(reply.actions)
    this.revealPassage(reply.passage_it)
    if (reply.solution) this.showSolution(reply.solution)
    this.applyActions(reply.actions)
    this.showStep()
    return null
  }

  // The verdict as a notice: the tone follows the outcome; a right answer with a note (D-301's pair, the accents) is "nearly".
  sayOutcome(reply, extra) {
    const right = reply.outcome === "correct" || reply.outcome === "correct_aided"
    let tone = TONES[reply.outcome] || "info"
    if (right && reply.note_it) tone = "nearly"
    const title = tone === "nearly" && !right ? this.labels.nearly : null
    const note = [reply.note_it, reply.count_it, ...extra].filter(Boolean).join(" ") // count_it (D-363): «Giuste: N su M.» after a try that is not right
    const { text, ...pair } = this.verdict(reply)
    this.say(text, { tone, title, note, ...pair })
  }

  // { text, lang, italian } for say(): the message of a graded reply. An item's own message is a pair, target text and its Italian under it (D-402); a
  // sentence of the engine is one `message_it` in the interface language and goes as it always did. A pair goes as Italian alone when the page has no scope to open
  // it with (the verdict of an earlier exercise shown over a legacy one).
  verdict(reply) {
    const said = sides(reply, "message")
    if (!said?.lang) return { text: reply.message_it }
    if (!this.translatable()) return { text: said.italian ?? said.text }
    return { text: said.text, lang: said.lang, italian: said.italian }
  }

  // ---- hints and solution --------------------------------------------------------------------------

  async hint() {
    if (!this.serveId || this.busy) return
    const n = this.hintsShown + 1
    this.setControls(false)
    const { status, body } = await this.post(this.urls.hint(this.serveId), { n })
    if (status === 200 && sides(body, "hint", this.itemLang)) {
      this.addHint(body.n, body)
      const added = this.hintListTarget.lastElementChild
      added?.focus({ preventScroll: true })
      settle(() => bringIntoView(added, [], { with: this.hintsTarget }))
    } else if (status === 409) {
      this.close()
      this.say(body?.message_it || this.labels.closed)
      this.showActions(["next", "back"])
      this.showStep()
      return
    } else {
      this.say(this.labels.error)
      this.showStep({ after: [] })
    }
    this.setControls(true)
  }

  async solution() {
    if (!this.serveId || this.busy) return
    this.setControls(false)
    const { status, body } = await this.post(this.urls.solution(this.serveId), {})
    if (status === 200 && body?.solution) {
      this.say("")
      this.revealPassage(body.passage_it)
      this.showSolution(body.solution)
      this.offerContest(body.actions)
      this.applyActions(body.actions)
      this.showStep({ first: this.solutionBoxTarget, with: this.feedbackTarget })
      this.refreshList()
      return
    }
    if (status === 409) {
      this.close()
      this.say(body?.message_it || this.labels.closed)
      this.showActions(["next", "back"])
    } else {
      this.say(this.labels.error)
      this.setControls(true)
    }
    this.showStep()
  }

  // ---- «Fai controllare» ---------------------------------------------------------------------------

  // Under the feedback: a smaller line and a text button, when the server says this answer may go to the teacher. They live
  // inside the feedback element, so the next `say` takes them away; a refusal puts them back when they were showing (see `answered`).
  offerContest(actions) {
    if (!Array.isArray(actions) || !actions.includes("contest")) return
    const inside = this.feedbackTarget.querySelector(".notice-body") || this.feedbackTarget
    const box = document.createElement("div")
    box.className = "contest"
    const note = document.createElement("p")
    note.className = "contest-note"
    note.textContent = this.labels.contest_note
    const button = document.createElement("button")
    button.type = "button"
    button.id = "contest-button"
    button.className = "button text small contest-button"
    button.textContent = this.labels.contest_button
    button.addEventListener("click", () => this.contest(button))
    box.append(note, button)
    inside.appendChild(box)
  }

  // The answer goes to the teacher: the exercise is closed, the solution and the way on are shown, the list is drawn again.
  async contest(button) {
    if (!this.serveId || this.contesting) return
    const serve = this.serveId
    this.contesting = true
    button.disabled = true
    this.setControls(false)
    try {
      const { status, body } = await this.post(this.urls.contest(serve), {})
      if (serve !== this.serveId) return
      if (status === 200 && body?.status === "contested") {
        this.close(body.actions || ["next", "back"])
        this.say(body.message_it, { tone: "info" })
        this.revealPassage(body.passage_it)
        if (body.solution) this.showSolution(body.solution)
        this.showActions(body.actions || ["next", "back"])
        this.refreshList()
      } else if (status === 409) {
        this.close()
        this.say(this.labels.closed)
        this.showActions(["next", "back"])
      } else {
        this.setControls(true)
        this.say(this.labels.error)
        this.offerContest(["contest"])
      }
      this.showStep()
    } finally {
      this.contesting = false
    }
  }

  // `hint` is what the server sent: `hint_<lang>` + `hint_it` for a bilingual exercise (the Italian goes under it, shown when the exercise's translation
  // is open), `hint_it` alone for a legacy one.
  addHint(n, hint) {
    if (n <= this.hintsShown) return
    this.hintsShown = n
    this.hintsTarget.hidden = false
    const said = sides(hint, "hint", this.itemLang)
    const li = document.createElement("li")
    li.tabIndex = -1
    renderInline(said.text, li)
    if (said.lang) {
      li.setAttribute("lang", said.lang)
      if (said.italian) li.appendChild(trNode(said.italian, { tag: "span" }))
    }
    this.hintListTarget.appendChild(li)
    this.updateHintButton()
  }

  updateHintButton() {
    const left = this.hintsShown < this.hintsTotal
    this.hintButtonTarget.hidden = !left
    this.hintsTarget.hidden = this.hintsShown === 0
    if (left) this.hintButtonTarget.textContent = this.labels.hint.replace("%{n}", this.hintsShown + 1).replace("%{total}", this.hintsTotal)
  }

  showSolution(solution) {
    this.revealPassage(solution.passage_it)
    const box = this.solutionBoxTarget
    box.textContent = ""
    const title = document.createElement("h2")
    title.textContent = this.labels.solution_title
    title.tabIndex = -1
    box.appendChild(title)
    const list = document.createElement("ol")
    for (const step of solution.steps || []) {
      const li = document.createElement("li")
      const said = sides(step, "text", this.itemLang)
      renderInline(said?.text ?? "", li)
      if (said?.lang) li.setAttribute("lang", said.lang)
      if (step.math) {
        li.appendChild(document.createTextNode(" "))
        renderFormula(step.math, li.appendChild(document.createElement("span")))
      }
      // The Italian of the step goes last, under the formula too.
      if (said?.lang && said.italian) li.appendChild(trNode(said.italian, { tag: "span" }))
      list.appendChild(li)
    }
    box.appendChild(list)
    if (solution.final) {
      const p = document.createElement("p")
      const label = document.createElement("strong")
      label.textContent = `${this.labels.final}: `
      p.appendChild(label)
      const final = renderFormula(solution.final, p.appendChild(document.createElement("span")))
      // `final` is the target text; `final_it` is its Italian (D-402, rule R2).
      if (this.itemLang) final.setAttribute("lang", this.itemLang)
      box.appendChild(p)
      if (this.itemLang && solution.final_it) box.appendChild(trNode(solution.final_it))
    }
    box.hidden = false
  }

  // ---- what happens next ---------------------------------------------------------------------------

  // actions: retry stays on the same exercise; the others are buttons (A8.3).
  applyActions(actions) {
    const list = actions || []
    if (list.includes("retry")) {
      this.nextActionsTarget.hidden = true
      this.solutionButtonTarget.hidden = !list.includes("show_solution")
      this.setControls(true)
      this.updateHintButton()
      this.focusAnswer()
    } else {
      this.close(list)
      this.showActions(list)
    }
  }

  // The exercise is over: its input, its helps and the line of why it was served are put away.
  // `actions`: what the server offers next, when it is the exercise's own end; the rating box opens only then (D-377): the exercise is really
  // over (no «Mostra la soluzione» left to offer: a typical error closes the serve before the solution, and he can still ask for it) and it has
  // a try. A closed, replaced or unknown serve (a 409, a 404) never opens it.
  close(actions = null) {
    this.busy = false
    this.drafting = false
    clearTimeout(this.draftTimer)
    closeMathsKeyboard()
    this.itemBoxTarget.inert = true
    this.controlsTarget.hidden = true
    this.scopeTarget.classList.add("is-over") // the hints go over the verdict (student.css)
    this.hintButtonTarget.hidden = true
    this.showReason({}) // the line above the exercise says why it was served: it has no use once the exercise is over (D-379)
    if (actions && this.tried && !actions.includes("show_solution")) this.showRating()
  }

  // «Ti è piaciuto questo esercizio?» (D-365): the box under the exercise opens once it is over (right, solution shown, tries used up, sent
  // to the teacher) and goes away with the exercise. Opened once per serve: a second close of the same serve (a contest after the
  // verdict) leaves it as the student has it. The server checks again that the serve is his and over. Not on the preview's page.
  ratingBox() { return this.element.querySelector("#rating-box") }

  hideRating() {
    const box = this.ratingBox()
    if (box) box.hidden = true
  }

  showRating() {
    const box = this.ratingBox()
    if (!box || !box.hidden || !this.serveId) return
    box.dataset.ratingCurrentValue = JSON.stringify(this.ratingCurrent || {})
    box.dataset.ratingServeValue = String(this.serveId)
    box.hidden = false
  }

  showActions(actions) {
    const box = this.nextActionsTarget
    box.textContent = ""
    const make = (label, handler, primary) => {
      const b = document.createElement("button")
      b.type = "button"
      b.className = primary ? "button" : "button secondary"
      b.textContent = label
      b.addEventListener("click", handler)
      box.appendChild(b)
      return b
    }
    const follow = (kind) => () => this.serve({ follow: { serve_id: this.serveId, kind } })
    let first = null
    const keep = (b) => { first ||= b }
    for (const action of actions) {
      if (action === "prova_questo") keep(make(this.labels.try_this, follow("prova_questo"), true))
      else if (action === "after_solution") keep(make(this.labels.after_solution, follow("after_solution"), true))
      else if (action === "next") keep(make(this.labels.next, () => this.serve({ advance: true }), !actions.includes("prova_questo") && !actions.includes("after_solution")))
      else if (action === "show_solution") keep(make(this.labels.solution, () => this.solution(), false))
    }
    if (actions.includes("back")) {
      const a = document.createElement("a")
      a.className = "button secondary"
      a.href = this.backUrlValue
      a.textContent = this.labels.back
      box.appendChild(a)
      keep(a)
    }
    this.keepTranslationButton()
    box.hidden = false
    this.wayOn = first // showStep() gives it the focus
  }

  // ---- what is on the screen after a step (D-432) ---------------------------------------------------

  // The verdict (or `first`) from its first line, with what follows it: the hint, the solution, the buttons; a refusal or a plain message has nothing after it. The focus
  // goes to the way on when it is on the screen; when a long solution pushes it down, to the solution's title, so that the next Enter does not skip what he has not read.
  showStep({ first = this.feedbackTarget, after = [this.hintsTarget, this.solutionBoxTarget, this.nextActionsTarget], with: above = null } = {}) {
    const way = this.wayOn
    this.wayOn = null
    const title = this.solutionBoxTarget.hidden ? null : this.solutionBoxTarget.querySelector("h2")
    let given = null // chosen again while the page is still drawing: a formula that grows may push the button off the screen
    settle(() => {
      bringIntoView(first, after, { with: above })
      const next = way && (inView(way) || !title ? way : title)
      if (!next || next === given) return
      given = next
      next.focus({ preventScroll: true })
    })
    return null
  }

  // After an answer that may be tried again the keyboard is back in it; a finger taps it when it wants its keyboard.
  focusAnswer() {
    if (!touchOnly()) this.handle.focus()
  }

  // ---- skipping and the half-typed answer (D-337) --------------------------------------------------

  // «Salta»: the draft is saved, the exercise stays open on the server, the next one is served.
  skip() {
    if (!this.serveId || this.busy) return null
    return this.serve({ advance: true })
  }

  // Any change of the answer (the items send a bubbling item-change): saved after a pause.
  changed() {
    if (!this.drafting) return
    clearTimeout(this.draftTimer)
    this.draftTimer = setTimeout(() => this.saveDraft(), DRAFT_WAIT_MS)
  }

  // Sends the draft when it differs from what the server holds. A page that is going away sends it with keepalive and cannot wait.
  saveDraft({ keepalive = false } = {}) {
    clearTimeout(this.draftTimer)
    if (!this.drafting || !this.handle || !this.serveId) return Promise.resolve()
    const raw = this.handle.draft()
    if (typeof raw !== "string" || raw === this.lastSaved || (this.lastSaved === null && raw === "")) return Promise.resolve()
    const serve = this.serveId
    const payload = { raw, source: this.handle.source() }
    const send = async () => {
      const { status, body } = await this.post(this.urls.draft(serve), payload, keepalive ? { keepalive: true } : { timeout: DRAFT_TIMEOUT_MS })
      if (serve !== this.serveId) return
      if (status === 200 && (body?.status === "saved" || body?.status === "unchanged")) this.lastSaved = raw
      else if (status === 409) this.drafting = false
    }
    if (keepalive) {
      send()
      return Promise.resolve()
    }
    this.draftChain = this.draftChain.then(send, send)
    return this.draftChain
  }

  // ---- the list of exercises -----------------------------------------------------------------------

  // Fetched again after every serve, answer, solution and skip; a failed or late reply leaves the list as it is.
  async refreshList() {
    const seq = ++this.listSeq
    let body
    try {
      const response = await fetch(this.urls.exercises(this.topicValue), { credentials: "same-origin", headers: { Accept: "application/json" } })
      if (!response.ok) return
      body = await response.json()
    } catch (_error) {
      return
    }
    if (seq !== this.listSeq || !Array.isArray(body?.skills)) return
    this.drawList(body.skills, body)
  }

  // topic: the reply's own `done` and `known` (D-378): a done topic's list says so, whatever the exercises it holds, and its unanswered ones are optional.
  drawList(skills, topic = {}) {
    this.topicDone = topic.done === true
    const body = this.listBodyTarget
    const focused = body.contains(document.activeElement) ? document.activeElement.closest("li")?.dataset : null
    body.textContent = ""
    let total = 0
    let done = 0
    for (const skill of skills) {
      const exercises = skill.exercises || []
      if (exercises.length === 0) continue
      const group = document.createElement("section")
      group.className = "exercise-group"
      if (skills.length > 1) {
        const heading = document.createElement("h3")
        heading.className = "exercise-skill"
        const label = sides(skill, "label")
        heading.textContent = label.text
        if (label.lang) heading.setAttribute("lang", label.lang)
        if (label.italian) heading.appendChild(trNode(label.italian, { tag: "span" })) // the page is its scope: «Traduzione» at the top
        group.appendChild(heading)
      }
      // D-390: every exercise «Fatto» and the skill still not shown: the one line that says what to do, here and under the skill's state.
      if (skill.all_done_it) {
        const line = document.createElement("p")
        line.className = "exercise-all-done"
        line.textContent = skill.all_done_it
        group.appendChild(line)
        if (skill.key === this.skillValue && this.hasSkillMissingTarget) {
          this.skillMissingTarget.textContent = skill.all_done_it
          this.skillMissingTarget.hidden = false
        }
      }
      // D-353: what is still to do comes first; what is done or finished goes into one closed «Già fatti (N)» at the end, still clickable.
      // The exercise on the page stays up with the first ones whatever its status, answered and closed included.
      const first = []
      const finished = []
      for (const exercise of exercises) {
        total += 1
        if (exercise.status === "done") done += 1
        const onPage = skill.key === this.skillValue && this.serveId != null && exercise.item === this.itemKey
        ;(!onPage && FINISHED_STATUSES.includes(exercise.status) ? finished : first).push(exercise)
      }
      if (first.length > 0) group.appendChild(this.entries(skill, first))
      if (finished.length > 0) group.appendChild(this.doneGroup(skill, finished))
      body.appendChild(group)
    }
    this.listTarget.hidden = total === 0
    const count = done === 1 ? this.labels.exercises_count_one : this.labels.exercises_count
    const text = topic.known ? this.labels.exercises_topic_known : topic.done ? this.labels.exercises_topic_done : count.replace("%{done}", done).replace("%{total}", total)
    this.listCountTarget.textContent = text
    if (focused) {
      const again = Array.from(body.querySelectorAll("li")).find((li) => li.dataset.skill === focused.skill && li.dataset.item === focused.item)
      again?.querySelector(".exercise-link")?.focus({ preventScroll: true })
    }
  }

  entries(skill, exercises) {
    const list = document.createElement("ol")
    list.className = "exercise-entries"
    for (const exercise of exercises) list.appendChild(this.entry(skill, exercise))
    return list
  }

  // The closed group of the exercises already done or finished; it stays open or closed as the student left it while the list is drawn again.
  doneGroup(skill, exercises) {
    const details = document.createElement("details")
    details.className = "disclosure exercise-done"
    details.dataset.skill = skill.key
    details.open = this.doneOpen.has(skill.key)
    const summary = document.createElement("summary")
    summary.textContent = this.labels.done_group.replace("%{n}", exercises.length)
    details.appendChild(summary)
    details.appendChild(this.entries(skill, exercises))
    details.addEventListener("toggle", () => {
      if (details.open) this.doneOpen.add(skill.key)
      else this.doneOpen.delete(skill.key)
    })
    return details
  }

  // One exercise: a button on this skill, a link to the page of another; the status as an icon and a word.
  entry(skill, exercise) {
    const same = skill.key === this.skillValue
    const current = same && exercise.open_serve_id != null && exercise.open_serve_id === this.serveId
    const status = current ? "now" : (ENTRY_STATUS[exercise.status] ? exercise.status : "todo")
    const look = ENTRY_STATUS[status]
    const li = document.createElement("li")
    li.className = "exercise-entry"
    li.dataset.skill = skill.key
    li.dataset.item = exercise.item
    li.dataset.status = exercise.status
    let link
    if (same) {
      link = document.createElement("button")
      link.type = "button"
    } else {
      link = document.createElement("a")
      const query = new URLSearchParams({ item: exercise.item })
      link.href = `${skill.url}${skill.url.includes("?") ? "&" : "?"}${query}`
    }
    link.className = "exercise-link"
    if (current) link.setAttribute("aria-current", "true")
    const text = document.createElement("span")
    text.className = "exercise-text"
    const name = document.createElement("span")
    name.className = "exercise-n"
    name.textContent = this.labels.exercise_n.replace("%{n}", exercise.n)
    text.appendChild(name)
    const said = sides(exercise, "title")
    if (said?.text) {
      const title = document.createElement("span")
      title.className = "exercise-title"
      renderInline(said.text, title)
      // The entry is a button or a link: it holds the target title alone, never a translation node or a button of its own (D-310).
      if (said.lang) title.setAttribute("lang", said.lang)
      text.appendChild(title)
    }
    const pill = document.createElement("span")
    pill.className = `pill exercise-status ${look.tone}`
    pill.innerHTML = `<svg class="ic" aria-hidden="true" focusable="false"><use href="${SPRITE}#${look.icon}"></use></svg>`
    const word = status === "now" ? this.labels.now : status === "todo" && this.topicDone ? this.labels.status_optional : this.labels[`status_${status}`]
    pill.appendChild(document.createTextNode(word))
    link.append(text, pill)
    if (!current && FINISHED_STATUSES.includes(exercise.status)) {
      const redo = document.createElement("span")
      redo.className = "exercise-act"
      redo.textContent = this.labels.redo
      link.appendChild(redo)
    }
    link.addEventListener("click", (event) => this.pick(event, link, same, exercise, current))
    li.appendChild(link)
    return li
  }

  // A click in the list. On this skill: the exercise opens here (the draft of the one being left goes up first). On another
  // skill: the link goes to its page, after the draft is saved; a click with a modifier keeps the browser's own way.
  pick(event, link, same, exercise, current) {
    if (same) {
      if (current || this.serving || this.busy) return
      if (!this.wideLayout()) this.listPanelTarget.open = false
      this.serve({ item: exercise.item })
      return
    }
    if (event.defaultPrevented || event.button !== 0) return
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) {
      this.saveDraft({ keepalive: true })
      return
    }
    event.preventDefault()
    this.saveDraft().then(() => { window.location.assign(link.href) })
  }

  // ---- helpers -------------------------------------------------------------------------------------

  setControls(enabled) {
    this.busy = !enabled
    this.checkTarget.disabled = !enabled
    this.hintButtonTarget.disabled = !enabled
    this.solutionButtonTarget.disabled = !enabled
    this.skipTarget.disabled = !enabled
  }

  // A plain status line (loading, saving, a refusal) or, with a tone, a notice: icon, an optional short title, the sentence
  // and an optional note. The element stays the one polite live region of the page.
  // A message that is a pair (D-402) passes `lang` and `italian`: the sentence is drawn as target text and its translation node follows it.
  say(text, { tone = null, title = null, note = null, lang = null, italian = null } = {}) {
    const box = this.feedbackTarget
    box.textContent = ""
    box.className = tone ? `feedback notice ${tone}` : "feedback"
    if (!tone) {
      box.textContent = text || ""
      return
    }
    const holder = document.createElement("template")
    holder.innerHTML = `<svg class="ic" aria-hidden="true" focusable="false"><use href="${SPRITE}#${TONE_ICONS[tone] || "info"}"></use></svg>`
    const icon = holder.content.firstElementChild
    const body = document.createElement("div")
    body.className = "notice-body"
    if (title) body.appendChild(Object.assign(document.createElement("span"), { className: "notice-title", textContent: title }))
    if (text) {
      const sentence = Object.assign(document.createElement("span"), { className: "feedback-text", textContent: text })
      if (lang) sentence.setAttribute("lang", lang)
      body.appendChild(sentence)
      if (lang && italian) body.appendChild(trNode(italian, { tag: "span" }))
    }
    if (note) body.appendChild(Object.assign(document.createElement("span"), { className: "feedback-note", textContent: ` ${note}` }))
    box.append(icon, body)
  }

  // POST JSON; {status, body} with body null when the reply is not JSON, is a redirect or the network is down.
  async post(url, payload, { keepalive = false, timeout = null } = {}) {
    try {
      const response = await fetch(url, {
        method: "POST", redirect: "manual", credentials: "same-origin", keepalive,
        headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": this.csrf() },
        body: JSON.stringify(payload),
        ...(timeout ? { signal: AbortSignal.timeout(timeout) } : {})
      })
      if (response.type === "opaqueredirect") return { status: 0, body: null }
      if (!(response.headers.get("content-type") || "").includes("json")) return { status: response.status, body: null }
      return { status: response.status, body: await response.json() }
    } catch (_error) {
      return { status: 0, body: null }
    }
  }
}
