#!/bin/bash
# Makes a new version's files, notarized by Apple, in app/build/release. It publishes nothing.
#
#   app/release.sh NOTES        NOTES is a text file with one thing that is new on each line
#   app/release.sh NOTES APP    uses an app that is already made
#
# For trying it out: ROLLING_NOTARY=skip leaves Apple out, and ROLLING_ADDRESS is the folder the
# files will be downloaded from. ROLLING_NOTARY is otherwise the name `xcrun notarytool
# store-credentials` keeps the sign-in under, "rolling" unless it says so.
#
# Put every file on the newest release of the project: Rolling.dmg is what the site and the setup
# guide for agents download, and rolling.json tells every copy about the version within a day.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 1 ] && [ -f "$1" ] || { echo "Use it like this: app/release.sh NOTES [APP]" >&2; exit 2; }
notes=$1
app=${2:-}
notary=${ROLLING_NOTARY:-rolling}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
[ -n "$app" ] || app=$("$here/bundle.sh")
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
needs=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
address=${ROLLING_ADDRESS:-https://github.com/skyaara/rolling/releases/download/v$version}
out="$here/build/release"
mkdir -p "$out"

# Copies only take a version whose signature vouches for who made it.
codesign --verify --strict --deep "$app"
codesign -d -r- "$app" 2>/dev/null | grep -q "anchor apple" || { echo "That app isn't signed with a certificate, so no copy would accept it." >&2; exit 1; }
who=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)

# Signs FILE again with the time from Apple, which notarizing asks for.
# What macOS is to know the app by stays as bundle.sh wrote it.
stamp() { codesign --force --options runtime --timestamp --preserve-metadata=requirements --sign "$who" "$1"; }
# Has Apple check FILE, an app's zip or a disk image, and waits.
notarize() {
  local said
  said=$(xcrun notarytool submit "$1" --keychain-profile "$notary" --wait 2>&1) || true
  case "$said" in *"status: Accepted"*) return ;; esac
  printf '%s\n' "$said" >&2
  echo "Apple didn't accept $(basename "$1")" >&2
  exit 1
}

if [ "$notary" != skip ]; then
  stamp "$app"
  codesign -d -r- "$app" 2>/dev/null | grep -q RollingAsks || { echo "That app isn't marked as one that asks, so older copies would share its permissions. Make it with bundle.sh." >&2; exit 1; }
  ditto -c -k --keepParent "$app" "$work/app.zip"
  echo "Apple is checking the app" >&2
  notarize "$work/app.zip"
  xcrun stapler staple "$app" >&2
fi

zip="$out/Rolling-$version.zip"
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"

# dmgbuild lays the image's window out without opening Finder.
tools="$(dirname "$here")/.build/dmgbuild"
[ -x "$tools/bin/dmgbuild" ] || { python3 -m venv "$tools" && "$tools/bin/pip" install -q "dmgbuild==1.6.5"; }
swift "$here/dmg/background.swift" "$work"
dmg="$out/Rolling.dmg"
rm -f "$dmg"
"$tools/bin/dmgbuild" -s "$here/dmg/settings.py" -D app="$app" -D background="$work/background.png" Rolling "$dmg" >/dev/null
if [ "$notary" != skip ]; then
  stamp "$dmg"
  echo "Apple is checking the disk image" >&2
  notarize "$dmg"
  xcrun stapler staple "$dmg" >&2
  spctl -a -t open --context context:primary-signature "$dmg" || { echo "macOS wouldn't open that disk image" >&2; exit 1; }
fi

python3 -I - "$version" "$needs" "$address/Rolling-$version.zip" "$zip" "$notes" "$out/rolling.json" <<'PY'
import hashlib, json, os, sys
version, needs, url, path, notes, to = sys.argv[1:]
lines = [l.strip().lstrip("-• ").strip() for l in open(notes, encoding="utf-8")]
said = {"version": version, "url": url, "sha256": hashlib.sha256(open(path, "rb").read()).hexdigest(), "size": os.path.getsize(path), "needs": needs, "notes": [l for l in lines if l]}
json.dump(said, open(to, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
PY
printf '%s\n' "$zip" "$dmg" "$out/rolling.json"
