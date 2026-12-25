#!/bin/sh
# Opens the window that shows every part of the kit. `tools/showcase.sh 2` starts at its second page.
# It is a program of its own, which app/bundle.sh and app/release.sh know nothing about.
set -eu
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"
blood build showcase.main -o .build/showcase >&2
exec .build/showcase "$@"
