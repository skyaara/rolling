#!/bin/sh
# Ships a release of Rolling:
#   scripts/release.sh VERSION --notes "one line; another" [--install] [--no-deploy] [--no-cask]
#   scripts/release.sh VERSION --publish [--install] [--no-deploy] [--no-cask]
#
# GitHub builds it; this Mac checks it and publishes it.
#  1. checks the tree is clean and pushed, and VERSION (like 0.2.0) is new;
#  2. tags vVERSION, with the notes as the tag's message, and pushes the tag;
#  3. waits for the release workflow (.github/workflows/release.yml), which
#     waits for your approval in the Actions tab, then builds, signs and
#     notarizes the zip and the disk image on GitHub's Xcode runner,
#     attests where they came from, and leaves them as a draft release;
#  4. downloads the draft and checks it: the files' SHA-256, their build
#     provenance (gh attestation verify), Gatekeeper, the version, and the
#     zip's Sparkle signature against the key in the login keychain;
#  5. records it in the site's repository (github.com/skyaara/rolling-site,
#     checked out beside this one or at ROLLING_SITE): src/data/releases.json
#     (its /appcast.xml and list of releases), download.json (its button) and
#     app/ (this README, the skill and `rolling help`); commits and pushes;
#  6. publishes the draft as the latest release and checks its downloads;
#  7. updates the Homebrew cask in the tap (scripts/cask.sh);
#  8. builds and deploys the site (its scripts/deploy.sh), so installed
#     copies see the update.
# --publish starts at step 4, for a draft that's already built (say, after
# re-running a failed workflow).
#
# Needs: gh signed in with access to the repository and the tap
# (ROLLING_TAP, default skyaara/homebrew-tap); Sparkle's private key in the
# login keychain; the site's repository, clean, with its packages installed
# and wrangler signed in (ROLLING_WRANGLER_PROFILE, default aakash). The
# workflow's own keys live in the repository's `release`
# environment (scripts/release-setup.sh). scripts/release-build.sh builds
# the same files on this Mac, if GitHub can't.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

version=
notes=
publish_only=false
install=false
deploy=true
cask=true
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) notes=$2; shift 2 ;;
    --notes-file) notes=$(cat "$2"); shift 2 ;;
    --publish) publish_only=true; shift ;;
    --install) install=true; shift ;;
    --no-deploy) deploy=false; shift ;;
    --no-cask) cask=false; shift ;;
    -*) echo "release: unknown option $1" >&2; exit 64 ;;
    *) [ -z "$version" ] || { echo "release: one VERSION only" >&2; exit 64; }; version=$1; shift ;;
  esac
done
version=${version#v}
usage="usage: scripts/release.sh VERSION (--notes TEXT | --notes-file FILE | --publish) [--install] [--no-deploy] [--no-cask]"
case "$version" in
  *[!0-9.]* | "" | .* | *.) echo "$usage" >&2; exit 64 ;;
esac
tag=v$version

say() { printf '\n== %s\n' "$*" >&2; }
fail() { echo "release: $*" >&2; exit 1; }

gh auth status >/dev/null 2>&1 || fail "gh isn't signed in (gh auth login)"
repo=$(git remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
sign_update=$root/.build/artifacts/sparkle/Sparkle/bin/sign_update
[ -x "$sign_update" ] || fail "Sparkle's tools are missing (swift package resolve)"
site=${ROLLING_SITE:-$root/../rolling-site}
[ -f "$site/src/data/releases.json" ] && [ -x "$site/scripts/sync-app.sh" ] ||
  fail "the site's repository isn't at $site (ROLLING_SITE says where it is)"
site=$(cd "$site" && pwd)
[ -z "$(git -C "$site" status --porcelain)" ] || { git -C "$site" status --short >&2; fail "commit or stash the changes in $site first"; }
git -C "$site" pull -q --ff-only || fail "$site isn't up to date with its origin"
if grep -q "\"version\": \"$version\"" "$site/src/data/releases.json"; then
  fail "$version is already in the site's src/data/releases.json"
fi

if ! $publish_only; then
  say "checking"
  [ -n "$notes" ] || fail "say what's new with --notes \"one line; another\""
  [ -z "$(git status --porcelain)" ] || { git status --short >&2; fail "commit or stash your changes first"; }
  git fetch -q origin
  git merge-base --is-ancestor HEAD origin/main || fail "push this commit to main first: the workflow builds what's on GitHub"
  git rev-parse -q --verify "refs/tags/$tag" >/dev/null && fail "$tag is already tagged here"
  [ -z "$(git ls-remote --tags origin "refs/tags/$tag")" ] || fail "$tag is already on GitHub"
  gh release view "$tag" --repo "$repo" >/dev/null 2>&1 && fail "GitHub already has a release $tag"

  say "tagging $tag"
  git tag -a "$tag" -m "$notes"
  git push -q origin "refs/tags/$tag"

  say "waiting for the release workflow to start"
  run=
  tries=0
  while [ -z "$run" ]; do
    tries=$((tries + 1))
    [ $tries -le 60 ] || fail "no release workflow run for $tag after five minutes; see https://github.com/$repo/actions"
    sleep 5
    run=$(gh run list --repo "$repo" --workflow release.yml --event push --limit 20 --json databaseId,headBranch \
      --jq ".[] | select(.headBranch == \"$tag\") | .databaseId" | head -1)
  done
  echo "Approve it to start: https://github.com/$repo/actions/runs/$run" >&2
  gh run watch "$run" --repo "$repo" --exit-status --interval 20 >/dev/null ||
    fail "the workflow didn't finish; fix it, re-run it from https://github.com/$repo/actions/runs/$run, then: scripts/release.sh $version --publish"
fi

say "checking the draft"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
[ "$(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft 2>/dev/null)" = true ] ||
  fail "there's no draft release $tag to publish"
gh release download "$tag" --repo "$repo" --dir "$stage/files"
files=$stage/files
meta() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$files/release.json" "$1"; }
[ "$(meta version)" = "$version" ] || fail "the draft's release.json is for $(meta version), not $version"
zip=$files/$(meta zip)
dmg=$files/$(meta dmg)
[ "$(shasum -a 256 "$zip" | cut -d' ' -f1)" = "$(meta sha256)" ] || fail "$(basename "$zip") doesn't match release.json"
[ "$(shasum -a 256 "$dmg" | cut -d' ' -f1)" = "$(meta dmgSha256)" ] || fail "$(basename "$dmg") doesn't match release.json"
cmp -s "$zip" "$files/Rolling.zip" || fail "Rolling.zip isn't Rolling-$version.zip"
cmp -s "$dmg" "$files/Rolling.dmg" || fail "Rolling.dmg isn't Rolling-$version.dmg"
for f in "$dmg" "$zip"; do
  gh attestation verify "$f" --repo "$repo" --signer-workflow "github.com/$repo/.github/workflows/release.yml" \
    --source-ref "refs/tags/$tag" >/dev/null || fail "$(basename "$f") has no build provenance from $repo's release workflow at $tag"
done
"$sign_update" --verify "$zip" "$(meta edSignature)" >/dev/null 2>&1 ||
  fail "the zip's Sparkle signature isn't from Rolling's key: installed copies would refuse it"
spctl -a -t open --context context:primary-signature "$dmg" || fail "Gatekeeper refuses the disk image"
ditto -x -k "$zip" "$stage/app"
spctl -a -t exec "$stage/app/Rolling.app" || fail "Gatekeeper refuses Rolling.app"
[ "$(defaults read "$stage/app/Rolling.app/Contents/Info.plist" CFBundleShortVersionString)" = "$version" ] ||
  fail "Rolling.app in the zip isn't $version"
echo "  checksums, provenance, Sparkle signature, Gatekeeper and version all good" >&2

say "recording the release"
git fetch -q origin "refs/tags/$tag:refs/tags/$tag" 2>/dev/null || true
notes=$(git tag -l --format='%(contents)' "$tag" | sed '/^-----BEGIN/,$d')
base=https://github.com/$repo/releases/download/$tag
"$site/scripts/sync-app.sh" "$root" 2>/dev/null
ROLLING_SITE=$site ROLLING_RELEASE_META=$files/release.json ROLLING_RELEASE_NOTES=$notes ROLLING_RELEASE_BASE=$base python3 - <<'PY'
import datetime, json, os
env = os.environ
meta = json.load(open(env["ROLLING_RELEASE_META"]))
base = env["ROLLING_RELEASE_BASE"]
notes = [n.strip() for n in env.get("ROLLING_RELEASE_NOTES", "").replace("\n", ";").split(";") if n.strip()]
now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
site = env["ROLLING_SITE"]
path = f"{site}/src/data/releases.json"
try:
    releases = json.load(open(path))
except FileNotFoundError:
    releases = []
releases.insert(0, {
    "version": meta["version"],
    "build": meta["build"],
    "date": now.isoformat(),
    "macos": meta["macos"],
    "file": f"{base}/{meta['zip']}",
    "bytes": meta["bytes"],
    "sha256": meta["sha256"],
    "edSignature": meta["edSignature"],
    "dmg": f"{base}/{meta['dmg']}",
    "dmgBytes": meta["dmgBytes"],
    "dmgSha256": meta["dmgSha256"],
    "notes": notes,
})
with open(path, "w") as f:
    json.dump(releases, f, indent=2)
    f.write("\n")
download = {
    "file": f"{base}/{meta['zip']}",
    "version": meta["version"],
    "macos": meta["macos"],
    "bytes": meta["bytes"],
    "sha256": meta["sha256"],
    "notarized": True,
    "date": now.date().isoformat(),
    "dmg": f"{base}/{meta['dmg']}",
    "dmgBytes": meta["dmgBytes"],
    "dmgSha256": meta["dmgSha256"],
}
with open(f"{site}/src/data/download.json", "w") as f:
    json.dump(download, f, indent=2)
    f.write("\n")
PY
git -C "$site" add app src/data/download.json src/data/releases.json
git -C "$site" commit -q -m "Release $version"
git -C "$site" push -q origin HEAD

say "publishing $tag"
gh release edit "$tag" --repo "$repo" --draft=false --latest >/dev/null
for f in "$(meta dmg)" "$(meta zip)"; do
  got=$(curl -fsSL "$base/$f" | shasum -a 256 | cut -d' ' -f1)
  [ "$got" = "$(shasum -a 256 "$files/$f" | cut -d' ' -f1)" ] || fail "$base/$f doesn't match the draft ($got)"
done

if $cask; then
  say "updating the Homebrew cask"
  scripts/cask.sh "$version" "$(meta dmgSha256)" --publish >&2
fi

if $deploy; then
  say "building and deploying the site"
  "$site/scripts/deploy.sh" >&2
  grep -q "<sparkle:shortVersionString>$version<" "$site/dist/appcast.xml" || fail "the deployed appcast doesn't list $version"
fi

if $install; then
  say "installing into ~/Applications"
  rm -rf "$HOME/Applications/Rolling.app"
  ditto "$stage/app/Rolling.app" "$HOME/Applications/Rolling.app"
fi

say "released $version (build $(meta build))"
echo "https://github.com/$repo/releases/tag/$tag"
