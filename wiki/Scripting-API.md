![Scripting API](images/header-scripting-api.svg)

This page has every function that your own server scripts can call, with an example of each that you can copy.

- [Start here](#start-here)
- [Commands](#commands): [AddCommand](#addcommand), [AddArgumentType](#addargumenttype), [Run](#run)
- [Players](#players): [GetRole](#getrole), [HasPermission](#haspermission), [HasEffect](#haseffect), [EffectChanged](#effectchanged), [OnCopy](#oncopy), [Teleport](#teleport), [SubmitText](#submittext)
- [Guard](#guard): [Remote](#guardremote), [Hit](#guardhit), [Prompt](#guardprompt), [Click](#guardclick), [Touch](#guardtouch), [Hazard](#guardhazard), [Once](#guardonce), [Own](#guardown), [and two more](#guardisguarded-and-guardgetfindings)
- [The anti-cheat](#the-anti-cheat): [Teleport](#anticheatteleport), [Expect](#anticheatexpect), [Pause](#anticheatpause), [SetNormal](#anticheatsetnormal), [Report](#anticheatreport), [GetScore](#anticheatgetscore), [Detected](#anticheatdetected), [SetDecider](#anticheatsetdecider)
- [Dex's Remote Spy](#dexs-remote-spy): [WrapInvoke](#wrapinvoke), [LogRemote](#logremote)

## Start here

Put a Script into ServerScriptService and start it with this line. Every example on this page needs it:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)
```

- **Only server scripts can use it.** Players' devices never get this module.
- It is a dot, not a colon: `Keystone.GetRole(player)`.
- "Waits" below means that the function can take a moment, as `task.wait` does.
- Mistakes in what you pass mostly raise an error, so that you see them while you test.

## Commands

### AddCommand

`Keystone.AddCommand(definition)`

Adds a command that is completed, checked and logged like Keystone's own. It returns nothing, and raises an error when the name is taken or something in the definition is wrong.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AddCommand({
	Name = "hello",
	Category = "Greetings", -- the permission is "greetings.hello"
	Description = "Says hello to players.",
	Args = { { Name = "players", Type = "players" } },
	Run = function(context, players)
		return `{context.Executor.DisplayName} says hello to {#players} players.`
	end,
})
```

[Adding commands](Adding-Commands.md) explains all fields and types, step by step.

### AddArgumentType

`Keystone.AddArgumentType(name, argType)`

Adds a type that the arguments of your commands can have. Add it before the command that uses it. The name must be new.

- `argType.Parse(executor, text, spec)` gets the player, the word that they typed and the argument from your definition. It returns `true` and the value, or `false` and a sentence for the player. A third result, after a value, is a note that is added to the answer. It may wait.
- `argType.List(player)` can be left out. It returns the texts that the command bar suggests. It is asked when a player's command list is sent, such as when they join, and not each time they type.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local MAPS = { "Castle", "Harbor", "Moon" }

Keystone.AddArgumentType("map", {
	Parse = function(_executor, text)
		for _, name in MAPS do
			if string.lower(name) == string.lower(text) then
				return true, name
			end
		end
		return false, `There is no map called "{text}".`
	end,
	List = function()
		return MAPS
	end,
})

Keystone.AddCommand({
	Name = "nextmap",
	Category = "Rounds",
	Description = "Chooses the next map.",
	Args = { { Name = "map", Type = "map" } },
	Run = function(_context, map)
		workspace:SetAttribute("NextMap", map)
		return `The next map is {map}.`
	end,
})
```

### Run

`Keystone.Run(player, input)` returns a list of results. Waits.

Runs a line as if that player had typed it, with their permissions, and logs it under their name. The prefix can be left out, and `&&` joins commands. Each result has `Ok`, and `Command` and `Message` if there are any. It stops at the first command that fails.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function healEveryone(staff: Player)
	for _, result in Keystone.Run(staff, "heal all && announce Everyone is healed!") do
		if not result.Ok then
			warn(result.Message)
		end
	end
end
```

> [!WARNING]
> Nothing asks first. A command that is confirmed in the command bar, such as `ban`, runs at once here. So don't pass on text that a player's device sent.

## Players

### GetRole

`Keystone.GetRole(player)` returns the ID and the level of the player's role. Waits if they just joined.

```lua
local Players = game:GetService("Players")
local Keystone = require(game.ServerScriptService.Keystone.API)

Players.PlayerAdded:Connect(function(player)
	local id, level = Keystone.GetRole(player)
	if level >= 100 then
		print(player.Name, "is staff with the role", id)
	end
end)
```

In Studio everybody has the highest role, unless you set `Config.StudioIsOwner = false`.

### HasPermission

`Keystone.HasPermission(player, permission)` returns `true` or `false`. Waits if they just joined.

The permission can be one of Keystone's, such as `"moderation.kick"`, or one that you make up and give to a role in `Config`. Capital letters make no difference here, but write them small in `Config`.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Prompt(workspace.StaffDoor.ProximityPrompt, function(player)
	if Keystone.HasPermission(player, "doors.staff") then
		workspace.StaffDoor.CanCollide = false
		task.wait(3)
		workspace.StaffDoor.CanCollide = true
	end
end)
```

### HasEffect

`Keystone.HasEffect(player, name)` returns whether Keystone has given a player an effect now, such as `"Fly"`, `"Noclip"`, `"God"` or `"Freeze"`.

It is known on the server, so a player's device can't fake it. Use it to keep another anti-cheat from acting on your staff. Keystone's own knows already.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function mayBeInTheAir(player: Player): boolean
	return Keystone.HasEffect(player, "Fly") or Keystone.HasEffect(player, "Float")
end
```

### EffectChanged

`Keystone.EffectChanged:Connect(handler)`

Calls your function when a player gets an effect and when it ends, with the player, the name of the effect and whether they have it now. An effect that starts again while it is on ends first, so you hear of both. It isn't told of effects that are meant to be secret, such as watching somebody.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local connection = Keystone.EffectChanged:Connect(function(player, name, isOn)
	if name == "Fly" then
		player:SetAttribute("CanRace", not isOn)
	end
end)

-- When you no longer need it:
-- connection:Disconnect()
```

`EffectChanged` and `AntiCheat.Detected` have `Connect` and nothing else. There is no `Once` or `Wait`.

### OnCopy

`Keystone.OnCopy(handler)`

Calls your function for each body that `;clone`, `;bot` and other commands make to look like somebody, with the player it looks like and the body. That happens before the body is in the world, so nobody sees it without your changes.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.OnCopy(function(player, body)
	body:AddTag("Copy")
	if player and player:GetAttribute("Team") == "Red" then
		body.Head.Color = Color3.fromRGB(200, 60, 60)
	end
end)
```

- `player` is `nil` for a body that looks like nobody.
- **An R6 body** is copied as it stands, with everything your game has dressed it in, but without its tags and attributes. **An R15 body** is made from the player's `HumanoidDescription`, so put on it again what your game adds.
- **The giant of `;boss`** comes through here only in an R6 game, before it grows, and only if it looks like somebody who is in the server.
- Don't wait in there, and leave the Humanoid and the HumanoidRootPart in the body. Without them it is thrown away.
- Scripts in it are removed, and nothing of it collides, whatever you add.

### Teleport

`Keystone.Teleport(player, destination)` returns `false` when the player has no living character, otherwise `true`.

Moves a character to a CFrame. It takes them out of their seat, cancels their momentum, and lets the anti-cheat and flight know. Use it instead of `character:PivotTo`.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Touch(workspace.PortalIn, function(player)
	if Keystone.Guard.Once(player, "portal", 2) then
		Keystone.Teleport(player, workspace.PortalOut.CFrame + Vector3.new(0, 5, 0))
	end
end)
```

### SubmitText

`Keystone.SubmitText(player, text)` returns the text to show, or `nil` and a sentence for whoever wrote it. Waits.

Text that players write for others has to go through Roblox's filter. When Roblox finds that players chat through signs and the like, it may also limit such text in the whole game to one a minute per player. So this filters the text and allows one a minute, shared with Keystone's own commands. Muted players get `nil`. Show only what it returns, never what was typed.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.WriteSign, {
	Args = { { Type = "string", MaxLength = 80 } },
	Rate = 1,
	Near = workspace.Sign,
}, function(player, text)
	local shown, problem = Keystone.SubmitText(player, text)
	if shown then
		workspace.Sign.SurfaceGui.TextLabel.Text = shown
	else
		print(player.Name, "couldn't write:", problem)
	end
end)
```

Check everything else first, such as whether they may use the sign, so that a mistake doesn't cost them the minute.

## Guard

`Keystone.Guard` checks what players' devices ask for before your scripts act on it. It works also when the anti-cheat is turned off. [Guarding your remotes](Guarding-Your-Remotes.md) explains it with a shop, a sword and a chest.

### Guard.Remote

`Keystone.Guard.Remote(remote, rules, handler)`

Connects `handler(player, ...)` to a RemoteEvent, UnreliableRemoteEvent or RemoteFunction. It only runs for calls that follow the [rules](Guarding-Your-Remotes.md#the-rules): `Args`, `Rate`, `Burst`, `Near`, `Alive` and `Check`. For a RemoteFunction, what the handler returns goes to the device, and a refused call returns nothing.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.SetColor, {
	Args = { { Type = "string", OneOf = { "Red", "Blue" } } },
	Rate = 2,
}, function(player, color)
	player:SetAttribute("Color", color)
end)
```

### Guard.Hit

`Keystone.Guard.Hit(attacker, victim, rules)` returns `true`, or `false` and the reason.

Both are players. The rules are `Range` in studs, and if you like `Cooldown` in seconds, which holds on average, and `NeedsSight`. Ask once for each hit, because one that is allowed starts the cooldown.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function punch(attacker: Player, victim: Player)
	local isHit, reason = Keystone.Guard.Hit(attacker, victim, { Range = 6, Cooldown = 1 })
	if isHit then
		victim.Character.Humanoid:TakeDamage(10)
	else
		print("No hit:", reason)
	end
end
```

### Guard.Prompt

`Keystone.Guard.Prompt(prompt, handler)`

Runs `handler(player)` when a living player triggers a ProximityPrompt that they are near to and held long enough. If the prompt requires a line of sight, that is checked as well.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Prompt(workspace.Lamp.ProximityPrompt, function(_player)
	workspace.Lamp.PointLight.Enabled = not workspace.Lamp.PointLight.Enabled
end)
```

### Guard.Click

`Keystone.Guard.Click(detector, handler)`

Runs `handler(player)` when a player clicks a ClickDetector within its distance. It doesn't look for walls in between.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Click(workspace.Button.ClickDetector, function(player)
	print(player.Name, "pressed the button")
end)
```

### Guard.Touch

`Keystone.Guard.Touch(part, handler)`

Runs `handler(player)` when a player touches a part and really was there. That happens once for each limb, so combine it with `Guard.Once`.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Touch(workspace.Checkpoint, function(player)
	if Keystone.Guard.Once(player, "checkpoint 1", 5) then
		player:SetAttribute("Checkpoint", 1)
	end
end)
```

### Guard.Hazard

`Keystone.Guard.Hazard(part, damage)`

Hurts whoever is in a part or stands on it, in damage per second, whatever their device says. A force field protects. While the part's `CanTouch` is off, it is harmless.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Hazard(workspace.Lava, 40)
```

### Guard.Once

`Keystone.Guard.Once(player, key, seconds)` returns `true` the first time in so many seconds, for this player and this key, and `false` until they are over.

Leaving and joining the same server again doesn't start it over. Other servers don't know about it.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function giveBonus(player: Player)
	if Keystone.Guard.Once(player, "bonus", 600) then
		player:SetAttribute("Bonus", (player:GetAttribute("Bonus") or 0) + 1)
	end
end
```

### Guard.Own

`Keystone.Guard.Own(player, instance)` returns whether something is in the player's backpack or character. Good for tools that a player's device names.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.DropTool, {
	Args = { { Type = "Instance", IsA = "Tool" } },
	Rate = 5,
}, function(player, tool)
	if Keystone.Guard.Own(player, tool) then
		tool:Destroy()
	end
end)
```

### Guard.IsGuarded and Guard.GetFindings

`Keystone.Guard.IsGuarded(instance)` returns whether you handed something to Guard. `Keystone.Guard.GetFindings()` returns what `;doctor` says about it: a list of tables with `Kind`, which is `"problem"` or `"note"`, and `Text`. Few games need them.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

task.wait(5) -- until your other scripts have set up their guards
for _, remote in ReplicatedStorage:GetChildren() do
	if remote:IsA("RemoteEvent") and not Keystone.Guard.IsGuarded(remote) then
		warn(remote.Name, "has no guard")
	end
end
for _, finding in Keystone.Guard.GetFindings() do
	print(finding.Kind, finding.Text)
end
```

## The anti-cheat

`Keystone.AntiCheat` tells the anti-cheat what is normal in your game, and tells you what it found. The page [Anti-cheat](Anti-Cheat.md) says how that works.

> [!WARNING]
> Never call `Expect` or `Pause` because a player's device asked for it. A cheat would ask first. Let your server decide whether the dash is allowed, for example with a cooldown, and then call them.

### AntiCheat.Teleport

`Keystone.AntiCheat.Teleport(player, destination)` is the same as [`Keystone.Teleport`](#teleport).

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function moveToArena(player: Player)
	Keystone.AntiCheat.Teleport(player, workspace.Arena.CFrame + Vector3.new(0, 5, 0))
end
```

### AntiCheat.Expect

`Keystone.AntiCheat.Expect(player, seconds, limits)`

Lets a player move beyond the usual for some seconds, 30 at most. Call it right before a dash, a launch or a grappling hook. Give at least one limit. What you leave out stays as strict as before:

| Limit | Meaning |
| --- | --- |
| `Speed` | Up to so many studs per second |
| `Rise` | Up to so many studs up |
| `FreeAir` | `true` to stay in the air |
| `Walls` | `true` to go through them |
| `Any` | `true` for all of it |

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.Dash, { Args = {}, Rate = 2, Alive = true }, function(player)
	-- The server decides: one dash every 3 seconds.
	if Keystone.Guard.Once(player, "dash", 3) then
		Keystone.AntiCheat.Expect(player, 1, { Speed = 80, FreeAir = true })
		local root = player.Character.HumanoidRootPart
		root:ApplyImpulse(root.CFrame.LookVector * 60 * root.AssemblyMass)
	end
end)
```

### AntiCheat.Pause

`Keystone.AntiCheat.Pause(player, seconds, reason)`

Turns the movement checks off for a player for some seconds, 60 at most, for a scene or a ride. Staff see the reason in `;why`, so it can't be empty.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function startRide(player: Player)
	Keystone.AntiCheat.Pause(player, 45, "Roller coaster")
end
```

### AntiCheat.SetNormal

`Keystone.AntiCheat.SetNormal(normal)`

Tells what is normal here for everyone: `Speed` in studs per second and `JumpHeight` in studs. You only need it when a LocalScript changes how fast or high players move, since the anti-cheat can read what the server sets. Each call replaces the one before, also what you leave out.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AntiCheat.SetNormal({ Speed = 24, JumpHeight = 12 })
```

It holds for cheaters too, so don't set it higher than needed.

### AntiCheat.Report

`Keystone.AntiCheat.Report(player, name, points, numbers)` returns whether it counted.

Adds something that your own scripts found to a player's score. `name` is a short text for staff. `points` can be up to 30 for one report, and count for less when the same comes again soon. `numbers` is a list of up to 5 numbers that staff see next to it, and can be left out.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function checkSale(player: Player, had: number, sold: number)
	if sold > had then
		Keystone.AntiCheat.Report(player, "sold more than they had", 15, { sold, had })
	end
end
```

It doesn't count for people who are exempt, or while the check `Report` is off or on watch.

### AntiCheat.GetScore

`Keystone.AntiCheat.GetScore(player)` returns all points of a player now, and a table with the points by kind of sign, such as `Movement`, `Hits` or `Traffic`.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

local function mayEnterTournament(player: Player): boolean
	local total, kinds = Keystone.AntiCheat.GetScore(player)
	print(player.Name, "has", total, "points,", kinds.Movement or 0, "of them for movement")
	return total < 30
end
```

### AntiCheat.Detected

`Keystone.AntiCheat.Detected:Connect(handler)`

Calls your function when a check finds something that counts, with the player, the name of the check, such as `"Speed"`, and the points it gave. You don't hear of checks that are only watching.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AntiCheat.Detected:Connect(function(player, check, points)
	print(player.Name, check, points)
end)
```

One finding is no proof. Don't punish anybody for a single one.

### AntiCheat.SetDecider

`Keystone.AntiCheat.SetDecider(decider)`

Asks your function before the anti-cheat removes anybody: `decider(player, action, why)`. The action is `"kick"` or `"ban"`, and `why` says what they did. Return `false` to stop it for a minute. With anything else, an error, or no answer within a second, Keystone goes ahead. There is one decider, and `nil` takes it away.

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AntiCheat.SetDecider(function(player, action, why)
	print(`The anti-cheat wants to {action} {player.Name}: {why}`)
	-- Not in the middle of a tournament.
	return not player:GetAttribute("InTournament")
end)
```

## Dex's Remote Spy

The Remote Spy in [Dex](Dex.md) sees by itself which events players' devices send. It can't see calls of a RemoteFunction, or events that your server sends to one other player. These two show it those. They cost almost nothing while nobody watches.

### WrapInvoke

`Keystone.WrapInvoke(remote, handler)`

Sets the `OnServerInvoke` of a RemoteFunction to `handler(player, ...)`, and shows the spy its calls, what they returned and the errors they raised.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.WrapInvoke(ReplicatedStorage.GetTime, function(_player)
	return workspace:GetServerTimeNow()
end)
```

It checks nothing. Don't use it together with `Guard.Remote` for one remote, because both set `OnServerInvoke` and only the last one counts. Use `LogRemote` in the handler of the guard instead.

### LogRemote

`Keystone.LogRemote(remote, direction, method, player, arguments, returned)`

Shows the spy one call that it can't see by itself.

- `direction` is `"ToServer"` or `"ToClient"`.
- `method` is what was called, such as `"FireClient"` or `"InvokeServer"`.
- `player` is who sent or got it. It can be `nil`.
- `arguments`, and `returned` for what an invoke returned, come from `table.pack`. Both can be left out.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

local function showHint(player: Player, text: string)
	ReplicatedStorage.Hint:FireClient(player, text)
	Keystone.LogRemote(ReplicatedStorage.Hint, "ToClient", "FireClient", player, table.pack(text))
end

Keystone.Guard.Remote(ReplicatedStorage.GetLevel, { Args = {}, Rate = 5 }, function(player)
	local level = player:GetAttribute("Level") or 1
	Keystone.LogRemote(
		ReplicatedStorage.GetLevel,
		"ToServer",
		"InvokeServer",
		player,
		table.pack(),
		table.pack(level)
	)
	return level
end)
```

Events that the server sends to everybody don't need it, since the device of whoever watches gets them anyway.

## See also

[All pages](Home.md#all-pages) · [Adding commands](Adding-Commands.md) · [Guarding your remotes](Guarding-Your-Remotes.md) · [Anti-cheat](Anti-Cheat.md)
