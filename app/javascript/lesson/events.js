// What the student's page tells the server while he studies: small events in batches (a card seen, what a free page did). Used by the lesson
// (lesson/render.js) and by a game on its own page (student_controllers/game_controller.js).
import { newId } from "items/outbox"

export const csrf = () => document.querySelector("meta[name=csrf-token]")?.content || ""

function post(url, body, options = {}) {
  return fetch(url, {
    method: "POST", redirect: "manual", credentials: "same-origin",
    headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": csrf() },
    body: JSON.stringify(body ?? {}), ...options
  })
}

const isJson = (response) => (response.headers.get("content-type") || "").includes("json")

// The parsed JSON of a 200 or a 422; null for anything else (a login page, a server that is down).
export async function postJson(url, body) {
  const response = await post(url, body)
  if (!isJson(response) || (response.status !== 200 && response.status !== 422)) return null
  return response.json()
}

// What became of a batch: "taken" by the app; "refused", when the same batch would be refused again; "later" for the rest: no network, a server that
// is down, a login that ended (an opaque redirect, a login page, 401, 403), too many requests, the 404 of a proxy with no app behind it.
const LATER = [401, 403, 408, 425, 429]
export function outcomeOf(response) {
  if (response.status === 200) return isJson(response) ? "taken" : "later"
  if (response.status < 400 || response.status >= 500 || LATER.includes(response.status)) return "later"
  return response.status === 404 && !isJson(response) ? "later" : "refused"
}

async function sendBatch(url, events, options) {
  try {
    return outcomeOf(await post(url, { events }, options))
  } catch (_error) {
    return "later"
  }
}

// A queue of events for one address: at most 20 a batch, sent together a moment after the last one. A batch that did not arrive goes back in front
// and leaves with the next event (the server keeps each client_event_id once). The server refuses a batch whole, so a refused one is sent again one
// event at a time: the good ones arrive and only the refused one is dropped. Without an address nothing is sent.
export function makeEventQueue({ url, delay = 800, send = sendBatch, options = {} }) {
  const pending = []
  let timer = null
  // Sends these events; the answer is those to keep for later.
  async function deliver(events) {
    const outcome = await send(url, events, options)
    if (outcome === "later") return events
    if (outcome === "taken" || events.length === 1) return []
    for (let i = 0; i < events.length; i++) {
      const kept = await deliver([events[i]])
      if (kept.length > 0) return events.slice(i)
    }
    return []
  }
  async function flush() {
    clearTimeout(timer)
    if (pending.length === 0 || !url) return
    pending.unshift(...await deliver(pending.splice(0, 20)))
  }
  return {
    push(event) {
      pending.push({ ...event, client_event_id: newId() })
      clearTimeout(timer)
      timer = setTimeout(flush, delay)
    },
    flush,
    stop: () => clearTimeout(timer)
  }
}

// The event of a free page as the server takes it (D-290): page_opened, page_failed with its limit, page_event with the kind the page named.
export function pageEvent(kind, { card, block, limit, kind: named, data, from }) {
  const event = { kind, card, block }
  if (limit) event.limit = limit
  if (named) event.page_event = named
  if (data) event.data = data
  if (from) event.from = from
  return event
}
