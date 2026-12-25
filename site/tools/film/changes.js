// What an agent might make of the ride, for it to be shown a sheet of: rolling edit COPY changes.js --sheet all.png
import { clicks, keep } from './shared.js'

// The second click is on Night, and it is dark by the time its words come.
const from = Math.max(0, clicks()[1] - 5.1)
keep([from, from + 8.4])
const big = { font: 'Chainsaw Carnage', weight: 'regular', shadow: 0, metal: 1, color: '#DC1F3A' }
title('Sunday hills', { at: 0.3, for: 1.6, ...big, size: 0.22, enter: 'melt', leave: 'fade', place: [0.5, 0.5] })
title('By night', { at: 6.2, for: 2, ...big, size: 0.28, enter: 'slam', leave: 'fade', place: [0.5, 0.5] })
camera({ at: 3.4, path: '0 turn=0 tilt=0, 1 turn=-24 tilt=10, 2 turn=20 tilt=8, 2.8 turn=0 tilt=0', through: 'flow' })
look({ shader: 'horizon', padding: 0.1, zoom: 2.2, captions: 'off', shape: '16:9' })
