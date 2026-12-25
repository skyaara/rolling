// Prints the page's shader, as the page is handed it.
import { readFileSync } from 'node:fs'
const module = new WebAssembly.Module(readFileSync(process.argv[2])), given = {}
for (const { module: from, name } of WebAssembly.Module.imports(module)) (given[from] ??= {})[name] = () => 0
const { exports: e } = new WebAssembly.Instance(module, given)
e._initialize?.()
const page = e.open_surface(1280, 800, 0), n = e.page_words(page, 0, 0, 0), at = e.blood_alloc(n, 16) >>> 0
e.page_words(page, 0, at, n)
process.stdout.write(Buffer.from(e.memory.buffer, at, n))
