# Keystone

Server moderation and administration for Roblox: a command bar, a panel, roles, an anti-cheat and fun commands.

```toml
[server-dependencies]
Keystone = "drewbokman/keystone@0.1.0"
```

Your `ServerPackages` have to be somewhere in **ServerScriptService** or **ServerStorage**. Put a Script into ServerScriptService, with a ModuleScript called `Config` in it. Begin with a copy of [the usual one](https://github.com/DrewBokman/keystone-admin/blob/main/src/Config.luau).

```lua
local ServerScriptService = game:GetService("ServerScriptService")

require(ServerScriptService.ServerPackages.Keystone).Start({ Config = script.Config })
```

`Start` can also take `Themes` and `Addons`, folders with your own. Without `Config` the usual settings are used, and the owner of the game is the owner in Keystone.

The package `keystone-client` is the other half of this one and is installed with it.

[Getting started](https://github.com/DrewBokman/keystone-admin/blob/main/wiki/Getting-Started.md) · [Commands](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md) · [Settings](https://github.com/DrewBokman/keystone-admin/blob/main/wiki/Settings.md)
