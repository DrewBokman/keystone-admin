# Architecture

## What is trusted

Only the server. A client can send anything at any time, so nothing it says is taken as true.

Modules in `Shared`, `Themes` and `Client` may be sent to players, also those in a folder `Shared` or `Client` of a
feature. `Config`, `API` and what is in any `Server` never are, so clients can't read them. Someone without a role is
told their own role and how the interface should look, and staff the commands and lists that their role can use. For any
other command people get the same answer as for one that doesn't exist, and for any request that isn't for them the
answer "Not available."

## Where things are

Look in `src/Features` first. **Everything of one feature is in one folder there**, named after it, such as `Tsunami`, `Bots`,
`Reports`, `Films`, `Capes` or `Undo`. In it are up to three folders:

| In `src/Features/<Name>` | |
| --- | --- |
| `Server` | What decides. `Commands` in it has the commands: a list of definitions, which `Server/Main` loads by itself. |
| `Client` | What a device does. `Effects`, `Stores`, `Shell` and `Capes` in it have the same meaning and the same rules as in `src/Client`. `Panel` has its page of the panel. |
| `Shared` | What both sides use, such as the timeline of a show. |

Only `Client` and `Shared` may ever be sent to a device. A feature that has neither, such as `Teleport`, isn't even named
there, and with `Config.Hidden` neither is one that this player gets nothing of.

| Features | |
| --- | --- |
| Staff | `Moderation`, `Notes` (about players), `StaffStats` (who does how much), `Reports`, `AntiCheat`, `Replays`, `Logs`, `Roles`, `Data`, `Discord` (alerts), `Watch` (esp, tracks, watching somebody) |
| Set up and automate | `Settings` (changing them in the game), `Automation` (custom commands and events), `Shortcuts`, `Code`, `Dex` (only its commands) |
| For everyone | `General`, `Announcements` (messages, countdown, shutdown), `Polls`, `Undo` |
| People | `Character`, `Looks`, `Capes`, `Movement` (flying, noclip), `Teleport`, `Camera`, `Films` (and photos) |
| Copies of people | `Clones`, `Bots` (and armies) |
| Things to do | `Games`, `Boss` (a giant to fight together), `Party`, `Fun`, `Tools` (giving those of the game), `Gadgets` (freeze ray, gravity gun, rocket launcher) |
| Shows | `Fireworks`, `Lightning`, `Meteors`, `Nuke`, `Tornado`, `Blackhole`, `Earthquake`, `Volcano`, `Flood`, `Tsunami`, `Avalanche`, `Sandstorm`, `Skies` (eclipse and aurora), `Weather` (rain, snow and storms), `World` (time, fog and light) |

What several features are made of isn't in any of them:

| | |
| --- | --- |
| `src/Config.luau` | Settings of the experience. |
| `src/API.luau` | For other server scripts. |
| `src/Server` | What every command goes through (`Main`, `Dispatcher`, `Registry`, `Arguments`, `Targets`, `Permissions`, `Settings`), what players are (`Characters`, `Effects`, `Hold`), what is sent (`Network`, `Delivery`, `Queries`), and what is saved (`Store`, `Mirror`, `Saved`, `Bus`, `Log`). |
| `src/Server/Services` | What several features use on the server: `Harm`, `Blast` and `Lift` for hurting and throwing people, `Ground` and `Viewer` for finding a place, `Copies` for clones and bots, `Bodies` for R6 and R15, `States` for what can be undone, `Surge` for water and snow that rolls over the map. |
| `src/Server/Dex` | The explorer, kept apart from everything else. |
| `src/Client` | The interface, see [UI.md](UI.md). `Main` starts it, `Staff` and `Report` start what only some people have. |
| `src/Client/Effects` | What effects are made of: `Disaster`, `Lens` (the camera), `Lightning`, `Overlay`, `Surge` and `Wield`, and two effects that no feature owns, `Stagger` and `Trip`. |
| `src/Shared` | Used by both sides: the parser, autocomplete, wording, flight, and `Surge`, which says how water runs. |
| `src/Themes` | See [THEMES.md](THEMES.md). |
| `src/Fragments` | The four scripts of the anti-cheat for players' devices. Nothing else runs there without `src/Client`. |
| `src/Licences.luau` | The licences, which have to be in every copy. |
| `assets` | Files to upload to Roblox. Not part of Keystone's model. |
| `scripts` | What writes the generated files. `modules.luau` finds what a `require` leads to. |
| `Tests` | Specs, a simulated Roblox (`Harness`) and a painter for the interface (`Preview`). |

### Requires

Every `require` is a path that says where to look, and never a way through `script.Parent`:

```lua
local Characters = require("@Server/Characters")
local Theme = require("@Client/Theme")
local Types = require("@Shared/Types")
local Timeline = require("@Features/Tsunami/Shared/TsunamiTimeline")
local Stage = require("./Stage") -- next to this module
local Look = require("@self/Look") -- inside of this module
```

- `src/.config.luau` says what the names after `@` mean. In Roblox it is a ModuleScript called `.config`, and the nearest one
  on the way up counts, alone. So there is **only this one**. It goes to devices with the modules, and into the copies that
  `Delivery.Copy` makes for Dex.
- **Such a require doesn't wait** for something that is still on its way to a device. `Client/Main.client.luau` waits for
  everything before it requires anything, and `Client/Stores/Parts.luau` for each container.
- What is only known while the game runs is still found as an instance: effects by their name, themes, and the commands of
  each feature.
- `src/Fragments`, `src/Server/Dex/Dex_Client` and `src/Server/Lumen` have their own ways and stay as they are.
- `Tests/Layers.spec.luau` checks all of it, and which feature may use which others: its table `USES` has to say so. When a
  third one needs something, it belongs into `Server`, `Client` or `Shared`.

## What a player is sent

`Server/Delivery.luau` decides that:

| What | Who | How |
| --- | --- | --- |
| Messages, lists, polls, the countdown, themes, and what runs effects | everyone | a folder in ReplicatedStorage, with the remotes |
| The command bar, the panel and all behind them, which is what `Client/Staff.luau` leads to | a role above level 0 | a container in their own PlayerGui, when they join or get the role |
| The button and the form for reporting players, which is what `Client/Report.luau` leads to | whoever may use `;report`, which is everyone | the same, when they join. Staff's part leaves out what is in it |
| An effect and what it needs | whoever has it | the same, when it starts for the first time |
| The four scripts of the anti-cheat | everyone | a container each in their own PlayerGui, with a channel of its own. On the device they leave it at once. See `Features/AntiCheat/Server/AntiCheat/Beat` |

- `Server/Parts.luau` lists what every module requires, and where each effect is. **Run `lune run scripts/parts.luau`
  after adding a module or a require.** The server warns about modules that aren't in it, and `check.sh` fails when it is out of date.
- Roblox may start a client script before what is next to it has arrived, and containers arrive piece by piece too. So the
  server writes on each copy how many descendants it has, as the attribute `Size`. `Client/Main.client.luau` requires
  nothing until all are there, and `Client/Stores/Parts.luau` waits for containers.
- What the server sends after a container waits on the device until the container is there, in the order it came. Only
  messages, announcements, lists and polls come at once, because they need nothing from it.
- A container may take as long as it needs to arrive. When something on the device removes it before that, or nothing of it
  moves for 20 seconds, or nothing of it is there after 30 seconds (10 in Studio), it is asked for again. The server sends
  five again, and one more every 5 minutes.
- That Roblox brings what the server puts into PlayerGui to the device hasn't been seen in a real game yet. So a container
  that never came, or that was removed there twice, is put into Keystone's folder in ReplicatedStorage, and so is
  everything that this player gets later. Others could look into it there. The server's output says so, once for each player.
- `Client/Main.client.luau` tells the server when staff's part runs. If it doesn't within 3 minutes of joining (1 in
  Studio), also because nothing on the device starts at all, or a container was lost too often, the output and a message on
  the device say to set `Config.Hidden = false`. That message and commands in the chat need only what everyone gets.
- What ends an effect doesn't wait for containers, and takes back starts of the same effect that still do.
- `Client/Shell/Interface.luau` makes the layers of the interface again when something removes them from PlayerGui.
- The device copies the modules to where they belong in the tree. So `"@Client/..."` leads to the same ones as anywhere
  else, and a container isn't needed after that.
- When a role is lost, the interface closes and its modules leave. That only tidies up: whoever had them could have
  kept a copy.
- `Shared/Disguise.luau` gives names that say nothing, others in every server. **Whatever others can see gets its name from
  `Disguise.Get("KeystoneTitle")`**, on both sides. `Core/New` does it by itself for names that start with Keystone.
- `Config.Hidden = false` turns all of that off and puts everything into ReplicatedStorage under its own name. The specs run
  that way unless they say `hidden = true`. `KEYSTONE_HIDDEN=1` turns it on for those that don't say, and lets them find
  things by their readable names anyway. The code under test isn't helped like that, see `Tests/Harness/Renamed.luau`.

This makes Keystone harder to look into, and protects nothing by itself. What does is that the server checks every request.

## Requests

Two remotes connect the sides, both made in `Server/Network.luau`:

| Remote | Direction | Carries |
| --- | --- | --- |
| `Request` | client to server | `hello` (the catalog), `run` (a line of text), `query` (read-only data by name), `dex`, `settings`, `strike`, `freeze`, `rocket`, `grab`, `hook`, `portal`, `shoot`, `boss`, `report`, `find` |
| `Push` | server to client | messages, new catalogs, effects to start and stop |

They have other names in the game, see above. There are two more RemoteEvents, `Channel` and `Relay`. Nothing uses them, so whoever calls one is trying everything.

Requests are limited in rate and in how many can run at once. `dex` only answers players for whom the server has opened
Dex, checks their permission on every request, and `Server/Dex/Guard.luau` decides what stays out of its reach. `settings`
only exists for the creator, see below, `strike`, `freeze`, `rocket`, `grab`, `hook` and `portal` for whoever has the tool that sends them, `report` for whoever has the button for it, and
`find` for a seeker while they search.

## Dex

`Server/Dex/Dex_Client` is New Dex with a few changes. [SOURCE.md](../src/Server/Dex/SOURCE.md) lists them and says how to
get a newer version. `Dex.Open` clones it into one player's PlayerGui, with the id of their session as an attribute.

- A request is `dex`, an action of `Server/Dex/init.luau` and its arguments. Instances that a client can't have go as
  numbers, see `ServerContext.luau`. That also sends only what changed below the instances that somebody looks at.
- What Dex does to each instance of a selection goes together: the action `batch` takes up to 50 others, and answers with
  a list. Each is checked as if it had come alone. Only actions in `BATCHED` can be part of one.
- An answer is `{ Ok, Result }` or `{ Ok = false, Message, Local, Missing }`. `Local` says that the client may still make
  the change for itself, since the server only wasn't able to. `Missing` says why: only the client has the instance.
- The server pushes `dexlog` (its console, with how many messages were left out), `dexspy` (calls for the Remote Spy)
  and `dexclose` (the id of a session that ended).
- **Extensions** are modules in `main_NewDex/Extensions`, which get what `Boot/Extensions.luau` lists. The Remote Spy is
  one, and removed from copies for people without `developer.remotes`. The script editor is another, which
  `Features/Code/Server/Code/DexEditor` adds through `Dex.Extenders` and `Dex.Actions` for people who may run code.
- `Server/Dex/RemoteSpy.luau` listens to the experience's remotes while somebody watches, never to Keystone's. One player
  who calls all the time can't hide the others: everyone's calls have a small share of the limit for themselves.
- What goes through Keystone's remotes is reported by `Network` and `Beat` themselves, through `Server/Tap.luau`, while
  somebody wants to see it. `Server/Dex/OwnTraffic.luau` decides for each call who may, and takes out what they may not
  see before anything is written out. **A new kind of push shows nothing of what others get until it is added there**, and
  so do queries. Keys and tags of the anti-cheat never get further than `Beat/Outline.luau`. Those calls have limits of
  their own, and Dex's own requests and pushes are left out.
- `Guard` protects Keystone's folders and copies by itself. Anything of Keystone's that is made elsewhere, such as the
  commands in TextChatService, has to be given to `Guard.ProtectPart`.

## What happens to a command

`kick bob being rude`, whether typed in the bar, in chat, or made by a button in the panel:

1. `Dispatcher.Execute` checks the text (length, encoding, control characters) and waits for the player's role.
2. `Shared/Parser.luau` splits it into commands and words. Autocomplete uses the same parser, so both read a line alike.
3. For each command: does it exist, and does the player's role have its permission **now**?
4. `Arguments.luau` turns every word into a value. Player arguments go through `Targets.luau`, which leaves out or
   refuses anyone who isn't below the caller, unless the argument has `Scope = "any"`.
5. Looking someone up takes time, so the permission is checked again. Then the cooldown starts.
6. `Run` does the work and returns a sentence. `context:Fail("...")` stops with a reason. `context:Nothing("...")`
   does the same when there was nothing to do, which doesn't end a custom command or an event.
7. The command goes into the log. A failure ends the rest of the line.

### Undoing it

`Features/Undo/Server/Undo` puts back what a line did. No command has any code for that. It only names what it changes,
in its definition: `Undo = { "Effects" }`. Each of those names is a *state*, and `States.Define` says how it is read and
put back, next to whatever keeps it. `Features/Teleport/Server/Warps.luau` has a short one.

- The dispatcher has the states of everybody in the arguments read before and after `Run`, and keeps what is different.
  So what comes back is what was there before, and a command that changed nothing has no button.
- `"Body"` is where people are and whether they live. `Undo/Body.luau` hears of every teleport and death while the command
  or its show lasts. It puts people back through `Travel`, standing still, where the floor is still there and nothing
  is in the way, and gives a new character with their tools to those who died. A show only answers for a death right
  after it has thrown or hurt somebody, so whatever a show does to health goes through `Harm.Hurt`. A teleport that
  isn't what a command is for, such as into a cell or back by the anti-cheat, says so with a cause.
- An argument with the scope `any` is only looked at. Nothing is remembered about whom `goto` leads to.
- Undoing compares again. If the state isn't what the command left, somebody else has changed it, and it stays. Their
  own undo then brings back what was there before both. What another command changes while one still waits for something
  counts as having been there before it.
- An effect that ends with something larger, such as speed in a game, is marked with `Effects.MarkPassing` and doesn't
  come back, since nothing would end it.
- It takes the right to every command in the step at that moment, and `Permissions.CanManage` for every person.
- All changes of a line are one step, with those of a custom command or event in it, also its later parts. They are kept
  for five minutes: ten steps for a person, 60 and 6000 changes in all.
- Something that lands later, such as a bolt, uses `Undo.AddRunner` to be called off. What no reading can tell, such as a
  ban, is noted by the command itself with `Undo.Note`, and what won't come back this time with `Undo.Remark`.

The answer of the line has the ID of its step, and the button sends `undo #ID` as a command like any other. An ID only
works for whoever did it. The push `undone` takes the button away wherever else it is.

`Permissions.luau` works out roles from the settings, ownership, groups, passes and saved assignments. When a lookup
fails, the player has the role that could be proven, never a higher one.

`Server/Chat.luau` hears of a command in chat in two ways, from a `TextChatCommand` and from `Player.Chatted`, and runs
it once. It makes those objects on the server. Roblox doesn't document them for a single client, and
[messages for ones made there reach everyone](https://devforum.roblox.com/t/3176993).

## Settings

A setting has up to three values. The last one that is usable counts, setting by setting:

1. `src/Config.luau`, or what Keystone comes with when that leaves it out
2. what the creator saved in the game for all places
3. what the creator saved for this place

```text
Config.luau -> Settings/File ----\
                                  Settings/Layers -> Settings/Reader -> Settings.Interface.Prefix
data store -> Settings/Document -/
     ^
     |            Settings/Wishes, Settings/Impact
   Saved <------------------------------------------ Configure <- request "settings"
```

- `Settings/Schema.luau` has one entry for each setting: what it may be, its default, its texts, and why it is locked if it
  is. `Shared/OptionRules.luau` checks values against that, in the file, in the data store and on the page.
- **A saved value is checked again each time it is read.** One that can't be used, or doesn't go together with another, costs
  nothing but itself: the level below counts, and the page says why. `Config.InGameSettings.IgnoreSaved` ignores them all.
- `Creators.luau` decides who may. That never depends on a role, a permission or anything saved. For everyone else the
  request `settings` and the page are as unknown as something made up.
- A review and a save run the same function, `Configure/Review.luau`. A save only goes through when nothing else was saved
  since the review, which is checked while the data store holds the key.
- `Impact` compares what each role can really use before and after, in this place and in others that are affected. What it
  calls a danger has to be confirmed, and what would leave nobody in charge is refused. Putting something back is never
  refused, since that is the way out.
- `Layers` makes sure that the highest role can do everything if it can in `Config.luau`. What is saved and in the way of
  that doesn't count, the newest first. So a new `Config.luau` can't lock the creator out together with older saved values.
- Other servers are told through `Bus`, read the key themselves, and look every five minutes anyway.
- Code execution can only be turned off in the game. It stays off until it is known what was saved.

`Settings` keeps its tables and changes what is in them. So **read a setting where it is used, never into a local while a
module loads**. What has to be made anew follows it with `Settings.Follow({ "ToolFolders" }, apply)`. `Settings.Changed`
fires after all of those.

## Automation

Custom commands, events and shortcuts, for the page that [AUTOMATION.md](AUTOMATION.md) explains.

```text
Shared/Automation  Steps (what a step is, placeholders), Hotkey (keys)
Features/Automation/Shared  When (times), Alone (words for events)
Features/Automation/Server
                   Shelf (one saved list for a place) -> CustomCommands -> Registry.SetCustom
                                                      -> Events, with a StandIn
                   Checks (may this person save these steps), Sequence (runs them one by one)
Features/Shortcuts/Server/Shortcuts  one saved table for each person
```

- A line stays text until it runs. `Steps.Fill` puts a value in place of a placeholder after the step was split into words,
  and quotes it again. So nothing in a value can start another word or command.
- `Sequence` asks before anything runs whether the person may use every step. Then each step goes through
  `Dispatcher.RunStep`, which does everything that a typed command goes through, with the role of that moment.
- A custom command is a definition like any other, which `Registry.SetCustom` replaces as a whole. Names of the game's
  commands win, whichever comes first.
- An event runs for a `StandIn`: something with the name and user ID of whoever saved it, which has their role as long as
  they have one, and no character or device. **Only commands marked as `Unattended` can run for one**, since the others may
  expect a real player.
- An event keeps the steps that its custom commands had when it was saved. When they are different now, and whoever changed
  them has fewer rights than whoever saved the event, it doesn't run.
- `Shelf` compares revisions while the data store holds the key, so two editors can't overwrite each other. Other servers
  are told through `Bus` and read the list themselves, and every five minutes anyway: `Mirror` does that.
- Keys only send a line, as the command bar does. `Client/Staff.luau` listens to them.

What is saved: `customcommands_<PlaceId>`, `events_<PlaceId>` and `shortcuts_<UserId>`. `;eraseuser` deletes the last and
takes the person's ID out of the others.

## The anti-cheat

Everything is in `Features/AntiCheat/Server/AntiCheat`. [ANTICHEAT.md](ANTICHEAT.md) is about using it.

```text
Movement  Guard  Traffic  Decoys  Tools  API.AntiCheat.Report
     \       \       |       |      /      /
      Score.Add  ->  Calibration: may this check act here?  ->  points
                                                                  |
                              Notices (staff, log)  <-------------+------------->  Actions (kick)
```

- A check only describes what it saw, as an incident. It never decides about a player.
- `Checks.luau` has every check with its points and how far it may go. Some stay on watch until `Checks.LiveTested` says
  that they were tried in Roblox.
- `Calibration` learns what is normal in the place. `Score` adds up points that fade. `Actions` needs two kinds of signs.
  `Kinds` has how many points each kind can have, and says whether a kick is possible at all.
- What it learned is saved once per place. `Marks` counts different players over many servers without keeping who they were.
- `Movement/Model.luau` judges movement without touching the game, so it can be tested with recorded tracks.
- `Movement/Allowances.luau` knows what Keystone itself lets people do. It only requires types, so that `Characters` and
  `Effects` can use it.
- `Beat` asks the four scripts in `src/Fragments` whether they still run, and concludes what it means when they don't. The
  comments at the top of its modules describe the messages. The scripts can't require anything, so what they share is in
  `scripts/blocks` and copied into them: **change it there and run `lune run scripts/fragments.luau`.** The checks they do
  and what the server makes of the answers are in `Beat/Answers.luau`, with the same numbers on both sides.
- On the device a script takes itself out of the DataModel and its two remotes into ReplicatedStorage, unless its container
  has the attribute `Stay`. On the server nothing moves, so it finds, protects and destroys the container as before. What
  the server sets for a script, and what the scripts post for each other, are attributes of `Copy.Board`: the channel then,
  and the container otherwise. The server tells them each other's names with every question, and they need nothing else in
  common, so it works between an Actor and the others.
- `Beat/Hiding.luau` decides whether a copy may leave. Nobody has seen in Roblox yet that a script goes on out there, that an
  Actor does, that remotes and attributes work after a device has moved them, or that destroying the container on the
  server reaches them. **None of it may be taken for granted:** each has an option in `Tests/Harness/Instances.luau`, and
  `Tests/AntiCheatHiding.spec.luau` tries every combination.
- `Beat/Liveness.luau` decides what a missing answer means. A question stays open until the player has been active for 2
  seconds, a late answer still shows that the script lives, and a script that never answered in this visit is never
  "blocked" or "silent". Whether silence may cost somebody their place is decided in one function, `mayRemove` in
  `Beat/init.luau`. **Add conditions there, and take none away without a live test.**
- Whatever runs on a device has to fail towards "can't tell": a check that doesn't find what it plants isn't used, a wrong
  answer counts from the second time on, and nothing from there may have a mode above `notice`, except silence.
- `Tests/AntiCheatInnocent.spec.luau` has honest devices that look odd, and `Tests/AntiCheatAttacks.spec.luau` devices whose
  owner has read the source. Add a case to the first before you make anything stricter.

**Every effect that moves people declares its limits**, and nothing moves a character without announcing it:

- `Effects.Start*` takes `Allows`, such as `{ Limits = { Speed = 60, FreeAir = true }, Tail = 5 }`: up to 60 studs per second
  and in the air, and for 5 seconds after it ends. The names in `MOVING` in `Effects.luau` can't start without it.
- `Characters.Teleport` announces where somebody is put. Use it instead of `PivotTo`.
- What changes WalkSpeed, JumpPower, HipHeight or gravity on the server needs neither. The checks read those.

## Adding things

**A feature.** Make a folder in `src/Features` with what it needs of these. Nothing has to be told about the folder itself:

```text
src/Features/Hail
  Server/Commands.luau          returns a list of definitions, such as ;hail. Loaded by itself
  Server/Hail.luau              what decides: where, how long, whom it hits
  Client/Effects/Hail.luau      what devices show, started with Effects.StartOnClient(player, "Hail", ...)
  Shared/HailTimeline.luau      when what happens, for both sides
```

Then run `lune run scripts/parts.luau` and `lune run scripts/commands.luau`, and add it to the table above. If it uses
another feature, say so in `USES` in `Tests/Layers.spec.luau`. Ask first whether what you need of the other one should be
shared. A store in `Client/Stores` or a page in `Client/Panel` still has to be started by `Client/Staff` or `Client/Apps/Panel`.

**A command.** Add a definition to `Server/Commands` of the feature it belongs to; the header of `Server/Registry.luau`
shows one. Leave `Scope` alone for anything that acts on someone. Text that people type for others goes through `Filter.Submit`, which
allows one a minute for each person. Do every other check first, so that a mistake doesn't cost the minute. Mark
commands that are hard to undo as `Dangerous`, or as `AsksForGroups` if they are only risky for many players at once.
Mark those that also work without anybody there as `Unattended`, so that events can run them, and those that send text to
others as `WritesText`. Say in `Undo` what it changes, or with `Never` why it can't be put back; the header of
`Features/Undo/Server/Undo` has all the forms. `Tests/Undo.spec.luau` fails for a command without it, and when something
that a command changes doesn't come back. Then add a line to `Tests/Commands.spec.luau` and run `lune run
scripts/commands.luau`. `Tests/Clean.spec.luau` runs every command and what undoes it, which is `un<name>` unless you
tell it otherwise there, and fails when anything stays behind.

**A setting.** Add it to `Config.luau` with a comment and to `Server/Settings/Schema.luau`, whose header shows an entry.
That is all: it is checked, `Settings.Section.Name` has it, and the page shows it. `Tests/Settings.spec.luau` fails when
one of the two is missing or the defaults differ, and `Tests/SettingsLive.spec.luau` changes each of them once. A new
kind of value also needs a control in `Features/Settings/Client/Panel/GameSettings/Controls.luau`, or
`Tests/SettingsPage.spec.luau` fails. Use the field `Risk` when a change can hurt, `Caution` for something to know about
a value, `IsPublic` for text that others read, `Keywords` for what else people call it, and `Renamed` in that file when
a setting gets another name. When it does nothing as long as something else is set,
`Features/Settings/Server/Configure/Hints.luau` can say so next to it.

**Something that lasts.** Use `Effects.Start(player, name, apply)`. It is applied again after a respawn, cleaned up when
the player leaves. Other server scripts ask `API.HasEffect`, and effects on the player's own device read the attribute
`Keystone_<name>`, which only that device has. If it moves people, add it to `MOVING` in `Effects.luau`
and pass what it allows, or the anti-cheat puts them back. `Tests/AntiCheat.spec.luau` runs every command with all checks on.

**Something on the player's own device**, such as movement or the camera. Add `Client/Effects/<Name>.luau` to the feature and
run `scripts/parts.luau`. It returns
`function(params)` that starts it and returns a function that stops it, and start it with `Effects.StartOnClient`. There
is no request for a client to start one.

**A sound.** Add it to `Shared/SoundList.luau`, which has the ID, volume and distances of each, and to the table in
[SOUNDS.md](SOUNDS.md). Only use sounds by Roblox and its partners: those of others don't play in every experience.
On a device, `Client/Sounds.luau` plays it by its name, once with `Play` or until it is stopped with `Loop`. From a
command, `Sounds.At` and `Sounds.On` in `Server/Services/Sounds.luau` play it for everyone near. How many play at once
is decided when they start, so many can be planned ahead. Everything has to work as well without a sound, because it can
be turned off, replaced, or taken out of the Creator Store. `Tests/Sounds.spec.luau` checks when and where they play; how
they sound has to be heard in Studio.

**A show for everyone**, such as `;nuke`, `;tornado`, `;meteors`, `;volcano`, `;earthquake`, `;flood`, `;tsunami`, `;avalanche`, `;blackhole` or `;boss`. The server decides everything that matters and sends one
message with a place, a server time and a seed. The effect works out every frame from the shared clock, so
all devices show the same and whoever joins late sees the right moment. What both sides have to know, such as when a
tornado is where, is in `Shared/<Name>Timeline.luau`. Tell late players from `Players.PlayerAdded`. `Services/Ground`
finds ground and says whether someone can be thrown somewhere, and `Services/Harm` who may be hurt. `Services/Blast`
pushes people away from an explosion, and `Features/Tornado/Server/Whirl` is what a tornado does to them.
`Client/Effects/Disaster` has textures, fire by its heat, parts that nothing can feel, and `Vanish`, which lets a whole
show fade when it is stopped. Leave the light, haze and clouds of the game alone, as the tornado does, or go through
`Disaster/Daylight` as the next ones do.

**The giant of `;boss`** does one thing after another, and only which one is sent: an act with a kind, a place, a direction and a time.
`Features/Boss/Shared/BossTimeline` says where it stands during that, where the marks are and whom they hit,
`Features/Boss/Shared/BossPoses` how it holds its limbs, and `Features/Boss/Shared/BossBody` what of its body a ray
hits. The server and every device work out the same from these. The server only has boxes that nobody sees, for tools of
the experience, and draws nothing.

- `Features/Boss/Server/Boss` runs a fight. `Mind` decides what it does next, `Field` finds places where it fits and
  whether a way is free, `Blows` hits people, `Fighters` has their health, tries and who kneels, `Minions` its small
  bots, and `Blaster` the tool of everybody in it.
- An attack is a kind in the timeline with its marks, its poses, an idea in `Mind` with what has to be so for it, and what it looks like in
  `Effects/Boss/Blows`. `FairPace` keeps every warning long enough to walk out of it at the speed that people have in the
  experience, whatever the difficulty is.
- When something interrupts an attack, `Timeline.GoesOn` says for the server and for devices whether its marks still count: rocks in the
  air and a ring on its way do, a blow that hasn't landed doesn't.
- A shot counts where the giant was for the one who fired it, up to 0.3 seconds back, and reaches less far than the giant sees people.
- Whoever leaves and comes back during a fight has the same health, tries and state as before.
- Nobody loses health of the experience. `Fighters.Hit` takes health of the fight, and nobody whom `Harm.IsProtected` protects.
- Whoever ranks as high as the one who started it is asked first, and nobody who is invisible is in any list.

**Something that shakes the screen.** Everything goes through `Client/Shake`, so that all of it together has one ceiling, one
setting and one way to put the camera back. Never move the camera yourself.

- A single blow, such as an explosion or something that lands, is a line in `Hits` in `Shake/Kinds.luau` and
  `Shake.Hit("Name", { Place = place })`. It gets weaker with the distance and comes when its sound does.
- What goes on for a while, such as an earthquake, a wave that rolls in or a black hole, is a line in `Rumbles` there, or one of
  the two that exist, and `local rumble = Shake.Rumble(scope, "Roll")`. Call `rumble(strength)` every frame. It ends with
  the scope.
- When only the server knows that something happened, `ScreenShake.At("Explosion", place)` in `Server/Services` tells those who
  are near.
- Keep what lasts for minutes too weak to notice, or leave it out.

`Shake/Mix.luau` adds everything up, and is the only place with the limits: 2 degrees, 0.4 studs and 45 degrees per second, and
less of all that when it stays strong for more than a moment. `Shake/View.luau` turns the camera right before a picture is
painted, and back right after it. So tools, clicks and camera scripts never find it shaken, and it is bound to nothing while
nothing shakes. Reduced motion, VR, the free camera, replays and the setting of the player turn it off. Test it with
`Tests/ShakeWatch.luau`, since a test that looks at the camera between two frames sees nothing of it.

**The mountain of `;volcano`** follows from `Features/Volcano/Shared/VolcanoShape.luau` and a seed. No part of it is on
the server. Its slope is solid only on each player's own device, which simulates their character, so everyone stands on
what they see and nothing has to be sent while it grows. `Features/Volcano/Server/Mountain` works out from the same
shape where people are on it, tells Keystone's anti-cheat that they may be up there, puts whoever got inside on top, and
lets lava burn. NPCs and things that the server simulates don't notice the mountain. It looks for level ground without
spawns and houses, and takes a smaller volcano when there is no room.

**The jolts of `;earthquake`** are planned in `Features/Earthquake/Shared/QuakeTimeline.luau` from the strength and the
seed. Each runs over the map from the middle like a ring, so the camera shakes, dust rises and people stumble when it
gets to them, on every device and on the server. `Features/Earthquake/Server/Tremor` lets loose things hop and puts back
what ended up elsewhere, and never touches anything that is anchored, so an owner can use it on any map. It remembers
more things than it lets hop, since those can knock over others, and gives up what somebody picks up or a script puts
elsewhere. Nobody is pushed towards an edge. The ground can't be cut open. Its cracks lie on top of it, between slabs in
its own color that stand up, and are found by rays on each device, see `Effects/Earthquake/Crack`. `Services/Stumble`
makes somebody fall over or stagger, for this and for `;trip`.

**The black hole of `;blackhole`** bends light by calculation, not by refraction, which Roblox has only for glass and which
phones leave out. `Effects/Blackhole/Lens` says where the camera sees a place that is behind it. The disk is made of
ribbons whose joints are put there, in one part that always faces the camera, so nothing has to be worked out again while
somebody walks around it, and the gas runs by moving textures. The disk is always seen from a little above, also from below,
as nobody would know it otherwise. `Features/Blackhole/Server/Maw` decides who is pulled in: only people below the role
of whoever started it, and nobody who is protected, sits, is held or has a wall or roof over them. It says when somebody
gets to the edge, and each device draws how they are stretched while the server takes them to a spawn. Loose things fly
by their velocity without colliding, wait in the black, and are put back during the flash. `Services/Loose` finds those
and notices what others have taken, for this and for `;earthquake`.

**Shows in the sky**, `;eclipse`, `;aurora` and `;sandstorm`, change the light, which is where shows can break a game.

- `Disaster/Daylight` is the only one that does. Each show tells it every frame what it wants, such as a fifth of the sunlight, a
  time of day or a thicker haze. It puts the wishes of all of them together, works them out from what the game has at that
  moment and holds the result with `Lens/Keep`. So commands and scripts can change the light in the middle of a show, two shows
  can overlap, and in the end everything is what the game wants by then. Shows are held beneath what players do on their own
  screens: `Keep.new(scope, true)`. The nuke holds the haze and the clouds in the same way.
- `Disaster/Dome` is a sky of our own in front of the game's, so a show looks the same with every `Sky`. It is a tent of beams,
  and every ray from the camera goes through it once, which is one screen of overdraw. The eclipse and the night of the aurora
  use one. The sandstorm has two or three small ones around the camera, one behind the other, because Roblox's haze isn't
  thick enough.
- `Sandstorm/Wall` is made of up to 400 opaque balls that turn over and swell out of it, with soft smoke on them. Particles alone
  look like popcorn where they are dense enough to hide the sky, and cost a phone many screens of overdraw. The balls cost none,
  and get their light and shade from the game's own sun, by day and by night. They move with one `BulkMoveTo` a frame, and are gone
  once the front has passed. The closer it gets, the less smoke there is, since each cloud then covers more of the screen, and the
  dust that runs ahead of it, the last shell of `Sandstorm/Air`, takes over.
- A beam blends with a bright sky before the picture is made darker again, so something dark in front of the sky has to be
  all opaque.
- `Services/Spectacle` runs one on the server: who sees it, late joiners, a soft end. `Disaster/Play` does the same on a device.
  `Spectacle.ClockSet` tells when a command sets the time of day: `;day` ends an aurora and `;night` an eclipse.
- `Features/Skies/Server/Wonders` says where there is something to see. Bots look there.
- The time of day is only held on devices. The server works out which one from its own `Lighting` and sends it, so that all see
  the same.

The wind of a sandstorm is `Features/Sandstorm/Server/Sand`. It and the tornado push with `Services/Gust`, as the
effects `Gale` and `Wind`, which the anti-cheat knows. Whoever stands still in a gale isn't pushed: their device turns
the push off, so nobody drifts off an edge while they are away. `Effects/Sandstorm/Bend` turns joints of people near the
camera after the animations of a frame, and gives them back.

**The water of `;flood`** is no terrain and is on no server: `Shared/Surge/FloodTimeline.luau` says for any place and
time how high it stands, how it slopes and how fast it runs, and each device lays pieces of water on that around its
camera. So the size of the map doesn't matter.

**What rolls over a map and takes people along**, which `;tsunami`, `;avalanche` and `;flood` do, is a `Shared/Surge`: a table of
functions that say when the front is where, how high and fast everything is there, and whether it is snow. Each has a
timeline that makes one from the few numbers that the server chose, and all that carries people, draws water or helps bots only
asks that. So a new one needs a timeline, a look, and no code for people. Something new that swims or floats should ask it too.

- `Shared/Surge/FrontRun` lets a front come at one speed and stop evenly, and says when it was anywhere.
- `Services/Surge/Surges` runs one at a time, since two of them would pull at the same people. It tells everyone, also
  who joins late, and ends it. `Services/Surge/Land` finds where the sea is and where a slope is, by rays, once when the
  command is used.
- `Effects/Surge/Show` plays one from parts, such as `Wave`, `Swim` or `Debris`, that take what they need from the surge.
  `Effects/Tsunami` and `Effects/Avalanche` reuse those and add their own.
- The avalanche runs on the ground of the map. The server looks how high that is along its way and sends the list, so every
  device lays the snow and moves people on the same ground. It has two sides, and whoever is beside it isn't touched. Nobody
  below a roof that it runs over is in it either, which `Surge.over` and `FloodCourse.isCovered` say. Snow only holds somebody
  who has ground below them, so nobody hangs in the air where the map ends.
- `Effects/Surge/Buried` counts how far somebody has dug themselves out of the snow. The device alone decides that, and
  nothing is gained by cheating there: whoever is out just stands in the snow.

**What the water does to people** is decided by modules that devices and the server share, so that what somebody feels and
what it costs them fit together. `Shared/Surge/FloodBody` has the rules: running water takes the feet away by depth
times speed, the wave hits like a car at its foot and only splashes half way up, and air lasts for 15 seconds.
`Shared/Surge/FloodCourse` lets water run around whatever stands in it, with rays, and says how calm it is behind
something. `Shared/Surge/FloodTumble` turns a body over. `Shared/Surge/FloodHolders` says who is left alone, because
something else holds or moves them. Whoever isn't moved by the water must not be hurt for staying where they are, so
both sides ask it. A new effect that holds or moves a character belongs into its list.

- On devices `Effects/Surge/Swim` moves the player's own character: they wade, are tumbled, swim, or lie there. `Carry`
  holds the constraints and humanoid states for that and gives everything back, also in the middle of it when something
  of `FloodHolders` begins. Whole bodies are turned, and joints are left alone, so it is the same for every kind of
  avatar. On touch screens jumping is never switched off, since Roblox takes the button away then and nobody could swim
  up.
- `Services/Surge/WaterPeople` decides what that costs. It believes nothing that a device says: it looks at where people
  are and get to, and casts its own rays. Whoever doesn't let the water take them is hit by what drifts in it, so a
  changed device gains nothing. It tells the anti-cheat how fast the water is right there and who is in it, and puts
  whoever has no ground below them, or no way out, back to where they last stood. Below a ceiling there is always some
  air left, so nobody drowns only because they were indoors.
- `Services/Surge/WaterCopies` does the same to clones and bots, a few of them in every step.

`Effects/Surge/Reel` tilts the view while somebody is tumbled. It is the one thing in a flood that turns the camera
itself, since that is far more than shaking may do, and it is still wherever `Client/Shake` is. `Breath` shows the air.
`Tests/FloodMap` moves bodies by the constraints on them, as far as that can be told without Roblox.

**Smoke behind something that flies** must not look like a row of balls. An emitter on the thing itself leaves its puffs at even
distances. Those of meteors and lava bombs come out of a long, unseen part behind it instead, called `Wake`, at random places
in it. Puffs are wider than the way from one to the next, faint, and the fewer a device draws the larger they are.
`Tests/Meteors.spec.luau` and `Tests/Volcano.spec.luau` measure that. Everything that lights up at once in these shows asks
`Flashes.Claim` first, and has a dim way to happen without it.

The lightning of `;storm` goes on without an end, so `Shared/LightningTimeline.luau` plans it a minute at a time, each
from the seed and the number of that minute. Whoever joins after hours needs only that one. The storm is around the
middle of where people are, and it repeats every `REPEAT` studs, so someone far from everybody has lightning as well.
It is also what keeps it from becoming a strobe: flashes never overlap, and strokes have a gap that allows three in a
second at most. A change there has to keep that, and `Tests/Lightning.spec.luau` measures it. Other shows have flashes
of their own, each within the same limit but not all together. So lightning doesn't flash while one of those in
`FLASHING` in `Effects/Lightning/Flashes.luau` runs, and a new show with flashes belongs there. The lights of a disco don't
turn while there are fireworks or a nuke, see `Effects/Disco.luau`. Devices find out by
themselves what a bolt strikes, away from every character, so a place can differ where the map is still streaming in.

**Bolts that somebody calls**, with `;smite` or the staff of `;lightningtool`. Both go through
`Features/Lightning/Server/Strikes`, and `Features/Lightning/Client/Effects/Strike` draws them with the modules of the
storm. There the server says where each one strikes, because people can be hurt.

- Bolts fall in volleys of up to 8 that share every stroke, so a volley is one flash. All volleys of the server are
  in one line with a gap between them, see `Features/Lightning/Shared/StrikeTimeline.luau`. That allows three rises of
  light in a second, however many people have a staff. On each device `Flashes` counts what is seen of the storm and of
  these bolts together: the storm stays dark around them, and a stroke that would be one too many is left out.
  **Anything new that flashes at any moment asks `Flashes.Claim` first**, and `Tests/LightningTool.spec.luau` measures
  it.
- Every device hears of a bolt 0.45 seconds before it strikes. One that is meant for somebody follows them on the way
  down as each device sees them, and the server hurts whoever it was meant for. A bolt joins a volley until 0.6 seconds
  before that strikes. A device that hears of one while its volley is on the way down already draws it too, more simply.

**Tools with a power**: the lightning staff, the gravity gun, the freeze ray, the rocket launcher, the
portal gun, the grapple hook and the hoverboard. What they share is
in `Services/PowerTools`, and `Services/ToolCommands` makes the two commands of each. A new one needs its model
(`Services/ToolModel`), what happens when it is used, and a show.

- They have no remote and no script. The holder's device sends the ray that it aims along as a request of its own, which
  doesn't exist for anyone without the tool. `PowerTools` checks that they hold the very tool that they were given, how
  far away their camera is and how long ago the last use was. `Services/Aim` casts the ray itself.
- A tool acts for whoever gave it: it does something only to people below them, and goes away when they may not use the
  command any more. After they have left it is only a show, until they are back and their role is known. `;refresh` puts
  tools nowhere for a moment, so a tool only ends after half a minute there, or when it is destroyed.
- What everyone sees of them goes on for as long as somebody holds one, and half a minute longer. `Services/Audience`
  tells devices of it, and those of late players too. `Features/Gadgets/Shared/ToolShows.luau` has what is sent and the
  times that both sides need. Lists in there are arrays: a table whose keys are numbers with gaps doesn't get through a
  remote.
- Two of them hold people. Whoever gets free of one can't be held by any for half of the time that it took, 3 to 10
  seconds, so several holders can't take turns (`PowerTools.NoteFreed`).
- **The gravity gun** pulls with an `AlignPosition`. Before that it looks at everything that hangs on a part, by welds and
  constraints, and refuses when somebody sits in it, wears it or holds it, and when somebody stands on it whom it couldn't
  carry. It lets go when that changes. Nothing gets nearer to its holder than its size allows,
  or they could lift themselves. Parts belong to the server meanwhile and for 5 seconds after, so no
  device can move them another way. People simulate themselves, so for them it is the effect `Carry`, which says how
  fast and how high they can get. `Services/Landing` protects them until they stand again, and puts back whoever has no
  ground below them.
- **The freeze ray** holds people with `Hold` for as long as the effect `Ice` lasts. The ice is only drawn, and only moved
  while it grows or cracks.
- **A rocket** flies in a straight line with one speed, so its start is all that devices need. The server looks a quarter
  of a second ahead and says where it goes off before it gets there. `Services/Blast` pushes people, as for the nuke.
- **What people get around with** is the jetpack, the hoverboard, the grapple hook and portals. The holder's own device
  moves their character, by a `LinearVelocity` in `Features/Gadgets/Client/Effects/Ride/Body`, so there is no delay. How
  each flies, rides and swings is in `Features/Gadgets/Shared/Jetpack`, `Features/Gadgets/Shared/Hoverboard`,
  `Features/Gadgets/Shared/Grapple` and `Features/Gadgets/Shared/Portals`: numbers in, numbers out. The device steps
  them, and the server takes from the same file what is possible and gives exactly that to the anti-cheat as an effect
  with limits. Whoever changes a speed there changes both. [ANTICHEAT.md](ANTICHEAT.md#gadgets-that-move-people) has the
  numbers.
- Several of them, the flood and a fling can move one body. `Features/Gadgets/Client/Effects/Ride/Own` is where those on
  one device know of each other: the board leaves a hanging rope alone, a jetpack takes over from a rope that let go,
  and so on. `Shared/Surge/FloodHolders` says which of them the flood leaves alone.
- What everyone sees of them is `Jets`, `Boards`, `Ropes` and `Portals`, one show for all holders. Others work out from
  how somebody moves how bright their jets burn, so nothing is sent while they fly.
- **The grapple hook** asks with `hook` where it may hold on. The server casts the ray, checks the length, and tells
  everyone. It holds what is anchored. Something small and loose, or a bot, comes along instead, moved by the server.
- **Portals** are placed by the server with `portal` (`Features/Gadgets/Server/Portals`). It looks at the middle and
  twelve places of the edge, and moves the oval by up to 5 studs until all of it lies on something flat, firm and
  anchored. A body has to be able to get there in a straight line, it needs room and ground on the other side, and
  nothing on the way may look like a door that a script watches. A pair closes when its owner goes through such a door
  or a wall, is moved elsewhere, or loses the gun. Who goes through moves on their own device at once. The server sees
  who is on the way into one, and allows exactly that jump and the speed that they really have. The device doesn't let
  its player in while something stands in the way on the other side, or when they are too large for it. Whoever a portal
  throws off the map is put back to where they last stood. Bots, copies, rockets and loose things are moved by the
  server, and wait longer each time that they go through.
- **What is seen in a portal** isn't a `ViewportFrame`: that would need a second copy of all that is on the other side,
  and it has no terrain, sky or shadows. `Features/Gadgets/Client/Effects/Portals/Through` casts 24 to 96 rays, by tier,
  up to 12 times per second for each portal that is near and in view, never for two in one frame. They go the way that
  the eyes look, and `Hole` paints the colors that they hit as a soft picture, as through frosted glass. While only one
  of the two is there, or from far away, it is a dark swirl.
- **The dancing copies of `;clone`** are in `Services/Copies`, which knows them by who made them and not by their
  names. The gravity gun, the freeze ray, the rocket launcher, the lightning staff, the nuke and the tornado reach
  them through it. `;smite` doesn't, since it strikes chosen players and nobody else. Copies never collide, and rays
  pass through them, also those of the game, so `Aim.FindBody` or `Copies.Find` says whether one is in the way. While
  one flies the server works out its way in front of walls and over ground, and constraints move it there. That costs
  nothing while it stands. Without health it falls apart, and off the map it is gone. A tool does nothing to one whose
  maker ranked above whoever gave the tool. **The game's own NPCs are never touched**, because they can be shops,
  bosses or part of a quest. A new command that hurts or throws whoever is near goes through `Copies.GetAll` as well,
  with `Copies.Hurt` or `Copies.Push`.
- **R6 and R15.** `Services/Bodies` says which kind of body belongs into an experience, for whatever looks like nobody in
  particular: that of most people who are there, then that of a `StarterCharacter`, then the last one seen. Scripts can't
  read the setting itself. Whoever makes a body goes through `Copies.Build` or asks `Bodies.Kind`, and never names a kind.
  Roblox knows how an R15 body looks and gives it out as a `HumanoidDescription`. For R6 that is often blank, as soon as
  a script has dressed somebody, so `Bodies.CopyOld` copies them part by part. It leaves out what effects have changed:
  `Looks` tells it with `Bodies.Explain`, and something else that puts parts on people for a while calls `Bodies.Skip`.
  `;become` keeps such a copy, and `Bodies.Dress` puts everything back. R6 bodies have no values to stretch them by, so
  `Features/Looks/Server/Stretch` changes the parts and their joints, and for `;headsize` the mesh of the head. Roblox
  remembers the first size of a body when it scales it, so whoever scales a player calls `Bodies.ScaleTo`, which takes
  the stretch off meanwhile. The giant of `;boss` has one set of poses for both kinds: `BossOldBody` lays six parts along
  a frame of fifteen that nobody sees, and a leg that is too long for a crouch goes up into the torso. Roblox
  colors an R6 body after its `BodyColors` whenever these come in or change, so whoever sets both does those first and
  the parts last.
- **Clones stay**, so they belong to the server and to nobody in it: `Features/Clones/Server/Clones` makes them, counts
  them against `Config.Limits.Clones` and ends them, whether whoever was copied is still here or not. They are no effect
  of a player, and `;refresh` or `;clearfx` leaves them alone. `Features/Clones/Server/Formation` finds their places on
  the ground, each one reached from another without a wall or a gap between them, and `Services/Crowd` has what is the
  same for anything that puts several bodies into the world: dividing few places, who may clear what somebody above them
  made, and an argument for people who may have left. They come a few hundredths of a second after each other. That
  keeps a frame short, and so they don't all dance in the same step.
- `Tests/PowerTools.spec.luau` tests all three. The harness has no physics, so how a carried thing swings and how far
  somebody flies has to be tried in Roblox.

**Games**: hide and seek, tag, races and zombies. `Features/Games/Server/Games` is what they share: the invitation, the
start, the clock, the rows of the scoreboard, the field, the end and going back. A game is a table of `Rules`, see
`Games/Round.luau`, and only says who is what and what happens at each step. There is one round at a time in a server.

- The state of a round is a `View`, see `Features/Games/Shared/GameTypes.luau`. It is the params of the effect `Game`,
  so whoever comes late gets all of it, and everybody else only what changed. Who hides where is never in it, but for
  hints.
- Nothing is asked of devices but `find`, the ray of a seeker's click. `Games/Track.luau` keeps where each player was for
  the last half second, so a tag counts by what the one who chases saw. That goes back by their ping and never by more than
  `MOST_LAG`. Walls count, and whoever was suddenly somewhere else can't tag for a moment.
- A checkpoint counts when the way between two looks goes through it, in order. Whoever jumps goes back to the last one,
  unless they stood still long enough before that for it to be a connection that hung.
- `Travel.Sent` fires when a command moves somebody. That takes them out of a race, and out of the other games when it is out
  of the field, so a game never undoes what staff do. **Another way to move people that doesn't use Travel has to fire it.**
- `MayReturn` in the rules says whether somebody who left can come back, which must not get them out of being it or frozen.
- `UNFAIR` and `SEES` in `Games/init.luau` list the effects that nobody can play with. **A new effect that helps to move or
  to see belongs there.**
- People are moved with `Characters.Teleport` and held with the effect `GameHold`, which the anti-cheat knows. It isn't
  told anything else, and watches as always.
- **Zombies** are bots in a `Troop`, see below. In `Games/Zombies`, `init` has the rules and decides by place who is caught,
  `Hunt` moves the zombies, `Rise` finds where they come out of the ground, and `Heap` is how they climb on each other when no
  way leads to somebody. A route only counts when it ends at the person: PathfindingService also gives ways to the nearest
  place that it knows. Grabbing somebody through a wall doesn't count either. Whoever moves about on a roof gets some who rise
  up there, and who gets past all of that is told to move, and turned if they don't.
- The time of a touch goes down slowly between two touches, and somebody who jumps counts as standing below. Otherwise
  jumping on the spot or flickering away would be enough.
- `Features/Games/Server/Undead` gives somebody who was caught the look, as a layer of `Looks`, and
  `Features/Games/Client/Effects/Shamble` the walk. Nothing of it is in their character for good, so whatever else
  changes their look meanwhile is still right afterwards.
- Seekers are blind only on their own screen while the others hide. Somebody who changes their client can look, as they
  could see through walls in any game.

**The camera of a player**, for `;film`, `;playfilm`, `;photo` and `;freecam`. `Services/Cameras` sees to it that one thing at
a time has it. **Something new that takes the camera calls `Cameras.Register` and `Cameras.Take`.** On the device everything
is made of the parts in `Client/Effects/Lens`:

- `FreeCamera` flies, `Reel` plays a film, and `Curtain` takes the interface away.
- `Keep` holds properties, such as the zoom or the time of day, and puts them back. Whoever holds one last decides, and what
  others set meanwhile counts in the end. **Never hold a property in another way**: two that change it back would never end.
  Effects that change one of these for good and put it back later, such as the zoom of `;fov`, use `Keep.GetReal` and
  `Keep.SetReal`.
- `Unseen` tells who hides. The server turns the names of staff who hide off. If a name is already held off on a device then,
  nothing tells the device, so whatever holds names, signs or lights of people gives `Keep` a function from there.
- `Careful` starts an effect in a scope, so that one that fails halfway leaves nothing behind.

`Features/Films/Shared/FilmPath` is the flight as plain numbers. The curve goes through all points, and each part of it
is measured, so the speed is even or changes without jerks. Directions are turned along with their neighbors and take
the short way. Where the way itself has a sharp corner, such as there and back, the camera slows down for it, also with
an even speed. The server uses it to check what is saved and how long a film takes.

- A device sends points when a film is saved, whom it wants to follow, and which areas it is about to see. The last is
  limited to a dozen areas at a time, and only for whoever has `;film` open.
- Viewers of a film and staff in photo mode are held and protected by the effect `Refuge`. The anti-cheat and everything that
  moves people know it from its name. The server ends a film by itself if a device doesn't say that it is over.
- Photo mode stops nothing but copies: each character that can be seen is copied as it stands, and the real one is hidden
  through `LocalTransparencyModifier`. So nothing has to be put back on the characters themselves.
- Who may be hidden is decided before: whoever can't be seen isn't copied. Players have a limit that is measured with a ball
  on the way from their character, so the camera can't get through walls. It is kept on the device. Somebody who changes
  their client can fly the camera anywhere, as in any game, and gets nothing from here that they didn't have.
- With `Photo.Safe`, `Photos` refuses whoever was just hurt or is falling, since it would be a way out of a fight.

**Bots that walk around**, with `;bot`. `Features/Bots/Server/Bots` owns them, up to `Limits.Bots` in a server, which is
1000 unless a server says something else and can be 3000. They touch and block nobody, use nothing of the game, and stay
until `;clearbots` or for a time, also when their maker leaves. No effect belongs to them, so `;refresh` leaves them
alone. Staff can't take away what a higher role made.

A bot is no model on the server, only numbers. Ten times a second `Sender` packs where they are into buffers for
`Features/Bots/Client/Effects/Horde`, which draws them: each player gets those nearby often and those far away seldom,
and all within 500 studs. From about the 1000th on they are told of every few seconds, with a share of the bytes of
their own. That is around the character, or around the camera while that is somewhere else: `Horde/Focus` says where. A
device stops a walker soon after the last word about it, so whoever comes into another tile is told of at once, also far
away. `Features/Bots/Shared/HordeWire` says what is in there. To every tool and disaster a bot is a copy like those of
`;clone`, but a light one: `Services/Copies` moves, throws and breaks it without parts. Only what holds one, such as the
gravity gun or ice, asks `Copies.Hold` for a real body, and that is gone when nobody needs it any more. So don't look
for bots in Workspace, and take where they are from `Copies.PlaceOf`.

On a device every bot is its own avatar at every distance, with its shape, clothes, hair and hats. Only how much of it moves
and how it is made differs. `Rig` and `Figure` make the simpler bodies from the avatar's model, and `Levels` says who gets which:

| | What it is |
| --- | --- |
| full | the avatar with an `Animator`, a shadow and its tag |
| near | all parts of the avatar, whose joints a script moves |
| far | without tiny things that it wears, and hands and feet stay stiff. Hair, hats, glasses and clothes always stay |
| doll | also without small things, and elbows and knees stay stiff. An avatar made of blocks gets one block for each limb, with its shirt and pants |
| figure | one part for the trunk, the head, each arm and each leg, with the hair, hats and wings. No joints, and a Humanoid only for clothes. For everybody who gets nothing better |

- Every bot that a device knows is drawn, always. There is a limit for all of these but figures. So a slow device takes away how
  many are drawn well, and how smoothly the far ones move, but never whether somebody is there.
- A figure has no colors that are made up. Scripts can't read the colors of a shirt, so a figure with clothes wears them and costs
  a draw call or so, as a doll does. What it saves then are parts, joints and time. One without clothes shares its draw calls with
  all others. No figure can look like an avatar in layered clothes, or one with a picture and clothes on its body. Those are dolls
  at least, however many there are, so a thousand people in layered clothes cost more than a thousand soldiers. Until such a doll
  is made, a figure in gray clothes stands there.
- What a bot is drawn with can be destroyed by the game, and a real body can be streamed out, or lose its parts to that. The device
  looks for both and draws the bot again.

- The tables in `Levels` say from how many pixels of height on a body gets each of these, and how many there can be, by step
  of detail and separately for phones. They are guesses until somebody measures on real devices, and the only numbers to
  change for that. When a game gets slow, or scripts take too long, there are fewer of the better ones and more figures. Few but even frames
  count as slow too, when there were many more before.
- One moves more often the larger it looks, so that all go in steps of about the same size on the screen.
- No body changes its colour, transparency, parts or parent once it is there, also not when it falls apart, and a new one waits
  for a moment before it is shown, unless it is a figure without clothes. Roblox puts a body with clothes together again after each such change, which costs the most and can make it flicker.
- A body that takes over comes from far away, and Roblox may not draw it in the frame in which it arrives. So the old one stays in
  the same place for another quarter of a second and at least five frames, also when a real body of the server takes over. Never
  hide one in the moment in which another one is shown. `Levels` keeps everybody in the level that they have for as long as it can,
  so that few change at once.
- `Clips` finds out what the avatar's animations do with each joint: one hidden body plays each of them once. All
  bodies without an `Animator` take their poses from there. So they walk about like those near by, and `Act` keeps the place in
  their steps when they change into another body. The sketches in `Walk` stand in until that is done.
- To see what it costs, press Ctrl+F6 in the game and look for `KeystoneBots` in the MicroProfiler, and for
  `updateInvalidatedFastClusters`, which is Roblox putting bodies together. Shift+F2 shows draw calls and triangles.

- **`Mind`** decides what one does next: walk somewhere, stand around, greet somebody and walk along, stand with another
  bot, sit on a free seat, dance, or run from something. It only gets to know players who can be seen. Anything else
  would tell where somebody invisible is, so don't give it a list of all players.
- **`Pack`** gives everybody who follows somebody a place of their own, in a disc that the leader pulls along as if on a
  rope. It doesn't turn with the leader, so nobody has to run around when the leader looks somewhere else. `Crew` has
  the numbers of it.
- **`Places`** knows the ground: where walls, edges, doors, spawns, water and pads are. Something called lava or the
  like, and parts that wait for a touch, are avoided until a player has stood unhurt on one that looks the same for some
  seconds. Where there is no good place, such as on the small platforms of an obby, one that can be stood on has to do.
- **`Routes`** is the only one that asks PathfindingService. Whoever sees a free straight way to their place needs none.
  All others ask for a way of their own, those near players first, but waiting counts too. How many it asks for in a
  second follows from how long the answers take: more as long as they come within 0.15 s, half as many when they take
  over 0.25 s or fail. Labels of the game's `PathfindingModifier`s count, and places behind a `PathfindingLink` are left
  out.
- **`Joins`** puts somebody onto a way that has just come, where they are by now. Nobody waits for an answer or goes
  back to where they were when they asked.
- **`Lanes`** lets a group pass corners side by side. Ways from Roblox lead everybody close around the corner, so each
  passes it as far beside that as their lane is, as wide as there is room. In a door all lanes are one.
- **`Apart`** knows who is near whom. Whoever walks behind others goes no faster than they do, so there is a queue in
  front of a door and not a heap, and those side by side push each other apart, never into a wall or off an edge.
- **`Legs`** goes along a way. Near players it looks down in every step, and ahead as far as it doesn't know yet, and
  farther away seldom. Rays miss corners, so a sphere as wide as its hips goes along the way too. Next to walls a
  narrower one follows, because Roblox leaves out what a sphere touches at first. When nothing helps it says "stuck",
  and `Mind` tries another way, then another goal. One that can't get anywhere for long is put elsewhere.
- **`Rays`** counts every ray of all that: at most 350 in a frame, and up to 250 more while new bots look for their
  places. New code for bots casts rays through it only, and does without when there are none left. Disasters and tools
  that look at bots cast their own, which aren't in there.
- **Troops** are bots that something else leads: `Bots.Muster`, then `MakeLook` and `Enlist`, and `Disband` in the end.
  Whoever leads them gives `Think` and `Step`, which are called in the turn of each bot within the usual budget, and hears when
  one is gone. They aren't in the list of people that bots look like, have no tag, and don't come back by themselves. Everything
  else is the same: tools, disasters, `Limits.Bots` and `;clearbots`, after which `IsOver` says that there must be no new ones.
  Finding places needs `Bots.LendRays`. After it said no, bots leave some rays in the next frame.
  A look can have a gait, "undead" or "soldier". `Features/Bots/Client/Effects/Horde/Gaits` draws those on every level
  of detail, and adds no traffic: the same poses only look different.
- **`Features/Bots/Server/Army`** is the other troop, for `;army`. `Field` looks at the ground once, as a grid of
  heights, and after that soldiers need no rays. Those who fight stand still and swing until something changes, so
  nothing is sent about where they are. They keep room for their swords with `Bots/Apart`, which everybody who walks
  uses. The beaten who sit there aren't in it. A sword takes part of the 100 health that `Services/Copies` has for each
  bot, as every tool does. `Herald` tells people near the field how many are standing, for the banner of
  `Features/Bots/Client/Effects/Battle`. That goes below the bar of a game, which `Client/Effects/Overlay/Top` knows of.
- **`Features/Bots/Server/Blows`** shows how hurt the bots of a troop are. Whoever leads one opens a feed, says which
  looks have bars in which color, and passes on what `Troop.Hurt` tells: every tool and every script that takes health
  ends up there. Each blow is four bytes on the stream of `Features/Bots/Shared/HordeWire`, see
  `Features/Bots/Shared/BlowsWire`. Only those near a player are told to them, and packets may get lost, because
  everybody who is hurt is told again every two seconds. `Features/Bots/Client/Effects/Blows` has a fixed number of bars
  and labels and makes none in a fight. It learns where a bot is drawn from `Features/Bots/Client/Effects/Horde/Sight`,
  and nothing else outside of `Horde` should look into that.
- **`Looks`** has one model for each avatar, which devices draw their bots with. **`Poses`** knows Roblox's own
  animations and those of the avatar, and holds the tag of a real body.

All of it happens in ticks of a tenth of a second, whose work is spread over the frames, and every kind of work has its
own share of a frame, see `Bots.Budget`. It looks at the clock after every few bots, so it can take a little longer. With
too many bots they think and look less often instead of taking more of the frame. To see what they cost, start the
server's MicroProfiler (in the game press F9, open MicroProfiler and record the server, or press Ctrl+Alt+F6 in Studio)
and look for `KeystoneBots ways`, `KeystoneBots step`, `KeystoneBots send` and `KeystoneBots think`. All other scripts
are next to them, so that also shows whether something else is slow.

`Services/Dangers` tells bots what goes off where. A new command that hurts or throws whoever is near calls
`Dangers.Note` and they run from it, or to the side when it is given how far something long goes on. `Tests/BotMap.luau`
is a small map with everything that can be in the way, and `Tests/BotCourse.luau` a course for a thousand of them that
measures how wide they walk, who is too near to whom, and what a frame needs. `Tests/BotTools.spec.luau` lets disasters,
tools and a real client loose on hundreds. `BOT_MINUTES=10 lune run Tests/Bots.spec.luau minutes` lets 15 of them walk
around for longer than the usual test, and `BOT_CROWD=300 lune run Tests/BotCrowd.spec.luau` takes that many instead of
1000.

**Reports.** `Features/Reports/Server/Reports` keeps them, limits who can send how many, and decides who sees which:
staff with a higher role than whom it is about. The button sends the request `report` and the command calls the same
function, so both have the same limits and answers. An answer is the same for every reported player, or it would tell
who is staff, and doesn't count invisible staff. Nothing else may tell staff that they were reported: `IsDiscreet` in
the definition of a command keeps it out of the command log, the chat log and the Remote Spy, news about a report only
go to those who may see it, and numbers of reports and replays skip some, so that a missing one says nothing. A report
belongs to whoever took it, but a higher role can take it over. `Reports.Added` fires with every report for others that
want to pass it on, with text that is filtered already.

**Notes about players.** `Features/Notes/Server/Notes` decides who sees them: never the person, and only roles above
both the one that the person has now and the one that they had when it was written. Whoever may not have notes about
somebody gets the same answer whether there are any or not. All commands about them are `IsDiscreet`, and undoing one
isn't named in the log either. What is pinned about those who are here is kept in the server, and each member of staff
is told of what they may see. The text goes through the filter before it is saved and again once in each server that
shows it.

**Numbers of staff.** `Features/StaffStats/Server/StaffStats` is told by the commands what somebody did, which only
changes a table. What came together is added to one key of the person every few minutes, when they leave and when the
server closes, under a name that is saved with it: a data store can fail after it has saved something, and then the same
batch comes again. A median can't be added up over servers. So `StaffStats/Numbers` counts times by ranges and takes the
median from the sum. The key `staffstats` says whom there are numbers of, and somebody is in it before they have any, so
that no key is lost. Days are those of UTC and fall away after 30, and the key of somebody without any goes too.
`;eraseuser` has the other servers forget somebody as well, and `Undo.Forget` keeps ;undo from bringing back what was
deleted.

**Alerts in Discord.** `Alerts.Post(kind, data)` in `Features/Discord/Server/Alerts` is all that others call, and it
never yields or raises. [DISCORD.md](DISCORD.md) is about using it.

- `Kinds` has what can be posted, with its switch in `Config.Discord`. What commands do is posted by them, since they know who
  did it and have the filtered reason. `Sources` posts the rest, such as `Reports.Added` and `Score.Noted`. It leaves out
  reports about staff and their scores, which would tell them, and staff who arrive invisible.
- **The address is a password.** Only `Webhook` has it, gives it to nobody, and never repeats what Roblox or Discord say
  about a request, which can have it in it. `Config.Discord.Webhook` has no entry in the schema, or it would be sent to the
  page, and is taken out of the table when the module loads. The rule of `Discord.Secret` refuses what looks like an address,
  since the name of the secret is shown. Code that may run on the server can still get at the address, as DISCORD.md says.
  A secret can't be read, so it is asked once, without any data, whether a webhook answers there. Messages then go to
  `https://discord.com/api/v10/webhooks/` and what follows, never to an address as it was typed. The name of the secret can
  only be changed in `Config.luau`.
- `Message` builds the cards. `Escape` has to be used for everything that people typed, and `allowed_mentions` is empty in
  every message besides. It also leaves out what has nothing to see in it, because Discord refuses a whole message for one
  empty field.
- `Outbox` sends one message after another. It waits 2 seconds for more, then at least 4 between messages and as long as
  Discord says after a 429. It stops for good after a 401 or 404, until somebody sends a test, turns alerts on again or a
  new server starts, because Discord locks out servers that go on. Six tries when nothing answers, 80 alerts and 15 minutes
  at most, 12 seconds when the server closes. What it leaves out is counted and said. Turning alerts off drops what waits.
- The page asks with the action `discord` of the request `settings`, which only exists for creators. It gets a state and
  sentences. With `Test` it posts one message, at most every 5 seconds and not while Discord wants a pause.

**Reports in other servers.** `Features/Reports/Server/Calls` decides when a report calls staff of other servers and
brings them there. `Calls/Board` is the one list that all servers share, under a single key of a MemoryStore, so that
taking a report is one `UpdateAsync` that only one can win. `Bus` only says that the list changed: messages can get
lost, so servers with staff also look every two minutes. What is on the list is put into
`Features/Reports/Server/Reports` with a number of its own in each server, and the same rules decide there who sees it,
by the roles of that server. Nothing on the list is trusted: counts, lengths and ranges are checked, the text goes
through `Filter.Saved` again, and a place has to belong to the experience (`Server/Places`).

- **Joining.** The claim says that somebody comes, for 60 seconds. `Guests` on the same list says for 5 minutes to which
  server, for which report, and where they come from, also after `;joinplayer`. The server that they arrive in reads it by
  their user ID, and never from teleport data, which a device could change. It hides them as soon as it knows, before it asks
  the memory, since their character may appear any moment. `Bus.Ask` asks the other server whether the player is
  still there and whether there is room, and Roblox says where they are when not.
- **Which failures matter.** Without messages it takes up to two minutes longer. Without memory each server works by
  itself, and tries again after 5 seconds, then twice as long each time, up to 2 minutes. `Calls.GetProblem` tells `;doctor`.
- **Which reports have room.** A server has at most five. One that more players sent takes the place of the weakest that
  nobody looks at, so that made-up ones can't keep it out. The server that it is from still has what lost its place.

**Shared replays.** `Replay/Pack` writes each number as the difference to what the ones before make likely, and Zstandard does
the rest. It yields between people. `Replay/Archive` puts the result under a random key, notes it in an order by what is given
up first, and last in the list of that player, so that nobody finds half of one. The rank is its time, and 3 hours more for a
report or 1 for a finding that counted. The level of each person and whether they were invisible travel along, and are applied
in the server of the viewer before anything goes to a device.

**What that costs.** Roblox's limits, looked up in December 2026: MemoryStores have 64 KB and 1.2 KB for each player of the
experience, 1,000 and 120 for each player requests a minute, 32 KB for one value, and 30,000 requests a minute for one sorted map.
Messages have 1 KB, and a minute allows 600 and 240 for each player from one server, and 400 and 200 for each server to all of
them. Keystone sends one to all every 2 seconds at most.

| Servers with 20 players | Reports: looking at the list | Replays kept | Limit of requests |
| --- | --- | --- | --- |
| 1 | 0.5 a minute | about 5 | 3,400 a minute |
| 100 | at most 50 a minute | about 150 | 241,000 a minute |
| 5,000 | at most 2,500 a minute | about 7,000 | 12 million a minute |

A report adds about three writes to the list, which has at most 28 KB and 40 reports. The rest is a number. After a message each
server with staff reads once in 5 seconds at most, so 500 such servers need up to 6,000 of the 15,000 reads that one key can
take in a minute. A shared replay takes about 6 requests, up to 12 more to make room, and at most 9 KB. If all 5,000 servers had one every minute,
that would be 1.8 million in 6 hours, about 10 GB, and there is room for 7,000. So a server that finds the memory full doesn't
try again for 5 minutes with what was only found.

**Replays.** `Features/Replays/Server/Replay/Recorder` looks at everyone 12 times a second and writes 34 bytes each time
into a ring of 27 seconds for each player. It takes samples of its own, because `Movement` looks only six times a second
and leaves out who isn't checked. `Features/Replays/Server/Replay` copies those seconds when `Score.Noted` says that
somebody got points, when a report comes in and when staff ask, and keeps a few of each in memory. Who may see one is
decided when it is sent and every 2 seconds while it plays, and people whom the viewer may not find are left out of it.
On the device `Features/Replays/Shared/ReplayTrack` works out what can be told from the samples, without drawing
anything: a sample says whether anything new came since the one before, so a pause followed by a leap ("gap") is
something else than a leap without one ("jump"). Standing still looks like a pause too, so a leap after it is only a
"jump" when it is further than they could walk. `Features/Replays/Client/Effects/Replay` draws it.

**An option with other spellings.** `Also` in an argument of type `option` maps what people may type as well to one of the
options, and `Words` says a few words about each, which completion and the panel show.

**Something that is saved about people.** Save the user ID of staff and never the name. Give `Store.Update` the user ID
when the key belongs to one person. Text that was saved goes through `Filter.Saved` before it is shown again. Then teach
`eraseuser` in `Features/Data/Server/Commands.luau` to delete it. For a setting that is a list of people, that is
`isPeople` in `Server/Settings/Document.luau`.

**Something that all servers share.** Keep this server's copy with `Mirror`: it reads again after a message and every few
minutes, since messages can get lost, and knows which of two answers is newer when they overtake each other. Save with its
`Update` and change what the transform gets, never the copy, which can be older. The transform can run again after a save
that Roblox reported as failed. `Store` notices when nobody else saved in between; what must never count twice needs an ID
of its own, as warnings have.

**Data for the panel.** `Queries.Define(name, { Permission = ..., Read = ... })`. A query never changes anything, and its
parameters are untrusted. Every action in the interface is a command.

**An add-on**, for something that not everyone wants. It is a ModuleScript in a folder called `Addons` inside Keystone, and
returns a table with `Start(replicated)`. `Loader.server.luau` calls that once when the server starts, with the folder
that everyone is about to get, whose name differs from server to server, and that call is all Keystone knows of add-ons.
`Start` has to return at once: put what
takes time into `task.spawn`. One that waits is reported, and players get Keystone without what it adds later. A client
script in it starts as soon as it arrives, so it has to wait for the modules next to it, as `Client/Main.client.luau`
does. Keep settings, client code and texts in the add-on, and put nothing into that folder when it is turned off.

**Something that every player picks for themselves**, such as a theme. `Choice.New(name, values)` in `Server/Services`
remembers and saves it. Send it with the catalog in `Server/Main.luau`, and add a command and a line in `eraseuser`.

**Another kind of request.** Don't. A second way in would need every check above again. Of the others there are, `code` only
takes reports from a device about code that the server sent there, and starts nothing. `settings` is apart because nobody
may get at it through a role.
