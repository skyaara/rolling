# What today's Rolling does, and where this version stands

Read from the README and the current app's source on 23 December 2026. Only behaviour was taken; no code.
`[x]` works here, `[~]` works differently or in part, `[ ]` isn't here. A mark says it was built; the notes say what differs.

## Filming
- [x] A window, at full sharpness, up to 60 pictures a second, with its app's sound
- [x] A whole display: the menu bar, Dock and every window but Rolling's
- [x] Every window of an app, with its menus and popovers
- [x] Several apps at once: row, column, grid (four or more), free; gap 32; each keeps its corners and shadow
- [x] Windows that refuse a size are laid out again as they came out
- [x] Sound from other apps
- [x] A hidden 2x display (`--2x`): real clicks, typing and keys all work on it
- [x] Size and place a window before filming
- [x] A see-through master, ProRes master, chosen frame rate
- [x] No purple sharing badge
- [x] New: `mouse quiet` clicks, drags and scrolls in a window behind others, in Chrome and Electron apps too
- [x] New: `keys real` presses keys for the whole Mac, as a keyboard does, and `hold` keeps one down
- [x] Something on the screen that says it is filming: a small pill with the time, the step and Stop, and a thin border that follows each window
- [x] New: errors and warnings show in the pill, not only in the terminal
- [x] Mark a zoom, a moment or a line of narration while filming
- [x] Stop from another terminal; status, also as JSON; only one recording at a time
- [x] Stops by itself: length (30 min, warns a minute before), idle (10 min), locked (30 s), sleep, app quit, window closed, disk (1 GB kept)
- [x] Refuses to start without room: 2 GB, or what is kept plus 1 GB
- [x] Recordings cut off by a crash or power cut are kept
- [x] Shortcuts and named keys noted, never typing

## Scripts
- [x] click, point, type, press, caption, wait
- [x] move, double click, right click, scroll, drag, zoom, zoom out, marker, say, pause
- [x] Targets by label, role, id, which match, a point, the pointer, with a nudge
- [x] Labels: exact first, then part of one; title, description, value, placeholder, identifier, help; then the whole app for menus and sheets
- [x] wait until gone, or until a value; timeouts
- [x] Setup: app, window title, size, position, preroll 0.8, postroll 1.2, seed, speed, render options
- [x] Two lists of steps at once, each with its own pointer
- [x] JSON scripts; from standard input; check without filming
- [x] New: scripts in Psychoscript, with loops, variables, shared functions, values passed in, reading the app while filming, and editing a recording
- [x] New: scripts of every kind run from the Studio: the File menu, the filming page, Add, or dragged in
- [x] A list of what can be clicked in an app

## Picture
- [x] Presets, colours, moving shaders, pictures, the desktop, dimming, blur
- [x] Three colours; soft lights in presets; no background at all
- [ ] Title bar cut off: left out on purpose, since many apps keep tabs and tools there
- [x] Pointer size, hidden, light under clicks
- [x] Pointer smoothing on or off; shortcuts drawn as they are pressed
- [x] Zoom on clicks, how far, how long, how quickly
- [x] One steady view for clicks near each other
- [x] Eight ways for the camera to move
- [x] Zooms at a place, following the pointer, or following a thing in the picture
- [x] Pauses shortened, except where something is said or heard
- [x] HEVC, H.264, quality; a single frame as a picture

## Narration and captions
- [x] Spoken lines with word timing, in Kokoro's voices when its files are here or the Mac's own; voice, pace; said again in another voice; moved clear of each other
- [x] Words lit as they are said; ones to come dimmed; balanced rows
- [x] Font, weight, size, four colours, plate or outline
- [x] Below the window with room made for it, above, bottom, top, or a spot; one line placed on its own
- [x] `.srt` and `.vtt`
- [x] A check that picture, sound and captions agree, for the video or for what the Studio plays, with a picture of each caption

## Recordings, looks, settings
- [x] List, rename, Trash, Finder, presets in the Studio
- [x] The same from the command line, as JSON too; a folder of your own choosing
- [x] Preset save, set, show, apply, delete; saved defaults
- [x] New shader, check a shader, reload as a file changes

## Studio
- [x] Preview as exported, scrubbing, render with progress, new recording
- [x] Columns that resize; settings; right click on a recording; menus and shortcuts
- [x] Colour square, hex, palette, recent colours, a dropper
- [x] Double click a slider to put it back
- [x] Captions, narration and voices; stop limits; accent colour

## The app
- [x] A Mac app with an icon, welcome and permissions
- [x] A `rolling` command and agent skill
- [x] Updates: looks once a day, and puts in a newer version signed by the same maker (nothing is published yet)

## Only here
- A 3D camera: eight angles, position, size, lens and lean, for the whole video or as moves on the timeline with their own time and curve
- Camera paths through any number of places, drawn on the timeline and in the room, and written in scripts, marks and commands
- Shaders over the whole picture: eight, or your own in WGSL
- Your own font files, without installing them
- Clips: split, trim, move, duplicate, speed, sound level; pictures, videos and plain cards put in; cut, dissolve, fade, slide, liquid, dive or whip between them
- Titles placed by dragging or by chance; 13 ways in and out by letter, word or line; fonts, sizes and colours mixed in one title; torn edges, strips, shaders in the letters; in the 3D scene or behind the window
- Beats found in music, times written as beats and bars, everything put on the beat, titles and shaders that pulse
- Filming at up to 4 times a window's size, for close-ups that stay sharp
- Captions from sound, and voices, by ElevenLabs with your own key (not tried on the real service yet)
- Music that ducks under narration
- Effects over the whole picture: tone, bloom, light sweep, soft edges, dark corners, film grain
- All editing from the command line: one change, a list of them, undo and redo, everything read back as JSON, and a sheet of frames to look at; an open Studio follows along
- Macs' round window corners filled in, so a window shows as a full rectangle; its buttons hidden with the bar kept
