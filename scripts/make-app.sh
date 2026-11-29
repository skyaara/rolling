#!/bin/sh
# Builds Rolling.app and installs it, by default into ~/Applications.
#   scripts/make-app.sh [destination-folder]
# Opened from Finder or the Dock it starts the studio window; its binary is
# also the full command line tool:
#   ~/Applications/Rolling.app/Contents/MacOS/rolling run demo.json
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dest=${1:-"$HOME/Applications"}
version=$(git -C "$root" describe --tags --always 2>/dev/null || echo dev)

cd "$root"
swift build -c release
bin=$(swift build -c release --show-bin-path)/rolling

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/Rolling.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/rolling"

# Manrope and Geist Mono (SIL OFL), which the studio registers at launch.
cp -R "$root/Resources/Fonts" "$app/Contents/Resources/Fonts"

# The welcome's stage shader. Built when the Metal toolchain is there
# (xcodebuild -downloadComponent MetalToolchain); without it the stage is flat.
if xcrun metal -c Resources/Shaders/Stage.metal -o "$work/Stage.air" 2>/dev/null; then
  xcrun metallib "$work/Stage.air" -o "$app/Contents/Resources/Stage.metallib"
else
  echo "no Metal toolchain: the welcome's stage stays flat" >&2
fi

# The icon, at every size macOS asks for.
swift scripts/icon.swift "$work/icon.png"
set_dir="$work/rolling.iconset"
mkdir "$set_dir"
for s in 16 32 128 256 512; do
  sips -z $s $s "$work/icon.png" --out "$set_dir/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$work/icon.png" --out "$set_dir/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$set_dir" -o "$app/Contents/Resources/rolling.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Rolling</string>
  <key>CFBundleDisplayName</key><string>Rolling</string>
  <key>CFBundleIdentifier</key><string>video.rolling.mac</string>
  <key>CFBundleExecutable</key><string>rolling</string>
  <key>CFBundleIconFile</key><string>rolling</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSScreenCaptureUsageDescription</key><string>Rolling records the window you choose.</string>
  <key>NSAppleEventsUsageDescription</key><string>Rolling drives the app it records.</string>
</dict>
</plist>
PLIST

# Sign with the Developer ID, so macOS keeps the permissions it granted
# (Screen Recording, Accessibility, folders) across rebuilds and the app runs
# with the hardened runtime. ROLLING_SIGN_IDENTITY names another identity
# ("-" signs for this Mac only). Without a Developer ID it falls back to an
# Apple Development certificate, then to ad hoc, and says so loudly: macOS
# then asks for permissions again after each build.
identities=$(security find-identity -v -p codesigning 2>/dev/null || true)
pick() { printf '%s\n' "$identities" | grep -F "\"$1" | head -1 | sed -E 's/.*"(.*)"/\1/'; }
identity=${ROLLING_SIGN_IDENTITY:-$(pick "Developer ID Application")}
[ -n "$identity" ] || identity=$(pick "Apple Development")
if [ -z "$identity" ] || [ "$identity" = "-" ]; then
  echo "WARNING: no Developer ID certificate; signing ad hoc. macOS will ask for permissions again." >&2
  codesign --force --sign - "$app" >/dev/null
else
  # The hardened runtime blocks Apple Events unless allowed: Rolling drives
  # the app it records with them.
  entitlements="$work/rolling.entitlements"
  cat > "$entitlements" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.automation.apple-events</key><true/>
</dict>
</plist>
ENT
  # A secure timestamp needs Apple's server; offline, sign without one.
  if ! codesign --force --sign "$identity" --options runtime --timestamp --entitlements "$entitlements" "$app" >/dev/null 2>&1; then
    echo "warning: couldn't reach Apple's timestamp server; signed without a timestamp" >&2
    codesign --force --sign "$identity" --options runtime --timestamp=none --entitlements "$entitlements" "$app" >/dev/null
  fi
fi
codesign --verify --strict "$app"
echo "signed: ${identity:-ad hoc}" >&2

mkdir -p "$dest"
rm -rf "$dest/Rolling.app"
cp -R "$app" "$dest/Rolling.app"
# Let Finder and the Dock pick up the new icon.
touch "$dest/Rolling.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dest/Rolling.app" >/dev/null 2>&1 || true
echo "$dest/Rolling.app"
