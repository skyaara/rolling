<img src="rolling-blood/app/icon.png" width="96" alt="">

# Rolling

Films real Mac app windows, one or several at once, in real time and with HiDPI support, and turns them
into a polished video. Ask your coding agent for one and it writes a short script, which Rolling plays out
in the app while it films. The camera moves in on clicks, and titles, captions, narration, music and a 3D
camera can all be changed afterwards, from the command line or in the Studio. Cuts, backgrounds and effects come
built in, or can be shaders of your own.

Rolling is written in [Blood](https://github.com/anomalyco/blood).

## Install

Open [Rolling.dmg](https://github.com/skyaara/rolling/releases/latest/download/Rolling.dmg) and drag
Rolling onto Applications. It needs an Apple silicon Mac with macOS 15 or later. The first time it opens,
it adds the `rolling` command.

Or have your agent do it, with the guide at [rolling.aakashreddy.com/setup.md](https://rolling.aakashreddy.com/setup.md).

## Film something

```sh
rolling check                  # are the permissions on?
rolling run demo.js            # film a script
rolling record Finder --for 10s
rolling                        # open the Studio
```

```js
app('Notes')
render({ background: 'sunset' })
click('New Note')
type('Hello')
say('That is a note.')
```

## You choose the apps

The first time a command or an agent uses an app, Rolling asks you on the screen whether it may record and control
it: for an hour, always, or not at all. It asks about the whole screen, System Settings and password managers every time.
Settings > App access in the Studio shows what you allowed, and is where you take it back.

## What is here

| Folder | What is in it |
|---|---|
| [`rolling-blood/`](rolling-blood/README.md) | The app, its command line and the Studio, with everything they can do |
| `rolling-blood/packages/kit/` | The colours, sizes and controls that the app and the site share |
| `rolling-blood/packages/skill/` | The page that teaches agents to use Rolling |
| [`site/`](site/README.md) | [rolling.aakashreddy.com](https://rolling.aakashreddy.com), in Blood as well |

## Build

With Blood 0.0.24:

```sh
cd rolling-blood
blood test
app/bundle.sh                  # makes app/build/Rolling.app
```

[MIT](LICENSE). What Rolling uses from others is in `rolling-blood/app/licenses`, `rolling-blood/app/fonts`
and `site/web/licenses`.
