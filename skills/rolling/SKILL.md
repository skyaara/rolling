---
name: rolling
description: Record a polished demo video of any Mac app's real window, driven by a script you write or by live computer use. Use when asked to record, film or make a demo or video of an app.
---

# Recording a demo with Rolling

Prefer a script: you think while writing it, so the video has no dead pauses.

1. `rolling check` — both permissions must be on; if not, ask the user to turn them on.
2. Open the app, then `rolling elements --app <App>` to see the labels and
   positions of what you can click.
3. Write a script (see the repo README for every step) and run it:
   `rolling run demo.json --out recordings/<name>`.
4. Look at the result: `ffmpeg -ss <t> -i recordings/<name>/demo.mp4 -frames:v 1 frame.png`
   at a few moments, fix the script, and run again.
5. To change only the look, re-render: `rolling render recordings/<name> --background ocean --auto-zoom`.

Script tips:
- Target elements by label (`"click": "Save"`) rather than coordinates.
- Put `pause` after anything that animates or loads, so viewers can read it.
- Use `zoom` with a `duration` on the part that matters; steps keep running.
- Use `size` to give every recording the same window size.

When you must drive the app live (computer use), record around it:
`rolling record --app <App> &`, do the work, `rolling mark zoom` at key
moments, then `rolling stop`. Pauses over 1.5 s are cut and clicks zoom in
automatically.
