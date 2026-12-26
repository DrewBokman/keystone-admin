# Keystone

<p align="center"><img src="wiki/images/hero.svg" width="900" alt="Keystone, an admin system for Roblox games. Commands are typed, say what they will do, and run."></p>

Keystone is an admin system for Roblox games. You and your staff get a command bar, a panel, roles, moderation, reports, replays, logs, and a lot of fun. The command bar shows what a command will do, and to whom, before you run it. The server decides everything, so a player's device is never trusted.

**[Getting started](wiki/Getting-Started.md)** · [Wiki](wiki/Home.md) · [Command list](docs/COMMANDS.md) · [Settings](wiki/Settings.md) · [Roles](wiki/Roles-and-Permissions.md) · [Scripting](wiki/Scripting-API.md) · [Your responsibilities](wiki/Your-Responsibilities.md) · [Help](wiki/Troubleshooting.md)

## What you get

- **[Command bar](wiki/Command-Bar.md).** Press `;` and type. It finishes your words and asks before anything serious.
- **[Undo](wiki/Command-Bar.md#undo).** "Oops, I launched everyone." The answer of a command has a button that puts them back.
- **[Panel](wiki/Panel.md).** Press `F4` to do the same with buttons. Both work on phones and with a gamepad.
- **[Moderation](wiki/Moderation.md).** Warn, mute, jail, kick and ban, with reasons and a line on how to appeal. With private notes about players, and a page that shows how your staff share the work.
- **[Reports and replays](wiki/Reports-and-Replays.md).** Players tell your staff, also those in other servers, and a replay shows what somebody did.
- **[Anti-cheat](wiki/Anti-Cheat.md).** It watches on the server, and its page also says what it can't do.

<p align="center"><img src="wiki/images/panel.png" width="720" alt="The panel with the list of players, one of them selected, and buttons to warn, mute, jail, kick and ban"></p>

- **[Disasters and effects](wiki/Disasters-and-Effects.md).** Tornadoes, volcanoes, floods, a tsunami, avalanches, black holes, sandstorms, eclipses and fireworks that leave your map whole.
- **[Tools, clones and bots](wiki/Tools-Clones-and-Bots.md).** A freeze ray, a gravity gun, a portal gun, a jetpack, dancing copies of players, bots that walk around, and armies of them that fight.
- **[Games](wiki/Games.md).** Hide and seek, tag, races, hordes of zombies and fights against a giant for everybody in the server.
- **[R6 and R15](wiki/Getting-Started.md#if-your-game-uses-r6).** Armies, zombies, clones, the giant of `;boss` and everything that changes characters fit the kind of body that your game has.
- **[Films and photos](wiki/Films-and-Photos.md).** A camera that flies smoothly between points, for trailers, and a photo mode with looks, blur and poses.

<p align="center"><img src="wiki/images/volcano.gif" width="49%" alt="A volcano erupting at night in the preview"> <img src="wiki/images/freeze-ray.gif" width="49%" alt="Somebody frozen in a block of ice, which bursts, in the preview"></p>

- **[Settings](wiki/Settings.md)** that you change while you play, and [themes](wiki/Look-and-Feel.md) for how it looks.
- **[Automation](wiki/Automation.md).** Your own commands and events, without code.
- **[Discord alerts](wiki/Discord-Alerts.md)** for your staff, if you want them.
- **[For your scripts](wiki/Scripting-API.md):** [add commands](wiki/Adding-Commands.md), and [guard your own remotes](wiki/Guarding-Your-Remotes.md).

*The banner is a drawing. All other pictures come from the project's own [preview tool](Tests/Preview/README.md), which draws the real interface code. They are not screenshots of Roblox, which may look slightly different.*

## Install

1. Get `Keystone.rbxm`: from the [releases](https://github.com/DrewBokman/keystone-admin/releases) once there is one, from the artifacts of the [latest successful build](https://github.com/DrewBokman/keystone-admin/actions/workflows/ci.yml?query=branch%3Amain+is%3Asuccess) (this needs a GitHub account), or with `rojo build model.project.json -o Keystone.rbxm`.
2. In Studio, drag it into the window. Then look into the Explorer: the folder `Keystone` has to be directly in **ServerScriptService**. If it isn't, drag it there. It doesn't start anywhere else, because in Workspace every player could read your settings.
3. Press Play, then `;` for the command bar or `F4` for the panel. In Studio everyone may do everything.
4. Run `;doctor`. It says what is left to do.
5. Publish, and join your game. As its owner you are the owner in Keystone too.
6. To give a friend a role, type `;setrole bob moderator` while you play. It stays until you take it away. [Roles](wiki/Roles-and-Permissions.md) has the other ways, such as `Config`.

Roles, warnings, mutes and bans are only remembered in a published game.

[Getting started](wiki/Getting-Started.md) explains each step, and how to update without losing your settings.

## First commands

Alone in Studio:

```text
;fly me
;night && fireworks
;clone me 12
;tornado
```

With friends in your game, here bob and ada:

```text
;setrole bob moderator
;speed bob,ada 40
;bring all,-me
;kick bob being rude
```

Names can be shortened, as long as they fit one person. `all`, `others`, `%team` and [more](wiki/Choosing-Players.md) stand for groups, `-` leaves somebody out, and `&&` joins commands.

## Status

**Keystone is new. Try it in a test place first.** Its tests run the real code in a simulated Roblox. That covers the rules, the saved data and the layout of the interface, but not physics, animations, real bans or real devices. Beyond what its owner tried, it hasn't been verified in Roblox. If something is off, [please say so](https://github.com/DrewBokman/keystone-admin/issues).

## Security and privacy

- **Every command is checked on the server,** and nobody can act on people with the same or a higher role. [How it works](wiki/How-It-Works.md)
- **Nothing leaves Roblox,** unless you turn on alerts in Discord.
- **Some things are your part:** publishing your rules, answering appeals, the maturity questionnaire, and deleting somebody's data when Roblox asks. **[Your responsibilities](wiki/Your-Responsibilities.md)** has the steps, and all that Keystone saves and shares between servers.
- **[Dex](wiki/Dex.md) can change almost anything in a server.** Only owners have it at first. [Running code](wiki/Running-Code.md) is off until you turn it on.
- Found a weakness? Don't write about it in an issue. [SECURITY.md](SECURITY.md) says what to do.

## Development

With [Rokit](https://github.com/rojo-rbx/rokit) installed:

```sh
rokit install
./check.sh
```

`check.sh` runs what CI runs: formatting, lints, types, every test and the build. [Contributing](wiki/Contributing.md) has the rest, and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it is put together.

## License and credits

[MIT](LICENSE). Dex is a changed [New Dex](https://github.com/DrewBokman/NewDex), and flight is based on Adonis. [NOTICE.md](NOTICE.md) names everybody whose work is in Keystone, with their licenses. The model has them too, in `Licences`. Please leave them there.
