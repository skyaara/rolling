// /llms-full.txt: the README, the agent skill and `rolling help` in one file.
import type { APIRoute } from 'astro'

import { appsHelp, readme, scriptsHelp, skill, usage } from '../lib/sources.js'

export const GET: APIRoute = () =>
  new Response(
    `${readme()}\n\n---\n\n# Agent skill (SKILL.md)\n\n${skill()}\n\n---\n\n# rolling help all\n\n\`\`\`text\n${usage()}\n\n${scriptsHelp()}\n\n${appsHelp()}\n\`\`\`\n`,
    { headers: { 'Content-Type': 'text/plain; charset=utf-8' } },
  )
