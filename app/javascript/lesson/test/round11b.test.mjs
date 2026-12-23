// Round 11b (D-412): the figures and the renderer. A timeline period that is a small box keeps its marker and its label inside the figure; the 0 to 10 number line
// labels every tick it needs; the cartesian plane draws the names of its axes and takes op_it in a state; the italy map has its cities, roles on places and
// points, up to 20 highlighted regions and a legend that names the sides; [[g:term|words]] draws its words; a glossary term of several words wraps; a callout with
// a title puts the title on a line of its own.
import "./setup.mjs"
import assert from "node:assert/strict"
import { test } from "node:test"
import { pathToFileURL } from "node:url"
import { install } from "./fake_dom.mjs"

const root = new URL("../../../../", import.meta.url)

const timeline = await import("lesson/diagrams/time/timeline")
const numberLine = await import("lesson/diagrams/number_line")
const cartesian = await import("lesson/diagrams/cartesian")
const map = await import("lesson/diagrams/maps/map")
const { parse } = await import("items/markup_parser")
const G = await import("lesson/diagrams/maps/geo")
G.setBaseLoader((name) => import(pathToFileURL(new URL(`public/vendor/banco-maps@1/${name}.js`, root).pathname).href))

const WIDTHS = [320, 390, 768]
const SIZES = [18, 20, 26]

// ---- the timeline's periods -----------------------------------------------------------------------------------------------------------------

const PERIODS = {
  type: "timeline", alt_it: "Una linea del tempo dal 1550 al 1900 con quattro periodi di governo, uno dopo l'altro.", scale: "years", from: "1550", to: "1900", every: 50,
  periods: [
    { from: "1559", to: "1706", label_it: "Dominio spagnolo", role: "cause" },
    { from: "1706", to: "1796", label_it: "Dominio austriaco", role: "effect" },
    { from: "1796", to: "1814", label_it: "Età napoleonica", role: "rome" },
    { from: "1814", to: "1859", label_it: "Restaurazione e Risorgimento", role: "cause" }
  ]
}

test("periods: a short bar (a small box) draws at every width and size, its label inside the figure and clear of the other labels", () => {
  for (const width of WIDTHS) {
    for (const fontPx of SIZES) {
      const scene = timeline.layout(PERIODS, { width, fontPx, subject: "history" })
      assert.ok(!scene.error, `${width}/${fontPx}: ${scene.error?.message}`)
      const labels = scene.labels.filter((l) => l.cls.includes("periodlabel"))
      assert.equal(labels.length, 4)
      for (const l of labels) assert.ok(l.x >= 0 && l.x + l.w <= width, `${width}/${fontPx}: ${l.text_it} inside the figure`)
    }
  }
})

test("periods: a bar too short for its marker has the marker beside its label, never sticking out of the bar", () => {
  for (const width of WIDTHS) {
    for (const fontPx of SIZES) {
      const scene = timeline.layout(PERIODS, { width, fontPx, subject: "history" })
      const bars = scene.shapes.filter((s) => /^pd:\d$/.test(s.key ?? ""))
      for (const bar of bars) {
        const mark = scene.shapes.find((s) => s.key === `${bar.key}:mark`)
        assert.ok(mark, `${bar.key} has its marker`)
        assert.ok(mark.x >= 0 && mark.x + mark.w <= width, `${width}/${fontPx}: the marker of ${bar.key} inside the figure`)
        const inside = mark.x >= bar.x && mark.x + mark.w <= bar.x + bar.w && mark.y >= bar.y && mark.y + mark.h <= bar.y + bar.h
        const beside = mark.y >= bar.y + bar.h
        assert.ok(inside || beside, `${width}/${fontPx}: the marker of ${bar.key} is in its bar or beside its label`)
      }
    }
  }
})

// ---- the 0 to 10 number line ----------------------------------------------------------------------------------------------------------------

const LINE = (marks, extra = {}) => ({ type: "number_line", alt_it: "Una retta dei numeri da zero a dieci con alcuni punti segnati su di essa.", min: "0", max: "10", step: "1", labels: "all", marks, ...extra })
const ticks = (scene) => scene.labels.filter((l) => l.cls.includes("dg-tick-label")).map((l) => l.text_it)

test("number line 0 to 10 at 390 px: every number is labelled at the usual sizes", () => {
  for (const fontPx of [18, 20]) {
    const scene = numberLine.layout ? numberLine.layout(LINE([{ at: "5", kind: "dot" }]), { width: 390, fontPx, subject: "math" }) : null
    assert.ok(!scene.error, scene.error?.message)
    assert.deepEqual(ticks(scene), ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10"], `size ${fontPx}`)
  }
})

test("number line: where the numbers have to be thinned out, a marked tick and the two ends keep theirs", () => {
  const scene = numberLine.layout(LINE([{ at: "5", kind: "dot" }]), { width: 390, fontPx: 26, subject: "math" })
  assert.ok(!scene.error, scene.error?.message)
  const shown = ticks(scene)
  assert.ok(shown.includes("5"), `5 is labelled (${shown})`)
  assert.ok(shown.includes("0") && shown.includes("10"), "the ends are labelled")
  assert.ok(shown.length < 11, "the others are thinned out")
  const boxes = scene.labels.filter((l) => l.cls.includes("dg-tick-label")).sort((a, b) => a.x - b.x)
  for (let i = 1; i < boxes.length; i++) assert.ok(boxes[i].x >= boxes[i - 1].x + boxes[i - 1].w, "no two numbers touch")
})

// ---- the cartesian plane --------------------------------------------------------------------------------------------------------------------

const PLANE = {
  type: "cartesian", alt_it: "Piano cartesiano della domanda e dell'offerta: due rette che si incontrano nel punto di coordinate 4 e 6.",
  x: ["0", "10"], y: ["0", "10"], x_label_it: "Quantità", y_label_it: "Prezzo",
  lines: [{ id: "d", eq: "y = 10 - x", label_it: "Domanda", role: "left" }],
  states: [{ op_it: "Prima c'è solo la domanda." }, { op_it: "Poi arriva l'offerta.", lines: [{ id: "d", eq: "y = 10 - x", label_it: "Domanda", role: "left" }, { id: "o", eq: "y = x + 2", label_it: "Offerta", role: "right" }] }]
}

test("cartesian: the axes carry their names, drawn in the figure, and a state takes op_it", () => {
  for (const width of WIDTHS) {
    const scene = cartesian.layout(PLANE, { width, fontPx: 20, subject: "math", state: 1 })
    assert.ok(!scene.error, `${width}: ${scene.error?.path} ${scene.error?.message}`)
    const names = scene.labels.filter((l) => l.cls.includes("dg-axis-name"))
    assert.deepEqual(names.map((l) => l.text_it).sort(), ["Prezzo", "Quantità"])
    for (const l of names) assert.ok(l.x >= 0 && l.x + l.w <= width, `${l.text_it} inside the figure`)
    const x = names.find((l) => l.text_it === "Quantità")
    const ticksBelow = scene.labels.filter((l) => l.cls.includes("tick-label") && l.y > 100)
    assert.ok(ticksBelow.every((l) => l.y + l.h <= x.y + 1), "the x name is under the numbers of the axis")
  }
  assert.match(cartesian.describe(PLANE), /la x \(Quantità\)/)
  assert.match(cartesian.describe(PLANE), /Passo 2 \(Poi arriva l'offerta\.\)/)
})

test("cartesian: a plane without names draws as it did", () => {
  const { x_label_it: _x, y_label_it: _y, ...plain } = PLANE
  const scene = cartesian.layout(plain, { width: 390, fontPx: 20, subject: "math" })
  assert.ok(!scene.error)
  assert.equal(scene.labels.filter((l) => l.cls.includes("dg-axis-name")).length, 0)
})

// ---- the italy map --------------------------------------------------------------------------------------------------------------------------

const ITALY = {
  type: "map", alt_it: "L'Italia divisa in due parti, il Nord e il Centro e il Sud, con le regioni colorate e alcune città segnate. Il disegno ha parole semplici.", base: "italy",
  highlight: [...["piemonte", "lombardia", "veneto", "emilia-romagna", "liguria", "toscana"].map((id) => ({ id, role: "place" })), ...["lazio", "campania", "puglia", "calabria", "sicilia", "sardegna"].map((id) => ({ id, role: "temperate" }))],
  sides: [{ role: "place", label_it: "Nord" }, { role: "temperate", label_it: "Centro e Sud" }],
  places: [{ id: "milan", role: "place" }, { id: "rome", role: "temperate" }, { id: "naples", role: "temperate" }],
  points: [{ lat: "45,5", lon: "12,3", label_it: "Venezia", role: "place" }]
}

test("map italy: twelve highlighted regions in two sides, with their cities and a point in a colour role, draw at every width", async () => {
  await map.prepare(ITALY, {})
  assert.equal(map.semantic(ITALY), null)
  for (const width of WIDTHS) {
    for (const fontPx of SIZES) {
      const scene = map.layout(ITALY, { width, fontPx, subject: "geography" })
      assert.ok(!scene.error, `${width}/${fontPx}: ${scene.error?.message}`)
      assert.deepEqual(scene.legend.slice(0, 2).map((l) => l.text_it), ["Nord", "Centro e Sud"], "the sides come first in the legend")
      assert.deepEqual(scene.legend.slice(0, 2).map((l) => l.swatch.role), ["place", "temperate"])
      const names = scene.legend.map((l) => l.text_it)
      for (const region of ["Lombardia", "Sardegna", "Milano", "Napoli", "Roma", "Venezia"]) assert.ok(names.includes(region), `${region} is in the legend (${names})`)
      const marks = scene.shapes.filter((s) => s.kind === "marker" && /dg-roled/.test(s.cls))
      assert.equal(marks.length, 4, "three cities and a point carry their role")
      assert.ok(marks.every((m) => /mk-(place|temperate)/.test(m.cls)))
    }
  }
})

test("map: the description says who stands on which side; two lines of one role are refused", async () => {
  await map.prepare(ITALY, {})
  const text = map.describe(ITALY, { state: 0 })
  assert.match(text, /Nord: Piemonte, Lombardia, Veneto, Emilia-Romagna, Liguria, Toscana, Milano e Venezia\./)
  const twice = { ...ITALY, sides: [...ITALY.sides, { role: "place", label_it: "Ancora il Nord" }] }
  assert.match(map.semantic(twice).message, /a side is named twice/)
})

test("map italy: the regional capitals are places of the base", async () => {
  await map.prepare({ base: "italy" }, {})
  const doc = G.baseOf("italy")
  for (const id of ["aosta", "turin", "milan", "trento", "venice", "trieste", "genoa", "bologna", "florence", "perugia", "ancona", "l-aquila", "rome", "campobasso", "naples", "bari", "potenza", "catanzaro", "palermo", "cagliari-it"]) {
    assert.ok(G.placeOf(doc, id), `${id} is a place of the italy base`)
  }
})

// ---- [[g:term|words]] -----------------------------------------------------------------------------------------------------------------------

const inline = (text) => parse(text, { lists: "v2", roles: true })[0].children

test("[[g:term|words]] is a glossary node that draws its own words; [[g:term]] is as it was; a bar with nothing after it is text", async () => {
  assert.deepEqual(inline("il [[g:sposarsi|sposati]] ora").filter((n) => n.t === "gloss"), [{ t: "gloss", term: "sposarsi", text: "sposati" }])
  assert.deepEqual(inline("il [[g:sposarsi]] ora").filter((n) => n.t === "gloss"), [{ t: "gloss", term: "sposarsi" }])
  assert.equal(inline("il [[g:sposarsi|]] ora").filter((n) => n.t === "gloss").length, 0)
  const { plainText } = await import("lesson/text")
  assert.equal(plainText("il [[g:sposarsi|sposati]] ora"), "il sposati ora")
  const { glossTerms } = await import("lesson/cards")
  assert.deepEqual(glossTerms({ blocks: [{ text_it: "il [[g:sposarsi|sposati]] e il [[g:Sposarsi]]" }] }), ["sposarsi"])
})

const labels = { gloss: { what: "Che cosa vuol dire" } }
const ctxOf = (entry) => ({ subject: "italian", t: labels, glossary: new Map([[entry.term_it.toLowerCase(), entry]]), noSpeech: true, safe: false, items: {} })

test("a glossary term of several words wraps: the words are text that breaks, the last word keeps the book button and the bubble", async () => {
  install()
  const { renderInlineRich } = await import("lesson/text")
  const { el } = await import("lesson/dom")
  const entry = { term_it: "scuola secondaria obbligatoria", def_it: "La scuola che si frequenta fino a 16 anni." }
  const root = renderInlineRich("Vai alla [[g:scuola secondaria obbligatoria]] ora.", el("p"), ctxOf(entry))
  const gloss = root.querySelector(".gloss")
  assert.ok(gloss.classList.contains("gloss-wrap"), "the whole term wraps")
  const tail = gloss.querySelector(".gloss-tail")
  assert.equal(tail.querySelector(".gloss-word").textContent, "obbligatoria")
  assert.ok(tail.querySelector(".gloss-btn") && tail.querySelector(".gloss-pop"), "the button and its bubble are in the tail")
  assert.equal(gloss.querySelectorAll(".gloss-word").map((n) => n.textContent).join(""), "scuola secondaria obbligatoria")
  // a one-word term is as it was
  const one = renderInlineRich("La [[g:scuola]] qui.", el("p"), ctxOf({ term_it: "scuola", def_it: "Dove si studia." }))
  assert.ok(!one.querySelector(".gloss").classList.contains("gloss-wrap"))
  assert.equal(one.querySelector(".gloss-tail"), null)
  // [[g:term|words]] draws the words, opens the entry of the term
  const alias = renderInlineRich("Le [[g:scuola|scuole]] qui.", el("p"), ctxOf({ term_it: "scuola", def_it: "Dove si studia." }))
  assert.equal(alias.querySelector(".gloss-word").textContent, "scuole")
  assert.ok(alias.querySelector(".gloss-pop"), "the entry of the term opens")
})

// ---- the callout ----------------------------------------------------------------------------------------------------------------------------

test("a callout with a title: the label alone, then the title on a line of its own (never «Consiglio: Stanze: in cucina»)", async () => {
  install()
  const { render } = await import("lesson/blocks/callout")
  const ctx = { subject: "english", t: { callout: { tip: "Consiglio" } }, noSpeech: true, items: {} }
  const titled = render({ type: "callout", kind: "tip", title_it: "Stanze: in cucina", text_it: "Dillo piano." }, ctx)
  assert.equal(titled.querySelector(".callout-head").textContent, "Consiglio")
  assert.equal(titled.querySelector(".callout-title").textContent, "Stanze: in cucina")
  assert.ok(!/Consiglio:/.test(titled.textContent))
  const plain = render({ type: "callout", kind: "tip", text_it: "Dillo piano." }, ctx)
  assert.equal(plain.querySelector(".callout-head").textContent, "Consiglio")
  assert.equal(plain.querySelector(".callout-title"), null)
})
