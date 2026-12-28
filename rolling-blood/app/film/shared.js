// What the clips have in common: how long they are, their colours, and lines of code that light up.
export const long = 8
export const paper = '#F2EFEA', dim = '#6E6862', rose = '#FF5A6E', red = '#DC1F3A'
// The cards' own ground, which is SLATE in the kit's design.blood.
const ground = '#0B0909'

// Everything is said by what happened in the recording, so a new one needs no new numbers.
export const clicks = () => video().clicks.map(c => c.at)
export const typing = () => video().typing_starts

/// Leaves only these parts of the recording, given in order as [from, to].
export function keep(...parts) {
  let end = video().seconds
  for (const [from, to] of parts.reverse()) {
    if (end - to > 0.02) cut(to, end)
    end = from
  }
  if (end > 0.02) cut(0, end)
}

/// The look of a clip on a card of its own colour, and what is different about this one.
export function dress(more) {
  look({ background: ground, glow: 0, shadow: 0, corners: 14, rim: 0.03, zoom: 1, captions: 'off', fps: 60, quality: 3, ...more })
}
export const wide = { size: '1464x560' }, narrow = { size: '708x560' }

/// Words that stand where they are put.
export function words(text, { at = 0, to = long, x = 0.038, y, color, size = 0.04, weight = 'regular' }) {
  title(text, { at, for: to - at, font: 'mono', weight, size, color, place: [x, y], hold: 'left', side: 'left', enter: 'still', leave: 'still', shadow: 0 })
}

// How tall a letter of the code is, and how wide in a narrow clip. A title starts at its first letter, so a
// line that is further in has to be put there.
const size = 0.04, letter = size * 0.6 * 560 / 708

/// Lines of code, each lit for as long as it runs: { text, on: [[from, to], ...] }.
export function code(lines, { top, step, lit = paper }) {
  lines.forEach(({ text, on = [] }, i) => {
    const y = top + i * step, x = 0.038 + letter * (text.length - text.trimStart().length)
    words(text, { x, y, color: dim })
    for (const [at, to] of on) if (at < long && to > at) words(text, { at, to: Math.min(to, long), x, y, color: lit })
  })
}
