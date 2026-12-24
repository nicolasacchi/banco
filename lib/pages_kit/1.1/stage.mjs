// banco-page kit 1.1: the stage of a game (D-429): the camera, a studio light that suits small toys in both themes, one soft shadow, movements, choosing by
// finger, mouse and keyboard, labels in HTML over the scene. It draws only when something changes. Signatures: briefs/page.md, "Games".
import {
  Box3, DirectionalLight, Group, Matrix4, Mesh, NeutralToneMapping, PerspectiveCamera, PlaneGeometry, Plane, PMREMGenerator, Raycaster, Scene, ShadowMaterial, Vector2, Vector3, VSMShadowMap, WebGLRenderer
} from "three"
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js"
import { banco } from "banco"
import { button, el, icon, put } from "./dom.mjs"
import { free, place, repaint } from "./shapes.mjs"

export { ball, box, colour, cone, many, mesh, model, paint, place, ring, rod, slab, tube, turned, wedge } from "./shapes.mjs"

const FOV = 26
const FINGER = 44 // the least size of what a finger or a ring must find, in CSS pixels
const EASE = {
  linear: (k) => k,
  smooth: (k) => k * k * (3 - 2 * k),
  settle: (k) => 1 + 2.1 * (k - 1) ** 3 + 1.1 * (k - 1) ** 2, // a little too far, then back
  drop: (k) => (k < 0.7 ? (k / 0.7) ** 2 : 1 - 0.09 * Math.sin(((k - 0.7) / 0.3) * Math.PI)) // falls, and one small bounce
}

export function createStage(host, { label, view, turn = 0, antialias = true, shadow = true }) {
  const canvas = el("canvas", { role: "img", "aria-label": label })
  const labelBox = el("div", { class: "g-labels", "aria-hidden": "true" })
  const ringBox = el("div", { class: "g-point", hidden: true })
  const targetBox = el("div", { class: "g-targets", role: "group", "aria-label": "Cose da scegliere nella scena" })
  const keys = el("p", { class: "g-keys", "aria-hidden": "true" }, "Tab o frecce: cambia. Invio: scegli.")
  const stopped = el("p", { class: "g-stopped", role: "status", hidden: true }, "La scena si è fermata. Un momento.")
  host.append(canvas, labelBox, ringBox, targetBox, keys, stopped)

  const dense = Math.min(2, window.devicePixelRatio || 1)
  const renderer = new WebGLRenderer({ canvas, antialias: antialias && dense < 2, alpha: true })
  renderer.toneMapping = NeutralToneMapping
  renderer.shadowMap.enabled = shadow
  renderer.shadowMap.type = VSMShadowMap
  renderer.shadowMap.autoUpdate = false
  const scene = new Scene()
  const camera = new PerspectiveCamera(FOV, 1, 0.5, 200)
  const lamp = new DirectionalLight("#fff3df", 1)
  lamp.castShadow = true
  lamp.shadow.mapSize.setScalar(512)
  lamp.shadow.radius = 7
  lamp.shadow.blurSamples = 14
  lamp.shadow.bias = -0.0004
  const table = new Mesh(new PlaneGeometry(1, 1).rotateX(-Math.PI / 2), new ShadowMaterial())
  table.receiveShadow = true
  table.visible = shadow
  table.position.y = -0.003
  scene.add(lamp, lamp.target, table)

  const still = () => document.documentElement.getAttribute("data-reduced-motion") === "true"
  const wake = () => { renderer.shadowMap.needsUpdate = true; loop.wake() }

  // ---- light: a room with soft panels for the reflections, one lamp for the shadow ---------------------------------------------------------
  let room = null
  function light() {
    room?.dispose()
    const maker = new PMREMGenerator(renderer)
    const walls = new RoomEnvironment()
    room = maker.fromScene(walls, 0.04)
    walls.dispose()
    maker.dispose()
    scene.environment = room.texture
  }
  function theme() {
    const dark = document.documentElement.getAttribute("data-theme") === "dark"
    scene.environmentIntensity = dark ? 0.34 : 0.4
    lamp.intensity = dark ? 2 : 2.3
    table.material.opacity = dark ? 0.55 : 0.26
    repaint(scene)
    wake()
  }

  // ---- the camera: what must be in sight always is, whatever the shape of the window -------------------------------------------------------
  const look = { size: [6, 4], at: [0, 0.8, 0], pitch: 0.42, yaw: 0, ...view }
  let turned = 0
  let [width, height] = [1, 1]
  const eye = new Vector3()
  function aim() {
    const t = Math.tan((FOV * Math.PI) / 360)
    const far = Math.max(look.size[0] / 2 / (t * camera.aspect), look.size[1] / 2 / t) + look.size[0] * 0.12
    const yaw = look.yaw + turned
    camera.position.set(Math.sin(yaw) * Math.cos(look.pitch), Math.sin(look.pitch), Math.cos(yaw) * Math.cos(look.pitch)).multiplyScalar(far).add(eye.set(...look.at))
    camera.lookAt(eye)
    camera.updateMatrixWorld()
  }
  function frameLight() {
    const reach = Math.max(...look.size) * 0.85
    lamp.target.position.set(...look.at)
    lamp.position.set(-0.45, 1, 0.55).normalize().multiplyScalar(reach * 3).add(lamp.target.position)
    Object.assign(lamp.shadow.camera, { left: -reach, right: reach, top: reach, bottom: -reach, near: reach, far: reach * 5 })
    lamp.shadow.camera.updateProjectionMatrix()
    lamp.shadow.normalBias = reach * 0.004
    table.scale.setScalar(reach * 8)
  }

  // ---- pixels: fewer while things move on a device that cannot keep up; the picture at rest is always the full one --------------------------
  let sharp = true
  let slow = false
  let timed = { n: 0, ms: 0 }
  function sharpen(on) {
    if (on === sharp) return
    sharp = on
    renderer.setPixelRatio(on ? dense : dense * 0.6)
  }
  function measure() {
    const box = host.getBoundingClientRect()
    const [w, h] = [Math.round(box.width), Math.round(box.height)]
    if (!w || !h || (w === width && h === height)) return
    ;[width, height] = [w, h]
    sharp = true
    renderer.setPixelRatio(dense)
    renderer.setSize(w, h, false)
    camera.aspect = w / h
    camera.updateProjectionMatrix()
    aim()
    wake()
  }

  // ---- movements: each one is step(t, dt) -> still moving ------------------------------------------------------------------------------------
  const moves = new Set()
  let inScene = true // what is made while the game builds its scene stays; what is made later goes with the turn
  let last = 0
  let most = { calls: 0, triangles: 0 } // of one frame since the last rest: the shadow is drawn only when something moved
  let lost = false // no picture can be drawn: the context is gone, or the stage was disposed
  const loop = banco.loop((t) => {
    if (lost) return false
    const dt = last ? Math.min(50, t - last) : 16
    let moving = false
    if (moves.size) renderer.shadowMap.needsUpdate = true // also in the last frame of a movement
    for (const m of [...moves]) {
      if (m.step(t, dt / 1000)) moving = true
      else if (!m.kept) moves.delete(m)
    }
    if (moving && last && !slow) { timed.n += 1; timed.ms += t - last; if (timed.n === 12) { slow = timed.ms / 12 > 24; timed = { n: 0, ms: 0 } } }
    last = moving ? t : 0
    sharpen(!(slow && moving && !still()))
    renderer.render(scene, camera)
    overlay()
    const { calls, triangles } = renderer.info.render
    most = { calls: Math.max(most.calls, calls), triangles: Math.max(most.triangles, triangles) }
    if (!moving) { Object.assign(canvas.dataset, most); most = { calls: 0, triangles: 0 } }
    return moving
  })

  function tween(ms, fn, ease = "smooth", delay = 0) {
    if (still()) { fn(1); wake(); return Promise.resolve() }
    return new Promise((resolve) => {
      let from = null
      moves.add({
        inScene, end: () => fn(1),
        step(t) {
          from ??= t + delay
          if (t < from) return true
          const k = Math.min(1, (t - from) / ms)
          fn(k === 1 ? 1 : EASE[ease](k))
          if (k === 1) resolve()
          return k < 1
        }
      })
      wake()
    })
  }
  const running = new WeakMap()
  function move(object, to, { ms = 450, hop = 0, delay = 0, ease = "settle" } = {}) {
    const [p, r] = [object.position, object.rotation]
    const from = { x: p.x, y: p.y, z: p.z, rx: r.x, ry: r.y, rz: r.z, s: object.scale.x }
    const mine = {}
    running.set(object, mine) // a new movement of the same object takes the place of the old one
    return tween(ms, (k) => {
      if (running.get(object) !== mine) return
      const now = {}
      for (const [key, end] of Object.entries(to)) now[key] = from[key] + (end - from[key]) * k
      if (hop) now.y = (now.y ?? from.y) + hop * 4 * k * (1 - Math.min(1, k))
      place(object, now)
    }, ease, delay)
  }
  function spring(start, apply, { stiffness = 60, damping = 7 } = {}) {
    let [value, speed, goal] = [start, 0, start]
    const set = (v) => { [value, speed, goal] = [v, 0, v]; apply(v); wake() }
    const m = {
      inScene, end: () => set(goal),
      step(_t, dt) {
        for (let i = 0; i < 4; i++) { speed += ((goal - value) * stiffness - speed * damping) * (dt / 4); value += speed * (dt / 4) }
        const rest = Math.abs(goal - value) < 0.0005 && Math.abs(speed) < 0.002
        if (rest) value = goal
        apply(value)
        return !rest
      }
    }
    apply(start)
    return { get value() { return value }, set, to(v) { if (still()) return set(v); goal = v; moves.add(m); wake() } }
  }
  function each(fn) {
    const m = { inScene, kept: true, step: (t, dt) => fn(t, dt) && !still() }
    moves.add(m)
    wake()
    return () => moves.delete(m)
  }

  // ---- where a thing is on the screen: { x, y, w, h } in CSS pixels, or null behind the camera ------------------------------------------------
  const [room3, corner, instance] = [new Box3(), new Vector3(), new Matrix4()]
  function rectOf(thing, i) {
    if (thing.object) [thing, i] = [thing.object, thing.instance]
    if (Array.isArray(thing)) room3.min.set(...thing) && room3.max.set(...thing)
    else if (i !== undefined) {
      thing.updateWorldMatrix(true, false)
      thing.getMatrixAt(i, instance)
      if (!thing.geometry.boundingBox) thing.geometry.computeBoundingBox()
      room3.copy(thing.geometry.boundingBox).applyMatrix4(instance.premultiply(thing.matrixWorld))
    } else room3.setFromObject(thing)
    let [x0, y0, x1, y1] = [Infinity, Infinity, -Infinity, -Infinity]
    for (let k = 0; k < 8; k++) {
      corner.set(k & 1 ? room3.max.x : room3.min.x, k & 2 ? room3.max.y : room3.min.y, k & 4 ? room3.max.z : room3.min.z).project(camera)
      if (corner.z > 1) return null
      const [x, y] = [(corner.x * 0.5 + 0.5) * width, (0.5 - corner.y * 0.5) * height]
      ;[x0, y0, x1, y1] = [Math.min(x0, x), Math.min(y0, y), Math.max(x1, x), Math.max(y1, y)]
    }
    return Number.isFinite(x0) ? { x: x0, y: y0, w: x1 - x0, h: y1 - y0 } : null
  }

  // ---- things to choose ------------------------------------------------------------------------------------------------------------------------
  let targets = [] // { object, name, pick, drag, instance, node, rect }
  let active = 0
  const nodes = [] // the buttons are used again, so the focus stays where it is when a game gives the list again
  const choose = (i) => { quietPoint(); targets[i]?.pick?.(targets[i]) }
  function setTargets(list) {
    targets = list.map((t, i) => {
      nodes[i] ??= el("button", { type: "button", class: "g-target", onclick: () => choose(i), onfocus: () => { active = i } })
      nodes[i].setAttribute("aria-label", t.name)
      delete nodes[i].dataset.hover
      return { ...t, node: nodes[i], rect: rectOf(t.object, t.instance) } // at once: an arrow may come before the next frame
    })
    const shown = nodes.slice(0, targets.length)
    if (targetBox.children.length !== shown.length) put(targetBox, shown)
    if (active >= targets.length) active = 0
    keys.classList.toggle("many", targets.length > 1)
    canvas.style.cursor = ""
    wake()
  }
  // Tab goes through every target in the order of the list, so none is out of reach; the arrows are the short way to the nearest one on that side.
  const ARROWS = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }
  targetBox.addEventListener("keydown", (e) => {
    const way = ARROWS[e.key]
    if (!way || !targets[active]?.rect) return
    e.preventDefault()
    const middle = (r) => [r.x + r.w / 2, r.y + r.h / 2]
    const [x, y] = middle(targets[active].rect)
    let [best, least] = [-1, Infinity]
    targets.forEach((t, i) => {
      if (i === active || !t.rect) return
      const [tx, ty] = middle(t.rect)
      const along = (tx - x) * way[0] + (ty - y) * way[1]
      const aside = Math.abs((tx - x) * way[1]) + Math.abs((ty - y) * way[0])
      if (along > 1 && along + aside * 2 < least) [best, least] = [i, along + aside * 2]
    })
    // nothing that way: the next one in the list
    if (best < 0) best = (active + (way[0] + way[1] > 0 ? 1 : -1) + targets.length) % targets.length
    nodes[best].focus({ preventScroll: true })
  })

  const ray = new Raycaster()
  const pointer = new Vector2()
  const cast = (x, y) => ray.setFromCamera(pointer.set((x / width) * 2 - 1, 1 - (y / height) * 2), camera)
  // The object under the finger; failing that the nearest one that is closer than a finger is wide.
  function targetAt(x, y) {
    if (!targets.length) return -1
    cast(x, y)
    for (const hit of ray.intersectObjects([...new Set(targets.map((t) => t.object))], true)) {
      const i = targets.findIndex((t) => { let o = hit.object; while (o && o !== t.object) o = o.parent; return o && (t.instance === undefined || t.instance === hit.instanceId) })
      if (i >= 0) return i
    }
    let [best, least] = [-1, FINGER / 2]
    targets.forEach(({ rect: r }, i) => {
      if (!r) return
      const far = Math.hypot(x - r.x - r.w / 2, y - r.y - r.h / 2) - Math.min(r.w, r.h) / 2
      if (far < least) [best, least] = [i, far]
    })
    return best
  }

  // A tap chooses, a sideways drag turns the view (or moves a target with `drag`); a vertical swipe is the page's own (page.css), except on a target
  // that can be dragged.
  let grip = null
  const flat = new Plane(new Vector3(0, 1, 0))
  const at = (e) => { const b = canvas.getBoundingClientRect(); return [e.clientX - b.left, e.clientY - b.top] }
  // Where the finger is on the plane of the table; over the horizon there is no such place, and the last one stays.
  const onTable = (x, y) => { cast(x, y); grip.point = ray.ray.intersectPlane(flat, new Vector3()) ?? grip.point; return grip.point }
  canvas.addEventListener("touchstart", (e) => { if (e.touches.length === 1 && targets[targetAt(...at(e.touches[0]))]?.drag) e.preventDefault() }, { passive: false })
  canvas.addEventListener("pointerdown", (e) => {
    if (e.button > 0 || grip) return
    const [x, y] = at(e)
    const t = targets[targetAt(x, y)]
    grip = { id: e.pointerId, x, y, last: x, moved: false, drag: t?.drag }
    if (t?.drag) {
      grip.point = t.object.getWorldPosition(new Vector3())
      flat.constant = -grip.point.y
    }
    canvas.setPointerCapture(e.pointerId)
  })
  canvas.addEventListener("pointermove", (e) => {
    const [x, y] = at(e)
    if (!grip) {
      if (e.pointerType === "touch") return
      const over = targetAt(x, y)
      targets.forEach((t, i) => t.node.toggleAttribute("data-hover", i === over))
      canvas.style.cursor = over >= 0 ? "pointer" : turn ? "grab" : ""
      return
    }
    if (e.pointerId !== grip.id) return
    if (!grip.moved) {
      if (Math.hypot(x - grip.x, y - grip.y) < 8) return
      grip.moved = true
      if (grip.drag) grip.drag(onTable(grip.x, grip.y), "start")
    }
    if (grip.drag) { grip.drag(onTable(x, y), "move"); wake() }
    else if (turn) turnBy((grip.last - x) * 0.008)
    grip.last = x
  })
  const release = (e, cancelled) => {
    if (e.pointerId !== grip?.id) return
    const { x, y, moved, drag } = grip
    const end = moved && drag ? onTable(...at(e)) : null
    grip = null
    if (end) { drag(end, "end"); wake() }
    if (!moved && !cancelled) { const i = targetAt(x, y); if (i >= 0) choose(i) }
  }
  canvas.addEventListener("pointerup", (e) => release(e, false))
  canvas.addEventListener("pointercancel", (e) => release(e, true))
  canvas.addEventListener("pointerleave", () => targets.forEach((t) => t.node.removeAttribute("data-hover")))

  function turnBy(angle) {
    turned = turn >= Math.PI ? turned + angle : Math.max(-turn, Math.min(turn, turned + angle))
    aim()
    loop.wake()
  }
  if (turn) {
    const step = (sign) => { const [from, by] = [turned, sign * Math.min(turn / 2, 0.6)]; let done = 0; tween(350, (k) => { turnBy(by * k - done); done = by * k }); return from }
    host.append(el("div", { class: "g-turns" }, button(icon("left"), () => step(-1), "g-round", { "aria-label": "Gira la scena a sinistra" }), button(icon("right"), () => step(1), "g-round", { "aria-label": "Gira la scena a destra" })))
  }

  // ---- labels, the bubble and the ring: HTML that follows things and never covers another label ----------------------------------------------
  const labels = new Set() // { node, thing, below, instance, w, h, text }
  let bubble = null
  let pointed = null
  function label3(thing, text, { below = false, kind = "", instance: i } = {}) {
    const l = { node: el("span", { class: `g-label ${kind}`.trim() }), thing, below, i, w: 0, inScene }
    labelBox.append(l.node)
    const handle = {
      label: l,
      set(value) { put(l.node, value); l.w = 0; wake() },
      remove() { l.node.remove(); labels.delete(l) }
    }
    l.remove = handle.remove
    labels.add(l)
    handle.set(text)
    return handle
  }
  function note(thing, text) {
    bubble?.remove()
    bubble = thing ? label3(thing, text, { kind: "g-note" }) : null
    wake()
  }
  function point(thing) { pointed = thing; ringBox.hidden = !thing; wake() }
  function quietPoint() { if (pointed) point(null) }

  const css = (node, name, value) => { if (node.style[name] !== value) node.style[name] = value }
  function around(node, r) { // a box of at least a finger around r, inside the scene
    const [w, h] = [Math.max(FINGER, r.w + 10), Math.max(FINGER, r.h + 10)]
    const x = Math.max(4, Math.min(width - w - 4, r.x + r.w / 2 - w / 2))
    const y = Math.max(4, Math.min(height - h - 4, r.y + r.h / 2 - h / 2))
    css(node, "transform", `translate(${Math.round(x)}px, ${Math.round(y)}px)`)
    css(node, "width", `${Math.round(Math.min(w, width - 8))}px`)
    css(node, "height", `${Math.round(Math.min(h, height - 8))}px`)
  }
  const SHIFTS = [[0, 0], [0, 1], [0.5, 0], [-0.5, 0], [0.5, 1], [-0.5, 1], [1, 0], [-1, 0], [0, 2], [1, 1], [-1, 1]]
  function overlay() {
    for (const t of targets) { t.rect = rectOf(t.object, t.instance); if (t.rect) around(t.node, t.rect) }
    if (pointed) { const r = rectOf(pointed); if (r) around(ringBox, r) }
    const placed = []
    const free = (x, y, l) => placed.every((b) => x > b.x + b.w + 3 || b.x > x + l.w + 3 || y > b.y + b.h + 3 || b.y > y + l.h + 3)
    for (const l of [...labels].sort((a, b) => (b === bubble?.label) - (a === bubble?.label))) {
      const r = rectOf(l.thing, l.i)
      const out = !r || r.x > width || r.y > height || r.x + r.w < 0 || r.y + r.h < 0
      css(l.node, "visibility", out ? "hidden" : "visible")
      if (out) continue
      if (!l.w) { l.w = l.node.offsetWidth; l.h = l.node.offsetHeight }
      const inside = (x, y) => [Math.max(4, Math.min(width - l.w - 4, x)), Math.max(4, Math.min(height - l.h - 4, y))]
      const base = l.below ? r.y + r.h + 6 : r.y - l.h - 8
      const spots = SHIFTS.map(([dx, dy]) => inside(r.x + r.w / 2 - l.w / 2 + dx * (l.w + 6), base + dy * (l.h + 4) * (l.below ? 1 : -1)))
      const [x, y] = spots.find(([sx, sy]) => free(sx, sy, l)) ?? spots[0]
      placed.push({ x, y, w: l.w, h: l.h })
      css(l.node, "transform", `translate(${Math.round(x)}px, ${Math.round(y)}px)`)
      if (l === bubble?.label) l.node.style.setProperty("--tail", `${Math.round(Math.max(20, Math.min(l.w - 20, r.x + r.w / 2 - x)))}px`)
    }
  }

  // ---- what a game puts in ------------------------------------------------------------------------------------------------------------------------
  function remove(object) {
    free(object)
    object.removeFromParent()
    wake()
  }
  let set = null
  function fresh() {
    for (const m of [...moves]) if (!m.inScene) { m.end?.(); moves.delete(m) }
    for (const l of [...labels]) if (!l.inScene) l.remove()
    bubble = null
    point(null)
    setTargets([])
    if (set) remove(set)
    inScene = false
    set = new Group()
    scene.add(set)
    return set
  }

  // ---- the graphics card can take the picture away; three draws it again, but the light must be made again ------------------------------------
  canvas.addEventListener("webglcontextlost", (e) => { e.preventDefault(); lost = true; room = null; stopped.hidden = false })
  canvas.addEventListener("webglcontextrestored", () => { lost = false; stopped.hidden = true; light(); wake() })

  const sizes = new ResizeObserver(measure)
  sizes.observe(host)
  banco.onPrefs(() => { for (const l of labels) l.w = 0; theme() })
  document.fonts?.ready.then(() => { for (const l of labels) l.w = 0; wake() })
  light()
  frameLight()
  measure()
  theme()

  return {
    scene, camera, renderer, canvas, wake, fresh, remove, tween, move, spring, each, note, point, targets: setTargets, label: label3,
    add(object) { scene.add(object); wake(); return object },
    wait: (ms) => tween(ms, () => {}),
    describe: (text) => canvas.setAttribute("aria-label", text),
    first: () => (targets.length ? nodes[active] : null),
    look(to, ms = 700) {
      const from = structuredClone(look)
      const end = { ...from, ...to }
      const mix = (a, b, k) => (Array.isArray(a) ? a.map((v, i) => v + (b[i] - v) * k) : a + (b - a) * k)
      return tween(ms, (k) => { for (const key of Object.keys(from)) look[key] = mix(from[key], end[key], k); aim(); frameLight() })
    },
    dispose() { lost = true; loop.stop(); sizes.disconnect(); free(scene); room?.dispose(); renderer.dispose() }
  }
}
