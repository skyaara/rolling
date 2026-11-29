// Hand-drawn diagrams as static SVG. Each stroke wobbles a little and is drawn
// twice, like a pen going over a line; fills are coloured in just inside the
// outline, in the node's own shape. A seed
// makes every diagram come out the same on each build.

export type Fill = 'yellow' | 'blue' | 'red' | 'chrome' | 'paper' | 'none'

export interface DoodleNode {
  readonly id: string
  readonly x: number
  readonly y: number
  readonly w: number
  readonly h: number
  readonly label: string
  /** A smaller second line under the label. */
  readonly detail?: string
  readonly fill?: Fill
  /** `window` adds a tab strip, `round` is a pill, `circle` an ellipse, `note` has no outline. */
  readonly shape?: 'box' | 'round' | 'circle' | 'window' | 'note'
  /** A small drawing beside the label: above it on a tall node, to its left on a wide one. */
  readonly icon?: Icon
}

export type Icon =
  | 'script'
  | 'cursor'
  | 'wave'
  | 'folder'
  | 'film'
  | 'captions'
  | 'chip'
  | 'download'
  | 'gear'
  | 'sliders'
  | 'list'
  | 'play'
  | 'shapes'

/** A dashed-feeling region drawn behind nodes that belong together, named in its corner. */
export interface DoodleZone {
  readonly x: number
  readonly y: number
  readonly w: number
  readonly h: number
  readonly label: string
}

export interface DoodleEdge {
  readonly from: string
  readonly to: string
  readonly label?: string
  /** Bends the arrow sideways by this many units; negative bends the other way. */
  readonly bend?: number
  readonly dashed?: boolean
  /** Arrowheads at both ends. */
  readonly both?: boolean
  /** What travels along it when the diagram flows; frames by default. */
  readonly carries?: 'frame' | 'sound' | 'command'
}

export interface DoodleText {
  readonly x: number
  readonly y: number
  readonly text: string
  readonly size?: number
  readonly muted?: boolean
  readonly anchor?: 'start' | 'middle' | 'end'
  readonly rotate?: number
}

export interface Doodle {
  readonly width: number
  readonly height: number
  readonly seed: number
  /** What the diagram shows, for screen readers. */
  readonly title: string
  readonly nodes: readonly DoodleNode[]
  readonly edges?: readonly DoodleEdge[]
  readonly texts?: readonly DoodleText[]
  readonly zones?: readonly DoodleZone[]
  /** Crossed-out strokes over a node, for "not this". */
  readonly crossed?: readonly string[]
  /** Once drawn, send a token along each edge in turn, from the sources onwards. */
  readonly flow?: boolean
}

export type Random = () => number

export function random(seed: number): Random {
  let state = seed >>> 0 || 1
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0
    return state / 2 ** 32
  }
}

export const round = (value: number) => Math.round(value * 10) / 10
const point = (x: number, y: number) => `${round(x)} ${round(y)}`

/** One pass of a wobbly line: a cubic whose ends and middle drift a little. */
function pass(rand: Random, x1: number, y1: number, x2: number, y2: number, roughness: number) {
  const length = Math.hypot(x2 - x1, y2 - y1) || 1
  const drift = Math.min(length * 0.02, 2.2) * roughness
  const jitter = () => (rand() - 0.5) * 2 * drift
  const bow = (rand() - 0.5) * Math.min(length * 0.035, 7) * roughness
  const nx = -(y2 - y1) / length
  const ny = (x2 - x1) / length
  const c1x = x1 + (x2 - x1) * 0.3 + nx * bow + jitter()
  const c1y = y1 + (y2 - y1) * 0.3 + ny * bow + jitter()
  const c2x = x1 + (x2 - x1) * 0.7 + nx * bow + jitter()
  const c2y = y1 + (y2 - y1) * 0.7 + ny * bow + jitter()
  return `M${point(x1 + jitter(), y1 + jitter())} C${point(c1x, c1y)} ${point(c2x, c2y)} ${point(x2 + jitter(), y2 + jitter())}`
}

export function line(rand: Random, x1: number, y1: number, x2: number, y2: number, roughness = 1) {
  return `${pass(rand, x1, y1, x2, y2, roughness)} ${pass(rand, x1, y1, x2, y2, roughness * 0.8)}`
}

/** A closed loop through points, smoothed, that overshoots its start like a quick pen. */
function loop(rand: Random, points: readonly [number, number][], wobble: number) {
  const shaken = points.map(
    ([x, y]) => [x + (rand() - 0.5) * wobble, y + (rand() - 0.5) * wobble] as const,
  )
  const [first, second] = shaken
  if (!first || !second) return ''
  const overshoot = [
    first[0] + (second[0] - first[0]) * 0.35,
    first[1] + (second[1] - first[1]) * 0.35,
  ] as const
  const closed = [shaken.at(-1) ?? first, ...shaken, first, overshoot]
  const at = (i: number) => closed[Math.min(Math.max(i, 0), closed.length - 1)] ?? first
  // Catmull-Rom through the points, from the first real point to the overshoot.
  let d = `M${point(first[0], first[1])}`
  for (let i = 1; i < closed.length - 1; i++) {
    const [x0, y0] = at(i - 1)
    const [x1, y1] = at(i)
    const [x2, y2] = at(i + 1)
    const [x3, y3] = at(i + 2)
    d += ` C${point(x1 + (x2 - x0) / 6, y1 + (y2 - y0) / 6)} ${point(x2 - (x3 - x1) / 6, y2 - (y3 - y1) / 6)} ${point(x2, y2)}`
  }
  return d
}

function ellipse(rand: Random, cx: number, cy: number, rx: number, ry: number) {
  const draw = () => {
    const start = rand() * Math.PI * 2
    const points: [number, number][] = []
    for (let i = 0; i < 12; i++) {
      const angle = start + (i / 12) * Math.PI * 2
      const r = 1 + (rand() - 0.5) * 0.05
      points.push([cx + Math.cos(angle) * rx * r, cy + Math.sin(angle) * ry * r])
    }
    return loop(rand, points, 2)
  }
  return `${draw()} ${draw()}`
}

export function rectangle(rand: Random, x: number, y: number, w: number, h: number) {
  return [
    line(rand, x, y, x + w, y),
    line(rand, x + w, y, x + w, y + h),
    line(rand, x + w, y + h, x, y + h),
    line(rand, x, y + h, x, y),
  ].join(' ')
}

function pill(rand: Random, x: number, y: number, w: number, h: number) {
  const r = h / 2
  const draw = () => {
    const points: [number, number][] = [
      [x + r, y],
      [x + w / 2, y],
      [x + w - r, y],
    ]
    for (let i = 1; i < 4; i++)
      points.push([
        x + w - r + Math.sin((i / 4) * Math.PI) * r,
        y + r - Math.cos((i / 4) * Math.PI) * r,
      ])
    points.push([x + w - r, y + h], [x + w / 2, y + h], [x + r, y + h])
    for (let i = 1; i < 4; i++)
      points.push([
        x + r - Math.sin((i / 4) * Math.PI) * r,
        y + r + Math.cos((i / 4) * Math.PI) * r,
      ])
    return loop(rand, points, 2.5)
  }
  return `${draw()} ${draw()}`
}

/** Colour inside a node: its own shape, a little inside the ink so it never spills. */
function colouring(rand: Random, node: DoodleNode) {
  const inset = 2.5
  const x = node.x + inset
  const y = node.y + inset
  const w = node.w - inset * 2
  const h = node.h - inset * 2
  if (node.shape === 'circle')
    return ellipse(rand, x + w / 2, y + h / 2, w / 2, h / 2).split(' M')[0]
  if (node.shape === 'round') return pill(rand, x, y, w, h).split(' M')[0]
  const j = () => (rand() - 0.5) * 2
  return `M${point(x + j(), y + j())} L${point(x + w + j(), y + j())} L${point(x + w + j(), y + h + j())} L${point(x + j(), y + h + j())} Z`
}

const fills: Record<Exclude<Fill, 'none'>, string> = {
  yellow: 'var(--doodle-yellow, var(--marker-yellow))',
  blue: 'var(--doodle-blue, var(--marker-blue))',
  red: 'var(--doodle-red, var(--marker-red))',
  chrome: 'var(--doodle-chrome, rgba(150, 160, 172, 0.45))',
  paper: 'var(--card)',
}

function escape(text: string) {
  return text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
}

function textBlock(
  x: number,
  y: number,
  lines: readonly string[],
  size: number,
  className: string,
  anchor = 'middle',
) {
  const height = size * 1.25
  const top = y - ((lines.length - 1) * height) / 2
  return lines
    .map(
      (text, i) =>
        `<text class="${className}" x="${round(x)}" y="${round(top + i * height)}" font-size="${size}" text-anchor="${anchor}" dominant-baseline="central">${escape(text)}</text>`,
    )
    .join('')
}

/** Where a straight line from a node's centre towards (tx, ty) leaves the node, plus a gap. */
function exit(node: DoodleNode, tx: number, ty: number, gap = 10) {
  const cx = node.x + node.w / 2
  const cy = node.y + node.h / 2
  const dx = tx - cx
  const dy = ty - cy
  const length = Math.hypot(dx, dy) || 1
  if (node.shape === 'circle') {
    const t = 1 / Math.sqrt((dx / (node.w / 2)) ** 2 + (dy / (node.h / 2)) ** 2)
    return [cx + dx * t + (dx / length) * gap, cy + dy * t + (dy / length) * gap] as const
  }
  const scale = Math.min(Math.abs(node.w / 2 / (dx || 1e-9)), Math.abs(node.h / 2 / (dy || 1e-9)))
  return [cx + dx * scale + (dx / length) * gap, cy + dy * scale + (dy / length) * gap] as const
}

/** How many edges lie between each node and the start of the diagram, on the longest path. */
function depths(doodle: Doodle) {
  const depth = new Map(doodle.nodes.map((node) => [node.id, 0]))
  // At most one pass per node, so a loop in the edges can't run forever.
  let passes = doodle.nodes.length
  let changed = true
  while (changed && passes-- > 0) {
    changed = false
    for (const edge of doodle.edges ?? []) {
      const next = (depth.get(edge.from) ?? 0) + 1
      if (next > (depth.get(edge.to) ?? 0)) {
        depth.set(edge.to, next)
        changed = true
      }
    }
  }
  return depth
}

const tokens = {
  frame: '<rect class="dd-token dd-token-frame" x="-11" y="-8" width="22" height="16" rx="3"/>',
  sound: '<circle class="dd-token dd-token-sound" r="7.5"/>',
  command: '<circle class="dd-token dd-token-command" r="5.5"/>',
}

/**
 * A token per edge that moves along it in its turn: an edge leaving a node at depth
 * d moves during slot d, so a frame seems to be passed from part to part. SMIL, so
 * it needs no script; the stylesheet hides it until the drawing is in.
 */
function flow(doodle: Doodle, routes: readonly { edge: DoodleEdge; d: string }[]) {
  const depth = depths(doodle)
  const slot = 0.9
  const slots = Math.max(0, ...routes.map(({ edge }) => depth.get(edge.from) ?? 0)) + 1
  const period = slots * slot + 0.8
  const at = (seconds: number) => Number((seconds / period).toFixed(4))
  return `<g class="dd-flow" aria-hidden="true">${routes
    .map(({ edge, d }) => {
      const start = at((depth.get(edge.from) ?? 0) * slot)
      const end = at(((depth.get(edge.from) ?? 0) + 1) * slot - 0.08)
      const times = `0;${start};${end};1`
      // Discrete: each value holds until the next key time.
      const seen =
        start > 0
          ? `values="0;1;0" keyTimes="0;${start};${end}"`
          : `values="1;0" keyTimes="0;${end}"`
      return `<g opacity="0">${tokens[edge.carries ?? 'frame']}<animateMotion dur="${round(period)}s" repeatCount="indefinite" path="${d}" keyPoints="0;0;1;1" keyTimes="${times}" calcMode="linear"/><animate attributeName="opacity" dur="${round(period)}s" repeatCount="indefinite" ${seen} calcMode="discrete"/></g>`
    })
    .join('')}</g>`
}


/** Straight pen strokes through points, each segment its own wobbly line. */
function polyline(rand: Random, points: readonly (readonly [number, number])[], closed = false) {
  const all = closed && points[0] ? [...points, points[0]] : points
  const out: string[] = []
  for (let i = 1; i < all.length; i++) {
    const a = all[i - 1]
    const b = all[i]
    if (a && b) out.push(pass(rand, a[0], a[1], b[0], b[1], 0.45))
  }
  return out.join(' ')
}

/** An icon's strokes in a 32-unit box whose top-left is (ox, oy). */
function icon(rand: Random, kind: Icon, ox: number, oy: number): string[] {
  const p = (x: number, y: number) => [ox + x, oy + y] as const
  const seg = (x1: number, y1: number, x2: number, y2: number) =>
    pass(rand, ox + x1, oy + y1, ox + x2, oy + y2, 0.45)
  const box = (x: number, y: number, w: number, h: number) =>
    polyline(rand, [p(x, y), p(x + w, y), p(x + w, y + h), p(x, y + h)], true)
  const dot = (x: number, y: number, r: number) => ellipse(rand, ox + x, oy + y, r, r).split(' M')[0] ?? ''
  switch (kind) {
    case 'script':
      return [box(6, 2, 20, 28), seg(10, 10, 22, 10), seg(10, 16, 22, 16), seg(10, 22, 17, 22)]
    case 'cursor':
      return [
        polyline(
          rand,
          [p(8, 3), p(8, 26), p(13.5, 20.5), p(17.5, 29), p(21.5, 27), p(17.5, 19), p(25, 18.5)],
          true,
        ),
      ]
    case 'wave':
      return [
        [3, 8],
        [8.5, 18],
        [14, 26],
        [19.5, 14],
        [25, 22],
        [30, 9],
      ].map(([x = 0, h = 0]) => seg(x, 16 - h / 2, x, 16 + h / 2))
    case 'folder':
      return [polyline(rand, [p(2, 7), p(12, 7), p(15, 11), p(30, 11), p(30, 28), p(2, 28)], true)]
    case 'film':
      return [
        box(2, 6, 28, 20),
        polyline(rand, [p(13, 11), p(21, 16), p(13, 21)], true),
      ]
    case 'captions':
      return [
        polyline(rand, [p(2, 5), p(30, 5), p(30, 23), p(14, 23), p(8, 29), p(9, 23), p(2, 23)], true),
        seg(7, 11, 25, 11),
        seg(7, 17, 19, 17),
      ]
    case 'chip':
      return [
        box(8, 8, 16, 16),
        ...[12, 16, 20].flatMap((v) => [seg(v, 3, v, 8), seg(v, 24, v, 29), seg(3, v, 8, v), seg(24, v, 29, v)]),
      ]
    case 'download':
      return [
        seg(16, 3, 16, 20),
        polyline(rand, [p(10, 14), p(16, 20), p(22, 14)]),
        polyline(rand, [p(4, 21), p(4, 28), p(28, 28), p(28, 21)]),
      ]
    case 'gear':
      return [
        dot(16, 16, 5),
        ...Array.from({ length: 8 }, (_, i) => {
          const a = (i / 8) * Math.PI * 2
          return seg(16 + Math.cos(a) * 9, 16 + Math.sin(a) * 9, 16 + Math.cos(a) * 14, 16 + Math.sin(a) * 14)
        }),
        ellipse(rand, ox + 16, oy + 16, 10, 10).split(' M')[0] ?? '',
      ]
    case 'sliders':
      return [
        [8, 10],
        [16, 22],
        [24, 14],
      ].flatMap(([y = 0, x = 0]) => [seg(3, y, 29, y), dot(x, y, 3)])
    case 'list':
      return [8, 16, 24].flatMap((y) => [dot(5, y, 1.6), seg(11, y, 29, y)])
    case 'play':
      return [polyline(rand, [p(9, 5), p(27, 16), p(9, 27)], true)]
    case 'shapes':
      return [box(2, 9, 28, 15), box(11, 2, 10, 28)]
  }
}

/** Renders a diagram to an SVG string whose strokes can draw themselves in, in order. */
export function renderDoodle(doodle: Doodle): string {
  const rand = random(doodle.seed)
  const byId = new Map(doodle.nodes.map((node) => [node.id, node]))
  const parts: string[] = []
  const routes: { edge: DoodleEdge; d: string }[] = []
  let order = 0
  const stroke = (d: string, extra = '') =>
    parts.push(`<path class="dd-ink" d="${d}" pathLength="1" style="--i:${order++}"${extra}/>`)

  for (const zone of doodle.zones ?? []) {
    const { x, y, w, h } = zone
    const j = () => (rand() - 0.5) * 2
    parts.push(
      `<path class="dd-zone" d="M${point(x + j(), y + j())} L${point(x + w + j(), y + j())} L${point(x + w + j(), y + h + j())} L${point(x + j(), y + h + j())} Z" style="--i:${order}"/>`,
    )
    stroke(
      [
        pass(rand, x, y, x + w, y, 0.5),
        pass(rand, x + w, y, x + w, y + h, 0.5),
        pass(rand, x + w, y + h, x, y + h, 0.5),
        pass(rand, x, y + h, x, y, 0.5),
      ].join(' '),
      ' data-zone=""',
    )
    parts.push(
      `<g class="dd-text" style="--i:${order}">${textBlock(x + 16, y + 22, [zone.label], 17, 'dd-zone-label', 'start')}</g>`,
    )
  }

  for (const node of doodle.nodes) {
    const { x, y, w, h } = node
    parts.push(`<g data-node="${node.id}">`)
    if (node.fill && node.fill !== 'none') {
      parts.push(
        `<path class="dd-fill" d="${colouring(rand, node)}" fill="${fills[node.fill]}" style="--i:${order}"/>`,
      )
    }
    if (node.shape === 'circle') stroke(ellipse(rand, x + w / 2, y + h / 2, w / 2, h / 2))
    else if (node.shape === 'round') stroke(pill(rand, x, y, w, h))
    else if (node.shape !== 'note') stroke(rectangle(rand, x, y, w, h))
    if (node.shape === 'window') {
      stroke(line(rand, x, y + 30, x + w, y + 30, 0.6))
      for (let i = 0; i < 3; i++) stroke(ellipse(rand, x + 18 + i * 16, y + 15, 4, 4))
    }
    const bodyTop = node.shape === 'window' ? y + 30 : y
    const labelY = bodyTop + (y + h - bodyTop) / 2
    const labels = node.label.split('\n')
    const details = node.detail?.split('\n') ?? []
    const labelSize = 24
    const detailSize = 19
    const words =
      labels.length * labelSize * 1.25 +
      (details.length ? 6 + details.length * detailSize * 1.25 : 0)
    // A tall node stacks its icon over the words; a wide one puts it to their left.
    const side = node.icon !== undefined && w / (y + h - bodyTop) >= 1.6
    const above = node.icon !== undefined && !side
    const iconSize = 32
    const total = words + (above ? iconSize + 10 : 0)
    const top = labelY - total / 2 + (above ? iconSize + 10 : 0)
    const textX = side ? x + 22 + iconSize + (w - 22 - iconSize) / 2 : x + w / 2
    if (node.icon) {
      const ix = side ? x + 22 : x + w / 2 - iconSize / 2
      const iy = side ? labelY - iconSize / 2 : labelY - total / 2
      for (const d of icon(rand, node.icon, ix, iy)) stroke(d, ' data-icon=""')
    }
    parts.push(
      `<g class="dd-text" style="--i:${order}">${textBlock(textX, top + (labels.length * labelSize * 1.25) / 2, labels, labelSize, 'dd-label')}${
        details.length
          ? textBlock(
              textX,
              top + labels.length * labelSize * 1.25 + 6 + (details.length * detailSize * 1.25) / 2,
              details,
              detailSize,
              'dd-detail',
            )
          : ''
      }</g></g>`,
    )
  }

  for (const id of doodle.crossed ?? []) {
    const node = byId.get(id)
    if (!node) throw new Error(`Doodle "${doodle.title}" crosses out a missing node: ${id}`)
    stroke(
      line(rand, node.x - 8, node.y - 6, node.x + node.w + 8, node.y + node.h + 6, 1.4),
      ' data-cross=""',
    )
    stroke(
      line(rand, node.x + node.w + 8, node.y - 6, node.x - 8, node.y + node.h + 6, 1.4),
      ' data-cross=""',
    )
  }

  for (const edge of doodle.edges ?? []) {
    const from = byId.get(edge.from)
    const to = byId.get(edge.to)
    if (!from || !to)
      throw new Error(
        `Doodle "${doodle.title}" has an edge to a missing node: ${edge.from} → ${edge.to}`,
      )
    const fx = from.x + from.w / 2
    const fy = from.y + from.h / 2
    const tx = to.x + to.w / 2
    const ty = to.y + to.h / 2
    const length = Math.hypot(tx - fx, ty - fy) || 1
    const bend = edge.bend ?? 0
    const mx = (fx + tx) / 2 + (-(ty - fy) / length) * bend
    const my = (fy + ty) / 2 + ((tx - fx) / length) * bend
    const [sx, sy] = exit(from, mx, my)
    const [ex, ey] = exit(to, mx, my)
    const curve = (wobble: number) => {
      const j = () => (rand() - 0.5) * wobble
      return `M${point(sx + j(), sy + j())} Q${point(mx + j() * 2, my + j() * 2)} ${point(ex + j(), ey + j())}`
    }
    stroke(`${curve(3)} ${curve(2.4)}`, edge.dashed ? ' data-dashed=""' : '')
    routes.push({ edge, d: `M${point(sx, sy)} Q${point(mx, my)} ${point(ex, ey)}` })
    const head = (hx: number, hy: number, ax: number, ay: number) => {
      const angle = Math.atan2(hy - ay, hx - ax)
      const size = 14
      const wing = (side: number) =>
        line(
          rand,
          hx,
          hy,
          hx - Math.cos(angle + side * 0.5) * size,
          hy - Math.sin(angle + side * 0.5) * size,
          0.5,
        )
      stroke(`${wing(1)} ${wing(-1)}`)
    }
    head(ex, ey, mx, my)
    if (edge.both) head(sx, sy, mx, my)
    if (edge.label) {
      const lx = 0.25 * sx + 0.5 * mx + 0.25 * ex
      const ly = 0.25 * sy + 0.5 * my + 0.25 * ey
      const lines = edge.label.split('\n')
      const width = Math.max(...lines.map((text) => text.length)) * 9.6 + 18
      const height = lines.length * 22 + 10
      parts.push(
        `<g class="dd-text" style="--i:${order}"><rect class="dd-chip" x="${round(lx - width / 2)}" y="${round(ly - height / 2)}" width="${round(width)}" height="${round(height)}" rx="6"/>${textBlock(lx, ly, lines, 17, 'dd-edge')}</g>`,
      )
    }
  }

  for (const text of doodle.texts ?? []) {
    const size = text.size ?? 20
    const transform = text.rotate ? ` transform="rotate(${text.rotate} ${text.x} ${text.y})"` : ''
    parts.push(
      `<g class="dd-text" style="--i:${order}"${transform}>${textBlock(text.x, text.y, text.text.split('\n'), size, text.muted ? 'dd-detail' : 'dd-note', text.anchor ?? 'middle')}</g>`,
    )
  }

  if (doodle.flow) parts.push(flow(doodle, routes))

  return `<svg class="doodle" viewBox="0 0 ${doodle.width} ${doodle.height}" role="img" aria-label="${escape(doodle.title)}" style="--strokes:${order}">${parts.join('')}</svg>`
}
