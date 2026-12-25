![Anti-cheat](images/header-anti-cheat.svg)

Keystone watches on the server how players move and what they send, and this page says what it can do for you, what it can't, and what to do when it is wrong.

It is on from the start, without any setup. At first it mostly watches, so that it learns what is normal in your game before it acts.

> [!IMPORTANT]
> Its tests run in a simulated Roblox without physics. Try it in a private place before you rely on it. The [live tests](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ANTICHEAT.md#live-tests) say what to do there, step by step.

<p align="center"><img src="images/anticheat.png" width="720" alt="The panel's Anti-cheat page: a list of players with their scores, and beside it what was found about one of them (preview)"></p>

## What it can do

- Find flying, floating, moving much too fast, jumping from floor to floor and going through walls, and put those players back.
- Refuse requests, hits, prompts and touches that break rules **you** give it. See [Guarding your remotes](Guarding-Your-Remotes.md).
- Notice people who call every remote they can find.
- Notice when its own scripts on a player's device are blocked or changed.
- Show your staff what happened, with numbers and a replay, so that they can decide.

## What it can't do

- **It doesn't stop everyone.** No anti-cheat does. This one would rather miss somebody than punish the wrong person.
- **It can't see a player's screen.** Seeing through walls, help with aiming, macros and auto-clickers happen there.
- **Small advantages stay below its limits**, because a bad connection looks the same.
- **Very high jumps are noticed, but not undone.** Launch pads and sword fights look the same, so they count only a little.
- **It is careful where honest players move oddly too:** in the first seconds after a spawn, and on loose parts such as rafts and carts without a VehicleSeat. `;doctor` lists large ones, and [docs/ANTICHEAT.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ANTICHEAT.md#more-for-scripts) says what to do about them.
- **It doesn't know your game.** Your own remotes, items and money are only safe if your scripts check them. Guard helps with that.
- **It needs time in a new or small game**, until the checks have learned what is normal there.

What scripts on a player's device say is only a hint, because whoever controls a device can make it say anything. What the server sees itself is what counts.

## The first days

Sprint buttons, launch pads and odd doors look like cheating to a server. So most checks start by watching. They note what they see, and nobody gets points, is put back or is kicked for it.

A check begins to act by itself once enough long-standing players have played without setting it off. `;acstatus` and the **Checks** tab of the panel's **Anti-cheat** page show how far each one is.

Sometimes Keystone can't tell a feature from cheating, and asks. For example, a few trusted players may move faster than your walk speed. When many do, it takes that for a sprint button by itself. Answer on the Anti-cheat page, or type one of these:

```text
;acanswer speed feature
;acanswer speed cheat
```

If your game is small and nothing unusual moves players in it, you don't have to wait. Press **Let it act now** on a check, or type:

```text
;acmode speed on
```

## What happens to a cheater

1. **They are put back** to where they last stood on the ground. If they go on, they are held in place for some seconds.
2. **Staff are told** when somebody has enough points. Points come from findings and fade within minutes.
3. **They may be kicked by score**, but only if you allow it. It takes many points from two different kinds of signs, or from movement alone if you turn on `Config.AntiCheat.KickForMovement`, and checks that you have set to `kick`. With the settings that Keystone comes with, this never happens.
4. **They are kicked for calling a remote that nothing uses.** Nobody does that by playing normally.
5. **They are banned** only if you turn on `Config.AntiCheat.Ban`. Then it is 7 days for the second kick by score within 30 days.

Your staff are checked like everyone else. The exception is [Dex](Dex.md): whoever may use it gets no points for odd calls, and their movement isn't checked while they have it open. What Keystone's own commands do, such as `;fly` or `;bring`, doesn't count against anyone.

## Commands for staff

| Type | To |
| --- | --- |
| `;why bob` | See what was found about Bob, his score, and what he is allowed right now |
| `;replay bob` | Watch his last 20 seconds as a ghost. See [Reports and replays](Reports-and-Replays.md) |
| `;allow bob 30` | Leave his movement alone for 30 minutes. 60 is the most |
| `;acclear bob` | Set his score to 0 and let go of him |
| `;acalerts off` | Stop the notices for yourself, in this server |
| `;acstatus` | See every check, what it does and how far it is |
| `;acmode speed watch` | Keep one check from doing anything but watch, in this place |
| `;doctor` | Get a report of how your game is set up, and what is missing |

Moderators may look, get the notices and watch replays. Clearing, allowing and changing checks is for admins and owners, unless you change [the roles](Roles-and-Permissions.md).

One finding means little. Look for several of different kinds, and at the numbers: 19 where 18 is possible is something else than 90.

## When it was a mistake

Players never learn which check it was. They only see that they were moved back or held, or one of these codes:

| Code | Meaning |
| --- | --- |
| K-10 | Kicked by score, usually from two kinds of signs |
| K-11 | Called a remote that nothing uses |
| K-12 | Nothing on their device answered for a long time. For now this only leads to a message to staff, and nobody is kicked for it |

All of them can join again at once. If it was a false alarm:

1. `;acclear bob` sets the score to 0 and lets go of him.
2. `;allow bob 30` leaves his movement alone for a while.
3. If it happens to more people, `;acmode speed watch` stops that check here. `;acmode speed default` undoes it. `;why` shows which check it was.
4. Look for what moved them. It is often a script of the game that didn't say so. See the next part.

When a check goes off for several players at once, Keystone takes that for a mistake of its own. It pauses the check for 30 minutes and tells you.

## Tell it about your own scripts

If a script of your game teleports players or makes them dash, say so. Then it isn't taken for cheating:

```lua
local Keystone = require(game.ServerScriptService.Keystone.API)

-- The fastest and highest that is normal here, for example with a sprint button.
Keystone.AntiCheat.SetNormal({ Speed = 24, JumpHeight = 12 })
```

`Teleport`, `Expect` and `Pause` are for single moments. The [scripting API](Scripting-API.md#the-anti-cheat) has them all.

## What is sent from players' devices

Keystone sends every player four small scripts, which show that it still runs there. They answer with numbers: which of Roblox's functions seem replaced, where the character is, its speed, jump and gravity, the size of other characters, how many messages arrived, whether an effect such as `;fly` runs, and which of a few known error messages was in the console. **They never send text from the console, a list of what somebody runs, or anything about the device or the person.** Anyone can read them, in [src/Fragments](https://github.com/DrewBokman/keystone-admin/tree/main/src/Fragments).

What they find never counts for a kick by score. To turn them off, set `Config.AntiCheat.Client = false`, or type `;acmode client off` in one place. Everything that the server sees itself goes on.

## Settings

`Config.AntiCheat` has all of them, with a comment on each. The owner of the game can also change them while playing, see [Settings](Settings.md). To turn the anti-cheat off, set `Config.AntiCheat.Enabled = false`. The rules that you gave to Guard still hold.

If your game works with Roblox's Server Authority (`Workspace.AuthorityMode`), use it. The server then simulates the characters itself, which is the better protection for movement.

Every check, what honest players can do to set it off, and how replays work is in [docs/ANTICHEAT.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ANTICHEAT.md).

## See also

[All pages](Home.md#all-pages) · [Guarding your remotes](Guarding-Your-Remotes.md) · [Reports and replays](Reports-and-Replays.md) · [Scripting API](Scripting-API.md)
