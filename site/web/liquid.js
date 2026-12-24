// Draws the liquid with WebGPU, or the headings flat without it. What to draw, and with which of the lights
// in each strip of the window, is Blood's to say (look.blood, bands.blood), and so is the shader (shader.blood).
const BANDS = 824, STRIPS = 828, EVERY = 15, LAYERS = 4

export async function liquid(blood, behind, plain = false) {
  if (plain) return flat(blood, behind)
  try { return await poured(blood, behind) }
  catch (err) { console.info('The headings are drawn flat:', err.message); return flat(blood, behind) }
}

async function poured(blood, behind) {
  const adapter = await navigator.gpu?.requestAdapter()
  if (!adapter) throw Error('no WebGPU here')
  const device = await adapter.requestDevice()
  const format = navigator.gpu.getPreferredCanvasFormat()
  const module = device.createShaderModule({ code: blood.words(0) })
  const wrong = (await module.getCompilationInfo()).messages.filter(m => m.type === 'error')
  if (wrong.length) throw Error(wrong.map(m => `${m.lineNum}: ${m.message}`).join('\n'))
  const given = [{ binding: 0, visibility: 3, buffer: {} }, { binding: 1, visibility: 2, texture: {} }, { binding: 2, visibility: 2, sampler: {} }]
  const first = device.createBindGroupLayout({ entries: given })
  const second = device.createBindGroupLayout({ entries: [...given, { binding: 3, visibility: 2, texture: { viewDimension: '2d-array' } }] })
  const pipe = (layout, entryPoint, targets, constants) => device.createRenderPipelineAsync({
    layout: device.createPipelineLayout({ bindGroupLayouts: [layout] }),
    vertex: { module, entryPoint: 'corner' }, fragment: { module, entryPoint, targets, constants },
  })
  // One for each set of lights that is met with, made as it is first needed.
  const backs = new Map()
  const back = lights => {
    if (!backs.has(lights)) {
      backs.set(lights, null)
      pipe(second, 'behind', [{ format }], Object.fromEntries([0, 1, 2, 3].map(i => [i, lights >> i & 1]))).then(p => backs.set(lights, p))
    }
    return backs.get(lights) ?? every
  }
  const [field, every] = await Promise.all([
    pipe(first, 'field', Array(LAYERS).fill({ format: 'rgba16float' })),
    pipe(second, 'behind', [{ format }]),
  ])
  backs.set(EVERY, every)
  const told = device.createBuffer({ size: blood.told * 4, usage: 72 })
  const sampler = device.createSampler({ magFilter: 'linear', minFilter: 'linear' })
  let texture = null, entries = [], alone = null, rough = null, layers = [], both = null
  // Takes the letters' distances, now and whenever there are more of them.
  const cast = () => {
    const { width, height, halves } = blood.mould()
    texture?.destroy(); rough?.destroy(); rough = null
    texture = device.createTexture({ size: [width, height], format: 'r16float', usage: 6 })
    device.queue.writeTexture({ texture }, halves, { bytesPerRow: width * 2 }, [width, height])
    entries = [{ binding: 0, resource: { buffer: told } }, { binding: 1, resource: texture.createView() }, { binding: 2, resource: sampler }]
    alone = device.createBindGroup({ layout: first, entries })
  }
  cast()
  const sized = (w, h) => {
    if (rough?.width === w && rough.height === h) return
    rough?.destroy()
    rough = device.createTexture({ size: [w, h, LAYERS], format: 'rgba16float', usage: 20 })
    layers = Array.from({ length: LAYERS }, (_, i) => ({ view: rough.createView({ dimension: '2d', baseArrayLayer: i, arrayLayerCount: 1 }), loadOp: 'clear', storeOp: 'store' }))
    both = device.createBindGroup({ layout: second, entries: [...entries, { binding: 3, resource: rough.createView({ dimension: '2d-array' }) }] })
  }
  const canvas = behind.getContext('webgpu')
  canvas.configure({ device, format, alphaMode: 'opaque' })
  let lost = false
  device.lost.then(() => { lost = true })
  return {
    kind: 'WebGPU', get lost() { return lost }, cast,
    draw(look) {
      device.queue.writeBuffer(told, 0, look)
      sized(look[BANDS + 1], look[BANDS + 2])
      const run = device.createCommandEncoder()
      let p = run.beginRenderPass({ colorAttachments: layers })
      p.setPipeline(field); p.setBindGroup(0, alone); p.draw(3); p.end()
      p = run.beginRenderPass({ colorAttachments: [{ view: canvas.getCurrentTexture().createView(), loadOp: 'clear', storeOp: 'store' }] })
      p.setBindGroup(0, both)
      for (let i = 0; i < look[BANDS]; i++) {
        const [top, low, lights] = look.subarray(STRIPS + i * 3)
        // Blood and the browser can round the window's height to either side.
        const foot = Math.min(low, behind.height)
        if (foot <= top) continue
        p.setPipeline(back(lights)); p.setScissorRect(0, top, behind.width, foot - top); p.draw(3)
      }
      p.end()
      device.queue.submit([run.finish()])
    },
  }
}

function flat(blood, behind) {
  // A canvas that was asked for WebGPU can't be drawn on any other way.
  const canvas = behind.cloneNode(); behind.replaceWith(canvas)
  const ink = canvas.getContext('2d')
  let words
  const cast = () => {
    const { width, height, solid } = blood.letters()
    words = new OffscreenCanvas(width, height)
    const on = words.getContext('2d'), picture = on.createImageData(width, height)
    for (let i = 0; i < width * height; i++) picture.data.set([220, 31, 58, solid[i]], i * 4)
    on.putImageData(picture, 0, 0)
  }
  cast()
  return {
    kind: 'flat', lost: false, cast,
    draw(look) {
      const w = Math.round(look[0]), h = Math.round(look[1]), sharp = look[6]
      if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h }
      ink.fillStyle = '#090708'; ink.fillRect(0, 0, w, h)
      const [x, y, wide, tall] = look.subarray(40)
      ink.fillStyle = '#c81a33'; ink.beginPath(); ink.roundRect(x * sharp, y * sharp, wide * sharp, tall * sharp, 12 * sharp); ink.fill()
      for (let i = 0; i < 3; i++) {
        const [top, cw, ch, size] = look.subarray(16 + i * 4), k = size * sharp / 200
        ink.drawImage(words, 0, top, cw, ch, look[8] * sharp - 48 * k, look[28 + i * 4] * sharp - 48 * k, cw * k, ch * k)
      }
    },
  }
}
