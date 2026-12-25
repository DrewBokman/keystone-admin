# Wiki art

Draws the moving pictures of the wiki: the banner, the header and the icon of every page, the keys and the divider. They
are plain SVG files without scripts, so GitHub shows them as they are.

```sh
cd scripts/wiki-art
npm install                    # once: fontkit, which reads the fonts
node build.mjs                 # all pictures, into wiki/images
node build.mjs hero header-dex # only those whose name starts like this
```

| File | What is in it |
| --- | --- |
| `hero.mjs` | The banner: the lines that are typed, and what happens on the street after each. |
| `headers.mjs` | One entry for each page: its name, icon, sentence for screen readers and small scene. The icon is also a tile for `wiki/_Sidebar.md`. |
| `small.mjs` | The divider, the keys, and where the folder belongs in Studio. |
| `bar.mjs` | The command bar, with the measures of the real one. |
| `parts.mjs` | People, houses, toasts, toggles and other parts that several pictures use. |
| `kit.mjs` | Drawing: shapes, text, icons and movement. |
| `motion.mjs` | The springs from `src/Client/Theme/Motion.luau`, as keyframes. |

## A header for a new page

Add an entry to `PAGES` in `headers.mjs`, named like the page in lower case, and run `node build.mjs header- tile-`. A scene
has a space of 270 by 116 and gets the drawing. This one is a dot that pops up after a second:

```js
"my-page": ["My page", "Bolt", "One sentence about it.", (art) =>
	art.move(art.circle(135, 58, 20, { fill: Accent }), {
		around: [135, 58],
		scale: [0, [1, 1, Pop], [8.5, 0, Close]],
	})],
```

A track starts with a value, and every step after it says when it starts, where it goes, and how: with a spring, in a
number of seconds, or at once with `Step`.

## Good to know

- Colours come from `src/Themes/Graphite.luau` and fonts from `Tests/Preview/fonts`. Build again when they change.
- A phone shows a banner at 40% of its size, so don't write anything small on one.
- Letters are drawn as outlines, because a picture on GitHub can't load a font.
- Somebody who asked their device for less movement sees one still moment, which is `still` in `new Drawing(...)`.
- Look at a picture as an `<img>` on a white and on a dark page before you commit it. Browsers cut an `<img>` off from
  everything around it, as GitHub does.

The other pictures in `wiki/images` are films and screenshots of the [preview tool](../../Tests/Preview/README.md).
