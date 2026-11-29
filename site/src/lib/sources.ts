// The repository's own words, read when the site builds, for the plain-text
// pages agents read: the README, the agent skill and `rolling help`. Reading
// them here keeps those pages in step with the tool.
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import process from 'node:process'

import download from '../data/download.json'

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

/** `rolling help`: the usage text in CLI.swift, dedented. */
export function usage(): string {
  const source = read('Sources/rolling/CLI.swift')
  const match = /let usage = """\n([\s\S]*?)\n\s*"""/u.exec(source)
  if (!match?.[1]) throw new Error('CLI.swift no longer has `let usage = """…"""`')
  const lines = match[1].split('\n')
  const indent = Math.min(
    ...lines.filter((line) => line.trim()).map((line) => line.length - line.trimStart().length),
  )
  return lines
    .map((line) => line.slice(indent))
    .join('\n')
    .trim()
}

export { download }

/**
 * The zip's address with its checksum on the end, so a new release is a new
 * URL and no cache can hand out the one before it.
 */
export const downloadFile = `${download.file}?v=${download.sha256.slice(0, 12)}`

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
