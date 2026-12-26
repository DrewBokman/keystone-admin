![Moderation](images/header-moderation.svg)

This page shows how to warn, mute, kick, jail and ban, what each of them does, and how to take it back.

## Which one to use

| Command | Undo | What happens |
| --- | --- | --- |
| `;warn` | `;unwarn` | They see the reason, and it is saved for a year |
| `;mute` | `;unmute` | Nobody sees or hears them in chat and voice |
| `;kick` | | They are removed, and can join again |
| `;jail` | `;unjail` | They sit in a cell high above the map |
| `;ban` | `;unban` | They can't join any server of your game |

A Helper can warn, mute, unmute and kick. `;unwarn`, `;jail`, `;ban` and their partners need Moderator. The roles are the ones Keystone starts with. You can change them in [Roles and permissions](Roles-and-Permissions.md).

You can't do any of this to yourself, or to people with your role or a higher one.

## Warn

```text
;warn bob stop pushing people
;warnings bob
;unwarn bob 2
```

A warning needs a reason. `;warnings bob` lists them with their numbers, and `;unwarn bob 2` takes away the one with number 2. Without a number, `;unwarn` takes away the latest.

**The third warning kicks.** Change the number with `Config.Moderation.WarningsBeforeKick`, where 0 turns that off. Warnings are forgotten after 365 days, which is `Config.Moderation.WarningDays`.

## Mute

```text
;mute bob 10m spamming
;unmute bob
;mutes
```

A mute counts for text and voice, in every server, and also after they join again. Without a time it lasts until you use `;unmute`. The player is told about it.

## Kick

```text
;kick bob being rude
```

The reason is optional, but it helps them to understand.

## Jail

```text
;jail bob
;unjail bob
```

Jail holds somebody while you talk or look into something. It also holds when they respawn or join the same server again. It ends when you let them out or the server closes, and then they are back where they were.

## Ban

```text
;ban bob 7d being rude
;unban bob
;baninfo bob
;bans
```

1. Open the [command bar](Command-Bar.md) or the player's page in the panel.
2. Write who, how long and why. Without a time the ban is for good.
3. Read the question, then agree.

- You can ban somebody who isn't here, with their full username or user ID. In chat, put `@` before the username, such as `;ban @bob`.
- Other accounts that Roblox believes belong to the same person are banned too. `Config.Moderation.BanAltAccounts = false` turns that off.
- `;bans` lists the bans made with Keystone. `;baninfo bob` shows the history that Roblox has for somebody.
- Keystone uses Roblox's own bans. They have no effect in Studio, so try them in a live game.

> [!WARNING]
> Always give a reason. And think twice before you ban for more than 14 days: that ends the player's subscriptions to your game, without a refund. Keystone says so before such a ban.

## Notes about a player

```text
;note bob said sorry, gave the sword back
;notes bob
;pinnote bob 2
;unnote bob 2
```

A note tells the rest of your team what they should know about somebody. It is saved, so your staff see it in every server of your game, together with who wrote it and when. The panel shows the notes at each player, each ban and each report, with a field to write a new one.

- **The player never sees them** and isn't told that there are any. They are in no log.
- Only staff with a **higher role** than the player see notes about them. Notes about your staff stay with those above them, also after that person has lost the role.
- Write notes in the command bar or the panel. In chat, a typo such as `;nte` makes it an ordinary message that everybody reads.
- `;pinnote` shows a note to your staff when that player joins. Turn these notices off with `Config.Moderation.NotesOnJoin = false`.
- `;unnote`, `;pinnote` and `;unpinnote` mean the newest note unless you give a number. You can change your own notes and those of lower roles.
- There is room for 20 notes with 300 letters each about one player, and three of them can be pinned.

Notes work for somebody who isn't here, with their full username or user ID. From Helper up staff can use them. For a role that shouldn't, add `"-moderation.notes"` to its permissions.

> [!WARNING]
> Don't write down private details, such as a real name, an age or a place. Roblox doesn't allow it, and nobody needs them to decide fairly.

## What your staff did

`;staffstats` opens the page **Staff** in the panel. For the last 7 or 30 days it shows how many reports each person took and closed, how long that usually took, what came of them, and their warnings, mutes, kicks, bans and active days. Sort the list by any of these.

<p align="center"><img src="images/ui-staff.gif" width="480" alt="The Staff page: everybody in a list, and the reports, times and punishments of one of them (preview)"></p>

The owner and Admins see everybody below them, which is the permission `staff.stats`. All other staff who handle reports see only their own numbers there.

Be careful with what you conclude. The numbers say how much somebody did, not how well, and who is on at a quiet time has less to do. To keep them fair:

- Times begin with the first report about a player, or when the person of your staff joined the server if that was later. When somebody else opens a report again, a new time begins.
- "Usually" is the time in the middle: half were faster and half slower. It is a little rough.
- In one server, the same thing to the same player counts once a day, and so do reports about the same player by the same people. A command for many players counts once. What they undid doesn't count.
- A day is active after five minutes in a server, or when they did something of the above. Days change at midnight UTC.
- **Opened again** counts reports that they closed and somebody else opened again.

`Config.Moderation.StaffStats = false` turns all of it off.

## Closing the server for a while

```text
;lock
;lock admin
;unlock
```

`;lock` turns away new players without a role. `;lock admin` turns away everybody below Admin. Nobody who is already here is removed.

## Smaller helpers

| Command | What it does |
| --- | --- |
| `;view bob` | See what happens around them. `;unview` ends it |
| `;goto bob` | Go to them |
| `;return bob` | Put somebody back to where they were before a teleport |
| `;freeze bob` | Hold them where they are. `;thaw bob` lets go |
| `;logs` | Which commands were used in this server |
| `;joinlogs` | Who joined and left |
| `;chatlogs` | What was said. From Admin up |

The logs hold the newest entries of this server and are gone when it closes.

## What players read

Reasons go through Roblox's text filter before anybody sees them. If the filter doesn't answer, nothing happens, and Keystone tells you that it works without a reason. Only `;warn` always needs one.

You can end every kick and ban message with a line on how to appeal:

```lua
Config.Moderation.AppealText = "Appeal in our group."
```

Don't put links, usernames or personal details there. Roblox doesn't allow them.

Put your rules where everybody can read them: in the description of your game and in `Config.Rules`, which `;rules` shows. [Your responsibilities](Your-Responsibilities.md) says more.

## See also

[All pages](Home.md#all-pages) · [Reports and replays](Reports-and-Replays.md) · [Anti-cheat](Anti-Cheat.md) · [Discord alerts](Discord-Alerts.md)
