#!/bin/sh
# Builds Rolling.app and installs it, by default into ~/Applications.
#   scripts/make-app.sh [destination-folder]
# Opened from Finder or the Dock it starts the studio window; its binary is
# also the full command line tool (`rolling install-cli` puts it on the PATH):
#   ~/Applications/Rolling.app/Contents/MacOS/rolling run demo.json
# ROLLING_BUNDLE_ID gives a test copy its own id, so it runs beside the
# installed one with its own settings. ROLLING_VERSION sets the version (scripts/release.sh does); otherwise it's
# the nearest tag or commit. The build number, which Sparkle compares to
# tell a newer release, is the count of commits.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dest=${1:-"$HOME/Applications"}
version=${ROLLING_VERSION:-$(git -C "$root" describe --tags --always 2>/dev/null | sed 's/^v//' || echo dev)}
build=${ROLLING_BUILD:-$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 1)}
# Sparkle: where updates are announced, and the key they're signed with
# (its private half is in the login keychain; see scripts/release.sh).
feed=https://rolling.aakashreddy.com/appcast.xml
public_key=KTJimP+j7Ck7l9FCQMSuBXG37INHkQJjedqgk4ySUkw=

cd "$root"
swift build -c release
bin=$(swift build -c release --show-bin-path)/rolling

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/Rolling.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin" "$app/Contents/MacOS/rolling"

# Sparkle, for in-app updates. Rolling isn't sandboxed, so it needs none of
# Sparkle's XPC services.
ditto "$(dirname "$bin")/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
rm -rf "$app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$app/Contents/Frameworks/Sparkle.framework/XPCServices"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/rolling"

# The agent skill, for `rolling skill install`.
mkdir -p "$app/Contents/Resources/skill"
cp "$root/skills/rolling/SKILL.md" "$app/Contents/Resources/skill/SKILL.md"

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
  <key>CFBundleIdentifier</key><string>${ROLLING_BUNDLE_ID:-video.rolling.mac}</string>
  <key>CFBundleExecutable</key><string>rolling</string>
  <key>CFBundleIconFile</key><string>rolling</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSScreenCaptureUsageDescription</key><string>Rolling records the window you choose.</string>
  <key>NSAppleEventsUsageDescription</key><string>Rolling drives the app it records.</string>
  <key>SUFeedURL</key><string>$feed</string>
  <key>SUPublicEDKey</key><string>$public_key</string>
  <key>SUEnableAutomaticChecks</key><true/>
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
  codesign --force --deep --sign - "$app" >/dev/null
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
  stamp=--timestamp
  if ! codesign --force --sign "$identity" --options runtime --timestamp "$app/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate" >/dev/null 2>&1; then
    echo "warning: couldn't reach Apple's timestamp server; signed without a timestamp" >&2
    stamp=--timestamp=none
  fi
  sign() { codesign --force --sign "$identity" --options runtime "$stamp" "$@" >/dev/null; }
  # Inside out: Sparkle's helpers, the framework, then the app.
  sparkle="$app/Contents/Frameworks/Sparkle.framework"
  sign "$sparkle/Versions/B/Autoupdate"
  sign "$sparkle/Versions/B/Updater.app"
  sign "$sparkle"
  sign --entitlements "$entitlements" "$app"
fi
codesign --verify --deep --strict "$app"
echo "signed: ${identity:-ad hoc}" >&2

mkdir -p "$dest"
rm -rf "$dest/Rolling.app"
cp -R "$app" "$dest/Rolling.app"
# Let Finder and the Dock pick up the new icon.
touch "$dest/Rolling.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dest/Rolling.app" >/dev/null 2>&1 || true
echo "$dest/Rolling.app"
