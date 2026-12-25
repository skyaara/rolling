// Films Longway, the app in the sample, being used once from start to end. sample.js cuts it and says what
// happens, so the pauses here are as long as what is said over them.
app('Longway')
set({ mouse: 'quiet', size: [1120, 720], zoomed: 1.4, postroll: 0 })

pause(7.6)
click('Sunday hills')
pause(4.2)
// Along the hills, with the runner on the map keeping up.
drag('Position', { text: 'Position', dx: 330 }, { duration: 3.4 })
pause(1.6)
click('Name')
pause(0.4)
type('Up before the town', { cps: 9 })
pause(2.6)
click('Night')
pause(3.6)
press('cmd+e')
wait('Shared')
pause(7.8)
// Back to the day and the harbour. sample.js cuts from the card straight to there.
click({ x: 420, y: 300 })
click('Map')
click('Harbour loop')
pause(6.5)
