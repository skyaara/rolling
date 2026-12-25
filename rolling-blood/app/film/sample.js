// Makes the sample that comes with Rolling out of a copy of the film of Longway: rolling edit COPY sample.js
// It says what Rolling does while Rolling does it, so that whoever opens it knows what they are looking at.
const start = 4, end = 5
const horror = 'Chainsaw Carnage', gold = '#F3D9A4', white = '#F6F0EC'

look({
  shader: 'blood', padding: 0.05, corners: 14, shadow: 0.6, softness: 0.08, rim: 0.12,
  zoom: 1.5, pointer: 1.7, captions: 'on', keySize: 0.05,
  // Spoken lines are quiet beside other videos, and so is the music under them.
  voiceLevel: 1.6, soundLevel: 1.3,
})

const [hills, drag, name, night, away] = video().clicks.map(c => c.at + start), keys = video().shortcuts[0].at + start
// The way back from the card to the harbour goes, and a whip takes its place.
// It falls on a whole second, and so does the end, since the music has two beats in each.
const cutAt = Math.floor(away - 0.4)
cut(cutAt - start, video().seconds - 5)
change('clip', 2, { join: 'whip', joinTime: 0.7 })

// A card before it and one after, each joined on by liquid metal in blood red.
add('card', { at: video().seconds, for: end })
add('card', { at: 0, for: start })
for (const n of [2, 4]) change('clip', n, { join: 'liquid', joinTime: 1.1, joinColor: '#B3122A' })

const done = video().seconds - end

const small = { font: 'mono', size: 0.03, color: white, enter: 'fade', leave: 'fade', by: 'line' }
title('Your app\non film', {
  at: 0.5, for: start - 0.6, font: horror, size: 0.2, color: gold, metal: 1, place: '0.5,0.44', enter: 'melt',
})
title('A sample, made with Rolling', { ...small, at: 1.1, for: start - 1.2, place: '0.5,0.78' })
title('Now film yours', {
  at: done + 0.9, for: end - 0.9, font: horror, size: 0.17, color: gold, metal: 1, place: '0.5,0.44', enter: 'melt', leave: 'still',
})
title('Press New recording, or ask your agent', { ...small, at: done + 1.6, for: end - 1.6, place: '0.5,0.72', leave: 'still' })

// Round the window and back to the front, while it says so.
camera({ from: keys + 2.4, to: keys + 7, path: '0 front, 1.3 turn=-28 tilt=10 size=0.94, 3.2 turn=26 tilt=14 size=0.94, 4.6 front', through: 'flow' })

// What is said, each a moment before what it is about.
const lines = [
  [start + 0.7, 'This is Longway, an app for your runs and rides, and Rolling filmed it.'],
  [start + 5.6, 'Use your app as you always do, or let a script do the clicking.'],
  [hills + 0.3, 'Rolling goes in close when something is clicked, and comes back out by itself.'],
  [drag + 0.1, 'The pointer is drawn again afterwards, so it moves smoothly and stays sharp.'],
  [name - 0.2, 'What you say turns into captions, and each word lights up as you hear it.'],
  [night - 0.4, 'Change your mind later. You never have to film it again.'],
  [keys - 0.5, 'Press a shortcut, and people see which keys.'],
  [keys + 2.8, 'The camera can go round the window in 3D.'],
  [cutAt - 2.3, 'Titles, music, backgrounds and cuts are all on the timeline, to change as you like.'],
  [done + 1.2, 'Now, film one of yours.'],
]
for (const [at, text] of lines) say(text, { at, voice: 'af_heart' })

if (args.music) music(args.music, { at: 0, volume: 0.5, fade: 'off' })
