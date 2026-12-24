#!/bin/sh
# Builds the site into site/: the page from Blood to WebAssembly, and what the browser needs beside it.
set -eu
cd "$(dirname "$0")"
PATH="$HOME/.blood/bin:$PATH"
export BLOOD_WASM_LD="${BLOOD_WASM_LD:-/opt/homebrew/opt/lld@22/bin/wasm-ld}"
mkdir -p site
blood build --target wasm32-unknown-unknown --emit cdylib -o site/surface.wasm
rm -f site/liquid.wgsl site/lights.js site/OpenMono-Regular.ttf site/icon.png
cp -R web/* site/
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
# Every file is asked for by its build, or a browser goes on with those it kept from the last one.
v=$(cat site/surface.wasm site/*.js site/ui/* | shasum | cut -c1-10)
perl -pi -e "s/((?:from|import\(?|load\(|fetch\(|URL\()\s*'[\w.\/]+\.(?:js|wasm|wgsl))'/\$1?v=$v'/g" site/*.js site/ui/*.js
perl -pi -e "s/\"((?:ui\/)?\w+\.js|surface\.wasm)\"/\"\$1?v=$v\"/g" site/index.html
