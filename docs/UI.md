# The interface

The client code is in `src/Client`. A folder only uses the ones above it, and `Tests/Layers.spec.luau` checks that.

| Folder | What is in it |
| --- | --- |
| `Core` | States, scopes, instances, lists, and what is known about the device. Nothing about looks. |
| `Theme` | The active theme as states (`Theme`), springs (`Motion`), and loading themes (`Library`). |
| `Components` | Buttons, fields, lists and other parts. Each is a function `Component(scope, options)`. |
| `Stores` | What is known and open: windows, toasts, people, history. They never make instances. |
| `Sounds` | Plays what is in `Shared/SoundList.luau`. The shell and effects use it, components never do. |
| `Shell` | The windows every app shares, `Floating` for making one, and `Interface`, which starts it all. |
| `Apps` | The command bar and the panel. They don't know of each other. |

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
