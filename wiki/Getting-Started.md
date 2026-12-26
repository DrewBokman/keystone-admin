![Getting started](images/header-getting-started.svg)

This page takes you from nothing to your first command, and shows how to update Keystone later.

You need Roblox Studio and a place that you may edit. Use a test place the first time.

## 1. Get the file

You need one file, `Keystone.rbxm`. There are three ways to get it. Do you use Rojo and [Wally](https://wally.run)? Then see [With Wally](#with-wally) instead.

**From the releases.** Look at the [Releases page](https://github.com/DrewBokman/keystone-admin/releases). Once there is a release, the file is attached to it.

**From the newest build.** Every change is tested and built on GitHub. You need a free GitHub account for this.

1. Open the [list of successful builds](https://github.com/DrewBokman/keystone-admin/actions/workflows/ci.yml?query=branch%3Amain+is%3Asuccess) and choose the one at the top.
2. Scroll down to **Artifacts** and press **Keystone**.
3. Unpack the zip. `Keystone.rbxm` is in it.

If the list is empty or there are no artifacts, use one of the other ways.

**Build it yourself.** With [Git](https://git-scm.com) and [Rokit](https://github.com/rojo-rbx/rokit) installed:

```sh
git clone https://github.com/DrewBokman/keystone-admin.git
cd keystone-admin
rokit install
rojo build model.project.json -o Keystone.rbxm
```

> [!NOTE]
> The zip also has `Keystone-NoLumen.rbxm`. It is the same without the part that [runs code you type](Running-Code.md). You only need it for a model that you upload to the Creator Store.

## 2. Put it into your place

1. Open your place in Studio.
2. Drag `Keystone.rbxm` into the window.
3. Look into the Explorer. The folder `Keystone` has to be directly in **ServerScriptService**. If it landed somewhere else, such as in Workspace, drag it there.

<p align="center"><img src="images/explorer.svg" width="640" alt="Studio's Explorer as a drawing: Keystone is in ServerScriptService, with Config in it. It isn't in Workspace or ReplicatedStorage"></p>

> [!WARNING]
> Never leave Keystone in **Workspace** or ReplicatedStorage. Every player's device gets what is there, so anybody could read your `Config`. It only starts in ServerScriptService.

Leave everything inside the `Keystone` folder where it is, and only have one of them. Does your game have several places? Then each of them needs it.

## 3. Choose your staff

You don't have to add yourself. The owner of the game is the owner in Keystone too. If the game belongs to a group, that is the owner of the group.

**The easy way** for others is a command, once your game is published. Step 6 shows it, so you can skip the rest of this step.

**The other way** is `Config`:

1. Open the script `Config` in the `Keystone` folder.
2. Find the role, such as `moderator`.
3. Put their user IDs between the brackets after `Users`:

```lua
Members = { Users = { 156, 261 }, Groups = {} },
```

A user ID is the number in the address of somebody's Roblox profile. Names don't work here, because people can change them.

[Roles and permissions](Roles-and-Permissions.md) has all the ways.

## 4. Try your first command

Press **Play** in Studio. Everyone has the highest role there, so you can try everything.

| Do this | To |
| --- | --- |
| <img src="images/key-semicolon.svg" align="absmiddle" alt="Semicolon"> | Open the command bar |
| <img src="images/key-f4.svg" align="absmiddle" alt="F4"> | Open the panel |
| <img src="images/tile-command-bar.svg" align="absmiddle" alt="the command bar's icon, an arrow and a line"> or <img src="images/tile-panel.svg" align="absmiddle" alt="the panel's icon, a window with a sidebar"> at the right of the top bar | Open them on a phone or with a gamepad |
| Type a command in chat, with `;` in front | Run it without any window |

Now try one. In the command bar the `;` in front is optional.

```text
;fly me
```

Space goes up and Q goes down. When you have had enough:

```text
;unfly me
```

More to try: `;fireworks`, `;speed me 40`, and `;help`, which shows every command you can use.

> [!TIP]
> Did you give a command and want it undone? Press **Undo** in its answer, or type `;undo`. Later, many have a partner that starts with `un`, such as `;unfly`. `;resetstats` puts walking speed, jump power, hip height and size back to normal, and `;clearfx` ends all fun effects.

## 5. Check that it works

Run this:

```text
;doctor
```

It opens the **Setup report**, a list of what Keystone found out about your game. Each line begins with one of these words:

- **To do** is something you should look at.
- **Note** is good to know. Notes are normal, and in a new game there are several.
- **Fine** works.

A new game has notes about checks that are "still learning". They become fewer when people play. The [Anti-cheat](Anti-Cheat.md) page explains why, and the panel's **Anti-cheat** page has the same report.

## 6. Publish

Publish the place to Roblox, then join it from the website or the app. Test again there, best with a friend who has no role. You can see then what your players see: no command bar and no panel, only a small flag at the top to report somebody, and commands such as `;rules` in chat.

Now give them a role. Type the beginning of their name instead of `bob`:

```text
;setrole bob moderator
```

They get the command bar and the panel, with what a Moderator may do. To take the role away again:

```text
;removerole bob
```

Roles that you give in the game, warnings, mutes and bans are only remembered in a published game. In Studio they are gone when you stop, unless you turn on **Enable Studio Access to API Services** under Experience Settings, Security.

> [!WARNING]
> With that turned on, Studio uses the real saved data. A role or warning that you give in Studio then counts in the live game.

## If your game uses R6

There is nothing to set up. Keystone looks at the characters of the people who are there, and makes everything it adds of the same kind: soldiers, zombies, bots, clones and the giant of `;boss` have six parts in an R6 game and fifteen in an R15 game.

<p align="center"><img src="images/r6.png" width="640" alt="An R6 army in red uniforms with swords and flags in the preview"></p>

- **A character that is changed stays R6.** That goes for `;become`, `;size`, `;giant`, `;tiny`, `;width`, `;paper`, `;headsize` and `;hat`. Afterwards they get back exactly what they had on, also what your scripts have dressed them in.
- **In a game where players choose,** copies have the kind of whoever they look like. Soldiers and zombies that look like nobody have the kind that most people have right now.
- **The giant of `;boss` moves with straight arms and legs.** It does the same as in an R15 game, at the same time and as far. If it looks like somebody who is there, it wears what your scripts have put on them.
- **Animations of people larger than normal can look wrong.** That is a bug in Roblox that some games have. If you see it, set `Retargeting` of Workspace to `Disabled` in Studio.

## What to do next

1. Write the rules of your game into `Config.Rules`, and into the game's description. Roblox asks everyone who bans to do that. See [Your responsibilities](Your-Responsibilities.md).
2. Say where people can appeal, in `Config.Moderation.AppealText`. See [Moderation](Moderation.md).
3. Look through the [Settings](Settings.md).

## Updating without losing anything

Everything that you set up in Studio is in `Config`. What was saved in the game is stored by Roblox and not in the folder, so an update doesn't touch it.

1. Get the new `Keystone.rbxm`, as in step 1.
2. In Studio, drag your old `Config` out of the `Keystone` folder, directly into **ServerScriptService**, so that it is safe. Do the same with themes that you made, from the folder `Themes`, and with a folder `Addons`, if you have one.
3. Delete the old `Keystone` folder.
4. Insert the new one, as in step 2 above.
5. Delete the `Config` in the new folder and drag yours into it. Put your themes and `Addons` back too.
6. Press Play, run `;doctor`, and look at the **Output** window for lines that begin with `[Keystone]`.
7. Publish.

A setting that is new and missing from your `Config` has its usual value, so an old `Config` goes on working. To see what is new, compare it with [the newest one](https://github.com/DrewBokman/keystone-admin/blob/main/src/Config.luau).

- **Never change `Config.DataStoreName`** in an update. With another name Keystone starts over, without any saved roles, warnings, mutes and settings.
- Servers that are already running keep the old version until they close.
- If you changed anything other than `Config`, your changes are gone with the old folder. So keep a copy.

Something went wrong? See [Troubleshooting](Troubleshooting.md).

## With Wally

For projects that are built with Rojo. The package is `drewbokman/keystone`, and brings `drewbokman/keystone-client` along, which is its other half.

1. Add it to `wally.toml`, and run `wally install`:

```toml
[server-dependencies]
Keystone = "drewbokman/keystone@0.1.0"
```

2. Have the folder `ServerPackages` in **ServerScriptService** or **ServerStorage**.
3. Put a Script into ServerScriptService, with a ModuleScript called `Config` in it. Begin with a copy of [the usual one](https://github.com/DrewBokman/keystone-admin/blob/main/src/Config.luau).

```lua
local ServerScriptService = game:GetService("ServerScriptService")

require(ServerScriptService.ServerPackages.Keystone).Start({ Config = script.Config })
```

Your settings stay in your project, so an update is a higher version in `wally.toml`. `Start` also takes `Themes` and `Addons`, folders with your own.

## See also

[All pages](Home.md#all-pages) · [Command bar](Command-Bar.md) · [Panel](Panel.md) · [Roles and permissions](Roles-and-Permissions.md)
