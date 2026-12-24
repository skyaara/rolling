// Makes the demo that comes with Rolling out of a copy of the trip: rolling edit COPY sample.js
import { clicks } from './shared.js'

const [first, day] = clicks()
const intro = 2.4, start = video().lines[0].at - 0.5, end = day + 3.4

cut(end, video().seconds)
cut(0, start)
look({ shader: 'blood', padding: 0.09, zoom: 1.7, corners: 14, shadow: 0.5, rim: 0, captions: 'on' })
// It comes round once the second day is up.
camera('left', { from: day - start + 0.3, to: end - start - 0.2, drift: 8 })

// A card in front for the name, in the font of Rolling's own headings, poured in its light gold.
add('card', { at: 0, for: intro })
change('clip', 2, { join: 'liquid', joinTime: 0.9 })
title('A weekend\nin Lisbon', {
  at: 0.15, for: intro - 0.3, font: 'Chainsaw Carnage', weight: 'regular', size: 0.27, leading: 1, color: '#FFE9C4',
  metal: 0.6, shadow: 0.3, enter: 'melt', leave: 'melt', by: 'all', place: [0.5, 0.5],
})
