// Scrolls into either end in many ways, and says which break the tube.
import { readFileSync } from 'node:fs'
const mod = await WebAssembly.compile(readFileSync(process.argv[2])), TOLD = 1052
const imports = {}; for (const i of WebAssembly.Module.imports(mod)) (imports[i.module] ??= {})[i.name] = () => 0
const ease = k => k < .5 ? 4 * k ** 3 : 1 - (2 - 2 * k) ** 3 / 2
async function run(name, w, h, path, { hz = 60, still = 0, view = 40, up = false } = {}) {
  const e = (await WebAssembly.instantiate(mod, imports)).exports; e._initialize?.()
  const hd = e.blood_alloc(4096, 16) >>> 0, at = e.blood_alloc(TOLD * 4, 16) >>> 0, fresh = e.blood_alloc(16, 16) >>> 0
  const room = 600 * h * 2 * 4, out = e.blood_alloc(room, 16) >>> 0
  const o = e.open_surface(w, h, still); let now = 1, worst = 0
  const to = y => e.step_surface(o, BigInt(Math.round(now * 1e9)), 100, 0, Math.round(y * 16), 0, hd, 64)
  e.step_surface(o, 1000000000n, 0, 0, 0, 0, hd, 64); if (view !== 40) e.page_show(o, view)
  const most = e.page_tall(o) - h, frame = () => { now += 1 / hz; if (!e.page_look(o, now, 1, at, TOLD)) throw Error('page_look had too little room'); const t = performance.now(); const n = e.page_bits(o, 600, h * 2, 2, out, room, fresh, 4); worst = Math.max(worst, performance.now() - t); return n }
  to(up ? most : 0); for (let i = 0; i < 4 * hz; i++) frame()
  let broke = 0, before = 0, lasts = 0
  for (let t = 0; t < 9; t += 1 / hz) { const y = Math.max(0, Math.min(most, path(t, most))); to(up ? most - y : y); const n = frame(); if (n && !before) broke++; before = n; if (n) lasts = t }
  return `${name.padEnd(46)} ${broke ? 'BREAKS x' + broke : 'holds'}${broke ? `  pieces gone by ${lasts.toFixed(1)} s, slowest paint ${worst.toFixed(1)} ms` : ''}`
}
const fling = (v, from = 0, k = 3.1) => (t, m) => from * m + v / k * (1 - Math.exp(-k * t))
const all = [
  ['hard fling down', 1280, 800, fling(16000)], ['hard fling up', 1280, 800, fling(16000), { up: true }],
  ['hard fling, 120 Hz', 1440, 900, fling(16000), { hz: 120 }], ['hard fling, 30 Hz', 1440, 900, fling(16000), { hz: 30 }],
  ['steady 5000 a second', 1280, 800, t => 5000 * t], ['steady 5000, docs', 1280, 800, (t, m) => m * .8 + 5000 * t, { view: 41 }],
  ['middling fling that just gets there', 1280, 800, fling(7000)], ['gentle 1500 a second', 1280, 800, t => 1500 * t],
  ['wheel notches of 100', 1280, 800, t => 100 * Math.floor(t / .12)], ['a jump, as with End', 1280, 800, (t, m) => t > .5 ? m : 0],
  ['a jump up, as with Home', 1280, 800, (t, m) => t > .5 ? m : 0, { up: true }],
  ...[.4, .6, 1].map(s => [`a link's smooth scroll, ${s} s`, 1280, 800, (t, m) => m * ease(Math.min(1, t / s)), { up: true }]),
  ['hard, but asked for less motion', 1280, 800, fling(16000), { still: 1 }], ['hard, on a phone', 375, 812, fling(30000)],
  ['up and down hard, again and again', 1280, 800, (t, m) => m * Math.abs((t / .4) % 2 - 1)],
]
for (const line of await Promise.all(all.map(a => run(...a)))) console.log(line)
