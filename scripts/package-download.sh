#!/bin/sh
# Zips a signed Rolling.app for the site's download, and notes its version,
# size and SHA-256 for the page that offers it.
#   scripts/package-download.sh [path/to/Rolling.app]
# The zip goes in site/public/releases/ (left out of git); the note goes in
# site/src/data/download.json (kept). Deploy the site afterwards.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
app=${1:-"$HOME/Applications/Rolling.app"}
out="$root/site/public/releases"
zip="$out/Rolling.zip"

codesign --verify --deep --strict "$app"
authority=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)
case "$authority" in
  "Developer ID Application:"*) ;;
  *) echo "Rolling.app is not signed with a Developer ID ($authority)" >&2; exit 1 ;;
esac

mkdir -p "$out"
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"

version=$(defaults read "$app/Contents/Info.plist" CFBundleShortVersionString)
minimum=$(defaults read "$app/Contents/Info.plist" LSMinimumSystemVersion)
bytes=$(stat -f %z "$zip")
sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)
notarized=false
if spctl -a -t exec "$app" 2>/dev/null; then notarized=true; fi

cat > "$root/site/src/data/download.json" <<JSON
{
  "file": "/releases/Rolling.zip",
  "version": "$version",
  "macos": "$minimum",
  "bytes": $bytes,
  "sha256": "$sha",
  "notarized": $notarized,
  "date": "$(date +%Y-%m-%d)"
}
JSON
echo "$zip: $version, $bytes bytes, notarized $notarized"
