# Rolling

Films one Mac app window and turns it into a polished video: a background, a camera that moves in on
clicks, a smooth pointer, captions and the app's own sound. Every line is
[Blood](https://github.com/anomalyco/blood) 0.0.24. There is no Swift, C or Objective-C.

Needs macOS 15 or later, with Screen Recording turned on. Scripts also need Accessibility.

## Build

```sh
blood build -o rolling
app/bundle.sh          # the app, built small: --opt z --lto full
```

## Use

`./rolling` opens the Studio. Your recordings are on the left, the one you're working on plays in
the middle, and how it looks is on the right. What you see there is drawn by the same code that
makes the finished video.

Recordings are kept in `Documents/Rolling`. macOS asks once whether Rolling may use Documents, when the
welcome is over. With iCloud's Desktop & Documents turned on, recordings there are uploaded too; Settings,
or `./rolling folder set DIR`, puts them somewhere else.

The first time, it shows what it can do and then sets itself up: the two permissions and the skill
for coding agents. From there you can open a sample in the Studio, or hand a first request to
Claude, Codex or Cursor, which open with it typed in but not sent. For OpenCode it is copied. The video
your agent makes then opens in the Studio.

The first time a command films an app, lists what is in it or works it, Rolling asks on the screen whether it may
record and control that app: for an hour, always, or not at all. Always takes Touch ID or your password, and
after a no it doesn't ask about that app for five minutes. The whole screen, System Settings and password managers are
asked about every time. Settings > App access lists what is allowed and takes it back,
and **Add apps** there allows the ones you choose before anything asks. It can also allow every app at once: any command
on the Mac can then film and work your apps through Rolling unasked, but for those asked about every time and the app the
command is run from. When Rolling can't tell which app that is, it asks. Both take Touch ID or your password. While a question is open, `rolling status` says what it is about.
Versions from before this asked nothing, so the first time this one runs it has macOS forget what it allowed Rolling, and you
turn on Screen Recording and Accessibility once more: a small window beside System Settings has Rolling's icon to drag into the
list. macOS then no longer lets the older versions in.
When the hour is over or you take an app back, filming it stops, and what was filmed is saved.
The answers are in your login Keychain. If another program changes the entry there, Rolling asks again. It can't tell when a
program of yours exchanges the whole Keychain file, so this keeps agents in line, and doesn't make harmful software harmless. A Rolling you built
yourself without the app asks nothing, since it only has the permissions of whatever runs it.

The `rolling` command needs no step of its own. The first time the app opens from an Applications folder
it puts the command in `~/.local/bin`, and adds a line to your shell's settings if new terminal windows
wouldn't look there. `rolling uninstall-cli` takes it out again, and it then stays out.

Rolling opens on your library, with every recording as a card. Click one to open it. **View > Show library** (⌘L), or the
four squares over the list, brings you back.

A recording says **New** until you open it, and **Rendered** once it has a video. The sample always comes
with Rolling: **File > Open the sample** puts a fresh copy in your recordings if you threw it away.

Pictures and shaders you add for a background stay there to pick again, each with a × that removes it.
Settings > Your files lists them with your fonts and presets. Removing a shader, font or preset from
Rolling's own folder moves it to the Trash. A file kept anywhere else is only taken off the list.

- **New recording** lists the windows on this desktop. Pick one or several, or the whole screen,
  press Film, then Stop. Several windows are filmed together in a row, a column, a grid or as they are.
- **Scene, Camera, Motion and Words** hold the background, frame and effects, the 3D camera, zooms and
  the pointer, and captions and narration. The menu above them holds your presets: looks you saved, each
  with a note about what it is for. Rolling comes with none.
- **Render video**, at the bottom right, saves the video next to the recordings. **Export** above it
  opens the format, quality, frame rate and sound. With the settings hidden, both are in a bar under
  the timeline.

While something is filmed, a thin red line hugs each window, and a small pill shows the time, a Stop
button, and the step a script is on. If something goes wrong, the pill says what. None of it shows in
the video. `rolling settings border off`, or the Studio's settings, takes the line away.

### Editing

The timeline under the video is in the video's own time: its clips, then a lane each for zooms, camera
moves, titles and labels, pictures and videos on top, words and music.

Every lane is there from the start, and an empty one says how to put something on it. Things at the same
moment go one above the other. Drag the edge of the timeline, of any lane, or of a side panel to resize it.

- **The needle** has a handle in the times over the timeline: drag it, or press anywhere there. The arrows go a
  frame along, with shift a second. The buttons beside play, and ↑ and ↓, go from cut to cut. With all of
  the video on show, a swipe over the timeline goes through it too.
- **Snapping** (N) lands what is dragged on the needle, a cut, the ends of anything else and the beats of the
  music. A yellow line says so.
- **+**, **-** and the slider bring the timeline closer, as does pinching or a swipe with ⌘. **0** shows all of it
  again. Closer in, the bar along the bottom goes along it.
- The symbol beside a lane puts something on that lane at the needle.
- **Split** (S) parts the clip at the playhead, and **Merge with the next clip** makes two halves one again.
  Drag a clip's ends to trim it, or the clip to move it.
- **Duplicate** (⌘D) puts another one like whatever is chosen right after it.
- **Add** puts in a title, a plain card, a picture, a video, another recording, music, a zoom, a camera
  move, narration or a caption. Files can be dropped on the timeline too.
- Click anything on the timeline to change it: a clip's speed, sound and how it takes over from the one
  before; a title's words, font and colour. Drag a title on the video to place it.
- **Titles** come and go in 13 ways, by letter, word or line. They can be cast in liquid metal, torn, set in a strip of colour,
  filled with a moving shader, stand in the 3D scene, or go behind the window.
- **Label** (L), then a click on something in the video, puts a label on it: words, a line to it and an outline
  round it. It stays on it as it moves, zooms or turns, and can darken all the rest.
- **On top** holds pictures and videos laid over the video, each at any place and size. Drag them about on the video.
- **Music** shows its beats on the timeline, and *Move everything to the beat* puts cuts, titles, cameras
  and zooms on them. The shaders `blood` and `murk` pulse with it.
- **Clips** can take over with liquid that pours over the picture, a dive through it, a whip or a burn, or with a
  cut of your own: a shader that is handed both pictures. *Your own shader…* is at the end of *Comes in*.
- **Camera** stands a 3D camera around the window. Drag the video, or the small room, to go round it;
  scroll to come closer. Eight ready-made places are there, and sliders for the angle, position, size
  and lens. A camera move does the same for a stretch of the video, with its own time and curve.
- **Path** sends a camera move through several places. Start from a ready-made one or your own, put the
  playhead where you like, and move the camera: that adds a place there. Dots on the timeline drag.
- **Effects**, under Scene, are a colour tone, bloom, a sweep of light, soft edges, dark corners and
  film grain. **Shader over the video** has eight more, and takes your own. All are off to begin with.
- **Fonts**: *Add a font…* in either font menu, or drop a .ttf or .otf on the window. Nothing is
  installed on the Mac; the file is kept beside your recordings.

The recording itself is never changed, and everything undoes.

### Editing from a terminal, or by an agent

Everything on the timeline has a command, in seconds of the video. An open Studio shows each change as
it is made.

```sh
./rolling timeline "My take"
./rolling edit "My take" --json
./rolling cut "My take" 0 1.2
./rolling camera "My take" --from 4 --to 7 --angle left --drift 6
./rolling camera "My take" --at 8 --path "0 left, 2 turn=10 tilt=20, 4 front size=1.2"
./rolling title "My take" "Orders in a minute" --at 0.2 --for 2 --font ~/Fonts/Mine.ttf
./rolling note "My take" "Send it to your team" --on "Share" --at 6 --dim 0.4
./rolling add "My take" logo.png --at 3 --for 4 --place 0.85,0.15 --size 0.15
./rolling look "My take" --effect crt --effect.lines 0.3
./rolling change "My take" title 1 --size 0.1
./rolling move "My take" title 1 --at 4
./rolling merge "My take" 2
./rolling edit "My take" changes.js
./rolling undo "My take"
./rolling render "My take" --sheet all.png
```

`changes.js` holds many changes, as a Psychoscript. All of them are made, or none:

```js
const t = title('Orders in a minute', { at: 0.2, for: 2 })
t.change({ size: 0.12, metal: 1 })
for (const c of video().clicks) zoom({ from: c.at - 0.3, to: c.at + 1, x: c.x, y: c.y })
```

`--sheet` puts the titles, labels, joins, captions and clicks of a video on one picture, so an agent can look at its work.
`edit` takes it too, so one command makes the changes and shows them, and with `--try` nothing is saved.
`./rolling help edit` has the rest.

### Filming part of it again

```sh
./rolling run part.js --into "My take" --over 4-7.5
./rolling add "My take" "Another take" --at 12
```

The first films a script and puts it in place of that stretch. The second adds a recording you have. Both
are made to look like the video they go in. The part stays a recording of its own: change it, then
`./rolling change "My take" clip 3 --refresh`.

### Files nothing uses

Narration that was said again, and pictures, videos and music that were taken out, go to the Trash once
no video uses them and nothing that can be undone would bring them back. `./rolling clean --check` lists
them. *Move unused files to the Trash* in Settings, or `./rolling settings clean-up off`, turns it off.

### Sharper than the screen

An app that can draw its contents larger can be filmed with more pixels, so close-ups stay sharp:
`--zoomed 2`, or `zoomed 2` in a script, films a window at 2 times its size and treats it as its usual
one. On a Retina Mac that is 4 pixels to a point. With several
screens, a window that is given a size goes to the sharpest one with room for it. A hidden display is used
when none has.

### ElevenLabs

Add your key in Settings, under Voices, or with `./rolling key elevenlabs` in Terminal. It is kept in the
Keychain. Then captions can be made from the sound of a recording, and its voices can read narration. Only the
sound or words you ask for are sent. Agents can use the key through Rolling, but aren't shown it, so never paste it
in a chat. They do spend your credits: give Rolling a key of its own, with a credit limit, in your ElevenLabs
settings. So far this is tested against a stand-in, not the real service.

### The whole window as a rectangle

Slide **Corners** to Square. macOS's round corners are filled in with the window's own colour, so
nothing is cropped. **Window buttons** hides the three buttons. The rest of the top stays, since many
apps keep tabs and tools there. For a video that is nothing but the window, also set **Padding** to 0
and **Shape** to Fit.

```sh
./rolling render "My take" --corners 0 --window-buttons off --padding 0 --shape fit
```

### From a terminal

```sh
./rolling windows
./rolling record Finder --for 10s
./rolling record Finder Notes --layout row
./rolling run demo.js
./rolling render "My take" video.mp4 --shape 9:16 --background ember
./rolling sync "My take" --preview
./rolling help
```

`./rolling help all` prints every command and option.

To write a shader, give it a `shade` function and list its settings. Each becomes a control:

```wgsl
struct Params {
  // @color default(#1b2a5c)
  sky: vec3f,
  // @range(0, 2) step(0.01) default(0.5)
  speed: f32,
}

fn shade(uv: vec2f, px: vec2f) -> vec4f {
  return vec4f(params.sky * (0.8 + 0.2 * sin(uv.x * 6.0 + frame.time * params.speed)), 1.0);
}
```

What takes long to work out but changes gently from place to place can go in `fn field(px: vec2f) -> vec4f`.
`shade` then reads `field(px)`, which is worked out on a coarse grid and blended in between. `blood` adds
up its pools and drops so.

A shader that calls `picture(uv)` goes over the finished video instead of behind it.
`./rolling shader check mine.wgsl --on photo.png --png out.png` shows what it does.

Scripts are Psychoscript: JavaScript or TypeScript, run by the [Psychoscript](https://github.com/anomalyco/psychoscript)
engine that is built into Rolling, so nothing else has to be installed. A script says what to film, then
what to do, and can read the app as it films:

```js
import { signIn } from './shared.js'

app('Notes')
render({ background: 'sunset' })

for (const name of args.names.split(',')) {
  click('New Note')
  type(name)
  wait(name)
}
if (has('Saved')) say(`There are ${findAll({ role: 'cell' }).length} notes now.`)
camera({ path: t => ({ turn: 25 * Math.cos(t), tilt: 10 * Math.sin(t) }), for: 4 })
```

`./rolling run demo.js --set names=Ana,Ben` films it. `./rolling edit "My take" changes.js` edits a
recording the same way. `./rolling help script` has the rest.

In the Studio, choose Run a script from the File menu (Cmd-Shift-S), or drag the file onto the window.
A script that names an app is filmed, and the recording opens when it is done. One that doesn't changes
the recording that is open, and one undo takes it all back.

Steps find things by the name Accessibility gives them. `./rolling elements APP` lists those.

Stay on the window's desktop while filming. If you swipe away, the video is blank for that stretch.

## Voices

Narration uses Kokoro when its files are in `~/Library/Application Support/Rolling/kokoro`. Otherwise it
uses the Mac's own voices. `./rolling voices` lists both. The first line after a new build can take about
20 seconds, while macOS prepares the voices.

## The app, and updates

`app/bundle.sh` makes the Mac app. `app/release.sh NOTES` makes the files for a new version, checked by
Apple: a zip and `rolling.json` for copies that update themselves, and `Rolling.dmg` for people. It
publishes nothing. Put all three on the newest GitHub release, tagged `v` and the version, and each copy
offers it within a day. A copy only takes a version that is newer and signed by the same maker, so an
unsigned build can't update itself.

## Files

| Folder | What is in it |
|---|---|
| `src/main.blood` | Picks the command, or opens the app |
| `src/commands/` | Every command and its help. `film/` is filming, `edits/` is changing a recording |
| `src/scripts/` | Psychoscript: `program/` runs one, `script/` is what it can say, `actor/` does it in other apps |
| `src/filming/` | Films windows: `capture/`, limits, the pill, the border, the hidden 2x display, and saving what a crash cut short |
| `src/recording/` | A recording on disk: what happened, where the pointer went, what was changed, the words of its narration and captions, the camera's paths, and how it looks, which is `look/` |
| `src/picture/` | Draws a frame, for the Studio and the finished video alike: `scene/` puts it together, `shaders/`, `words/` for titles and captions, `video/` for playing and exporting |
| `src/sound/` | Speaks narration, with Kokoro's voices in `kokoro/`, ElevenLabs in `eleven/`, music and its beats |
| `src/studio/` | The Studio: `panes/` is what is on screen, `settings/` the panel, `timeline/`, and `welcome/` |
| `src/system/` | The menu bar, windows and panels in `bar/`, the keyboard, orders from one Rolling to another, work in the background, and updates |
| `src/proofs/` | What is proved or checked at length. `VERIFICATION.md` says what, and how far it goes |
| `packages/kit/` | The design system: colours, sizes, and the controls in `parts/` |
| `packages/mac/` | Every macOS function the app calls, and no decisions |
| `packages/phonemes/` | Turns written English into the sounds a voice says. It can't reach files or the network |
| `packages/skill/` | The page that teaches agents to use Rolling, which the site has too |
| `packages/psychoscript/` | Runs Psychoscript |
| `packages/showcase/` | A program that shows every part of the kit: `tools/showcase.sh`. It is never part of the app |
| `app/` | Makes the Mac app: `app/bundle.sh rolling` |
| `app/film/` | The scripts that film and cut the clips in the welcome and on the site, and the sample: `app/film/film.sh rolling shoot`, then `cut`; `sample` films and cuts the sample |
| `tools/` | For working on Rolling: `format.py` lays the source out, `showcase.sh` opens the kit's pages |

Each folder builds on the ones before it and uses none after it: `recording`, `system`, `sound`, `picture`,
`filming`, `scripts`, `commands`, `studio`, then `main.blood`. `src/proofs/folders_tests.blood` fails if one does.

Tests are beside what they test, in `*_tests.blood`. A folder within one of these has the same namespace as
the folder it is in, so its files see each other's names.

Source is laid out by `python3 tools/format.py FILES`: a statement a line, and no line past 120.
