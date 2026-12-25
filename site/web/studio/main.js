// The Studio's page: the window's own host does the pointer, the text fields and what a screen reader is told.
// This adds what the Mac has in its menus, and plays the recording along with the Studio.
import { start } from './host.js'
import { module_of, film } from './render.js'

const $ = id => document.getElementById(id)
const surface = $('surface')
let send = null, shut = false

/** Keys the window's host leaves alone, by the numbers the Mac gives them. */
const KEYS = { ArrowUp: 63232, ArrowDown: 63233, ArrowLeft: 63234, ArrowRight: 63235, Delete: 63272, Home: 63273, End: 63275, Backspace: 127, Enter: 13 }
const mac = /Mac|iPhone|iPad/.test(navigator.platform)
export function driven(to) {
  send = to
  addEventListener('keydown', e => {
    if (!send || e.defaultPrevented || e.isComposing || e.target.closest?.('input,textarea')) return
    const cmd = mac ? e.metaKey : e.ctrlKey
    const mods = (cmd ? 1 : 0) | (e.shiftKey ? 2 : 0) | (e.altKey ? 4 : 0)
    if (cmd && 'zbd'.includes(e.key.toLowerCase()) && e.key.length === 1) {
      e.preventDefault()
      const k = e.key.toLowerCase()
      if (k === 'z') send(7, mods, 122)
      else order(k === 'b' ? 'split' : 'copy')
    } else if (KEYS[e.key] && !e.metaKey && !e.ctrlKey && !e.target.closest?.('button,[role=dialog]')) { e.preventDefault(); send(7, mods, KEYS[e.key]) }
  }, true)
  surface.addEventListener('contextmenu', e => {
    e.preventDefault()
    if (!send) return
    const box = surface.getBoundingClientRect(), { e: x, handle } = module_of()
    x.ask_surface(handle, e.clientX - box.left, e.clientY - box.top)
    send()
  })
  sized()
}
function order(what) {
  const { e, handle } = module_of(), b = new TextEncoder().encode(what), at = e.blood_alloc(b.length, 16) >>> 0
  new Uint8Array(e.memory.buffer, at, b.length).set(b)
  e.order_surface(handle, at, b.length)
  e.blood_free(at, b.length)
  send()
}
function sized() { const { e, handle } = module_of(); e.studio_scale(handle, Math.min(devicePixelRatio || 1, 3) * share) }

/** While it plays, a graphics card that can't keep up is given a smaller picture. Stood still, it is whole again. */
let share = 1, last = 0, frames = 0, late = 0
function paced(plays) {
  const now = performance.now(), took = now - last
  last = now
  if (!plays) {
    frames = late = 0
    if (share < 1) { share = 1; sized(); const { e, handle } = module_of(); e.studio_again(handle, 0); wake() }
    return
  }
  if (took > 200) return
  frames++
  if (took > 24) late++
  if (late >= 8 && share > 0.5) { share *= 0.75; sized(); frames = late = 0 } else if (frames >= 60) frames = late = 0
}
addEventListener('resize', () => { if (send) sized() })

// Each is fetched whole, since not every server lets a browser jump about in a file. It goes by way of memory: Chrome
// writes a big one that is taken as a blob to the disk, and fails when that is nearly full. One that didn't come is
// played from where it is.
const got = async path => {
  const r = await fetch(path)
  if (!r.ok) throw r.status
  return URL.createObjectURL(new Blob([await r.arrayBuffer()], { type: r.headers.get('content-type') ?? '' }))
}
const whole = path => got(path).catch(() => path)
const reelful = whole('studio/film.mp4'), words = whole('studio/say.m4a'), music = whole('studio/music.m4a')

/** The recording, played twice over so that a cut from one part of it to another has both at hand. */
const reels = [0, 1].map(k => ({ k, video: null, came: -1, at: -1, still: -1 }))
let arrived = false
reelful.then(url => { arrived = url.startsWith('blob:') })
/** Until the film is there, a still of about the same moment stands in for it. There is one for every two seconds. */
function still(r, to) {
  const n = Math.max(0, Math.min(26, Math.floor(to / 2)))
  if (arrived || r.came >= 0 || r.still === n) return
  r.still = n
  fetch(`studio/stills/${n}.jpg`).then(a => a.ok ? a.blob() : Promise.reject()).then(createImageBitmap).then(picture => {
    // The film may have come meanwhile, or the still of another moment have been asked for.
    if (!shut && film && r.came < 0 && r.still === n) { film.still(r.k, picture); again() }
    picture.close()
  }).catch(() => {})
}
/** Has what stands still drawn again. While it plays the next frame is on its way anyway. */
function again() {
  const { e, handle } = module_of()
  if (!e.studio_plays(handle)) { e.studio_again(handle, 0); wake() }
}
function reel(r) {
  if (r.video) return r.video
  const v = r.video = document.createElement('video')
  Object.assign(v, { muted: true, playsInline: true, preload: 'auto' })
  reelful.then(url => { v.src = url })
  const next = (_, m) => {
    if (shut) return
    r.came = m.mediaTime
    if (film) film.put(r.k, v)
    again()
    v.requestVideoFrameCallback(next)
  }
  v.requestVideoFrameCallback(next)
  return v
}
let raf = 0
const wake = () => { raf ||= requestAnimationFrame(() => { raf = 0; send?.() }) }
const SHAPES = ['default', 'pointer', 'text', 'ew-resize', 'ns-resize']
/** After every frame: puts the film where the Studio is, and goes along with it. */
export function followed() {
  const { e, handle } = module_of()
  const plays = !!e.studio_plays(handle), turns = reels.map(r => e.studio_turn(handle, r.k)), now = Math.max(...turns)
  const loud = e.studio_volume(handle)
  paced(plays)
  const shape = SHAPES[e.studio_shape(handle)]
  if (surface.style.cursor !== shape) surface.style.cursor = shape
  for (const r of reels) {
    // The second is only fetched once something wants it.
    if (!turns[r.k]) continue
    const v = reel(r), to = Math.min(e.studio_film(handle, r.k), (v.duration || 99) - 0.02), used = turns[r.k] === now
    const off = to - v.currentTime
    if (used) still(r, to)
    v.volume = Math.min(1, loud * loud)
    if (plays && used) {
      if (v.paused && v.readyState > 1) { v.muted = !touched; if (Math.abs(off) > 0.05) v.currentTime = to; v.play().catch(() => {}) }
      else if (Math.abs(off) > 0.25 && !v.seeking) v.currentTime = to
      else v.playbackRate = Math.abs(off) > 0.02 ? Math.max(0.7, Math.min(1.4, 1 + off * 2)) : 1
    } else {
      if (!v.paused) v.pause()
      if (used && !v.seeking && Math.abs(to - r.at) > 0.004) { r.at = to; v.currentTime = to }
      if (!used) r.at = -1
    }
    if (plays) r.at = -1
  }
  said(plays, e.studio_says(handle), loud * loud * e.studio_voice(handle) / 2)
  scored(plays, e.studio_music(handle), loud * loud * e.studio_score(handle))
  const n = e.studio_link(handle, paper ||= e.blood_alloc(1024, 16) >>> 0, 1024)
  if (n) open(new TextDecoder().decode(new Uint8Array(e.memory.buffer, paper, n)), '_blank', 'noopener')
}
let paper = 0
const sounds = []
/** The narration and the music, which go along with the video in the same way. */
const said = alongside(words), scored = alongside(music)
function alongside(file) {
  let a = null
  return (plays, at, loud) => {
    if (!plays || at < 0) { if (a && !a.paused) a.pause(); return }
    if (!touched) return
    if (!a) { a = new Audio(); sounds.push(a); file.then(url => { a.src = url }) }
    if (a.readyState < 1) return
    a.volume = Math.min(1, loud)
    if (a.ended && at > a.duration - 0.1) return
    if (Math.abs(a.currentTime - at) > 0.15 && !a.seeking) a.currentTime = at
    if (a.paused) a.play().catch(() => {})
  }
}
// A browser lets a page be heard once somebody has done something on it.
let touched = false
addEventListener('pointerdown', () => { touched = true }, true)
addEventListener('keydown', () => { touched = true }, true)

const why = { gpu: 'The Studio needs a browser with WebGPU, such as a recent Chrome, Edge or Safari on a computer.', lost: 'The graphics card stopped. Load the page again to go on.' }
/** Says why there is no Studio, whether it never opened or has stopped since, and stops all that was playing. */
export function failed(err) {
  console.error(err)
  if (shut) return
  shut = true
  send = null
  if (/HTTP 404/.test(err?.message) && missed()) return
  for (const m of [...reels.map(r => r.video), ...sounds]) m?.pause()
  $('why').firstChild.data = why[err?.message] ?? (document.body.classList.contains('open') ? 'The Studio stopped. Load the page again to go on.' : 'The Studio couldn’t open here. Load the page again to try once more.')
  $('home').hidden = false
  document.body.classList.replace('open', 'shut') || document.body.classList.add('shut')
}
start({ captureScroll: true }).then(() => { if (!shut) { document.body.classList.add('open'); complete() } }, failed)
