// /skill.md: the Rolling agent skill, to drop into an agent's skills folder.
import type { APIRoute } from 'astro'

import { skill } from '../lib/sources.js'

export const GET: APIRoute = () =>
  new Response(`${skill()}\n`, { headers: { 'Content-Type': 'text/markdown; charset=utf-8' } })
