#!/bin/sh
# Writes Rolling's Homebrew cask for a release, and with --publish puts it in
# the tap, so `brew install --cask skyaara/tap/rolling` installs it.
#   scripts/cask.sh VERSION DMG_SHA256 [--publish]
# Without --publish it prints the cask. The tap is ROLLING_TAP (default
# skyaara/homebrew-tap), its cask at Casks/rolling.rb; scripts/release.sh
# runs this after the GitHub release is up. Needs gh signed in with write
# access to the tap.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
version=${1:?usage: scripts/cask.sh VERSION DMG_SHA256 [--publish]}
sha=${2:?usage: scripts/cask.sh VERSION DMG_SHA256 [--publish]}
publish=${3:-}
repo=$(git -C "$root" remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
tap=${ROLLING_TAP:-skyaara/homebrew-tap}

case "$version" in *[!0-9.]*|"") echo "cask: VERSION is numbers and dots, like 0.2.0" >&2; exit 64 ;; esac
case "$sha" in *[!0-9a-f]*) echo "cask: DMG_SHA256 is 64 hex digits" >&2; exit 64 ;; esac
[ ${#sha} -eq 64 ] || { echo "cask: DMG_SHA256 is 64 hex digits" >&2; exit 64; }

cask=$(cat <<RUBY
cask "rolling" do
  version "$version"
  sha256 "$sha"

  url "https://github.com/$repo/releases/download/v#{version}/Rolling-#{version}.dmg",
      verified: "github.com/$repo/"
  name "Rolling"
  desc "Record any app's window as a polished demo video"
  homepage "https://rolling.aakashreddy.com/"

  livecheck do
    url "https://rolling.aakashreddy.com/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: ">= :sequoia"

  app "Rolling.app"
  binary "#{appdir}/Rolling.app/Contents/MacOS/rolling"

  zap trash: [
    "~/.rolling",
    "~/Library/Application Support/Rolling",
    "~/Library/Caches/video.rolling.mac",
    "~/Library/HTTPStorages/video.rolling.mac",
    "~/Library/Preferences/video.rolling.mac.plist",
    "~/Library/Saved Application State/video.rolling.mac.savedState",
  ]
end
RUBY
)

if [ "$publish" != "--publish" ]; then
  printf '%s\n' "$cask"
  exit 0
fi

path=Casks/rolling.rb
current=$(gh api "repos/$tap/contents/$path" --jq .sha 2>/dev/null || true)
content=$(printf '%s\n' "$cask" | base64 | tr -d '\n')
if [ -n "$current" ]; then
  gh api -X PUT "repos/$tap/contents/$path" -f message="rolling $version" -f content="$content" -f sha="$current" >/dev/null
else
  gh api -X PUT "repos/$tap/contents/$path" -f message="rolling $version" -f content="$content" >/dev/null
fi
echo "https://github.com/$tap/blob/HEAD/$path"
