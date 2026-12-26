![Disasters and effects](images/header-disasters-and-effects.svg)

Nukes, tornadoes, meteors, volcanoes, floods, a tsunami, avalanches, black holes, earthquakes, sandstorms, an eclipse, an aurora, weather and fireworks for your events, with what each one does to people and how to end it.

All of them need the role Admin at first. **Your map is never changed.** Water, holes, rubble and craters are only drawn, and are gone when it is over. Loose things that fly around are put back. There is one of each kind at a time, and only one of the flood, the tsunami and the avalanche, and everybody sees the same one, also people who join in the middle.

## Who gets hurt

| Disaster | End it | Hurts? |
| --- | --- | --- |
| Nuke | `;stopnuke` | No |
| Tornado | `;stoptornado` | No |
| Meteors | `;stopmeteors` | No |
| **Volcano** | `;stopvolcano` | **Yes** |
| **Flood** | `;stopflood` | **Yes** |
| Tsunami | `;stoptsunami` | No |
| Avalanche | `;stopavalanche` | No |
| Black hole | `;stopblackhole` | Never |
| Earthquake | `;stopearthquake` | Never |
| Sandstorm | `;stopsandstorm` | Never |
| Eclipse, aurora | `;stopeclipse`, `;stopaurora` | Never |
| Storm, rain, snow | `;clearweather` | Never |
| Fireworks | `;stopfireworks` | Never |

A nuke and meteors only push people, and a tornado carries them and sets them down. A tsunami sweeps them away and puts them down, and an avalanche buries them until they have dug themselves out. The lava and the falling rocks of a volcano do hurt, and so does the wave of a flood. A black hole swallows people, and they come back at a spawn. You can change the harm for the first seven, with `yes` or `no` at the end:

```text
;nuke bob medium yes
;tornado e3 me yes
;meteors 3 me yes
;volcano 2 me no
;flood 18 30 no
;tsunami 3 me yes
;avalanche 3 me yes
```

> [!WARNING]
> `;volcano` and `;flood` hurt people unless you say `no`. In a server with new players, use `;volcano 2 me no` and `;flood 18 30 no`.

**These are never hurt,** also when harm is on:

- you, if you started it,
- everybody with your role or a higher one,
- people with god mode, from `;god`,
- people with a force field, from `;forcefield` or right after they spawn, if your game gives them one.

They can still be pushed. If you turn harm on, everybody else near it can be hurt or defeated, so tell players before.

The command bar and the panel ask before every disaster. Chat doesn't ask, so it refuses nukes, the strongest of the others, and tornadoes and meteors with harm on. A volcano and a flood also hurt when they come from chat.

## How to start one

First the strength, then whose place it is, then `yes` or `no` for harm. The nuke and the black hole have the player first, and a flood comes over the whole map, so it takes no player. You can leave out what you don't need from the end. Without a name it happens in front of you.

### Nuke

<p align="center"><img src="images/nuke.gif" width="560" alt="A nuke in the preview: a flash, a fireball and a cloud"></p>

```text
;nuke
;nuke bob large
```

Sizes are `small`, `medium` and `large`. A siren sounds for 10 seconds, then it goes off. With harm on it defeats people close to it, and still pushes those farther away. You can start one every 3 minutes, and only from the command bar or the panel. Leave out the siren with `Config.NukeSiren = 0`.

### Tornado

<p align="center"><img src="images/tornado.gif" width="560" alt="A tornado in the preview, moving over the ground"></p>

```text
;tornado
;tornado e5
;tornado e2 bob
```

From `e1`, a thin rope, to `e5`, a huge wedge. `e3` is what you get without one, and `e4` has several funnels. It touches down after 9 seconds and lifts people who are too close. Walls are a shelter. People who sit or are in jail stay where they are.

### Meteors

<p align="center"><img src="images/meteors.gif" width="560" alt="Meteors falling in the preview"></p>

```text
;meteors
;meteors 1
;meteors 5 bob
```

| Strength | What falls |
| --- | --- |
| 1 | Shooting stars, and nothing lands |
| 2 | A few small rocks |
| 3 | A shower |
| 4 | A bombardment |
| 5 | A bombardment with one giant |

With harm on, people behind something solid are safe.

### Volcano

<p align="center"><img src="images/volcano.gif" width="560" alt="A volcano erupting in the preview"></p>

```text
;volcano 2 me no
;volcano 3 bob
```

`1` is small, `2` large and `3` huge. It grows out of the ground, and erupts about 20 seconds after you start it. It needs open, level ground. If there isn't enough room, you get a smaller one, or an answer that says so.

The first line harms nobody. The second one does: standing in the lava takes a fifth of somebody's health every half second, and falling rocks hurt too.

### Flood

<p align="center"><img src="images/flood.gif" width="560" alt="A flood in the preview: a brown wave rolls over a street, and the water stays"></p>

```text
;flood 18 30 no
;flood
;flood 40 20
```

First how many studs the water rises, from `6` to `60`, then for how many seconds it stays high, from `5` to `60`. Without them it is `18` and `30`. A wave comes over the whole map and sweeps people away. They tumble, come up again, and can swim, dive and jump out onto a roof. At the end the water takes them back and puts them down.

The first line harms nobody. With the others, the wave costs health, and so do being thrown against a wall and running out of air. That is after 15 seconds under water, and a sign shows how much is left. Most people live through `18`, and few through `40`. Whoever stands on a high roof is safe.

### Tsunami

<p align="center"><img src="images/tsunami.gif" width="560" alt="A tsunami in the preview: a high dark wave with a white crest rolls towards a beach"></p>

```text
;tsunami
;tsunami 5
;tsunami 3 east
;tsunami 3 bob yes
```

One huge wave, instead of water that rises. A siren sounds, the water at the shore draws back, and then you see it come from the edge of the map for about 15 seconds. It breaks, runs through the streets as white water, gets lower and slower the farther it comes, and stops. A moment later all of it flows back out and pulls people with it.

`1` reaches to the knee and still takes people's feet away. `3` is what you get without a number, and `5` goes over roofs. It comes from the sea if your map has water, and otherwise from where you look. Terrain water counts, and so does a large part with a name such as `Ocean`, `Water` or `Lake`. You can also name whom it comes for, or a side: `north`, `east`, `south` or `west`.

It hurts nobody unless you say `yes`. Whoever gets up on something high, or behind a strong wall, comes off best.

### Avalanche

<p align="center"><img src="images/avalanche.gif" width="560" alt="An avalanche in the preview: a cloud of snow boils down a mountain towards a village"></p>

```text
;avalanche
;avalanche 5
;avalanche 3 north
;avalanche 3 bob yes
```

If there is a slope near you, or near whom you name, it comes down there. There is a crack, a slab of snow breaks off, and a white cloud with heavy snow below it rolls down. **Without a slope it comes over flat ground from the edge**, which looks like a wall of snow and less like a mountain. The answer says which of both it is.

It has two sides, so run sideways and not away from it. The air in front of it pushes people and turns the screen white. When it stops, whoever it has caught is stuck in the snow up to the chest. Moving and jumping digs them out within a few seconds, and it is quicker when somebody walks around right next to them. Nobody is stuck for more than about 12 seconds. The snow stays for a while and melts. In a large hall that it runs over, nobody is touched.

It hurts nobody unless you say `yes`.

### Black hole

<p align="center"><img src="images/blackhole.gif" width="560" alt="A black hole opens in the night sky in the preview, with a glowing disk around it"></p>

```text
;blackhole
;blackhole bob 40
```

It opens above the ground for `20` seconds, or for as many as you say, from `10` to `60`. It draws in loose things and people below your role. From a distance they can walk away from it. Who gets too close is lifted, stretched and swallowed, and comes back at a spawn a moment later. It never costs health. Whoever stands under a roof or has god mode is left alone.

### Earthquake

<p align="center"><img src="images/earthquake.gif" width="560" alt="An earthquake in the preview: the ground cracks and dust rises"></p>

```text
;earthquake
;earthquake 9
```

From `1`, which hardly anybody notices, to `9`. `6` is what you get without a number, and makes people stumble. From `7` on the ground seems to tear open and people fall over. Nobody is ever hurt. Loose things hop and are put back. The stronger ones have aftershocks.

### Sandstorm

<p align="center"><img src="images/sandstorm.gif" width="560" alt="A sandstorm in the preview: a brown wall rolls over a street"></p>

```text
;sandstorm
;sandstorm extreme
;sandstorm light bob 30
```

A wall of sand comes from the horizon and is there after 17 seconds. Then nobody sees far until it clears, `60` seconds later or after as many as you say, from `15` to `300`.

| Strength | How far you see |
| --- | --- |
| `light` | 150 studs |
| `strong` | 85 studs, with a little lightning. You get this without one |
| `extreme` | 50 studs. It gets dark, with lightning in the dust |

Walking against the wind is slow, and walking with it is fast. Nobody is lifted or hurt, and nobody is moved while they stand still. A wall is a shelter. With a name, it comes from where that player looks.

## Shows in the sky

Only to look at. They work at any time of day and with any sky, and afterwards the light is as it was. One of the two at a time.

### Eclipse

<p align="center"><img src="images/eclipse.gif" width="560" alt="An eclipse in the preview: the moon covers the sun, and the sky gets dark"></p>

```text
;eclipse
;eclipse 60
```

The moon covers the sun after 27 seconds, for `30` seconds or as many as you say, from `5` to `120`. It gets dark, stars come out, and there is a sunset all around. At night the sun comes up for it, and goes down again afterwards. Bots stop and look up. `;night` ends it.

### Aurora

<p align="center"><img src="images/aurora.gif" width="560" alt="A green aurora in the preview, over a street at night"></p>

```text
;aurora
;aurora violet
;aurora storm 300
```

Curtains of light in the north for `120` seconds, or from `20` to `600`. By day it gets night first, only as people see it, and day again afterwards. `;day` ends it.

Styles are `green`, `violet`, `red`, `blue`, `rainbow`, `storm`, which is bright, fast and also over your head, and `calm`.

## Weather and light

<p align="center"><img src="images/storm.gif" width="560" alt="A storm with lightning in the preview"></p>

| Command | What it does |
| --- | --- |
| `;rain`, `;snow`, `;storm` | Change the weather. The lightning of a storm hurts nobody |
| `;clearweather` | Ends it |
| `;day`, `;night`, `;time 18:30` | Change the time of day |
| `;fog 200` | Hides everything farther away than 200 studs. `;nofog` ends it |
| `;restorelighting` | Puts back the light that your game had |

If your map has very high walls, wind leaves a dry strip next to them and the clouds hide their upper part. Press `F4`, open **Settings** and **Games and photos**, and look for **Weather**. In Studio it is this in `Config`:

```lua
Config.Weather = {
	Wind = 0,           -- percent of the usual, 0 falls straight down
	CloudHeight = 1200, -- studs above the camera
}
```

## Fireworks

<p align="center"><img src="images/fireworks.gif" width="560" alt="Fireworks at night in the preview"></p>

```text
;night
;fireworks
;fireworks me long gold
```

A show is `short`, `medium` or `long`, which is about 35, 60 or 95 seconds. For the style, try `classic`, `gold`, `colorful` or `quiet`, or only one kind, such as `willow`, `palm` or `ring`. They look best at night.

## Lightning

```text
;smite bob 0
;smite bob
```

The first line is only a show. **The second one defeats bob.** Write a number to take away only so much health: `;smite bob 30`. Nobody next to them is harmed.

## Small effects

| Command | What it does | End it |
| --- | --- | --- |
| `;party` | Lights, confetti and dancing for 20 seconds | `;unparty` |
| `;disco 60` | Moving lights for a minute | `;unparty` |
| `;rocket bob` | Straps a rocket to somebody | |
| `;launch bob 200` | Throws them up. They come down gently | |
| `;explode bob` | **Defeats** bob, and nobody else | |
| `;clearfx bob` | Ends every fun effect on bob, and gives him his normal size | |

## Before you use them in a public game

- **People who don't like shaking or flashing** can turn the shaking down with `;screenshake low` or `;screenshake off`. See [Look and feel](Look-and-Feel.md).
- **Tell Roblox about violence.** Effects that hurt or defeat people can matter for the answers in your game's maturity questionnaire. [Your responsibilities](Your-Responsibilities.md) says more.
- **Turn off what you don't want.** For example, `Config.Commands = { explode = { Disabled = true } }` removes `;explode`. See [Settings](Settings.md).

## See also

[All pages](Home.md#all-pages) · [Tools, clones and bots](Tools-Clones-and-Bots.md) · [Look and feel](Look-and-Feel.md) · [Command list](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md)
