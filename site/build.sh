#!/bin/sh
# Builds the site into site/: the page from Blood to WebAssembly, and what the browser needs beside it.
set -eu
cd "$(dirname "$0")"
PATH="$HOME/.blood/bin:$PATH"
export BLOOD_WASM_LD="${BLOOD_WASM_LD:-/opt/homebrew/opt/lld@22/bin/wasm-ld}"
mkdir -p site
# Built small: it is a sixth less to fetch, and what is painted with it takes as long.
blood build --target wasm32-unknown-unknown --emit cdylib --opt s -o site/surface.wasm
rm -f site/liquid.wgsl site/lights.js site/OpenMono-Regular.ttf site/icon.png
rm -rf site/webgl
cp -R web/* site/
# The shader for browsers without WebGPU is written out from the same one, by tools/webgl.sh.
[ "$(node tools/shader.mjs site/surface.wasm | shasum | cut -c1-10)" = "$(cat web/webgl/of)" ] || echo "note: the shader has changed, so run tools/webgl.sh and then this again" >&2
rm -f site/webgl/of
# The pages as text, for agents.
node tools/words.mjs site
# The browser half of ui.web, as it comes, but for the two things the page needs of it: OpenMono, and
# the page's own calls beside the window's.
mkdir -p site/ui
from=$(dirname "$(ls ../.blood/pkgs/*/js/window.js | head -1)")
for f in abi editor host render trap window; do cp -f "$from/$f.js" site/ui/; chmod u+w site/ui/$f.js; done
perl -0pi -e "s/const FACES = \{\n/const FACES = {\n  16: '400 {s}px OpenMono,ui-monospace,monospace',\n/ or die 'faces'" site/ui/render.js
# The page has the WebAssembly compiled while it is still on its way, and hands over what comes of that.
perl -0pi -e 's/await WebAssembly\.instantiate\(bytes, \{\}\)/await bytes/ or die "compiled"' site/ui/window.js
perl -0pi -e 's/get dead\(\) \{ return dead \},/get dead() { return dead }, exports: e, handle,/ or die "exports"' site/ui/window.js
# The shader the shapes are drawn with is ui's own, kept there as a C string.
sed -e '/^R"/d' -e '/^)[A-Za-z]*"/d' ../.blood/pkgs/*/linux/shaders.wgsl.inc > site/ui/ui.wgsl
# The Studio, for its own page.
tools/studio.sh
# The clips and the font by their own, so that a new build alone does not have them fetched again.
c=$(cat site/clips/* site/OpenMono.woff2 | shasum | cut -c1-10)
perl -pi -e "s/(clips\/\\\$\{[^}]*\}\.(?:jpg|mp4))/\$1?v=$c/g" site/main.js
perl -pi -e "s/OpenMono\.woff2/OpenMono.woff2?v=$c/g" site/index.html site/layers.html site/studio.html
s=$(cat site/studio/*.mp4 site/studio/*.jpg site/studio/stills/* site/studio/*.m4a site/studio/*.ttf | shasum | cut -c1-10)
perl -pi -e "s/(studio\/\w+\.(?:mp4|m4a|jpg|ttf))/\$1?v=$s/g" site/studio.html site/studio/main.js site/studio/render.js
perl -pi -e "s/(stills\/\\\$\{n\}\.jpg)/\$1?v=$s/" site/studio/main.js
# Every file is asked for by its build, or a browser goes on with those it kept from the last one. This comes last, so
# that a script which asks for a new clip has a new address as well.
v=$(cat site/surface.wasm site/webgl/* site/*.js site/ui/* site/studio/*.js site/studio/*.wasm site/studio/*.wgsl | shasum | cut -c1-10)
perl -pi -e "s/((?:from|import\(?|load\(|fetch\(|URL\()\s*'[\w.\/]+\.(?:js|wasm|wgsl))'/\$1?v=$v'/g" site/*.js site/ui/*.js site/studio/*.js
perl -pi -e "s/(webgl\/\\\$\{name\}\.glsl)/\$1?v=$v/" site/webgl.js
perl -pi -e "s/\"((?:ui\/|studio\/)?\w+\.js|(?:studio\/)?\w+\.wasm)\"/\"\$1?v=$v\"/g" site/index.html site/layers.html site/studio.html
