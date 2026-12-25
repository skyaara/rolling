// The zoom's clip, as narrow as the others beside it: rolling edit COPY zoom.js
import { long, clicks, keep, dress, narrow } from './shared.js'

const from = Math.max(0, clicks()[0] - 1.9)
keep([from, from + long])
dress({ ...narrow, zoom: 2.1, padding: 0.1 })
