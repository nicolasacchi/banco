// floor_plan (D-420, round 14c): a plan of a home, a classroom or a shop on a grid of at most 4 x 4 cells. `rooms` are rectangles of whole cells, `doors` are gaps
// in a wall (a gap in the wall two rooms share, or in an outside wall, with a thin dashed line across it), `items` are objects (an icon of ours or a plain block, and a name) placed in a room at a
// cell and against a wall of it. A state lights rooms and objects: a thick outline, a tint and an underlined name, never colour alone.
// Names: a room's name stands in its top left corner, an object's under its icon, each inside its own cell or room. When one of them does not fit (a word wider
// than its place, three lines), every name of the figure becomes a key (A, B.. for the rooms, 1, 2.. for the objects) with the names in a list under the plan:
// the same plan at every width, labels never over one another.
// Select mode (L3): only the `given` rooms and objects keep their names (the figure the page gets has no other), no colour role, no lit piece; the candidates are
// the others, in reading order (rows first), each a tap zone drawn alike. The Ruby twin is Lessons::Diagrams::FloorPlan (the same checks in the same order);
// both run test/fixtures/diagrams/types/floor_plan.json.
import schema from "lesson/diagram_schemas/floor_plan"
import palette from "lesson/palette"
import { effectiveState, finish, label, listIt, roleInfo, shape, stateCount, words } from "lesson/diagrams/common"
import { run } from "lesson/diagrams/run"

export const type = "floor_plan"
export { schema }

const LABEL_WORDS = 6
const OUTSIDE = "outside"
const SIDES = ["n", "e", "s", "w"]
const STEP = { n: [0, -1], e: [1, 0], s: [0, 1], w: [-1, 0] }
const OPPOSITE = { n: "s", s: "n", e: "w", w: "e" }
const LINES_MAX = 3

// ---- the grid (Lessons::Diagrams::FloorPlan does the same operations) -------------------------------------------------------------------------------

export const cellsOf = (room) => {
  const out = []
  for (let y = room.y; y < room.y + room.h; y++) for (let x = room.x; x < room.x + room.w; x++) out.push([x, y])
  return out
}
const roomAt = (rooms, x, y) => rooms.find((r) => x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h)

// The edges [cx, cy, side] of room a (cells in reading order) that face room b or, without b, no room (the border of the plan, an empty cell), on `side` when given.
export function wall(rooms, a, b = null, side = null) {
  const out = []
  for (const [x, y] of cellsOf(a)) {
    for (const s of SIDES) {
      if (side && s !== side) continue
      const [dx, dy] = STEP[s]
      const other = roomAt(rooms, x + dx, y + dy)
      if (b ? other === b : other === undefined) out.push([x, y, s])
    }
  }
  return out
}

// one physical edge, whoever names it: horizontal ("h", column, boundary row) or vertical ("v", boundary column, row)
export function edgeKey(x, y, side) {
  if (side === "n") return `h,${x},${y}`
  if (side === "s") return `h,${x},${y + 1}`
  if (side === "w") return `v,${x},${y}`
  return `v,${x + 1},${y}`
}

// where an object stands, in quarter cells, rows first: the reading order of the objects
const slotOf = (item, room) => {
  const [x, y] = item.cell ?? [room.x, room.y]
  return [4 * y + ({ n: 1, s: 3 }[item.edge] ?? 2), 4 * x + ({ w: 1, e: 3 }[item.edge] ?? 2)]
}
const bySlot = (a, b) => a[0] - b[0] || a[1] - b[1]

// The stored ids of rooms or objects in reading order, the ones `given` left out: the candidates of a select check.
export function targetIds(data, set) {
  const given = new Set(data.given ?? [])
  if (set === "rooms") return [...data.rooms].sort((a, b) => a.y - b.y || a.x - b.x).map((r) => r.id).filter((id) => !given.has(id))
  if (set === "items") {
    const rank = (it) => slotOf(it, data.rooms.find((r) => r.id === it.in))
    return [...(data.items ?? [])].sort((a, b) => bySlot(rank(a), rank(b))).map((it) => it.id).filter((id) => !given.has(id))
  }
  return []
}

// ---- semantics (the same checks, in the same order, as Lessons::Diagrams::FloorPlan) ---------------------------------------------------------------------

function doorProblem(door, i, rooms, edges) {
  const at = `/doors/${i}`
  const [from, to] = door.between
  const a = rooms.find((r) => r.id === from)
  if (!a) return { path: `${at}/between/0`, message: `${from} is not a room` }
  const b = rooms.find((r) => r.id === to)
  if (!b && to !== OUTSIDE) return { path: `${at}/between/1`, message: `${to} is not a room (or outside)` }
  if (from === to) return { path: `${at}/between`, message: "a door joins two different rooms" }
  let list
  if (b) {
    if (door.side) return { path: `${at}/side`, message: "the side is only for a door to the outside" }
    list = wall(rooms, a, b)
    if (list.length === 0) return { path: `${at}/between`, message: `the rooms ${from} and ${to} share no wall` }
  } else {
    if (!door.side) return { path: `${at}/side`, message: "a door to the outside names its side" }
    list = wall(rooms, a, null, door.side)
    if (list.length === 0) return { path: `${at}/side`, message: `the room ${from} has no outside wall on that side` }
  }
  const index = door.at ?? 0
  if (index >= list.length) return { path: `${at}/at`, message: `the wall has ${list.length} cells: at is 0 to ${list.length - 1}` }
  const mine = edgeKey(...list[index])
  if (edges.includes(mine)) return { path: at, message: "two doors are in the same place" }
  edges.push(mine)
  return null
}

function staticProblem(data, ctx, select = false) {
  const rooms = data.rooms
  const known = new Set()
  for (let i = 0; i < rooms.length; i++) {
    const room = rooms[i]
    const at = `/rooms/${i}`
    if (known.has(room.id)) return { path: `${at}/id`, message: `the id ${room.id} is used twice` }
    if (room.id === OUTSIDE) return { path: `${at}/id`, message: "outside is not the name of a room" }
    known.add(room.id)
    if (words(room.label_it) > LABEL_WORDS) return { path: `${at}/label_it`, message: `a label has ${words(room.label_it)} words (at most ${LABEL_WORDS})` }
    // the page's select figure has one neutral label on every room it does not name: two equal names are refused only in the other modes
    if (!select && rooms.findIndex((x) => x.label_it.trim().toLowerCase() === room.label_it.trim().toLowerCase()) !== i) return { path: `${at}/label_it`, message: `two rooms are called ${room.label_it}` }
    if (room.x + room.w > data.cols || room.y + room.h > data.rows) return { path: at, message: `the room ${room.id} leaves the plan` }
    const other = rooms.slice(0, i).find((r) => cellsOf(r).some(([x, y]) => x >= room.x && x < room.x + room.w && y >= room.y && y < room.y + room.h))
    if (other) return { path: at, message: `the rooms ${other.id} and ${room.id} share a cell` }
  }
  const edges = []
  for (const [i, door] of (data.doors ?? []).entries()) {
    const found = doorProblem(door, i, rooms, edges)
    if (found) return found
  }
  const allowed = ctx?.icons ?? new Set([...palette.icons.structural, ...(palette.icons.subjects[ctx?.subject] ?? [])])
  const slots = new Map()
  for (const [i, item] of (data.items ?? []).entries()) {
    const at = `/items/${i}`
    if (known.has(item.id)) return { path: `${at}/id`, message: `the id ${item.id} is used twice` }
    known.add(item.id)
    if (words(item.label_it) > LABEL_WORDS) return { path: `${at}/label_it`, message: `a label has ${words(item.label_it)} words (at most ${LABEL_WORDS})` }
    if (item.icon && !allowed.has(item.icon)) return { path: `${at}/icon`, message: "an icon that is not in our list", code: "E-LESSON-ICON" }
    const room = rooms.find((r) => r.id === item.in)
    if (!room) return { path: `${at}/in`, message: `${item.in} is not a room` }
    const cell = item.cell ?? [room.x, room.y]
    if (!cellsOf(room).some(([x, y]) => x === cell[0] && y === cell[1])) return { path: `${at}/cell`, message: `the cell ${cell.join(", ")} is not in the room ${room.id}` }
    const cellKey = cell.join(",")
    const taken = slots.get(cellKey) ?? []
    const edge = item.edge ?? "c"
    if (taken.includes(edge)) return { path: at, message: "two objects are in the same place of a cell" }
    const both = [...taken, edge]
    if (!(both.length === 1 || (both.length === 2 && OPPOSITE[both[0]] === both[1]))) return { path: at, message: "a cell holds one object, or two against opposite walls" }
    slots.set(cellKey, both)
  }
  for (const [k, id] of (data.given ?? []).entries()) if (!known.has(id)) return { path: `/given/${k}`, message: `${id} is not a room or an object` }
  return null
}

function stateProblem(eff, path) {
  const known = new Set([...eff.rooms.map((r) => r.id), ...(eff.items ?? []).map((x) => x.id)])
  for (const [k, id] of (eff.highlight ?? []).entries()) if (!known.has(id)) return { path: `${path}/highlight/${k}`, message: `${id} is not a room or an object` }
  return null
}

export function semantic(data, ctx) {
  const top = staticProblem(data, ctx, ctx?.mode === "select")
  if (top) return top
  const count = stateCount(data)
  for (let i = 0; i < count; i++) {
    const found = stateProblem(effectiveState(data, i), data.states?.length ? `/states/${i}` : "")
    if (found) return found
  }
  return null
}

// ---- layout -----------------------------------------------------------------------------------------------------------------------------------------

// A label measured in its own classes (a bold name is wider than the plain text label() measures): its box is the one the page draws.
function say(ctx, text, x, y, opts = {}) {
  const px = Math.max(opts.px ?? ctx.fontPx, ctx.fontPx)
  const m = ctx.measure(text, px, opts.maxW, opts.cls ?? "")
  const item = label(ctx, text, x, y, opts)
  const w = Math.ceil(Math.min(m.w, opts.maxW ?? m.w))
  const h = Math.ceil(m.h)
  if (w > item.w) {
    if (item.anchor === "middle") item.x = Math.round(x - w / 2)
    else if (item.anchor === "end") item.x = Math.round(x - w)
    item.w = w
  }
  if (h > item.h) item.h = h
  if (opts.maxW && h > ctx.lineH) item.wrap = true
  return item
}

// Does a name fit its place: no word wider than it and at most three lines?
function fits(ctx, text, maxW, cls) {
  if (maxW < 8) return false
  for (const w of String(text).split(/\s+/).filter(Boolean)) if (ctx.measure(w, ctx.fontPx, undefined, cls).w > maxW) return false
  return ctx.measure(text, ctx.fontPx, maxW, cls).h <= ctx.lineH * LINES_MAX + 2
}

const KEYS = "ABCDEFGHIJKL"
const tinted = (ctx, role) => !!role && roleInfo(ctx.palette, ctx.subject, role)?.carrier === "tint"

// The plan with names (keys false) or with keys. Returns what the drawing needs, or null when a name does not fit its place (only with keys false).
function plan(data, ctx, o, keys) {
  const { F, pad, cw, rooms, items, named } = o
  const roomMaxW = (r) => r.w * cw - 2 * pad
  const zoneW = cw - 2 * pad
  if (!keys) {
    for (const r of rooms) if (named(r.id) && !fits(ctx, r.label_it, roomMaxW(r), "dg-fp-room")) return null
    for (const it of items) if (named(it.id) && !fits(ctx, it.label_it, zoneW, "dg-fp-item")) return null
  }
  const keyOf = new Map([...rooms.map((r, i) => [r.id, KEYS[i]]), ...items.map((it, i) => [it.id, String(i + 1)])])
  const text = (x) => (keys ? keyOf.get(x.id) : x.label_it)
  // what every name measures
  const roomBand = new Map()
  for (const r of rooms) {
    if (!named(r.id)) continue
    const m = ctx.measure(text(r), F, roomMaxW(r), keys ? "dg-fp-key" : "dg-fp-room")
    roomBand.set(r.id, pad + Math.ceil(m.h))
  }
  // an object's content: its icon (or block) and, when named, its name under it
  const size = Math.max(16, Math.min(o.isz, zoneW))
  const content = new Map()
  for (const it of items) {
    const m = named(it.id) ? ctx.measure(text(it), F, zoneW, keys ? "dg-fp-key" : "dg-fp-item") : { w: 0, h: 0 }
    const w = Math.min(zoneW, Math.max(size, Math.ceil(m.w)))
    content.set(it.id, { w, h: size + (named(it.id) ? Math.round(pad / 2) + Math.ceil(m.h) : 0), label: named(it.id) ? Math.ceil(m.h) : 0 })
  }
  // the objects of each cell, first the one above (n, then w), then the one below
  const ORDER = { n: 0, w: 1, c: 2, e: 3, s: 4 }
  const cellItems = new Map()
  for (const it of items) {
    const room = rooms.find((r) => r.id === it.in)
    const cell = it.cell ?? [room.x, room.y]
    const k = cell.join(",")
    cellItems.set(k, [...(cellItems.get(k) ?? []), it])
  }
  for (const list of cellItems.values()) list.sort((a, b) => ORDER[a.edge ?? "c"] - ORDER[b.edge ?? "c"])
  const gap = Math.max(8, pad)
  const need = (cx, cy) => {
    const room = rooms.find((r) => cx >= r.x && cx < r.x + r.w && cy >= r.y && cy < r.y + r.h)
    const list = cellItems.get(`${cx},${cy}`) ?? []
    const top = room && cy === room.y ? roomBand.get(room.id) ?? 0 : 0
    const inner = list.length === 0 ? 0 : list.reduce((sum, it) => sum + content.get(it.id).h, 0) + (list.length - 1) * gap
    return top + (list.length ? 2 * pad + inner : 0)
  }
  const minRow = Math.round(o.cw * 0.9)
  const rowH = []
  for (let cy = 0; cy < o.rows; cy++) {
    let h = minRow
    for (let cx = 0; cx < o.cols; cx++) h = Math.max(h, need(cx, cy))
    rowH.push(h)
  }
  return { keys, keyOf, text, roomBand, content, cellItems, rowH, size, gap, zoneW, roomMaxW }
}

function build(data, ctx) {
  const eff = effectiveState(data, ctx.state)
  const select = ctx.mode === "select"
  const F = ctx.fontPx
  const W = ctx.width
  const rooms = data.rooms
  const items = data.items ?? []
  const given = new Set(select ? data.given ?? [] : [])
  const named = (id) => !select || given.has(id)
  const lit = new Set(select ? [] : eff.highlight ?? [])
  const pad = Math.max(6, Math.round(F * 0.35))
  const isz = Math.max(24, Math.round(F * 1.35))
  const wallM = 4
  const cw = Math.max(40, Math.min(Math.floor((W - 2 * wallM) / data.cols), Math.round(F * 7.5)))
  const gx = Math.floor((W - cw * data.cols) / 2)
  const o = { F, pad, isz, cw, rooms, items, named, W, cols: data.cols, rows: data.rows }
  const P = plan(data, ctx, o, false) ?? plan(data, ctx, o, true)
  const { rowH, keys } = P
  const Y = [wallM]
  for (const h of rowH) Y.push(Y[Y.length - 1] + h)
  const X = (c) => gx + c * cw
  const planH = Y[data.rows] + wallM
  const roomOf = new Map(rooms.map((r) => [r.id, r]))
  const roomPx = (r) => ({ x: X(r.x), y: Y[r.y], w: r.w * cw, h: Y[r.y + r.h] - Y[r.y] })
  // the rooms: a ground, a role's fill over it, a lit room's tint
  for (const r of rooms) {
    const b = roomPx(r)
    shape(ctx, "rect", { ...b, r: 0, cls: "dg-fp-room" })
    if (!select && r.role && !lit.has(r.id)) shape(ctx, "rect", { ...b, r: 0, cls: tinted(ctx, r.role) ? `dg-fp-fill-tint fl-${r.role}` : `dg-fp-fill mk-${r.role}` })
    if (lit.has(r.id)) shape(ctx, "rect", { ...b, r: 0, cls: "dg-fp-fill-tint fl-highlight" })
  }

  // the walls, one edge at a time (a wall between two rooms once), a door a gap with its swing
  const edges = new Map()
  for (const r of rooms) {
    for (const [cx, cy, side] of wall(rooms, r, null)) edges.set(edgeKey(cx, cy, side), { cx, cy, side })
    for (const other of rooms) if (other !== r) for (const [cx, cy, side] of wall(rooms, r, other)) edges.set(edgeKey(cx, cy, side), { cx, cy, side })
  }
  const doorAt = new Set()
  for (const d of data.doors ?? []) {
    const a = roomOf.get(d.between[0])
    const b = roomOf.get(d.between[1])
    const list = b ? wall(rooms, a, b) : wall(rooms, a, null, d.side)
    doorAt.add(edgeKey(...list[d.at ?? 0]))
  }
  const ends = (e) => {
    const { cx, cy, side } = e
    if (side === "n") return [X(cx), Y[cy], X(cx + 1), Y[cy]]
    if (side === "s") return [X(cx), Y[cy + 1], X(cx + 1), Y[cy + 1]]
    if (side === "w") return [X(cx), Y[cy], X(cx), Y[cy + 1]]
    return [X(cx + 1), Y[cy], X(cx + 1), Y[cy + 1]]
  }
  const wallLine = (x1, y1, x2, y2) => shape(ctx, "line", { x1, y1, x2, y2, cls: "dg-fp-wall" })
  for (const [k, e] of edges) {
    const [x1, y1, x2, y2] = ends(e)
    if (!doorAt.has(k)) {
      wallLine(x1, y1, x2, y2)
      continue
    }
    const horizontal = y1 === y2
    const len = horizontal ? x2 - x1 : y2 - y1
    // the gap: about one and a half lines of text, never more than half the wall
    const open = Math.max(16, Math.min(Math.round(F * 1.5), Math.round(len * 0.5)))
    const lead = Math.round((len - open) / 2)
    const u = horizontal ? [1, 0] : [0, 1]
    const g0 = [x1 + u[0] * lead, y1 + u[1] * lead]
    const g1 = [g0[0] + u[0] * open, g0[1] + u[1] * open]
    wallLine(x1, y1, g0[0], g0[1])
    wallLine(g1[0], g1[1], x2, y2)
    // the opening itself: a thin dashed line across the gap (a door, as a plan of a school book draws it); nothing swings into the room, so nothing covers an object
    shape(ctx, "line", { x1: g0[0], y1: g0[1], x2: g1[0], y2: g1[1], cls: "dg-fp-door" })
  }

  // a lit room: a thick outline on top of the walls
  for (const r of rooms) if (lit.has(r.id)) shape(ctx, "rect", { ...roomPx(r), x: roomPx(r).x + 3, y: roomPx(r).y + 3, w: roomPx(r).w - 6, h: roomPx(r).h - 6, r: 2, cls: "dg-fp-lit" })

  // the names of the rooms
  for (const r of rooms) {
    if (!named(r.id)) continue
    const b = roomPx(r)
    say(ctx, P.text(r), b.x + pad, b.y + pad, { anchor: "start", maxW: P.roomMaxW(r), cls: `${keys ? "dg-fp-key" : "dg-fp-room-name"}${lit.has(r.id) ? " dg-fp-lit-name" : ""}` })
  }

  // the objects of each cell, stacked inside the cell's zone
  const targets = []
  const boxes = new Map()
  for (const [k, list] of P.cellItems) {
    const [cx, cy] = k.split(",").map(Number)
    const room = rooms.find((r) => cx >= r.x && cx < r.x + r.w && cy >= r.y && cy < r.y + r.h)
    const top = Y[cy] + (cy === room.y ? P.roomBand.get(room.id) ?? 0 : 0) + pad
    const bottom = Y[cy + 1] - pad
    const left = X(cx) + pad
    const total = list.reduce((sum, it) => sum + P.content.get(it.id).h, 0) + (list.length - 1) * P.gap
    let y
    if (list.length > 1) y = top
    else {
      const edge = list[0].edge ?? "c"
      y = edge === "n" ? top : edge === "s" ? bottom - total : Math.round((top + bottom - total) / 2)
    }
    list.forEach((it, i) => {
      const c = P.content.get(it.id)
      const edge = it.edge ?? "c"
      const iy = list.length > 1 && i === list.length - 1 ? bottom - c.h : y
      const ix = edge === "w" ? left : edge === "e" ? left + P.zoneW - c.w : left + Math.round((P.zoneW - c.w) / 2)
      boxes.set(it.id, { x: ix, y: iy, w: c.w, h: c.h })
      if (list.length > 1 && i < list.length - 1) y = iy + c.h + P.gap
    })
  }
  for (const it of items) {
    const b = boxes.get(it.id)
    const cx = b.x + Math.round(b.w / 2)
    if (lit.has(it.id)) shape(ctx, "rect", { x: b.x - 4, y: b.y - 3, w: b.w + 8, h: b.h + 6, r: 8, cls: "dg-fp-lit-item" })
    if (it.icon) shape(ctx, "icon", { name: it.icon, x: cx - Math.round(P.size / 2), y: b.y, size: P.size, cls: "dg-fp-icon" })
    else shape(ctx, "rect", { x: cx - Math.round(P.size / 2) + 2, y: b.y + 2, w: P.size - 4, h: P.size - 4, r: 6, cls: "dg-fp-block" })
    if (named(it.id)) say(ctx, P.text(it), cx, b.y + P.size + Math.round(pad / 2), { anchor: "middle", maxW: P.zoneW, cls: `${keys ? "dg-fp-key" : "dg-fp-item"}${lit.has(it.id) ? " dg-fp-lit-name" : ""}` })
  }

  // the list of the names, when the figure uses keys
  let height = planH
  if (keys) {
    const entries = [...rooms, ...items].filter((x) => named(x.id)).map((x) => ({ key: P.keyOf.get(x.id), text: x.label_it }))
    if (entries.length) {
      const keyW = Math.max(...entries.map((e) => Math.ceil(ctx.measure(e.key, F, undefined, "dg-fp-key").w))) + pad
      const natural = Math.max(...entries.map((e) => keyW + Math.ceil(ctx.measure(e.text, F).w)))
      const columns = 2 * (natural + 2 * pad) <= W - 2 * wallM ? 2 : 1
      const colW = Math.floor((W - 2 * wallM) / columns)
      let y = planH + pad
      for (let i = 0; i < entries.length; i += columns) {
        let rowBottom = y
        for (let c = 0; c < columns && i + c < entries.length; c++) {
          const e = entries[i + c]
          const x = wallM + c * colW
          say(ctx, e.key, x, y, { anchor: "start", cls: "dg-fp-key" })
          const t = say(ctx, e.text, x + keyW, y, { anchor: "start", maxW: colW - keyW - pad, cls: "dg-fp-legend" })
          rowBottom = Math.max(rowBottom, y + Math.max(t.h, ctx.lineH))
        }
        y = rowBottom + Math.round(pad / 2)
      }
      height = y + pad
    }
  }

  // the tap zones of a select check: the asked set's candidates, in reading order
  if (select) {
    const ids = targetIds(data, ctx.set)
    ids.forEach((id, i) => {
      const t = `t${i + 1}`
      const r = roomOf.get(id)
      let bbox
      if (r) {
        const b = roomPx(r)
        bbox = { x: b.x + 3, y: b.y + 3, w: b.w - 6, h: b.h - 6 }
      } else {
        const b = boxes.get(id)
        const w = Math.max(28, b.w + 4)
        const h = Math.max(28, b.h + 4)
        bbox = { x: Math.max(0, Math.round(b.x + b.w / 2 - w / 2)), y: Math.round(b.y + b.h / 2 - h / 2), w, h }
      }
      shape(ctx, "rect", { ...bbox, r: 6, cls: "dg-fp-zone", target: t })
      targets.push({ target: t, bbox })
    })
  }
  const out = finish(ctx, height, { states: stateCount(data), state: ctx.state })
  if (out.error) return out
  if (select) out.targets = targets
  else if (lit.size) out.live = `In evidenza: ${listIt([...rooms, ...items].filter((x) => lit.has(x.id)).map((x) => x.label_it))}.`
  return out
}

export const layout = (data, opts) => run(data, opts, { schema, semantic, build })

// ---- description, targets, printed ------------------------------------------------------------------------------------------------------------------

// "in alto a sinistra", "al centro", "a destra": where a room's centre is on the plan
function placeOf(room, cols, rows) {
  const fx = (room.x + room.w / 2) / cols
  const fy = (room.y + room.h / 2) / rows
  const h = fx < 0.34 ? "a sinistra" : fx > 0.66 ? "a destra" : ""
  const v = fy < 0.34 ? "in alto" : fy > 0.66 ? "in basso" : ""
  if (!h && !v) return "al centro"
  return [v, h].filter(Boolean).join(" ")
}

const roomsInOrder = (data) => [...data.rooms].sort((a, b) => a.y - b.y || a.x - b.x)
const itemsIn = (data, room) => {
  const rank = (it) => slotOf(it, room)
  return (data.items ?? []).filter((it) => it.in === room.id).sort((a, b) => bySlot(rank(a), rank(b)))
}

function describeState(data, i, ctx) {
  const eff = effectiveState(data, i)
  const rooms = roomsInOrder(data)
  const total = (data.items ?? []).length
  if (ctx?.mode === "select") {
    const given = new Set(data.given ?? [])
    const asked = ctx.set === "items" ? "un oggetto" : "una stanza"
    const out = [`Una pianta di ${rooms.length} stanze${total ? ` con ${total} oggetti` : ""}, senza i nomi: tocca ${asked}.`]
    const names = [...data.rooms, ...(data.items ?? [])].filter((x) => given.has(x.id)).map((x) => x.label_it)
    if (names.length) out.push(`Hanno il nome: ${listIt(names)}.`)
    rooms.forEach((r, k) => out.push(`${given.has(r.id) ? r.label_it : `Stanza ${k + 1}`}: ${placeOf(r, data.cols, data.rows)}${itemsIn(data, r).length ? `, con ${itemsIn(data, r).length} ${itemsIn(data, r).length === 1 ? "oggetto" : "oggetti"}` : ""}.`))
    return out.join(" ")
  }
  const out = [`Pianta di ${rooms.length} ${rooms.length === 1 ? "stanza" : "stanze"}.`]
  for (const r of rooms) {
    const inside = itemsIn(data, r).map((it) => it.label_it)
    out.push(`${r.label_it}, ${placeOf(r, data.cols, data.rows)}${inside.length ? `, con ${listIt(inside)}` : ""}.`)
  }
  const label = (id) => (id === OUTSIDE ? "l'esterno" : data.rooms.find((r) => r.id === id).label_it)
  const doors = (data.doors ?? []).map((d) => `${label(d.between[0])} e ${label(d.between[1])}`)
  if (doors.length) out.push(`Porte: ${doors.join("; ")}.`)
  const lit = [...data.rooms, ...(data.items ?? [])].filter((x) => (eff.highlight ?? []).includes(x.id)).map((x) => x.label_it)
  if (lit.length) out.push(`In evidenza: ${listIt(lit)}.`)
  return out.join(" ")
}

export function describe(data, ctx) {
  if (ctx?.mode === "select") return describeState(data, 0, ctx) // a select check's figure has no states: one neutral description
  const single = ctx?.state
  const count = stateCount(data)
  const one = (i) => `${count > 1 ? `Passo ${i + 1}. ${data.states[i]?.op_it ? `${data.states[i].op_it}. ` : ""}` : ""}${describeState(data, i, ctx)}`
  if (single !== undefined || count === 1) return one(Math.min(single ?? 0, count - 1))
  return Array.from({ length: count }, (_, i) => one(i)).join(" ")
}

// targets(data, set) -> [{ key, bbox, neutral_it }]
export function targets(data, set, opts = {}) {
  const ids = targetIds(data, set)
  if (ids.length === 0) return []
  // the page's figure is the served one (icons of any subject): the icon check is not this call's business
  const scene = layout(data, { width: 360, fontPx: 20, subject: "english", icons: { has: () => true }, ...opts, mode: "select", set, state: 0 })
  if (scene.error) return []
  const what = set === "items" ? "Oggetto" : "Stanza"
  return scene.targets.map((t, i) => ({ key: ids[i], bbox: t.bbox, neutral_it: `${what} ${i + 1} di ${ids.length}` }))
}

// Every string the state prints (L4); Ruby's printed() returns the same set.
export function printed(data, state = 0) {
  const out = new Set([...data.rooms, ...(data.items ?? [])].map((x) => x.label_it))
  const op = data.states?.[state]?.op_it
  if (op) out.add(op)
  return [...out]
}
