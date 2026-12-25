// Runs the page without a browser, over many windows and ways of getting there, and says how the bulbs went.
import { readFileSync } from 'node:fs'
const bytes = readFileSync(process.argv[2]), TOLD = 1052, B = 528
const stub = new Proxy({}, { get: () => new Proxy({}, { get: () => () => 0 }) })
const mod = await WebAssembly.compile(bytes)
const imports = {}; for (const i of WebAssembly.Module.imports(mod)) (imports[i.module] ??= {})[i.name] = () => 0
const show = process.argv[3] === 'show'
let miss = 0, all = 0, first = []
for (const [w, h] of [[1440, 900], [1920, 1080], [1100, 800], [900, 1200], [375, 812]]) {
  const e = (await WebAssembly.instantiate(mod, imports)).exports; e._initialize?.()
  const hd = e.blood_alloc(4096, 16) >>> 0, at = e.blood_alloc(TOLD * 4, 16) >>> 0
  const o = e.open_surface(w, h, 0); let now = 1
  const step = (k, a) => e.step_surface(o, BigInt(Math.round(now * 1e9)), k, 0, a, 0, hd, 64)
  step(0, 0)
  const tall = e.page_tall(o) - h
  const frame = f => { now += f; if (!e.page_look(o, now, 1, at, TOLD)) throw Error('page_look had too little room'); return new Float32Array(e.memory.buffer, at, TOLD) }
  for (let i = 0; i < 240; i++) frame(1 / 60)
  // How far down the page the bulbs are, so that it can stop with them in sight.
  step(100, 0); const down = frame(1 / 60)[B + 1]
  for (let n = 0; n < 24; n++) {
    // Up, and down again: at once, or at one of several paces, at one of several frame rates.
    step(100, 0); for (let i = 0; i < 90 + n * 7; i++) frame(1 / 60)
    const f = [1 / 60, 1 / 120, 1 / 30][n % 3], pace = [0, 0.6, 1.5, 3][n % 4]; const to = Math.min(tall, down - h * (0.35 + (n % 5) * 0.05))
    let lit = -1, loose = -1, crash = -1, turns = 0, was = 1, reach = [], t = 0, most = 0
    for (; t < 14; t += f) {
      step(100, Math.round(16 * to * (pace ? Math.min(1, t / pace) : 1)))
      const l = frame(f), hook = l[B + 4], x = l[B] - hook
      if (lit < 0 && l[B + 2] > 0.5) lit = t
      if (loose < 0 && l[B + 16 + 3] >= 0) loose = t
      if (loose >= 0 && crash < 0) { const side = Math.sign(l[B + 16] - l[B + 20]); if (side && side !== was) { if (was) turns++; was = side } }
      if (crash < 0 && l[B + 8 + 3] === 0) crash = t
      if (crash >= 0) { most = Math.max(most, Math.abs(x)); const s = Math.floor(t - crash); reach[s] = Math.max(reach[s] ?? 0, Math.abs(x)) }
    }
    all++; if (crash < 0 || turns > 1) { miss++; if (miss < 6) console.log('missed', { w, h, n, crash, turns }) }
    first.push([lit, loose, crash])
    if (n < 2) console.log(w + 'x' + h, { lit: +lit.toFixed(2), falls: +loose.toFixed(2), crash: +crash.toFixed(2), left: reach.map(r => Math.round(r)).join(' ') })
  }
}
console.log({ all, missedFirstSwing: miss })
if (miss) process.exitCode = 1
