# Keystone

An admin system for Roblox experiences: commands, moderation, roles, logs and a panel for you and your staff. The
server decides everything. The interface only sends it the text of a command, and a player's device is never trusted.

![The command bar with a finished command, and below it what the command will do and to whom](docs/images/command-bar.png)

![The panel with someone selected in the player list](docs/images/panel.png)

<img src="docs/images/phone.png" width="260" alt="The panel on a phone, with someone selected"> <img src="docs/images/terminal.png" width="520" alt="The command bar in the Terminal theme">

*Rendered from the real interface code by the preview tool in `Tests/Preview`. These are not screenshots from Studio or
Roblox, which may look slightly different.*

## Install

1. Get `Keystone.rbxm`. It is attached to releases and to every run of the CI workflow under Actions, or you can build
   it with `rojo build model.project.json -o Keystone.rbxm`.
2. In Studio, drag the file into **ServerScriptService**. Everything stays inside the `Keystone` folder.
3. Open `Config` in that folder and add your staff to the roles.
4. Publish the experience. Roles, warnings, mutes and bans are only remembered in a published one. To have them in Studio
   as well, turn on **Enable Studio Access to API Services** in its security settings.
5. Play. Press `;` for the command bar, `F4` for the panel, or type a command in chat, such as `;help`.

If the experience is yours, you are its owner in Keystone too. For a group's experience that is the owner of the group.

## Roles

A role has a level, a list of permissions and rules for who has it:

```lua
{
	Id = "moderator",
	Name = "Moderator",
	Level = 200,
	Color = "#5BA8F5",
	Inherits = "helper",
	Permissions = { "moderation.*", "teleport.*", "-moderation.lock" },
	Members = {
		Users = { 156 },
		Groups = { { Id = 7, MinRank = 200 } },
		GamePasses = {},
	},
},
```

- Commands only affect people with a **lower level** than the person who runs them.
- A permission is one command (`moderation.kick`), a category (`moderation.*`) or everything (`*`). A `-` takes one away.
- `;setrole bob moderator` gives a role in game, for good. `;temprole` gives it for a while.

[docs/COMMANDS.md](docs/COMMANDS.md) lists every command with its permission. Two things to know before you start:

- In Studio everyone is an owner, so test players can't moderate each other. Set `StudioIsOwner = false` to try your roles.
- Only owners have [Dex](#dex) by default, an explorer that can change almost anything in the server.

## Using it

```text
;kick bob being rude
;speed bob,ada 40
;bring %red,-me
;ban bob 7d "said \"no\"" && announce Bob has left
```

Names can be shortened as long as they fit one person. `all`, `others`, `nearest`, `staff`, `%team`, `role:admin`, `#3`
and [other words](docs/COMMANDS.md#choosing-players) stand for groups, and `-` leaves someone out. `&&` joins commands.

The command bar completes with Tab, shows whom a command will affect before you run it, and goes through earlier lines
with the up arrow. Everything also works by touch and gamepad. Coming from Infinite Yield?
[docs/MIGRATION.md](docs/MIGRATION.md) says what each of its commands is called here, and which were left out and why.

`;theme` switches between Graphite, Paper and Terminal. [docs/THEMES.md](docs/THEMES.md) explains how to make your own.

## Dex

`;dex` opens an explorer for looking at the running server and changing it. Give `developer.dex` only to people you would
also let edit the experience in Studio.

- Dex keeps them from changing Keystone, reading its `Config`, passing for someone else, and directly touching a player
  of the same or a higher rank, their character or their chat.
- Everything else in that server is theirs. They can read ServerStorage and the server's console, change or delete the
  map, scripts and values such as money, delete lower ranked players and show text that Roblox hasn't filtered.
- That can reach people above them indirectly, for example through gravity, and it can make the server lag or crash.
- Dex can't change other servers, but your own scripts may save what was changed here. It can't run new code either,
  unless you [turn that on](docs/CODE.md).
- Changes go into the command log, which only holds the newest entries.

`;run` and `;runclient` run code that you type, for example `;run 1 + 1`. They are off until you turn them on, since they
give full control of the live game: see [docs/CODE.md](docs/CODE.md).

## Adding commands

From a script on the server:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AddCommand({
	Name = "coins",
	Category = "Economy", -- the permission is "economy.coins"
	Description = "Gives coins.",
	Args = {
		{ Name = "players", Type = "players" },
		{ Name = "amount", Type = "integer", Min = 1, Max = 10000 },
	},
	Run = function(context, players, amount)
		for _, player in players do
			player.leaderstats.Coins.Value += amount
		end
		return `Gave {amount} coins to {#players} players.`
	end,
})
```

It is completed, checked and logged like any other command. `HasPermission`, `GetRole`, `HasEffect`, `Teleport`,
`Run` and `AddArgumentType` are described in `src/API.luau`.

## Limits

- **It has not run in Roblox yet.** All tests run in a simulated Roblox outside of Studio. That covers the rules, the
  data and the layout of the interface, but not physics, animations, the feel of flying, real bans or real devices. Try
  it in a test place first.
- **Movement runs on the player's device.** Roblox lets each player simulate their own character, so flying, noclip,
  infinite jump, float and the camera commands do too. The server starts and stops them, and a client can't ask for
  them. An exploiter can still move as they like without Keystone. It is not an anti-cheat, but yours can ask
  `Keystone.HasEffect(player, "Fly")` to leave staff alone.
- **Glass behind windows is only on in Studio at first.** It uses Roblox's `UIBlur`, which is still in beta. Set
  `Config.Interface.Blur` to `true` once you have seen it work in your experience. Without it windows are solid, and
  dialogs still blur the scene behind them.
- **Logs are kept in memory**, for one server and up to `Config.Limits.LogLength` entries.
- `bans` lists bans made with Keystone. `baninfo` also shows Roblox's own record.

## Development

With [Rokit](https://github.com/rojo-rbx/rokit) installed:

```sh
rokit install
./check.sh
```

`check.sh` runs what CI runs: formatting, lints, types, every test and the build. After changing a command, run
`lune run scripts/commands.luau` to update its documentation. `rojo serve` syncs the source into an open place.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it is put together, and
[Tests/Preview/README.md](Tests/Preview/README.md) how to look at the interface without Studio.

## Licence

MIT, see [LICENSE](LICENSE). Dex and flight come from Adonis. [NOTICE.md](NOTICE.md) has their licence and where the ideas
for commands and completion came from.
