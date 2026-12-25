![Settings](images/header-settings.svg)

This page shows the two ways to change how Keystone works: in the script `Config`, and in the game while you play.

| | In `Config` | In the game |
| --- | --- | --- |
| Where | Studio, in the folder `Keystone` | Panel (`F4`), then **Settings** |
| Who | Everyone who can edit the place | The owner of the game, and people the owner names |
| Counts from | The next time you publish, in new servers | Now, in all servers within seconds |
| Counts for | The place that it is in | This place, or all places of the game |
| What | Everything | Nearly everything |

**What you save in the game wins over `Config`.** So when you change something in `Config` and nothing happens, look at the Settings page first.

## In the game

<p align="center"><img src="images/settings.png" width="720" alt="The Settings page of the panel, with the groups on the left and the settings of one of them on the right (preview)"></p>

1. Press `F4` and choose **Settings**.
2. Choose a group on the left, or type into **Search settings**.
3. Change what you like. Nothing counts yet.
4. Press **Review and save** at the bottom. You see what each change does, such as who gains or loses a role, also in places that have settings of their own.
5. Choose **This place** or **All places**, and save.

Did you choose the wrong thing? Press **Undo** right after saving, or go to **History**. It lists the latest changes, who made them, and has a button to undo each.

**Just for you** at the top is different: it is how Keystone looks and sounds for you alone. Everyone with a panel has that. See [Look and feel](Look-and-Feel.md).

### What the small text below a setting means

| It says | Which means |
| --- | --- |
| Keystone's default | Nobody has set it |
| From Config.luau | It comes from `Config` |
| Saved for all places | It was saved in the game. **Put back** removes that |
| Saved for this place | Only this place has it. **Use in all** gives it to every place, **Put back** removes it |

### Who can do this

Only the owner of the game, or of the group that the game belongs to. A role doesn't help, not even the highest. To let somebody else do it, add their user ID in `Config`:

```lua
Config.InGameSettings = {
	Enabled = true,
	Users = { 156 },
	IgnoreSaved = false,
}
```

> [!WARNING]
> Whoever is on this list can give themselves and others any role. Only add people you trust with your whole game.

### What can't be changed there

The group **Only in Config.luau** lists it, and says why for each. Examples are who may use the page, and `Config.Hidden`. [Running code](Running-Code.md) can be turned off in the game, but never on.

## In Config

Open `Config` in the folder `Keystone`. Every setting has a comment that explains it. Here are some that many games change. You can find each of them in the file and change it there:

```lua
-- The key for the command bar, the key for the panel, and what goes before commands in chat
Config.Interface.CommandBarKey = "Semicolon"
Config.Interface.PanelKey = "F4"
Config.Interface.Prefix = ";"

-- How Keystone looks: "Graphite", "Paper" or "Terminal"
Config.Interface.Theme = "Graphite"

-- What ;rules shows
Config.Rules = { "Be kind.", "Don't cheat." }

-- The last line of every kick and ban message. No links, names or personal details
Config.Moderation.AppealText = "Appeal in our group."

-- Kick somebody with this many warnings. 0 is never
Config.Moderation.WarningsBeforeKick = 3
```

These lines also work as they are when you paste them right above `return Config` at the end of the file.

Keys have [Roblox's names for them](https://create.roblox.com/docs/reference/engine/enums/KeyCode), such as `Semicolon` or `F4`. [The whole file](https://github.com/DrewBokman/keystone-admin/blob/main/src/Config.luau) can be read on GitHub.

### Turn a command off, or make people wait

```lua
Config.Commands = {
	nuke = { Disabled = true },
	announce = { Cooldown = 60 },
}
```

Now nobody can use `;nuke`, and each person waits 60 seconds between two of their announcements. Use the first name of a command, not one of its other names. In the game this is under **Settings**, **Commands**.

### Mistakes in Config

A mistake in a value doesn't break Keystone. It uses the usual value and says so in Studio's **Output** window, for example:

```text
[Keystone] Config.Interface.PanelKey: there is no key called "F44". Using F4.
```

Misspelled names are often not reported, such as `PanlKey`, or `kik` in `Config.Commands` or in the permissions of a role. So if a line has no effect, check the spelling first. A missing comma or bracket is worse: then the script can't be read at all, and Keystone doesn't start. Studio underlines those in red.

## When something you saved causes trouble

1. If you can still open the page, use **History** to undo the change.
2. If not, set `IgnoreSaved = true` in `Config.InGameSettings` and publish. New servers then go by `Config` alone. Nothing that you saved is lost.
3. Put the wrong setting back on the page, set `IgnoreSaved = false`, and publish again.

You can't lock yourself out by accident: the highest role can always do everything. A saved setting that is in the way of that doesn't count, and the page says so.

## Good to know

- **When Roblox can't load saved data,** a new server uses `Config` alone until it can. So take people you no longer trust out of `Config` as well, not only out of the page.
- **In Studio,** the page changes the live game if you turned on Enable Studio Access to API Services. If not, changes last until you stop.
- **A copy of your place in another game** has your `Config`, but nothing that was saved. **Export** on the Settings page gives you what was saved as text for `Config`.
- **Some settings count a little later,** such as from the next kick on, or do nothing yet, because another setting is off. Each of those says so.

## See also

[All pages](Home.md#all-pages) · [Roles and permissions](Roles-and-Permissions.md) · [Command bar](Command-Bar.md) · [Look and feel](Look-and-Feel.md)
