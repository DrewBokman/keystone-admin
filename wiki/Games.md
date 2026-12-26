![Games](images/header-games.svg)

Start hide and seek, tag, a race, a horde of zombies or a fight against a giant for everybody in the server, without building anything.

You need to be Admin to start one. Everybody can play, also people without a role.

## Starting a game

1. Type one of these:

   ```text
   ;hideandseek
   ;tag
   ;race
   ;zombies
   ```

2. Everybody gets a small card and can join or ignore it. The game begins after 20 seconds, or as soon as everybody has answered.
3. Those who joined are brought together, and there is a countdown.
4. At the end it shows who won, and everybody is back where they were before.

There is one game at a time.

| Command | Who | What it does |
| --- | --- | --- |
| `;joingame` | Everybody | Joins a game, some also after they have begun |
| `;leavegame` | Everybody | Leaves it, or says no to the card |
| `;startgame` | Admin | Starts now, without waiting for the others |
| `;stopgame` | Admin | Ends it, and brings everybody back |

**Without asking:** put `now` at the end. Then everybody with a lower role than you plays at once, such as with `;tag all 3 freeze now`.

## Hide and seek

```text
;hideandseek all 5
;hideandseek all 5 watch
```

The number is how many minutes it lasts. It needs two players.

- About one of every six players searches. The others have 30 seconds to hide, while the seekers can't see.
- A seeker finds somebody by touching them, or by clicking them from close by.
- Whoever is found searches as well. With `watch` they only watch.
- Near the end, the seekers get hints about where the last ones are, but never the exact place.
- Those who aren't found in time win.

## Tag

<p align="center"><img src="images/freeze-tag.gif" width="560" alt="Freeze tag in the preview: players are frozen in ice one after another, until everyone is frozen and the round ends"></p>

```text
;tag
;tag all 3 freeze
;tag all 5 infection
```

| Mode | How it goes | Who wins |
| --- | --- | --- |
| `classic` | Whoever is tagged is "it" | Whoever was free the longest |
| `freeze` | Whoever is tagged stands in ice until a friend touches them | The hunters if all are frozen, the others if time runs out |
| `infection` | Whoever is tagged joins the infected | The last ones who are still free |

Without a number it lasts 3 minutes. `freeze` needs three players, the others two. Tagging hurts nobody.

## Zombies

```text
;zombies
;zombies all 300
;zombies all 100 4 now
```

After `all` come how many zombies there are at most, then the minutes. Without numbers there are 100 of them for 4 minutes. One player is enough: alone you win when you are still alive at the end.

- Everybody has 10 seconds to run. Then the dead come out of the ground around them, out of sight where that is possible.
- Zombies run after whoever is near and slowly get faster and more. Your heart beats and the edge of the screen gets dark when they come close.
- Whoever they touch for a moment becomes a zombie, and hunts the others. So does whoever dies, or stays outside of the field. Nobody loses tools, and everybody looks as before when it is over.
- The last one alive wins. If time runs out, all who are still alive win.
- High places don't help for long: zombies climb on each other, or come out of the ground up there. Where even that doesn't work, the game says so, and whoever stays there becomes one of them.
- The end shows who was alive the longest and who caught the most.

A zombie that something has hurt shows a bar with how much health it has left.

Zombies are [bots](Tools-Clones-and-Bots.md#bots). Everything that works on bots works on them, such as the rocket launcher, the gravity gun and tornadoes, and they count toward `Config.Limits.Bots`. New ones come for those that fall.

## Race

<p align="center"><img src="images/race.gif" width="560" alt="A race in the preview: somebody runs through checkpoints, and the result is shown at the end"></p>

A race needs a course, which you set once by walking along it:

1. Stand where the race should start, and type `;racepoint`.
2. Walk to the first checkpoint, and type `;racepoint` again.
3. Go on like this until the finish. The last point is the finish.
4. Type `;race`.

```text
;racepoint undo
;racepoint show
;racepoint clear
;race all 3
```

`undo` takes away the last point, `show` lets you see the course for a minute, and `clear` starts over. The number after `all` is the laps: with more than one, the race goes around and ends at the start line. For that you need at least three points.

Points have to be at least 25 studs apart. The course is saved for each place of your game. A race lasts at most 10 minutes. After the first player is at the finish, the others have a minute.

## Boss fight

<p align="center"><img src="images/boss.gif" width="560" alt="A giant in the preview falls from the sky, stands up and roars"></p>

```text
;boss bob
;boss bob 5
;boss bob 3 all
;stopboss
```

A giant that looks like whoever you name falls from the sky or climbs out of the ground in front of you. Whoever it looks like doesn't have to be in the server. It has fifteen parts in every game, also where [people have six](Getting-Started.md#if-your-game-uses-r6). The number is how hard it is, from `1` to `5`. Without one it is `3`. After that you can say who fights.

- Everybody with a lower role than you is in the fight at once, and gets a blaster for as long as it lasts. Others get a button to join. Pressing the bar at the top lets anybody sit it out.
- **Nobody loses real health.** Everybody has 100 health of the fight, and it comes back when nothing hits them for a while. Whoever has none left kneels until somebody stands next to them for two seconds, or gets up alone, three times at most. Leaving and coming back doesn't give anybody new tries.
- Every attack shows on the ground first: get out of the red, and jump over the ring that comes out of a stomp.
- The glowing spot takes more than double. Once it breaks, the giant goes down on its knees for a moment, and the next spot is somewhere else.
- It has three phases, and is angry and faster in the last one. The more people really fight, the more it takes.
- Tools of your game hurt it as well, if they damage any character with a Humanoid. It never gets more than a little from one hit.
- It ends when the giant is defeated, when everybody is out, or after 9 minutes. A list shows who helped the most.

It steps and leaps around houses and changes nothing of your map. People with god mode and in force fields aren't touched. There is one boss at a time, and none during a game. Its small helpers are [bots](Tools-Clones-and-Bots.md#bots) and count toward `Config.Limits.Bots`.

## Good to know

- **The server decides** who was tagged or found, and how long a race took.
- **Your game is left alone.** Teams, leaderstats, spawns and tools stay as they are.
- **It has to be fair.** Nobody can play while they fly, walk through walls or are invisible, and nobody plays hide and seek with `;esp` on. If staff changed somebody's speed, type `;resetstats all` first.
- **Moving a player can take them out,** for example with `;bring`: out of a race always, and out of the other games when they leave the field.

## Settings

| In `Config.Games` | At first | What it does |
| --- | --- | --- |
| `InviteSeconds` | `20` | Seconds to answer the card, from 5 to 120 |
| `Area` | `200` | Studs around the start that hide and seek, tag and zombies are played in. 0 is the whole map |
| `Fireworks` | `true` | Fireworks for the winner, in games with three or more players |

## See also

[All pages](Home.md#all-pages) · [Disasters and effects](Disasters-and-Effects.md) · [Automation](Automation.md) · [Choosing players](Choosing-Players.md)
