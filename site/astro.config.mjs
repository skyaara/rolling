import process from 'node:process'

import { defineConfig } from 'astro/config'

export default defineConfig({
  output: 'static',
  site: process.env.ROLLING_SITE_URL ?? 'https://rolling.aakashreddy.com',
  base: process.env.ROLLING_SITE_BASE ?? '/',
  trailingSlash: 'never',
  // Keep the space between text and an inline element that starts the next source line.
  compressHTML: false,
  devToolbar: {
    enabled: false,
  },
  server: { port: 4371 },
  build: {
    // /recordings.html, which Pages serves at /recordings with no redirect to a slash.
    format: 'file',
  },
})
