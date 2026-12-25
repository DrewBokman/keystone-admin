![Films and photos](images/header-films-and-photos.svg)

Let the camera fly smoothly between points that you set, for a trailer. Or stop the moment and take a good picture.

You need to be Helper to make and save films and to take photos, and Admin to show a film to others. You can let every player use photo mode.

## Make a film

<p align="center"><img src="images/film.png" width="720" alt="A film being made in the preview: a line with six numbered points winds through a village, and the card with the points is at the bottom"></p>

1. Type `;film`. Your character stays where it is, and you fly the camera.
2. Fly to where the film should begin, and press **Add point**.
3. Fly on, and add more points. A line shows the way.
4. Press **Play**. Everything else goes off the screen until the flight is over, or until you press any key.

Now record your screen, for example with Roblox's own recorder or with a program on your computer. Keystone doesn't record. Print Screen, the function keys, Shift, Ctrl and Alt don't end the flight, so you can start a recording with them.

| | Keyboard and mouse | Gamepad | Phone |
| --- | --- | --- | --- |
| Move | `W` `A` `S` `D`, `E` up, `Q` down | Left stick, A up, B down | Thumbstick |
| Look | Hold the right button | Right stick | Drag |
| Faster, slower | `Shift`, `Ctrl`, wheel | R2, L2 | |
| Zoom | Right button and wheel | D-pad | Two fingers |
| Tilt | `Z` and `C` | D-pad | Slider |
| Add a point | `P` | X | Button |
| Play | `Space` | R1 | Button |
| Use the buttons | Click | Y, and B to fly on | Tap |

Press a point, in the row or in the world, to change it: how long the way to the next one takes, how long the camera rests there, where it is in the order, or to move it to where you are now.

The camera slows down before a sharp turn, such as when it goes back the way it came. For an even flight, leave some room
between points and don't turn around in one of them.

The other buttons are for:

- **Lens:** zoom and tilt with sliders.
- **Ready-made moves:** around what is in the middle of the screen, towards it, or up.
- **Follow somebody:** the camera looks at them, or the points go along with them.
- **How it plays:** even speed, a gentle start and end, a loop, the shake of a hand, black bars, a 3-2-1, and whether everything else is hidden.
- **Saved films:** save it under a name, or open another one. The button says **Replace** when another film has that name.

`;unfilm` brings the camera back. Your points are still there the next time, until you leave the server.

## Show it to others

```text
;films
;playfilm intro
;playfilm intro all
;stopfilm all
```

They stand still and can't be hurt while they watch, and any key or tap skips it after the first half second. A film can take two minutes at most for others. Nobody can be shown one while they play a game.

If the film follows somebody, everybody sees themselves in it. To show one person to all, say who: `;playfilm hero all bob`.

`;removefilm intro` deletes a film, no matter who made it. Each place of your game has its own, up to 60.

## Take a photo

<p align="center"><img src="images/photo.png" width="720" alt="Photo mode in the preview, with eleven looks to choose from at the bottom"></p>

Type `;photo`. Characters, bots, sparks, smoke and fire stop, and you fly around them.

| Page | What you choose |
| --- | --- |
| **Look** | One of eleven looks, and how strong it is |
| **Lens** | Zoom, tilt and blur. Click what should be sharp. With a gamepad, L1 takes what is in the middle |
| **Light** | The time of day, and how bright it is |
| **People** | Hide the others, show the names that your game shows, and strike a pose |
| **Frame** | A frame, darker edges, and lines that help you compose |

**Take photo** makes a picture without buttons. Then you can save or share it, and Roblox asks you first. If your device can't do that, press `H` to hide the buttons and take a screenshot as usual.

**Only your own screen stands still.** The game goes on for everybody, and so does whatever your character is in. Shows of commands, vehicles, water and sounds go on for you too. Photo mode says at the top or bottom whether your character is safe. Staff always are.

Everything is as it was once you close it, also when you were defeated or moved meanwhile. If
your role changes, photo mode closes, and you can open it again with what your new role allows.

## Let everybody take photos

Press `F4`, open **Settings** and **Games and photos**, and turn on **Photo mode for every player**. In Studio it is this line in `Config`:

```lua
Config.Photo.ForEveryone = true
```

| In `Config.Photo` | At first | What it does |
| --- | --- | --- |
| `ForEveryone` | `false` | Lets every player use `;photo` |
| `Range` | `40` | Studs that players can fly away from their character, from 10 to 200. Walls stop them, so nobody can look into a locked room. Staff have no limit |
| `Safe` | `false` | Players can't be hurt meanwhile, for three minutes at most, and can't open it in a fight or a fall. When it is off, photo mode ends as soon as somebody hits them |

## Good to know

- **Staff who hide are never in a photo,** and no camera can follow them.
- **One thing at a time has your camera.** Opening a film ends `;freecam`, `;view` and a replay.
- **Names of films are checked by Roblox** like chat. You can save one new name a minute.

## See also

[All pages](Home.md#all-pages) · [Games](Games.md) · [Disasters and effects](Disasters-and-Effects.md) · [Settings](Settings.md)
