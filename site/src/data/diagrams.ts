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
    height: 440,
    seed: 17,
    flow: true,
    title:
      'A script an agent writes, or a person or agent driving live, goes into Rolling, which records the real window, the cursor, clicks and keys into a recording folder. Narration lines are added to that folder. From it Rolling renders the video, its captions and the studio preview, as many times as you like.',
    nodes: [
      { id: 'script', x: 16, y: 60, w: 196, h: 84, label: 'script', detail: 'an agent writes it' },
      { id: 'live', x: 16, y: 180, w: 196, h: 84, label: 'live', detail: 'you, or computer use' },
      { id: 'say', x: 268, y: 304, w: 196, h: 84, label: 'narration', detail: 'say lines, any time' },
      {
        id: 'rolling',
        x: 268,
        y: 52,
        w: 196,
        h: 214,
        label: 'Rolling',
        detail: 'the real window\ncursor at 120 Hz\nclicks and keys',
        shape: 'window',
        fill: 'yellow',
      },
      {
        id: 'folder',
        x: 512,
        y: 98,
        w: 186,
        h: 214,
        label: 'recording',
        detail: 'master.mov\nsession.json\nnarration',
      },
      { id: 'video', x: 752, y: 40, w: 192, h: 84, label: 'demo.mp4', detail: 'any look, any shape', fill: 'red' },
      { id: 'captions', x: 752, y: 160, w: 192, h: 84, label: 'captions', detail: '.srt and .vtt' },
      { id: 'studio', x: 752, y: 280, w: 192, h: 84, label: 'studio', detail: 'live preview', fill: 'blue' },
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
    texts: [
      { x: 114, y: 330, text: 'record once', muted: true, anchor: 'middle' },
      { x: 848, y: 426, text: 'render again, any time', muted: true, anchor: 'middle' },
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
    height: 400,
    seed: 23,
    flow: true,
    title:
      'A say line goes to Kokoro, running on the Mac with Core ML, which returns speech and when each word is said. The word timings are fitted to the sound and placed on the recording’s timeline, which renders the mixed audio, burned-in captions and subtitle files, and plays in the studio preview. The voice models download once, only when asked.',
    nodes: [
      { id: 'line', x: 16, y: 150, w: 186, h: 84, label: 'say "…"', detail: 'line, voice, pace' },
      {
        id: 'models',
        x: 252,
        y: 16,
        w: 196,
        h: 76,
        label: 'voice models',
        detail: '240 MB, asked first',
        shape: 'round',
      },
      {
        id: 'kokoro',
        x: 252,
        y: 140,
        w: 196,
        h: 104,
        label: 'Kokoro',
        detail: 'on this Mac\n30× faster than said',
        fill: 'yellow',
      },
      { id: 'words', x: 252, y: 296, w: 196, h: 84, label: 'word timings', detail: 'fitted to the sound' },
      {
        id: 'timeline',
        x: 500,
        y: 140,
        w: 196,
        h: 104,
        label: 'one timeline',
        detail: 'recording time',
        shape: 'window',
      },
      { id: 'video', x: 752, y: 40, w: 192, h: 84, label: 'demo.mp4', detail: 'voice + captions', fill: 'red' },
      { id: 'subs', x: 752, y: 160, w: 192, h: 84, label: 'subtitles', detail: '.srt and .vtt' },
      { id: 'preview', x: 752, y: 280, w: 192, h: 84, label: 'studio', detail: 'the same, live', fill: 'blue' },
    ],
    edges: [
      { from: 'models', to: 'kokoro', dashed: true },
      { from: 'line', to: 'kokoro', carries: 'command' },
      { from: 'kokoro', to: 'words', carries: 'sound' },
      { from: 'words', to: 'timeline', carries: 'sound', bend: 30 },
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
    height: 300,
    seed: 31,
    flow: true,
    title:
      'A recording goes from starting to recording, stopping, saved, rendering and done. From starting or recording it can end failed. Once saved, the recording is safe even if the render fails.',
    nodes: [
      { id: 'starting', x: 16, y: 60, w: 136, h: 64, label: 'starting', shape: 'round' },
      { id: 'recording', x: 178, y: 60, w: 136, h: 64, label: 'recording', shape: 'round', fill: 'red' },
      { id: 'stopping', x: 340, y: 60, w: 136, h: 64, label: 'stopping', shape: 'round' },
      { id: 'saved', x: 502, y: 60, w: 136, h: 64, label: 'saved', shape: 'round', fill: 'yellow' },
      { id: 'rendering', x: 664, y: 60, w: 136, h: 64, label: 'rendering', shape: 'round' },
      { id: 'done', x: 824, y: 60, w: 120, h: 64, label: 'done', shape: 'round', fill: 'blue' },
      { id: 'failed', x: 178, y: 208, w: 136, h: 64, label: 'failed', shape: 'round' },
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
      { x: 650, y: 186, text: 'a failed render still keeps the recording', muted: true, anchor: 'middle' },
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
    height: 420,
    seed: 47,
    flow: true,
    title:
      'The studio has the recordings on the left, the live stage in the middle and the settings panel on the right, with its blocks: preset, background, frame, cursor and input, narration and captions. The gear swaps the panel for Settings. A change shows on the stage from the next frame.',
    nodes: [
      { id: 'list', x: 16, y: 40, w: 168, h: 340, label: 'recordings', detail: 'rename, reveal,\nTrash' },
      {
        id: 'stage',
        x: 214,
        y: 40,
        w: 430,
        h: 340,
        label: 'stage',
        detail: 'plays it as it will render\nspace to play · ⌘R to render',
        shape: 'window',
        fill: 'yellow',
      },
      { id: 'look', x: 690, y: 40, w: 254, h: 60, label: 'preset · background' },
      { id: 'frame', x: 690, y: 118, w: 254, h: 60, label: 'frame · cursor' },
      { id: 'voice', x: 690, y: 196, w: 254, h: 60, label: 'narration', fill: 'red' },
      { id: 'captions', x: 690, y: 274, w: 254, h: 60, label: 'captions', fill: 'red' },
      { id: 'gear', x: 762, y: 352, w: 182, h: 52, label: '⚙ settings', shape: 'round', fill: 'blue' },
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

export const diagrams = { pipeline, narration, phases, studio } as const
