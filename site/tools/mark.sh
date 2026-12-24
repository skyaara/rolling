#!/bin/sh
# Draws web/mark.png: the app's icon without the tile it sits on, from the app's own drawing of it.
set -eu
cd "$(dirname "$0")/.."
to=$(mktemp -d)
trap 'rm -rf "$to"' EXIT
# Only the metal is drawn, and it fills the picture.
perl -0pe 's/if tile\(p\) > 0 \{ continue \}/if field(p) > 0 { continue }/ or die "tile"; s/(let p = V\()(\(Double\(x \* many \+ i\).*?- 0\.5), (0\.5 - .*?Double\(n\))\)\n/$1($2) * 0.70, ($3) * 0.70)\n/ or die "place"' ../rolling-blood/app/icon.swift > "$to/mark.swift"
swiftc -O "$to/mark.swift" -o "$to/mark"
"$to/mark" 192 web/mark.png
