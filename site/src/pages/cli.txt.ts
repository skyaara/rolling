// /cli.txt: `rolling help`, every command and render option.
import type { APIRoute } from 'astro'

import { usage } from '../lib/sources.js'

export const GET: APIRoute = () =>
  new Response(`${usage()}\n`, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } })
