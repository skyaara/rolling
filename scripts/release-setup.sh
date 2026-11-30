#!/bin/sh
# Sets up the repository for the release workflow, once. Run it yourself in
# a terminal: it asks for files and passwords and hands them straight to
# GitHub (gh secret set), and nothing is kept on disk.
#   scripts/release-setup.sh [environment|developer-id|notary|sparkle]
# With no step it does all four:
#  environment   the `release` environment: only v1.2.3 tags may use it, and
#                each run waits for your approval before it can read the
#                secrets below, which live in it alone;
#  developer-id  DEVELOPER_ID_P12 and its password: the "Developer ID
#                Application" certificate with its private key, exported from
#                Keychain Access (My Certificates, right-click, Export, .p12);
#  notary        NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER: an App Store Connect
#                API key with Developer access (App Store Connect, Users and
#                Access, Integrations, Team Keys); the .p8 downloads once;
#  sparkle       SPARKLE_PRIVATE_KEY: Sparkle's private key, exported from the
#                login keychain with generate_keys -x. Whoever has it can sign
#                updates every installed Rolling accepts.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
repo=$(git remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
env=release
step=${1:-all}

say() { printf '\n== %s\n' "$*"; }
ask() { printf '%s ' "$1" >&2; read -r answer; printf '%s' "$answer"; }
secret() { gh secret set "$1" --env "$env" --repo "$repo"; }

environment() {
  say "the $env environment"
  me=$(gh api user --jq .id)
  printf '{"wait_timer":0,"prevent_self_review":false,"reviewers":[{"type":"User","id":%s}],"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' "$me" |
    gh api -X PUT "repos/$repo/environments/$env" --input - >/dev/null
  if ! gh api "repos/$repo/environments/$env/deployment-branch-policies" --jq '.branch_policies[] | .type + " " + .name' | grep -qx 'tag v\*'; then
    gh api -X POST "repos/$repo/environments/$env/deployment-branch-policies" -f name='v*' -f type=tag >/dev/null
  fi
  echo "Runs for v* tags only, each waiting for you to approve."
}

developer_id() {
  say "the Developer ID certificate"
  p12=$(ask "The exported .p12 file:")
  [ -f "$p12" ] || { echo "No such file: $p12" >&2; exit 1; }
  base64 -i "$p12" | secret DEVELOPER_ID_P12
  echo "Its password (typed here, sent to GitHub):"
  secret DEVELOPER_ID_P12_PASSWORD
  echo "You can delete $p12 now."
}

notary() {
  say "the App Store Connect API key"
  p8=$(ask "The AuthKey_….p8 file:")
  [ -f "$p8" ] || { echo "No such file: $p8" >&2; exit 1; }
  id=$(basename "$p8" .p8 | sed -n 's/^AuthKey_//p')
  [ -n "$id" ] || id=$(ask "Its key ID:")
  issuer=$(ask "The issuer ID (above the keys list):")
  secret NOTARY_KEY < "$p8"
  printf '%s' "$id" | secret NOTARY_KEY_ID
  printf '%s' "$issuer" | secret NOTARY_ISSUER
  echo "Keep $p8 somewhere safe or delete it; Apple won't let you download it again."
}

sparkle() {
  say "Sparkle's private key"
  tools=$root/.build/artifacts/sparkle/Sparkle/bin
  [ -x "$tools/generate_keys" ] || swift package resolve >/dev/null
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  "$tools/generate_keys" -x "$dir/key" >/dev/null
  secret SPARKLE_PRIVATE_KEY < "$dir/key"
  rm -P "$dir/key" 2>/dev/null || rm -f "$dir/key"
}

case "$step" in
  environment) environment ;;
  developer-id) developer_id ;;
  notary) notary ;;
  sparkle) sparkle ;;
  all) environment; developer_id; notary; sparkle ;;
  *) echo "usage: scripts/release-setup.sh [environment|developer-id|notary|sparkle]" >&2; exit 64 ;;
esac
say "done"
gh secret list --env "$env" --repo "$repo"
