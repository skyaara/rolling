// Writes the pages as text beside the site, from the same words in Blood that the page is drawn with.
import { readFileSync, writeFileSync } from 'node:fs'
const to = process.argv[2], module = new WebAssembly.Module(readFileSync(`${to}/surface.wasm`)), given = {}
for (const { module: from, name } of WebAssembly.Module.imports(module)) (given[from] ??= {})[name] = () => 0
const { exports: e } = new WebAssembly.Instance(module, given)
e._initialize?.()
for (const [i, name] of ['llms.txt', 'cli.md', 'scripting.md', 'skill.md', 'setup.md', 'terms.md', 'privacy.md'].entries()) {
  const n = e.page_file(i, 0, 0), at = e.blood_alloc(n, 16) >>> 0
  if (e.page_file(i, at, n) !== n || !n) throw Error(`${name} came out empty`)
  writeFileSync(`${to}/${name}`, new Uint8Array(e.memory.buffer, at, n))
}
