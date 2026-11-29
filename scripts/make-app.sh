#!/bin/sh
# Builds demorec.app and installs it, by default into ~/Applications.
#   scripts/make-app.sh [destination-folder]
# Opened from Finder or the Dock it starts the studio window; its binary is
# also the full command line tool:
#   ~/Applications/demorec.app/Contents/MacOS/demorec run demo.json
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dest=${1:-"$HOME/Applications"}
version=$(git -C "$root" describe --tags --always 2>/dev/null || echo dev)

cd "$root"
swift build -c release
bin=$(swift build -c release --show-bin-path)/demorec

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/demorec.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/demorec"

# Geist and Geist Mono (SIL OFL), which the studio registers at launch.
cp -R "$root/Resources/Fonts" "$app/Contents/Resources/Fonts"

# The icon, at every size macOS asks for.
swift scripts/icon.swift "$work/icon.png"
set_dir="$work/demorec.iconset"
mkdir "$set_dir"
for s in 16 32 128 256 512; do
  sips -z $s $s "$work/icon.png" --out "$set_dir/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$work/icon.png" --out "$set_dir/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$set_dir" -o "$app/Contents/Resources/demorec.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>demorec</string>
  <key>CFBundleDisplayName</key><string>demorec</string>
  <key>CFBundleIdentifier</key><string>com.skyaara.demorec</string>
  <key>CFBundleExecutable</key><string>demorec</string>
  <key>CFBundleIconFile</key><string>demorec</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSScreenCaptureUsageDescription</key><string>demorec records the window you choose.</string>
  <key>NSAppleEventsUsageDescription</key><string>demorec drives the app it records.</string>
</dict>
</plist>
PLIST

# Sign with a developer certificate when there is one, so macOS keeps the
# permissions it granted (Desktop folder, Screen Recording) across rebuilds;
# otherwise sign for this Mac only, and macOS asks again after each build.
identity=${DEMOREC_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null |
  grep -E '"(Developer ID Application|Apple Development)' | head -1 | sed -E 's/.*"(.*)"/\1/')}
codesign --force --sign "${identity:--}" "$app" >/dev/null
echo "signed: ${identity:-ad hoc}" >&2

mkdir -p "$dest"
rm -rf "$dest/demorec.app"
cp -R "$app" "$dest/demorec.app"
# Let Finder and the Dock pick up the new icon.
touch "$dest/demorec.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dest/demorec.app" >/dev/null 2>&1 || true
echo "$dest/demorec.app"
