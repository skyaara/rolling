#!/bin/bash
# Makes "app/build/Rolling.app" and prints its path. It installs nothing.
#
#   app/bundle.sh            builds the program first, small (about a third off, and as fast)
#   app/bundle.sh BINARY     packs one that is already built
#
# ROLLING_SIGN_IDENTITY names a certificate to sign with; "-" signs for this Mac only.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
app="$here/build/Rolling.app"
work=$(mktemp -d)
export PATH="$HOME/.blood/bin:$PATH"
trap 'rm -rf "$work"' EXIT

if [ $# -gt 0 ]; then
  cp "$1" "$work/rolling"
else
  (cd "$root" && blood build --opt z --lto full -o "$work/rolling") >&2
fi

made="$work/Rolling.app"
mkdir -p "$made/Contents/MacOS" "$made/Contents/Resources"
cp "$work/rolling" "$made/Contents/MacOS/rolling"
chmod 755 "$made/Contents/MacOS/rolling"

plist="$made/Contents/Info.plist"
cp "$here/Info.plist" "$plist"
version=$(sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' "$root/src/main.blood")
[ -n "$version" ] || { echo "src/main.blood has no VERSION" >&2; exit 1; }
plutil -replace CFBundleShortVersionString -string "$version" "$plist"
plutil -replace CFBundleVersion -string "$version" "$plist"
plutil -lint "$plist" >&2

# The voices follow others' work, whose terms ask to travel with it.
cp "$here/licenses/"* "$made/Contents/Resources/"

# OpenMono, by Anomaly, for the welcome and for `--font mono`, and Chainsaw Carnage, by GGBotNet, for
# its headings. Their terms ask to travel with them.
cp -R "$here/fonts" "$made/Contents/Resources/fonts"

# macOS shows this in the About window by itself.
cp "$here/Credits.html" "$made/Contents/Resources/Credits.html"

cp "$root/packages/psychoscript/LICENSE" "$made/Contents/Resources/Psychoscript LICENSE.txt"

# So does Blood, whose library and tables are part of the program.
pinned=$(sed -n 's/^ *toolchain: "\(.*\)"$/\1/p' "$root/../workspace.blood")
blood="$HOME/.blood/toolchains/v$pinned"
cp "$blood/LICENSE" "$made/Contents/Resources/Blood LICENSE.txt"
cp "$blood/THIRD-PARTY-NOTICES.md" "$made/Contents/Resources/Blood THIRD-PARTY-NOTICES.txt"
cp "$blood/UNICODE-LICENSE.txt" "$made/Contents/Resources/Unicode LICENSE.txt"

# The clips the welcome shows, and a recording to try the Studio on.
mkdir "$made/Contents/Resources/bento.take"
cp "$here/bento.take/recording.mov" "$here/bento.take/track.json" "$made/Contents/Resources/bento.take/"
cp -R "$here/sample.take" "$made/Contents/Resources/sample.take"

# The logos of X and GitHub, for the links in Settings.
mkdir "$made/Contents/Resources/logos"
cp "$here/logos/x.png" "$here/logos/github.png" "$made/Contents/Resources/logos/"

# Every size macOS asks for, each drawn at its own size.
swiftc -Ounchecked "$here/icon.swift" -o "$work/icon"
mkdir "$work/icon.iconset"
for size in 16 32 128 256 512; do
  "$work/icon" $size "$work/icon.iconset/icon_${size}x${size}.png"
  "$work/icon" $((size * 2)) "$work/icon.iconset/icon_${size}x${size}@2x.png"
done
cp "$work/icon.iconset/icon_512x512@2x.png" "$here/icon.png"
iconutil -c icns "$work/icon.iconset" -o "$made/Contents/Resources/icon.icns"

# macOS ties Screen Recording and Accessibility to the signature, so a real certificate keeps them
# from one build to the next. Signed ad hoc, the app has to be allowed again after every build.
identities=$(security find-identity -v -p codesigning 2>/dev/null || true)
pick() { printf '%s\n' "$identities" | sed -n "s/.*\"\($1.*\)\"\$/\1/p" | head -1; }
identity=${ROLLING_SIGN_IDENTITY:-$(pick "Developer ID Application")}
[ -n "$identity" ] || identity=$(pick "Apple Development")
if [ -z "$identity" ] || [ "$identity" = "-" ]; then
  codesign --force --sign - "$made"
  echo "signed for this Mac only" >&2
else
  codesign --force --options runtime --timestamp=none --sign "$identity" "$made"
  # macOS keeps this with what it allows, so that it allows no copy from before Rolling asked about each app.
  # The mark is in Info.plist, which the signature seals. Should a later flaw need the same, give it another.
  maker=$(codesign -d -r- "$made" 2>/dev/null | sed -n 's/^.*designated => //p')
  codesign --force --options runtime --timestamp=none --sign "$identity" \
    -r="designated => ($maker) and info [RollingAsks] exists" "$made"
  echo "signed by $identity" >&2
fi
codesign --verify --strict "$made"

mkdir -p "$here/build"
rm -rf "$app"
mv "$made" "$app"
echo "$app"
