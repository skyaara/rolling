// Draws the liquid with WebGL 2, for browsers that have no WebGPU. The shader is the same one, from Blood: tools/webgl.sh
// writes it out as these files. Two things are different here: a window's first row is its lowest, and the light on the
// cards has a context of its own, as one can't draw on two canvases.
const BANDS = 984, LAYERS = 4

export async function poured(blood, behind, shine, cardsIn) {
  const read = name => fetch(`webgl/${name}.glsl`).then(r => { if (!r.ok) throw Error(`no ${name}.glsl`); return r.text() })
  const [corner, field, behind_, pane, gleams] = await Promise.all(['corner', 'field', 'behind', 'pane', 'gleams_alone'].map(read))
  const main = context(behind, false), glass = context(shine, true), { gl } = main
  // Four pictures of numbers finer than bytes, drawn at once: without that there is no metal.
  if (!gl.getExtension('EXT_color_buffer_float') && !gl.getExtension('EXT_color_buffer_half_float')) throw Error('no WebGL for it here')

  // One that has all of the lights in it does for every strip of the window. With one to each set of them, as WebGPU
  // has, the page would stand still while the next is made ready.
  const first = main.program(corner, field), wall = main.program(corner, upright(behind_)), panes = glass.program(pane, upright(gleams))
  await Promise.all([first, wall, panes].map(p => p.whole()))

  let mould = null, rough = null, frame = null, wide = 0, tall = 0
  const texture = (kind, unit) => {
    const made = gl.createTexture()
    gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(kind, made)
    for (const [what, how] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(kind, what, how)
    return made
  }
  const cast = () => {
    const { width, height, halves } = blood.mould()
    gl.deleteTexture(mould); mould = texture(gl.TEXTURE_2D, 0)
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 2)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.R16F, width, height, 0, gl.RED, gl.HALF_FLOAT, halves)
  }
  cast()
  const sized = (w, h) => {
    if (w === wide && h === tall) return
    wide = w; tall = h
    gl.deleteTexture(rough); gl.deleteFramebuffer(frame)
    rough = texture(gl.TEXTURE_2D_ARRAY, 1)
    gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.RGBA16F, w, h, LAYERS)
    frame = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, frame)
    for (let i = 0; i < LAYERS; i++) gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0 + i, rough, 0, i)
    gl.drawBuffers([0, 1, 2, 3].map(i => gl.COLOR_ATTACHMENT0 + i))
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw Error('no WebGL for it here')
  }
  // The first pass. What it draws on is not read from meanwhile, which it would seem to be.
  const roughly = () => {
    gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D_ARRAY, null)
    gl.bindFramebuffer(gl.FRAMEBUFFER, frame); gl.viewport(0, 0, wide, tall)
    first.use(); gl.drawArrays(gl.TRIANGLES, 0, 3)
    gl.bindTexture(gl.TEXTURE_2D_ARRAY, rough); gl.bindFramebuffer(gl.FRAMEBUFFER, null)
  }
  let before = '', took = 0, asked = null
  sized(2, 2)
  // Each is drawn with once, where nobody sees it, as a card only gets a shader ready then. The lights wait for that.
  main.tell(new Float32Array(blood.told)); glass.tell(new Float32Array(blood.told))
  roughly()
  wall.use(2); gl.drawArrays(gl.TRIANGLES, 0, 3)
  glass.gl.viewport(0, 0, 1, 1); panes.use(1); glass.gl.drawArrays(glass.gl.TRIANGLES, 0, 3)
  for (const on of [gl, glass.gl]) {
    const sync = on.fenceSync(on.SYNC_GPU_COMMANDS_COMPLETE, 0); on.flush()
    while (on.getSyncParameter(sync, on.SYNC_STATUS) !== on.SIGNALED && !on.isContextLost()) await new Promise(r => setTimeout(r, 16))
    on.deleteSync(sync)
  }

  return {
    kind: 'WebGL', cast,
    get lost() { return gl.isContextLost() || glass.gl.isContextLost() },
    // Told once.
    get took() { const last = took; took = 0; return last },
    draw(look) {
      if (this.lost) return
      main.tell(look); sized(look[BANDS + 1], look[BANDS + 2])
      roughly()
      const w = behind.width, h = behind.height
      gl.viewport(0, 0, w, h)
      wall.use(h); gl.drawArrays(gl.TRIANGLES, 0, 3)
      const { now, cards } = cardsIn(look, shine)
      if (now !== before) {
        before = now
        const on = glass.gl
        glass.tell(look); on.viewport(0, 0, shine.width, shine.height)
        on.disable(on.SCISSOR_TEST); on.clearColor(0, 0, 0, 0); on.clear(on.COLOR_BUFFER_BIT); on.enable(on.SCISSOR_TEST)
        for (const [i, left, top, w, h] of cards) { panes.use(shine.height, i); on.scissor(left, shine.height - top - h, w, h); on.drawArrays(on.TRIANGLES, 0, 3) }
      }
      // How long the card takes is only told by asking whether it is done, which is at the next picture at the soonest.
      if (asked && gl.getSyncParameter(asked.sync, gl.SYNC_STATUS) === gl.SIGNALED) { took = Math.max(1, performance.now() - asked.since - 17); gl.deleteSync(asked.sync); asked = null }
      if (!asked) { asked = { sync: gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0), since: performance.now() }; gl.flush() }
    },
  }
}

// Turned the right way up, as a window's lowest row is the first here.
const upright = code => code.replaceAll('gl_FragCoord', 'upright_()').replace('void main()', 'uniform float high_;\nvec4 upright_() { return vec4(gl_FragCoord.x, high_ - gl_FragCoord.y, gl_FragCoord.zw); }\nvoid main()')

function context(canvas, alpha) {
  // Not one that is worked out without a graphics card, which would take the page with it: flat is better then.
  const gl = canvas.getContext('webgl2', { failIfMajorPerformanceCaveat: true, alpha, antialias: false, depth: false, stencil: false, powerPreference: 'high-performance' })
  if (!gl) throw Error('no WebGL here')
  const late = gl.getExtension('KHR_parallel_shader_compile'), told = gl.createBuffer()
  gl.bindBufferBase(gl.UNIFORM_BUFFER, 0, told)
  return {
    gl,
    tell(look) { gl.bufferData(gl.UNIFORM_BUFFER, look, gl.DYNAMIC_DRAW) },
    program(corners, paint) {
      const p = gl.createProgram(), parts = [[gl.VERTEX_SHADER, corners], [gl.FRAGMENT_SHADER, paint]].map(([kind, code]) => { const s = gl.createShader(kind); gl.shaderSource(s, code); gl.compileShader(s); gl.attachShader(p, s); return s })
      gl.linkProgram(p)
      let made = false, places = null
      const done = () => made || (made = !late || gl.getProgramParameter(p, late.COMPLETION_STATUS_KHR))
      const known = () => {
        if (places) return places
        if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw Error(parts.map(s => gl.getShaderInfoLog(s)).join('\n') || gl.getProgramInfoLog(p) || 'the shader was refused')
        gl.useProgram(p)
        const block = gl.getUniformBlockIndex(p, 'Told')
        if (block !== gl.INVALID_INDEX) gl.uniformBlockBinding(p, block, 0)
        for (const [name, unit] of [['mould', 0], ['rough', 1]]) gl.uniform1i(gl.getUniformLocation(p, name), unit)
        return places = { high: gl.getUniformLocation(p, 'high_'), first: gl.getUniformLocation(p, 'naga_vs_first_instance') }
      }
      return {
        ready: done,
        async whole() { while (!done()) await new Promise(r => setTimeout(r, 30)); known() },
        use(high = 0, instance = 0) { const at = known(); gl.useProgram(p); if (at.high) gl.uniform1f(at.high, high); if (at.first) gl.uniform1ui(at.first, instance) },
      }
    },
  }
}
