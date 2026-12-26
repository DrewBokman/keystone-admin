#!/bin/sh
# Brings Dex's client up to a checkout of https://github.com/DrewBokman/NewDex, and keeps Keystone's changes to it:
#
#     scripts/update-dex.sh ../newdex           # merge the checkout's commit into Keystone
#     scripts/update-dex.sh ../newdex --diff    # only show Keystone's changes to the present version
#
# Every file is merged from three versions: the one Keystone's was made from, Keystone's, and the new one. Where both
# changed the same lines, both stay in the file between conflict marks, and the file is listed at the end.
# src/Server/Dex/SOURCE.md has the commit and says what to do after this.
set -e
[ -d "$1/src/Dex_Client" ] || { echo "usage: scripts/update-dex.sh <checkout of NewDex> [--diff]" >&2; exit 1; }
source=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
root=$(pwd)
notes=src/Server/Dex/SOURCE.md
client=src/Server/Dex/Dex_Client
spy=src/Server/Dex/RemoteSpy.luau
tests=Tests/NewDex
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Writes what Keystone takes of a commit to a folder, where Keystone has it and the way Keystone keeps it:
# - Files end in .luau and have Keystone's formatting.
# - The client is all --!nonstrict, as NewDex checks its types itself and with other settings, and its UDim2s are
#   written as selene wants them.
# - The extension CodeExecution is left out, since Keystone has its own in src/Features/Code/Server/Code.
# - The tests look for the files where they are in Keystone.
pristine() {
	files="$work/files"
	mkdir -p "$files" "$2/$client" "$2/$tests"
	git -C "$source" archive "$1" src/Dex_Client src/Server/RemoteSpy.luau tests | tar -x -C "$files"
	mv "$files/src/Dex_Client/"* "$2/$client/"
	mv "$files/src/Server/RemoteSpy.luau" "$2/$spy"
	mv "$files/tests/"*.luau "$2/$tests/"
	rm -rf "$files" "$2/$client/main_NewDex/Extensions/CodeExecution"
	find "$2" -name '*.lua' | while read -r file; do
		mv "$file" "${file}u"
	done
	find "$2/$client" -name '*.luau' | while read -r file; do
		{
			echo '--!nonstrict'
			sed -E -e '1{/^--!/d;}' \
				-e 's/UDim2\.new\(([^,()]+), 0, ([^,()]+), 0\)/UDim2.fromScale(\1, \2)/g' \
				-e 's/UDim2\.new\(0, ([^,()]+), 0, ([^,()]+)\)/UDim2.fromOffset(\1, \2)/g' "$file"
		} > "$work/file"
		mv "$work/file" "$file"
	done
	find "$2/$tests" -name '*.luau' | while read -r file; do
		sed -E -e "s#src/Dex_Client#$client#g" \
			-e 's#src/Server/(RemoteSpy|ServerContext)#src/Server/Dex/\1#g' \
			-e 's#"\.\./src#"../../src#g' \
			-e 's#\.lua([^u]|$)#.luau\1#g' \
			-e 's#string\.sub\(path, 1, -5\)#string.sub(path, 1, -6)#g' \
			-e "s#lune run [Tt]ests/#lune run $tests/#g" "$file" > "$work/file"
		mv "$work/file" "$file"
	done
	# Once more, as stylua still changes a few of its own lines the second time.
	stylua --config-path "$root/stylua.toml" "$2"
	stylua --config-path "$root/stylua.toml" "$2"
}

old=$(sed -n 's/^Commit: `\([0-9a-f]*\)`$/\1/p' "$notes")
[ -n "$old" ] || { echo "$notes has no line with the commit" >&2; exit 1; }
git -C "$source" cat-file -e "$old^{commit}" 2>/dev/null || {
	echo "the checkout doesn't have commit $old. Is it a shallow clone?" >&2
	exit 1
}
pristine "$old" "$work/old"

if [ "$2" = "--diff" ]; then
	# Tests that only NewDex has say nothing about Keystone's changes.
	for file in "$work/old/$tests"/*; do
		[ -f "$tests/$(basename "$file")" ] || rm "$file"
	done
	for part in "$client" "$spy" "$tests"; do
		git --no-pager diff --no-index --stat --patch "$work/old/$part" "$part" || true
	done
	exit 0
fi

new=$(git -C "$source" rev-parse HEAD)
pristine "$new" "$work/new"
conflicts=
for file in $( (cd "$work/old" && find . -type f; cd "$work/new" && find . -type f) | sort -u); do
	file=${file#./}
	before="$work/old/$file" after="$work/new/$file"
	if [ ! -f "$before" ]; then
		if [ -f "$file" ]; then
			conflicts="$conflicts
  $file (new there, but Keystone already has a file of that name)"
		else
			mkdir -p "$(dirname "$file")"
			cp "$after" "$file"
		fi
	elif [ ! -f "$after" ]; then
		if [ -f "$file" ] && ! cmp -s "$file" "$before"; then
			conflicts="$conflicts
  $file (removed there, but Keystone changed it)"
		else
			rm -f "$file"
		fi
	elif [ -f "$file" ]; then
		git merge-file -L Keystone -L "$old" -L "$new" "$file" "$before" "$after" || conflicts="$conflicts
  $file"
	elif ! cmp -s "$before" "$after" && [ "${file#"$tests"}" = "$file" ]; then
		conflicts="$conflicts
  $file (changed there, but Keystone removed it)"
	fi
done
find "$client" -type d -empty -delete
sed -i.bak "s/^Commit: \`$old\`\$/Commit: \`$new\`/" "$notes"
rm "$notes.bak"

echo "Dex's client is now at $new."
if [ -n "$conflicts" ]; then
	printf 'Settle these by hand:%s\n' "$conflicts"
fi
others="src/Server src/Api.luau src/Config.luau LICENSE THIRD_PARTY_NOTICES.md"
# shellcheck disable=SC2086
if ! git -C "$source" diff --quiet "$old" "$new" -- $others; then
	printf '\nKeystone has its own server for Dex. These changed, look whether it needs the same:\n'
	# shellcheck disable=SC2086
	git -C "$source" --no-pager diff --stat "$old" "$new" -- $others
fi
