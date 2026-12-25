![Guarding your remotes](images/header-guarding-your-remotes.svg)

A cheater can fire any remote in your game with anything they like, and this page shows how to check each call with a few lines before your script acts on it.

This is the part that helps most against cheating, and only you can do it. `Keystone.Guard` works whether or not the anti-cheat is on.

## Find what is open

Type this in the game, as an admin or owner:

```text
;doctor
```

It lists the remotes, prompts and click detectors in Workspace, ReplicatedStorage and StarterPack that have no guard yet, up to eight names of each kind. The Remote Spy in [Dex](Dex.md) shows what players' devices really send to them.

## A shop

Put this into a Script on the server. It takes the place of `OnServerEvent:Connect`:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

local PRICES = { Sword = 100, Shield = 60 }

Keystone.Guard.Remote(ReplicatedStorage.Buy, {
	Args = {
		{ Type = "string", OneOf = { "Sword", "Shield" } },
		{ Type = "integer", Min = 1, Max = 99 },
	},
	Rate = 5, -- calls per second and player
	Near = workspace.Shop,
	Alive = true,
}, function(player, item, amount)
	local coins = player.leaderstats.Coins
	local cost = PRICES[item] * amount
	if coins.Value >= cost then
		coins.Value -= cost
		print(player.Name, "bought", amount, item)
	end
end)
```

Your function only runs when all of the rules are met. Prices and money are still yours to check, here on the server. **Never let the player's device send the price.**

> [!WARNING]
> Don't connect to the same remote in another way as well. That second connection would get every call, without a check.

### The rules

| Rule | What it does |
| --- | --- |
| `Args` | What each argument has to be, in order. Needed, and `{}` when there are none. More arguments than that are refused |
| `Rate` | Calls per second for one player. Without it there is no limit |
| `Burst` | How many of them may come at once. Twice the `Rate` if you leave it out |
| `Near` | A part, model or prompt that the player has to be near to, or the number of an argument that is one |
| `Alive` | `true` if the player has to be alive |
| `Check` | A function of yours with the last word. It gets the player and the arguments, and returns whether it is fine |

`Near` goes by the distance of the prompt or click detector in it, or 20 studs if it has none, and a little more for bad connections.

### The arguments

Write the name of a type: `"string"`, `"number"`, `"integer"`, `"boolean"`, `"Vector3"`, `"CFrame"` or `"Instance"`. Or a table with `Type` and more conditions:

| Condition | For | Meaning |
| --- | --- | --- |
| `Min`, `Max` | numbers | The smallest and the largest that is allowed |
| `MaxLength` | text | The longest text, in bytes. A letter such as é takes two |
| `IsA` | instances | The class it has to be, such as `"Player"` |
| `Under` | instances | What it has to be inside of |
| `OneOf` | all | A list of the values that are allowed |
| `Optional` | all | `true` if it can be left out |

Numbers that aren't one (`NaN`) and infinity are always refused. If you make a mistake in the rules, you get an error when the script starts.

### A door that the player names

When the player's device sends the thing itself, give its number to `Near`. Also say where it has to be, or a cheater sends something else that they are standing next to:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.OpenDoor, {
	Args = { { Type = "Instance", IsA = "BasePart", Under = workspace.Doors } },
	Rate = 2,
	Near = 1, -- the first argument
	Check = function(_player, door)
		return not door:GetAttribute("Locked")
	end,
}, function(_player, door)
	door.CanCollide = false
	door.Transparency = 0.5
end)
```

### A remote that answers

`Guard.Remote` also works for a RemoteFunction, and sets its `OnServerInvoke`. What you return goes back to the player's device. A call that is refused returns nothing:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

local PRICES = { Sword = 100, Shield = 60 }

Keystone.Guard.Remote(ReplicatedStorage.GetPrice, {
	Args = { { Type = "string", MaxLength = 30 } },
	Rate = 10,
}, function(_player, item)
	return PRICES[item]
end)
```

## A sword

Ask `Guard.Hit` before you take health. It knows where both players were a moment ago, so it doesn't punish a slow connection:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.SwordHit, {
	Args = { { Type = "Instance", IsA = "Player" } },
	Rate = 10,
	Alive = true,
}, function(attacker, victim)
	local isHit = Keystone.Guard.Hit(attacker, victim, { Range = 10, Cooldown = 0.5, NeedsSight = true })
	if isHit then
		victim.Character.Humanoid:TakeDamage(20)
	end
end)
```

- `Range` is in studs, between the middles of both.
- `Cooldown` is the seconds between two hits of the same victim by the same attacker, on average. Two may come closer together, because connections do that. If your damage relies on it, keep a timer of your own too.
- `NeedsSight = true` means that a wall in between stops the hit.

Ask only once for each hit, since a hit that is allowed starts the cooldown. To see whether they really hold your sword, use `Keystone.Guard.Own(attacker, sword)`.

## A chest with a prompt

`Guard.Prompt` checks the distance, how long the prompt was held, and the line of sight if the prompt requires one. `Guard.Once` is true the first time in so many seconds:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Prompt(workspace.Chest.ProximityPrompt, function(player)
	-- Once an hour for each player.
	if Keystone.Guard.Once(player, "chest", 60 * 60) then
		player.leaderstats.Coins.Value += 50
	end
end)
```

`Guard.Once` remembers people who leave and come back to the same server. It doesn't know about other servers. For a daily reward, save the time in a data store as well.

`Guard.Click(detector, handler)` checks the distance for a ClickDetector. It doesn't look for walls in between.

## Coins to touch

`Guard.Touch` only counts players who really were there. It runs once for each arm and leg, so put `Guard.Once` in it:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Touch(workspace.Coin, function(player)
	if Keystone.Guard.Once(player, "coin", 10) then
		player.leaderstats.Coins.Value += 1
	end
end)
```

## Lava

A cheater can keep their device from saying that it touched something. `Guard.Hazard` looks for itself. The number is damage per second:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Hazard(workspace.Lava, 40)
```

A force field protects from it. While the part's `CanTouch` is off, it does nothing.

## What happens to a call that is refused

Your function isn't run, and the player isn't told. Calls that no honest device sends, such as a text where a number has to be, also give points in the [anti-cheat](Anti-Cheat.md). If they come from several players, Keystone takes it for a mistake in one of your scripts instead, and `;doctor` says so.

People who may use Dex get no points for this, so you can try out your remotes with it. Their calls are refused like everyone else's.

## Good to know

- Close a shop's window when the player walks away. With `Near`, buying from a window that is still open is refused.
- `Guard` doesn't know what is fair in your game. Whether somebody has the money, the level or the key is up to your function.
- Text that others will read needs Roblox's filter. Use [SubmitText](Scripting-API.md#submittext).

Each function with its arguments is in the [scripting API](Scripting-API.md#guard).

## See also

[All pages](Home.md#all-pages) · [Scripting API](Scripting-API.md) · [Anti-cheat](Anti-Cheat.md) · [Dex](Dex.md)
