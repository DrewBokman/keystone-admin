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
5. Play. Press `;` for the command bar, `F4` for the panel, or type a command in chat, such as `;help`. The bar and the panel
   are for people with a role. Everyone else has chat.

If the experience is yours, you are its owner in Keystone too. For a group's experience that is the owner of the group.

## Settings

Everything is in `Config`, with a comment on each line. As the creator you can also change most of it **while you play**, for
the place you are in or for all places of the experience. What you save in the game wins over `Config`, and running servers
take it over within seconds.

Open the panel with `F4` and go to **Settings**. "Just for you" is what everybody has there: how Keystone looks for them.
Below that is what counts for the experience. Every line says what counts now and whether that comes from `Config`, was
saved for all places, or for this one. Changes wait at the bottom until you review them: that shows who gains or loses
what, also in places that have settings of their own, and is where you choose between this place and all places. A line that
is saved for this place has **Use in all** to have it everywhere, and **Put back** to be rid of it. History has the latest
changes, each with a button that undoes it, and Export has it all as text for `Config`.

- Only the owner of the experience can do this, or of the group that has it, and whoever you name in
  `Config.InGameSettings.Users`. A role doesn't help, not even the highest.
- Some things can't be changed there, such as who may use it, and say why. Running code can be turned off, but never on.
- The highest role can always do everything. What you saved doesn't count where it would be in the way of that, for example
  after a change to `Config`, and the page says so.
- Almost everything counts at once. The few that count from the next time on say that. So does what does nothing yet, such
  as how many points it takes until the anti-cheat kicks, as long as no checks of two kinds are set to Kick.
- **When something you saved causes trouble**, put it back in the game, or set `Config.InGameSettings.IgnoreSaved = true` and
  publish. Then `Config` counts alone, and nothing you saved is lost.
- While Roblox's data stores are down, a new server goes by `Config` alone. So take people whom you no longer trust out of
  `Config` as well, and not only out of what you saved.
- In Studio with access to API services you change the live experience.
- A copy of a place in another experience takes `Config` along, but nothing that was saved.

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

- Players without a role aren't sent the panel, the command bar or a list of roles, and can't look up who is staff.
  Give `roles.view` to those who may. `Config.Hidden` explains the rest.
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
with the up arrow. Everything also works by touch and gamepad.

**Pin** the lines you use a lot, and they come first in the command bar. The panel's Automation page also gives them a key,
puts several commands under one name, such as `;bossfight` for night, storm and music, and runs things by itself, such as
fireworks every hour. None of it needs code: see [docs/AUTOMATION.md](docs/AUTOMATION.md).

`;clone bob 12` makes twelve dancing clones of Bob, which stay until `;clearclones`, and `;clone bob 1 5m` makes one for five
minutes. `Config.Limits.Clones` is how many a server can have, 50 unless you change it. The Settings page has it too.

`;blackhole` opens a black hole above the ground in front of you for 20 seconds, and `;blackhole bob 40` in front of Bob for 40. It
draws in loose things and everybody below your role who gets too close. They come back at a spawn a moment later, and things
are put back where they were. Whoever stands under a roof is safe. `;stopblackhole` ends it early.

`;theme` switches between Graphite, Paper and Terminal. [docs/THEMES.md](docs/THEMES.md) explains how to make your own.

`;sounds` turns what you hear of commands down or off. [docs/SOUNDS.md](docs/SOUNDS.md) lists every sound and how to replace it.

**Alerts in Discord:** bans, kicks, warnings, reports and what the anti-cheat finds can go to a channel for your staff. It is
off until you set it up, which takes a webhook and a secret: see [docs/DISCORD.md](docs/DISCORD.md).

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
- Its Remote Spy shows what everyone's devices send to your remotes and lets you repeat it. That can be private, so it
  needs the permission `developer.remotes` as well, which `developer.*` doesn't include. Owners have it. The command log
  says when somebody starts and stops watching.
- "Keystone" in it shows what Keystone itself sends and gets, of whoever watches and of people with a lower role. That
  can only be looked at, and "hidden" stands for keys and for what isn't meant for them, such as what others typed or
  were answered.
- Changes go into the command log, which only holds the newest entries.

`Config.Dex` has its sounds and the remotes that the spy leaves out. The spy can't see RemoteFunctions, nor what the
server sends to others, unless your scripts use `Keystone.WrapInvoke` and `Keystone.LogRemote`. A call to a remote that
no script listens to yet goes to the spy instead of waiting for one, so turn it off while you don't need it.

`;run` and `;runclient` run code that you type, for example `;run 1 + 1`. They are off until you turn them on, since they
give full control of the live game: see [docs/CODE.md](docs/CODE.md).

## Reports

Every player has a small flag at the top of the screen, or types `;report bob flying`. They choose a player and a reason,
and hear that it arrived. Staff with `moderation.reports`, which helpers and up have, get a notice and the page
**Reports**, with buttons to watch, trace, freeze and replay that player, and to close the report with a result.

- **Nothing ever happens by itself.** However many players report somebody, it stays one report with a number on it.
- Whoever is reported never hears of it, and it is in no log. Reports about staff are only shown to staff with a higher
  role.
- Three reports at once for each player, then one every two minutes, and one about the same player every ten minutes.
- Reports are kept until the server closes, or up to 12 hours when they wait for staff of other servers, and not saved.
  They don't replace Roblox's own Report, which the answer says as well.

**Staff in other servers are called too:** at once when nobody in the server may handle the report, and otherwise after 90
seconds in which nobody took it. They see where it is, how many players are there and what was said, with two buttons:

- **Join** takes them there, also into another place of the game. On the way the report is theirs. They arrive invisible, with
  the report open and **View** in it, and **Back to your server** is on the same page. If that player has moved on, it leads
  to the server that they are in now.
- **Open** shows it on the page **Reports**, where **Ask for a replay** plays what that player did in the last 20 seconds
  without going there.

The first who takes a report has it, in all servers. If they don't arrive within a minute, it is free again. Whoever arrives
later, up to five minutes, still gets it when nobody else has taken it, and is invisible either way. Nobody can join a
reserved server, a private one only with Roblox's permission, and a full one has to be tried again. `;joinreport`,
`;joinplayer` and `;lastserver` do the same from the command bar, and `;joinplayer` arrives invisible too.

Whoever sent a report is thanked when staff of their own server close it. When staff elsewhere do, they hear nothing, because
that would tell them that staff are online. Up to five reports of one server are on the list, those of the most players
first.

| In `Config.Moderation` | Default | |
| --- | --- | --- |
| `CallStaff` | `true` | Whether other servers hear of reports at all |
| `CallAfter` | `90` | Seconds that the staff of a server have for themselves |
| `ArriveInvisible` | `true` | Whether staff who may use `;invisible` arrive that way |

This needs a published game with two servers, and does nothing in Studio. To try it, you need a second account without a role,
and a third or a friend to report. Join with your own account, and let the others join a private server of your game by its
link, or go to a second place of the game with Keystone in it. Report one of them there: the notice should reach you within
some seconds. `;doctor` says whether Roblox's shared memory and messages work. Without them, reports work in each server as
before.

`Config.Interface.ReportButton = false` takes away the flag and leaves the command. `Config.Moderation.Reports = false`
turns off both, and empties the list that servers share.

## Anti-cheat

Keystone watches movement and requests on the server: speed, flying, teleporting, going through walls, throwing players
around, and requests that break rules you set. It is on from the start, but most checks only watch until they know what is
normal in your game. Then players are put back, and staff are told.

- Four small scripts on each player's device, which anyone can read, show that Keystone still runs there. They send numbers,
  never what is in the console or what somebody runs. What they find is a hint for staff and no reason for a kick by score.
  `Config.AntiCheat.Client = false` turns them off.
- **It doesn't stop every cheat**, and can't see some at all, such as help with aiming.
- **Your own remotes need a line of code each.** `Keystone.Guard` checks calls, hits and prompts before your scripts do.
- **It watches first.** To let a check act right away in a small game, press "Let it act now" in the Checks tab.

`;replay bob` plays back the last 20 seconds of a player as a ghost that only you see, with what was found marked on their
way, so you can tell cheating from a bad connection. It works for somebody in another server as well.

The panel's Anti-cheat page shows who stands out, why, and how far each check is. [docs/ANTICHEAT.md](docs/ANTICHEAT.md) has the
rest: Guard, your own dashes and teleports, false alarms, and what to try before you rely on it.

## Games

`;hideandseek`, `;tag` and `;race` start a game for everyone, or for the players you name. They get a small card and can
play or ignore it, also people without a role. The game starts after 20 seconds, or as soon as everyone has answered.
Put `now` at the end to start without asking: `;tag all 3 freeze now`.

- `;tag` has the modes `classic`, `freeze` and `infection`. In `;hideandseek` those who are found search as well, or only
  `watch`.
- `;race` needs a course. Walk along it and use `;racepoint` for the start line, every checkpoint and the finish.
  `;racepoint undo` takes the last one away. The course is saved for each place.
- `;stopgame` ends any game, `;leavegame` only takes yourself out. There is one game at a time.
- Touches, finds and times are decided by the server. Teams, leaderstats, spawns and tools of your game are left alone, and
  everybody goes back to where they were in the end.
- `;bring` and other commands that move people take them out of a race, or out of the field of the other games.
- Nobody can play while they fly, go through walls, are invisible or have ESP on in hide and seek. A speed that staff gave
  somebody stays, so `;resetstats` first if a game should be fair.
- `Config.Games` has the time to answer, the size of the field and the fireworks for the winner.

## Your part

Keystone uses Roblox's own kicks, bans, mutes and text filter. Some things only you can do.

**Publish your rules.** Roblox asks everyone who bans to state the rules of the game where all players can read them,
and to apply them fairly. Put them in the game's description, and in `Config.Rules`, which `;rules` shows to everyone.

**Answer appeals.** Roblox doesn't handle appeals against your bans. Say in `Config.Moderation.AppealText` where to reach
you, such as "Appeal in our group." It ends every kick and ban message. Those must not contain links or anyone's username or
personal details. A ban of more than 14 days cancels a player's subscription to your game without a refund, which
Keystone also says before such a ban.

**You moderate your game, not Roblox.** Don't speak in Roblox's name. When you see something that breaks Roblox's
Community Standards, also report it to Roblox.

**Bots are not players.** Those of `;bot` don't count anywhere as players, and each has a tag that says it is a bot. Keep it
like that: don't use them to make your game look fuller, neither in the game nor in thumbnails or videos. Roblox's
Community Standards forbid misleading content that is "used to drive discoverability, monetization, or engagement".

**Fill in the maturity questionnaire again.** Answer for the most extreme thing a player can see. If your staff can use
`explode`, `smite`, `lightningtool`, `rocketlauncher`, `kill`, `damage`, `volcano`, `flood`, `blackhole`, or `nuke`, `tornado` or `meteors` with `deadly`, your game contains violence against people, even if the rest of it
doesn't. If you don't want that, turn these commands off in `Config.Commands`. Whenever an update changes an answer,
submit the questionnaire again.

**One text a minute.** Text that others can read, such as announcements, messages, titles, polls and names of warps, is
limited to one a minute for each author, whatever it is for. Roblox requires this, so it isn't a setting. If your own
game lets players write signs or names, they need the same limit, or Roblox may limit text in the whole game:
`Keystone.SubmitText(player, text)` filters it and shares the minute with Keystone. Someone who leaves takes the rest of
the minute along to the next server, for which a MemoryStore keeps their user ID until it is over.

**Chat is changing.** From February 2027 Roblox turns on a new chat for games that don't opt out, and from May 2027 for all.
Games then can't read chat, so the chat log stays empty and says so. Give moderators read-only chat instead. Commands
typed in chat go on working. For them every device gets a list of all commands, without who may use them.
`Config.ChatCommands = false` avoids that list, and with it commands in chat.

**Delete data when Roblox asks.** Roblox sends you a message when someone wants to be forgotten. Let Roblox do most of
it: in the Creator Dashboard open your game, then Configurations, Data stores manager, RTBF Deletion, and create five
templates of the type Standard Key for the data store `Keystone_v1` with the scope `global`:

- `user/{UserId}` for warnings, mutes and bans
- `theme_{UserId}` for the chosen theme
- `capes_{UserId}` for how they have capes shown
- `sounds_{UserId}` for how loud they have sounds
- `shake_{UserId}` for how much their screen shakes

Check in the message about the next request that all were found. Then run `;eraseuser <user ID>` from the command bar,
as the highest role. It deletes them as well, and takes the person out of the ban list, the roles, the warps, the
settings you saved in the game and the saved scripts. It lists what is left: a ban stays with Roblox until you lift it,
and so does the note about it, with the name of who banned. If you changed `Config.DataStoreName`, use that name.

**What Keystone saves:** the user IDs, names and roles of staff; warnings, mutes and bans with their reason, their time
and the user ID of who gave them; the code and date of a kick by the anti-cheat, for 30 days; what the anti-cheat
learned about your game, without names or user IDs; the theme you chose, how you have capes shown, how loud you have
sounds and how much your screen shakes; the lines you pinned or gave a key; warps; the course for races; saved scripts, custom commands and events with the user ID of who
changed them last; and settings that were changed in the game, with the last changes and the user ID of who made them.
Warnings go after `Config.Moderation.WarningDays`, and what has ended goes too, with the next change to the same person.
Chat, commands and joins are kept only while a server runs. Nothing is sent outside Roblox, unless you
turn on [alerts in Discord](docs/DISCORD.md). Messages there have to be deleted by hand.

**What Keystone shares between servers for some hours,** in a MemoryStore of Roblox that forgets it by itself:

- Reports that call staff of other servers: who was reported, by whom and in which words, and who looks into it. They go 10
  minutes after they were closed, or after 12 hours.
- How many reports somebody sent, for 10 minutes, so that another server doesn't start from zero.
- **Recordings of movement:** where a player and up to eight others near them were in about 20 seconds, how fast, how good their
  connection was, their user IDs and names, and what the anti-cheat found. That is for reports, for what the anti-cheat
  counted and when staff ask, and only for `Config.AntiCheat.ReplayHours`, 6 hours unless you change it. With 0 none leave
  their server.

`;eraseuser` deletes all of it, also recordings that somebody is only seen in. Only the note that somebody else reported them
stays until its 10 minutes are over.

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
`Run`, `SubmitText`, `AddArgumentType`, `EffectChanged`, `Guard` and `AntiCheat` are described in `src/API.luau`.

## Capes

`;cape` gives players a cape that moves like cloth. How detailed that is follows the graphics quality of whoever looks,
and `;capes simple` shows all capes on your own screen in a version that costs your device less.
[docs/CAPES.md](docs/CAPES.md) has what the server needs for the best look, and what to do when capes are only strips.

## Screen shake

Explosions, thunder, rockets and disasters shake the screen of whoever is near, less with the distance and never beyond a
fixed limit, however many go off at once. Everyone can turn that down or off for themselves, in the panel under
**Settings** or with `;screenshake off`, `low` or `normal`, and it is remembered. Reduced motion and VR turn it off
completely. `Config.Interface.ScreenShake` is the most that anyone gets in your experience.

## Limits

- **It has not run in Roblox yet.** All tests run in a simulated Roblox outside of Studio. That covers the rules, the
  data and the layout of the interface, but not physics, animations, the feel of flying, real bans or real devices. Try
  it in a test place first.
- **Movement runs on the player's device.** Roblox lets each player simulate their own character, so flying, noclip,
  infinite jump, float and the camera commands do too. The server starts and stops them, and a client can't ask for
  them. A cheat can still move as it likes at first: the anti-cheat notices it afterwards. If you use another one, it can
  ask `Keystone.HasEffect(player, "Fly")` to leave staff alone.
- **Glass behind windows is only on in Studio at first.** It uses Roblox's `UIBlur`, which is still in beta. Set
  `Config.Interface.Blur` to `true` once you have seen it work in your experience. Without it windows are solid, and
  dialogs still blur the scene behind them.
- **If the command bar and the panel don't come**, look at the server's output. Keystone sends them only to staff, through
  their PlayerGui. When they don't arrive there within half a minute, or a script of your game removes them, it takes the
  way through ReplicatedStorage and says so. If that doesn't work either, it says that too: set `Config.Hidden = false`
  then. Commands in the chat, such as `;fly me`, need none of it and work all the time.
- **A LocalScript that empties PlayerGui** closes Keystone's windows for a moment, and they are made again. If it does that
  again and again they come back less and less often, and the anti-cheat's scripts can't run on devices where they
  have to stay in PlayerGui. Let your script leave alone what it didn't make.
- **Logs are kept in memory**, for one server and up to `Config.Limits.LogLength` entries.
  Commands of staff have a list of that length to themselves, so players without a role can't push them out.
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

MIT, see [LICENSE](LICENSE). Dex is [New Dex](https://github.com/DrewBokman/NewDex), and flight comes from Adonis. [NOTICE.md](NOTICE.md) has their licence and where the ideas
for commands and completion came from. The model has the licences too, in `Licences`. Please leave them there.
