// Films Longway, the app in the sample, being used once from start to end. sample.js cuts it and says what
// happens, so the pauses here are as long as what is said over them.
app('Longway')
set({ mouse: 'quiet', size: [1120, 720], zoomed: 1.4, postroll: 0 })

// Being used while it says so: closer to the harbour on the map, and back.
pause(4.3)
scroll(-95, { at: [640, 250], duration: 0.8 })
pause(0.1)
scroll(95, { at: [640, 250], duration: 0.8 })
click('Sunday hills')
pause(6.6)
// Along the hills, with the runner on the map keeping up.
drag('Position', { text: 'Position', dx: 330, dy: -40 }, { duration: 3.4 })
pause(1.6)
click('Name')
pause(0.4)
type('Up before the town', { cps: 9 })
pause(2.9)
click('Night')
pause(3.6)
press('cmd+e')
wait('Shared')
pause(7.9)
// Back to the day and the harbour. sample.js cuts from the card straight to there.
click({ x: 420, y: 300 })
click('Map')
click('Harbour loop')
pause(6.5)
