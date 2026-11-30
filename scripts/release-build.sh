#!/bin/sh
# Builds one release of Rolling, signed and notarized, ready to publish:
#   scripts/release-build.sh VERSION OUT_DIR
# The release workflow (.github/workflows/release.yml) runs it on GitHub's
# Xcode runner; it runs the same on a Mac with the keys. It
#  1. builds Rolling.app at VERSION, signed with the Developer ID;
#  2. notarizes it with Apple and staples the ticket;
#  3. zips it as Rolling-VERSION.zip, for Sparkle, and signs the zip with
#     Rolling's EdDSA key;
#  4. wraps it in Rolling-VERSION.dmg, for people (scripts/make-dmg.sh), and
#     notarizes and staples that too;
#  5. copies both as Rolling.zip and Rolling.dmg, the names
#     releases/latest/download/ serves, and writes release.json, what
#     scripts/release.sh records in the appcast once the release is out.
#
# Keys, from the environment when set, otherwise this Mac's keychain:
#   ROLLING_NOTARY_KEY_FILE, ROLLING_NOTARY_KEY_ID, ROLLING_NOTARY_ISSUER
#     an App Store Connect API key; otherwise the notarytool keychain
#     profile ROLLING_NOTARY_PROFILE (default rolling);
#   ROLLING_SPARKLE_KEY_FILE  Sparkle's private key (generate_keys -x);
#     otherwise the one in the login keychain;
#   the Developer ID certificate in a keychain codesign searches.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
version=${1:?usage: scripts/release-build.sh VERSION OUT_DIR}
out=${2:?usage: scripts/release-build.sh VERSION OUT_DIR}
case "$version" in
  *[!0-9.]* | "" | .* | *.) echo "release-build: VERSION is numbers and dots, like 0.2.0" >&2; exit 64 ;;
esac
profile=${ROLLING_NOTARY_PROFILE:-rolling}
sign_update=$root/.build/artifacts/sparkle/Sparkle/bin/sign_update

say() { printf '\n== %s\n' "$*" >&2; }

notarytool() {
  if [ -n "${ROLLING_NOTARY_KEY_FILE:-}" ]; then
    xcrun notarytool "$@" --key "$ROLLING_NOTARY_KEY_FILE" --key-id "${ROLLING_NOTARY_KEY_ID:?}" \
      --issuer "${ROLLING_NOTARY_ISSUER:?}"
  else
    xcrun notarytool "$@" --keychain-profile "$profile"
  fi
}

# Sends FILE (a zip of the app, or the disk image) to Apple and waits.
notarize() {
  result=$(notarytool submit "$1" --wait 2>&1) || true
  printf '%s\n' "$result" | grep -E '^ *status:' >&2 || true
  if ! printf '%s\n' "$result" | grep -q 'status: Accepted'; then
    id=$(printf '%s\n' "$result" | sed -n 's/^ *id: //p' | head -1)
    if [ -n "$id" ]; then notarytool log "$id" >&2 || true; else printf '%s\n' "$result" >&2; fi
    echo "release-build: Apple didn't accept $(basename "$1")" >&2
    exit 1
  fi
}

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$out"

say "building $version"
ROLLING_VERSION=$version scripts/make-app.sh "$stage" >/dev/null
app=$stage/Rolling.app
build=$(defaults read "$app/Contents/Info.plist" CFBundleVersion)
minimum=$(defaults read "$app/Contents/Info.plist" LSMinimumSystemVersion)
case "$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)" in
  "Developer ID Application:"*) ;;
  *) echo "release-build: the build isn't signed with a Developer ID" >&2; exit 1 ;;
esac
[ -x "$sign_update" ] || { echo "release-build: Sparkle's tools are missing (swift package resolve)" >&2; exit 1; }

say "notarizing the app"
ditto -c -k --keepParent "$app" "$stage/notarize.zip"
notarize "$stage/notarize.zip"
xcrun stapler staple "$app" >/dev/null
spctl -a -t exec -vv "$app" 2>&1 | sed 's/^/  /' >&2

say "zipping and signing it for Sparkle"
zip=$out/Rolling-$version.zip
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
if [ -n "${ROLLING_SPARKLE_KEY_FILE:-}" ]; then
  signature=$("$sign_update" --ed-key-file "$ROLLING_SPARKLE_KEY_FILE" "$zip")
else
  signature=$("$sign_update" "$zip")
fi
ed=$(printf '%s' "$signature" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
length=$(printf '%s' "$signature" | sed -n 's/.*length="\([0-9]*\)".*/\1/p')
[ -n "$ed" ] && [ -n "$length" ] || { echo "release-build: sign_update gave no signature" >&2; exit 1; }

say "making the disk image and notarizing it"
dmg=$out/Rolling-$version.dmg
scripts/make-dmg.sh "$app" "$dmg" >/dev/null
notarize "$dmg"
xcrun stapler staple "$dmg" >/dev/null
spctl -a -t open --context context:primary-signature "$dmg" || { echo "release-build: Gatekeeper refuses the disk image" >&2; exit 1; }

cp "$zip" "$out/Rolling.zip"
cp "$dmg" "$out/Rolling.dmg"
cat > "$out/release.json" <<JSON
{
  "version": "$version",
  "build": "$build",
  "macos": "$minimum",
  "zip": "Rolling-$version.zip",
  "bytes": $length,
  "sha256": "$(shasum -a 256 "$zip" | cut -d' ' -f1)",
  "edSignature": "$ed",
  "dmg": "Rolling-$version.dmg",
  "dmgBytes": $(stat -f %z "$dmg"),
  "dmgSha256": "$(shasum -a 256 "$dmg" | cut -d' ' -f1)",
  "commit": "$(git rev-parse HEAD)"
}
JSON
say "built $version (build $build)"
echo "$out"
