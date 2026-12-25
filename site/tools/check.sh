#!/bin/sh
# Checks the built page without a browser: that the bulbs break on their first swing, and that only a hard
# scroll into an end of the page breaks the tube.
set -eu
cd "$(dirname "$0")/.."
wasm=$(ls site/b/*/surface.wasm)
swings=$(node tools/swing.mjs "$wasm") || { echo "$swings"; exit 1; }
echo "$swings" | tail -1
node tools/smash.mjs "$wasm"
