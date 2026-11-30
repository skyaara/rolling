#!/bin/sh
# Ships a release of Rolling, start to finish:
#   scripts/release.sh VERSION [--notes "one line; another" | --notes-file FILE]
#                              [--install] [--no-deploy]
#
#  1. checks the tree is clean, VERSION (like 0.2.0) is new, and gh is signed in;
#  2. builds Rolling.app at VERSION, signed with the Developer ID;
#  3. notarizes it with Apple and staples the ticket;
#  4. zips it as Rolling-VERSION.zip, for Sparkle, and signs the zip with
#     Rolling's EdDSA key; wraps it in Rolling-VERSION.dmg, for people
#     (scripts/make-dmg.sh), and notarizes and staples that too;
#  5. adds the release to site/src/data/releases.json (the site's
#     /appcast.xml and list of releases) and download.json (its button);
#  6. commits those, tags vVERSION and pushes both;
#  7. publishes the GitHub release vVERSION with the zip and the disk image,
#     each twice: as Rolling-VERSION.zip/.dmg, which the appcast, the button
#     and the cask link and which never change, and as Rolling.zip/.dmg, so
#     github.com/OWNER/REPO/releases/latest/download/Rolling.dmg is always
#     the newest; then downloads them back and checks their SHA-256;
#  8. updates the Homebrew cask in the tap (scripts/cask.sh), so
#     `brew install --cask skyaara/tap/rolling` installs this release;
#  9. builds and deploys the site, so the appcast only ever names a zip
#     that is already there.
#
# Needs: the Developer ID certificate; the notary profile in the keychain
# (xcrun notarytool store-credentials rolling; ROLLING_NOTARY_PROFILE names
# another); Sparkle's private key in the login keychain (made once with
# .build/artifacts/sparkle/Sparkle/bin/generate_keys; back it up with
# generate_keys -x FILE, since without it no update can be signed); gh signed
# in with access to the repository; and wrangler signed in
# (ROLLING_WRANGLER_PROFILE, default aakash).
# ROLLING_TAP names the tap repository (default skyaara/homebrew-tap).
# --install also puts the release in ~/Applications; --no-cask leaves the
# tap alone.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

version=
notes=
install=false
deploy=true
cask=true
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) notes=$2; shift 2 ;;
    --notes-file) notes=$(cat "$2"); shift 2 ;;
    --install) install=true; shift ;;
    --no-deploy) deploy=false; shift ;;
    --no-cask) cask=false; shift ;;
    -*) echo "release: unknown option $1" >&2; exit 64 ;;
    *) [ -z "$version" ] || { echo "release: one VERSION only" >&2; exit 64; }; version=$1; shift ;;
  esac
done
version=${version#v}
case "$version" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "usage: scripts/release.sh VERSION [--notes TEXT | --notes-file FILE] [--install] [--no-deploy] [--no-cask]" >&2; exit 64 ;;
esac
if printf '%s' "$version" | grep -q '[^0-9.]'; then echo "release: VERSION is numbers and dots, like 0.2.0" >&2; exit 64; fi

say() { printf '\n== %s\n' "$*" >&2; }

say "checking"
if [ -n "$(git status --porcelain)" ]; then
  echo "release: commit or stash your changes first" >&2
  git status --short >&2
  exit 1
fi
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
  echo "release: v$version is already tagged" >&2
  exit 1
fi
if grep -q "\"version\": \"$version\"" site/src/data/releases.json 2>/dev/null; then
  echo "release: $version is already in site/src/data/releases.json" >&2
  exit 1
fi
repo=$(git remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
gh release view "v$version" --repo "$repo" >/dev/null 2>&1 && { echo "release: GitHub already has v$version" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "release: gh isn't signed in (gh auth login)" >&2; exit 1; }
profile=${ROLLING_NOTARY_PROFILE:-rolling}
sign_update=$root/.build/artifacts/sparkle/Sparkle/bin/sign_update
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || {
  echo "release: no notary profile '$profile' (xcrun notarytool store-credentials $profile)" >&2
  exit 1
}

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

say "building $version"
ROLLING_VERSION=$version scripts/make-app.sh "$stage" >/dev/null
app=$stage/Rolling.app
build=$(defaults read "$app/Contents/Info.plist" CFBundleVersion)
[ -x "$sign_update" ] || { echo "release: Sparkle's tools are missing (swift package resolve)" >&2; exit 1; }
case "$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)" in
  "Developer ID Application:"*) ;;
  *) echo "release: the build isn't signed with a Developer ID" >&2; exit 1 ;;
esac

# Sends FILE (a zip of the app, or the disk image) to Apple and waits.
notarize() {
  result=$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait 2>&1) || true
  printf '%s\n' "$result" | grep -E '^ *status:' >&2 || true
  if ! printf '%s\n' "$result" | grep -q 'status: Accepted'; then
    id=$(printf '%s\n' "$result" | sed -n 's/^ *id: //p' | head -1)
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || printf '%s\n' "$result" >&2
    echo "release: Apple didn't accept $(basename "$1")" >&2
    exit 1
  fi
}

say "notarizing (a few minutes)"
ditto -c -k --keepParent "$app" "$stage/notarize.zip"
notarize "$stage/notarize.zip"
xcrun stapler staple "$app" >/dev/null
spctl -a -t exec -vv "$app" 2>&1 | sed 's/^/  /' >&2

say "packaging"
zip=$(scripts/package-download.sh "$app" "$stage/out")
cp "$zip" "$stage/out/Rolling.zip"
signature=$("$sign_update" "$zip")
ed=$(printf '%s' "$signature" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
length=$(printf '%s' "$signature" | sed -n 's/.*length="\([0-9]*\)".*/\1/p')
[ -n "$ed" ] && [ -n "$length" ] || { echo "release: sign_update gave no signature: $signature" >&2; exit 1; }
sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)
url=https://github.com/$repo/releases/download/v$version/Rolling-$version.zip

say "making the disk image and notarizing it"
dmg=$stage/out/Rolling-$version.dmg
scripts/make-dmg.sh "$app" "$dmg" >/dev/null
notarize "$dmg"
xcrun stapler staple "$dmg" >/dev/null
spctl -a -t open --context context:primary-signature "$dmg" || { echo "release: Gatekeeper refuses the disk image" >&2; exit 1; }
cp "$dmg" "$stage/out/Rolling.dmg"
dmg_sha=$(shasum -a 256 "$dmg" | cut -d' ' -f1)
dmg_bytes=$(stat -f %z "$dmg")
dmg_url=https://github.com/$repo/releases/download/v$version/Rolling-$version.dmg

say "recording the release"
ROLLING_RELEASE_VERSION=$version ROLLING_RELEASE_BUILD=$build ROLLING_RELEASE_ED=$ed \
  ROLLING_RELEASE_LENGTH=$length ROLLING_RELEASE_NOTES=$notes ROLLING_RELEASE_URL=$url \
  ROLLING_RELEASE_SHA=$sha ROLLING_RELEASE_DMG=$dmg_url ROLLING_RELEASE_DMG_SHA=$dmg_sha \
  ROLLING_RELEASE_DMG_BYTES=$dmg_bytes python3 - <<'PY'
import datetime, json, os
env = os.environ
path = "site/src/data/releases.json"
try:
    releases = json.load(open(path))
except FileNotFoundError:
    releases = []
download = json.load(open("site/src/data/download.json"))
notes = [n.strip() for n in env.get("ROLLING_RELEASE_NOTES", "").replace("\n", ";").split(";") if n.strip()]
releases.insert(0, {
    "version": env["ROLLING_RELEASE_VERSION"],
    "build": env["ROLLING_RELEASE_BUILD"],
    "date": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat(),
    "macos": download["macos"],
    "file": env["ROLLING_RELEASE_URL"],
    "bytes": int(env["ROLLING_RELEASE_LENGTH"]),
    "sha256": env["ROLLING_RELEASE_SHA"],
    "edSignature": env["ROLLING_RELEASE_ED"],
    "dmg": env["ROLLING_RELEASE_DMG"],
    "dmgBytes": int(env["ROLLING_RELEASE_DMG_BYTES"]),
    "dmgSha256": env["ROLLING_RELEASE_DMG_SHA"],
    "notes": notes,
})
with open(path, "w") as f:
    json.dump(releases, f, indent=2)
    f.write("\n")
download.update({
    "dmg": env["ROLLING_RELEASE_DMG"],
    "dmgBytes": int(env["ROLLING_RELEASE_DMG_BYTES"]),
    "dmgSha256": env["ROLLING_RELEASE_DMG_SHA"],
})
with open("site/src/data/download.json", "w") as f:
    json.dump(download, f, indent=2)
    f.write("\n")
PY

say "committing and tagging v$version"
git add site/src/data/download.json site/src/data/releases.json
git commit -q -m "Release $version"
git tag -a "v$version" -m "Rolling $version"
git push -q origin HEAD "v$version"

say "publishing the GitHub release"
body=$stage/notes.md
printf '%s' "$notes" | tr ';' '\n' | sed -e 's/^ *//' -e '/^$/d' -e 's/^/- /' > "$body"
[ -s "$body" ] || echo "Rolling $version." > "$body"
printf '\nOpen Rolling-%s.dmg and drag Rolling into Applications, or `brew install --cask skyaara/tap/rolling`.\nmacOS %s or later, Apple silicon. Signed with a Developer ID and notarized.\n\nSHA-256\n- Rolling-%s.dmg: `%s`\n- Rolling-%s.zip: `%s`\n' \
  "$version" "$(defaults read "$app/Contents/Info.plist" LSMinimumSystemVersion)" "$version" "$dmg_sha" "$version" "$sha" >> "$body"
gh release create "v$version" "$dmg" "$stage/out/Rolling.dmg" "$zip" "$stage/out/Rolling.zip" --repo "$repo" \
  --title "Rolling $version" --notes-file "$body" --verify-tag --latest >/dev/null
got=$(curl -fsSL "$url" | shasum -a 256 | cut -d' ' -f1)
[ "$got" = "$sha" ] || { echo "release: $url doesn't match the zip ($got)" >&2; exit 1; }
got=$(curl -fsSL "$dmg_url" | shasum -a 256 | cut -d' ' -f1)
[ "$got" = "$dmg_sha" ] || { echo "release: $dmg_url doesn't match the disk image ($got)" >&2; exit 1; }

if $cask; then
  say "updating the Homebrew cask"
  scripts/cask.sh "$version" "$dmg_sha" --publish >&2
fi

if $deploy; then
  say "building and deploying the site"
  (cd site && ./node_modules/.bin/astro build >/dev/null)
  grep -q "<sparkle:shortVersionString>$version<" site/dist/appcast.xml || { echo "release: the appcast doesn't list $version" >&2; exit 1; }
  (cd site && npx wrangler pages deploy dist --project-name rolling --branch main --commit-dirty=true \
    --profile "${ROLLING_WRANGLER_PROFILE:-aakash}") >&2
fi

if $install; then
  say "installing into ~/Applications"
  rm -rf "$HOME/Applications/Rolling.app"
  ditto "$app" "$HOME/Applications/Rolling.app"
fi

say "released $version (build $build)"
echo "https://github.com/$repo/releases/tag/v$version"
