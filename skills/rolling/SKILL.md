---
name: rolling
description: Record a polished demo video of any Mac app's real window, driven by a script you write or by live computer use. Use when asked to record, film or make a demo or video of an app.
---

# Recording a demo with Rolling

1. `rolling check`: both permissions must be on; if not, ask the user to turn them on.
2. Open the app, then `rolling elements --app <App>` for the labels of what you can click.
3. Write a script, `demo.json`:
   ```json
   {"app": "Calculator", "size": [460, 820], "render": {"autoZoom": true},
    "steps": [{"say": "Watch this.", "overlap": true}, {"click": "All Clear"},
              {"type": "12*34"}, {"key": "return"}, {"pause": 1.5}]}
   ```
   Or as text, one step a line, piped in (`rolling help text`):
   `printf 'app Calculator\nclick "All Clear"\ntype "12*34"\nkey return\npause 1.5\n' | rolling run -`
4. `rolling run demo.json` records it and prints where `demo.mp4` went (`--check` only reads it).
5. Look before you hand it over: `rolling render NAME --frame 3 --output f.png`, then
   read the PNG. Fix the script and run again rather than explaining a bad take.
6. A new look needs no new take: `rolling render NAME --background shader:waves --aspect 9:16`.

To drive the app yourself instead: `rolling record --app <App>`, act, `rolling stop`.
For the whole screen rather than one window (several apps as someone works across them,
a full-screen app, the Dock or menu bar): `rolling record --capture display`, or
`capture display` in a script. Everything on that display is filmed, so say so first.

Add `--sound` (or `"sound": true`) when the app's own audio belongs in the video;
`--sound-from Spotify` takes another app's. On a 1x screen, `--hidpi` films the window at 2x.

Captions of `say` lines sit under the window. When one would cover what the line is
about, or belongs elsewhere, give that step `"caption": "top"` (or `above`, `bottom`,
or `"0.5,0.2"`: its centre as fractions of the frame from the top-left); for all of
them, `--caption-position`. Check where they land in a frame.

Don't guess at load times with long pauses: `{"wait": "Results"}` waits for something to
appear, `"gone": true` for it to go away, `"value": "Done"` for a field to say Done.

Several apps in one video (a command in Terminal, its effect in a browser), or steps
running at once with their own cursors: read `rolling help apps` first.

Before writing a script, read `rolling help scripts` for every step and target;
`rolling help render` has every look, `rolling help` the rest. Only one recording runs at a time (`rolling status --json`).
