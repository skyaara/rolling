// The Studio at work, changed by hand here and from the command line by film.sh, both at once.
app(args.window)
// Twice as large, and filmed so: the clip goes in close.
set({ size: [1280, 800], zoomed: 2, mouse: 'quiet', preroll: 0.4, postroll: 0.5 })
for (const [shader, look] of [['Contours', 1], ['Blood', 0]]) {
  click(shader)
  pause(look)
}
// Here film.sh adds a title and a camera move from the command line, as an agent would.
wait('Left')
pause(1.1)
drag('1.8×', 'Left')
pause(0.7)
click('Play')
pause(2.8)
