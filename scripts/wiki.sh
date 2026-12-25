#!/bin/sh
# Puts the pages in wiki/ together for GitHub's wiki, or only checks them:
#
#     scripts/wiki.sh <folder>    checks, then writes the pages and images into the folder
#     scripts/wiki.sh check       fails on dead links, missing images or alt text, and images that are too large
#
# .github/workflows/wiki.yml runs it when something on main changes that the wiki is made from. scripts/wiki.luau does the work.
set -e
[ -n "$1" ] || { echo "usage: scripts/wiki.sh <folder>, or scripts/wiki.sh check" >&2; exit 1; }
to=$1
if [ "$to" != check ]; then
	mkdir -p "$to"
	to=$(cd "$to" && pwd)
fi
cd "$(dirname "$0")/.."
exec lune run scripts/wiki.luau "$to"
