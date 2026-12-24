// banco-page kit 1.1: the round of a game, the same in every game (D-429). A game brings its idea: the questions, what a turn does and the
// scene (banco/stage, or none). Here: five turns, a missed question that comes back, hint and show, the end panel, free play, words, focus, saving.
// Nothing counts: no answer leaves the page. Signatures and rules: briefs/page.md, "Games".
import { banco, SAVE_BYTES } from "banco"
import { button, el, icon, put, strong, fraction } from "./dom.mjs"
import { createRound, fitting, sameKind } from "./round.mjs"

export { el, button, icon, strong, fraction }

export async function createGame(spec) {
  const prefs = await banco.init()
  if (spec.scene && !banco.webgl2()) { banco.fallback(); return null }
  banco.onPrefs((p) => Object.assign(prefs, p))
  // A start can fail for a moment (a phone that has no graphics to give right now): the same once more. What another revision of the page saved can break this
  // one at every visit: then the world starts again, the rounds stay, and what is stored is not touched until he has finished a turn (`held`).
  const { saved } = prefs
  const tries = saved ? [saved, saved, { ...saved, world: null }, null] : [null, null]
  let failure = null
  for (const [n, state] of tries.entries()) {
    if (n === 2) console.error(`createGame: the game fails with what was saved, so it starts from the first world: ${failure.message}`)
    try {
      return start(spec, prefs, structuredClone(state), n >= 2)
    } catch (error) {
      failure = error
      const app = document.getElementById("app")
      app.querySelector("canvas")?.getContext("webgl2")?.getExtension("WEBGL_lose_context")?.loseContext() // the scene left behind draws no more
      app.replaceChildren()
    }
  }
  banco.fallback()
  throw failure
}

function start(spec, prefs, saved, held) {
  const turns = spec.turns ?? 5
  // One kind of question, or some (`rounds`): each has its own round, and he goes from one to the other as he likes.
  const kinds = (spec.rounds ?? [{ id: "round", name: "Domande", questions: spec.questions, turn: spec.turn, end: spec.end }])
    .map((k) => ({ ...k, round: createRound({ questions: k.questions, turns, saved: saved?.rounds?.[k.id], rng: (label) => banco.rng(`${k.id}-${label}`) }) }))
  let kind = kinds.find((k) => k.id === saved?.kind) ?? kinds[0]
  const world = sameKind(structuredClone(spec.world ?? {}), saved?.world) // what stays: the game's own
  const save = () => !held && banco.save(fitting({ kind: kind.id, rounds: Object.fromEntries(kinds.map((k) => [k.id, k.round.state])), world }, SAVE_BYTES))

  // ---- the page ---------------------------------------------------------------------------------------------------------------------------
  const host = el("section", { class: "g-scene", "aria-label": "Scena" })
  const dots = el("p", { class: "g-dots" })
  const ask = el("div", { class: "g-ask", "aria-live": "polite" })
  const board = el("div", { class: "g-board" })
  const words = el("div", { class: "g-say", role: "status" })
  const actions = el("div", { class: "g-actions" })
  const choices = [...kinds.map((k) => [k.id, k.name, () => { kind = k; play() }]), ...(spec.free ? [["free", spec.free.name, () => playFree()]] : [])]
  const modes = choices.length > 1 ? choices.map(([, name, go]) => button(name, () => { leave(); go(); focus() }, "g-mode")) : []
  const root = el("div", { class: `g${spec.scene ? "" : " g-flat"}${spec.tall ? " g-tall" : ""}`, "data-palette": spec.subject, style: `--band: var(--accent-${spec.subject})` },
    spec.scene ? host : null,
    el("section", { class: "g-panel", "aria-label": spec.title },
      el("header", { class: "g-top" }, el("h1", { class: modes.length ? "banco-sr" : "g-title" }, spec.title),
        modes.length ? el("div", { class: "g-modes", role: "group", "aria-label": "Che cosa fare" }, modes) : null, dots),
      ask, board, words, actions))
  document.getElementById("app").append(root)

  let told = false
  let byKey = false
  const first = () => { if (!told) { told = true; banco.event("interacted") } }
  root.addEventListener("click", first)
  root.addEventListener("input", first)
  root.addEventListener("keydown", () => { byKey = true }, true)
  root.addEventListener("pointerdown", () => { byKey = false }, true)

  // The control that was pressed is often gone: who uses the keys goes on from the next thing to do.
  function focus(node) {
    if (!byKey) return
    const next = node ?? stage?.first?.() ?? board.querySelector("button:not(:disabled), input, [tabindex='0']") ?? ask.firstChild
    next?.focus({ preventScroll: true })
  }

  const ICONS = { right: "check", wrong: "again", hint: "hint" }
  function say(kind, ...nodes) {
    words.hidden = false // the end panel leaves the line out until something is said
    words.dataset.kind = kind
    put(words, ICONS[kind] ? icon(ICONS[kind]) : null, el("p", {}, nodes))
  }
  const question = (...nodes) => put(ask, el("h2", { tabindex: "-1" }, nodes))

  const game = { stage: null, world, prefs, save }
  // A stage of banco/stage, or an object of the game's own with the ones it has of: fresh(), targets(list), note(thing, text), point(thing), first().
  const stage = spec.scene ? spec.scene(host, game) : null
  game.stage = stage

  function mark(mode) {
    modes.forEach((b, i) => b.setAttribute("aria-pressed", String(choices[i][0] === mode)))
    root.dataset.mode = mode
  }
  function count(done) {
    const now = Math.min(done, turns - 1)
    put(dots, el("span", {}, `${now + 1} di ${turns}`), el("span", { class: "g-dotrow", "aria-hidden": "true" }, Array.from({ length: turns }, (_, i) => el("i", { class: i < done ? "done" : i === now ? "now" : "" }))))
  }

  // ---- what a turn may do -----------------------------------------------------------------------------------------------------------------
  let turn = null // { leave } of what is on now
  let why = null // the reason that stands beside a control
  function quiet() {
    why?.remove()
    why = null
    stage?.note?.(null)
    stage?.point?.(null)
  }
  function leave() {
    turn?.close?.()
    turn?.leave?.()
    turn = null
    quiet()
    board.inert = words.hidden = false
    put(ask); put(board); put(words); put(actions); put(dots)
    delete words.dataset.kind
  }
  // `set`: an empty group of the scene; what is put in it goes away with the turn.
  const common = (label) => ({
    stage, set: stage?.fresh?.(), world, save, prefs, rng: banco.rng(label),
    ask: (...nodes) => { question(nodes) },
    how: (...nodes) => { ask.append(el("p", { class: "g-how" }, nodes)) },
    board: (...nodes) => { put(board, nodes) },
    say: (...nodes) => { quiet(); say("plain", nodes) }
  })

  // ---- the round --------------------------------------------------------------------------------------------------------------------------
  function play() {
    mark(kind.id)
    const { round } = kind
    const { at, question: q } = round
    count(at)
    let open = true

    const miss = () => { round.miss(); save() }
    const solved = () => {
      const done = round.solve()
      held = false
      if (done) banco.event("done", { round: done.round, turns })
      count(at + 1)
      window.setTimeout(save, 0) // after the game has put in its world what was found
      const go = button(["Avanti", icon("next")], () => { save(); leave(); if (done) return finish(done); play(); focus() }, "primary")
      put(actions, go)
      focus(go)
    }
    const close = () => {
      open = false
      board.inert = true
      stage?.targets?.([])
      quiet()
    }

    const t = Object.assign(common(`${kind.id}-round-${round.state.round}-${q.id}`), {
      again: round.isBack,
      right(...nodes) {
        if (!open) return
        close()
        say("right", nodes)
        solved()
      },
      wrong(text, place = null) {
        if (!open) return
        miss()
        quiet()
        if (!place) return say("wrong", text)
        const aloud = el("span", { class: "banco-sr" }, [text].flat(Infinity).map((part) => (part?.nodeType ? part.cloneNode(true) : part))) // the same words a second time
        if (place.nodeType) {
          why = el("p", { class: "g-why", "aria-hidden": "true" }, text)
          place.after(why)
          return say("near", aloud)
        }
        stage.note(place, text)
        say("wrong", aloud, " Guarda perché. Poi riprova.")
      },
      choose(list) {
        put(board, el("div", { class: "g-choices" }, list.map((c) => {
          const b = button(c.text, () => {
            if (c.right) { b.classList.add("right"); b.prepend(icon("check")); return t.right(c.why) }
            b.disabled = true
            t.wrong(c.why, b)
            focus()
          })
          return b
        })))
      }
    })
    Object.defineProperty(t, "open", { get: () => open })

    if (t.again) ask.classList.add("again")
    turn = { close: () => { open = false; ask.classList.remove("again") } }
    const has = kind.turn(q, t) ?? {}
    turn.leave = has.leave
    const hint = () => {
      banco.event("hint", { turn: at + 1 })
      quiet()
      say("hint", typeof has.hint === "function" ? has.hint() : has.hint)
    }
    const show = async () => {
      if (!open) return
      banco.event("solution", { turn: at + 1 })
      miss()
      close()
      put(actions)
      say("plain", "Guarda.")
      const mine = turn
      const text = await has.show()
      if (turn !== mine) return // he went to free play in the meantime
      say("right", text)
      solved()
    }
    if (open) put(actions, has.hint ? button([icon("hint"), "Un aiuto"], hint) : null, has.show ? button([icon("show"), "Mostra come si fa"], show) : null)
  }

  // ---- the end panel ----------------------------------------------------------------------------------------------------------------------
  const names = (list) => el("ul", { class: "g-names" }, list.map((q) => el("li", {}, q.name ?? q.id)))
  function finish({ questions, missed }) {
    mark(kind.id)
    question("Partita finita.")
    words.hidden = true // nothing is said here: the room is for the panel
    const last = common("end") // the things of the last turn go away: the world is left
    const own = kind.end?.(Object.assign(last, { questions, missed }))
    const sure = questions.filter((q) => !missed.includes(q))
    put(board, own ? el("div", { class: "g-end" }, own) : sure.length ? [el("p", {}, "Hai fatto:"), names(sure)] : null,
      missed.length ? [el("p", {}, missed.length === 1 ? "Questa torna nella prossima partita:" : "Queste tornano nella prossima partita:"), names(missed)] : null)
    put(actions, button("Un'altra partita", () => { leave(); play(); focus() }, "primary"), button("Basta così", stop))
    focus(actions.firstChild)
  }
  function stop() {
    question("Hai finito.")
    put(board, el("p", {}, "Quello che hai fatto resta qui."))
    put(actions, button("Gioca ancora", () => { leave(); play(); focus() }))
    focus(actions.firstChild)
  }

  // ---- free play --------------------------------------------------------------------------------------------------------------------------
  function playFree() {
    mark("free")
    turn = {}
    turn.leave = spec.free.start(Object.assign(common("free"), { open: true }))?.leave
  }

  play()
  banco.ready()
  return game
}
