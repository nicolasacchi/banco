// banco-page kit 1.1: which question comes when (pure: no page, no scene). A round is `turns` questions: the missed ones of the round before first, then the
// ones never asked, then the ones asked longest ago; one of each level in turn, asked from the easy ones up. A question missed in the round takes the
// place of the last one, so it comes back once, later, and the round stays as long as it was; it opens the next round too.
const MOST_AGAIN = 2 // the missed questions in one new round: the others wait for the one after
const MOST_PAST = 80

const kindOf = (value) => (Array.isArray(value) ? "array" : value === null ? "null" : typeof value)
// The world to start from: what was saved over the start values, but a value of another kind than its start value (null for a list) is not taken.
export function sameKind(world, saved) {
  for (const [key, value] of Object.entries(kindOf(saved) === "object" ? saved : {})) {
    if (!(key in world) || world[key] === null || kindOf(world[key]) === kindOf(value)) world[key] = value
  }
  return world
}

// What is saved, small enough: the questions asked longest ago are forgotten first (they are asked again sooner, nothing else is lost). When the world
// alone does not fit it is given back as it is, and banco.save says so.
export function fitting(state, limit) {
  const bytes = () => new TextEncoder().encode(JSON.stringify(state)).length
  const rounds = Object.values(state.rounds = Object.fromEntries(Object.entries(state.rounds).map(([id, r]) => [id, { ...r }])))
  while (bytes() > limit) {
    const longest = rounds.reduce((a, b) => (b.past.length > a.past.length ? b : a))
    if (!longest.past.length) break
    longest.past = longest.past.slice(Math.ceil(longest.past.length / 8))
  }
  return state
}

// questions: [{ id, level }]; saved: the state of an earlier visit, of any revision of the page; rng(label): banco.rng.
export function createRound({ questions, turns, saved, rng }) {
  const byId = new Map(questions.map((q) => [q.id, q]))
  if (byId.size !== questions.length || byId.size < turns) throw new Error(`createGame: questions needs at least ${turns} different ids`)
  const known = (ids) => (Array.isArray(ids) ? ids.filter((id) => byId.has(id)) : [])
  const whole = (n, least) => (Number.isInteger(n) && n >= least ? n : least)
  const state = { round: whole(saved?.round, 1), ids: known(saved?.ids), at: whole(saved?.at, 0), back: known([saved?.back])[0] ?? null,
                  missed: known(saved?.missed), again: known(saved?.again), past: known(saved?.past) }
  const levelOf = (id) => byId.get(id).level ?? 0
  const levels = [...new Set(questions.map((q) => q.level ?? 0))].sort((a, b) => a - b)
  function deal() {
    const ids = state.again.slice(0, MOST_AGAIN)
    const rest = rng(`round-${state.round}`).shuffle(questions).map((q) => q.id).filter((id) => !ids.includes(id))
    const never = rest.filter((id) => !state.past.includes(id))
    const oldest = rest.filter((id) => state.past.includes(id)).sort((a, b) => state.past.indexOf(a) - state.past.indexOf(b))
    for (const pool of [never, oldest]) {
      for (let k = 0; ids.length < turns && pool.length; k++) {
        const i = pool.findIndex((id) => levelOf(id) === levels[k % levels.length])
        if (i >= 0) ids.push(...pool.splice(i, 1))
      }
    }
    state.ids = ids.sort((a, b) => levelOf(a) - levelOf(b))
    Object.assign(state, { at: 0, back: null, missed: [] })
  }

  if (state.ids.length !== turns || state.at >= turns) deal()

  return {
    state, // what is saved
    get at() { return state.at },
    get question() { return byId.get(state.ids[state.at]) },
    get isBack() { return state.at === turns - 1 && state.back === state.ids[state.at] },
    miss() {
      const id = state.ids[state.at]
      if (state.missed.includes(id)) return
      state.missed.push(id)
      if (state.back === null && state.at < turns - 2) { state.back = id; state.ids[turns - 1] = id }
    },
    // The question is done. At the end of the round: { round, questions, missed } of it, and the next round is dealt.
    solve() {
      const id = state.ids[state.at]
      state.past = [...state.past.filter((x) => x !== id), id].slice(-MOST_PAST)
      state.at += 1
      if (state.at < turns) return null
      const done = { round: state.round, questions: [...new Set(state.ids)].map((x) => byId.get(x)), missed: state.missed.map((x) => byId.get(x)) }
      state.again = [...new Set([...state.missed, ...state.again.filter((x) => !state.ids.includes(x))])]
      state.round += 1
      deal()
      return done
    }
  }
}
