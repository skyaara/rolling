// /cli.txt: `rolling help all`: every command, render option and script step.
import type { APIRoute } from 'astro'

import { scriptsHelp, usage } from '../lib/sources.js'

export const GET: APIRoute = () =>
  new Response(`${usage()}\n\n${scriptsHelp()}\n`, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } })
