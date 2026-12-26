![Adding commands](images/header-adding-commands.svg)

This page shows how to add a command of your own with a short script, so that it is completed, checked and logged like Keystone's.

> [!TIP]
> If your command only runs others, such as night, a storm and music, you don't need a script. Make it on the panel's [Automation](Automation.md) page. To build something into Keystone itself, see [Add a feature](Contributing.md#add-a-feature).

## Your first command

1. In Studio, add a **Script** to ServerScriptService. Don't put it into the Keystone folder, or an update could take it away.
2. Paste this into it:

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
   	Run = function(_context, players, amount)
   		for _, player in players do
   			player.leaderstats.Coins.Value += amount
   		end
   		return `Gave {amount} coins to {#players} players.`
   	end,
   })
   ```

3. Change the line with `leaderstats` to where your game keeps its coins.
4. Press Play, open the command bar with `;` and type:

   ```text
   ;coins me 25
   ```

The bar completes it, shows whom it will affect, and refuses 20000 before your function runs. The command is also on the panel's **Commands** page and in the log.

## Who may use it

The permission is the category and the name in small letters: `economy.coins`. Only the Owner role has it at first, since that role has everything. To give it to others, add it to a role in `Config`:

```lua
Permissions = { "economy.*" },
```

`"economy.*"` is every command of that category, `"economy.coins"` only this one. See [Roles and permissions](Roles-and-Permissions.md).

Apart from yourself, players can only be chosen if their role is **lower** than yours. You don't have to check that.

## What a definition can have

| Field | |
| --- | --- |
| `Name` | What people type. Letters, digits and `_`. It must not be taken |
| `Category` | The heading it is under, and the first part of the permission |
| `Description` | One sentence about what it does |
| `Run` | Your function. It gets the context and then a value for each argument |
| `Args` | The arguments, in order. Leave it out if there are none |
| `Aliases` | Other names, such as `{ "money" }` |
| `Permission` | Another permission than the category and the name |
| `Cooldown` | Seconds between two uses by the same person |
| `Dangerous` | `true` to have the command bar and the panel ask first |
| `AsksForGroups` | `true` to ask only for words such as `all` |
| `Unattended` | `true` if it also works for [scheduled events](Automation.md), when nobody is there. `context.Executor` then has a name and a user ID, but may not be a real player |
| `WritesText` | `true` if it shows others a text that somebody typed |

`;undo` can't put back what your command does, because Keystone doesn't know what it changes. It says so to whoever tries.

## Arguments

Each argument needs a `Name` and a `Type`. These are the types:

| Type | What people type | What your function gets |
| --- | --- | --- |
| `players` | `bob`, `bob,ada`, `all`, `%red` | A list of players |
| `player` | The same, but for one | A player |
| `user` | A username or user ID, also of somebody who isn't there | A table with `UserId`, `Name`, and `Player` if they are here |
| `number` | `1.5` | A number |
| `integer` | `25` | A whole number |
| `string` | One word, or several in quotes | Text |
| `text` | The rest of the line. Only as the last argument | Text |
| `boolean` | `on` or `off`, `yes` or `no` | `true` or `false` |
| `option` | One of `Options` | That option |
| `duration` | `30m`, `7d`, `perm` | Seconds, or `math.huge` for `perm` |
| `team` | The name of a team | A Team |
| `role` | The ID of a role | A table with its `Id`, `Name`, `Level` and more |
| `color` | `red`, `#FF8800`, `255,128,0` | A Color3 |

And these can be added to it:

| Field | For | |
| --- | --- | --- |
| `Optional` | all | `true` if it can be left out. Your function then gets `nil` |
| `Default` | all | What counts when it is left out, as somebody would type it: `"me"` or `"10"` |
| `Description` | all | A few words that help while typing |
| `Min`, `Max` | numbers and durations | The limits, for durations in seconds |
| `MaxLength` | texts | The most characters. 200 if you don't say |
| `Options` | `option` | The list to choose from |
| `Scope` | players and users | `"any"` to also allow people with the same or a higher role |

Use `Scope = "any"` only for commands that do nothing to anybody, such as showing something. An argument that can be left out has to come after all that can't.

You can make [a type of your own](Scripting-API.md#addargumenttype), such as the maps of your game.

## Answering

Return a sentence, and the person sees it. When something isn't possible, call `context:Fail` with the reason. It stops your function right there:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AddCommand({
	Name = "openshop",
	Category = "Economy",
	Description = "Opens or closes the shop.",
	Cooldown = 5,
	Args = { { Name = "open", Type = "boolean", Default = "on" } },
	Run = function(context, isOpen)
		if not workspace:FindFirstChild("Shop") then
			context:Fail("There is no shop on this map.")
		end
		if workspace.Shop:GetAttribute("IsOpen") == isOpen then
			context:Nothing("Nothing has changed.")
		end
		workspace.Shop:SetAttribute("IsOpen", isOpen)
		return if isOpen then "The shop is open." else "The shop is closed."
	end,
})
```

| In `context` | |
| --- | --- |
| `context.Executor` | The player who runs it |
| `context.FromChat` | Whether it was typed in chat, where nothing asks first |
| `context:Fail(reason)` | Stops, and shows the reason |
| `context:Nothing(reason)` | The same when there was nothing to do. A [custom command](Automation.md) with it goes on |
| `context:Reply(text, kind)` | Shows one more message. The kind can be `"success"`, `"error"`, `"info"` or `"warning"` |

If your function has an error, the person only sees that something went wrong, and the error is in the server's output.

## Text that others read

Text that somebody typed has to go through Roblox's filter before others see it. `SubmitText` does that, and allows one a minute for each person:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AddCommand({
	Name = "motto",
	Category = "Rounds",
	Description = "Writes a motto on the board.",
	WritesText = true,
	Args = { { Name = "text", Type = "text", MaxLength = 60 } },
	Run = function(context, text)
		local shown, problem = Keystone.SubmitText(context.Executor, text)
		if not shown then
			context:Fail(problem)
		end
		workspace.Board.SurfaceGui.TextLabel.Text = shown
		return "The board has a new motto."
	end,
})
```

## Changing it later

`Config.Commands` works for your commands as well: turn one off, or change its permission or its cooldown.

```lua
Config.Commands = {
	coins = { Cooldown = 10 },
}
```

If somebody made a custom command in the game with the same name, yours wins, and theirs is off until they rename it.

## Try it before you publish

1. In Studio everybody has the highest role. Set `Config.StudioIsOwner = false` while you test who may do what.
2. Try it on somebody with a higher role, with nobody, and with a number that is too large.
3. Look at the server's output for errors.

All functions are in the [scripting API](Scripting-API.md).

## See also

[All pages](Home.md#all-pages) · [Scripting API](Scripting-API.md) · [Automation](Automation.md) · [Roles and permissions](Roles-and-Permissions.md)
