# The site

Rolling's welcome screen as a web page, written in Blood and run in the browser as WebAssembly.

- `page.blood`: what is on the page and where. `look.blood`: how each heading pours into the next once the page has scrolled far enough. `lights.blood`: the lights on the page, where each stands and when it comes on. `liquid.blood`: the welcome's pools. `cast.blood`: letters from the outlines in `letters.blood`. `surface.blood`: what the browser calls.
- `bulbs.blood`: the bulbs that meet and break.
- `tube.blood`: the scrollbar, a neon tube down the right edge: where its lit part is, what a press on it does, and its every pixel, painted in WebAssembly. Only the light it throws on the liquid is the shader's. `smash.blood`: how it breaks when it is run hard into an end of the page, and the dull glow that is left of it, with a filament that spits sparks, until the page is loaded again. A phone keeps its own scrollbar.
- `shader.blood` puts the shader together from `shade_metal.blood` and `shade_lights.blood`, with the numbers both sides share written in from Blood. It is WGSL, as that is all a browser's GPU takes. A first pass at a quarter of the size works out all that is smooth. Then the window is drawn in strips (`bands.blood`), each by a pipeline that has only the lights seen there.
- `docs.blood`: the CLI and scripting pages, at `#cli` and `#scripting`. Their words are in `manual.blood`, which follows the app's `help.blood`: when that changes, so must this.
- `footer.blood`: the foot of every page. `legal.blood`: the terms and the privacy page, at `#terms` and `#privacy`. They say what the app and the site do with people's things, so when that changes, so must these.
- The colours the app has too come from its kit, `../rolling-blood/packages/kit`, and the page that teaches agents from `../rolling-blood/packages/skill`.
- `setup.blood`: the prompt people copy, and the guide it sends their agent to, at `setup.md`.
- `tools/words.mjs`: writes the same words beside the page for agents, as `llms.txt`, `cli.md`, `scripting.md`, `skill.md`, `setup.md`, `terms.md` and `privacy.md`. `build.sh` runs it.
- `tools/font.sh`: makes `web/OpenMono.woff2` from the app's OpenMono, with only the characters the site uses. Run it again if the words need new ones.
- `web/`: what WebAssembly can't do for itself: `main.js` passes on the browser's events, plays the clips and opens links, and `liquid.js` hands the shader and its numbers to the GPU, or draws the headings flat where there is no WebGPU. `marks/` has the agents' logos, from Lobe Icons (MIT), GitHub's, and the arrow on links that lead away.
`clips/` has the clips and their stills, and `licenses/` the licences of what others made.
- `./build.sh` builds it all into `site/`, which is what gets served, and nothing is kept only there. `tools/check.sh` then checks the bulbs and the tube without a browser. `python3 tools/serve.py` serves it on this Mac at http://localhost:4391.

`letters.blood` holds only the letters the headings use. `kana.blood` holds ローリング, which the first heading is on every other flash as the streetlight catches; `tools/kana.py` draws it. To change a heading, change `HEADINGS` in `cast.blood` and run `tools/outlines.swift` again with the new letters. The first `HOME_WORDS` of them are cast at the start, and the rest when another page is opened.

The headings are Chainsaw Carnage by GGBotNet and everything else is OpenMono. Both are under the SIL Open Font License, in `web/licenses`.
