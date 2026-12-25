![Running code](images/header-running-code.svg)

Keystone can run Luau that you type while the game is live, which is good for trying things and for fixing a server, and this page says how to turn it on and use it safely.

It is **off** until you turn it on.

> [!WARNING]
> Whoever may run code on the server has full control of your live game. They can read and overwrite saved data, take away what players own, and ban people. Keystone's roles and limits don't stop somebody who means harm. Give it only to people who may also publish your game.

## Turn it on

1. In Studio, open `Config` in the Keystone folder and find `Config.CodeExecution`.
2. Set `Enabled = true`.
3. Publish. Servers that are already running stay as they were.

It can't be turned on in the game, only off. Turn it off again when you don't need it.

In Studio everybody is an owner, unless you set `Config.StudioIsOwner = false`. So everybody in a Studio test can run code once it is on.

## Who may do what

| Permission | |
| --- | --- |
| `developer.run` | Run code on the server, and save and change scripts |
| `developer.runclient` | Run code on your own device, and on those of people with a lower role |
| `developer.code` | See and stop code that is running. It comes with each of the others |

Give them by their exact names. `"developer.*"` doesn't include them, but `"*"`, which the Owner role has, does.

Someone with `developer.runclient` can make the device of a lower player do whatever that player could do. So give it only to a role whose lower roles have nothing that it shouldn't have.

## Run something

Type one of these into the command bar:

```text
;run 1 + 1
;run workspace.Gravity = 50
;runclient me print(workspace.CurrentCamera.CFrame)
```

Everything after `;run` is code, exactly as you typed it. An expression such as `1 + 1` answers with its value. What you print comes back to you.

For more than a line, use the page. `;code` opens it:

<p align="center"><img src="images/code.png" width="720" alt="The panel's Code page with a script, and below it what the script printed (preview)"></p>

1. Write your code. The editor suggests names, and Tab or Enter takes one.
2. Press **Run**, or Ctrl+Enter.
3. Read the output below it.
4. **Stop** ends the code and everything that it started.

`Save` keeps a script for everyone who may run code, on all servers. Saved scripts never run by themselves. `;scripts` lists them, and `;runscript` runs one by its name.

## What code can use

Everything that Roblox has, and these:

| | |
| --- | --- |
| `player`, `character` | You and your character. On somebody else's device, that player and theirs |
| `connect(signal, callback)` | Like `signal:Connect(callback)`, but it ends when the code is stopped |
| `own(instance)` | Destroys the instance when the code is stopped, and returns it |

For example, a part that follows you until you press **Stop**:

```luau
local part = own(Instance.new("Part"))
part.Anchored = true
part.CanCollide = false
part.Size = Vector3.one * 2
part.Parent = workspace

connect(game:GetService("RunService").Heartbeat, function()
	if player.Character then
		part.CFrame = player.Character:GetPivot() * CFrame.new(0, 6, 0)
	end
end)
```

Use `connect` and not `:Connect`, because Keystone can only end the first.

## Limits

Code stops by itself when it uses too much: too long without a pause, too long in total, too many steps or too much memory. The usual limits are good for short code. For code that goes on, take the limits `long`:

```text
;runwith long while true do task.wait(1) print(#game.Players:GetPlayers()) end
;stopcode
```

`;stopcode` ends what you started.

## Good to know

- Stopping doesn't undo. What the code deleted stays gone.
- Each run is in the command log with its code, before it starts. Code on the server could change that log, so it is no proof against somebody who means harm.
- Code that runs on a player's device can be read by that player. Don't put anything secret in it.
- What a device answers can be made up by its player.
- Roblox has rules for models with a Luau interpreter on its Creator Store. If you want to upload your own copy there, build the one without it: `rojo build model.nolumen.project.json -o Keystone-NoLumen.rbxm`.

All commands, limits and keys are in [docs/CODE.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/CODE.md).

## See also

[All pages](Home.md#all-pages) · [Dex](Dex.md) · [Scripting API](Scripting-API.md) · [Roles and permissions](Roles-and-Permissions.md)
