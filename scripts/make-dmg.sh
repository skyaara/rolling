#!/bin/sh
# Wraps a signed Rolling.app in a disk image: Rolling.app beside an
# Applications link over a colour swoosh between them, the image itself signed
# with the same Developer ID. Notarize and staple it afterwards
# (scripts/release.sh does).
#   scripts/make-dmg.sh path/to/Rolling.app OUT.dmg
# Uses dmgbuild (no Finder scripting), installed once into .build/dmgbuild.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
app=$1
dmg=$2
venv=$root/.build/dmgbuild
if [ ! -x "$venv/bin/dmgbuild" ]; then
  python3 -m venv "$venv"
  "$venv/bin/pip" install -q "dmgbuild==1.6.5"
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swift "$root/scripts/dmg-background.swift" "$work"
rm -f "$dmg"
"$venv/bin/dmgbuild" -s "$root/scripts/dmg-settings.py" -D app="$app" -D background="$work/background.png" \
  Rolling "$dmg" >/dev/null

authority=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)
case "$authority" in
  "Developer ID Application:"*) codesign --force --sign "$authority" --timestamp "$dmg" ;;
  *) echo "make-dmg: $app isn't signed with a Developer ID; the image is left unsigned" >&2 ;;
esac
echo "$dmg"
