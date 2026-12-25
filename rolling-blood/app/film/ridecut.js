// Makes the short film out of a copy of the recording ride.js makes: rolling edit COPY ridecut.js
// The lines were said while it was filmed, so nothing here has to be lined up with them.
const start = 4, end = 5
const horror = 'Chainsaw Carnage', gold = '#F3D9A4', white = '#F6F0EC', red = '#B3122A'

look({
  shader: 'blood', padding: 0.05, corners: 14, shadow: 0.6, softness: 0.08, rim: 0.12,
  zoom: 1.5, pointer: 1.7, captions: 'on', keySize: 0.05,
})

// Whole seconds, so that the film ends on a beat.
const done = start + Math.floor(video().seconds)
cut(done - start, video().seconds)
add('card', { at: video().seconds, for: end })
add('card', { at: 0, for: start })
for (const n of [2, 3]) change('clip', n, { join: 'liquid', joinTime: 1.1, joinColor: red })

const [rides, ride, drag, name, night] = video().clicks.map(c => c.at), keys = video().shortcuts[0].at

const big = { font: horror, color: gold, metal: 1, place: '0.5,0.44', enter: 'melt' }
const small = { font: 'mono', size: 0.03, color: white, enter: 'fade', leave: 'fade', by: 'line', place: '0.5,0.78' }
title('The long\nway round', { ...big, at: 0.5, for: start - 0.6, size: 0.2 })
title('One ride in Longway', { ...small, at: 1.1, for: start - 1.2 })
title('Made with\nRolling', { ...big, at: done + 0.8, for: end - 0.8, size: 0.2, leave: 'still' })
title('Filmed, spoken and cut from two scripts', { ...small, at: done + 1.6, for: end - 1.6, leave: 'still' })

// The whole window while the handle is dragged, so that the words stand below it and hide neither it nor the map.
zoom({ from: drag - 0.6, to: drag + 4.4, scale: 1 })
// Round the finished card at the end.
camera({ from: keys + 1.9, to: done - 0.1, path: 'front, turn=-26 tilt=9 size=0.95, turn=24 tilt=13 size=0.95, front', through: 'flow' })

if (args.music) music(args.music, { at: 0, volume: 0.5, fade: 'off' })
