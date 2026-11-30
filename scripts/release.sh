#!/bin/sh
# Ships a release of Rolling, start to finish:
#   scripts/release.sh VERSION [--notes "one line; another" | --notes-file FILE]
#                              [--install] [--no-deploy]
#
#  1. checks the tree is clean, VERSION (like 0.2.0) is new, and gh is signed in;
#  2. builds Rolling.app at VERSION, signed with the Developer ID;
#  3. notarizes it with Apple and staples the ticket;
#  4. zips it as Rolling-VERSION.zip and signs the zip with Rolling's EdDSA
#     key for Sparkle;
#  5. adds the release to site/src/data/releases.json (the site's
#     /appcast.xml and list of releases) and download.json (its button);
#  6. commits those, tags vVERSION and pushes both;
#  7. publishes the GitHub release vVERSION with the zip, twice: as
#     Rolling-VERSION.zip, which the appcast and the button link and which
#     never changes, and as Rolling.zip, so
#     github.com/OWNER/REPO/releases/latest/download/Rolling.zip is always
#     the newest; then downloads it back and checks its SHA-256;
#  8. builds and deploys the site, so the appcast only ever names a zip
#     that is already there.
#
# Needs: the Developer ID certificate; the notary profile in the keychain
# (xcrun notarytool store-credentials rolling; ROLLING_NOTARY_PROFILE names
# another); Sparkle's private key in the login keychain (made once with
# .build/artifacts/sparkle/Sparkle/bin/generate_keys; back it up with
# generate_keys -x FILE, since without it no update can be signed); gh signed
# in with access to the repository; and wrangler signed in
# (ROLLING_WRANGLER_PROFILE, default aakash).
# --install also puts the release in ~/Applications.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

version=
notes=
install=false
deploy=true
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) notes=$2; shift 2 ;;
    --notes-file) notes=$(cat "$2"); shift 2 ;;
    --install) install=true; shift ;;
    --no-deploy) deploy=false; shift ;;
    -*) echo "release: unknown option $1" >&2; exit 64 ;;
    *) [ -z "$version" ] || { echo "release: one VERSION only" >&2; exit 64; }; version=$1; shift ;;
  esac
done
version=${version#v}
case "$version" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "usage: scripts/release.sh VERSION [--notes TEXT | --notes-file FILE] [--install] [--no-deploy]" >&2; exit 64 ;;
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

say "notarizing (a few minutes)"
ditto -c -k --keepParent "$app" "$stage/notarize.zip"
result=$(xcrun notarytool submit "$stage/notarize.zip" --keychain-profile "$profile" --wait 2>&1) || true
printf '%s\n' "$result" | grep -E '^ *status:' >&2 || true
if ! printf '%s\n' "$result" | grep -q 'status: Accepted'; then
  id=$(printf '%s\n' "$result" | sed -n 's/^ *id: //p' | head -1)
  [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || printf '%s\n' "$result" >&2
  echo "release: Apple didn't accept it" >&2
  exit 1
fi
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

say "recording the release"
ROLLING_RELEASE_VERSION=$version ROLLING_RELEASE_BUILD=$build ROLLING_RELEASE_ED=$ed \
  ROLLING_RELEASE_LENGTH=$length ROLLING_RELEASE_NOTES=$notes ROLLING_RELEASE_URL=$url \
  ROLLING_RELEASE_SHA=$sha python3 - <<'PY'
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
    "notes": notes,
})
with open(path, "w") as f:
    json.dump(releases, f, indent=2)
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
printf '\nmacOS %s or later, Apple silicon. Signed with a Developer ID and notarized.\nSHA-256 of Rolling-%s.zip: `%s`\n' \
  "$(defaults read "$app/Contents/Info.plist" LSMinimumSystemVersion)" "$version" "$sha" >> "$body"
gh release create "v$version" "$zip" "$stage/out/Rolling.zip" --repo "$repo" --title "Rolling $version" \
  --notes-file "$body" --verify-tag --latest >/dev/null
got=$(curl -fsSL "$url" | shasum -a 256 | cut -d' ' -f1)
[ "$got" = "$sha" ] || { echo "release: $url doesn't match the zip ($got)" >&2; exit 1; }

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
