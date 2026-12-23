// banco-page kit 1.1: the shapes and the colours of a miniature world. Everything has rounded edges and stands on y = 0 (ball, ring and tube are centred).
import {
  CatmullRomCurve3, Color, ExtrudeGeometry, InstancedMesh, LatheGeometry, Matrix4, Mesh, MeshStandardMaterial, Object3D, Shape, SphereGeometry, TorusGeometry, TubeGeometry,
  Vector2, Vector3, BufferAttribute
} from "three"
import { RoundedBoxGeometry } from "three/addons/geometries/RoundedBoxGeometry.js"
import { mergeGeometries, toCreasedNormals } from "three/addons/utils/BufferGeometryUtils.js"

const SMOOTH = 0.7 // edges flatter than this angle are shaded as one curve

// ---- geometries ---------------------------------------------------------------------------------------------------------------------------
export const box = (w, h, d, r = Math.min(w, h, d) * 0.14) => new RoundedBoxGeometry(w, h, d, 2, r).translate(0, h / 2, 0)
export const ball = (r) => new SphereGeometry(r, 32, 20)
export const ring = (R, r) => new TorusGeometry(R, r, 12, 48).rotateX(Math.PI / 2)
export const turned = (profile, segments = 40) => new LatheGeometry(profile.map(([r, y]) => new Vector2(r, y)), segments)

const arc = (x, y, r, from, to) => Array.from({ length: 5 }, (_, i) => { const a = from + ((to - from) * i) / 4; return [Math.max(0, x + Math.cos(a) * r), y + Math.sin(a) * r] })
export function rod(r, h, { top = r, r: edge = Math.min(r, top, h) * 0.16 } = {}) {
  return turned([[0, 0], ...arc(r - edge, edge, edge, -Math.PI / 2, 0), ...arc(top - edge, h - edge, edge, 0, Math.PI / 2), [0, h]])
}
export function cone(r, h) {
  const edge = Math.min(r, h) * 0.12
  return turned([[0, 0], ...arc(r - edge, edge, edge, -Math.PI / 2, 0.4), ...arc(0, h - edge, edge, 0.4, Math.PI / 2)])
}
function extruded(shape, h, bevel) {
  const g = new ExtrudeGeometry(shape, { depth: h - bevel * 2, bevelSize: bevel, bevelThickness: bevel, bevelOffset: -bevel, bevelSegments: 2, curveSegments: 20 })
  return toCreasedNormals(g.rotateX(-Math.PI / 2).translate(0, bevel, 0), SMOOTH)
}
// The angles go round as seen from above, 0 to the right.
export function wedge(r, h, from, to) {
  const shape = new Shape().moveTo(0, 0).absarc(0, 0, r, from, to).lineTo(0, 0)
  return extruded(shape, h, Math.min(h, r) * 0.1)
}
export function slab(points, h, bevel = h * 0.18) {
  const shape = new Shape(points.map(([x, z]) => new Vector2(x, -z)))
  return extruded(shape, h, bevel)
}
export function tube(points, r) {
  const at = points.map((p) => new Vector3(...p))
  const end = (p) => new SphereGeometry(r, 12, 8).translate(p.x, p.y, p.z)
  return mergeGeometries([new TubeGeometry(new CatmullRomCurve3(at), at.length * 8, r, 10), end(at[0]), end(at[at.length - 1])])
}

// ---- colours: a toy colour (page.css, one value for each theme), "math.left" (a role of the lesson), "--name" or "#rrggbb" ----------------
let css = null
const seen = new Map()
export function colour(name) {
  if (!seen.has(name)) {
    css ??= window.getComputedStyle(document.documentElement)
    const key = name.startsWith("--") ? name : name.includes(".") ? `--r-${name.replace(".", "-")}-mark` : `--toy-${name}`
    const value = name.startsWith("#") ? name : css.getPropertyValue(key).trim()
    if (!value) throw new Error(`no colour ${name}`)
    seen.set(name, new Color(value))
  }
  return seen.get(name)
}

// One material for each colour and finish, shared by every object: a change of theme repaints it once.
const materials = new Map()
function material(name, { gloss = 0, glass = false, glow = 0 } = {}, parts = false) {
  const key = [name, gloss, glass, glow, parts].join()
  if (!materials.has(key)) {
    const m = new MeshStandardMaterial({ roughness: 0.82 - gloss * 0.6, vertexColors: parts })
    if (glass) Object.assign(m, { transparent: true, opacity: 0.36, roughness: 0.06, depthWrite: false })
    m.userData.paint = () => {
      m.color.copy(parts ? WHITE : colour(name))
      if (glow) m.emissive.copy(m.color).multiplyScalar(glow)
    }
    m.userData.paint()
    materials.set(key, m)
  }
  return materials.get(key)
}
const WHITE = new Color(1, 1, 1)
const isShared = (m) => [...materials.values()].includes(m)

// Gives back the memory of an object and of what is in it; the shared materials stay.
export function free(object) {
  object.traverse((o) => {
    o.geometry?.dispose()
    if (o.isInstancedMesh) o.dispose()
    for (const m of [o.material ?? []].flat()) if (!isShared(m)) m.dispose()
  })
}

// After a change of theme: the materials, then the objects that carry their own colours.
export function repaint(scene) {
  css = null
  seen.clear()
  for (const m of materials.values()) m.userData.paint()
  scene.traverse((o) => o.userData.paint?.())
}

// ---- objects --------------------------------------------------------------------------------------------------------------------------------
// { x, y, z, rx, ry, rz, s } on an object; what is not given stays as it is.
export function place(object, { x, y, z, rx, ry, rz, s } = {}) {
  const [p, r] = [object.position, object.rotation]
  p.set(x ?? p.x, y ?? p.y, z ?? p.z)
  r.set(rx ?? r.x, ry ?? r.y, rz ?? r.z)
  if (s !== undefined) object.scale.setScalar(s)
  return object
}
function finish(object, options) {
  object.castShadow = options.shadow !== false && !options.glass && !options.glow
  object.receiveShadow = !options.glow
  return place(object, options)
}

export function mesh(geometry, name, options = {}) {
  const object = finish(new Mesh(geometry, material(name, options)), options)
  object.userData.finish = options
  return object
}
export function paint(object, name) {
  object.material = material(name, object.userData.finish)
  return object
}

// [[geometry, colour, { x, y, ... }], ...] as one object and one draw call.
const holder = new Object3D()
const matrixOf = (at) => { holder.position.set(0, 0, 0); holder.rotation.set(0, 0, 0); holder.scale.setScalar(1); place(holder, at).updateMatrix(); return holder.matrix }
export function model(parts, options = {}) {
  const pieces = parts.map(([geometry, , at]) => {
    const g = geometry.index ? geometry.toNonIndexed() : geometry.clone()
    g.deleteAttribute("uv")
    return g.applyMatrix4(matrixOf(at))
  })
  const merged = mergeGeometries(pieces)
  const tint = new BufferAttribute(new Float32Array(merged.attributes.position.count * 3), 3)
  merged.setAttribute("color", tint)
  const object = new Mesh(merged, material("", options, true))
  object.userData.paint = () => {
    let i = 0
    parts.forEach(([, name], k) => { const c = colour(name); for (const end = i + pieces[k].attributes.position.count; i < end; i++) tint.setXYZ(i, c.r, c.g, c.b) })
    tint.needsUpdate = true
  }
  object.userData.paint()
  return finish(object, options)
}

// Copies of one shape in one draw call: places [{ x, y, z, s, colour }]; put(i, { ... }) changes one.
export function many(geometry, name, places, options = {}) {
  const object = finish(new InstancedMesh(geometry, material("#ffffff", options), places.length), options)
  const all = places.map((p) => ({ ...p }))
  const m = new Matrix4()
  object.put = (i, change = {}) => {
    Object.assign(all[i], change)
    object.setMatrixAt(i, m.copy(matrixOf(all[i])))
    object.setColorAt(i, colour(all[i].colour ?? name))
    object.instanceMatrix.needsUpdate = object.instanceColor.needsUpdate = true
    object.boundingSphere = object.boundingBox = null
  }
  object.userData.paint = () => all.forEach((_, i) => object.put(i))
  object.userData.paint()
  return object
}
