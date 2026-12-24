// Films the script that the last clip shows, loop and all.
const stops = ['Miradouro', 'Castelo']
app('Itinerary')
set({ mouse: 'quiet', size: [1040, 692], zoomed: 2 })

pause(0.7)
for (const stop of stops) {
  click('Add stop')
  type(stop + '\n', { cps: 11 })
  waitGone('Where to?')
  pause(0.3)
}
pause(1.5)
