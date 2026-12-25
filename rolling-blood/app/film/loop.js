// Films the script that the last clip shows, loop and all.
const rides = ['River ride', 'Sunday hills', 'Evening walk']
app('Longway')
set({ mouse: 'quiet', size: [1120, 720], zoomed: 1.4 })

pause(1.6)
for (const ride of rides) {
  click(ride)
  pause(1.4)
}
pause(1.5)
