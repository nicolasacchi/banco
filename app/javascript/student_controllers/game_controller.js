import { Controller } from "@hotwired/stimulus"

// A game on its own page (D-429): the free page starts as soon as this page is open, in a frame that fills the window (lesson/page_frame.js, the same
// as in a lesson). What it does goes to the events of the lesson that pins it, with `from: "games"`; without an address (the teacher's preview) nothing is
// sent. After the first round the line with the exercises appears under the frame: once, and he can close it.
export default class extends Controller {
  static targets = ["stage", "wait", "failed", "next"]
  static values = { page: String, view: Object, card: Number, block: Number, eventsUrl: String, reduceMotion: Boolean }

  async connect() {
    this.motion = matchMedia("(prefers-reduced-motion: reduce)")
    this.leave = () => this.events?.flush()
    window.addEventListener("pagehide", this.leave)
    await this.start()
  }

  disconnect() {
    window.removeEventListener("pagehide", this.leave)
    this.frame?.close()
    this.frame = null
  }

  async start() {
    if (this.starting || this.frame) return
    this.starting = true
    this.show("loading")
    try {
      const [{ startFrame }, { makeEventQueue, pageEvent }] = await Promise.all([import("lesson/page_frame"), import("lesson/events")])
      if (!this.element.isConnected) return
      this.events ??= makeEventQueue({ url: this.eventsUrlValue, options: { keepalive: true } })
      const tell = (kind, detail = {}) => this.events.push(pageEvent(kind, { card: this.cardValue, block: this.blockValue, from: "games", ...detail }))
      this.frame = startFrame({
        view: this.viewValue, page: this.pageValue, title: this.viewValue.title_it, fill: true,
        reduced: () => this.reduceMotionValue || this.motion.matches, place: (iframe) => this.stageTarget.append(iframe),
        onReady: () => {
          this.show("running")
          tell("page_opened")
        },
        onEvent: (kind, data) => {
          tell("page_event", { kind, data })
          if (kind === "done") this.offer()
        },
        onFail: (limit) => {
          this.frame = null
          this.show("failed")
          tell("page_failed", { limit })
        }
      })
    } catch (_error) {
      this.show("failed") // the scripts did not arrive: he can try again
    } finally {
      this.starting = false
    }
  }

  show(state) {
    this.element.dataset.state = state
    this.waitTarget.hidden = state !== "loading"
    this.failedTarget.hidden = state !== "failed"
  }

  offer() {
    if (this.offered) return
    this.offered = true
    this.nextTarget.hidden = false
  }

  closeNext() {
    this.nextTarget.hidden = true
    this.frame?.iframe.focus()
  }
}
