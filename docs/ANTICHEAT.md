# The anti-cheat

Keystone watches how players move and what they send, all of it on the server. It is on without any setup, and at first
it only watches. This page explains what it does, what you should do for your own scripts, and what to do when it is
wrong.

**It has not run in Roblox yet.** Everything here was tried in a simulated Roblox without physics. Go through the
[live tests](#live-tests) in a private place before you rely on it.

## What it can and can't do

It can:

- find flying, hovering, speed from about a quarter above the normal one, teleporting from floor to floor, going through
  walls and throwing other players around, and put those players back
- refuse requests, hits, prompts and touches that break rules you give it, whether or not anyone is cheating
- notice people who call every remote they can find

It can't find:

- seeing through walls, help with aiming, macros and auto-clickers. They happen on the player's own screen
- speed below about 1.2 times the normal one, jumps below about 1.4 times, a single hop of a few dozen studs after
  standing still, or walls thinner than a stud
- anything about your own remotes, items and money, unless you use [Guard](#your-own-remotes-hits-and-prompts)
- immortality, when your game works out damage on the player's device
- cheaters in a small game before the checks have learned what is normal there

No anti-cheat stops everyone. This one would rather miss somebody than punish the wrong person.

## The first days

A game may have a sprint button, launch pads or odd doors, and to a server they look like cheating. So most checks start
by **watching**. They note what they see, but nobody gets points, is put back or kicked.

A check starts to act once 50 players whose account is at least 30 days old have played actively for 20 minutes each, 10
hours together, and hardly ever set it off. The Checks tab of the panel's Anti-cheat page and `;acstatus` show how far each
one is, for example "12 of 50 players". After you publish a new version, the checks watch again for an hour of play.

What it learns is saved for the place, without names or user IDs. To count nobody twice, it keeps one of 4096 marks for
each player who taught it something. Thousands of accounts share every mark, so nobody can be found by it.

If your game is small, or you know that nothing unusual moves players in it, you can start a check yourself:

```text
;acmode speed on
```

These act from the first minute, because an honest player can't set them off: impossible positions, wrong kinds of values
sent to a remote with a Guard, calls to Keystone's own remotes that nothing in your game makes, and floods of them.

### "Is this a feature?"

When many long-standing players run at the same higher speed, up to 1.6 times the usual one, Keystone takes it for a
sprint. Everything else that trusted players do again and again, and speed that only a few have, it can't judge. Then it
asks everyone with the permission `anticheat.configure`:

> 3 trusted players moved at about 24 studs/s; allowed is 18. Feature of your game, or cheating?

Answer with `;acanswer speed feature` or `;acanswer speed cheat`, or on the panel's Anti-cheat page. Until you do, it
counts against nobody.

## What happens to a cheater

Each finding gives points, which fade within minutes. The points of one kind of sign have a limit, so doing the same thing
for an hour doesn't add up for ever.

1. **Put back.** After two findings within 30 seconds a player is moved to where they last stood on the ground. If it goes
   on, and it is a clear case, they are held in place for 3 seconds, then 5, then 10. Each of the two happens five times in
   5 minutes at most. When somebody goes on after that, staff are told, because then only a kick stops them.
   While they are held, or frozen with `;freeze`, the server checks the anchor and the place every frame and sends both
   again ten times a second, so taking off the anchor on their own device gets them nowhere. This also undoes your own
   scripts that move them meanwhile, unless they use `Keystone.AntiCheat.Teleport`.
2. **Staff are told** at 30 points from at least three findings: everyone with `anticheat.alerts` who hasn't turned it off
   with `;acalerts off`. The message stays until they press **Watch** or **Details** or send it away. It is also in the log
   named `anticheat`.
3. **Kick by score, code K-10.** This needs 80 points from two different kinds of signs, such as movement and hits, and
   checks that you have set to `"kick"`. With the settings that Keystone comes with this never happens.
4. **Kick for a decoy, code K-11.** Keystone has two remotes that nothing uses. Whoever calls one is calling everything they
   find, and is kicked 20 to 60 seconds later. Not in Studio, not people who may use Dex, and not when three players did,
   since then it is one of your scripts. Whoever leaves before the kick gets it when they come back within an hour.
5. **A ban** only if you set `Config.AntiCheat.Ban`: 7 days for a second K-10 within 30 days.

After a kick only its code and date are saved with the player's data, for 30 days. `;eraseuser` removes them as well.

Staff are checked like everyone else. What Keystone's own commands do to people is allowed while it lasts, so `;fly`,
`;bring` or `;launch` don't count against anyone.

## Your own remotes, hits and prompts

This is the part that helps most, and only you can do it. A cheat can fire any remote with anything. `Guard` checks the
call before your code sees it, and works even when the anti-cheat is turned off. `;doctor` lists the remotes, prompts and
click detectors that have none. The Remote Spy in `;dex` shows what players' devices really send to them.

**A shop.** Say what each argument has to be. Numbers that aren't one (`NaN`) and infinity are always refused, and so are
extra arguments:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.Buy, {
	Args = {
		{ Type = "string", MaxLength = 30 },
		{ Type = "integer", Min = 1, Max = 99 },
	},
	Rate = 5, -- calls per second and player
	Near = workspace.Shop,
	Alive = true,
}, function(player, item, amount)
	-- Prices and money are still yours to check, here on the server.
	print(player.Name, "buys", amount, item)
end)
```

It takes the place of `OnServerEvent:Connect` or `OnServerInvoke =`. Don't use both for one remote, nor this and
`Keystone.WrapInvoke`.

- An argument can be `"string"`, `"number"`, `"integer"`, `"boolean"`, `"Vector3"`, `"CFrame"`, `"Instance"`, or a table
  with `Type` and any of `Min`, `Max`, `MaxLength`, `IsA`, `Under`, `OneOf` and `Optional`.
- Without `Rate` there is no limit to how often it can be called.
- Close a shop's window when its player walks away. With `Near`, buying from a window that is still open is refused, and the
  distance is noted.
- `Near` can also be the number of an argument that is an instance. Give that argument an `Under` or `IsA` too, or a cheat
  sends something else that it is standing next to.
- `Check = function(player, ...) return ... end` has the last word.

**A sword.** Ask `Guard.Hit` before you take health. It knows where both were a moment ago, so a slow connection isn't
punished:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Remote(ReplicatedStorage.SwordHit, {
	Args = { { Type = "Instance", IsA = "Player" } },
	Rate = 10,
	Alive = true,
}, function(attacker, victim)
	if Keystone.Guard.Hit(attacker, victim, { Range = 10, Cooldown = 0.5, NeedsSight = true }) then
		victim.Character.Humanoid:TakeDamage(20)
	end
end)
```

**A prompt.** This checks the distance, how long it was held, and the line of sight if the prompt requires one.
`Guard.Click` does the same for a ClickDetector:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Prompt(workspace.Chest.ProximityPrompt, function(player)
	-- Once an hour for each player.
	if Keystone.Guard.Once(player, "chest", 60 * 60) then
		print(player.Name, "opens the chest")
	end
end)
```

**Lava.** A cheat can keep its device from saying that it touched something. `Guard.Hazard` looks for itself. The number is
damage per second:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.Guard.Hazard(workspace.Lava, 40)
```

There is also `Guard.Touch(part, handler)`, which only counts players who really were there. It runs once for each limb, so
combine it with `Guard.Once`. `Guard.Own(player, tool)` tells whether something is in a player's backpack or character.

## Your own teleports, dashes and sprint scripts

When a **server** script moves somebody, say so:

```lua
local Players = game:GetService("Players")
local Keystone = require(game.ServerScriptService.Keystone.API)

local function moveToArena(player: Player)
	-- Instead of character:PivotTo.
	Keystone.AntiCheat.Teleport(player, workspace.Arena.CFrame + Vector3.new(0, 5, 0))
end

local function dash(player: Player)
	-- Right before it starts: up to 80 studs per second, and in the air, for the next second.
	Keystone.AntiCheat.Expect(player, 1, { Speed = 80, FreeAir = true })
end

local function playIntro(player: Player)
	-- The movement checks are off for 20 seconds. Staff see the reason in ;why.
	Keystone.AntiCheat.Pause(player, 20, "Intro")
end

Players.PlayerAdded:Connect(function(player)
	player.CharacterAppearanceLoaded:Connect(function()
		playIntro(player)
		moveToArena(player)
		dash(player)
	end)
end)
```

`Expect` takes up to 30 seconds and any of `Speed` (studs per second), `Rise` (studs), `FreeAir` (staying in the air),
`Walls` (going through them) and `Any`. `Pause` takes up to 60 seconds.

**Never call `Expect` or `Pause` because a player's device asked for it.** A cheat would ask first. Let your server decide
whether the dash is allowed, for example with a cooldown, and then call them.

**Sprint scripts.** If the server sets `WalkSpeed`, there is nothing to do: the anti-cheat reads it there. If a LocalScript
sets it, the server never hears of it. Either change it on the server, or tell Keystone the fastest that is normal:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

Keystone.AntiCheat.SetNormal({ Speed = 24, JumpHeight = 12 })
```

That holds for everyone, so cheaters get as much.

**Code that staff run** on a player's device, with `;runclient` or in Dex, isn't allowed anything by itself. Use
`;allow <player>` before you move somebody with it. While someone has Dex open, their own movement isn't checked.

### More for scripts

| | |
| --- | --- |
| `AntiCheat.Report(player, name, points, numbers?)` | Adds something your own scripts found, up to 30 points. Staff see the name and the numbers. |
| `AntiCheat.GetScore(player)` | All points, and a table of them by kind of sign. |
| `AntiCheat.Detected` | Fires with the player, the check and the points when a check that may act here finds something. |
| `AntiCheat.SetDecider(function(player, action, why) ... end)` | Asked before a kick. Return `false` to stop it. |
| `EffectChanged` | Fires with the player, the name of an effect such as `"Fly"`, and whether they have it now. |

**Things that people ride.** Roblox lets the device of whoever is near move loose parts. A cheat can fly on its own raft
that way, so Keystone doubts what happens on one: it notes it, and puts nobody back for it. Call `SetNetworkOwner(nil)` on
platforms, rafts and carts without a VehicleSeat, or anchor and tween them, and they count as ground. `;doctor` lists the
large ones.

## The page in the panel

**Anti-cheat** in the panel shows at the top whether somebody needs a look. Pressing that opens them, and once more the next
one. The button beside it opens the overview: today's numbers, questions, checks that are paused, and the setup report.

A player's page starts with the score, a sentence about what it means, and the latest finding. The buttons to watch them
come first, those to remove them last. Everything found is below, with its numbers. **Clear score** sets the points to 0
and lets go of them. What was found stays, marked as cleared, and says who did it.

The same in the command bar: `;acstatus`, `;why` and `;doctor`.

## Reading ;why

`;why <player>` shows:

- **Score** and what it is made of, such as "Movement 24 of 60"
- **Staff are told** and **Kick by score**: what is still missing for each
- **Allowed now**: what a command or script lets them do at the moment
- the last findings with numbers, such as "31 studs/s where 18 is possible", how many points each gave and has left, and
  what was done. If it didn't count, it says why: the check is still learning, or the player was thrown by something

One finding means little. Look for several of different kinds, and at the numbers: 19 where 18 is possible is something
else than 90.

## When a player says it was a mistake

Players are never told which check it was. They only see one of these:

| Code | Meaning | What to answer |
| --- | --- | --- |
| K-10 | Kicked by score, from two kinds of signs | Look at `;why` in the same server within 30 minutes, or at the log |
| K-11 | Called a remote that nothing uses | Hardly possible by accident. Ask whether they run other software with the game |

Both can rejoin at once. A player who was put back twice sees "You were moved back.", and whoever is held in place sees
that they were stopped because of how they moved.

If it was a false alarm:

1. `;acclear <player>` sets their score to 0 and lets go of them. It asks first.
2. `;allow <player> 30` leaves their movement alone for 30 minutes.
3. If it happens to more people, `;acmode <check> watch` stops that check from doing anything here. `;acmode <check>
   default` undoes it.
4. Find out what moved them, and use `Expect`, `Teleport` or `SetNormal` in that script.
5. If it was nothing of yours, report it with the lines from `;why` and what the player was doing.

When a check goes off for three players and a fifth of the server within 10 minutes, Keystone takes that for a mistake of
its own. The check is paused there for 30 minutes and you are told. While most checks are paused, the page says so in
yellow: that nobody is found then doesn't mean that nobody cheats.

## Every check

`;acstatus` lists them with their mode, and `;acmode <check> <mode>` changes it in this place. In `Config.AntiCheat.Checks`
you set it for the whole experience, and the creator can do that in the game too. The modes are:

| Mode | In the settings | What a check does |
| --- | --- | --- |
| `off` | Off | Looks at nothing |
| `watch` | Only watch | Notes what it sees |
| `notice` | Tell staff | Gives points as well, and staff are told when there are enough |
| `correct` | Undo it | Undoes it as well, for example by putting somebody back |
| `kick` | Kick | Its points count for a kick as well |

A kick by points, and so a ban, takes signs of two kinds. Until checks of two kinds are set to `kick`, `KickAt` and `Ban` do
nothing, and the settings say so. `Decoy` and `KickForMovement` don't need that.

Staff read a name in plain words instead, such as "Too fast" for `Speed`. The first number in the panel is always what was
measured, and the second what is possible or, for `Reach` and `Rate`, allowed.

| Check | Finds | What honest players can do to set it off |
| --- | --- | --- |
| `Speed` | Moving faster than the WalkSpeed on the server allows | Sprint or dash scripts on their device, strong knockbacks, a vehicle without a seat |
| `Rise` | Going up further than a jump | Launch pads and trampolines made in LocalScripts, custom double jumps |
| `Hover` | Staying in the air | Gliders, jetpacks, custom climbing and a higher `HipHeight` that only their device knows of |
| `Step` | Being on a much higher floor at once | Your own teleports that aren't announced |
| `Teleport` | Being far away at once | Your own teleports. Only watches until live test 1 has passed |
| `Walls` | Going through something solid | Doors that only open on their device |
| `Fling` | Spinning fast and throwing two or more people | Physics accidents with fast spinning parts. Only watches until live test 11 has passed |
| `Invalid` | Positions that can't exist | Nothing known |
| `Drop`, `Blink` | Falling too fast, and jumping ahead after a pause | A bad connection, so they never count |
| `Reach` | Hits, prompts and remotes from too far away | A very bad connection, a `Range` that is too short |
| `Rate` | More calls than the `Rate` you set | Buttons that send on every frame |
| `Arguments` | Wrong kinds of values | A mistake in your LocalScript. Ignored once three players caused it |
| `Direction` | Calling a remote of Keystone that only the server uses | Nothing known |
| `Flood` | Hundreds of requests to Keystone | Nothing known |
| `ServerErrors` | Errors in a Guard's handler caused by odd values | A mistake in your handler |
| `Tools` | Holding two tools at once | Games that let players do that. It learns this |
| `Decoy` | Calling a remote that nothing uses | Scripts that call every remote. Ignored once three players did |
| `Report` | What your scripts reported | Up to your scripts |

`Config.AntiCheat.KickForMovement` lets movement alone lead to a kick, at 60 points. Leave it off in games where anything on
players' devices moves them.

## Server Authority

Roblox can let the server simulate characters itself (`Workspace.AuthorityMode`). Players then can't decide where they are,
which stops most of what the movement checks look for, so Keystone turns those off. Guard and the rest go on as before.
If your game works with it, it is the better protection.

## Live tests

These questions can only be answered in Roblox. Use an **unpublished or private place** with nothing in it that matters, and
two devices, one of them a phone. Give the second account no role. Until a test has passed, Keystone stays with the
cautious behaviour in the last column.

Take the scripts that you add for a test out again after it.

Get ready: publish the private place with Keystone in it, join with both, and type `;acstatus` and `;doctor` as the owner.
Then `;acmode speed on`, and the same for `rise`, `hover`, `step`, `walls`, `fling`, `tools`, `reach` and `rate`, so that
the checks act without learning first.

| # | Do this | It passed when | Until then |
| --- | --- | --- | --- |
| 1 | Walk, jump, fall, sit in a vehicle and die with the second account for 10 minutes. Then use `;bring`, `;goto`, `;respawn` and a script with `character:PivotTo` | `;why` shows no `Teleport` line for any of it | `Teleport` only watches |
| 2 | Add a LocalScript for the second account that sets its `WalkSpeed` to 60 after 20 seconds, and run around. Watch from the first device | The character is put back, stands normally on both screens, and its joints are whole | At most 5 times put back in 5 minutes |
| 3 | On the phone, switch to flight mode for 1, 3 and 8 seconds while running, several times. Repeat right after being put back | Nothing but `Blink` or `Drop` in `;why`, and the character isn't put back a second time | A finding after a pause counts half |
| 4 | Fill a server with as many devices or test clients as you can. Look at the script time in the MicroProfiler with `Config.AntiCheat.Enabled` on and off | It costs well under a millisecond per frame | Nothing depends on it, but turn it off if it doesn't fit |
| 5 | Stand, walk and jump on a conveyor, a part moved by TweenService, an elevator, and a raft with `SetNetworkOwner(nil)` | Nothing in `;why`. On a raft without that, lines with few points are normal | `;acmode speed watch` if your game has those |
| 6 | Play three real games of yours for an hour each with friends, with vehicles, launch pads and sprinting if they have them | Nobody who played honestly has over 10 points | Leave the checks to learn by themselves, and don't use `;acmode <check> on` |
| 7 | Use every command that moves people on the second account: `;fly`, `;noclip`, `;float`, `;infinitejump`, `;launch`, `;rocket`, `;bounce`, `;moongravity`, `;conga`, `;swap`, `;size`, `;speed`, `;trip`, `;slippery`, `;nuke`, `;tornado`, and end each one in the air or in motion | Nothing in `;why` that counts | `;allow <player>` before you use the one that failed |
| 8 | Use a prompt, a click detector and a sword with Guard at the edge of their range, on the phone and with a slow connection | Nothing is refused that should have worked | Give `Range` a few studs more |
| 9 | Add a LocalScript for the second account that calls `game.ReplicatedStorage.Keystone.Relay:FireServer()` after 30 seconds. It doesn't count in Studio | It is kicked after 20 to 60 seconds with K-11, and nobody else is | `;acmode decoy watch` |
| 10 | Add a LocalScript for the second account that sets `game.Players.LocalPlayer.GameplayPaused = true`, and print the same property on the server | It stays `false` on the server | Pauses excuse nobody for more than 30 seconds in 10 minutes |
| 11 | Take a character that spins very fast on the second account, for example with a LocalScript that sets `AssemblyAngularVelocity`, and touch two other players. Then have three people jump around and push each other for 10 minutes | `;why` shows "Throwing others" for the first and nothing for the others | `Fling` only watches |
| 12 | Swim in terrain water, stand on the edge of a wall, climb over a ledge, and push off from one | Nothing in `;why` | `;allow <player>`, or `;acmode hover watch` |

Test 1 decides what `Teleport` may do. Once it has passed, set it in `src/Server/AntiCheat/Checks.luau`, below
`Checks.LiveTested`:

```lua
Checks.LiveTested.Teleport = true
```

Test 11 does the same for `Fling`, with `Checks.LiveTested.Fling = true`.

Repeat 1, 2, 3 and 5 after 11 January 2027. From then on games can't opt out of Roblox's new way of sending movement.
