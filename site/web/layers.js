// Hands things over between the browser and Blood for the site taken apart. The model, the eye that goes round it, its
// names and buttons, and what a hand does are all Blood's (layers.blood), and so is the shader (shade_layers.blood).
// The site itself runs as ever in a frame that is not seen, and with each picture hands over its numbers and what it
// has drawn.
import { EV } from './ui/abi.js'
import { openWindow } from './ui/window.js'
import { load, renderer } from './ui/render.js'
import { semantics, ensureOverlayCanvases, ensureHostStyle } from './ui/host.js'

const WIDE = 1280, TALL = 800, SKIN = 1.5, TOLD = 1052, VIEWED = 76, CARDS = 44, MORE = 1036, LOOSE = 1272, ALL = VIEWED + TOLD * 2
// The keys that move a slider, as Blood numbers them.
const KEYS = { ArrowUp: 0xF700, ArrowDown: 0xF701, ArrowLeft: 0xF702, ArrowRight: 0xF703, Home: 0xF729, End: 0xF72B }
const make = (kind, id, inside) => { const made = Object.assign(document.createElement(kind), { id }); inside.append(made); return made }
const page = make('div', 'page', document.body)
const [view, back, labels] = ['view', 'back', 'labels'].map(id => make('canvas', id, page)), access = make('div', 'access', page)
view.ariaLabel = 'The site as a 3D model. Drag to turn it and scroll to move down the page.'

// What is round the model, which Blood draws as it does the site's own cards and buttons.
const { overlayBack, overlayLabels, accessOverlay } = ensureOverlayCanvases(page, access)
// Nothing here lies over the rest, as on the site: see main.js.
overlayBack.remove(); overlayLabels.remove()
ensureHostStyle()
let broken = false
const wrong = err => { console.error(err); if (broken) return; broken = true; e.layers_open(handle, 1); send() }
const [made, [, draw]] = await Promise.all([
  load('surface.wasm').then(async r => WebAssembly.instantiate(await r.arrayBuffer(), {})),
  renderer(back, err => wrong(err)), Promise.race([document.fonts.load('13px OpenMono').catch(() => {}), new Promise(done => setTimeout(done, 2500))]),
]).catch(err => { if (/HTTP 404/.test(err?.message)) missed(); throw err })
complete()
const ui = await openWindow(made, innerWidth, innerHeight, false), { exports: e, handle } = ui
const ink = labels.getContext('2d')
// A tablet has as many pixels as a desktop and less to draw them with.
const MOST = matchMedia('(hover: none) and (pointer: coarse)').matches ? 1.8e6 : 3.6e6
let scale = 1, due = false, byPointer = false
const sync = semantics(access, accessOverlay, send, () => false, () => byPointer)
function send(kind = 0, mods = 0, a = 0, b = 0) {
  const drawn = ui.step(performance.now(), kind, mods, a, b)
  drawn.pointerFocus = byPointer
  draw(drawn, innerWidth, innerHeight, scale, { baseInk: ink, showShapes: true, showLabels: true })
  sync(drawn, kind === EV.down)
  due = drawn.wakeup.kind === 'now'
  return drawn
}
function resize() {
  scale = Math.min(devicePixelRatio || 1, 3)
  for (const c of [document.getElementById('back'), labels]) { c.width = Math.round(innerWidth * scale); c.height = Math.round(innerHeight * scale) }
  send(EV.resize, 0, Math.round(innerWidth * 16), Math.round(innerHeight * 16))
}
e.layers_open(handle, 0)
resize()
addEventListener('resize', resize)

// Every press and move goes to both, and Blood knows which of them it is for.
const at = ev => [Math.round(ev.clientX * 16), Math.round(ev.clientY * 16)]
const hand = (what, ev) => { const by = e.layers_hand(handle, what, ev.pointerId, ev.clientX, ev.clientY); if (by) scroll(by) }
const scroll = by => frame.contentWindow.scrollBy({ top: by, behavior: 'instant' })
page.addEventListener('pointerdown', ev => { byPointer = true; if (ev.button) return; page.setPointerCapture(ev.pointerId); hand(1, ev); if (ev.isPrimary) send(EV.down, 0, ...at(ev)) })
page.addEventListener('pointermove', ev => { hand(0, ev); if (ev.isPrimary) send(EV.move, 0, ...at(ev)) })
page.addEventListener('pointerup', ev => { hand(2, ev); if (ev.isPrimary) send(EV.up, 0, ...at(ev)) })
page.addEventListener('pointercancel', ev => { hand(2, ev); if (ev.isPrimary) send(EV.blur) })
page.addEventListener('wheel', ev => { ev.preventDefault(); if (ev.ctrlKey) e.layers_pinch(handle, ev.deltaY); else scroll(ev.deltaMode ? ev.deltaY * 16 : ev.deltaY) }, { passive: false })
addEventListener('keydown', ev => { byPointer = false; if (KEYS[ev.key] && access.contains(ev.target)) { ev.preventDefault(); send(EV.key, 0, KEYS[ev.key]) } }, true)

const frame = document.createElement('iframe')
frame.title = 'The site'; frame.tabIndex = -1; frame.ariaHidden = 'true'
let model = null, starting = false
frame.shown = (look, site) => {
  if (broken) return
  // What it drew before there was anyone to take it is gone, so it is asked to draw it all again.
  if (!starting) { starting = true; take(site).then(m => { model = m; frame.contentWindow.dispatchEvent(new Event('resize')) }, wrong) }
  model?.(look, site)
}
// Without WebGPU the site never hands anything over.
if (navigator.gpu) { frame.src = './'; document.body.prepend(frame) } else wrong(Error('no WebGPU here'))

async function take({ blood }) {
  const adapter = await navigator.gpu?.requestAdapter()
  if (!adapter) throw Error('no WebGPU here')
  const device = await adapter.requestDevice(), format = navigator.gpu.getPreferredCanvasFormat()
  const told = e.blood_alloc(TOLD * 4, 16) >>> 0, out = e.blood_alloc(ALL * 4, 16) >>> 0
  const long = e.layers_shader(0, 0), room = e.blood_alloc(long, 16) >>> 0
  e.layers_shader(room, long)
  const module = device.createShaderModule({ code: new TextDecoder().decode(new Uint8Array(e.memory.buffer, room, long)) })
  e.blood_free(room, long)
  const faults = (await module.getCompilationInfo()).messages.filter(m => m.type === 'error')
  if (faults.length) throw Error(faults.map(m => `${m.lineNum}: ${m.message}`).join('\n'))

  const pipe = (entryPoint, targets, constants, corners = 'corner') => device.createRenderPipelineAsync({ layout: 'auto', vertex: { module, entryPoint: corners }, fragment: { module, entryPoint, targets, constants } })
  const half = { format: 'rgba16float' }, soft = { format: 'rgba8unorm' }
  // The wall with nothing on it, and with the liquid, neither with the lights themselves.
  const [field, wall, skin, heights, shines, apart] = await Promise.all([
    pipe('field', [half, half, half, half]), pipe('behind', [soft], { 4: 2 }), pipe('behind', [soft], { 4: 1 }), pipe('heights', [half]),
    pipe('shines', [soft], undefined, 'pane'), pipe('apart', [{ format }]),
  ])
  const w = WIDE * SKIN, h = TALL * SKIN, less = 4
  const buffer = n => device.createBuffer({ size: n * 4, usage: 72 })
  const texture = (format, w, h, deep = 1) => device.createTexture({ size: [w, h, deep], format, usage: 22 })
  const eye = buffer(VIEWED), full = buffer(TOLD), bare = buffer(TOLD), loose = buffer(LOOSE)
  const sampler = device.createSampler({ magFilter: 'linear', minFilter: 'linear' })
  const rough = texture('rgba16float', Math.ceil(w / less) + 2, Math.ceil(h / less) + 2, 4)
  const pictures = { wall: texture('rgba8unorm', w, h), skin: texture('rgba8unorm', w, h), relief: texture('rgba16float', w, h), gleam: texture('rgba8unorm', w, h), face: texture('rgba8unorm', w, h) }
  // The letters, and more of them once there are.
  let letters = null, groups = {}, cast = 0
  const bind = (pipeline, given) => device.createBindGroup({ layout: pipeline.getBindGroupLayout(0), entries: Object.entries(given).map(([binding, resource]) => ({ binding: +binding, resource })) })
  function mould() {
    const { width, height, halves } = blood.mould()
    letters?.destroy(); cast = halves.length
    letters = device.createTexture({ size: [width, height], format: 'r16float', usage: 6 })
    device.queue.writeTexture({ texture: letters }, halves, { bytesPerRow: width * 2 }, [width, height])
    const first = { 0: { buffer: bare }, 1: letters.createView(), 2: sampler }, second = { ...first, 3: rough.createView({ dimension: '2d-array' }) }
    groups = {
      field: bind(field, first), wall: bind(wall, second), skin: bind(skin, second), heights: bind(heights, second), shines: bind(shines, { 0: { buffer: full } }),
      apart: bind(apart, { 0: { buffer: full }, 2: sampler, 4: { buffer: eye }, 5: pictures.skin.createView(), 6: pictures.wall.createView(), 7: pictures.relief.createView(), 8: pictures.face.createView(), 9: pictures.gleam.createView(), 10: { buffer: loose } }),
    }
  }
  mould()
  const layers = [0, 1, 2, 3].map(i => rough.createView({ dimension: '2d', baseArrayLayer: i, arrayLayerCount: 1 }))
  const seen = view.getContext('webgpu')
  seen.configure({ device, format, alphaMode: 'opaque' })

  // All of the page that is over the metal, laid together as the browser would.
  const site = frame.contentDocument, over = new OffscreenCanvas(w, h), ink = over.getContext('2d')
  const kept = new OffscreenCanvas(WIDE * 2, TALL * 2), keeps = kept.getContext('2d')
  let had = '', rested = 0
  function lay(drew, tube) {
    // A clip has some thirty pictures a second, and between those there is mostly nothing new.
    const films = [...site.querySelectorAll('#clips > div, #marks > div')].map(({ style, firstChild: f }) => style.display === 'none' ? '' : `${f.currentTime} ${f.readyState} ${f.complete}`)
    const now = films.join() + tube
    // The site paints the tube's light on the cards after it has handed this over, so once more than there is news.
    rested = drew || now !== had ? 0 : rested + 1
    if (rested > 1) return
    had = now
    // What is drawn on by the graphics card can only be read as it is drawn.
    if (drew) { keeps.clearRect(0, 0, kept.width, kept.height); keeps.drawImage(site.getElementById('back'), 0, 0, kept.width, kept.height) }
    ink.setTransform(1, 0, 0, 1, 0, 0); ink.clearRect(0, 0, w, h); ink.scale(SKIN, SKIN)
    const put = (box, what, room) => {
      const move = new DOMMatrix(box.style.transform), wide = parseFloat(box.style.width), tall = parseFloat(box.style.height)
      if (box.style.display === 'none' || !what || what.complete === false) return
      ink.save(); ink.beginPath(); ink.roundRect(move.e, move.f, wide, tall, room ? 10 : 0); ink.clip()
      const high = what.videoWidth ? wide * what.videoHeight / what.videoWidth : tall
      ink.fillStyle = '#0b0909'; if (room) ink.fillRect(move.e, move.f, wide, tall)
      if (what.videoWidth !== 0) ink.drawImage(what, move.e, move.f, wide, high)
      ink.restore()
    }
    for (const box of site.querySelectorAll('#clips > div')) put(box, box.firstChild, true)
    ink.drawImage(kept, 0, 0, WIDE, TALL)
    ink.drawImage(site.getElementById('labels'), 0, 0, WIDE, TALL)
    for (const box of site.querySelectorAll('#marks > div')) put(box, box.firstChild, false)
    for (const id of ['overlay', 'overlay-labels']) { const c = site.getElementById(id); if (c?.width) ink.drawImage(c, 0, 0, WIDE, TALL) }
    const light = site.getElementById('cast')
    if (light.width) ink.drawImage(light, WIDE - 300, 0, 300, TALL)
    device.queue.copyExternalImageToTexture({ source: over }, { texture: pictures.face, premultipliedAlpha: true }, [w, h])
  }

  device.lost.then(() => { model = null; starting = false })

  return (look, { e: its, handle: page, from, drew }) => {
    const sharp = Math.min(devicePixelRatio || 1, 2, Math.sqrt(MOST / (innerWidth * innerHeight)))
    const vw = Math.round(innerWidth * sharp), vh = Math.round(innerHeight * sharp)
    if (view.width !== vw || view.height !== vh) { view.width = vw; view.height = vh }
    its.page_switches(page, e.layers_switches(handle))
    new Float32Array(e.memory.buffer, told, TOLD).set(look)
    const now = e.layers_look(handle, performance.now() / 1000, vw, vh, told, TOLD, out, ALL)
    if (!now) return
    if (now === 2 || due) send()
    const all = new Float32Array(e.memory.buffer, out, ALL).slice()
    if (blood.many() !== cast) mould()
    lay(drew, look.subarray(12, 16).join())
    device.queue.writeBuffer(eye, 0, all, 0, VIEWED); device.queue.writeBuffer(full, 0, all, VIEWED, TOLD); device.queue.writeBuffer(bare, 0, all, VIEWED + TOLD, TOLD)
    // What has come loose when the lights break.
    device.queue.writeBuffer(loose, 0, from(LOOSE, Float32Array, (at, n) => its.layers_loose(page, at, n)))
    const run = device.createCommandEncoder()
    const pass = (pipeline, group, views) => {
      const p = run.beginRenderPass({ colorAttachments: views.map(view => ({ view, loadOp: 'clear', storeOp: 'store' })) })
      p.setPipeline(pipeline); p.setBindGroup(0, group); p.draw(3); p.end()
    }
    pass(field, groups.field, layers)
    pass(wall, groups.wall, [pictures.wall.createView()]); pass(skin, groups.skin, [pictures.skin.createView()]); pass(heights, groups.heights, [pictures.relief.createView()])
    // Card by card, as on the site.
    const p = run.beginRenderPass({ colorAttachments: [{ view: pictures.gleam.createView(), loadOp: 'clear', storeOp: 'store' }] })
    p.setPipeline(shines); p.setBindGroup(0, groups.shines)
    for (let i = 0; i < 12; i++) {
      const [x, y, wide, tall] = all.subarray(VIEWED + (i < 10 ? CARDS + i * 4 : MORE + (i - 10) * 4))
      const left = Math.max(0, Math.floor(x * SKIN)), top = Math.max(0, Math.floor(y * SKIN)), right = Math.min(w, Math.ceil((x + wide) * SKIN)), foot = Math.min(h, Math.ceil((y + tall) * SKIN))
      if (tall <= 0 || right <= left || foot <= top) continue
      p.setScissorRect(left, top, right - left, foot - top); p.draw(3, 1, 0, i)
    }
    p.end()
    pass(apart, groups.apart, [seen.getCurrentTexture().createView()])
    device.queue.submit([run.finish()])
  }
}
