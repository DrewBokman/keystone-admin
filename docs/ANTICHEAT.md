# The anti-cheat

Keystone watches how players move and what they send, on the server. Four small scripts on each player's device show that
Keystone still runs there. It is on without any setup, and at first it only watches. This page explains what it does, what
you should do for your own scripts, and what to do when it is wrong.

**It has not been verified in Roblox yet.** Everything here was tried in a simulated Roblox without physics. Go through the
[live tests](#live-tests) in a private place before you rely on it.

## What it can and can't do

It can:

- find flying, hovering, speed from about a quarter above the normal one, teleporting from floor to floor, going through
  walls and throwing other players around, and put those players back
- refuse requests, hits, prompts and touches that break rules you give it, whether or not anyone is cheating
- notice people who call every remote they can find
- notice when its own scripts on a player's device are blocked or changed, and some signs of cheat software there

It can't find:

- seeing through walls, help with aiming, macros and auto-clickers. They happen on the player's own screen
- speed below about 1.2 times the normal one, jumps below about 1.4 times, a single hop of a few dozen studs after
  standing still, or walls thinner than a stud
- high jumps, as long as they come down like any fall. A launch pad and a sword fight look the same to the server. A few
  within two minutes count for nothing, more give few points, and nobody is put back for them before the 30th
- flying or going through walls in a seat that isn't anchored, even a loose chair. Whoever sits in one is only checked for
  speed, up to 500 studs per second until Keystone knows how fast vehicles go in your game. While another player's device
  moves the seat, there is no limit at all. See [things that people ride](#more-for-scripts)
- what somebody does in the first 5 seconds after a spawn. Afterwards only a distance that nobody can walk in that time is
  noted, as `Teleport`
- anything about your own remotes, items and money, unless you use [Guard](#your-own-remotes-hits-and-prompts)
- immortality, when your game works out damage on the player's device
- cheaters in a small game before the checks have learned what is normal there

Whoever controls a device can make it say anything, so good cheat software can fool everything that runs there. What
Keystone's scripts on devices find is a hint for staff. The server decides, and what the server sees itself counts.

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
asks everyone with the permission `anticheat.configure`. It only asks about checks that may do more than watch:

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
5. **Kick for silence, code K-12.** Somebody plays for 5 minutes, but nothing on their device has answered in that time,
   although it did before and everything was sent again twice. Until [live test 17](#live-tests) has passed this is only told
   to staff, and after it there are more conditions. See [below](#when-somebody-is-kicked-for-silence).
6. **A ban** only if you set `Config.AntiCheat.Ban`: 7 days for a second K-10 within 30 days.

After a kick only its code and date are saved with the player's data, for 30 days. `;eraseuser` removes them as well.

Staff are checked like everyone else. What Keystone's own commands do to people is allowed while it lasts, so `;fly`,
`;bring` or `;launch` don't count against anyone.

## Players' devices

Keystone sends every player four small scripts. Each has a channel and a key of its own and works without the others:

| Script | What it looks at |
| --- | --- |
| Link | Functions of Roblox that were replaced, and whether effects such as `;fly` run |
| Body | Where the character is, its speed, the size of others, and error messages in the console |
| Engine | Functions of Roblox, from a part of the device that is separate from the other scripts |
| Face | Whether messages arrive. It comes a minute after the others |

Every 12 to 28 seconds the server asks all of them. They answer one after the other, in an order that the server draws
each time, and each builds on the answer of the one before. So blocking one that worked shows, and answers can't be
changed, made up or used twice without the keys. All four have to be blocked or fooled at once, for as long as somebody plays.

**They leave PlayerGui.** Each script arrives in a container there. As soon as all of it is on the device, the script takes
itself out of the game's tree, and its two remotes go to ReplicatedStorage under names that say nothing, because Roblox's
remotes do nothing outside of the tree. That happens on the player's device only: on the server the container stays where
it is. So a LocalScript that empties PlayerGui doesn't stop them any more, and a look through PlayerGui doesn't show them.
When a script of the **server** empties PlayerGui, the remotes are destroyed for everyone, and new copies are sent at once.

This only hides them from a simple look. Tools that list what is outside of the tree still find them, and so do those that
look at every remote. What counts is that the server notices when one is stopped.

**If Roblox doesn't let one go on like that**, its next copy stays in PlayerGui, on that device and for that visit. It takes
a minute or two, happens once for each script, and counts for nothing: no points, no message, and it isn't silence. The time
until silence counts starts over once at most, so stopping one script after another doesn't put it off. A copy that is
removed from PlayerGui before it could leave is replaced once, for free too, and the new one may leave. After all this
the usual rules hold, so whoever stops a script on purpose gains no more than that. Once it has happened to three
players, and to no fewer than those for whom it works, that script stays in PlayerGui for everyone who joins the server
later. `;doctor` says where they are. To have them all stay, set `Hiding.IsOn = false` in
`src/Features/AntiCheat/Server/AntiCheat/Beat/Hiding.luau`.

**When one stops**, it is sent again. That happens by itself, for example when a script of your server clears PlayerGui, and
counts against nobody. When a script has worked on a device, and then two new copies in a row start and stop without a single
answer, that gives points. One that never worked there gives none: the device may not be able to run it. But when Link or
Body never worked, and another script on the same device does, the player's page says so. Staff are told once if at least
three others in the server have no such trouble. Engine alone isn't mentioned, since it needs more from a device.

**When all of them stop** while the player walks around for 5 minutes, that is silence, and staff are told. A phone in the
background, also on a floor that moves, somebody who only stands there or drives, somebody whom a script moves, and a
device on which nothing ever answered are never silent. If things are used from a device that hasn't answered for 10
minutes, or it moves a seat that Roblox lets it simulate, staff are told, and it costs no points.

**When a device only answers now and then**, less than 6 times out of 10 in 20 minutes, or always too late, staff are told
once. It gives no points, because a very bad connection does the same. Answers that come late are still looked at.

**When several players have the same trouble**, it is more likely the game: a script that keeps clearing PlayerGui, or phones
on which something doesn't run. Then nobody is named. Everyone who gets alerts is told how many there are, every half an
hour at most, and it is on the page of each. A device that only answers now and then is also only on its player's page when
nobody else in the server has one that answers well.

**When a script notices that it is being tampered with** in two different ways, it says so, throws its key away and stops.
Nothing else happens on the device. Staff see it, and 5 minutes later it is the same as silence, with the same text and
code. A new copy that says so as soon as it starts counts the same, so holding the message back doesn't help. Once
[live test 18](#live-tests) has passed, staff whose device says this can't use commands until they rejoin.

**In Studio** all of this runs, but nothing is held against anyone.

### When somebody is kicked for silence

A script of your own game can keep Keystone's scripts from running, and then it isn't the player's fault.
So K-12 needs all of this, and otherwise staff are told and decide:

- Live test 17 has passed, and 18 as well if it began with a script that said it is being tampered with.
- 200 visits of 10 minutes and more to **this version** of your place have shown that fewer than 1 in 1000 devices fall
  silent by themselves. Publishing a new version starts that over. The visit of a cheat whose device was silent counts as
  well, since nobody can tell them apart. So after one of those it takes 1000 visits. Devices that answered only now and
  then count too, unless a single player had that.
- At least three other devices in the server are answering at the same time.
- Nobody else's device was ever silent in this server.
- It isn't Studio, and nobody has turned `Silence` down with `;acmode`.

When several devices fall silent together, everyone who gets alerts is told once that it is more likely the game, and nobody
is kicked for it in that server any more.

This means that in a small server, or with a friend who does the same, blocking everything only leads to a message to staff.
That is on purpose.

### What is sent, and what isn't

The scripts answer with numbers: which of the functions they look at seem replaced, the position of the character, a speed,
a size, how many messages arrived, and which of the known error messages was in the console. **No text from the console, no
list of what somebody runs, and nothing about the device or the person is sent or saved.** On the device they change
nothing but where they are themselves, and look at nothing outside of the game. Their source is in `src/Fragments`, for
everyone to read.

What is saved for the place is one count of visits of 10 minutes and more, and how many of them were silent or answered only
now and then, without names. It starts over with every version that you publish.

### Turning it off

`Config.AntiCheat.Client = false` turns the scripts off, and `;acmode client off` does so in one place without a new version.
`;acmode c1 off` turns off a single check. Everything that the server sees itself goes on.

`Config.AntiCheat.ConsoleSignatures` adds error messages to look for, such as the name of a function that only cheat
software has. Each needs at least 8 characters, and there can be 12 with the eight that Keystone looks for by itself. Take
nothing that a script of your game could cause.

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
- `Near` can be anything in the Workspace. A single part, such as the counter, is the best: near to a whole building is
  near to any part of it.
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
`Guard.Click` checks the distance for a ClickDetector, but not whether there is a wall in between:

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

### Gadgets that move people

Whoever has a jetpack, a hoverboard, a grapple hook or goes through a portal moves by themselves, on their own device. The
server allows exactly what that thing can do, and only while they have it:

| Gadget | Allowed | From when to when |
| --- | --- | --- |
| Jetpack | 48 studs per second to the side, 35 up, 144 studs high, and 7.5 seconds in the air with a tank of 4 seconds. With an endless tank any height and time | While it is on their back |
| Hoverboard | 55 studs per second and a jump of about 11 studs. Over water it may stay in the air | While they hold it |
| Grapple hook | 98 studs per second and any time in the air, but only within the length of the rope and not above the hook for long | While the hook that the server placed holds on, and until they land after they let go |
| Portal | One step from the one to the other, and from there as fast as they went in, 160 studs per second at most. How fast that is comes from how fast they can walk and how far they fell, not from what their device says | From the portal until they stand, 10 seconds at most |

Two of the limits are only for Keystone itself, and not for `Expect`:

- `Hover` is how many seconds somebody can stay in the air before they have to stand for half as long. That is the tank of
  a jetpack. Who flies on after that is put back, and gets points.
- `Climb` is how fast they can go up.

**What that leaves to a cheater.** One who was given a jetpack can fly as far and as high as a jetpack can, without
looking like it. A speed only a little over the limit takes some seconds to be noticed, as everywhere else. Whoever hangs on a rope can be
anywhere within its length. Between the two portals of a pair that are less than
about 25 studs apart, running too fast can't be told from going through, which would take them there as well. So give these
things to people as you would give `;fly`, and take them away after.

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

**Seats.** Whoever sits in something loose moves it, and may be as high and as fast as a vehicle. So anchor chairs and
benches, and call `SetNetworkOwner(nil)` on vehicles that nobody should fly away with. `;doctor` lists loose seats that have
no wheels or motors.

## The page in the panel

**Anti-cheat** in the panel shows at the top whether somebody needs a look. Pressing that opens them, and once more the next
one. The button beside it opens the overview: today's numbers, questions, checks that are paused, how many devices answer,
and the setup report.

A player's page starts with the score, a sentence about what it means, and the latest finding. The buttons to watch them
come first, those to remove them last. Everything found is below, with its numbers. **Clear score** sets the points to 0
and lets go of them. What was found stays, marked as cleared, and says who did it. **Their device** says what each of the four
scripts does: "Answers", "Last answered 4 minutes ago", "Stopped answering, so it was sent again", "Didn't work
outside of PlayerGui, so it was sent again to stay there", "Was removed or turned off on their device", or why it isn't
there. Four things are said there that count against nobody:

- **Nothing on their device has ever answered.** It may not be able to run the scripts, or it blocks them from the start.
- **Some of the scripts never worked there, although others do.** Nobody knows why Roblox would do that to one device
  alone, so keep an eye on them.
- **It hasn't answered for a while, and they aren't walking around.** That is a phone in the background most of the time.
- **It says of nearly everything that it can't tell.** It may be an unusual device, or somebody who answers by hand.

The same in the command bar: `;acstatus`, `;why` and `;doctor`.

## Replays

When somebody gets points, Keystone keeps their last 20 seconds and 4 more. The same happens when players report somebody.
Press one under **Replays** on their page, or type `;replay bob` to see the last 20 seconds of anyone right now. It needs
`anticheat.replay`, which moderators and up have, and only shows people with a lower role.

You see a ghost of them in the real map, and nobody else sees anything. Gray ghosts are others who were close by. The
line is their way, with a short stroke wherever something arrived from their device:

| Colour | Meaning |
| --- | --- |
| Even strokes, close to each other | A good connection. What you see is what they did |
| Yellow, "Nothing arrived for 0.9 s, then 14 studs on (16 studs/s)" | **Most likely lag.** Their device was silent and then further on. Look at the speed: if it is one they could walk, they just walked on |
| Yellow, "Nothing new for 1.2 s, then 14 studs on. They stood still or lagged" | **Can be lag.** Whoever stands still sends nothing new either, so nobody can tell when they went on. They could have walked that far |
| Violet, "40 studs at once" | **Hardly lag.** They were somewhere else from one moment to the next, or further away after standing still than they could walk |
| Red dot, "Too fast: 41 studs/s where 18 is possible" | A check found something that counted |
| Gray dot | Something that didn't count, or a command that moved them |
| Green dot, "Put back here" | Where the server put them |

A leap on yellow at a speed that nobody can walk is still suspicious: some cheats stop sending on purpose. One replay is
seldom proof. Your own teleports and dashes look violet as well, unless they use `Teleport` or `Expect`.

Play, pause, drag on the timeline, jump from one mark to the next, and slow it down to a quarter. K plays and pauses, J and L
go a second back and on. **Free** lets you fly around while it plays. `;unreplay` closes it.

Up to 15 for findings, 30 for reports and 6 that staff asked for are kept in a server, 3 of each for one player. They are gone when
the server closes, except for those that go to other servers. `Config.AntiCheat.Replays = false` turns off the recording and
all of this.

### Replays from other servers

`;replay 12345`, with a user ID or a name, works for somebody in another server too. That server sends their last 20 seconds,
after it has checked your role itself. It takes a few seconds, and after 10 Keystone gives up and says so.

Keystone also keeps some where all servers find them, so you can see what somebody did before they came to yours, or in a
server that is closed by now: those of reports that call other staff, those with a finding that counted, and those that
staff asked for. They are in the same list as the others, with the server they are from.

- **The same place:** it plays in your map, and says that the map may be different there. A door can be open here and shut there,
  so somebody who walks through it is no proof.
- **Another place:** its map isn't here, so you see the ghost on a plain ground with squares of 10 studs, a line down to it,
  and their height and speed. The height is counted from where they walked lowest.
- Places are up to 0.004 studs off and directions up to 0.0005 radians. Times, speeds, pauses and leaps are exact.
- You see what you would see there: nobody whose role isn't below yours, by their role there and now, and no invisible staff whom
  you may not find.

**Not everything is kept.** Roblox gives all servers together 64 KB and 1.2 KB for each player, and Keystone takes at most 40 %
of it for replays: about 5 in a game with 20 players, 150 with 2,000 and 7,000 with 100,000. When it is full, the oldest make
room, those of reports last, and what was only found doesn't push out others for half an hour. Of a crowd the nearest are kept
first. A server sends three at once and then one a minute.

These recordings are data about players that servers share. They go after `Config.AntiCheat.ReplayHours`, 6 unless you change
it and 24 at most. With 0 nothing leaves the server. `;eraseuser` deletes them.

## Reading ;why

`;why <player>` shows:

- **Score** and what it is made of, such as "Movement 24 of 60"
- **Staff are told** and **Kick by score**: what is still missing for each
- **Their device** and **Scripts there**: whether Keystone's scripts on it answer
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
| K-12 | Played for 5 minutes while nothing on their device answered | Ask whether they run other software with the game. If not, try another network or device |

All of them can rejoin at once. A player who was put back twice sees "You were moved back.", and whoever is held in place sees
that they were stopped because of how they moved.

If it was a false alarm:

1. `;acclear <player>` sets their score to 0 and lets go of them. It asks first.
2. `;allow <player> 30` leaves their movement alone for 30 minutes.
3. If it happens to more people, `;acmode <check> watch` stops that check from doing anything here. `;acmode <check>
   default` undoes it.
4. Find out what moved them, and use `Expect`, `Teleport` or `SetNormal` in that script.
5. If it was nothing of yours, report it with the lines from `;why` and what the player was doing.

When a check goes off for three players and a fifth of the server within 10 minutes, Keystone takes that for a mistake of
its own. The check is paused there for 30 minutes, also for points that others already have, and from the second time in a
day on for 6 hours. While most checks are paused, the page says so in yellow: that nobody is found then doesn't mean that
nobody cheats.

A group could do that on purpose. So only players count who are still here, whose account is at least 30 days old and
who have moved around for 3 minutes. `Invalid`, `Arguments`, `Direction`, `Flood` and `Decoy`, which no honest player is
known to set off, need five of them. The others are also paused when half of the server sets them off, at least six
players, whoever they are. Everyone with `anticheat.alerts` is told the names. If they were all cheating, `;acmode
<check> on` ends the pause.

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
| `Rise` | Going up further than a jump. Only undone when they don't come down like a ball, or beyond 30 times in two minutes | Launch pads and trampolines made in LocalScripts, custom double jumps |
| `Hover` | Staying in the air | Gliders, jetpacks, custom climbing and a higher `HipHeight` that only their device knows of |
| `Step` | Being on a much higher floor at once | Your own teleports that aren't announced |
| `Teleport` | Being far away at once | Your own teleports. Only watches until live test 1 has passed |
| `Walls` | Going through something solid | Doors that only open on their device |
| `Fling` | Spinning fast and throwing two or more people, or the same one three times | Physics accidents with fast spinning parts. Only watches until live test 11 has passed |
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

These are about [players' devices](#players-devices). None of them counts for a kick by score, and until live test 13 has
passed they only watch. Where the last column says so, the answers of all players in a server are compared. Then a check
says nothing before 20 players have answered, and nothing when two or more give the same odd answer: that is a new version
of Roblox rather than cheating. Each of these is reported once in a visit.

| Check | Finds | What honest players can do to set it off |
| --- | --- | --- |
| `Blocked` | One or more scripts that stop each time they are sent | A LocalScript of your game that removes what it doesn't know from PlayerGui, on devices where they have to stay there |
| `Forged` | An answer that was changed or made without the key | Nothing known |
| `Twice` | Two answers to one question, or a script that started for the third time | A script of your game that keeps moving things around in PlayerGui |
| `Panic` | Two different kinds of tampering at once | A new version of Roblox that changes both on the same day. What was odd from the start doesn't count |
| `Silence` | No answer for 5 minutes from somebody who plays | A connection that only lets movement through |
| `C1` | Functions of Roblox that were replaced | Tools that change them. Compared with others |
| `C2` | Something that listens to calls of Roblox's functions | The same. Compared with others |
| `C3`, `C4` | Messages that are held back or thrown away | A connection that loses messages for over 10 seconds, twice in a row |
| `C5` | Two ways to ask Roblox the same with two answers | Nothing known |
| `C6` | Functions that look different to two scripts | Nothing known |
| `C7` | Roblox doesn't fail where it has to | Tools that catch errors. Compared with others |
| `C8` | One of Keystone's scripts was changed | Nothing known. Compared with others |
| `C9` | The character is somewhere else than on the server | A very bad connection, twice in a row. Not asked after a teleport |
| `C10` | A changed value that the server set | A connection that is 10 seconds behind, twice in a row |
| `C11` | Other players have another size | LocalScripts of your game that change sizes. Turn it off then |
| `C12` | Another speed or jump on the device, only of somebody who moved oddly | LocalScripts that make players sprint. Use `SetNormal` |
| `C13` | An effect such as `;fly` that ran on the device and doesn't any more | An effect that failed on this device |
| `C14` | Scripts may read what Roblox keeps to itself | Nothing known outside of Studio. Compared with others |
| `Console` | An error message that no script of your game can cause, such as one about `getrawmetatable` | Code in your game that uses the same names. Ignored when two players have it, and when it is about the name of a player who is here |

`Console` only looks at errors that no script of the game is behind. What was printed isn't looked at, since nobody can tell
who printed it.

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
| 7 | Use every command that moves people on the second account: `;fly`, `;noclip`, `;float`, `;infinitejump`, `;launch`, `;rocket`, `;bounce`, `;moongravity`, `;conga`, `;swap`, `;size`, `;speed`, `;trip`, `;slippery`, `;jetpack` (until it is empty, and again right after landing), `;hoverboard` (over water as well), `;grapple` (swing and let go at the fastest), `;portalgun` (fall into one on a floor), `;nuke`, `;tornado`, `;meteors 4`, `;volcano` (stand on it while it grows), `;earthquake 9`, `;flood` (swim, dive, and jump out onto a roof), `;tsunami`, `;avalanche` (get buried, and dig yourself out), `;blackhole` (stand below it), `;sandstorm extreme` (walk with the wind), `;boss` (stand below it), and end each one in the air or in motion | Nothing in `;why` that counts | `;allow <player>` before you use the one that failed |
| 8 | Use a prompt, a click detector and a sword with Guard at the edge of their range, on the phone and with a slow connection | Nothing is refused that should have worked | Give `Range` a few studs more |
| 9 | Add a LocalScript for the second account that calls `game.ReplicatedStorage.Keystone.Relay:FireServer()` after 30 seconds, and set `Config.Hidden = false` for this test, so that it has that name. It doesn't count in Studio | It is kicked after 20 to 60 seconds with K-11, and nobody else is | `;acmode decoy watch` |
| 10 | Add a LocalScript for the second account that sets `game.Players.LocalPlayer.GameplayPaused = true`, and print the same property on the server | It stays `false` on the server | Pauses excuse nobody for more than 30 seconds in 10 minutes |
| 11 | Take a character that spins very fast on the second account, for example with a LocalScript that sets `AssemblyAngularVelocity`, and touch two other players. Then have three people jump around and push each other for 10 minutes | `;why` shows "Throwing others" for the first and nothing for the others | `Fling` only watches |
| 12 | Swim in terrain water, stand on the edge of a wall, climb over a ledge, and push off from one | Nothing in `;why` | `;allow <player>`, or `;acmode hover watch` |
| 13 | Play for 20 minutes with a computer, a phone and, if you can, a console. Respawn, use `;fly` and `;speed` on them, and look at **Their device** and `;why` | All four scripts say "Answers", and `;why` shows nothing of the lower table | Nothing that devices say gives points |
| 14 | Put the game on the phone in the background for 10 minutes, come back and walk around. Then the same with the screen locked, and both once for 30 seconds only | "Answers" again within a minute, and nothing in `;why`, above all no "Forged answer" | Silence is only told to staff |
| 15 | Add a server script that calls `PlayerGui:ClearAllChildren()` for the second account on each respawn, and respawn ten times. Take it out again, and add a LocalScript that destroys everything in `PlayerGui` **once**, 2 minutes after joining | The scripts come back each time, or never stop: **Their device** says "Answers" for all four again within 2 minutes. Nothing counts | `;acmode client off` in such a game |
| 16 | Join on a slow connection, such as a phone with poor reception, five times. Give the account a role for one of them | "Answers" within two minutes, and nothing counts. The command bar comes, however long it takes | `Silence` is only told to staff |
| 17 | Set `Hiding.IsOn = false` in `src/Features/AntiCheat/Server/AntiCheat/Beat/Hiding.luau` for this test. Add a LocalScript for the second account that destroys everything that comes into `PlayerGui` and has a RemoteEvent in it from 2 minutes after joining on, and walk around for 8 minutes. Then let a third player do the same at the same time | Staff are told once, after 5 to 8 minutes, and nobody else is named. With two of them, one message says that it is more likely the game | `Silence` is only told to staff |
| 18 | In the private place, change `isNative` and `isBlind` in the script `Fragments.Link` so that they return `false` from 2 minutes after the start on, and join with the second account | `;why` shows "Tampering" once, and the game goes on for them without an error | Staff keep their commands after it |
| 19 | Play for 20 minutes with a computer and a phone, and type `;doctor` after 3 minutes and at the end | Both times it says that Keystone's scripts on players' devices have left PlayerGui, and **Their device** says "Answers" for all four | A script that doesn't go on outside of the tree stays in PlayerGui, and `;doctor` names it |
| 20 | The same as 19, but look only at Engine. It is in an Actor, which Roblox may stop when it leaves the tree | `;doctor` doesn't say that Engine has to stay | Engine stays in PlayerGui, the others don't |
| 21 | Play in Studio, open the client's side, and look into ReplicatedStorage and your PlayerGui after 2 minutes. Then play in the real game for 20 minutes | Eight remotes with names that say nothing are in ReplicatedStorage, PlayerGui has no container with a LocalScript of Keystone, and `;why` shows no "Outdated value", "Messages held back" or "Messages dropped" | A script whose remotes or values don't work there is sent again, and stays in PlayerGui |
| 22 | In Studio as in 21, type `;acmode client off`, wait 10 seconds, look, and turn it on again. Then run `game.Players:GetPlayers()[1].PlayerGui:ClearAllChildren()` on the server, and look again | The eight remotes are gone each time, and eight others come. All four scripts say "Answers" again within 2 minutes | An old copy ends by itself after 5 minutes without a message. It can't answer meanwhile, since the server only asks the newest |

Test 1 decides what `Teleport` may do. Once it has passed, set it in
`src/Features/AntiCheat/Server/AntiCheat/Checks.luau`, below `Checks.LiveTested`:

```lua
Checks.LiveTested.Teleport = true
```

Test 11 does the same for `Fling`, with `Checks.LiveTested.Fling = true`. Tests 13 to 16 and 19 to 22 together do it for `Blocked`,
`Forged`, `Twice` and those from `C1` to `C14` and `Console`, test 17 after those for `Silence`, and test 18 for `Panic`.

Repeat 1, 2, 3 and 5 after 11 January 2027. From then on games can't opt out of Roblox's new way of sending movement.
