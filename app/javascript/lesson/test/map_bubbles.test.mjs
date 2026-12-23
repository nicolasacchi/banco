// Round 13b (D-417): the numbered bubbles of a map on a phone. A bubble stays on its point's side (along each axis the bubbles come in the order of their
// points), covers no other bubble and no drawn route, and a leader joins it to its point when it had to move.
import "./setup.mjs"
import assert from "node:assert/strict"
import { pathToFileURL } from "node:url"
import { test } from "node:test"

const root = new URL("../../../../", import.meta.url)
const G = await import("lesson/diagrams/maps/geo")
const map = await import("lesson/diagrams/maps/map")
G.setBaseLoader((name) => import(pathToFileURL(new URL(`public/vendor/banco-maps@1/${name}.js`, root).pathname).href))

const SLACK = 3 // map.js ORDER_SLACK: two points this close on an axis have no order

// The crusades: a route from Roma to Bisanzio and Gerusalemme, five places numbered in the order they are listed (D-417: R2W10HistCrus, lesson 2013 card 3).
const CRUSADES = {
  type: "map",
  alt_it: "Il Mediterraneo con il viaggio dei crociati da Roma a Gerusalemme, passando per Costantinopoli, e cinque luoghi segnati da numeri che si leggono nell'elenco.",
  base: "mediterraneo_antico",
  places: [{ id: "roma" }, { id: "costantinopoli" }, { id: "gerusalemme" }, { id: "alessandria" }, { id: "atene" }],
  routes: [{ via: ["roma", "costantinopoli", "gerusalemme"], role: "other", label_it: "Prima crociata" }]
}
const PLAIN = { ...CRUSADES, routes: undefined, places: [{ id: "roma" }, { id: "ravenna" }, { id: "milano" }, { id: "atene" }, { id: "bisanzio" }, { id: "gerusalemme" }, { id: "alessandria" }, { id: "cartagine" }] }

const gap = (p, a, b) => {
  const dx = b[0] - a[0]
  const dy = b[1] - a[1]
  const t = Math.min(1, Math.max(0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy || 1)))
  return Math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)
}

// What a scene drew, in pixels: the dots of the places, the bubbles (a circle .dg-badge, in the order of the legend) and the routes' polylines.
function pieces(scene) {
  const dots = scene.shapes.filter((s) => s.cls === "dg-place").map((s) => [s.cx, s.cy])
  const bubbles = scene.shapes.filter((s) => s.cls === "dg-badge").map((s) => ({ c: [s.cx, s.cy], r: s.r }))
  const group = scene.shapes.find((s) => s.kind === "group")
  const routes = group.children.filter((c) => (c.cls ?? "").startsWith("dg-route")).map((c) => {
    const n = c.d.match(/-?\d+(\.\d+)?/g).map(Number)
    return Array.from({ length: n.length / 2 }, (_, i) => [group.at[0] + n[2 * i] * group.scale, group.at[1] + n[2 * i + 1] * group.scale])
  })
  return { dots, bubbles, routes }
}

for (const [name, data] of [["the crusades", CRUSADES], ["eight places and no route", PLAIN]]) {
  for (const width of [320, 360, 390, 414]) {
    for (const fontPx of [18, 20, 26]) {
      test(`${name} at ${width} px, ${fontPx} px text: bubbles keep their points' order, touch no other bubble and no route`, async () => {
        const d = JSON.parse(JSON.stringify(data))
        await map.prepare(d, {})
        const scene = map.layout(d, { width, fontPx, subject: "history" })
        assert.ok(!scene.error, scene.error?.message)
        const { dots, bubbles, routes } = pieces(scene)
        const labelled = d.routes?.length ? 1 : 0 // a route's own label is a bubble too, and comes first in the legend: its anchor is the route's middle
        assert.equal(bubbles.length, dots.length + labelled, "one bubble per place")
        const mine = bubbles.slice(labelled)
        for (let i = 0; i < bubbles.length; i++) {
          for (let j = i + 1; j < bubbles.length; j++) {
            assert.ok(Math.hypot(bubbles[i].c[0] - bubbles[j].c[0], bubbles[i].c[1] - bubbles[j].c[1]) >= 2 * bubbles[i].r, `bubbles ${i + 1} and ${j + 1} overlap`)
          }
          for (const line of routes) for (let s = 1; s < line.length; s++) assert.ok(gap(bubbles[i].c, line[s - 1], line[s]) > bubbles[i].r, `bubble ${i + 1} covers the route`)
        }
        for (let i = 0; i < mine.length; i++) {
          for (let j = i + 1; j < mine.length; j++) {
            for (const k of [0, 1]) {
              const dp = dots[i][k] - dots[j][k]
              if (Math.abs(dp) <= SLACK) continue
              assert.equal(Math.sign(mine[i].c[k] - mine[j].c[k]), Math.sign(dp), `bubbles ${i + 1} and ${j + 1} swap sides along ${k ? "y" : "x"}: ${JSON.stringify(mine.map((b) => b.c.map(Math.round)))} for points ${JSON.stringify(dots.map((p) => p.map(Math.round)))}`)
            }
          }
        }
        for (let i = 0; i < bubbles.length; i++) {
          const leader = scene.shapes.filter((s) => s.cls === "dg-leader" && Math.hypot(s.x2 - bubbles[i].c[0], s.y2 - bubbles[i].c[1]) < 0.5)
          assert.equal(leader.length, 1, `bubble ${i + 1} is joined to its point by a leader`)
        }
      })
    }
  }
}
