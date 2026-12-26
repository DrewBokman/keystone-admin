#!/bin/sh
# Runs everything CI runs. Needs the tools from rokit.toml on PATH.
#
#   ./check.sh              everything
#   ./check.sh build        formatting, lints, types, generated files and the models, without the tests
#   ./check.sh tests 2/8    the second of eight parts of the tests, as CI splits them
set -e
cd "$(dirname "$0")"

build() {
	[ -f globalTypes.d.luau ] || curl -sSfL --retry 5 --retry-all-errors --retry-max-time 120 -o globalTypes.d.luau https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.71.0/scripts/globalTypes.d.luau
	[ -f roblox.yml ] || selene generate-roblox-std
	stylua --check src Tests scripts
	selene src
	rojo sourcemap default.project.json -o sourcemap.json
	luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json --base-luaurc=.luaurc --ignore="src/Server/Lumen/**" src
	lune run scripts/cape-mesh.luau check
	lune run scripts/commands.luau check
	lune run scripts/parts.luau check
	lune run scripts/fragments.luau check
	lune run scripts/wiki.luau check
	rojo build model.project.json -o Keystone.rbxm
	rojo build model.nolumen.project.json -o Keystone-NoLumen.rbxm
}

# Several at a time, each printed when it is done. Fails if any of them did, after all have run.
# Clean takes far longer than any other, so its tests are split again.
tests() {
	printf '%s\n' Tests/*.spec.luau Tests/NewDex/*.spec.luau |
		awk '/\/Clean\.spec/ { for (i = 1; i <= 4; i++) print $0 " " i "/4"; next } { print }' |
		awk -v part="${1%/*}" -v parts="${1#*/}" 'NR % parts == part % parts' |
		xargs -P "$(getconf _NPROCESSORS_ONLN)" -I {} sh -c '
			output=$(lune run $1 2>&1) && status=0 || status=1
			printf "== %s\n%s\n" "$1" "$output"
			exit $status
		' check {}
}

case "${1:-all}" in
	build) build ;;
	tests) tests "${2:-1/1}" ;;
	all)
		build
		tests 1/1
		;;
	*)
		echo "Use: ./check.sh [build | tests <part>/<parts>]" >&2
		exit 2
		;;
esac
