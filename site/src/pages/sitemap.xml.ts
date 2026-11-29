// /sitemap.xml: every page, found from the page files so a new one is never left out.
import type { APIRoute } from 'astro'

const pages = Object.keys(import.meta.glob('./**/*.astro'))
  .filter((file) => !file.includes('/_') && !file.includes('['))
  .map((file) =>
    file
      .replace(/^\./u, '')
      .replace(/\.astro$/u, '')
      .replace(/\/index$/u, '')
      .replace(/^$/u, '/'),
  )
  .filter((path) => path !== '/404')
  .sort()

export const GET: APIRoute = ({ site }) => {
  const urls = pages
    .map((path) => `  <url><loc>${new URL(path, site).href}</loc></url>`)
    .join('\n')
  return new Response(
    `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`,
    { headers: { 'Content-Type': 'application/xml; charset=utf-8' } },
  )
}
