// /appcast.xml: Sparkle's feed, which Rolling's "Check for Updates…" and
// its automatic checks read. One item per release in releases.json (which
// scripts/release.sh writes), newest first, each with its EdDSA signature.
import type { APIRoute } from 'astro'

import { releases } from '../lib/sources.js'

const escape = (text: string) =>
  text.replace(/&/gu, '&amp;').replace(/</gu, '&lt;').replace(/>/gu, '&gt;').replace(/"/gu, '&quot;')

export const GET: APIRoute = ({ site }) => {
  const items = releases
    .map((release) => {
      const notes = release.notes.length
        ? `<ul>${release.notes.map((note) => `<li>${escape(note)}</li>`).join('')}</ul>`
        : `<p>Rolling ${escape(release.version)}.</p>`
      return `    <item>
      <title>Rolling ${escape(release.version)}</title>
      <pubDate>${new Date(release.date).toUTCString()}</pubDate>
      <sparkle:version>${escape(release.build)}</sparkle:version>
      <sparkle:shortVersionString>${escape(release.version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${escape(release.macos)}</sparkle:minimumSystemVersion>
      <description>${escape(notes)}</description>
      <enclosure url="${new URL(release.file, site).href}" length="${release.bytes}" type="application/octet-stream" sparkle:edSignature="${escape(release.edSignature)}"/>
    </item>`
    })
    .join('\n')
  return new Response(
    `<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Rolling</title>
    <link>${new URL('/download', site).href}</link>
    <description>Rolling for Mac, release by release.</description>
    <language>en</language>
${items}
  </channel>
</rss>
`,
    { headers: { 'Content-Type': 'application/xml; charset=utf-8' } },
  )
}
