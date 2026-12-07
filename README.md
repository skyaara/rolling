<img src="docs/icon.png" width="96" alt="Rolling">

# Rolling

Record any Mac app's real window as a polished demo video, driven by a script
an agent writes or by an agent working live.

- **Real frames.** ScreenCaptureKit records just the window at its full Retina
  resolution and up to 60 fps, straight into a hardware-encoded master (HEVC
  with the window's transparent corners, or ProRes 4444). Other windows on top
  don't show; nothing is redrawn or faked. `--sound` records what the app
  plays, `--hidpi` films a window on a 1x screen at 2x, and `--capture display`
  records a whole screen instead of one window.
- **Low latency.** No B-frames, frames written with ScreenCaptureKit's own
  timestamps, and the input log on the same host clock, so clicks line up with
  the picture to the frame.
- **Looks made by hand.** The render adds a background, a soft shadow, a
  zoom camera that snaps to each click (or eases on any curve), a drawn cursor that glides instead of jumping
  and presses in as it clicks, and ⌘K-style key pills, and cuts idle pauses.
- **Re-renderable.** The master and `session.json` stay; render again with new
  options at any time.

## Download

```sh
brew install --cask skyaara/tap/rolling
```

Or download [Rolling.dmg](https://github.com/skyaara/rolling/releases/latest/download/Rolling.dmg)
from the [releases page](https://github.com/skyaara/rolling/releases/latest), open it, and drag
Rolling onto Applications. macOS 15 or later, Apple silicon, signed and notarized. Once
installed, Rolling updates itself.

## Build

```sh
scripts/make-app.sh                                          # Rolling.app in ~/Applications
~/Applications/Rolling.app/Contents/MacOS/rolling install-cli  # `rolling` in ~/.local/bin
rolling skill install                                        # the agent skill (optional)
```

`swift build -c release` alone builds `.build/release/rolling`, which runs
from there (it loads Sparkle.framework beside it).

### Releases

```sh
scripts/release.sh 1.1.0 --notes "First thing; second thing"
```

Tags `v1.1.0` with the notes and pushes the tag. GitHub Actions
(`.github/workflows/release.yml`, on the Xcode runner) waits for your
approval, then builds Rolling.app, notarizes it, signs the zip for Sparkle,
makes the notarized disk image, attests where both came from and leaves them
as a draft release. The script waits for that, checks the draft (checksums,
provenance, the Sparkle signature, Gatekeeper), records it in the site's
repository (checked out beside this one, or at `ROLLING_SITE`), where
`/appcast.xml` is built from, publishes it, updates the cask in
[skyaara/homebrew-tap](https://github.com/skyaara/homebrew-tap) and deploys
the site. Installed copies find it within a day, or at once with
Rolling › Check for Updates….

Anyone can check a download was built here, from that tag:

```sh
gh attestation verify Rolling-0.2.0.dmg --repo skyaara/rolling
```

`scripts/release-setup.sh` sets up the workflow's keys once, in the
repository's `release` environment. `scripts/release-build.sh` builds the
same files on a Mac, if GitHub can't.

### As an app

Open it from Finder, Spotlight or the Dock (right-click its Dock icon ›
Options › Keep in Dock). The first time, a welcome fills the window: what
Rolling does, the two permissions it records with, the voice models
narration uses (offered, never required), and where recordings are saved. Then the studio opens on that save folder. Rolling › Welcome… shows the
welcome again. The app's bundle id is `video.rolling.mac` (it was
`com.skyaara.rolling`, so macOS asks for its permissions once more). The app's binary is also the full command line tool:
`~/Applications/Rolling.app/Contents/MacOS/rolling run demo.json`. The
welcome's "Use it from anywhere" step, or Settings › Command line, installs
it as `rolling` (a two-line script in `~/.local/bin`) and the agent skill. Run
with nothing after it in a terminal, `rolling` prints an overview; `rolling
help <topic>` has the rest.

The script signs with your Developer ID Application certificate (or an Apple
Development one, or `ROLLING_SIGN_IDENTITY`), with the hardened runtime and a
secure timestamp (left out when Apple's timestamp server can't be reached),
allowing only Apple Events, so the permissions macOS grants the app survive
rebuilds. Without a certificate it warns and signs for this Mac only, and
macOS asks again after each build.

macOS 14 or later. The app running `rolling` (your terminal or agent host)
needs **Screen Recording**, and **Accessibility** to drive input or hear
clicks. `rolling check` reports and asks for both.

## Two ways to record

### 1. A script (the agent writes it, Rolling performs it)

The agent's thinking happens while writing the script, so the recording has
no dead pauses, the mouse moves along eased curves at 120 Hz, and text types
at a human pace. The same script records the same way twice.

```sh
rolling elements --app Calculator     # what's on screen, by label and position
rolling run examples/calculator.json  # → ~/Documents/Rolling/calculator-<time>/demo.mp4
```

```json
{
  "app": "Calculator",
  "size": [460, 820],
  "render": { "background": "grape" },
  "steps": [
    { "click": "All Clear" },
    { "click": { "text": "1", "role": "button" } },
    { "zoom": { "scale": 1.7, "duration": 3 } },
    { "click": "Multiply" },
    { "type": "34" },
    { "key": "return" },
    { "pause": 1.5 }
  ]
}
```

The same script as plain text, one step a line (`examples/calculator.roll`),
reads well and is easy to print from a shell loop or any program and pipe in:

```sh
rolling run demo.roll
{ echo "app Calculator"; for n in 1 2 3; do echo "click $n role=button"; done; } | rolling run -
rolling run demo.roll --check   # read it, print it as JSON, record nothing
```

```text
app Calculator
size 460x820
render background=grape

click "All Clear"
click 1 role=button
zoom 1.7 duration=3
click Multiply
type "34"
key return
pause 1.5
```

`rolling help text` has every step and option in this form.

### 2. Live (a person or another agent drives)

```sh
rolling record --app Safari --size 1440x900 &   # starts recording the window
                                                 # (add --sound for what it plays)
# … drive the app: computer use, a person, anything …
rolling mark zoom --scale 2 --for 3              # optional: zoom on the cursor now
rolling stop                                     # stops, renders, prints the file
```

### Several apps at once

A command in one app and what it does in another, live in the same frame:

```json
{
  "apps": ["Terminal", "Safari"],
  "size": [1600, 900],
  "steps": [
    { "in": "Terminal", "type": "npm run dev\n" },
    { "pause": 2 },
    { "in": "Safari", "key": "cmd+r" },
    { "pause": 1.5 }
  ]
}
```

```sh
rolling record --apps Terminal,Safari --layout row --size 1600x900
rolling record --apps Terminal,Finder,Dictionary,Calculator,"Activity Monitor"   # a grid
```

Rolling places the windows side by side (`layout` `row`, the default for
two or three), one above the other (`column`), in rows and columns as square
as they go (`grid`, the default for four or more: five go three over two),
or leaves them where they are (`free`; an app's own `position` places it).
They share `size` (the screen, for a grid), `gap` points apart (32), centred
on the screen. An app that keeps its own size (Calculator stays small,
Activity Monitor won't go narrow) is allowed for: the windows are laid out
again as they came out, a line too wide for the screen narrows the windows in
it that give way (to 320 points at the least), and overlaps if it still
doesn't fit. [`examples/five-apps.json`](examples/five-apps.json) records
five at once. It then records the region of the screen that
holds them all, with ScreenCaptureKit's display capture limited to those
apps: everything else there is left see-through, so each window keeps its own
corners and gets its own shadow, and menus and popovers show. Each entry in
`apps` is a name or `{"app", "window", "size", "position", "name"}`.

A step's `in` names the app it and the steps after it act in (the first until
one says): labels are looked up there, `x`/`y` are points in its window, and
`type` and `key` bring it to the front first. Only the Space in front is
drawn, so every window must be on it; a window on another Space is an error.
`session.json` keeps where each window was, under `windows`, and where it
went if it moved or changed size while recording (`moves`), so the cover over
macOS's sharing pill follows it.

### The whole screen

```sh
rolling record --capture display                 # the main display, as you see it
rolling record --capture display --display 2     # another one (`rolling displays` numbers them)
rolling record --capture display --app Safari    # the display Safari is on, Safari in front
```

`--capture display` records all of one display rather than a window: every
window on it, the menu bar, the Dock and the desktop, at the display's own
resolution. It shows whichever Space is in front, so a full-screen app and
the swipe between Spaces are in it; a Space that isn't in front can't be
recorded. It needs no `--app`: without one it's the main display, and
`--display main|N|NAME` picks another. In a script, `"capture": "display"`
(text: `capture display`) records the screen the script's app is on while
the steps act in that app as usual: labels are looked up in its window, and
`x`/`y` are points in it.

The render treats the screen as it does a window: on a background, with
rounded corners and a shadow, the zoom camera following clicks.
`--background none` gives the bare screen at its full size, and `--radius 0`
keeps the corners square. Keys typed into any app show as key pills, and
`--sound` records everything the Mac plays. Rolling's own border around the
screen is left out of the video.

Everything on that screen is in the video, notifications included: turn on a
Focus first, and close what shouldn't be seen. A 4K or 5K display makes large
masters; `--fps 30` halves them.

### Steps at the same time

`together` runs several lists of steps at once, each with a cursor of its
own drawn in the video:

```json
{ "together": [
  [{ "in": "Grapher", "type": "y=sin(3x)cos(x)\n" }],
  [{ "in": "Calculator", "click": "7" }, { "click": "Multiply" }, { "click": { "text": "6", "role": "button" } }, { "click": "Equals" }]
] }
```

macOS has one mouse and one keyboard focus, so it's done the way the video
can't tell apart: the real cursor isn't recorded, so each list's cursor
glides only in the render, and a click takes the real mouse there for a
moment, in turn with the others. Typing and keys are sent straight to each
list's app (`CGEvent.postToPid`), whether it is in front or not, but a click
brings its app forward, and some apps (Terminal) only read keys while in
front: give the typing to one list and clicks to the others. Inside
`together`, steps can `pause`, `move`, `click` (and double and right),
`type`, `key`, `wait` and `marker`; scrolls, drags, zooms and narration need
the one real mouse or the camera and run outside it. The first list's cursor
is the video's cursor, before and after, in black; the others, each in its
own colour (blue, coral, green, amber), fade in where it was and
out when their list ends, kept in `session.json` as `cursors`.
[`examples/grapher-together.json`](examples/grapher-together.json) draws a
curve in Grapher while a second cursor works out 7 × 6 in Calculator, and
[`examples/live-coding.json`](examples/live-coding.json) edits a stylesheet
in Zed while Safari shows the page change.

### Following something that moves

A tracking zoom follows a thing as it moves: a ball, a card being dragged, a
dialog sliding in. Point at it where it is at a moment, and the camera keeps it
in the middle of the view for the zoom's length:

```sh
rolling track demo --at 3 --x 742 --y 398 --for 6.6 --scale 2.2   # after recording
rolling mark zoom --x 742 --y 398 --track --for 6                   # while recording
rolling track demo --clear                                          # take them out
```

In a script it's `{"zoom": {"at": {"x": 742, "y": 398}, "track": true, "duration": 6}}`;
`at` can also be an element's label, to start from it.
`--box POINTS` is about the thing's size (80 by default). Positions are window
points from the top-left. Rolling follows it through the recording when it
renders: it matches the thing's colours near where its speed and heading say it
should be, so where two look alike and cross it keeps the one it had. A thing
that slips behind others is carried along its heading until it shows again (up
to 1.5 s). Where the thing nears the window's edge, the view stops at the edge
rather than show what's around the window. If it can't find anything at the
point, it zooms there instead and says so.

Live recordings render with auto zoom on clicks and with pauses longer than
1.5 s cut to a beat, so an agent's thinking time disappears. A whole screen
(`--capture display`) keeps its pauses: what plays there with no one touching
it is what you recorded it for. Cursor jumps
(computer use teleports the mouse) become glides that land just as the click
happens. Only chords with ⌘/⌃/⌥ and named keys are logged, never plain typing,
and only input to the recorded window counts.

### Narration and captions

Rolling can narrate a demo in a natural voice and caption it, the word being
said lit up. The speech is Kokoro, made on the Mac itself through Core ML on
the Neural Engine and GPU: about 30 times faster than it's spoken (5 s of
speech in 0.15 s on an M4), no service, nothing sent anywhere.

```sh
rolling voice get                                  # the models, once (about 240 MB)
rolling voice list                                 # 28 voices; af_heart is the default
rolling voice say "Hello there" --voice bm_george --out hi.m4a
rolling say demo --at 2.5 "Open the palette with Command K"   # after recording
rolling mark say "Now the export"                  # while recording
rolling say demo --clear                           # take it out
rolling say demo --revoice --voice bm_george --pace 1.1   # say it all again
```

In a script, `{"say": "This is Rolling."}` narrates at that point; the speech
for every line is made before recording starts, and the next step waits until
it has been said, plus `narrationTail` (0.35 s), unless `"overlap": true` lets
the next steps run while it speaks. `voice` and `pace` (1 is normal, 0.5 to 2)
can be set per step, and `voice` for the whole script.

`--revoice` (or the studio's Narration block) says every line again in
another voice or pace; a line the one before now runs into waits for it,
and goes back to where it was asked for once it fits again.

One voice at a time. A script line waits for the one before it, even after an
`overlap`; `rolling mark say` lines queue behind any still being said, however
many agents mark at once; and `rolling say --at` refuses a line that would talk
over another, naming the nearest start that fits. A line may start before the
first frame (its start is left out) or run past the last (it fades out over
30 ms, and its caption ends with the video).

Renders mix the narration into the video and burn in captions (`--no-captions`,
`--no-narration` leave them out), and write `demo.srt` and `demo.vtt` beside it
for players and sites. Idle cuts never cut into narration, at any `--cut-idle`.
Each word is timed from the speech model, then fitted to where its sound
actually starts and stops, so a caption word never lights during a pause. The
audio is written with its AAC priming edit list, so browsers, ffmpeg and
QuickTime all hear it on time. The studio's preview plays the same timeline,
captions and narration as the render.

A caption holds a sentence, or as much of one as fits two rows, broken so
the rows are about even. The word being said warms to the highlight and grows
a touch as it starts; each line rises a little as it fades in and out, and a
line that follows another at once keeps the plate, which eases to the new
words' size. Captions sit under the window by default; one line can sit
somewhere of its own with `"caption": "top"` on its `say` step (`caption=top`
in a text script, `--caption top` on `rolling say` and `rolling mark say`),
taking any `--caption-position` value.

To check it, `rolling sync demo` finds each line in the video's audio, as
AVFoundation and (when installed) ffmpeg decode it, and compares it with the
timeline and the `.srt` and `.vtt`, failing past 12 ms. `--preview` checks the
studio's player instead, each caption word lit as it is heard; `--stills DIR`
saves its frame in the middle of each caption.

Voices starting `a` are American, `b` British; `f` and `m` female and male.

Rolling asks before downloading the models, and only when narration first
needs them: in a terminal, `say`, `run` and `mark say` ask [Y/n]; anywhere
else (an agent, a script) they stop with "run `rolling voice get`"; the studio
asks in a dialog on Hear it or Re-voice, and the welcome offers them as an
optional step. They download once into `~/Library/Application Support/Rolling/kokoro`
(`ROLLING_KOKORO` moves it), pinned to one Hugging Face revision and checked
by SHA-256. The first narration after a restart loads them in about a second;
the very first, or after macOS clears its caches when the disk is nearly full,
takes 20 s to a minute while Core ML compiles them for this Mac.

### Sound

`rolling record --sound` (or `run --sound`, or `"sound": true` in a script)
records what the app plays along with its window: only that app's sound
(every recorded app's, with `--apps` or `--capture app`), never other apps,
notifications or Rolling's own. The render puts it in the video, cut where
the frames are cut, with the narration mixed over it; `--no-sound` (or the
studio's App sound switch) leaves it out. `--sound-from Spotify` (or
`"soundFrom": ["Spotify"]`) records another app's sound instead, though its
window isn't filmed: music from Spotify under a lyrics window, say. Idle cuts
treat a stretch where the sound is heard as something happening, so a video
playing with no one touching anything isn't cut away. Sound is off unless asked for.

### Sharp on a 1x screen

On a screen that isn't Retina, an app draws its window at one pixel a point,
and a video of it is soft. `--hidpi` (on `record` and `run`, or `"hidpi": true`
in a script) makes a hidden 2x display, just big enough, moves the window onto
it so the app draws it at twice the pixels, records it there, and puts it back
where it was. The display is macOS's own virtual display (`CGVirtualDisplay`,
as Sidecar uses; not public API), kept by a helper process, so a recording that
fails or is killed never leaves one behind. The window is out of sight while
it records, so it suits scripts and apps that play by themselves rather than
an app a person drives. One app's window at a time.

### Recordings stop by themselves

A recording someone starts and forgets can't run on and fill the disk. A busy
Retina window's master grows about 460 MB a minute (27 GB an hour), so every
live recording stops by itself, keeps what it recorded, and renders it:

| When | Default | Setting |
|---|---|---|
| It reaches its limit | 30 min, or `--for` when longer | Longest recording · `max-length` |
| Nothing happens in the window: the cursor still, no clicks, scrolls or keys | 10 min | With nothing happening for · `idle-stop` (0 never) |
| The screen stays locked | 30 s, on | When the screen stays locked · `lock-stop` |
| The disk nears full | 1 GB free plus room to render it | Disk space left · `keep-free` |
| The Mac goes to sleep | on waking | |
| The window closes or the app quits | 3 s | |

Change them in the studio's **Settings** (the gear above the panel, or ⌘,), under Stop recording, or with `rolling
settings`; they live in `~/.rolling/config.json`, so the studio, the command
line and agents all use the same ones. One recording can override two of them
with `--max SECONDS` and `--idle-stop SECONDS`.

```sh
rolling settings                       # the four settings
rolling settings set max-length 60     # minutes; also idle-stop 0, lock-stop off, keep-free 2
rolling settings reset
```

While it records, a thin border in the accent colour runs round the screen,
with Rolling's logo at the top, so it's plain the screen is taken: hands off
while a script drives. It's Rolling's own window, which no recording includes,
so it never shows in the video.

It warns a minute before its limit. Only one recording runs at a time (a lock
the system lets go of if Rolling dies); a second `record` or `run` is refused
until `rolling stop`. Ctrl-C, `rolling stop`, Settings' Stop recording button
and closing the terminal all stop it the same way, keeping the recording. A
recording needs 1 GB more than it keeps free (2 GB at least) to start, and
won't start while the screen is locked, since nothing can be captured then.

`--ignore-space` (on `record`, `run` and `render`) records or renders even
when there's less space than that. It warns and carries on, and still stops at
250 MB free so the Mac stays usable.

A recording moves through these phases, and `rolling status` and the Settings
window show which one it's in:

```
starting ──► recording ──► stopping ──► saved ──► rendering ──► done
   └──────────► failed ◄───────┘          └──────────────────► done
```

`saved` means `session.json` is written and the recording is safe; a render
that fails after it ends `done` with the error, and the recording is kept.
`failed` means nothing usable was recorded (the app didn't open, say). `rolling
stop` stops a recording that is starting or recording, and waits for one
already saving or rendering; `rolling mark` only counts while it records.

```sh
rolling status            # its phase, how long, its size, when it stops; space free
rolling status --json     # the same, for agents
```

If Rolling is killed or the Mac loses power mid-recording, the master keeps
everything up to its last 5-second fragment, and the input is written out each
second. `rolling recover` (or the next `rolling list`, `record`, or opening the
app) puts such recordings back as normal ones.

A render checks for room first (about 300 MB a minute at 4K60), stops if the
disk fills while it runs, and writes beside the video, replacing it only when
done: a render that fails or is stopped leaves the last video as it was.

## Where recordings go

Each recording is a folder in the **save folder**, `~/Documents/Rolling`
until you pick another in the welcome, with the studio's folder button
(⇧⌘O), or `rolling folder set PATH`. The setting lives in
`~/.rolling/config.json`, so the app, the command line and agents agree.

```sh
rolling run demo.json --name onboarding          # → <save folder>/onboarding
rolling record --app Notes --out ~/Desktop/notes  # exactly there, anywhere
rolling folder                                   # prints the save folder
rolling folder set ~/Movies/Demos                # or reset, or open
```

Without `--out` or `--name`, a recording is named after the app (or script)
and the time. Rolling won't record into a folder that already holds a
recording.

### Managing recordings

Rolling only touches its own recordings, folders with a `session.json`; it
refuses anything else, and the one recording right now.

```sh
rolling list                       # the save folder's recordings, newest first; --json for agents
rolling rename calc-20261129 "Calculator demo"
rolling delete "Calculator demo"   # moves it to the Trash, from where it can be put back
```

A recording can be named by its name in the save folder or by its path,
anywhere `render`, `preset apply` and `preset save --from` take one. In the
studio, right-click a recording (or use the Recording menu) to rename it, show
it in Finder or move it to the Trash (⌘⌫); the list follows changes made from
the command line as they happen.

## Script reference

Top level: `app` (name or bundle id), `window` (part of its title), `size`
`[w, h]` points (centred on screen), `position` `[x, y]`, `fps` (60), `codec`
`hevc|prores`, `capture` `window|app|display` (`app` also shows menus and popovers,
from a fixed region; `display` records the whole screen the app is on, or the
one `display` names: `main`, a number from `rolling displays`, or part of its
name), `hidpi` (`true` records on a hidden 2x display), `sound` (`true` records what the app plays into the
video; off by default), `soundFrom` (`["Spotify"]`: other apps' sound instead), `apps`, `layout` `row|column|free` and `gap` (several
apps at once, above), `preroll` (0.8 s), `postroll` (1.2 s), `seed`, `speed`
(1 = human pace), `voice` (narration voice for `say` steps), `narrationTail`
(seconds after each line before the next step, 0.35), `render`
(options below), `steps`.

Each step does one thing:

| Step | Does |
| --- | --- |
| `{"pause": 1.5}` | waits |
| `{"move": T}` | glides the mouse to T |
| `{"click": T}` / `doubleClick` / `rightClick` | glides there and clicks |
| `{"type": "hello\n", "cps": 14}` | types; `\n` is Return |
| `{"key": "cmd+shift+k"}` | presses a chord (shown as a pill) |
| `{"scroll": {"dy": 400, "at": T}}` | scrolls smoothly; positive is down |
| `{"drag": {"from": T, "to": T}}` | drags |
| `{"zoom": {"scale": 2, "at": T, "duration": 3, "follow": true}}` | pushes the camera in; later steps keep running |
| `{"zoom": {"at": T, "track": true, "duration": 6, "box": 80}}` | follows what's at T as it moves |
| `{"zoomOut": true}` | ends a zoom without a duration |
| `{"wait": T, "timeout": 10}` | waits for an element to appear |
| `{"marker": "chapter 2"}` | names a moment |
| `{"say": "Text", "voice": "af_heart", "pace": 1, "overlap": false}` | narrates, with captions; waits until said unless `overlap` |
| `{"say": "Text", "caption": "top"}` | this line's caption somewhere of its own: `below`, `above`, `bottom`, `top` or `X,Y` |

`duration` on a move, click, drag or scroll sets how long it takes, and
`curve` how it eases. A zoom takes `time` and `curve` too, for the camera's
moves in, from view to view and back out:
`{"zoom": {"scale": 2, "duration": 3, "time": 0.6, "curve": "smooth"}}`.

The curves, for anything timed:

| Curve | Moves |
| --- | --- |
| `snap` | off at once, eased in to land; the camera's default |
| `smooth` | eases out of the start and into the end |
| `ease-in` / `ease-out` | starts slow / ends slow |
| `linear` | evenly |
| `natural` | a person's reach, fastest halfway; the cursor's default |
| `spring` | two springs that settle without overshoot, as the camera used to |
| `cut` | no move: there at once |

A target `T` is an element found through Accessibility — `"Save"`,
`{"text": "Save", "role": "button", "index": 0}`, `{"id": "saveButton"}` —
or a point in window points from the top-left, `{"x": 120, "y": 48}`, or
`"cursor"`. `dx`/`dy` nudge from the element's centre. Labels match the
title, description, value, placeholder or identifier, exact matches first.
Apps that don't expose Accessibility (games, some custom-drawn UIs) need
`x`/`y`.

## Studio: a settings window

```sh
rolling studio                       # the save folder
rolling studio ~/Desktop/notes       # or one recording, or another folder
```

Typed in a terminal, it opens in Rolling.app, the copy already open if there
is one, so there's only ever one studio and it stays when the terminal closes.
The other commands run in the background, with no second Rolling in the Dock.

A small SwiftUI window over the same renderer: pick a recording, then
change the background (presets, your own colours and angle, a moving shader,
a picture, the desktop wallpaper, blur and dim), the shape (16:9, 4:3, 1:1, 9:16, 21:9 or the
window's own), size, padding, corners, shadow, cursor, click rings, key pills,
zoom and pause cutting, the narration's voice and pace, and the captions'
font, weight, size, colours, plate and position. Each block of settings
folds away by its heading, colours are picked in the app (a saturation and
brightness square, hue, hex, a palette, recent colours and a screen dropper), and the columns either side of the stage drag to
any width (double-click their edge for the usual one). Settings (the gear, shown in the same
panel) › Appearance picks the studio's accent colour and the backdrop around the video. The stage is a live player: space or a click plays
the recording as it will render, each frame composed from the master with
the settings as they are now, so a change shows from the next frame, playing
or paused (drawn at up to 1920 px; the export keeps its full size). **Render
video** (⌘R) writes `demo.mp4`. **Save to recording** keeps the choices with
that recording. The Preset menu at the top of the panel picks, saves and
deletes named looks (see Presets); to make one every render's starting point,
`rolling render --save-defaults --preset NAME`.

From the command line, the same looks:

```sh
rolling render recordings/napdock --frame 3 --background brass --radius 18 --output look.png   # one frame, fast
rolling render recordings/napdock --background wallpaper --background-blur 0.02 --aspect 1:1
rolling render --save-defaults --background ink --padding 0.06
```

Options layer: the command line over the script's or recording's over the
saved defaults over Rolling's own. A preset named in any layer sits just
under that layer (see Presets).

## Presets

A preset is a named look: render options saved under a name, for a person in
the studio or an agent on the command line to choose for a recording, a script
or one export. Built in: `studio`, `launch` (sunset, zoom on clicks),
`minimal`, `square` (1:1), `vertical` (9:16) and `raw` (the window alone).

```sh
rolling preset list                     # names and what each sets; --json for agents
rolling preset show launch              # its options as JSON
rolling preset save talk --background ocean --padding 0.1 --auto-zoom
rolling preset save talk --from recordings/napdock     # the look that recording renders with
rolling preset save wide --base launch --aspect 21:9   # launch, changed
rolling preset set talk --radius 18     # change some of its options, keep the rest
rolling preset apply talk recordings/napdock recordings/calc   # recordings follow it
rolling preset delete talk

rolling render recordings/napdock --preset launch             # one export
rolling run demo.json --preset vertical                       # a script's recording
rolling record --app Notes --preset minimal                   # a live recording
rolling render --save-defaults --preset studio                # every render's start
```

In a script, `"render": { "preset": "launch", "keys": false }`.

Each saved preset is `~/.rolling/presets/<name>.json` holding the options it
sets, the same keys as a script's `render`, so an agent can also write one
directly. Names are lowercase letters, digits and dashes (`My Launch!` saves as
`my-launch`). A saved preset with a built-in's name replaces it; deleting it
brings the built-in back.

**Where a preset sits.** The layers are the command line, the recording's (or
script's) own options, then the saved defaults; the first to name a preset
brings it in right under itself. So `--preset launch` takes over a recording's
own look for that export, while the recording's own options still beat a
preset it names. A recording or default that names a preset keeps only its own
changes over it, so editing the preset later changes everything that follows it.

**In the studio**, the Preset menu at the top of the Look panel picks one
(the settings take its look), says when the settings have moved off it, and
has **Save** (into the chosen preset), **Save as…** (a new one) and **Delete**
(a saved preset; **Reset** for a replaced built-in). **Save to recording** then
stores the preset's name plus only what differs from it.

`ROLLING_HOME` moves `~/.rolling` (defaults, presets, the running recording's
note) somewhere else: for tests, or an agent keeping its own looks apart.

## Shader backgrounds

A background can move: a shader is a small Metal function Rolling runs for
every pixel of every frame, at that frame's time in the video, so the
background drifts while the window sits on it, and rendering again gives the
same video. Four are built in: `drift` (soft lights drifting over deep blue),
`waves` (ribbons of light), `halftone` (a cloud drawn in dots, as on the
welcome screen) and `contours` (moving map lines).

```sh
rolling render recordings/calc --background shader:waves
rolling shader list                     # built in and yours; --json for agents
rolling shader new glow --from drift    # ~/.rolling/shaders/glow.metal, to edit
rolling shader check glow --png glow.png --time 4   # compile, draw a frame, look at it
rolling render recordings/calc --background shader:glow
rolling render recordings/calc --background shader:~/art/mine.metal   # any file
```

A shader file holds one function:

```metal
// What it is, in one line (the studio and `shader list` show it).
float4 background(float2 uv, float2 size, float time) {
  // uv: (0, 0) top left to (1, 1) bottom right; size: the video in pixels;
  // time: seconds into the video. Return (r, g, b, 1), each 0 to 1.
  float v = 0.5 + 0.5 * sin(uv.x * 6.0 + time) * cos(uv.y * 4.0 - time * 0.7);
  return float4(mix(float3(0.10, 0.10, 0.30), float3(0.50, 0.20, 0.60), v), 1.0);
}
```

`rolling::hash(p)`, `rolling::noise(p)` and `rolling::fbm(p)` take a `float2`
and are there to use; helper functions of your own go above `background`.
Rolling compiles it while it runs with the Metal compiler macOS ships (no
Xcode needed), adds a touch of dither so gradients don't band, and keeps the
window, shadow, cursor and dim on top as with any background. A shader that
doesn't compile shows its errors, with their line, in the studio and from
`shader check`, and renders as `dark` meanwhile. A saved shader with a
starter's name replaces it.

In the studio, **Shader** in the Background menu shows them as tiles; **New
shader…** copies the chosen one into the shaders folder and opens it, and the
stage picks up every save. Each frame costs one extra GPU pass at the output
size: the starters draw a 1080p frame in a few milliseconds.

## Render options

Set them in a script's `render`, or on `rolling render <dir>` to redo a video:

| Option | Flag | Default |
| --- | --- | --- |
| background | `--background PRESET\|#hex\|#a,#b,#c\|shader:NAME\|wallpaper\|/path/to/picture\|none` | `dark` |
| backgroundAngle | `--background-angle 135` | gradient direction, like CSS |
| backgroundBlur | `--background-blur 0.02` | for pictures and wallpaper, fraction of the short side |
| backgroundDim | `--background-dim 0.2` | darkens the background |
| aspect | `--aspect 16:9\|4:3\|1:1\|9:16\|21:9\|window` | `16:9` |
| width/height | `--size 3840x2160` | short side 2160 for Retina windows, else 1080 |
| padding | `--padding 0.075` | fraction of the short side |
| radius | `--radius 14` | the window's own corners |
| shadow, shadowOpacity, shadowSize | `--no-shadow`, `--shadow-opacity 0.62`, `--shadow-size 0.022` | |
| autoZoom | `--auto-zoom` / `--no-auto-zoom` | on for live, off for scripts |
| zoomScale | `--zoom-scale 1.8` | |
| zoomTime | `--zoom-time 0.35` | seconds each camera move takes |
| zoomCurve | `--zoom-curve snap` | how camera moves ease; see the curves above |
| zoomHold | `--zoom-hold 2.2` | how long auto zoom stays in after a click |
| cutIdle | `--cut-idle 1.5` | 1.5 live, 0 for scripts |
| cursor, cursorScale | `--no-cursor`, `--cursor-scale 1.25` | |
| clicks | `--clicks` | off: a ring where each click lands |
| keys | `--no-keys` | on |
| smoothCursor | `--no-smooth-cursor` | on |
| hideIndicator | `--no-hide-indicator` | on: covers the purple pill macOS puts over a recorded window's buttons with a still taken just before recording |
| titleBar | `--no-title-bar` | on: off trims the window's title bar, pill and all. Its height is measured as it records; older recordings go by where the pill sits. A full-screen window has none to trim |
| captions | `--no-captions` | on: burns in the narration's captions |
| narration | `--no-narration` | on: mixes the narration's audio in |
| sound | `--no-sound` | on: mixes the app's sound in, for a recording made with `--sound` |
| captionFont | `--caption-font NAME` | `system`; also `rounded`, `serif`, `mono`, or an installed family |
| captionWeight | `--caption-weight W` | `semibold`; `regular`, `medium`, `bold`, `heavy` |
| captionSize | `--caption-size X` | 1 (3.6% of the short side), 0.5 to 2 |
| captionColor, captionHighlight | `--caption-color HEX`, `--caption-highlight HEX` | words said `#ffffff`, the word being said `#ffd64a` |
| captionUpcoming | `--caption-upcoming X` | 0.62: how much words still to come show |
| captionPlate, captionPlateOpacity | `--caption-plate HEX`, `--caption-plate-opacity X` | `#121217` at 0.9; 0 outlines the words instead |
| captionPosition | `--caption-position P` | `below`: under the window, the window moved up and made a little smaller when the padding has no room for it; `above` likewise; `bottom` or `top` of the frame, over the window; or `X,Y`, the caption's centre as fractions of the frame from its top-left, like `0.5,0.2` |
| fps, codec, quality | `--fps 60`, `--codec hevc\|h264`, `--quality 0.08` | |
| preset | `--preset launch` | a named look, under this layer (see Presets) |
| output | `--output demo.mp4` | in the session folder |

Background names: dark, light, slate, sand, ink, midnight, ember, brass, sunset, rose,
grape, aurora, ocean, cobalt, mint, forest. Most are soft lights over a base
colour (mesh or glow) that the angle turns; every gradient gets fine grain so
the encoder doesn't band it.

`background: none` renders the window alone at its own pixel size.

## What's in a recording folder

- `master.mov`: the window as captured, variable frame rate, every frame it drew;
  with `--sound`, what the app played beside it, 48 kHz stereo PCM.
- `session.json`: window size and scale, the cursor at 120 Hz, clicks, keys,
  zooms and markers, all in seconds from the first frame.
- `demo.mp4`: the render.
- `clean.png`: the window just before recording, without macOS's sharing pill.
- `narration/`: each narration line's speech, AAC; `session.json` keeps its
  text, voice and when each word is said. Renders write `demo.srt` and
  `demo.vtt` beside the video.
- `marks.jsonl`: zooms and markers added live with `rolling mark`.
- While recording only: `recording.json` (what's being recorded, for
  `rolling status` and `rolling recover`) and `input.jsonl` (the input so far).
  Both go once `session.json` is written.

## How it works

`Recorder` streams the window from ScreenCaptureKit into an `AVAssetWriter`
in real time. `Sampler` samples the cursor at 120 Hz and, for live recordings,
listens to input through a listen-only event tap. `Driver` posts mouse and
key events (minimum-jerk mouse paths, seeded jitter), and `AX` finds elements
by label, reading each element's role, frame, children and labels in one
batched call, a tree level at a time in parallel. `Renderer` reads the master back, re-times it, and composes each
output frame in Core Image on the GPU: background, shadow, window, click rings,
cursor, then the camera, then key pills, encoded
at a constant frame rate. Frames stay in GPU memory from the decoder to the
encoder, several are drawn at once while the encoder works, and the hardware
encoder runs speed first: a 4K60 export takes about 0.6 of the video's length.

The camera plans its shots before drawing anything. Each zoom gathers the
clicks it covers, and the clicks become steady shots: one view stays put while
the clicks fit inside it, and the camera only moves when the next click falls
outside. It moves between views (centre and width together) in `zoomTime`
along `zoomCurve`, 0.35 s of `snap` by default, setting off just early enough
to be in as the click lands; a new view mid-move starts a fresh move from
wherever the camera is. `spring` moves it through two chained critically
damped springs instead, and so does a tracking zoom, which aims where the
thing will be by the time the springs catch up, so the thing stays in the
middle rather than the camera chasing it. The camera only blends views that
fit the canvas, and the curves never overshoot, so it stays inside the canvas
and never stops hard at an edge.

The studio draws its stage itself: the player decodes the recording, cut to
the finished timeline, and each decoded frame is composed by the current
renderer straight into a Metal view. A settings change builds a renderer in
about 5 ms (renderers of one recording share the opened master, the
sharing-pill patch, and backgrounds and shadows), and the next frame shows
it. Its controls come from `Kit.swift`, Rolling's design kit: shadcn/ui's dark
zinc colours with one brass-yellow accent, drawn square (no corner radius), Helvetica Neue and Geist Mono (SIL OFL,
in `Resources/Fonts`) at regular weight, and a slider, switch, segmented strip, dropdown (a
floating panel, not the system menu), buttons, preset tiles, list rows and
status built on them. The window has no separate title bar: its top bars run
to the edge, with the traffic lights centred in the sidebar's.

![The studio](docs/studio.jpg)

## License

MIT; see [LICENSE](LICENSE). The Kokoro speech code in `Vendor/KokoroCoreML`
is Apache-2.0 (its `LICENSE` and `NOTICE` are beside it), and the fonts in
`Resources/Fonts` are SIL OFL.
