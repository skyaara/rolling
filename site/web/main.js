// Runs the page. What is on it, where, and what a press means is all in Blood (surface.wasm); this
// hands it what the browser knows and shows what comes back.
import { EV } from './ui/abi.js'
import { openWindow } from './ui/window.js'
import { load, renderer } from './ui/render.js'
import { semantics, ensureOverlayCanvases, ensureHostStyle } from './ui/host.js'
import { liquid } from './liquid.js'

const SCROLLED = 100, TOOK = 101, TOLD = 1056, TUBE = 12
// The pictures by their numbers, after the clips: the icon twice, and then these, past them an arrow each, and
// then the dots under each link that leads to another site.
const SIGN = 19, ICON = 20, MARKS = ['claude', 'codex', 'opencode', 'grok', 'cursor', 'github', 'x']
const picture = id => id <= ICON ? 'mark.png' : id >= 58 ? 'marks/dots.svg' : `marks/${MARKS[id - ICON - 1] ?? 'arrow'}.svg`
const HOME = 40, PLAIN = 7, TITLE = 8
const el = id => document.getElementById(id)
const page = el('page'), access = el('access'), back = el('back'), labels = el('labels'), clips = el('clips')
const still = matchMedia('(prefers-reduced-motion: reduce)')
// A finger, and so a phone or a tablet.
const touch = matchMedia('(hover: none) and (pointer: coarse)').matches

async function run() {
  // Nothing on this page lies over the rest of it, and two more layers as large as the window would each cost as much as
  // any other, so there are none.
  const { overlayBack, overlayLabels, accessOverlay } = ensureOverlayCanvases(page, access)
  overlayBack.remove(); overlayLabels.remove()
  ensureHostStyle()
  // The page can do without its own font, and does not wait long for it.
  const face = document.fonts.load('15px OpenMono').catch(() => {}), lettered = Promise.race([face, new Promise(done => setTimeout(done, 2500))])
  // Compiled as it comes, where the server says what it is.
  const compiled = WebAssembly.instantiateStreaming(load('surface.wasm'), {}).catch(async () => WebAssembly.instantiate(await (await load('surface.wasm')).arrayBuffer(), {}))
  const [made, [, draw]] = await Promise.all([compiled, renderer(back, fail), lettered])
  const ui = await openWindow(made, document.documentElement.clientWidth, innerHeight, still.matches)
  const { exports: e, handle } = ui
  // Room in Blood's memory, and what a call left there.
  const from = (n, Kind, call) => {
    const long = n * Kind.BYTES_PER_ELEMENT, at = e.blood_alloc(long, 16) >>> 0
    try { call(at, n); return new Kind(e.memory.buffer, at, n).slice() } finally { e.blood_free(at, long) }
  }
  const blood = {
    mould() {
      let n = 0
      const [width] = from(1, Uint32Array, across => { n = e.page_mould(handle, 0, 0, across) })
      const halves = from(n, Uint16Array, (at, n) => from(1, Uint32Array, across => e.page_mould(handle, at, n, across)))
      return { width, height: n / width, halves }
    },
    letters() {
      const { width, height } = blood.mould()
      return { width, height, solid: from(width * height, Uint8Array, (at, n) => e.page_letters(handle, at, n)) }
    },
    words: what => new TextDecoder().decode(from(e.page_words(handle, what, 0, 0), Uint8Array, (at, n) => e.page_words(handle, what, at, n))),
    many: () => e.page_mould(handle, 0, 0, fresh),
    told: TOLD,
  }
  // /layers has this page in a frame, and draws it taken apart from the same numbers.
  const apart = globalThis.frameElement?.shown
  let drew = false
  let metal = await liquid(blood, el('behind'), el('shine')), poured = 1
  // A graphics card can go away while the page is open. The headings are poured again, or drawn flat if that keeps on.
  const repour = async () => {
    const next = await liquid(blood, el('behind'), el('shine'), poured++ > 2)
    // It may have canvases of its own now.
    sharpen()
    // Another page may have been opened meanwhile, with a heading of its own.
    next.cast(); metal = next; scrolled = -1
  }
  const told = e.blood_alloc(TOLD * 4, 16) >>> 0
  new Float32Array(e.memory.buffer, told, TOLD).fill(0)

  // The whole page flashes with the streetlight while it starts, and is dark until then. Where the headings are drawn
  // flat there is none.
  let seen = 0
  page.style.opacity = 0
  function light(now) {
    const much = metal && metal.kind !== 'flat' ? e.page_seen(handle, now) : 1
    if (much === seen) return
    seen = much
    page.style.opacity = much < 1 ? much : ''
  }

  // The scrollbar is painted in Blood, pixel by pixel, and only shown here. So is its light on the cards where there is no
  // metal, and for /layers. Else that is the graphics card's to do, with the rest of the light on them.
  const painting = (canvas, call) => {
    const on = canvas.getContext('2d')
    let at = 0, room = 0
    return {
      size(w, h) {
        if (canvas.width === w && canvas.height === h) return
        if (room) e.blood_free(at, room)
        canvas.width = w; canvas.height = h; room = w * h * 4; at = e.blood_alloc(room, 16) >>> 0
        // What was in that room before is anyone's guess.
        new Uint8Array(e.memory.buffer, at, room).fill(0)
      },
      draw() {
        const now = call(canvas, at, room)
        if (now === 2) this.size(Math.round(300 * scale), Math.round(height * scale))
        else if (now) on.putImageData(new ImageData(new Uint8ClampedArray(e.memory.buffer, at, room), canvas.width, canvas.height), 0, 0, ...(now.length ? now : [0, 0, canvas.width, canvas.height]))
      },
    }
  }
  const neon = painting(el('neon'), (c, at, room) => e.page_neon(handle, c.width, c.height, scale, at, room))
  // It is painted when it changes, and goes down the page without that. What is above it and below it is its glow.
  const ROUND = 34
  let slid = ''
  function slide() {
    const [, top, foot] = new Float32Array(e.memory.buffer, told + TUBE * 4, 3), tall = foot - top + ROUND * 2
    neon.size(Math.round(44 * scale), Math.round(tall * scale)); neon.draw()
    const now = `height:${tall}px;transform:translateY(${Math.round((top - ROUND) * scale) / scale}px)`
    if (now !== slid) el('neon').style.cssText = slid = now
  }
  const cast = painting(el('cast'), (c, at, room) => e.page_cast(handle, c.height, at, room))
  // What flies off it when it breaks, for which there is only room made once it has. Only what is new is shown.
  const fresh = e.blood_alloc(16, 16) >>> 0
  const bits = painting(el('bits'), (c, at, room) => {
    const now = e.page_bits(handle, c.width, c.height, scale, at, room, fresh, 4)
    return now === 1 ? [...new Uint32Array(e.memory.buffer, fresh, 4)] : now
  })

  const ink = labels.getContext('2d')
  let width = 0, height = 0, scale = 1, sharp = 1, due = true, wake = 0, byPointer = false, down = null, sync = null, again = 0
  function send(kind = 0, mods = 0, a = 0, b = 0) {
    drew = true
    const frame = ui.step(performance.now(), kind, mods, a, b)
    frame.pointerFocus = byPointer
    draw(frame, width, height, scale, { baseInk: ink, showShapes: true, showLabels: true })
    sync(frame, kind === EV.down)
    place(frame.surfaces)
    clearTimeout(wake)
    due = frame.wakeup.kind === 'now'
    if (frame.wakeup.kind === 'at') wake = setTimeout(() => { due = true }, Math.max(0, frame.wakeup.deadline - performance.now()))
    const asked = e.page_asked(handle)
    if (asked) act(asked)
    return frame
  }

  const doing = [
    what => scrollTo({ top: e.page_goes(handle, what), behavior: still.matches ? 'auto' : 'smooth' }),
    what => window.open(blood.words(what), '_blank', 'noopener'),
    what => navigator.clipboard.writeText(blood.words(what)).then(() => {
      send(TOOK, 0, what); clearTimeout(again); again = setTimeout(() => send(TOOK, 0, 0), 2000)
    }, () => prompt('Copy this', blood.words(what))),
    what => { if (what === shown) return scrollTo({ top: 0, behavior: still.matches ? 'auto' : 'smooth' }); history.pushState(null, '', what === HOME ? location.pathname + location.search : '#' + blood.words(what)); show() },
  ]
  const act = what => doing[e.page_does(what)](what)

  // Which page it is goes by the end of the address, so that each has one of its own and Back works.
  const article = document.querySelector('article'), first = article.innerHTML
  let shown = HOME, tall = 0
  const grown = () => { tall = e.page_tall(handle); document.body.style.height = `${tall}px` }
  function show() {
    const what = [1, 2, 3, 4].map(i => HOME + i).find(what => '#' + blood.words(what) === location.hash) ?? HOME
    if (what === shown || over) return
    shown = what
    if (e.page_show(handle, what)) metal?.cast()
    document.title = blood.words(TITLE)
    if (what === HOME) { article.innerHTML = first; keyboard(false) }
    else article.replaceChildren(Object.assign(document.createElement('pre'), { textContent: blood.words(PLAIN) }))
    grown()
    scrollTo({ top: 0, behavior: 'instant' })
    scrolled = -1
  }
  addEventListener('popstate', () => show())

  // The clips are the browser's to play. Blood says where they go, and only those in sight run. One is only
  // asked for when it is in sight, and once the page has moved, when it is less than a window away.
  const films = new Map()
  function place(surfaces) {
    const seen = new Set(), early = scrollY > 0 ? height : 0
    for (const s of surfaces) {
      let v = films.get(s.slotId)
      if (!v) {
        v = document.createElement('div')
        const film = s.slotId >= SIGN ? Object.assign(new Image(), { src: picture(s.slotId), alt: '' }) : Object.assign(document.createElement('video'), { muted: true, loop: true, playsInline: true, preload: 'none' })
        v.append(film); (s.slotId >= SIGN ? el('marks') : clips).append(v); films.set(s.slotId, v)
      }
      const [x, y, w, h] = s.rect, film = v.firstChild
      // Only what is new is said, as most of them are only moved, and all of them at each step of the page.
      const at = `translate(${x}px,${y}px)`, wide = `${w}px`, high = `${h}px`
      if (v.at !== at) v.style.transform = v.at = at
      if (v.wide !== wide) v.style.width = v.wide = wide
      if (v.high !== high) v.style.height = v.high = high
      if (v.away) { v.style.display = ''; v.away = false }
      if (s.slotId < SIGN && !film.poster && y < height + early && y + h > -early) {
        film.poster = `clips/${s.slotId - 1}.jpg`; film.src = `clips/${s.slotId - 1}.mp4`
        if (!still.matches) film.preload = 'auto'
      }
      if (y < height && y + h > 0) { seen.add(s.slotId); if (film.paused && film.src && !still.matches && s.slotId < SIGN) film.play().catch(() => {}) }
    }
    for (const [id, v] of films) if (!seen.has(id) && !v.away) { v.style.display = 'none'; v.away = true; v.firstChild.pause?.() }
  }

  // A phone's own bars come and go as the page is scrolled, and the window with them. To be laid out and given new
  // canvases at each step of that would be seen, so there the page is as tall as the window gets, and the last of it is
  // behind the bars while they are there.
  const probe = document.body.appendChild(Object.assign(document.createElement('div'), { id: 'probe' }))
  const high = () => touch ? Math.max(innerHeight, probe.offsetHeight) : innerHeight
  const other = () => width !== document.documentElement.clientWidth || height !== high()
  // How far the page is moved up from there, to have its foot over the bars at the very end.
  let lift = 0
  function lifted(now) {
    if (now === lift) return
    lift = now
    for (const c of [page, el('behind')]) c.style.transform = lift ? `translateY(${-lift}px)` : ''
  }
  function resize() {
    if (over) return
    document.documentElement.classList.toggle('neon', document.documentElement.clientWidth >= 700)
    // A phone says it is wider than it is while something on the page is too wide for it.
    width = document.documentElement.clientWidth; height = high(); scale = Math.min(devicePixelRatio || 1, 3)
    for (const c of [page, el('behind')]) c.style.height = `${height}px`
    // By name as well: without WebGPU the first is another than the page came with.
    for (const c of [el('back'), labels]) { c.width = Math.round(width * scale); c.height = Math.round(height * scale) }
    if (el('bits').width) bits.size(Math.round(300 * scale), Math.round(height * scale))
    send(EV.resize, 0, Math.round(width * 16), Math.round(height * 16))
    sharpen()
    grown()
    scrolled = -1
  }
  // How finely the metal is drawn goes by the size of the window, and by how the graphics card keeps up: see pace.blood.
  function sharpen() {
    sharp = e.page_sharp(handle, scale, touch ? 1 : 0)
    // By name: without WebGPU this is no longer the canvas the page came with.
    // Being given even the size it has would empty one, and what shines on the cards is only drawn as it changes.
    const w = Math.round(width * sharp), h = Math.round(height * sharp)
    for (const c of [el('behind'), el('shine')]) if (c.width !== w || c.height !== h) { c.width = w; c.height = h }
  }
  let scrolled = -1
  // Its letters are shown as soon as they are here, if that is later.
  face.then(() => { due = true })
  sync = semantics(access, accessOverlay, send, () => false, () => byPointer)
  show()
  resize()
  // Pinching in changes what some browsers say the window is, but not the page.
  const pinched = () => (globalThis.visualViewport?.scale ?? 1) > 1.01
  addEventListener('resize', () => { if (!pinched() && (!touch || other())) resize() })
  // A window that is moved to another screen can stay as large as it was, and only have finer pixels.
  const finer = () => matchMedia(`(resolution: ${devicePixelRatio}dppx)`).addEventListener('change', () => { resize(); finer() }, { once: true })
  finer()
  globalThis.visualViewport?.addEventListener('resize', () => { if (!pinched() && other()) resize() })

  const at = ev => [Math.round(ev.clientX * 16), Math.round((ev.clientY + lift) * 16)]
  // The scrollbar is Blood's too: it says where a press on it, or a drag, takes the page.
  const tube = (what, ev) => {
    const to = ev.pointerType !== 'touch' ? e.page_tube(handle, what, ev.clientX, ev.clientY) : -1
    if (to >= 0) scrollTo({ top: to, behavior: 'instant' })
    return to >= 0
  }
  page.addEventListener('pointerdown', ev => { byPointer = true; if (ev.button || !ev.isPrimary) return; if (tube(1, ev)) return page.setPointerCapture(ev.pointerId); down = ev.pointerId; send(EV.down, 0, ...at(ev)) })
  addEventListener('pointerup', ev => { tube(2, ev); if (ev.pointerId !== down) return; down = null; send(EV.up, 0, ...at(ev)); if (ev.pointerType === 'touch') send(EV.move, 0, -16, -16) })
  addEventListener('pointercancel', ev => { tube(2, ev); if (ev.pointerId === down) { down = null; send(EV.blur) } })
  addEventListener('pointermove', ev => { if (tube(0, ev)) return; if (ev.pointerType !== 'touch') send(EV.move, 0, ...at(ev)) })
  document.documentElement.addEventListener('pointerleave', () => send(EV.move, 0, -16, -16))
  addEventListener('keydown', () => { byPointer = false }, true)
  // Only what is in sight can have the keyboard, so past the last button Tab goes on down the page to
  // the next, and past the first one back up.
  const next = () => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))
  const buttons = () => [...access.querySelectorAll('button')].filter(b => b.offsetWidth)
  const name = b => `${b.getAttribute('aria-label') || b.textContent} ${Math.round(b.getBoundingClientRect().top + scrollY)}`
  addEventListener('keydown', async ev => {
    if (ev.key !== 'Tab' || ev.altKey || ev.ctrlKey || ev.metaKey) return
    const way = ev.shiftKey ? -1 : 1, all = buttons(), last = way > 0 ? all.at(-1) : all[0]
    const more = () => way > 0 ? scrollY + innerHeight < document.body.offsetHeight - 1 : scrollY > 0
    if ((all.length && document.activeElement !== last) || !more()) return
    ev.preventDefault()
    const had = new Set(all.map(name))
    while (more()) {
      scrollBy({ top: way * innerHeight * 0.5, behavior: 'instant' })
      await next()
      const found = buttons().filter(b => !had.has(name(b)))
      if (found.length) return void (way > 0 ? found[0] : found.at(-1)).focus()
    }
  })

  let drawn = 0, paces = false
  function frame(t) {
    if (over) return
    try { shows(t) } catch (err) { return fail(err) }
    requestAnimationFrame(frame)
  }
  function shows(t) {
    if (document.hidden) return
    // While the card is behind, the whole page waits for it, so that the headings and the cards move as one.
    if (metal?.busy && t - drawn < 100) return
    // Safari goes on past either end, and springs back.
    const end = Math.max(0, tall - height), now = Math.max(0, Math.min(scrollY, end))
    lifted(Math.max(0, Math.min(scrollY - end, height - innerHeight)))
    // A screen that shows more than 60 pictures a second has them all while the page moves, and every other
    // one while it is only the lights and the metal that do.
    if (now === scrolled && !due && t - drawn < 12) return
    // Where the metal lies still there is nothing to judge.
    // A canvas that was given another size is empty, so it is drawn on again even where all of it stands still.
    if (paces && e.page_paced(handle, t - drawn, metal?.took ?? 0, sharp, scale)) { sharpen(); scrolled = -1 }
    paces = false
    drawn = t
    if (metal?.lost) { metal = null; repour().catch(fail) }
    // With less motion asked for, the metal is as it was until the page moves.
    const asleep = still.matches && !apart && now === scrolled && !due
    if (now !== scrolled) { scrolled = now; send(SCROLLED, 0, Math.round(now * 16)) }
    else if (due) send()
    if (!asleep && metal && e.page_look(handle, performance.now() / 1000, sharp, told, TOLD)) {
      const look = new Float32Array(e.memory.buffer, told, TOLD)
      if (apart) apart(look, { e, handle, blood, from, drew }); else { metal.draw(look); paces = true }
      drew = false
    }
    light(performance.now() / 1000)
    slide(); bits.draw()
    if (apart || metal?.kind === 'flat') { cast.size(300, height); cast.draw() }
  }
  if (over) return
  requestAnimationFrame(frame)
  document.documentElement.classList.add('runs')
  complete()
  keyboard(false)
}

// Whether the article's own links can be tabbed to: only while they are what is on screen.
function keyboard(on) { for (const a of document.querySelectorAll('article a')) if (on) a.removeAttribute('tabindex'); else a.tabIndex = -1 }

// Leaves the page as plain text, which it is without any of this. Once, it is tried again from the start:
// what most often goes wrong is a graphics card that went away, and it comes back.
let over = false
function fail(err) {
  if (over) return
  over = true
  console.error(err)
  const page = document.documentElement
  const began = page.classList.contains('runs')
  // Still dark, if the page is about to be loaded again.
  if (!began && /HTTP 404/.test(err?.message) && missed()) return
  page.classList.remove('runs', 'neon', 'waits')
  document.body.style.height = ''
  keyboard(true)
  if (!began) return
  try {
    if (Date.now() - (sessionStorage.failed ?? 0) < 60e3) return
    sessionStorage.failed = Date.now()
  } catch { return }
  const retry = () => { if (!document.hidden) location.reload() }
  retry(); document.addEventListener('visibilitychange', retry)
}
run().catch(fail)
