// Le torte a fette: which cake shows the fraction. The cakes he finds stay on the shelf behind.
import { createGame, fraction } from "banco/game"
import { box, createStage, model, rod, wedge } from "banco/stage"

const questions = [[1, 2], [1, 3], [2, 3], [1, 4], [3, 4], [2, 5], [3, 5], [5, 6], [3, 8], [5, 8]].map(([n, d]) => ({ id: `${n}-${d}`, name: `${n}/${d}`, n, d, level: d > 4 ? 2 : 1 }))
const slices = (n) => (n === 1 ? "resta 1 fetta" : `restano ${n} fette`)

// A cake cut in d slices with n of them left, on its plate: one object, one draw call.
function cake({ n, d }, place) {
  const parts = [[rod(1.15, 0.1), "white"]]
  const step = (Math.PI * 2) / d
  for (let i = 0; i < n; i++) {
    const [from, to] = [i * step + 0.03, (i + 1) * step - 0.03]
    parts.push([wedge(0.95, 0.4, from, to), "sand", { y: 0.1 }], [wedge(0.97, 0.16, from, to), "pink", { y: 0.48 }])
  }
  return model(parts, place)
}

// Two other cakes: the slices that are gone instead of the ones left, and one with other slices.
function others({ n, d }) {
  const all = [[d - n, d], [n, d + 1], [1, 3], [3, 4], [2, 5]].map(([a, b]) => ({ n: a, d: b }))
  const same = (a, b) => a.n * b.d === b.n * a.d
  return all.filter((c, i) => !same(c, { n, d }) && !all.slice(0, i).some((b) => same(b, c))).slice(0, 2)
}

const shelfAt = (i) => ({ x: -2.7 + (i % 10) * 0.6, y: 1.12, z: -2.3, s: 0.26 })

await createGame({
  title: "Le torte a fette",
  subject: "math",
  questions,
  world: { shelf: [] }, // the ids of the cakes found
  scene(host, { world }) {
    const stage = createStage(host, { label: "Tre torte su un tavolo e una mensola", view: { size: [7.6, 4.2], at: [0, 0.55, -0.3], pitch: 0.62 } })
    stage.add(model([[box(6.6, 0.16, 0.9), "wood", { y: 0.95, z: -2.3 }], [box(0.2, 0.95, 0.6), "wood", { x: -2.9, z: -2.3 }], [box(0.2, 0.95, 0.6), "wood", { x: 2.9, z: -2.3 }]]))
    world.shelf = world.shelf.filter((id) => questions.some((q) => q.id === id)) // an older revision may have saved others
    world.shelf.forEach((id, i) => stage.add(cake(questions.find((q) => q.id === id), shelfAt(i))))
    return stage
  },
  turn(q, t) {
    const { stage, set, world } = t
    t.ask("Tocca la torta dove resta ", fraction(q.n, q.d), ".")
    const cakes = t.rng.shuffle([q, ...others(q)]).map((c, i) => ({ ...c, right: c === q, object: cake(c, { x: (i - 1) * 2.55 }) }))
    set.add(...cakes.map((c) => c.object))
    const right = cakes.find((c) => c.right)
    const why = (c) => `Qui ${slices(c.n)} su ${c.d}.`
    const keep = () => { // the world first, then the movement: he can go on at once
      if (world.shelf.includes(q.id)) return stage.move(right.object, { y: 0.25 })
      world.shelf.push(q.id)
      stage.add(right.object)
      return stage.move(right.object, shelfAt(world.shelf.length - 1), { ms: 900, hop: 1.2, ease: "smooth" })
    }
    stage.targets(cakes.map((c, i) => ({ object: c.object, name: `Torta ${i + 1}: ${slices(c.n)} su ${c.d}`, pick() {
      if (!c.right) return t.wrong(`${why(c)} Cerca ${q.n} su ${q.d}.`, c.object)
      t.right(why(c), " È ", fraction(q.n, q.d), " della torta.")
      keep()
    } })))
    return {
      hint: () => ["Il numero sotto dice in quante fette era tagliata la torta: ", String(q.d), "."],
      async show() { stage.point(right.object); await stage.wait(1200); stage.point(null); await keep(); return [why(q), " È ", fraction(q.n, q.d), " della torta."] }
    }
  }
})
