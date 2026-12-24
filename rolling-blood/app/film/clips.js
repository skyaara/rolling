// Makes one clip out of a copy of a recording: rolling edit COPY clips.js --set clip=NAME
import { long, paper, rose, red, clicks, typing, keep, dress, wide, narrow, words, code } from './shared.js'

// From a little before the first click, for as long as a clip lasts.
const start = () => Math.max(0, clicks()[0] - 1.9)
const plain = () => { const from = start(); keep([from, from + long]) }
// The font of Rolling's own headings.
const big = { font: 'Chainsaw Carnage', weight: 'regular', shadow: 0 }

const clips = {
  agent() {
    plain()
    words('“Film how to add a stop, and make it look good.”', { y: 0.2, size: 0.036, color: '#F2EFEA' })
    // Each command lights up while what it does is seen beside it.
    code([
      { text: 'rolling run demo.js', on: [[0.6, 2.9]] },
      { text: 'rolling title last "Day two" --at 4', on: [[2.9, 4.6]] },
      { text: 'rolling camera last --at 5 --path orbit', on: [[4.6, 6.6]] },
      { text: 'rolling render last', on: [[6.6, 7.9]] },
    ], { top: 0.4, step: 0.135, lit: rose })
    title('Day two', { at: 3.1, for: 1.5, ...big, size: 0.26, color: red, metal: 1, enter: 'slam', leave: 'melt', place: [0.741, 0.5] })
    const x = 0.231
    camera({ at: 4.7, path: `0 turn=0 tilt=0 x=${x}, 1 turn=-22 tilt=10 x=${x} size=0.92, 2.1 turn=16 tilt=7 x=0.225 size=0.9, 3 turn=0 tilt=0 x=${x} size=1`, through: 'flow' })
    dress({ ...wide, padding: 0.09, cameraX: x })
  },

  studio() {
    const [first, blood, dragged, play] = clicks()
    // The backgrounds, the timeline while the command line adds to it, and all of it as it plays.
    keep([first - 0.5, first + 0.65], [blood - 0.49, blood + 2.16], [dragged - 0.55, dragged + 1.25], [play - 0.48, play + 1.92])
    zoom({ clicks: 'off' })
    // Never so near that a pixel of the recording shows.
    zoom({ from: 0.02, to: 1.68, scale: 3.2, x: 922, y: 300 })
    zoom({ from: 1.72, to: 6.2, scale: 3.1, x: 408, y: 656 })
    zoom({ from: 6.25, to: long, scale: 1.45, x: 640, y: 493 })
    dress({ ...wide, padding: 0.05 })
  },

  zoom() { plain(); dress({ ...wide, zoom: 2.3, padding: 0.08 }) },

  camera() {
    plain()
    const places = [[0, -36, 14, 0, 1], [2.7, 6, 34, 0, 1], [5.4, 34, 10, -4, 1.05], [7.9, -36, 14, 0, 1]]
    camera({ at: 0, path: places.map(([t, turn, tilt, roll, size]) => `${t} turn=${turn} tilt=${tilt} roll=${roll} size=${size}`).join(', '), through: 'flow' })
    dress({ ...narrow, padding: 0.12 })
  },

  words() {
    plain()
    const ways = ['rise', 'melt', 'slam', 'scatter']
    ways.forEach((enter, i) => title(enter[0].toUpperCase() + enter.slice(1), {
      at: i * 2 + 0.1, for: 1.85, ...big, size: 0.36, metal: 1, color: i % 2 ? red : '#FFE9C4', enter, leave: 'fade', by: 'letter', place: [0.5, 0.5],
    }))
    // The window itself waits outside.
    dress({ ...narrow, padding: 0.4, cameraX: 1, cameraY: 1, cameraSize: 0.2, pointer: 0 })
  },

  // One of four: --set part=0 to 3, each with a background of its own.
  scenes() {
    const part = +args.part, from = start() + part * 2
    keep([from, from + 2])
    dress({ ...narrow, shader: ['blood', 'contours', 'horizon', 'aurora'][part], shadow: 0.5, padding: 0.16 })
  },

  cuts() {
    // Three of the ways from one part to the next.
    const [add, day] = clicks()
    keep([add - 1.95, add + 0.05], [add + 2.2, add + 4.4], [day - 1.4, day + 0.9], [day + 1.4, day + 4.2])
    const ways = [['whip', 0.6], ['liquid', 1.4], ['dive', 0.8]]
    ways.forEach(([join, joinTime], i) => change('clip', i + 2, { join, joinTime }))
    dress({ ...narrow, padding: 0.1 })
  },

  script() {
    // What each line did, by when it was clicked and typed.
    const from = Math.max(0, clicks()[0] - 1.3)
    keep([from, Math.min(from + long, video().seconds)])
    const hit = clicks(), keys = typing(), typed = [10, 8].map((n, i) => keys[i] + n / 11)
    const each = run => hit.map((_, i) => run(i))
    code([
      { text: `const stops = ['Miradouro', 'Castelo']`, on: [[0.1, 0.4]] },
      { text: `app('Itinerary')`, on: [[0.4, 0.75]] },
      { text: 'for (const stop of stops) {', on: each(i => [i ? hit[i] - 0.4 : 0.75, hit[i] - (i ? 0.2 : 0.45)]) },
      { text: `  click('Add stop')`, on: each(i => [hit[i] - (i ? 0.2 : 0.45), keys[i] - 0.05]) },
      { text: String.raw`  type(stop + '\n')`, on: each(i => [keys[i] - 0.05, typed[i]]) },
      { text: `  waitGone('Where to?')`, on: each(i => [typed[i], i + 1 < hit.length ? hit[i + 1] - 0.4 : typed[i] + 1]) },
      { text: '}' },
    ], { top: 0.17, step: 0.11 })
    dress({ ...wide, padding: 0.09, cameraX: 0.231 })
  },
}

clips[args.clip]()
