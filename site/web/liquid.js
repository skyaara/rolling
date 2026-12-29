// Draws the liquid with WebGPU, with WebGL without that (webgl.js), or the headings flat without either. What to draw, and with which of the lights
// in each strip of the window, is Blood's to say (look.blood, bands.blood), and so is the shader (shader.blood).
const BANDS = 984, STRIPS = 988, EVERY = 15, LAYERS = 4, LAMPS = 488, CARDS = 44, MORE = 1036, TUBE = 12
// Of the boxes that light falls on, the one that is none: the footer. After it comes the button by the tube.
const FOOTER = 13, BOXES = 15

export async function liquid(blood, behind, shine, plain = false) {
  shine.hidden = plain
  if (plain) return flat(blood, behind)
  try { return await poured(blood, behind, shine) } catch (err) { console.info('Without WebGPU:', err.message) }
  // A canvas that was asked for one can't be drawn on any other way.
  const [back, over] = [behind, shine].map(anew)
  try { return await (await import('./webgl.js')).poured(blood, back, over, cardsIn) }
  catch (err) { console.info('The headings are drawn flat:', err.message); over.hidden = true; return flat(blood, back) }
}
const anew = canvas => { const other = canvas.cloneNode(); canvas.replaceWith(other); return other }

// Where the cards are that the lights shine on, in the pixels of `shine`, and what that and the lights come to: it is the
// same from one picture to the next unless the page moves or a light does, and is then left as it is.
function cardsIn(look, shine) {
  const sharp = look[6], cards = [...look.subarray(CARDS, CARDS + 40), ...look.subarray(MORE, MORE + 20)], at = []
  // Only the lamps that are lit: the bulbs always swing, but mostly in the dark.
  const lit = [0, 1, 2, 3].map(i => look.subarray(LAMPS + i * 8, LAMPS + i * 8 + 8)).map(lamp => lamp[2] > 0 ? lamp.join() : '')
  // The tube goes down the page with it, and a little brighter or not makes no difference.
  const [far, top, foot, glows] = look.subarray(TUBE, TUBE + 4), tube = far > 0 ? [far, top, foot, Math.round(glows * 100)] : []
  cards.fill(0, FOOTER * 4, FOOTER * 4 + 4)
  for (let i = 0; i < BOXES; i++) {
    const [x, y, w, h] = cards.slice(i * 4), left = Math.max(0, Math.floor(x * sharp)), top = Math.max(0, Math.floor(y * sharp))
    const right = Math.min(shine.width, Math.ceil((x + w) * sharp)), foot = Math.min(shine.height, Math.ceil((y + h) * sharp))
    if (h <= 0 || right <= left || foot <= top) continue
    // On the docs' pages one card is told of twice.
    if (i && x === cards[0] && y === cards[1] && w === cards[2] && h === cards[3]) continue
    at.push([i, left, top, right - left, foot - top])
  }
  return { now: [shine.width, shine.height, ...cards, ...lit, ...tube].join(), cards: at }
}

async function poured(blood, behind, shine) {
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
  const pipe = (layout, entryPoint, targets, constants, corners = 'corner') => device.createRenderPipelineAsync({
    layout: device.createPipelineLayout({ bindGroupLayouts: [layout] }),
    vertex: { module, entryPoint: corners }, fragment: { module, entryPoint, targets, constants },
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
  const [field, every, gleams] = await Promise.all([
    pipe(first, 'field', Array(LAYERS).fill({ format: 'rgba16float' })),
    pipe(second, 'behind', [{ format }]),
    pipe(second, 'gleams', [{ format }], undefined, 'pane'),
  ])
  backs.set(EVERY, every)
  const told = device.createBuffer({ size: blood.told * 4, usage: 72 })
  const sampler = device.createSampler({ magFilter: 'linear', minFilter: 'linear' })
  let texture = null, entries = [], alone = null, rough = null, layers = [], both = null
  // What there was to light when the cards were last lit.
  let before = ''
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
    before = ''
  }
  const canvas = behind.getContext('webgpu')
  canvas.configure({ device, format, alphaMode: 'opaque' })
  // What the lights do on the cards, over them.
  const glass = shine.getContext('webgpu')
  glass.configure({ device, format, alphaMode: 'premultiplied' })
  const panes = (run, look) => {
    const { now, cards } = cardsIn(look, shine)
    if (now === before) return
    before = now
    const p = run.beginRenderPass({ colorAttachments: [{ view: glass.getCurrentTexture().createView(), loadOp: 'clear', storeOp: 'store' }] })
    p.setPipeline(gleams); p.setBindGroup(0, both)
    for (const [i, ...box] of cards) { p.setScissorRect(...box); p.draw(3, 1, 0, i) }
    p.end()
  }
  // A graphics card only gets a shader ready the first time it draws with it. So all three are drawn with once, where
  // nobody sees it, and the lights wait for that: or the words would flash by themselves, with the metal behind them.
  const unseen = device.createTexture({ size: [1, 1], format, usage: 16 }), warm = device.createCommandEncoder()
  sized(1, 1)
  for (const [pipeline, group, attached] of [[field, alone, layers], [every, both], [gleams, both]]) {
    const p = warm.beginRenderPass({ colorAttachments: attached ?? [{ view: unseen.createView(), loadOp: 'clear', storeOp: 'store' }] })
    p.setPipeline(pipeline); p.setBindGroup(0, group); p.draw(3); p.end()
  }
  device.queue.submit([warm.finish()])
  await device.queue.onSubmittedWorkDone()
  unseen.destroy()
  // How soon the browser says that the card is done, with nothing to do. One that only looks now and then can't be gone by.
  let soon = 1000
  for (let i = 0; i < 2; i++) { const since = performance.now(); device.queue.submit([]); await device.queue.onSubmittedWorkDone(); soon = Math.min(soon, performance.now() - since) }
  // How long the card took over the last picture it was done with, and how many it still has to do.
  let took = 0, waiting = 0
  let lost = false
  device.lost.then(() => { lost = true })
  return {
    kind: 'WebGPU', get lost() { return lost }, cast,
    // Told once.
    get took() { const last = took; took = 0; return last },
    // More pictures than this would only wait for the card, and the page would be shown later and later.
    get busy() { return waiting > 1 && soon < 30 && !lost },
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
      panes(run, look)
      device.queue.submit([run.finish()])
      waiting++
      const since = performance.now()
      device.queue.onSubmittedWorkDone().then(() => { took = performance.now() - since; waiting-- }, () => { waiting-- })
    },
  }
}

function flat(blood, behind) {
  const canvas = anew(behind)
  const ink = canvas.getContext('2d')
  let words, before = ''
  const cast = () => {
    before = ''
    const { width, height, solid } = blood.letters()
    words = new OffscreenCanvas(width, height)
    const on = words.getContext('2d'), picture = on.createImageData(width, height)
    for (let i = 0; i < width * height; i++) picture.data.set([220, 31, 58, solid[i]], i * 4)
    on.putImageData(picture, 0, 0)
  }
  cast()
  return {
    kind: 'flat', lost: false, took: 0, cast,
    draw(look) {
      const w = Math.round(look[0]), h = Math.round(look[1]), sharp = look[6]
      // Nothing here moves but with the page. A canvas that was given a size is empty.
      const now = [w, h, sharp, look[8], ...look.subarray(16, 44)].join()
      if (now === before && canvas.width === w && canvas.height === h) return
      before = now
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
