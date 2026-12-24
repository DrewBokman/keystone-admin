# Running code

Keystone can run Luau that someone types in the game: on the server, or on players' devices. It is made for trying
things and fixing a live server. It is **off** until you turn it on in `src/Config.luau`:

```lua
Config.CodeExecution = {
	Enabled = true,
	Server = true,
	Clients = true,
	MaxCodeLength = 50000,
	Maximum = { Busy = 5, Timeout = 0, Steps = 0, Rate = 0, Memory = 0 },
}
```

## Before you turn it on

**Whoever has `developer.run` has full control of the live game.** Their code can do everything your own scripts can:
read and overwrite saved data, give away or delete what players own, ban people, spend what your scripts may spend, and
send data to other servers and websites if HTTP requests are allowed. Keystone's ranks, Dex's rules and the limits below
don't hold back someone who means harm. Neither does the log, see [What it can't do](#what-it-cant-do).

- Give it only to people who may also publish the experience, and turn it off again when you don't need it.
- The setting is read once, when a server starts. Nothing in the game can turn it on: no command, page, saved setting or
  call of the API. Servers that are already running keep what they started with.
- While it is off there is nothing to find. The commands don't exist, Dex has no editor, the panel has no page, and the
  compiler is neither loaded nor sent to anyone.
- In Studio everyone is an owner by default, and so can run code there once it is on.

`Server` and `Clients` turn off one of the two places.

## Who may do what

| Permission | |
| --- | --- |
| `developer.run` | Run code on the server, and save, change and delete scripts. |
| `developer.runclient` | Run code on your own device and on those of people with a lower role. |
| `developer.code` | Open the page, and see, stop and limit code that you or people with a lower role started. |

Only `"*"` and their exact names give these. `"developer.*"` doesn't, so that a role that got it for Dex isn't suddenly
able to run code. Permission, role and setting are checked at every run, whichever way it was started. Code is stopped
when the person who started it leaves or loses the permission.

## Commands

The page **Code** in the panel (`;code`) does all of this with buttons, and each button sends one of these commands.

| Command | |
| --- | --- |
| `run <code>` (`s`, `script`) | Runs code on the server. |
| `runwith <limits> <code>` | The same with limits of its own. |
| `runclient [players] <code>` (`cs`, `ls`) | Runs code on your device or on those of others. |
| `runclientwith <limits> <players> <code>` | The same with limits of its own. |
| `code` (`coderuns`) | Shows what is running. |
| `stopcode [id]` | Stops one run by its number, `all` you may stop, or without a number what you started. |
| `limitcode <id> <limits>` | Changes the limits of code that is running. |
| `scripts [search]` | Shows the saved scripts. |
| `runscript <script> [where]` (`rs`) | Runs a saved script where it is meant to run, on the `server` or on players' devices. |
| `savescript <name> <code>` | Saves code as a new script. |
| `updatescript <script> <revision> <code>` | Replaces its code, if it still is at that revision. |
| `renamescript <script> <name>`, `copyscript <script> <name>` | |
| `describescript <script> [text]` | Says what it does. |
| `placescript <script> <server or client>` | Where it runs unless told otherwise. |
| `limitscript <script> [limits]` | Its limits. Without any it follows the defaults. |
| `delscript <script>` (`deletescript`) | Deletes it. Asks first. |
| `codelimits [limits]` | Shows or sets the limits that new code starts with, on every server. |

```text
;run 1 + 1
;run for _, part in workspace:GetDescendants() do if part.Name == "Old" then part:Destroy() end end
;runclient bob print(workspace.CurrentCamera.CFrame)
;runwith long,rate=20k while true do task.wait(1) print(#game.Players:GetPlayers()) end
```

Everything after `run` is the code, exactly as you typed it, with its quotes, `&&`, `%` and `;`. An expression answers
with its value.

For `runclient`, the first word names players if it could be a name or a word such as `all`, and more code follows it.
Put `@` in front to be sure, as in `runclient @bob print(1)`, or write `me`.

## What code can use

Roblox's globals, and:

| | |
| --- | --- |
| `player`, `character` | The person who runs it and their character. On a device they are those of its player. |
| `connect(signal, callback)` | Like `signal:Connect(callback)`, but disconnected when the code is stopped. |
| `own(instance)` | Destroys the instance when the code is stopped. Returns it. |
| `print`, `warn` | Go to the person who ran it and not to the console. |

`require` gives it Keystone's API but none of its other modules, and `getfenv` doesn't lead to them either. On the server
that keeps accidents away and is no protection: code can still delete Keystone's instances or change its saved data.

Output goes to the person who ran the code, and is shown to them as plain text. `developer.code` also lets those above
them open it. Each run keeps its newest 300 lines, and a line can have 1,000 characters.

## Saved scripts

Saved scripts are shared by everyone who may run code, on all servers of the experience. There can be 100, with 1,000,000
characters in total. They never run by themselves.

- When two people change the same script, the second to save is told so and keeps what they wrote. Nothing is overwritten.
- Commands need the complete name of a script, in quotes when it has spaces. Tab completes it.
- They are kept in a DataStore. If that fails or is off, saving says so, and nothing is shown as saved that isn't.
- They are saved with the user ID of the person who last changed them. For a request to erase someone's data, call
  `Forget(userId)` of `Server/Code/Scripts`. It removes the ID and leaves the script. Look through the code itself as
  well, since it can name anyone.

## Limits

Lumen, which runs the code, counts steps: one for every turn of a loop and every call of a function. Every so many steps
Keystone compares what the code has used with its limits, and stops it if that is too much.

| Limit | Written | |
| --- | --- | --- |
| Without a pause | `busy` | Seconds until the next `task.wait` or other pause. The server stands still that long. |
| Time in total | `timeout` | Seconds since the start. **Waiting counts too.** |
| Steps in total | `steps` | They add up until the end, so code that goes on reaches any number at some point. |
| Steps per second | `rate` | An average over 5 seconds. |
| Memory | `memory` | Megabytes more than at the start, of all scripts together. It is a rough limit. |
| Check every | `every` | Steps between two looks. Fewer stop it sooner and make it slower. |

| Preset | busy | timeout | steps | rate | memory | every |
| --- | --- | --- | --- | --- | --- | --- |
| `quick` | 0.25 | 5 | 1m | | 50 | 256 |
| `normal`, the default | 1 | 300 | 50m | | 200 | 256 |
| `long` | 0.25 | | | 50k | | 256 |
| `none` | 10 | | | | | 1024 |

Use `long` for loops with `task.wait` and for events. A total, of time or of steps, would end them sooner or later even
though they do little. `none` still has a limit for code that never pauses, since otherwise nothing could stop it.

Write a preset, changes to it or both: `quick`, `normal,timeout=60`, `steps=5m,busy=0.5`. `Maximum` in the config caps
each of them for everyone, also where a preset or a saved script has none.

Limits of running code can be changed at once, except `every`, which needs a restart. What it has used so far still
counts. With new defaults, code that is running already keeps its limits.

A script stops at its limit with everything it started: other threads don't go on, and functions connected with
`connect` are disconnected.

## What it can't do

- **It can't interrupt one call into Roblox.** `string.rep` with a huge number or a slow pattern runs to its end.
- **What the code did stays done.** Stopping doesn't bring back what it deleted.
- **Functions connected with `:Connect` stay connected** after a stop. They do nothing any more but put an error in the
  console every time. Use `connect` instead.
- **The log is no proof against code on the server.** It notes who runs what before the code starts, but it is kept in
  memory and only has the newest entries. Code can push those out by having commands logged, or end the server. The list
  shows the first 600 characters, and opening an entry up to 20,000.
- **What a device reports is a claim.** Its player controls it and could change the game there, so output, steps and state
  from it can be made up. The page says so. Stopping asks the device first and takes the code's container away 3 seconds
  later. An exploiter can keep running anything on their own device, as they could without Keystone.
- Code can be read by the player whose device it runs on. Don't put secrets in it.

## Building without it

Roblox's Creator Store has rules about models with a Luau interpreter in them. For a model that you upload there, build
the one without Lumen:

```sh
rojo build model.nolumen.project.json -o Keystone-NoLumen.rbxm
```

It works the same, apart from this. If the setting is on, the server prints a warning and leaves it off. To add it later,
copy the `Lumen` folder from `src/Server` to `Keystone.Server`.

[Lumen](https://github.com/DrewBokman/Lumen) is copied unchanged, with its licence. To update it, run
`scripts/update-lumen.sh <checkout of Lumen>` and then `./check.sh`. The server uses `LumenLuau`, which compiles and runs
code. A device only gets `LumenVM`, less than half as large, together with the finished bytecode, and only when code is run
there.
