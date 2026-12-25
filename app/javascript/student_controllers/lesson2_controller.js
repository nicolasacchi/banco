import { Controller } from "@hotwired/stimulus"

// The lesson/2 page (A10): cards, the lesson map, checks answered by the server. The body is the projection
// of Lessons::StudentBody (no answers in it), embedded as JSON in #lesson-body; the texts and the addresses
// come as values. All the work is in lesson/render.js, loaded here on demand.
export default class extends Controller {
  static values = {
    topic: String, revisionId: Number, urls: Object, resume: Number, view: String, reduceMotion: Boolean, safe: Boolean, listen: { type: Boolean, default: true }, slower: Boolean,
    labels: Object, items: Object, questionLabels: Object, unavailable: Array, seen: Array, mode: { type: String, default: "student" }, schema: Boolean
  }

  async connect() {
    const source = document.getElementById("lesson-body")
    if (!source) return
    const body = JSON.parse(source.textContent)
    const { renderLesson } = await import("lesson/render")
    const { preloadFor } = await import("lesson/preload")
    const { savePreferences } = await import("lesson/save_preferences")
    await preloadFor(body)
    this.api = renderLesson(this.element, body, {
      mode: this.modeValue, safe: this.safeValue, topic: this.topicValue, revisionId: this.revisionIdValue, urls: this.urlsValue,
      resume: this.hasResumeValue && this.resumeValue > 0 ? this.resumeValue : null, view: this.viewValue,
      reduceMotion: this.reduceMotionValue, listen: this.listenValue, slower: this.slowerValue, labels: this.labelsValue, items: this.itemsValue, questionLabels: this.questionLabelsValue,
      unavailableTopics: this.unavailableValue, seen: this.seenValue, schema: this.schemaValue,
      savePreferences: (change) => savePreferences(this.urlsValue.preferences || "/diagnosis/preferences", change)
    })
    this.element.dataset.ready = "1"
    window.lessonApi = this.api
  }

  disconnect() {
    this.api?.destroy()
    this.api = null
  }
}
