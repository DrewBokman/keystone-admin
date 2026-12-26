#!/bin/sh
# Puts the two Wally packages together from src, in the folder given or build/wally. A registry takes no package over 2 MiB, so
# Client, Themes and the Client of each feature are in one of their own, see wally/keystone/init.luau.
#
#   scripts/wally.sh
#   wally publish --project-path build/wally/keystone-client
#   wally publish --project-path build/wally/keystone
#
# Raise the version in both wally.toml, and in the dependency, before that. What is published can't be changed any more.
set -e
cd "$(dirname "$0")/.."
OUT="${1:-build/wally}"
SECOND="Client Themes"

if [ -e "$OUT" ]; then
	echo "$OUT is there already. Delete it first." >&2
	exit 1
fi
for name in keystone keystone-client; do
	to="$OUT/$name"
	mkdir -p "$to/src/Keystone"
	cp "wally/$name/wally.toml" wally/README.md LICENSE NOTICE.md "$to/"
	cp "wally/$name/init.luau" "$to/src/"
	cat > "$to/default.project.json" <<-END
		{
			"name": "$name",
			"emitLegacyScripts": false,
			"syncRules": [{ "pattern": "*.local.luau", "use": "legacyClientScript", "suffix": ".local.luau" }],
			"tree": { "\$path": "src" }
		}
	END
done
# .config.luau says what the @ in every require means. src/* alone would leave it out.
for path in src/.config.luau src/*; do
	half=keystone
	for one in $SECOND; do
		[ "$path" != "src/$one" ] || half=keystone-client
	done
	cp -R "$path" "$OUT/$half/src/Keystone/"
done
for path in "$OUT"/keystone/src/Keystone/Features/*/Client; do
	feature="$(basename "$(dirname "$path")")"
	mkdir -p "$OUT/keystone-client/src/Keystone/Features/$feature"
	mv "$path" "$OUT/keystone-client/src/Keystone/Features/$feature/"
done
# The package starts it when everything is there.
echo '{ "properties": { "Disabled": true } }' > "$OUT/keystone/src/Keystone/Loader.meta.json"
