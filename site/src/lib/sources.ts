// The repository's own words, read when the site builds, for the plain-text
// pages agents read: the README, the agent skill and `rolling help`. Reading
// them here keeps those pages in step with the tool.
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import process from 'node:process'

import download from '../data/download.json'
import releaseList from '../data/releases.json'

const repo = resolve(process.cwd(), '..')
const read = (path: string) => readFileSync(resolve(repo, path), 'utf8')

/** The README, without its leading icon. */
export function readme(): string {
  return read('README.md')
    .replace(/^<img[^>]*>\s*/u, '')
    .trim()
}

/** The agent skill, front matter and all, as `npx skills` or Claude Code install it. */
export function skill(): string {
  return read('skills/rolling/SKILL.md').trim()
}

/** A Swift multi-line string `let NAME = """…"""` in a source file, dedented, its escapes undone. */
function swiftString(file: string, name: string): string {
  const source = read(file)
  const match = new RegExp(`let ${name} = """\\n([\\s\\S]*?)\\n\\s*"""`, 'u').exec(source)
  if (!match?.[1]) throw new Error(`${file} no longer has \`let ${name} = """…"""\``)
  const lines = match[1].split('\n')
  const indent = Math.min(
    ...lines.filter((line) => line.trim()).map((line) => line.length - line.trimStart().length),
  )
  return lines
    .map((line) => line.slice(indent))
    .join('\n')
    .replace(/\\\\/gu, '\\')
    .trim()
}

/** `rolling help all`, less the script format: every command and render option, from CLI.swift. */
export const usage = () => swiftString('Sources/rolling/CLI.swift', 'usage')

/** `rolling help scripts`: the script format, from Help.swift. */
export const scriptsHelp = () => swiftString('Sources/rolling/Help.swift', 'scripts')

/** `rolling help apps`: several apps in one video, and steps at the same time. */
export const appsHelp = () => swiftString('Sources/rolling/Help.swift', 'apps')

export { download }

export interface Release {
  version: string
  build: string
  date: string
  macos: string
  file: string
  bytes: number
  sha256: string
  edSignature: string
  /** The disk image, on releases since the DMG came in (0.1.1). */
  dmg?: string
  dmgBytes?: number
  dmgSha256?: string
  notes: string[]
}

/** Every release scripts/release.sh shipped, newest first: the appcast and the download page's list. */
export const releases: Release[] = releaseList as Release[]

/** The newest release's disk image, on its GitHub release: a new release is a new URL. */
export const downloadFile = download.dmg

/** The same release as a zip, which Sparkle updates from. */
export const downloadZip = download.file

/** Installs Rolling with Homebrew, from the tap scripts/cask.sh keeps. */
export const brewInstall = 'brew install --cask skyaara/tap/rolling'

/** Every release, with its notes and zip, on GitHub. */
export const releasesPage = download.file.replace(/\/download\/.*$/u, '')

/** The repository. */
export const repository = releasesPage.replace(/\/releases$/u, '')

export const megabytes = (bytes: number) => `${(bytes / 1_000_000).toFixed(1)} MB`

/** Rolling as schema.org describes software, for the pages that offer it. */
export function softwareApplication(site: URL | undefined, downloadPath: string) {
  return {
    '@context': 'https://schema.org',
    '@type': 'SoftwareApplication',
    name: 'Rolling',
    description:
      'Records any Mac app’s real window and renders a demo video with zooms, a smooth cursor, on-device narration and word-by-word captions.',
    operatingSystem: `macOS ${download.macos} or later, Apple silicon`,
    applicationCategory: 'MultimediaApplication',
    softwareVersion: download.version,
    fileSize: megabytes(download.bytes),
    downloadUrl: new URL(downloadPath, site).href,
    screenshot: new URL('/films/hero.jpg', site).href,
    offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
  }
}
