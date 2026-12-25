#!/bin/sh
# Builds the Studio for the browser: the app's own code, with macOS left out, into web/studio's place in site/.
set -eu
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"
export BLOOD_WASM_LD="${BLOOD_WASM_LD:-/opt/homebrew/opt/lld@22/bin/wasm-ld}"
copy=../.build/studio-site
mkdir -p "$copy/.blood" site/studio
touch "$copy/begun"
# While studio/held is there the app is taken as it was last copied, and only what is in studio/ is put in anew.
own=
app="../rolling-blood/src ../rolling-blood/packages ../rolling-blood/app/sample.take ../rolling-blood/package.blood ../package.lock"
if [ -f studio/held ] && [ -f "$copy/built" ]; then own=--own; app=; echo "held: the Studio stays on the last copy of the app, until site/studio/held is deleted"; fi
# Built again only when the app or what is put in its place has changed since.
if [ ! -f "$copy/built" ] || [ -n "$(find $app studio tools/studio.py tools/studio.sh -type f -newer "$copy/built" | head -1)" ]; then
python3 tools/studio.py "$copy" $own
[ -n "$own" ] || cp -f ../package.lock "$copy/"
[ -d "$copy/.blood/pkgs" ] || cp -Rc ../.blood/pkgs "$copy/.blood/pkgs"
(cd "$copy" && blood build --target wasm32-unknown-unknown --emit cdylib --opt s -o studio.wasm)
mv "$copy/begun" "$copy/built"
fi
cp -f "$copy/studio.wasm" site/studio/
# The browser half of ui.web, as it comes, but for what this page does in its place: all of the drawing.
from=$(dirname "$(ls ../.blood/pkgs/*/js/window.js | head -1)")
for f in abi editor host trap window; do cp -f "$from/$f.js" site/studio/; chmod u+w site/studio/$f.js; done
cp -f "$from/render.js" site/studio/shapes.js; chmod u+w site/studio/shapes.js
sed -e '/^R"/d' -e '/^)[A-Za-z]*"/d' ../.blood/pkgs/*/linux/shaders.wgsl.inc > site/studio/ui.wgsl
cp -f ../rolling-blood/app/fonts/ChainsawCarnage-Regular.ttf site/studio/chainsaw.ttf
cd site/studio
perl -0pi -e "s/import \{ readRuns \} from '\.\/render\.js'/import { readRuns, opened } from '.\/render.js'/ or die 'runs'; s/(  let headerPtr\n)/  opened(e, handle)\n\$1/ or die 'opened'" window.js
perl -0pi -e "s/(function fail\(err\) \{\n)/\$1  failed(err)\n/ or die 'fail'" host.js
perl -0pi -e "s/load\('surface\.wasm'\)/load('studio\/studio.wasm')/ or die 'wasm'; s/if \(typeof document !== 'undefined' && document\.getElementById\('surface'\)\) \{\n  start\(\)\.catch\(fail\)\n\}\n// or die 'start'; s/(import \{ load, renderer \} from '\.\/render\.js'\n)/\$1import { driven, followed, failed } from '.\/main.js'\n/ or die 'main'; s/(      paint\(frame\)\n)/\$1      followed()\n/ or die 'followed'; s/(    setText\('status', .Blood)/    driven(send)\n\$1/ or die 'driven'" host.js
