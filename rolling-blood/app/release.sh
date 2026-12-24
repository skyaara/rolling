#!/bin/bash
# Makes the two files a new version needs, in app/build/release. It publishes nothing.
#
#   app/release.sh NOTES                 NOTES is a text file with one thing that is new on each line
#   app/release.sh NOTES APP [ADDRESS]   uses an app that is already made; ADDRESS is the folder
#                                        both files will be downloaded from
#
# Put both files on the newest release of the project, and every copy finds them within a day.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 1 ] && [ -f "$1" ] || { echo "Use it like this: app/release.sh NOTES [APP [ADDRESS]]" >&2; exit 2; }
notes=$1
app=${2:-}
[ -n "$app" ] || app=$("$here/bundle.sh")
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
needs=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
address=${3:-https://github.com/skyaara/rolling/releases/download/v$version}

# Copies only take a version whose signature vouches for who made it.
codesign --verify --strict --deep "$app"
codesign -d -r- "$app" 2>/dev/null | grep -q "anchor apple" || { echo "That app isn't signed with a certificate, so no copy would accept it." >&2; exit 1; }
xcrun stapler validate "$app" >/dev/null 2>&1 || echo "note: this app isn't notarized, so macOS will warn whoever downloads it by hand" >&2

out="$here/build/release"
mkdir -p "$out"
zip="$out/Rolling-$version.zip"
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
python3 -I - "$version" "$needs" "$address/Rolling-$version.zip" "$zip" "$notes" "$out/rolling.json" <<'PY'
import hashlib, json, os, sys
version, needs, url, path, notes, to = sys.argv[1:]
lines = [l.strip().lstrip("-• ").strip() for l in open(notes, encoding="utf-8")]
said = {"version": version, "url": url, "sha256": hashlib.sha256(open(path, "rb").read()).hexdigest(), "size": os.path.getsize(path), "needs": needs, "notes": [l for l in lines if l]}
json.dump(said, open(to, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
PY
echo "$zip"
echo "$out/rolling.json"
