# Themes

Keystone comes with Graphite, Paper and Terminal. Everyone can pick one with `;theme paper`, and it is remembered.
`Config.Interface` has the one that people start with (`Theme`), whether they can change it (`AllowThemeChoice`) and an
accent colour for all of them (`Accent`).

## Making one

Add a ModuleScript to the `Themes` folder (`src/Themes` in the repository). Its name is what people type. Only say what
is different; the rest comes from the theme it extends.

```lua
return {
	Name = "Midnight",
	Extends = "Graphite",
	Tokens = {
		Colors = {
			Base = "#0F1424",
			Raised = "#182036",
			Hover = "#212B47",
			Pressed = "#2A3657",
			Line = "#2F3B5E",
			Accent = "#8FB4FF",
		},
		Radii = { Surface = 16, Control = 10 },
	},
}
```

With `Config.Hidden`, themes are sent to every player, since everyone may pick them. So don't put anything in this folder
that players shouldn't see. A theme's modules may require each other and what every player gets, such as `@Client/Core/New`,
`@Client/Theme` and the components in the list below that aren't only for staff. The command bar and the panel are only on
the devices of staff.

Mistakes appear in the output with the theme's name, and what can't be used falls back to the theme it extends. Every
part of the interface follows a change at once, with a crossfade.

Keep text readable: `lune run Tests/Themes.spec.luau` checks the contrast of every theme in the folder, also on windows
that show some of the game through them.

## Replacing components

A theme can also draw parts of the interface itself. The function gets the scope that owns what it makes, the options,
and the original to build on. It has to return what the original does: an instance, or a table such as
`{ Root, Time }` for a toast. If it fails, the original is used and the output says why.

```lua
local New = require("@Client/Core/New")
local Theme = require("@Client/Theme")

return {
	Name = "Underline",
	Extends = "Graphite",
	Tokens = {
		Colors = { Accent = "#F2B84B" },
		Radii = { Surface = 4, Control = 2, Chip = 2 },
		Motion = { Speed = 1.2, Bounce = 0.5 },
	},
	Components = {
		-- The usual button, with a line below it
		Button = function(scope, options, original)
			local button = original(scope, options)
			New(scope, "Frame", {
				Name = "Underline",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 2),
				BackgroundColor3 = Theme.color("Accent"),
				BackgroundTransparency = 0,
				Parent = button,
			})
			return button
		end,
	},
}
```

A button without a `Size` in `options.Props` has to be as wide as its label, usually with `AutomaticSize`. Nothing that you draw in
one may then be larger than the button itself, also not in a frame between them. In Studio, a picture that reached 10 pixels
past each edge made the button as wide as the whole row it was in. For light around it, use a `UIStroke` and a `UIShadow`,
which don't count, or only draw the picture when there is a `Size`.

`Terminal.luau` is a larger example. These can be replaced: Announcements, Avatar, Button, Checkbox, Chip, ChipRow,
Choices, ColorField, ComboField, CommandBar, Confirm, Countdown, Counter, EmptyState, Icon, IconButton, KeyField,
KeyHint, Label, Launcher, Legend, Listing, Marker, Meter, NumberField, Panel, Poll, ReportButton, ReportForm, Scroller,
Select, Skeleton, Slider, Sparkline, Spinner, Surface, Switch, Tabs, TextField, Toast, Toasts and VirtualList. The options of
each are described at the top of its module in `src/Client`.

## Tokens

Colours are written as `"#RRGGBB"`.

| Colors | |
| --- | --- |
| `Base` | Background of windows, toasts and dialogs. |
| `Raised` | Fields, chips and secondary buttons. |
| `Hover` | What the pointer is on. |
| `Pressed` | What is being pressed. |
| `Line` | Borders and dividers. |
| `Text` | Text. |
| `Secondary` | Less important text. Has to stay readable. |
| `Faint` | Decoration and disabled text only. |
| `Accent` | Focus, selection and command names. |
| `Primary` | Main button of a view. |
| `OnPrimary` | Its label. |
| `OnDanger` | Label of a dangerous button. |
| `Success` | Something worked. |
| `Warning` | Something needs attention. |
| `Danger` | Errors, and buttons that are hard to undo. |
| `Role` | Roles without a usable colour. |
| `Backdrop` | Darkens the game behind dialogs. |
| `Shadow` | Shadow of floating windows. |
| `Launcher` | The buttons in the top bar. |
| `OnLauncher` | Their icons. |
| `SyntaxPlayer` | Players in a command line. |
| `SyntaxSelector` | Groups of players, such as `all`. |
| `SyntaxValue` | Numbers, durations and choices. |
| `SyntaxText` | Reasons and other text. |
| `SyntaxInvalid` | What can't be understood. |
| `SyntaxGhost` | The suggested rest of a command. |
| `Series1`, `Series2`, `Series3`, `Series4`, `Series5`, `Series6` | Kinds of things in a chart, such as the parts of a score. Neighbours have to be easy to tell apart. |
| `Selected` | Background of what is selected. Mixed from `Base` and `Accent` unless it is set. |

| Others | |
| --- | --- |
| `Fonts` | `Regular`, `Medium`, `SemiBold` and `Bold`, and `Mono` and `MonoMedium` for command text. Each is a `Font`. |
| `TextSizes` | `Tiny`, `Small`, `Body`, `Title` and `Display`. At least 12. |
| `Radii` | Rounding in pixels: `Surface` for windows, `Control` for buttons and rows, `Chip`, and `Launcher`. |
| `Strokes` | Thickness in pixels: `Line` for borders and `Focus` for what a gamepad has selected. |
| `Density` | `Space` and `Controls` multiply the gaps, and the height of buttons and rows. |
| `Motion` | `Speed` and `Bounce` multiply those of every animation. A `Bounce` of 0 glides into place. |

| Surface | |
| --- | --- |
| `Solid`, `Blurred` | Transparency of windows without and with blur behind them. |
| `Blur` | Whether the theme wants blur. It is only used where `Config.Interface.Blur` allows it. |
| `BlurStrength`, `BlurTint` | `"Light"`, `"Medium"` or `"Heavy"`, and a colour that tints it. White doesn't. |
| `Shadow`, `ShadowSize` | Transparency and size of the shadow. |
| `Backdrop`, `SceneBlur` | How much a dialog darkens and blurs the game behind it. |
| `Selected` | How much of the accent is mixed into a selected background, from 0 to 1. |
