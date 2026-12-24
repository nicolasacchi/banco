// The order of the questions of a game (kit 1.1, D-429): node --test 'test/javascript/pages_kit/*.test.mjs'
import test from "node:test"
import assert from "node:assert/strict"
import { createRound } from "../../../lib/pages_kit/1.1/round.mjs"
import { makeRng } from "../../../lib/pages_kit/1.1/rng.mjs"

const questions = Array.from({ length: 12 }, (_, i) => ({ id: `q${i}`, level: 1 + (i % 3) }))
const rng = (label) => makeRng([...label].reduce((h, c) => h * 31 + c.charCodeAt(0), 7))
const start = (saved = null) => createRound({ questions, turns: 5, saved, rng })
// Plays a round; `missed`: the turns (0 to 4) where he is wrong once. The ids asked, and what solve() gave at the end.
function play(round, missed = []) {
  const asked = []
  for (let turn = 0; ; turn++) {
    asked.push(round.question.id)
    if (missed.includes(turn)) round.miss()
    const done = round.solve()
    if (done) return { asked, done }
  }
}

test("a round has five different questions, the easy ones first, and the next round asks others", () => {
  const round = start()
  const first = play(round).asked
  assert.equal(new Set(first).size, 5)
  const levels = first.map((id) => questions.find((q) => q.id === id).level)
  assert.deepEqual(levels, [...levels].sort())
  assert.equal(play(round).asked.filter((id) => first.includes(id)).length, 0)
})

test("a round has one question of each level in turn, whatever the seed; with one level nothing changes", () => {
  for (let seed = 1; seed <= 20; seed++) {
    const round = createRound({ questions, turns: 5, saved: null, rng: (label) => makeRng(seed * 1000 + label.length) })
    assert.deepEqual(play(round).asked.map((id) => questions.find((q) => q.id === id).level), [1, 1, 2, 2, 3])
  }
  const plain = createRound({ questions: questions.map(({ id }) => ({ id })), turns: 5, saved: null, rng })
  assert.equal(new Set(play(plain).asked).size, 5)
})

test("a missed question comes back as the last of the same round and in the next one", () => {
  const round = start()
  const { asked, done } = play(round, [1])
  assert.equal(asked.length, 5)
  assert.equal(asked[4], asked[1])
  assert.deepEqual(done.missed.map((q) => q.id), [asked[1]])
  assert.equal(done.questions.length, 4)
  assert.ok(play(round).asked.includes(asked[1]))
  assert.ok(!play(round).asked.includes(asked[1]), "seen again without a mistake: it is over")
})

test("missed at the end of the round there is no room: it waits for the next round", () => {
  const round = start()
  const { asked } = play(round, [3, 4])
  assert.equal(new Set(asked).size, 5)
  const next = play(round).asked
  assert.ok(next.includes(asked[3]) && next.includes(asked[4]))
})

test("of many missed questions two open the next round and the others the one after", () => {
  const round = start()
  const { asked } = play(round, [0, 1, 2, 3])
  const old = asked.slice(0, 4)
  const second = play(round).asked.filter((id) => old.includes(id))
  assert.equal(second.length, 2)
  const third = play(round).asked.filter((id) => old.includes(id))
  assert.deepEqual([...second, ...third].sort(), [...old].sort())
})

test("a round left in the middle goes on where it was", () => {
  const round = start()
  round.miss()
  round.solve()
  const back = start(JSON.parse(JSON.stringify(round.state)))
  assert.equal(back.at, 1)
  assert.equal(back.question.id, round.question.id)
  assert.deepEqual(play(back).asked, play(round).asked)
})

test("a saved state of another revision or of no sense starts a whole round", () => {
  for (const saved of [{}, { ids: ["gone", "q1"], at: 3 }, { round: "x", ids: 7, at: -2, again: [null], past: {} }, { round: 2, ids: ["q1", "q2", "q3", "q4", "q5"], at: 5 }]) {
    const round = start(saved)
    assert.equal(round.at, 0)
    assert.equal(new Set(play(round).asked).size, 5)
  }
})

test("too few questions, or two with one id, is an error of the author", () => {
  assert.throws(() => createRound({ questions: questions.slice(0, 4), turns: 5, saved: null, rng }), /at least 5/)
  assert.throws(() => createRound({ questions: [...questions, questions[0]], turns: 5, saved: null, rng }), /different ids/)
})
