// Round 13b (D-417): the branched and ring molecules of chem/molecules, drawn by `molecule` at the widths and text sizes of a phone and a laptop. The atoms do not
// overlap, the bonds are the ones of the table (a double bond is two lines), the carbons of a ring sit on one circle with the bonds between neighbours, and
// benzene alternates two lines and one line round the ring.
import "./setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"

const mol = await import("lesson/diagrams/science/molecule")
const lay = (items, over = {}) => mol.layout({ type: "molecule", alt_it: "Una molecola organica disegnata con tutti i suoi atomi e i suoi legami, per la prova.", items, style: "balls", show: ["symbols"] }, { width: 360, fontPx: 20, subject: "chemistry", ...over })

const BONDS = { "CH3CH2CH2CH3": 13, "CH(CH3)3": 13, C6H12: 18, C6H6: 15 } // the lines drawn: one for a single bond, two for a double bond

for (const formula of Object.keys(BONDS)) {
  for (const width of [320, 390, 738, 1280]) {
    for (const fontPx of [18, 20, 26]) {
      test(`${formula} at ${width} px, ${fontPx} px text: atoms apart, bonds as in the table, no finding`, () => {
        const scene = lay([{ formula }], { width, fontPx })
        assert.equal(scene.error, undefined, JSON.stringify(scene.error))
        const atoms = scene.shapes.filter((s) => s.kind === "circle" && /dg-atom/.test(s.cls))
        const bonds = scene.shapes.filter((s) => s.cls?.startsWith("dg-bond"))
        assert.equal(bonds.length, BONDS[formula])
        for (let i = 0; i < atoms.length; i++) {
          for (let j = i + 1; j < atoms.length; j++) assert.ok(Math.hypot(atoms[i].cx - atoms[j].cx, atoms[i].cy - atoms[j].cy) >= atoms[i].r + atoms[j].r, `atoms ${i} and ${j} overlap`)
        }
        for (const a of atoms) assert.ok(a.cx - a.r >= -0.5 && a.cx + a.r <= width + 0.5, "an atom inside the figure")
        const symbols = scene.labels.filter((l) => /^[CH]$/.test(l.text_it))
        assert.equal(symbols.length, atoms.length, "a symbol in every atom")
        for (let i = 0; i < symbols.length; i++) {
          for (let j = i + 1; j < symbols.length; j++) {
            const p = symbols[i]
            const q = symbols[j]
            assert.ok(p.x + p.w <= q.x || q.x + q.w <= p.x || p.y + p.h <= q.y || q.y + q.h <= p.y, "two symbols overlap")
          }
        }
      })
    }
  }
}

for (const [formula, pattern] of [["C6H12", [1, 1, 1, 1, 1, 1]], ["C6H6", [2, 1, 2, 1, 2, 1]]]) {
  test(`${formula}: six carbons on one circle, a bond between each neighbour pair${pattern[0] === 2 ? ", double and single in turn" : ""}`, () => {
    const scene = lay([{ formula }], { width: 738 })
    const carbons = scene.shapes.filter((s) => s.kind === "circle" && /dg-atom-C/.test(s.cls))
    assert.equal(carbons.length, 6)
    const cx = carbons.reduce((s, c) => s + c.cx, 0) / 6
    const cy = carbons.reduce((s, c) => s + c.cy, 0) / 6
    const radii = carbons.map((c) => Math.hypot(c.cx - cx, c.cy - cy))
    assert.ok(Math.max(...radii) - Math.min(...radii) < 1, `a regular ring: ${radii.map(Math.round)}`)
    const near = (x, y) => carbons.findIndex((c) => Math.hypot(c.cx - x, c.cy - y) < 8)
    const lines = new Map()
    for (const b of scene.shapes.filter((s) => s.cls?.startsWith("dg-bond"))) {
      const a = near(b.x1, b.y1)
      const z = near(b.x2, b.y2)
      if (a < 0 || z < 0 || a === z) continue
      const key = [a, z].sort().join("-")
      lines.set(key, (lines.get(key) ?? 0) + 1)
    }
    assert.equal(lines.size, 6, "six ring bonds")
    // walk the ring from carbon 0 by its neighbours
    const next = (c, from) => [...lines.keys()].map((k) => k.split("-").map(Number)).filter((p) => p.includes(c)).map((p) => p.find((x) => x !== c)).find((x) => x !== from)
    let prev = -1
    let at = 0
    const walked = []
    for (let i = 0; i < 6; i++) {
      const to = next(at, prev)
      walked.push(lines.get([at, to].sort().join("-")))
      prev = at
      at = to
    }
    assert.equal(at, 0, "the ring closes")
    const forward = pattern.join(""), turned = [...pattern.slice(1), pattern[0]].join("")
    assert.ok([forward, turned].includes(walked.join("")), `bond lines round the ring: ${walked}`)
  })
}

test("the library keeps the isomers apart: the two butanes are different molecules with the atoms of C4H10", () => {
  const a = lay([{ formula: "CH3CH2CH2CH3" }])
  const b = lay([{ formula: "CH(CH3)3" }])
  assert.equal(a.error, undefined)
  assert.equal(b.error, undefined)
  assert.notDeepEqual(a.shapes.filter((s) => s.kind === "circle").map((s) => [Math.round(s.cx), Math.round(s.cy)]), b.shapes.filter((s) => s.kind === "circle").map((s) => [Math.round(s.cx), Math.round(s.cy)]))
  const c = lay([{ formula: "C4H10" }])
  assert.equal(c.error?.code, "E-LESSON-DATA", "C4H10 is both isomers and a key of neither")
})
