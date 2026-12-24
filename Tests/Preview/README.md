# UI preview

Renders the real client UI to PNG without Roblox Studio. The harness runs the client code, `Tests/Harness/Layout.luau`
computes every absolute position and line of text, and `render.mjs` paints the result.

## Usage

Run from the repository root:

```sh
lune run Tests/Preview/capture.luau              # lists the scenarios
lune run Tests/Preview/capture.luau bar          # plays those whose name contains "bar" and paints their pictures
lune run Tests/Preview/capture.luau all --scale 1
```

Pictures end up in `Tests/Preview/out` as `<scenario>-<shot>.png`, next to the snapshot they were painted from. The
command fails when a scenario raises, or when the world reported an error or warning.

A scenario is a file in `scenarios/` that returns a table, or a list of them:

```lua
local Harness = require("../../Harness")
local session = require("../session") -- boots Keystone with a few people on the server

return {
	name = "panel",
	viewport = Harness.types.Vector2.new(844, 390), -- optional, as are platform = "touch" and backdrop = "dark"
	run = function(harness, capture)
		local world, client, players = session(harness)
		client:tapKey(Harness.types.Enum.KeyCode.F4)
		world:run(1)
		capture(client, "open")
		capture(client, "close-up", { crop = "Panel", scale = 3, backdrop = "all" })
	end,
}
```

Movement is judged from film strips: every frame of a stretch of time on one sheet. `run` gets a third argument for them:

```lua
run = function(harness, _, film)
	...
	client:tapKey(Enum.KeyCode.F4)
	film(client, "opening", { seconds = 0.4 }) -- also every = 1 / 20, columns = 6, crop and backdrop
end,
```

`UIBlur` and the `BlurEffect` behind dialogs are painted too. That says what a design will look like, not that Roblox
draws the blur the same way.

Create worlds with the `harness` that `run` receives: it applies the viewport and platform. `scenarios/notes.luau` shows
the small app in `Harness/Fixtures/Notes`, which makes it a quick check of the harness and the painter themselves.

To paint a snapshot again with other options, or one that a test wrote with `client:snapshotGui()`, call the painter:

```sh
node Tests/Preview/render.mjs Tests/Preview/out/panel-open.json --crop Panel
lune run Tests/Preview/gallery.luau gallery.json         # a sheet with every painter feature
node Tests/Preview/render.mjs gallery.json
```

The snapshot format is described in `Tests/Harness/Snapshot.luau`. All but `--out` also work after `capture.luau`:

| Option | Meaning |
| --- | --- |
| `--out <path>` | Output PNG, or a directory for several snapshots. Default: next to each snapshot. |
| `--backdrop <name>` | `game` (default), `light`, `dark`, `none` (transparent), or `all` for game, light and dark. |
| `--scale <n>` | Device scale factor, default 2. |
| `--crop <what>` | `x,y,w,h` in screen pixels, or the name of an instance (adds a 24 px margin). |
| `--assets <dir>` | More directories with stand-ins for image assets. |
| `--no-topbar` | Leaves out the Roblox topbar buttons that the game backdrop shows. |
| `--svg` | Also writes the GUI as SVG, which is handy for looking up exact geometry. |

Needs `lune` and the `playwright` npm package with Chromium. `render()` and `buildPage()` can be imported as well.

`render.mjs` prints warnings for images without a local file, text that does not fit its box, unknown fonts, and
features it cannot paint. They are usually worth reading before looking at the picture.

### Images

Player thumbnails become a neutral drawn face. For anything else, put `<asset id>.png` (or `.jpg`, `.webp`, `.svg`)
into `Tests/Preview/assets/`; `rbxasset://` paths use the file name without extension. Images without a file are drawn
as a magenta box with their id, so a missing icon cannot go unnoticed.

## Checks

```sh
lune run Tests/Layout.spec.luau            # layout engine against hand-computed Roblox results
node Tests/Preview/check-metrics.mjs       # painted text width equals measured text width
```

## Fonts

`fonts/` holds open fonts with their licences (SIL OFL 1.1) and `metrics.luau`, generated from the same files by
`fonts/generate-metrics.py`.

| Roblox family | Painted with |
| --- | --- |
| BuilderSans | Figtree. Judging by the specimen in the creator docs, Builder Sans is 5 to 8 % narrower at the same cap height, so text that fits here should fit in Roblox. |
| RobotoMono | Roboto Mono, the same typeface. |
| anything else | One of the two, with a warning. |

Weights that a Roblox family does not ship resolve to the nearest one it has. BuilderSans has no italics, so `<i>` stays
upright as it does in Roblox.

## Known approximations

Layout

- TextSize is taken as ascent plus descent, which is how Roblox scales its fonts. The exact ratio of Builder Sans is not
  public; Figtree's 1.2 is used.
- Kerning and ligatures are ignored in both measuring and painting. Lines break at whitespace only.
- Extra `LineHeight` is split evenly above and below a line.
- Automatic size counts a child's offset position and size. Scale parts relative to the automatic axis count as zero, so
  a child centred with an anchor point contributes only the part right of or below the anchor.
- `AutomaticSize.XY` with `TextWrapped` wraps only at a `UISizeConstraint.MaxSize`.
- `UIPageLayout` shows the pages at rest, without its animation. `UITableLayout` raises an error.
- The topbar is 58 px high and its free area starts 164 px from the left. There are no notches or rounded screens.

Painting

- While the on-screen keyboard is up, a stand-in of the same height is drawn. Real ones differ per device, and some have
  a row of suggestions above the keys.
- The Roblox topbar and that keyboard are painted over the GUI, as Roblox does.
- A `UIStroke` on a `CanvasGroup` is drawn outside the group's bounds and fades with it.
- Children with a negative `ZIndex` are painted behind their parent's background (`ZIndexBehavior.Sibling`).
- A `UIGradient` on an image applies its transparency only. Conical gradients are painted as linear ones.
- Sliced and tiled images are stretched. Hover and press tints of `AutoButtonColor` are not drawn.
- The text selection of a `TextBox` is not drawn. The caret is, without blinking, except in a box whose text is hidden:
  the engine then draws neither. A focused `TextBox` with `ClipsDescendants` scrolls just
  far enough to show the caret; the engine may keep more context around it.
- Glyphs missing from the font use whatever the system has, centred in a fixed advance.
- BillboardGui and SurfaceGui are laid out at the screen origin in pixels, not projected.
