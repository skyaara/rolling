// The hand-drawn diagrams on the home page, the controls page and the docs,
// each with the numbered explanation printed under it. Steps name the nodes
// they explain; the first node of each step gets the step's number drawn on
// its corner.
import { type Doodle } from '../lib/doodle.js'

export interface Step {
  readonly nodes: readonly string[]
  readonly title: string
  readonly text: string
}

export interface Explained {
  readonly doodle: Doodle
  readonly steps: readonly Step[]
}

const pipeline: Explained = {
  doodle: {
    width: 960,
    height: 462,
    seed: 17,
    flow: true,
    title:
      'A script an agent writes, or a person or agent driving live, goes into Rolling, which records the real window, the cursor, clicks and keys into a recording folder. Narration lines are added to that folder. From it Rolling renders the video, its captions and the studio preview, as many times as you like.',
    zones: [
      { x: 8, y: 8, w: 220, h: 444, label: 'drive it' },
      { x: 248, y: 8, w: 440, h: 444, label: 'record once' },
      { x: 708, y: 8, w: 244, h: 444, label: 'render again, any time' },
    ],
    nodes: [
      { id: 'script', x: 28, y: 64, w: 180, h: 160, label: 'script', detail: 'an agent\nwrites it', icon: 'script' },
      { id: 'live', x: 28, y: 256, w: 180, h: 160, label: 'live', detail: 'you, or\ncomputer use', icon: 'cursor' },
      {
        id: 'rolling',
        x: 268,
        y: 64,
        w: 200,
        h: 196,
        label: 'Rolling',
        detail: 'the real window\ncursor at 120 Hz\nclicks and keys',
        shape: 'window',
        fill: 'yellow',
      },
      { id: 'say', x: 268, y: 290, w: 200, h: 136, label: 'narration', detail: 'say lines,\nany time', icon: 'wave' },
      {
        id: 'folder',
        x: 508,
        y: 150,
        w: 160,
        h: 196,
        label: 'recording',
        detail: 'master.mov\nsession.json\nnarration',
        icon: 'folder',
      },
      { id: 'video', x: 728, y: 64, w: 204, h: 112, label: 'demo.mp4', detail: 'any look\nany shape', fill: 'red', icon: 'film' },
      { id: 'captions', x: 728, y: 196, w: 204, h: 112, label: 'captions', detail: '.srt and .vtt', icon: 'captions' },
      { id: 'studio', x: 728, y: 328, w: 204, h: 112, label: 'studio', detail: 'live preview', fill: 'blue', icon: 'play' },
    ],
    edges: [
      { from: 'script', to: 'rolling', carries: 'command' },
      { from: 'live', to: 'rolling', carries: 'command' },
      { from: 'rolling', to: 'folder' },
      { from: 'say', to: 'folder', carries: 'sound' },
      { from: 'folder', to: 'video' },
      { from: 'folder', to: 'captions' },
      { from: 'folder', to: 'studio', both: true },
    ],
  },
  steps: [
    {
      nodes: ['script', 'live'],
      title: 'Drive the app',
      text: 'An agent writes a script and Rolling performs it, with eased mouse paths and human typing. Or you, or an agent using the computer, drive it live while Rolling watches.',
    },
    {
      nodes: ['rolling'],
      title: 'Record the real window',
      text: 'ScreenCaptureKit captures only that window at full Retina resolution, up to 60 fps. The cursor is sampled at 120 Hz, and clicks and keys are logged on the same clock.',
    },
    {
      nodes: ['folder', 'say'],
      title: 'Keep everything',
      text: 'The master, the session and the narration stay in one folder. Add or change narration lines whenever you like. Nothing is baked in.',
    },
    {
      nodes: ['video', 'captions', 'studio'],
      title: 'Render, then render again',
      text: 'The background, zooms, cursor, captions and voice are applied when it renders. Change the look in the studio and render again. You never have to record again.',
    },
  ],
}

const narration: Explained = {
  doodle: {
    width: 960,
    height: 470,
    seed: 23,
    flow: true,
    title:
      'A say line goes to Kokoro, running on the Mac with Core ML, which returns speech and when each word is said. The word timings are fitted to the sound and placed on the recording’s timeline, which renders the mixed audio, burned-in captions and subtitle files, and plays in the studio preview. The voice models download once, only when asked.',
    zones: [{ x: 212, y: 8, w: 300, h: 454, label: 'on this Mac, nothing sent' }],
    nodes: [
      { id: 'line', x: 8, y: 166, w: 160, h: 150, label: 'say "…"', detail: 'line, voice,\npace', icon: 'script' },
      {
        id: 'models',
        x: 236,
        y: 48,
        w: 252,
        h: 84,
        label: 'voice models',
        detail: '240 MB, asked first',
        shape: 'round',
        icon: 'download',
      },
      {
        id: 'kokoro',
        x: 236,
        y: 176,
        w: 252,
        h: 124,
        label: 'Kokoro',
        detail: 'Neural Engine\n30× faster than said',
        fill: 'yellow',
        icon: 'chip',
      },
      { id: 'words', x: 236, y: 344, w: 252, h: 92, label: 'word timings', detail: 'fitted to the sound', icon: 'wave' },
      {
        id: 'timeline',
        x: 532,
        y: 166,
        w: 168,
        h: 150,
        label: 'one timeline',
        detail: 'recording time',
        shape: 'window',
      },
      { id: 'video', x: 740, y: 40, w: 208, h: 112, label: 'demo.mp4', detail: 'voice +\ncaptions', fill: 'red', icon: 'film' },
      { id: 'subs', x: 740, y: 180, w: 208, h: 112, label: 'subtitles', detail: '.srt and .vtt', icon: 'captions' },
      { id: 'preview', x: 740, y: 320, w: 208, h: 112, label: 'studio', detail: 'the same,\nlive', fill: 'blue', icon: 'play' },
    ],
    edges: [
      { from: 'models', to: 'kokoro', dashed: true },
      { from: 'line', to: 'kokoro', carries: 'command' },
      { from: 'kokoro', to: 'words', carries: 'sound' },
      { from: 'words', to: 'timeline', carries: 'sound', bend: 24 },
      { from: 'kokoro', to: 'timeline', carries: 'sound' },
      { from: 'timeline', to: 'video' },
      { from: 'timeline', to: 'subs' },
      { from: 'timeline', to: 'preview' },
    ],
  },
  steps: [
    {
      nodes: ['line'],
      title: 'Write a line',
      text: 'In a script, while recording, or afterwards. Pick one of 28 voices and a pace. One voice speaks at a time, and a line never talks over the one before it.',
    },
    {
      nodes: ['kokoro', 'models'],
      title: 'Spoken on your Mac',
      text: 'Kokoro runs on the Neural Engine and GPU, with no service and nothing sent anywhere. The models download once, and only after Rolling asks.',
    },
    {
      nodes: ['words'],
      title: 'Every word timed',
      text: 'Each word’s time comes from the speech model and is then fitted to where its sound starts and stops, so a caption word never lights up during a pause.',
    },
    {
      nodes: ['timeline', 'video', 'subs', 'preview'],
      title: 'One timeline everywhere',
      text: 'The render, the subtitle files and the studio’s player all read the same timeline, and rolling sync checks them to within 12 ms.',
    },
  ],
}

const phases: Explained = {
  doodle: {
    width: 960,
    height: 320,
    seed: 31,
    flow: true,
    title:
      'A recording goes from starting to recording, stopping, saved, rendering and done. From starting or recording it can end failed. Once saved, the recording is safe even if the render fails.',
    zones: [{ x: 482, y: 16, w: 474, h: 150, label: 'safe on disk from here' }],
    nodes: [
      { id: 'starting', x: 8, y: 80, w: 124, h: 64, label: 'starting', shape: 'round' },
      { id: 'recording', x: 172, y: 80, w: 124, h: 64, label: 'recording', shape: 'round', fill: 'red' },
      { id: 'stopping', x: 336, y: 80, w: 124, h: 64, label: 'stopping', shape: 'round' },
      { id: 'saved', x: 500, y: 80, w: 124, h: 64, label: 'saved', shape: 'round', fill: 'yellow' },
      { id: 'rendering', x: 664, y: 80, w: 124, h: 64, label: 'rendering', shape: 'round' },
      { id: 'done', x: 826, y: 80, w: 112, h: 64, label: 'done', shape: 'round', fill: 'blue' },
      { id: 'failed', x: 172, y: 236, w: 124, h: 64, label: 'failed', shape: 'round', fill: 'chrome' },
    ],
    edges: [
      { from: 'starting', to: 'recording' },
      { from: 'recording', to: 'stopping' },
      { from: 'stopping', to: 'saved' },
      { from: 'saved', to: 'rendering' },
      { from: 'rendering', to: 'done' },
      { from: 'starting', to: 'failed', dashed: true },
      { from: 'recording', to: 'failed', dashed: true },
    ],
    texts: [
      { x: 719, y: 222, text: 'a failed render still keeps the recording', muted: true, anchor: 'middle' },
      { x: 719, y: 252, text: 'render it again any time', muted: true, anchor: 'middle' },
    ],
  },
  steps: [
    {
      nodes: ['starting', 'recording'],
      title: 'Starting, then recording',
      text: 'Only one recording runs at a time. It won’t start while the screen is locked or the disk is too full.',
    },
    {
      nodes: ['stopping', 'saved'],
      title: 'Stopped and saved',
      text: 'Ctrl-C, rolling stop, a guard or a closed window all stop it the same way. Once saved, the recording is safe.',
    },
    {
      nodes: ['rendering', 'done'],
      title: 'Rendered',
      text: 'If a render fails, the error is reported and the recording is kept. Render it again any time.',
    },
    {
      nodes: ['failed'],
      title: 'Failed',
      text: 'Nothing usable was recorded, for example because the app never opened. rolling status says which phase it is in.',
    },
  ],
}

const studio: Explained = {
  doodle: {
    width: 960,
    height: 480,
    seed: 47,
    flow: true,
    title:
      'The studio has the recordings on the left, the live stage in the middle and the settings panel on the right, with its blocks: preset, background, frame, cursor and input, narration and captions. The gear swaps the panel for Settings. A change shows on the stage from the next frame.',
    zones: [{ x: 8, y: 8, w: 944, h: 464, label: 'the studio window' }],
    nodes: [
      { id: 'list', x: 28, y: 64, w: 148, h: 388, label: 'recordings', detail: 'rename, reveal,\nTrash', icon: 'list' },
      {
        id: 'stage',
        x: 232,
        y: 64,
        w: 344,
        h: 388,
        label: 'stage',
        detail: 'plays it as it will render\nspace to play · ⌘R to render',
        shape: 'window',
        fill: 'yellow',
        icon: 'play',
      },
      { id: 'look', x: 656, y: 64, w: 276, h: 64, label: 'background', icon: 'sliders' },
      { id: 'frame', x: 656, y: 142, w: 276, h: 64, label: 'frame · cursor', icon: 'shapes' },
      { id: 'voice', x: 656, y: 220, w: 276, h: 64, label: 'narration', fill: 'red', icon: 'wave' },
      { id: 'captions', x: 656, y: 298, w: 276, h: 64, label: 'captions', fill: 'red', icon: 'captions' },
      { id: 'gear', x: 700, y: 384, w: 232, h: 64, label: 'settings', shape: 'round', fill: 'blue', icon: 'gear' },
    ],
    edges: [
      { from: 'list', to: 'stage' },
      { from: 'look', to: 'stage', carries: 'command' },
      { from: 'frame', to: 'stage', carries: 'command' },
      { from: 'voice', to: 'stage', carries: 'sound' },
      { from: 'captions', to: 'stage', carries: 'command' },
    ],
  },
  steps: [
    {
      nodes: ['list'],
      title: 'Pick a recording',
      text: 'Everything in the save folder, newest first. The list updates when an agent records or renames something from the command line.',
    },
    {
      nodes: ['stage'],
      title: 'A live stage',
      text: 'Each frame is composed from the master with the current settings, so a change shows on the next frame, whether it is playing or paused.',
    },
    {
      nodes: ['look', 'frame'],
      title: 'Shape the look',
      text: 'Presets, backgrounds and shaders, the frame’s shape, padding and corners, and the cursor, clicks and keys. Each block folds away.',
    },
    {
      nodes: ['voice', 'captions'],
      title: 'Voice it and caption it',
      text: 'Choose a voice and pace, play a sample, and re-voice every line. Style the captions with any font, colour, plate or position.',
    },
    {
      nodes: ['gear'],
      title: 'Settings in the same panel',
      text: 'The gear swaps the panel for Settings: the safety guards that stop a recording, the studio’s accent colour, and the save folder.',
    },
  ],
}

const apps: Explained = {
  doodle: {
    width: 960,
    height: 420,
    seed: 23,
    flow: true,
    title:
      'Several apps, an editor and a browser, are placed side by side. Saving in the editor changes the page in the browser. Rolling records the one region of the screen holding them all, live, and renders a video where each window keeps its own corners and shadow.',
    zones: [
      { x: 8, y: 8, w: 420, h: 404, label: 'your apps, side by side' },
      { x: 448, y: 8, w: 240, h: 404, label: 'one take' },
      { x: 708, y: 8, w: 244, h: 404, label: 'the video' },
    ],
    nodes: [
      { id: 'editor', x: 28, y: 64, w: 180, h: 150, label: 'Zed', detail: 'style.css', shape: 'window', icon: 'script' },
      { id: 'browser', x: 228, y: 64, w: 180, h: 150, label: 'Safari', detail: 'the page', shape: 'window', icon: 'play' },
      { id: 'layout', x: 28, y: 262, w: 380, h: 110, label: 'row, column or grid', detail: 'placed for you, sized to fit', icon: 'shapes' },
      {
        id: 'region',
        x: 468,
        y: 110,
        w: 200,
        h: 200,
        label: 'Rolling',
        detail: 'one region\nevery window\nat the same time',
        shape: 'window',
        fill: 'yellow',
      },
      { id: 'film', x: 728, y: 110, w: 204, h: 200, label: 'demo.mp4', detail: 'each window keeps\nits corners\nand shadow', fill: 'red', icon: 'film' },
    ],
    edges: [
      { from: 'editor', to: 'browser', carries: 'command', label: 'save' },
      { from: 'browser', to: 'region' },
      { from: 'layout', to: 'region', dashed: true },
      { from: 'region', to: 'film' },
    ],
  },
  steps: [
    {
      nodes: ['editor', 'browser'],
      title: 'Name the apps',
      text: 'A script lists apps in place of app. A step that says "in" acts in that app: Rolling finds its labels there and brings it to the front to type.',
    },
    {
      nodes: ['layout'],
      title: 'Placed for you',
      text: 'The windows go in a row, a column, or a grid from four apps up, and are laid out again around any that keep their own size.',
    },
    {
      nodes: ['region'],
      title: 'Recorded together',
      text: 'One region of the screen holds them all, so what one app does shows in the others in the same frame. They have to be on the Space in front.',
    },
    {
      nodes: ['film'],
      title: 'Rendered as windows',
      text: 'Each window keeps its own corners and shadow over the background, and the recording indicator is painted out of every one.',
    },
  ],
}

const together: Explained = {
  doodle: {
    width: 960,
    height: 380,
    seed: 31,
    flow: true,
    title:
      'A together step holds two lists of steps. Rolling starts them at the same time, each with a cursor of its own: one types an equation into Grapher while the other clicks through a sum in Calculator. The video draws both cursors.',
    zones: [
      { x: 8, y: 8, w: 300, h: 364, label: 'one together step' },
      { x: 328, y: 8, w: 300, h: 364, label: 'at the same time' },
      { x: 648, y: 8, w: 304, h: 364, label: 'the video' },
    ],
    nodes: [
      { id: 'one', x: 28, y: 70, w: 260, h: 110, label: 'list 1', detail: 'types in Grapher', icon: 'list' },
      { id: 'two', x: 28, y: 210, w: 260, h: 110, label: 'list 2', detail: 'clicks in Calculator', icon: 'list' },
      {
        id: 'run',
        x: 348,
        y: 80,
        w: 260,
        h: 230,
        label: 'Rolling',
        detail: 'starts them at once\nkeys straight to the app\nclicks take turns',
        shape: 'window',
        fill: 'yellow',
      },
      { id: 'cursors', x: 668, y: 80, w: 264, h: 230, label: 'two cursors', detail: 'each drawn\nwhere its list is', fill: 'blue', icon: 'cursor' },
    ],
    edges: [
      { from: 'one', to: 'run', carries: 'command' },
      { from: 'two', to: 'run', carries: 'command' },
      { from: 'run', to: 'cursors' },
    ],
  },
  steps: [
    {
      nodes: ['one', 'two'],
      title: 'Lists of steps',
      text: 'Each list can pause, move, click, type, press a key, wait or mark, in the app its first step names.',
    },
    {
      nodes: ['run'],
      title: 'Run at once',
      text: 'Typing goes straight to its list’s app. Clicks share the one real mouse, a moment each, and bring their app forward, so give the typing to one list.',
    },
    {
      nodes: ['cursors'],
      title: 'A cursor each',
      text: 'The video draws every list’s cursor gliding and clicking on its own. The first one carries on afterwards.',
    },
  ],
}

export const diagrams = { pipeline, narration, phases, studio, apps, together } as const
