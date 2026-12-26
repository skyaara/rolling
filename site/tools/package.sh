#!/bin/sh
# Says where Blood keeps the package NAME, in the version that ../package.lock has: tools/package.sh NAME
set -eu
hash=$(sed -n "/^ *name: \"$1\"\$/,/^ *}/s/^ *hash: \"blake3:\([0-9a-f]*\)\"\$/\1/p" "$(dirname "$0")/../../package.lock")
at="$HOME/.cache/blood/v1/pkgs/$hash"
[ -n "$hash" ] && [ -d "$at" ] || { echo "package.sh: $1 is not there as package.lock has it. Run blood pkg fetch." >&2; exit 1; }
echo "$at"
