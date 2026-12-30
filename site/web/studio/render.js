// Draws the Studio in a browser. Everything it shows is worked out in Blood: the window's shapes, words
// and pictures, and the steps that make up each frame of the video. This hands them to the graphics card.
import { isSuppressedQuad, load } from './shapes.js'
import { ICONS, FILLED } from './icons.js'
export { load }

const FILM = [2352, 1512]
const STILLS = 1048576
const FACES = { 0: '400 {s}px system-ui,sans-serif', 1: '500 {s}px system-ui,sans-serif', 2: '600 {s}px system-ui,sans-serif', 3: '700 {s}px system-ui,sans-serif', 4: '400 {s}px ui-monospace,SFMono-Regular,Menlo,monospace', 5: '300 {s}px system-ui,sans-serif', 6: '400 {s}px ui-monospace,SFMono-Regular,Menlo,monospace', 16: '400 {s}px OpenMono,ui-monospace,monospace' }
const KINDS = { 80: 'bgra8unorm', 115: 'rgba16float', 125: 'rgba32float' }
const PLANES = ['quads', 'tris', 'icons', 'strokes', 'images', 'clips', 'text', 'runBytes']
// Names in the app's shaders that a browser keeps for itself.
const KEPT = /(?<![\w@.])(from|get|target|mod|filter|final|move|new|of|pass|set|this|with|where|smooth|common)\b/g
const NOTHING = 0xffffffff
const ATLAS = 2048
const WIDEST = 65536
const text = new TextDecoder()

// The module, as soon as it is open. window.js calls this.
let studio = null
export function opened(e, handle) { studio = { e, handle } }
export const module_of = () => studio
// The words are read where they are drawn.
export const readRuns = () => []

/** A place in the module's memory that grows as it is needed. `take(place, room)` says how much there is. */
function reader(size) {
  let at = 0, room = 0
  return take => {
    const { e } = studio
    for (;;) {
      const n = room ? take(at, room) >>> 0 : size
      if (room && n <= room) return [at, n]
      if (at) e.blood_free(at, room * 4)
      room = Math.max(n, size) * 2
      at = e.blood_alloc(room * 4, 16) >>> 0
    }
  }
}

/** Carries out the steps the easel wrote down. */
function executor(device, textures) {
  const pipes = new Map(), modules = new Map(), layouts = new Map()
  const near = device.createSampler({ magFilter: 'linear', minFilter: 'linear' })
  const none = device.createTexture({ size: [1, 1], format: 'bgra8unorm', usage: GPUTextureUsage.TEXTURE_BINDING }).createView()
  let uniforms = null, room = 0
  const words = reader(4096), bytes = reader(65536)
  const sheet = new OffscreenCanvas(16, 16)

  // Which of the four textures hold numbers that can't be blended between, one bit for each.
  function layout(raw) {
    let l = layouts.get(raw)
    if (!l) {
      const both = GPUShaderStage.VERTEX | GPUShaderStage.FRAGMENT
      const group = device.createBindGroupLayout({ entries: [
        ...[0, 1, 2].map(binding => ({ binding, visibility: both, buffer: { type: 'uniform' } })),
        { binding: 3, visibility: GPUShaderStage.FRAGMENT, sampler: {} },
        ...[4, 5, 6, 7].map((binding, i) => ({ binding, visibility: GPUShaderStage.FRAGMENT, texture: { sampleType: raw >> i & 1 ? 'unfilterable-float' : 'float' } })),
      ] })
      l = { group, pipeline: device.createPipelineLayout({ bindGroupLayouts: [group] }) }
      layouts.set(raw, l)
    }
    return l
  }
  function pipeline(p, format, raw) {
    const key = `${format} ${raw}`
    let made = p.made.get(key)
    if (!made) {
      let module = modules.get(p.code)
      if (!module) { module = device.createShaderModule({ code: p.code.replace(KEPT, '$1_'), label: p.name }); modules.set(p.code, module) }
      const over = { srcFactor: 'one', dstFactor: 'one-minus-src-alpha' }
      made = device.createRenderPipeline({
        label: p.name, layout: layout(raw).pipeline,
        vertex: { module, entryPoint: p.corners },
        fragment: { module, entryPoint: p.name, targets: [p.mixed ? { format, blend: { color: over, alpha: over } } : { format }] },
        primitive: { topology: 'triangle-strip' },
      })
      p.made.set(key, made)
    }
    return made
  }

  return () => {
    const { e, handle } = studio
    const [wordsAt, count] = words((at, n) => e.studio_words(handle, at, n))
    const [bytesAt, size] = bytes((at, n) => e.studio_bytes(handle, at, n))
    if (!count) return false
    const w = new Uint32Array(e.memory.buffer, wordsAt, count).slice(), f = new Float32Array(w.buffer)
    const b = new Uint8Array(e.memory.buffer, bytesAt, size)
    const say = (at, n) => text.decode(b.subarray(at, at + n))
    // Every pass reads its numbers from here. What is past the last of them is nothing.
    if (size + WIDEST > room) { uniforms?.destroy(); room = (size + WIDEST) * 2 & ~255; uniforms = device.createBuffer({ size: room, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST }) }
    if (size) device.queue.writeBuffer(uniforms, 0, b, 0, size + 3 & ~3)
    let encoder = null
    const gone = []
    const flush = () => { if (encoder) { device.queue.submit([encoder.finish()]); encoder = null } }
    for (let i = 0; i < count;) {
      const what = w[i]
      if (what === 1) {
        if (textures.has(w[i + 1])) gone.push(textures.get(w[i + 1]).texture)
        textures.set(w[i + 1], texture(device, w[i + 2], w[i + 3], KINDS[w[i + 4]]))
        i += 5
      } else if (what === 2) {
        const t = textures.get(w[i + 1])
        if (t) { gone.push(t.texture); textures.delete(w[i + 1]) }
        i += 2
      } else if (what === 3) {
        pipes.set(w[i + 1], { mixed: !!w[i + 2], code: say(w[i + 3], w[i + 4]), corners: say(w[i + 5], w[i + 6]), name: say(w[i + 7], w[i + 8]), made: new Map() })
        i += 9
      } else if (what === 4) {
        const p = pipes.get(w[i + 1]), to = textures.get(w[i + 2]), flags = w[i + 3], n = w[i + 6]
        encoder ??= device.createCommandEncoder()
        const lit = !!(flags & 1) && to.lit
        const pass = encoder.beginRenderPass({ colorAttachments: [{ view: lit ? to.lit : to.plain, loadOp: flags & 2 ? 'load' : 'clear', storeOp: 'store', clearValue: [0, 0, 0, 0] }] })
        if (n) {
          let raw = 0
          const from = [0, 1, 2, 3].map(k => {
            const id = w[i + 14 + k]
            const t = id === NOTHING ? null : textures.get(id & 0x7fffffff)
            if (!t) return none
            if (t.format === 'rgba32float') raw |= 1 << k
            return id >>> 31 && t.lit ? t.lit : t.plain
          })
          pass.setViewport(0, 0, w[i + 4], w[i + 5], 0, 1)
          pass.setPipeline(pipeline(p, lit ? to.format + '-srgb' : to.format, raw))
          pass.setBindGroup(0, device.createBindGroup({ layout: layout(raw).group, entries: [
            ...[0, 1, 2].map(k => ({ binding: k, resource: { buffer: uniforms, offset: w[i + 8 + k * 2], size: WIDEST } })),
            { binding: 3, resource: near },
            ...from.map((view, k) => ({ binding: 4 + k, resource: view })),
          ] }))
          pass.draw(n, w[i + 7])
        }
        pass.end()
        i += 18
      } else if (what === 5) {
        const t = textures.get(w[i + 1]), wide = w[i + 2], tall = w[i + 3], n = w[i + 4]
        drawn(sheet, wide, tall, w, f, i + 5, i + 5 + n, say)
        flush()
        device.queue.copyExternalImageToTexture({ source: sheet }, { texture: t.texture, premultipliedAlpha: true }, [wide, tall])
        i += 5 + n
      } else throw Error(`The Studio asked for something unknown (${what})`)
    }
    flush()
    for (const t of gone) t.destroy()
    return true
  }
}

function texture(device, w, h, format, more = 0) {
  const both = format === 'bgra8unorm' || format === 'rgba8unorm'
  const made = device.createTexture({ size: [w, h], format, viewFormats: both ? [format + '-srgb'] : [], usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST | more })
  return { texture: made, plain: made.createView(), lit: both ? made.createView({ format: format + '-srgb' }) : null, format, w, h }
}

const RULES = { 0: 'source-over', 17: 'copy' }
/** Draws what the app draws by hand: pointers, rings, plates and words. Its paper has its corner at the bottom left. */
function drawn(sheet, wide, tall, w, f, i, end, say) {
  sheet.width = wide
  sheet.height = tall
  const c = sheet.getContext('2d')
  c.setTransform(1, 0, 0, -1, 0, tall)
  const ink = at => `rgb(${f[at] * 255} ${f[at + 1] * 255} ${f[at + 2] * 255} / ${f[at + 3]})`
  let x = 0, y = 0, hole = false
  c.beginPath()
  while (i < end) {
    const op = w[i], n = w[i + 1], a = i + 2
    if (op === 1) c.fillStyle = ink(a)
    else if (op === 2) c.strokeStyle = ink(a)
    else if (op === 3) c.lineWidth = f[a]
    else if (op === 4) c.lineJoin = f[a] === 1 ? 'round' : f[a] === 2 ? 'bevel' : 'miter'
    else if (op === 5) c.moveTo(f[a], f[a + 1])
    else if (op === 6) c.lineTo(f[a], f[a + 1])
    else if (op === 7) c.closePath()
    else if (op === 8) { const rx = f[a + 2] / 2, ry = f[a + 3] / 2; c.moveTo(f[a] + rx * 2, f[a + 1] + ry); c.ellipse(f[a] + rx, f[a + 1] + ry, rx, ry, 0, 0, Math.PI * 2) }
    else if (op === 9) c.roundRect(f[a], f[a + 1], f[a + 2], f[a + 3], f[a + 4])
    else if (op === 10) {
      const both = f[a] === 3
      if (hole) { c.globalCompositeOperation = 'destination-out'; c.fill(); if (both) c.stroke(); c.globalCompositeOperation = 'source-over' }
      if (f[a] !== 2) c.fill()
      if (both || f[a] === 2) c.stroke()
      c.beginPath()
    } else if (op === 11) { hole = RULES[f[a]] === 'copy' }
    else if (op === 12) { c.shadowOffsetX = f[a]; c.shadowOffsetY = -f[a + 1]; c.shadowBlur = f[a + 2]; c.shadowColor = ink(a + 3) }
    else if (op === 13) {
      const [weight, family] = say(w[a], w[a + 1]).split('|')
      c.save()
      c.font = `${weight} ${f[a + 4]}px ${family}`
      c.fillStyle = ink(a + 5)
      c.translate(x, y)
      c.scale(1, -1)
      c.fillText(say(w[a + 2], w[a + 3]), 0, 0)
      c.restore()
    } else if (op === 14) { x = f[a]; y = f[a + 1] }
    i += 2 + n
  }
}

/** How wide the words are that the easel asked about, at 1000 pixels tall. */
function measurer() {
  const c = new OffscreenCanvas(1, 1).getContext('2d'), asks = reader(4096)
  return () => {
    const { e, handle } = studio
    const [at, n] = asks((at, n) => e.studio_asks(handle, at, n))
    if (!n) return false
    text.decode(new Uint8Array(e.memory.buffer, at, n)).split('\n').forEach((ask, i) => {
      const [weight, family, ...rest] = ask.split('|')
      c.font = `${weight} 1000px ${family}`
      const m = c.measureText(rest.join('|'))
      e.studio_answer(handle, i, m.width, m.actualBoundingBoxLeft, m.actualBoundingBoxRight, m.actualBoundingBoxAscent, m.actualBoundingBoxDescent)
    })
    e.studio_answered(handle)
    return true
  }
}

/** Words and symbols, each drawn once and kept in one large picture. */
function shelf(device) {
  const paper = new OffscreenCanvas(ATLAS, ATLAS)
  const c = paper.getContext('2d', { alpha: false })
  const held = device.createTexture({ size: [ATLAS, ATLAS], format: 'r8unorm', usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST | GPUTextureUsage.RENDER_ATTACHMENT })
  const kept = new Map(), sizes = new Map()
  let x = 1, y = 1, row = 0, from = ATLAS, to = 0, full = false
  const clear = () => { kept.clear(); x = 1; y = 1; row = 0; from = 0; to = ATLAS; full = false; c.setTransform(1, 0, 0, 1, 0, 0); c.fillStyle = '#000'; c.fillRect(0, 0, ATLAS, ATLAS) }
  clear()
  function place(w, h) {
    if (x + w + 1 > ATLAS) { x = 1; y += row + 1; row = 0 }
    if (y + h + 1 > ATLAS || w + 2 > ATLAS) { full = true; return null }
    const at = [x, y]
    x += w + 1
    row = Math.max(row, h)
    from = Math.min(from, y)
    to = Math.max(to, y + h)
    return at
  }
  const metrics = font => {
    let m = sizes.get(font)
    if (!m) {
      c.font = font
      const all = c.measureText('H')
      m = { up: all.fontBoundingBoxAscent, down: all.fontBoundingBoxDescent, cap: all.actualBoundingBoxAscent }
      sizes.set(font, m)
    }
    return m
  }
  /** Some words, no wider than `room`: their picture, and where in it they begin. */
  function words(font, say, room) {
    const key = `${font}|${room}|${say}`
    let g = kept.get(key)
    if (g !== undefined) return g
    const m = metrics(font)
    c.font = font
    let wide = c.measureText(say).width
    // Letters come out a touch wider here than on a Mac, which is no reason to cut a word short.
    if (wide > room * 1.14 + 4) {
      let n = say.length
      while (n > 0 && c.measureText(say.slice(0, n).trimEnd() + '…').width > room) n--
      say = say.slice(0, n).trimEnd() + '…'
      wide = c.measureText(say).width
    }
    const w = Math.ceil(wide) + 6, h = Math.ceil(m.up + m.down) + 4, up = Math.ceil(m.up) + 2
    const at = place(w, h)
    if (!at) return null
    c.setTransform(1, 0, 0, 1, 0, 0)
    c.save()
    c.beginPath()
    c.rect(at[0], at[1], w, h)
    c.clip()
    c.fillStyle = '#fff'
    c.textBaseline = 'alphabetic'
    c.fillText(say, at[0] + 3, at[1] + up)
    c.restore()
    g = { x: at[0], y: at[1], w, h, left: 3, up, wide }
    kept.set(key, g)
    return g
  }
  function symbol(name, size, heavy) {
    const key = `${name}|${size}|${heavy}`
    let g = kept.get(key)
    if (g !== undefined) return g
    const outline = ICONS[name]
    if (!outline) { console.warn(`No symbol called ${name}`); kept.set(key, null); return null }
    const side = Math.ceil(size) + 2
    const at = place(side, side)
    if (!at) return null
    c.setTransform(size / 24, 0, 0, size / 24, at[0] + 1, at[1] + 1)
    c.lineWidth = heavy
    c.lineCap = c.lineJoin = 'round'
    c.strokeStyle = c.fillStyle = '#fff'
    const all = new Path2D(outline)
    if (FILLED.has(name)) c.fill(name.startsWith('speaker') ? new Path2D(outline.slice(0, outline.indexOf('z') + 1)) : all)
    c.stroke(all)
    c.setTransform(1, 0, 0, 1, 0, 0)
    g = { x: at[0], y: at[1], w: side, h: side }
    kept.set(key, g)
    return g
  }
  return {
    view: held.createView(), words, symbol, metrics, clear,
    get full() { return full },
    send() {
      if (to <= from) return
      device.queue.copyExternalImageToTexture({ source: paper, origin: [0, from] }, { texture: held, origin: [0, from] }, [ATLAS, to - from])
      from = ATLAS
      to = 0
    },
  }
}

const half = new Float32Array(1), bits = new Uint32Array(half.buffer)
function to16(v) {
  half[0] = v
  const x = bits[0], s = x >>> 16 & 0x8000, e = (x >>> 23 & 255) - 112, m = x & 0x7fffff
  if (e >= 31) return s | 0x7bff
  if (e <= 0) return e < -10 ? s : s | (m | 0x800000) >> 14 - e
  return s | e << 10 | m >> 13
}
const LIGHT = Array.from({ length: 256 }, (_, i) => { const c = i / 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4 })

/** The window itself, drawn in one go: shapes, pictures, lines, symbols and words, each layer in its order. */
async function windowed(device, code, format, textures) {
  const module = device.createShaderModule({ code })
  const V = GPUShaderStage.VERTEX, F = GPUShaderStage.FRAGMENT
  const kept = binding => ({ binding, visibility: V | F, buffer: { type: 'read-only-storage' } })
  const main = device.createBindGroupLayout({ entries: [
    { binding: 0, visibility: V | F, buffer: { type: 'uniform' } }, ...[1, 2, 3, 4, 5, 8].map(kept),
    { binding: 6, visibility: F, texture: {} }, { binding: 7, visibility: F, sampler: {} },
  ] })
  const one = device.createBindGroupLayout({ entries: [{ binding: 0, visibility: F, texture: {} }, { binding: 1, visibility: F, sampler: {} }] })
  const layout = device.createPipelineLayout({ bindGroupLayouts: [main, one] }), plain = device.createPipelineLayout({ bindGroupLayouts: [main] })
  const over = { srcFactor: 'one', dstFactor: 'one-minus-src-alpha' }
  const names = ['quad', 'tri', 'image', 'stroke', 'glyph']
  const pipes = Object.fromEntries(await Promise.all(names.map(async n => [n, await device.createRenderPipelineAsync({
    label: n, layout: n === 'image' ? layout : plain, vertex: { module, entryPoint: `${n}_vs` },
    fragment: { module, entryPoint: `${n}_fs`, targets: [{ format, blend: { color: over, alpha: over } }] },
  })])))
  const linear = device.createSampler({ magFilter: 'linear', minFilter: 'linear' })
  const uniforms = device.createBuffer({ size: 16, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST })
  const buffers = {}, atlas = shelf(device)
  let turn = 0, group = null
  const fill = (name, data, size) => {
    const old = buffers[name]
    if (!old || old.size < size) { old?.destroy(); buffers[name] = device.createBuffer({ size: Math.max(4096, size * 2 + 255 & ~255), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST }); group = null }
    if (size) device.queue.writeBuffer(buffers[name], 0, data, 0, size)
  }
  // Puts what is in one list in the order it is drawn, and says where each layer of it begins.
  const sort = (bytes, count, stride, key, skip) => {
    const at = new DataView(bytes.buffer, bytes.byteOffset, count * stride), order = []
    for (let i = 0; i < count; i++) if (!skip || !skip(at, i * stride)) order.push([key(at, i * stride), i])
    let sorted = order.length === count
    for (let i = 1; i < order.length && sorted; i++) sorted = order[i - 1][0] <= order[i][0]
    let out = bytes
    if (!sorted) {
      order.sort((a, b) => a[0] - b[0] || a[1] - b[1])
      out = new Uint8Array(order.length * stride)
      order.forEach(([, from], to) => out.set(bytes.subarray(from * stride, (from + 1) * stride), to * stride))
    }
    const layers = []
    order.forEach(([k], i) => { const last = layers[layers.length - 1]; if (last?.key === k) last.count++; else layers.push({ key: k, first: i, count: 1 }) })
    return { bytes: out, count: order.length, layers }
  }
  const flagged = off => (d, p) => { const f = d.getUint32(p + off, true); return (f & 4 ? 256 : 0) + (f >>> 8 & 255) }

  function letters(frame, scale, clips) {
    const list = []
    const say = (at, n) => text.decode(frame.text.subarray(at, at + n))
    const push = (key, x, y, g, rgba, clip, part = 1) => list.push([key, x, y, g, rgba, clip, part])
    const cut = (x, y, w, h, by, radii) => {
      const [x0, y0, x1, y1] = by ? [Math.max(x, by[0]), Math.max(y, by[1]), Math.min(x + w, by[0] + by[2]), Math.min(y + h, by[1] + by[3])] : [x, y, x + w, y + h]
      if (x1 - x0 <= 0.5 || y1 - y0 <= 0.5) return -1
      // Round corners belong to the whole of what cuts it, so that one is kept as it is.
      clips.push(...(radii?.some(r => r > 0.01) ? [...by, ...radii] : [x0, y0, x1 - x0, y1 - y0, 0, 0, 0, 0]))
      return clips.length / 8 - 1
    }
    const slot = i => [clips.slice(i * 8, i * 8 + 4), clips.slice(i * 8 + 4, i * 8 + 8)]
    const icons = new DataView(frame.icons.buffer, frame.icons.byteOffset, frame.icons.byteLength)
    for (let i = 0; i < frame.iconCount; i++) {
      const p = i * 48, f = k => icons.getFloat32(p + k * 4, true)
      const kind = icons.getUint8(p + 42), weight = icons.getUint8(p + 43)
      if (kind & 3) continue
      const [x, y, w, h] = [f(0), f(1), f(2), f(3)], side = Math.min(w, h)
      const size = (icons.getUint16(p + 40, true) / 16 || side * 0.8) * 1.22
      let clip
      if (kind & 64) { const at = icons.getUint32(p + 16, true); clip = at === NOTHING ? null : slot(at) } else clip = f(6) > 0 ? [[f(4), f(5), f(6), f(7)], null] : null
      const px = Math.round(size * scale), g = atlas.symbol(say(icons.getUint32(p + 32, true), icons.getUint32(p + 36, true)), px, 1.7 + ((weight & 7) > 4 ? 0.5 : 0))
      if (!g) { if (atlas.full) return null; continue }
      const at = cut(x - side, y - side, w + 2 * side, h + 2 * side, clip?.[0], clip?.[1])
      if (at < 0) continue
      const key = (kind & 128 ? 256 : 0) + ((kind & 0x3c) >> 2 | weight & 0xf0)
      push(key, Math.round((x + w / 2) * scale - px / 2) - 1, Math.round((y + h / 2) * scale - px / 2) - 1, g, frame.icons.subarray(p + 44, p + 48), at)
    }
    const many = frame.runBytes.byteLength / 64, runs = new DataView(frame.runBytes.buffer, frame.runBytes.byteOffset, frame.runBytes.byteLength)
    for (let i = 0; i < many; i++) {
      const p = i * 64, f = k => runs.getFloat32(p + k * 4, true)
      const size = runs.getUint16(p + 40, true) / 16, face = runs.getUint8(p + 42), align = runs.getUint8(p + 43), rgba = frame.runBytes.subarray(p + 44, p + 48)
      const [x, y, w, h, dx, dy, loose, fade] = [f(0), f(1), f(2), f(3), f(12), f(13), f(14), f(15)]
      if (!size || w <= 1 || h <= 1 || !rgba[3]) continue
      const banded = (align & 72) === 72
      let clip = null
      if (align & 64) { const at = runs.getUint32(p + 16, true); if (at !== NOTHING) clip = slot(at) } else if (f(6) > 0) clip = [[f(4), f(5), f(6), f(7)], null]
      if (clip && !clip[0].some(Boolean)) clip = null
      const trimmed = align & 4
      // A letter leans past its box a little, so the box is not what cuts it from side to side.
      let at = cut(x + dx - w * 0.07 - 5, y + dy, w * 1.14 + 10, h, clip?.[0], clip?.[1])
      if (at < 0) continue
      if (fade > 0 && clip) { clips[at * 8 + 1] = clip[0][1]; clips[at * 8 + 3] = clip[0][3]; at |= Math.round(Math.min(255, fade) * 64) << 16 }
      at = (at | (align & 16 ? 1 : align & 32 ? 2 : 0) << 30) >>> 0
      const key = (align & 128 ? 256 : 0) + (banded ? runs.getUint32(p + 20, true) & 255 : 0)
      const font = (FACES[face] ?? FACES[0]).replace('{s}', String(size * scale)), m = atlas.metrics(font)
      const line = (all, base, left) => {
        const g = atlas.words(font, all, left ? 1e6 : w > 20 ? Math.ceil((w + 1) * scale) : 1e6)
        if (!g) return false
        const side = align & 3, room = w * scale
        const px = x * scale + (side === 1 ? (room - g.wide) / 2 : side === 2 ? room - g.wide : 0)
        const [rx, ry] = [Math.round(px), Math.round(base)]
        push(key, rx - g.left + dx * scale + loose * (px - rx), ry - g.up + dy * scale + loose * (base - ry), g, rgba, at)
        return true
      }
      const all = say(runs.getUint32(p + 32, true), runs.getUint32(p + 36, true))
      if (!trimmed && h > size * 2.2) {
        const pitch = m.up + m.down
        let base = y * scale + m.up
        for (const l of wrapped(font, all, w * scale)) { if (base + m.down > (y + h) * scale + 1) break; if (l && !line(l, base, true)) return null; base += pitch }
      } else if (!line(all, trimmed ? (y + h / 2) * scale + m.cap / 2 : (y + h / 2) * scale + (m.up - m.down) / 2)) return null
    }
    return list
  }
  const measure = new OffscreenCanvas(1, 1).getContext('2d'), lines = new Map()
  function wrapped(font, all, room) {
    const key = `${font}|${room}|${all}`
    if (lines.has(key)) return lines.get(key)
    if (lines.size > 400) lines.clear()
    measure.font = font
    const out = []
    for (const part of all.split('\n')) {
      let now = ''
      for (const word of part.split(' ')) {
        const next = now ? `${now} ${word}` : word
        if (now && measure.measureText(next).width > room) { out.push(now); now = word } else now = next
      }
      out.push(now)
    }
    lines.set(key, out)
    return out
  }

  const groups = new Map()
  return {
    forget() { groups.clear() },
    draw(encoder, view, frame, w, h, scale) {
      const marked = frame.focus && frame.controls.find(c => c.id === frame.focus)
      const mine = marked && { rect: marked.rect, overlay: marked.overlay }
      const field = marked?.role === 8 ? mine : null, pointer = frame.pointerFocus ? mine : null
      const skip = field || pointer ? (d, p) => isSuppressedQuad(d, p, field, pointer) : null
      const quads = sort(frame.quads, frame.count, 80, flagged(36), skip), tris = sort(frame.tris, frame.triCount, 64, flagged(52))
      const images = sort(frame.images, frame.imageCount, 64, flagged(60)), strokes = sort(frame.strokes, frame.strokeCount, 64, flagged(56))
      const own = Array.from(new Float32Array(frame.clips.slice().buffer))
      let clips = own.slice(), list = letters(frame, scale, clips)
      // No room for more of them: begin again with only what is on show.
      if (!list) { atlas.clear(); clips = own.slice(); list = letters(frame, scale, clips) ?? [] }
      atlas.send()
      list.sort((a, b) => a[0] - b[0])
      const glyphs = new ArrayBuffer(list.length * 32), gf = new Float32Array(glyphs), gu = new Uint32Array(glyphs), gh = new Uint16Array(glyphs)
      const inks = []
      list.forEach(([key, x, y, g, rgba, clip], i) => {
        const a = rgba[3] / 255, o = i * 8
        gf[o] = x; gf[o + 1] = y
        gh[o * 2 + 4] = to16(LIGHT[rgba[0]] * a); gh[o * 2 + 5] = to16(LIGHT[rgba[1]] * a); gh[o * 2 + 6] = to16(LIGHT[rgba[2]] * a); gh[o * 2 + 7] = to16(a)
        gh[o * 2 + 8] = to16(g.w); gh[o * 2 + 9] = to16(g.h)
        // Shares of 2048, which these short numbers hold exactly.
        gh[o * 2 + 10] = to16(g.x / ATLAS); gh[o * 2 + 11] = to16(g.y / ATLAS)
        gh[o * 2 + 12] = to16(g.w / ATLAS); gh[o * 2 + 13] = to16(g.h / ATLAS)
        gu[o + 7] = clip
        const last = inks[inks.length - 1]
        if (last?.key === key) last.count++; else inks.push({ key, first: i, count: 1 })
      })
      const head = new ArrayBuffer(16)
      new Float32Array(head).set([w, h, scale]); new Uint32Array(head)[3] = turn++
      device.queue.writeBuffer(uniforms, 0, head)
      fill('quads', quads.bytes, quads.count * 80); fill('glyphs', new Uint8Array(glyphs), glyphs.byteLength); fill('clips', new Uint8Array(new Float32Array(clips).buffer), clips.length * 4)
      fill('strokes', strokes.bytes, strokes.count * 64); fill('images', images.bytes, images.count * 64); fill('tris', tris.bytes, tris.count * 64)
      group ??= device.createBindGroup({ layout: main, entries: [
        { binding: 0, resource: { buffer: uniforms } }, ...['quads', 'glyphs', 'clips', 'strokes', 'images'].map((n, i) => ({ binding: i + 1, resource: { buffer: buffers[n] } })),
        { binding: 6, resource: atlas.view }, { binding: 7, resource: linear }, { binding: 8, resource: { buffer: buffers.tris } },
      ] })
      const pass = encoder.beginRenderPass({ colorAttachments: [{ view, loadOp: 'clear', storeOp: 'store', clearValue: [0, 0, 0, 1] }] })
      const at = new DataView(images.bytes.buffer, images.bytes.byteOffset, images.count * 64)
      const planes = [['quad', 6, quads.layers], ['tri', 3, tris.layers], ['image', 6, images.layers], ['stroke', 6, strokes.layers], ['glyph', 6, inks]]
      const keys = [...new Set(planes.flatMap(p => p[2].map(l => l.key)))].sort((a, b) => a - b), next = [0, 0, 0, 0, 0]
      pass.setBindGroup(0, group)
      for (const key of keys) planes.forEach(([name, corners, layers], i) => {
        const l = layers[next[i]]
        if (l?.key !== key) return
        next[i]++
        pass.setPipeline(pipes[name])
        if (name !== 'image') { pass.draw(corners, l.count, 0, l.first); return }
        for (let k = l.first; k < l.first + l.count; k++) {
          const id = at.getUint32(k * 64 + 56, true), t = textures.get(id)
          if (!t) continue
          let g = groups.get(id)
          if (!g || g.of !== t) { g = { of: t, group: device.createBindGroup({ layout: one, entries: [{ binding: 0, resource: t.lit }, { binding: 1, resource: linear }] }) }; groups.set(id, g) }
          pass.setBindGroup(1, g.group)
          pass.draw(6, 1, 0, k)
        }
      })
      pass.end()
    },
  }
}

/** What the page keeps beside the window: the film, its small pictures and the metal. */
async function supplies(device, textures) {
  const put = (source, x, y, id, w, h) => {
    const t = texture(device, w, h, 'rgba8unorm')
    device.queue.copyExternalImageToTexture({ source, origin: [x, y] }, { texture: t.texture }, [w, h])
    textures.set(id, t)
  }
  for (const k of [0, 1]) textures.set(k, texture(device, ...FILM, 'rgba8unorm'))
  const strip = await createImageBitmap(await (await load('studio/strip.jpg')).blob())
  for (let i = 0; i < 21; i++) put(strip, i % 7 * 336, Math.floor(i / 7) * 224, STILLS + i, 336, 224)
  // The recording's card in the library. It is made as large as it is shown, for the graphics card leaves out pixels
  // when it draws a large picture small.
  const w = Math.min(1568, Math.round((innerWidth < 480 ? innerWidth : 240) * Math.min(devicePixelRatio || 1, 3))), h = Math.round(w * 9 / 14)
  const cover = await createImageBitmap(await (await load('studio/stills/10.jpg')).blob(), { resizeWidth: w, resizeHeight: h, resizeQuality: 'high' })
  put(cover, 0, 0, STILLS + 21, w, h)
  cover.close()
}

export let film = null
export async function renderer(back, fail) {
  if (!navigator.gpu) throw Error('gpu')
  const adapter = await navigator.gpu.requestAdapter({ powerPreference: 'high-performance' })
  if (!adapter) throw Error('gpu')
  const device = await adapter.requestDevice()
  const format = 'bgra8unorm', textures = new Map()
  const gpu = back.getContext('webgpu')
  gpu.configure({ device, format, viewFormats: [format + '-srgb'], alphaMode: 'opaque' })
  let ended = false
  device.lost.then(() => { if (!ended) fail(Error('lost')) })
  device.addEventListener('uncapturederror', e => console.error(e.error.message))
  const [panes] = await Promise.all([
    load('studio/ui.wgsl').then(r => r.text()).then(code => windowed(device, code, format + '-srgb', textures)),
    supplies(device, textures),
    Promise.all(['400 16px OpenMono', '400 16px "Chainsaw Carnage"'].map(f => document.fonts.load(f))),
  ])
  const carry = executor(device, textures), measure = measurer()
  film = {
    put(k, video) { device.queue.copyExternalImageToTexture({ source: video }, { texture: textures.get(k).texture }, [Math.min(FILM[0], video.videoWidth), Math.min(FILM[1], video.videoHeight)]) },
    /** A still in its place, drawn as large as the film is. */
    still(k, picture) {
      const sheet = Object.assign(document.createElement('canvas'), { width: FILM[0], height: FILM[1] }), pen = sheet.getContext('2d')
      pen.imageSmoothingQuality = 'high'
      pen.drawImage(picture, 0, 0, ...FILM)
      device.queue.copyExternalImageToTexture({ source: sheet }, { texture: textures.get(k).texture }, FILM)
    },
  }
  let metal = false
  function draw(frame, w, h, scale) {
    if (ended) return false
    const { e, handle } = studio
    // The module's memory may move when it grows, and what the frame says of it with it.
    const held = PLANES.map(n => [n, frame[n].byteOffset, frame[n].byteLength])
    if (!metal) {
      metal = true
      const n = 1280 * 80 * 4, at = e.blood_alloc(n, 16) >>> 0, t = texture(device, 1280, 80, 'rgba8unorm')
      e.studio_metal(at, n)
      device.queue.writeTexture({ texture: t.texture }, new Uint8Array(e.memory.buffer, at, n).slice(), { bytesPerRow: 1280 * 4 }, [1280, 80])
      e.blood_free(at, n)
      textures.set(0x80000040, t)
    }
    // Words that were never measured are drawn again once they are, before anything is shown.
    for (let i = 0; i < 4 && measure(); i++) e.studio_again(handle, 1)
    carry()
    for (const [n, at, size] of held) frame[n] = new Uint8Array(e.memory.buffer, at, size)
    const encoder = device.createCommandEncoder()
    panes.draw(encoder, gpu.getCurrentTexture().createView({ format: format + '-srgb' }), frame, w, h, scale)
    device.queue.submit([encoder.finish()])
    return false
  }
  return ['WebGPU', draw, () => { ended = true; device.destroy() }]
}
