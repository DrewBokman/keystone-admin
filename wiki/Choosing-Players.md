![Choosing players](images/header-choosing-players.svg)

Most commands need to know whom they are for, and this page shows every way to say it.

## One person

Type the beginning of their name. It can be the username or the display name:

```text
;heal bob
```

- If it fits only one person, that is whom you get.
- If it fits several, Keystone doesn't guess. It names them and asks you to type more.
- If a display name gets in the way, use `@` and the full username: `;heal @bob`.

## Groups

| Type | To choose |
| --- | --- |
| `me` | Yourself |
| `all` | Everyone |
| `others` | Everyone but you |
| `random` | One player by chance |
| `nearest`, `farthest` | Whoever is closest to you, or farthest away |
| `team`, `enemies` | Your team, or the players who aren't in it |
| `%red` | Everyone in the team whose name begins with "red" |
| `friends` | Your Roblox friends |
| `alive`, `dead` | Players with or without a living character |
| `staff`, `nonstaff` | Players with or without a role |
| `role:admin` | Everyone with that role |
| `radius:20` | Everyone within 20 studs of you, but not you |
| `newer:7` | Accounts that are less than 7 days old |
| `#3` | Three players by chance |

`staff`, `nonstaff` and `role:` only work for people who may see roles, which is everyone from Helper up.

## Mixing them

Join names and groups with a comma and **no space**. Put a `-` in front of somebody to leave them out:

```text
;heal bob,ada
;bring %red,-me
;heal all,-bob
;heal -bob
```

The last two mean the same: a line that only leaves people out begins with everyone.

## When you name nobody

Many commands then mean you. `;fly` lets you fly, and `;heal me` can be just `;heal`. A few don't:

- `;esp` and `;hitboxes` show everyone else.
- `;conga me` puts everyone else in the line behind you.
- `;clearclones` and `;clearbots` take all of them away.
- Disasters and fireworks come in front of you.
- `;tag`, `;hideandseek` and `;race` ask everyone.

The [command bar](Command-Bar.md) always shows who it will be.

## People you can't choose

Commands only work on people with a **lower role** than yours.

- If you name somebody with your role or a higher one, you get an error.
- If they are in a group such as `all`, they are left out, and the answer says how many.
- Commands that only look or go somewhere, such as `;view` and `;goto`, work with anybody.

> [!TIP]
> In Studio everybody is an owner, so test players can't act on each other. Set `Config.StudioIsOwner = false` to try your roles.

## People who aren't here

These also take the full username or the user ID of somebody who isn't in the server: `;ban`, `;unban`, `;baninfo`, `;warnings`, `;unwarn`, `;unmute`, `;note`, `;notes`, `;unnote`, `;pinnote`, `;unpinnote`, `;setrole`, `;temprole`, `;removerole`, `;replay` and `;joinplayer`. `;eraseuser` takes only the user ID.

```text
;unban bob
```

## See also

[All pages](Home.md#all-pages) · [Command bar](Command-Bar.md) · [Roles and permissions](Roles-and-Permissions.md) · [Command list](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md)
