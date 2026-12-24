#!/bin/sh
# Runs everything CI runs. Needs the tools from rokit.toml on PATH.
set -e
cd "$(dirname "$0")"
[ -f globalTypes.d.luau ] || curl -sSfLo globalTypes.d.luau https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.71.0/scripts/globalTypes.d.luau
[ -f roblox.yml ] || selene generate-roblox-std
stylua --check src Tests scripts
selene src
rojo sourcemap default.project.json -o sourcemap.json
luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json --base-luaurc=.luaurc --ignore="src/Server/Lumen/**" src
lune run scripts/cape-mesh.luau check
lune run scripts/commands.luau check
lune run scripts/parts.luau check
lune run scripts/fragments.luau check
# Several at a time, each printed when it is done. Fails if any of them did.
printf '%s\n' Tests/*.spec.luau Tests/NewDex/*.spec.luau | xargs -P "$(getconf _NPROCESSORS_ONLN)" -I {} sh -c '
	output=$(lune run "$1" 2>&1) && status=0 || status=1
	printf "== %s\n%s\n" "$1" "$output"
	exit $status
' check {}
rojo build model.project.json -o Keystone.rbxm
rojo build model.nolumen.project.json -o Keystone-NoLumen.rbxm
