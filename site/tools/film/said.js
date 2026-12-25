// What is typed in the feedback's clip, with nothing under it yet: rolling edit COPY said.js
import { long, keep, dress, narrow, words, dim, rose } from './shared.js'

keep([0, long])
const x = 32 / 708
const said = [['rolling edit last changes.js --sheet all.png', 0.5, 4.2], ['rolling render last --frame 6.9', 4.2, 7.9]]
said.forEach(([text, at, to], i) => {
  const y = 0.115 + i * 0.07
  words(text, { x, y, color: dim })
  words(text, { x, y, at, to, color: rose })
})
// The window itself waits outside.
dress({ ...narrow, padding: 0.4, cameraX: 1, cameraY: 1, cameraSize: 0.2, pointer: 0 })
