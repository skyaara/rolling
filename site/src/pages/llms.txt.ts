// /llms.txt: what Rolling is and where its plain-text docs are, for agents
// (https://llmstxt.org).
import type { APIRoute } from 'astro'

import { brewInstall, download, downloadFile, downloadZip, megabytes } from '../lib/sources.js'

export const GET: APIRoute = ({ site }) => {
  const url = (path: string) => new URL(path, site).href
  const body = `# Rolling

> Rolling records any Mac app's real window and renders it as a polished demo video: a moving background, a camera that zooms to each click, a smooth drawn cursor, key pills, narration spoken on the Mac by Kokoro, and word-by-word captions. An agent writes a JSON script and Rolling performs it, or a person or agent drives the app live while Rolling records. It is one binary: a command-line tool and a native studio app, for macOS ${download.macos} or later.

Rolling never redraws the app: it records real frames with ScreenCaptureKit and keeps the master, so any recording can be rendered again with a new look, shape or voice without recording again. Narration runs on the Mac's Neural Engine; nothing is sent to a service. The voice models (about 240 MB) download once, only when asked.

## For agents

- [Agent skill](${url('/skill.md')}): how an agent should record a demo with Rolling, as a SKILL.md to install
- [Command-line reference](${url('/cli.txt')}): \`rolling help all\`, every command, render option and script step
- [Everything in one file](${url('/llms-full.txt')}): the README, the skill and the command-line reference together

## Docs

- [Getting started](${url('/docs')}): install, the two permissions, the first recording
- [Scripts and live](${url('/docs/scripts')}): the script format, targets, live recording
- [Narration and captions](${url('/docs/narration')}): voices, say steps, caption styling, sync checks
- [Looks](${url('/docs/looks')}): backgrounds, shaders, presets and render options
- [Agents and safety](${url('/docs/agents')}): guards that stop a recording, phases, rolling status
- [Controls](${url('/controls')}): every studio control with its command-line flag

## Download

- [Rolling-${download.version}.dmg](${downloadFile}): Rolling.app ${download.version}, ${megabytes(download.dmgBytes)}, signed with a Developer ID${download.notarized ? ' and notarized' : ', not yet notarized'}; SHA-256 ${download.dmgSha256}. Also as [a zip](${downloadZip}), or \`${brewInstall}\`
- [Download page](${url('/download')}): installing it, putting \`rolling\` on the PATH, and the releases
- [Appcast](${url('/appcast.xml')}): every release, as Sparkle reads it

## Optional

- [Recordings](${url('/recordings')}): example films with the commands that made them
`
  return new Response(body, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } })
}
