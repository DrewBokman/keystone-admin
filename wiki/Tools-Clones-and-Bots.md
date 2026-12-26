![Tools, clones and bots](images/header-tools-clones-and-bots.svg)

Special tools to hand out, dancing clones of players, bots that walk around by themselves, and armies of them.

You need to be Admin for everything here, as Keystone starts out.

## Special tools

<p align="center"><img src="images/freeze-ray.gif" width="560" alt="The freeze ray in the preview: somebody is hit and stands in a block of ice, which cracks and bursts"></p>

| Command | What you get |
| --- | --- |
| `;gravitygun` | Carries and throws loose things, and people |
| `;freezeray` | Freezes whoever you hit in a block of ice for 6 seconds |
| `;rocketlauncher` | Fires rockets that hurt and push people |
| `;lightningtool` | Calls lightning to where you click, which hurts people there |
| `;portalgun` | Opens two linked portals. People, bots, rockets and loose things go through |
| `;grapple` | A hook on a rope that you swing on |
| `;jetpack` | Fly while you hold jump, until the tank is empty |
| `;hoverboard` | Rides over ground and water |

To take one back, put `un` in front, as in `;unfreezeray bob`.

1. Type the command. The tool is in your backpack.
2. Hold it.
3. Click or tap somebody, or the place you want to hit.

Add a name to give it to others, and a number to change how strong it is:

```text
;freezeray me 15
;rocketlauncher bob 0
;lightningtool me 0
```

For the freeze ray the number is seconds, up to 60. For the other two it is how much health it takes, and `50` is what you get without one. **`0` hurts nobody**: rockets then only push, and lightning is only a show. The gravity gun never hurts anybody.

**Who is safe.** These tools only work on people with a lower role than **whoever gave the tool**. God mode and force fields protect as well. So if you give one to a player without a role, it still works on other players, until they respawn or you take it away. While you aren't in the server, it does nothing to anybody. Your map is never damaged.

`;thaw bob` frees somebody from the ice early.

### Using the gravity gun

- **Computer:** hold the mouse button on something to carry it, and let go to drop it. The mouse wheel moves it nearer or farther, and F throws it.
- **Phone:** tap on something. Pinch to move it nearer or farther. Two buttons throw it or drop it.
- **Gamepad:** aim at something and hold the right trigger. X throws, and up and down on the D-pad change the distance.

People can be carried for 20 seconds at a time. What is fixed to your map stays where it is.

### Portals

1. Hold the gun and click or tap a wall, a floor or a ceiling. The blue portal opens there.
2. Do it again somewhere else for the orange one. Now they are linked, and each next one takes the place of the older.
3. Walk, fall or fly in. You come out of the other one just as fast.

R (X on a gamepad) switches which one comes next, and C (down on the D-pad) closes both. On a phone there are buttons for it.

**Where portals can be.** Only where the shooter could walk or fall to in a straight line, up to 220 studs away. That keeps them out of locked rooms. They don't open behind a door that a script of your game watches, such as one of a VIP room, and they close when their owner walks through such a door or is teleported. To keep them off a building altogether, select its model in Studio and add the attribute `NoPortals`, ticked. On Workspace it turns them off everywhere.

Nobody goes through while something blocks the other side, or when they are too large for it. Whoever a portal throws off the map is put back.

Everyone can go through. If only whoever shot them should, turn off **Everyone can go through portals** in the settings.

### Grapple hook, jetpack and hoverboard

| | Computer | Phone | Gamepad |
| --- | --- | --- | --- |
| **Grapple hook** | Click to shoot, hold or E to reel in, Q to let out, jump to let go | Tap to shoot, buttons to reel, jump to let go | Right trigger, D-pad, A |
| **Jetpack** | Hold Space in the air | Hold the jump button | Hold A |
| **Hoverboard** | Walk to steer, Space to jump, again in the air to spin | The same with the stick and the jump button | The same with the stick and A |

The hook also pulls small loose things and bots to you. A jetpack stays on until `;unjetpack`, also after a respawn. It lands softly by itself, and fills up while its wearer stands. You choose how long it burns with **Fuel of a jetpack** in the settings: 4 seconds, or 0 for one that never runs empty.

The anti-cheat knows all of them, so nobody is flagged for using one. Games are the exception: nobody can take part in a round with one, so take it away first.

### Rockets

<p align="center"><img src="images/rocket.gif" width="560" alt="The rocket launcher in the preview: a rocket flies and goes off"></p>

Rockets never hurt whoever fires them, but they push them. So you can jump with them.

## Tools of your own game

```text
;tools
;give bob sword
;copytools bob
;backpack bob
;removetools bob
```

`;tools` lists what you can give. Keystone looks in ServerStorage and ReplicatedStorage. For other folders, change `Config.ToolFolders`. Tools that players start with come back when they respawn.

## Clones

<p align="center"><img src="images/clones.gif" width="560" alt="Dancing clones in the preview"></p>

```text
;clone bob 12
;clone bob 1 5m
;clearclones
```

The first line makes twelve dancing clones that look like bob. The second makes one that leaves after 5 minutes. Without a time they stay until `;clearclones`. `;clearclones bob` only takes those that look like bob.

Clones don't get in anybody's way. The special tools work on them, so you can freeze, carry and blow them up.

There can be 50 in a server. You can change that with `Config.Limits.Clones`, but every device has to draw them all, so many of them can make the game slow on phones.

## Bots

<p align="center"><img src="images/bots.gif" width="560" alt="Bots walking around in the preview, each with a tag that says it is a bot"></p>

```text
;bot
;bot bob 200 follow
;bot me 20 wander 10m
;bots
;clearbots
```

First whose look they get, then how many, what they do, and for how long. Without a time they stay until `;clearbots`.

| Behavior | What they do |
| --- | --- |
| `wander` | Walk around, look at things, sit down, wave and talk to each other. This is what you get without a word |
| `follow` | Keep next to the player they look like. A group goes around corners side by side, and one after another through doors. Hundreds need a while for both |
| `stay` | Stay where they are and look at people |

They run away from disasters and explosions. One that is defeated comes back after some seconds. `;bots` lists them and what they are doing, and `;clearbots bob` only takes those that look like bob. `;unbot` does the same.

There can be 1000 in a server. You can change that with `Config.Limits.Bots`, or on the Settings page, up to 3000. Bots look like their avatar from near and far, with clothes, hair and hats. Those farther away leave out small things and move more simply, which makes a crowd easier to draw. Everybody sees all bots within 500 studs of them, on every device. Weaker devices draw more of them simply, and the farthest ones move less smoothly. Whoever watches another player or flies around with the camera sees the bots there.

A crowd is easiest to draw when its avatars wear plain colors, as armies do. Layered clothing costs the most. How many bots a device can take before the game gets slow depends on your map too, so try it with `;bot me 300` first, on a phone as well.

> [!WARNING]
> Bots are not players. They have a tag that says so, and they don't count in the list of players. Don't use them to make your game look fuller than it is.

## Armies

```text
;army red blue
;army red blue 200
;army police #FF8800 100 bob
;stoparmy
```

Two armies of bots line up at both ends of a free place in front of you. A horn sounds, they charge, and fight with toy swords until one side wins. Then all of them are gone. It takes about half a minute.

First come the two sides: colors, or teams of your game by their name. Then how many soldiers each side has, 50 if you don't say, and next to whom they fight. They need a place that is open and nearly level. If there is none, the command says so.

Each soldier has 100 health. Whoever is hurt has a small bar in the color of their side, and numbers show what each blow took. The yellow ones are critical. The bars are on the nearest 40 soldiers, or 15 on a phone, and fewer when a device is slow. At the top of the screen everybody near the field sees how many of both sides are standing, and in the end who won. Rockets, lightning and meteors hurt soldiers too, so you can take sides. Weapons of your own game don't, because soldiers are only drawn on each device.

They touch and hurt nobody. Soldiers count as bots, so two times 500 is the most unless you raise `Config.Limits.Bots`. `;stoparmy` and `;clearbots` end it at once.

## See also

[All pages](Home.md#all-pages) · [Disasters and effects](Disasters-and-Effects.md) · [Games](Games.md) · [Command list](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md)
