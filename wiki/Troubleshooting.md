![Troubleshooting](images/header-troubleshooting.svg)

This page answers what goes wrong most often, and explains the messages that Keystone writes.

- [The command bar and the panel](#the-command-bar-and-the-panel): [Nothing happens when I press `;` or `F4`](#nothing-happens-when-i-press--or-f4) · [It says that the command bar and the panel haven't reached my device](#it-says-that-the-command-bar-and-the-panel-havent-reached-my-device) · [Keystone's windows close by themselves](#keystones-windows-close-by-themselves) · [Commands in chat do nothing](#commands-in-chat-do-nothing)
- [Commands and roles](#commands-and-roles): [There is no command "..." you can use](#there-is-no-command--you-can-use) · [You can't do that to somebody](#you-cant-do-that-to-somebody) · [I took a role away, but they still have it](#i-took-a-role-away-but-they-still-have-it) · [I gave a role, but nothing changed](#i-gave-a-role-but-nothing-changed) · [`;give` doesn't find my tool](#give-doesnt-find-my-tool) · [My text wasn't sent](#my-text-wasnt-sent) · [You're doing that too fast](#youre-doing-that-too-fast)
- [Saving](#saving): [Roles, warnings or bans are gone after a test](#roles-warnings-or-bans-are-gone-after-a-test) · [I changed Config and nothing happened](#i-changed-config-and-nothing-happened) · [Everything that was saved is gone](#everything-that-was-saved-is-gone) · [I can't open the settings of the game](#i-cant-open-the-settings-of-the-game)
- [Moderation](#moderation): [A ban didn't work](#a-ban-didnt-work) · [Staff in other servers don't hear of reports](#staff-in-other-servers-dont-hear-of-reports) · [The chat log is empty](#the-chat-log-is-empty) · [Nothing arrives in Discord](#nothing-arrives-in-discord)
- [The anti-cheat](#the-anti-cheat): [It doesn't stop anyone](#it-doesnt-stop-anyone) · [It puts players back who did nothing wrong](#it-puts-players-back-who-did-nothing-wrong)
- [Looks and speed](#looks-and-speed): [Capes look like three flat strips](#capes-look-like-three-flat-strips) · [Windows aren't see-through like in Studio](#windows-arent-see-through-like-in-studio) · [The game is slow on phones](#the-game-is-slow-on-phones)
- [Lines in the output](#lines-in-the-output)
- [Still stuck?](#still-stuck)
- [What Keystone can't do](#what-keystone-cant-do)

## Look at these two things first

1. **Run `;doctor`.** You need to be Admin or higher for it. It looks at how your game is set up, and lists what it finds. Begin with the lines that say **To do**.
2. **Read the output.** Keystone writes what is wrong, in lines that begin with `[Keystone]`. In Studio, open the **Output** window. In the live game, press `F9` and choose the server's log. You have to be able to edit the game for that.

## The command bar and the panel

### Nothing happens when I press `;` or `F4`

- **Do you have a role?** Only people with a role have the bar and the panel. Type `;role` in chat to see yours.
- **Were the keys changed?** Look at **Keys** under **Settings**, **Just for you** in the panel, or in `Config.Interface`. On a phone or with a gamepad, use <img src="images/tile-command-bar.svg" align="absmiddle" alt="the command bar's icon, an arrow and a line"> and <img src="images/tile-panel.svg" align="absmiddle" alt="the panel's icon, a window with a sidebar"> at the right of the top bar.
- **Are you typing?** The keys do nothing while you write in chat or in another text box.
- **Is Keystone running?** If `;role` in chat does nothing either, look at the output. The folder `Keystone` has to be in **ServerScriptService**, with everything in it.
- **Does the output say that the folder isn't complete?** Then something didn't arrive. With Rojo, connect again and wait until it is done. Otherwise replace the folder with a new copy, and keep your `Config`. An error such as `could not resolve alias` has the same reason: the module `.config` is missing, which is right inside of the folder `Keystone`.

### It says that the command bar and the panel haven't reached my device

Keystone sends them only to staff. If they don't arrive within half a minute, or a script of your game removes them, it tries another way and says so in the output. If they still don't come:

1. Rejoin.
2. If that doesn't help, set `Config.Hidden = false` and publish. Everyone gets all parts from the start then. The server still checks every command.

Commands in chat work all the time.

### Keystone's windows close by themselves

A LocalScript in your game probably empties `PlayerGui`. Keystone makes its windows again, but less and less often if it goes on, and the [anti-cheat's](Anti-Cheat.md) scripts can't run on some devices then. Change your script so that it only removes what it made itself.

### Commands in chat do nothing

- They need the prefix in front, as in `;help`. It is `;` unless you changed it.
- `Config.ChatCommands` has to be `true`.

## Commands and roles

### There is no command "..." you can use

Either it is misspelled, or your role doesn't have it, or it is turned off in `Config.Commands` or on the Settings page. Keystone gives the same answer for all of these on purpose. `;help` shows what you can use, and [the command list](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md) shows which permission each one needs.

### You can't do that to somebody

They have the same role as you or a higher one. Commands only affect people with a lower one. In Studio everyone is an owner at first, so test players can't be moderated. [Roles and permissions](Roles-and-Permissions.md#try-your-roles) says how to test.

### I took a role away, but they still have it

They have it in another way too: from `Config`, the Settings page, a group or a game pass. `;removerole` says which. Take it away there.

### I gave a role, but nothing changed

- If they have a higher role already, that one counts.
- Did you use a name in `Config`? It has to be the user ID, which is a number.
- After a change of rank in a Roblox group it can take a few minutes. If it still isn't there, they should rejoin.

### `;give` doesn't find my tool

Keystone looks for tools in ServerStorage and ReplicatedStorage. Is yours somewhere else? Add the place to `Config.ToolFolders`. `;tools` lists all that it found.

### My text wasn't sent

Texts that others read go through Roblox's filter. Roblox also allows only one of them a minute from each person, whatever it is for. Keystone says how long you have to wait. This isn't a setting.

### You're doing that too fast

There is a limit for commands from one person: 12 at once, and then 3 a second. That is **Limits** on the Settings page.

## Saving

### Roles, warnings or bans are gone after a test

In Studio nothing is remembered, unless the game is published and **Enable Studio Access to API Services** is on, under Experience Settings, Security. In the published game everything is remembered.

### I changed Config and nothing happened

- Did you publish? Servers that were already running keep the old `Config` until they close.
- Was the same setting changed in the game? That wins. When a server starts, it writes which ones they are into the output. On the Settings page, **Put back** makes `Config` count again.
- Is there a line about it in the output? A value that can't be used is replaced by the usual one.
- Is it spelled right? Misspelled names are often not reported.

### Everything that was saved is gone

Look at `Config.DataStoreName`. If it was changed, Keystone looks for its data under another name. Put the old name back, which is `Keystone_v1` unless you had your own.

### I can't open the settings of the game

In **Settings** you only see how Keystone looks for you? Then the game isn't yours, or it belongs to a group that isn't yours. A role doesn't help. The owner can add you to `Config.InGameSettings.Users`.

## Moderation

### A ban didn't work

- **"Roblox did not accept the ban":** try again in a moment. If it keeps happening, turn on `BanningEnabled` in the properties of **Players** in Studio.
- **In Studio** Roblox doesn't enforce bans, and test players can't be banned.
- `;kick` only removes somebody from this server. They can come back. Use `;ban` to keep them out.

### Staff in other servers don't hear of reports

That only works in a published game with more than one server, not in Studio. `;doctor` says whether Roblox's part of it works right now. See [Reports and replays](Reports-and-Replays.md).

### The chat log is empty

Roblox decides whether games may read the chat. If it doesn't let yours, the log says so. Commands in chat still work.

### Nothing arrives in Discord

`;doctor` and the page **Settings**, **Discord** say what is wrong. See [Discord alerts](Discord-Alerts.md).

## The anti-cheat

### It doesn't stop anyone

At first most checks only watch, until they know what is normal in your game. `;acstatus` shows how far each one is. No anti-cheat stops everyone. See [Anti-cheat](Anti-Cheat.md).

### It puts players back who did nothing wrong

Your game probably moves them in a way that Keystone doesn't know, such as a dash or a teleport in one of your scripts. `;why bob` shows what it saw. Turn the checks off for one player for 10 minutes:

```text
;allow bob 10
```

Then tell Keystone about it for good. [Anti-cheat](Anti-Cheat.md) shows how.

## Looks and speed

### Capes look like three flat strips

The server couldn't get the shape of the cape. The output says why, and [Capes](https://github.com/DrewBokman/keystone-admin/blob/main/docs/CAPES.md) what to do.

### Soldiers, zombies or bots have another kind of body than my players

They have the kind that most people in the server have. In a game with both, that can change from one minute to the next, but those who are there already stay as they are. [If your game uses R6](Getting-Started.md#if-your-game-uses-r6) says what else to know.

### Windows aren't see-through like in Studio

The glass effect uses something that Roblox still has in beta, so it is only on in Studio at first. Without it, windows are solid. Try `Config.Interface.Blur = true`, and look whether it works in your game.

### The game is slow on phones

Every device draws all clones and bots. Take them away with `;clearclones` and `;clearbots`. For capes, each player can use `;capes simple`.

## Lines in the output

| It says | Do this |
| --- | --- |
| `Is it installed twice?` | Two copies of Keystone are in the place. Delete one of them. Look in all folders |
| `Config.Interface.PanelKey: there is no key called "F44". Using F4.` | A value in `Config` can't be used. The line says which one, and what counts instead |
| `Role "..." inherits "...", which does not exist` | Check the spelling after `Inherits`. It has to be the `Id` of a role |
| `Settings that were changed in the game and win over Config.luau` | Nothing is wrong. It lists what the owner saved on the Settings page |
| `Could not load "..."` or `Could not save "..."` | Roblox's data stores didn't answer. If it stays, look at [Roblox's status page](https://status.roblox.com) |
| `Messages from other servers are unavailable` | Changes in other servers arrive some minutes later. Nothing to do |
| `ToolFolders: "..." was not found` | A path in `Config.ToolFolders` is wrong |
| `The custom command ... is off, because the game adds one with that name` | Give your [custom command](Automation.md) another name |
| `The folder Addons is in ...` | Move `Addons` into the folder `Keystone`, next to `Config` |
| `Config.CodeExecution is on, but this copy of Keystone comes without Lumen` | You have `Keystone-NoLumen.rbxm`. Use `Keystone.rbxm` to [run code](Running-Code.md) |

## Still stuck?

[Open an issue](https://github.com/DrewBokman/keystone-admin/issues) on GitHub. Write what you did, what you expected and what happened, and add the `[Keystone]` lines from the output. Everyone can read issues, so leave out names of players, keys and the address of a webhook.

## What Keystone can't do

- **Flying and noclip run on the player's own device,** because Roblox lets it move the character. So do infinite jump, floating and the camera commands. The server starts and stops them. If you use another anti-cheat, your scripts can [ask Keystone](Scripting-API.md#haseffect) who is flying.
- **Logs are gone when a server closes.** Each server has its own, with the newest 500 entries unless you change `Config.Limits.LogLength`. The commands of staff are counted separately, so players can't push them out.
- **It has been tested in a simulated Roblox.** That covers the rules and the interface, but not physics or real devices. So try it in a test place first, and [tell us](https://github.com/DrewBokman/keystone-admin/issues) when something is off.

## See also

[All pages](Home.md#all-pages) · [Getting started](Getting-Started.md) · [Settings](Settings.md) · [Roles and permissions](Roles-and-Permissions.md)
