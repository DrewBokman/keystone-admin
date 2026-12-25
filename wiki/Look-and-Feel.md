![Look and feel](images/header-look-and-feel.svg)

How Keystone looks, sounds and moves on your screen, and what you can change for yourself or for everybody.

## Themes

<p align="center"><img src="images/ui-themes.gif" width="720" alt="The panel and the command bar in Graphite, Paper and Terminal, one after the other (preview)"></p>

```text
;theme graphite
;theme paper
;theme terminal
```

| Theme | How it looks |
| --- | --- |
| Graphite | Dark. This is what everybody starts with |
| Paper | Light |
| Terminal | Amber text with square corners, and hardly any motion |

Your choice only counts for you, and is remembered. In `Config.Interface` you can set the theme that everybody starts with, one accent color for all themes, and whether people may choose:

```lua
Config.Interface.Theme = "Paper"
Config.Interface.Accent = "#5EC2B7"
Config.Interface.AllowThemeChoice = false
```

To make one of your own, see [docs/THEMES.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/THEMES.md).

## Sounds

```text
;sounds quiet
;sounds off
;sounds full
```

This is for the sounds of commands, such as announcements and explosions. Music that staff play with `;music` stays as it is. Staff change it for everybody with `;musicvolume 30`, and end it with `;stopmusic`.

As the owner you can turn sounds off for everybody or use your own, with `Config.Sounds`. [docs/SOUNDS.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/SOUNDS.md) lists all of them.

## Less motion

**Screen shake.** Explosions, thunder and disasters shake the camera of whoever is near. There is a fixed limit, however many go off at once, and in VR nothing shakes. Anybody can turn it down, and it is remembered:

```text
;screenshake low
;screenshake off
;screenshake normal
```

`Config.Interface.ScreenShake` is the most that anybody gets, and `"off"` turns it off for the whole game.

**Animations.** If you turned on reduced motion in Roblox's settings, Keystone follows it: windows fade instead of moving, and nothing shakes. Staff can also choose it under Settings in the panel, for as long as they are in the server.

## Capes

<p align="center"><img src="images/cape.gif" width="560" alt="A cape in the preview, moving like cloth while somebody runs"></p>

```text
;cape
;cape bob blue
;uncape bob
```

Only Admins can give capes at first. They move like cloth. If your device is slow, choose the simple ones, which only counts for your own screen:

```text
;capes simple
;capes smooth
```

Until you choose, that follows your graphics quality. [docs/CAPES.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/CAPES.md) has the details, also for using your own mesh.

## Phones, tablets and gamepads

On a phone the command bar sits above the keyboard, and the panel fills the screen with its pages at the bottom. [Panel](Panel.md#on-a-phone) has a picture. Both also work with a gamepad.

Under **Settings** in the panel, staff can also make everything larger, for as long as they are in the server.

## See also

[All pages](Home.md#all-pages) · [Panel](Panel.md) · [Settings](Settings.md) · [Disasters and effects](Disasters-and-Effects.md)
