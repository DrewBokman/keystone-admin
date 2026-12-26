# The interface

The client code is in `src/Client`. A folder only uses the ones above it, and `Tests/Layers.spec.luau` checks that.

| Folder | What is in it |
| --- | --- |
| `Core` | States, scopes, instances, lists, and what is known about the device. Nothing about looks. |
| `Theme` | The active theme as states (`Theme`), springs (`Motion`), and loading themes (`Library`). |
| `Components` | Buttons, fields, lists and other parts. Each is a function `Component(scope, options)`. |
| `Stores` | What is known and open: windows, toasts, people, history. They never make instances. |
| `Sounds` | Plays what is in `Shared/SoundList.luau`. The shell and effects use it, components never do. |
| `Shell` | The windows every app shares, `Floating` for making one, and `Interface`, which starts what everyone has. |
| `Apps` | The command bar and the panel. They don't know of each other. |

What belongs to one feature is in `src/Features/<Name>/Client` instead, in folders with the same names and rules, and its
page of the panel in `Panel`. [ARCHITECTURE.md](ARCHITECTURE.md#where-things-are) has the map.

`Staff.luau` starts the command bar, the panel, the buttons in the top bar and questions. Only people with a role are sent
those, see [ARCHITECTURE.md](ARCHITECTURE.md#what-a-player-is-sent). So nothing in `Interface` may require them.

`Report.luau` starts the button that everybody has for reporting a player, with its form. Players get only that, so it may
not require anything of staff either. Staff's part gives it a number and a way to the page with reports, by
`Stores/Report.Shortcut`.

Data goes one way. Stores hold states, components show them, and a press calls a store. The client never changes
anything on the server itself: every action is a command, `Runner.Run("kick bob")`.

- A **state** holds a value and tells others when it changes. Options accept a value or a state.
- A **scope** owns what has to end together. Destroying it removes instances, connections and springs.
- A **spring** is a state that moves. It can be sent elsewhere at any moment.

```lua
--- Mutes someone, or unmutes them if they already are.
return Theme.component("MuteButton", function(scope, options)
	return Button(scope, {
		Label = State.computed(scope, { options.Muted }, function(muted)
			return if muted then "Unmute" else "Mute"
		end),
		OnActivated = function()
			Runner.Run(`{if options.Muted:get() then "unmute" else "mute"} {options.Name}`)
		end,
		Props = options.Props,
	})
end)
```

For a choice between values there are three components. `Choices` shows a few of them next to each other. `Menu` opens a
longer list next to anything, over everything else, and `ComboField` is a field to type in that has such a menu. `Menu`
takes care of the keys, gamepads, small screens and closing by itself.

Colours, fonts, text sizes and radii come from `Theme`, never from a literal. The header of each module explains its
options. To see the result, run `lune run Tests/Preview/capture.luau gallery`; `Tests/Preview/README.md` has the rest.

## The page for settings

`Features/Settings/Client/Panel/GameSettings` is the Settings page for whoever may set up the experience.
`Features/Settings/Client/Panel/Settings` is what everybody chooses for themselves, and one of its entries. Nothing in
either lists the settings of the experience: they come from the server with their texts, rules and groups, so a new one
shows up by itself.

| Module | What it is for |
| --- | --- |
| `Stores/GameSettings` | What was read, what isn't saved yet, the review and saving. `Values` in it says what counts and where from. |
| `List`, `Group`, `Row` | The groups and the search, the settings of one, and the lines of one setting. |
| `Controls` | One control for each kind of rule, from `Switch`, `Select`, `NumberField`, `ComboField`, `KeyField` and `ColorField`. |
| `Roles`, `RoleDetails`, `CanUse`, `Commands`, `CommandDetails` | Roles with what they can use, and commands with who can use them. |
| `Rights`, `Ticks` | Turn a tick into the shortest list of permissions that means the same. |
| `Review`, `Bar` | What saving does, and the bar with what isn't saved yet. |
| `History`, `Export`, `ConfigText` | What was changed, and everything as text for `Config.luau`. |

With a gamepad, `Shell/Selection` selects what is nearest when what was selected goes away, and B takes the same step back
as Escape.

The page never decides what is allowed. The server reviews the changes, and again when they are saved.
