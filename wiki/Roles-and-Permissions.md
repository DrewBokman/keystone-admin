![Roles and permissions](images/header-roles-and-permissions.svg)

This page shows how to choose your staff, and how to decide what each of them may do.

<p align="center"><img src="images/roles.png" width="720" alt="The Roles page of the panel: the five roles, and the people who are Moderator (preview)"></p>

## The roles you start with

| Role | Level | What it can do |
| --- | --- | --- |
| **Owner** | 1000 | Everything. Only this role has [Dex](Dex.md), scheduled events and `;eraseuser` |
| **Admin** | 500 | All of Moderator, and roles, world, tools, fun, announcements, chat logs and the settings of the anti-cheat |
| **Moderator** | 200 | All of Helper, and every moderation command, flying, speed, teleporting and changing characters |
| **Helper** | 100 | Kick, warn, mute, answer reports, watch players, go to them, and read the command log |
| **Player** | 0 | Everyone else: `;rules`, `;report`, `;help`, `;vote` and the like, typed in chat |

[The command list](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md) says for each one which role has it at first.

**The level decides whom you can affect.** Commands only work on people with a lower level. So a Moderator can freeze a Helper, but not another Moderator or an Admin. Commands that only look at somebody, such as `;view`, don't have this limit.

## Give somebody a role

**In the game, for good:**

```text
;setrole bob moderator
```

It also works for people who aren't in the server, with their full username or their user ID. Use the short name of the role, such as `moderator`.

**In the game, for a while:**

```text
;temprole bob moderator 7d
```

**Take it away again:**

```text
;removerole bob
```

These need the role Admin or higher. You can only give roles below your own, and nobody can change their own role. The panel's **Roles** page does the same with buttons.

**In `Config`,** by user ID, by rank in a Roblox group, or by game pass:

```lua
Members = {
	Users = { 156, 261 },
	Groups = { { Id = 7, MinRank = 200 } },
	GamePasses = {},
},
```

- `MinRank = 200` means rank 200 and above. `Rank = 200` means only that rank.
- The IDs are the numbers in the addresses of a profile, a group and a game pass on Roblox.

**On the Settings page,** the owner of the game can do the same as in `Config`, under **Roles and staff**. There you can search for usernames, so you need no IDs. See [Settings](Settings.md).

> [!NOTE]
> Somebody who has several roles gets the highest one. So `;removerole` can't take away a role that comes from `Config`, a group or a game pass. It tells you where the role comes from.

You can't make somebody Owner with `;setrole`, because nobody can give a role as high as their own. Do that in `Config` or on the Settings page.

## Permissions

Every command needs one permission. `;kick` needs `moderation.kick`, and `;fly` needs `movement.fly`. A role has a list of them:

| Write | Means |
| --- | --- |
| `"moderation.kick"` | One command |
| `"moderation.*"` | All commands of that category |
| `"*"` | Everything |
| `"-moderation.ban"` | Not this one, even if something else in the list gives it |

`Inherits` gives a role everything that another role has. Here is a new role between Helper and Moderator. It can moderate, but not ban or lock servers:

```lua
{
	Id = "trial",
	Name = "Trial moderator",
	Level = 150,
	Color = "#9C8CF2",
	Inherits = "helper",
	Permissions = { "moderation.*", "-moderation.ban", "-moderation.lock" },
	Members = { Users = {}, Groups = {} },
},
```

1. Open `Config` and find `Config.Roles = {`.
2. Paste the role between two others. The order doesn't matter, only the level does.
3. Change the `Id`, name, level and members. The `Id` has only letters, digits and `_`.

You can do this without code too: on the Settings page, open **Roles and staff** and press **New role**. Then tick what it can use.

### Permissions to be careful with

- **`roles.view`** lets somebody see who has which role. Helpers and up have it.
- **`developer.dex`** opens an explorer that can change almost everything in a server. Read [Dex](Dex.md) first.
- **`developer.run`, `developer.runclient`, `developer.code` and `developer.remotes`** are so powerful that `developer.*` doesn't include them. Only `*` or the exact name does. Code can't be run at all until you turn that on. See [Running code](Running-Code.md).

## A role for supporters

You can give people with a game pass a few harmless commands:

```lua
{
	Id = "supporter",
	Name = "Supporter",
	Level = 10,
	Color = "#C58AF9",
	Inherits = "player",
	Permissions = { "fun.sparkles", "fun.trail" },
	Members = { GamePasses = { 123456 } },
},
```

Put the ID of your game pass in place of `123456`.

> [!WARNING]
> Every role above level 0 counts as staff. These people get the command bar and the panel, and `staff` in a command means them too. They can also use their commands **on every player without a role**. So only give such a role commands that are fine for that.

## What people without a role see

They have no command bar and no panel, and they aren't sent the parts that belong to them. They can report somebody with the small flag at the top, and type a few commands in chat. A command that they may not use answers just like one that doesn't exist, and they can't look up who is staff.

## Try your roles

In Studio everyone is an owner, so test players can't be moderated. To see what your roles really do:

1. In `Config`, set `Config.StudioIsOwner = false`.
2. Add test players to roles. In a test with several players in Studio they have IDs below 0: put `-1` into the `Users` of `owner`, and `-2` into those of `moderator`.
3. Start a test with a server and three players. The third has no role.
4. Take these IDs out again and set `StudioIsOwner` back to `true` when you are done. It has no effect in live servers.

`;role` tells you which role you have. Helpers and up can also type `;role bob` to see Bob's, and `;roles` for everyone in the server who has one.

## See also

[All pages](Home.md#all-pages) · [Command bar](Command-Bar.md) · [Choosing players](Choosing-Players.md) · [Moderation](Moderation.md)
