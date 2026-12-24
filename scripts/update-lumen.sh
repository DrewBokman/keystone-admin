#!/bin/sh
# Copies Lumen's modules from a checkout of https://github.com/DrewBokman/Lumen, unchanged, and notes its
# commit in NOTICE.md:
#
#     scripts/update-lumen.sh ../lumen
#
# Run ./check.sh afterwards. Tests/Code.spec.luau runs code with both modules.
set -e
[ -f "$1/dist/luau/LumenLuau.luau" ] || { echo "usage: scripts/update-lumen.sh <checkout of Lumen>" >&2; exit 1; }
source=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
target=src/Server/Lumen
mkdir -p "$target"
cp "$source/dist/luau/LumenLuau.luau" "$source/dist/luau/LumenVM.luau" "$target/"
{
	printf '%s\n' '--[['
	cat "$source/LICENSE"
	printf '%s\n' ']]' '' 'return nil'
} > "$target/Licence.luau"
commit=$(git -C "$source" rev-parse HEAD)
sed -i.bak -E "s|(Lumen's commit: \`)[0-9a-f]+(\`)|\1$commit\2|" NOTICE.md
rm NOTICE.md.bak
echo "Lumen is now at $commit"
