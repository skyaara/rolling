#!/bin/sh
# Zips a signed Rolling.app for a GitHub release, and notes its version,
# size and SHA-256 for the site's download button.
#   scripts/package-download.sh path/to/Rolling.app OUT_DIR
# Writes OUT_DIR/Rolling-VERSION.zip and site/src/data/download.json, which
# links that zip on the release tagged vVERSION. scripts/release.sh runs it.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
app=$1
out=$2

codesign --verify --deep --strict "$app"
authority=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)
case "$authority" in
  "Developer ID Application:"*) ;;
  *) echo "Rolling.app is not signed with a Developer ID ($authority)" >&2; exit 1 ;;
esac

version=$(defaults read "$app/Contents/Info.plist" CFBundleShortVersionString)
minimum=$(defaults read "$app/Contents/Info.plist" LSMinimumSystemVersion)
repo=$(git -C "$root" remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
zip="$out/Rolling-$version.zip"

mkdir -p "$out"
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"

bytes=$(stat -f %z "$zip")
sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)
notarized=false
if spctl -a -t exec "$app" 2>/dev/null; then notarized=true; fi

cat > "$root/site/src/data/download.json" <<JSON
{
  "file": "https://github.com/$repo/releases/download/v$version/Rolling-$version.zip",
  "version": "$version",
  "macos": "$minimum",
  "bytes": $bytes,
  "sha256": "$sha",
  "notarized": $notarized,
  "date": "$(date +%Y-%m-%d)"
}
JSON
echo "$zip"
