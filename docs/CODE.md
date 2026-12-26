# Running code

Keystone can run Luau that someone types in the game: on the server, or on players' devices. It is made for trying
things and fixing a live server. It is **off** until you turn it on in `src/Config.luau`. In the game the creator can only
turn it off:

```lua
Config.CodeExecution = {
	Enabled = true,
	Server = true,
	Clients = true,
	MaxCodeLength = 50000,
	Maximum = { Busy = 5, Timeout = 0, Steps = 0, Rate = 0, Memory = 0 },
}
```

`MaxCodeLength` is in characters. `Maximum` caps the [limits](#limits) that people can choose, where 0 is no maximum.
`Busy` can't be more than 10, also with 0. A maximum for `CheckEvery` can be added.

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
- Once it is on, the names of its commands are in the list that commands in chat need. Every device gets that list, so
  someone who looks for it can tell. `Config.ChatCommands = false` avoids it.
- In Studio everyone is an owner by default, and so can run code there once it is on.

`Server` and `Clients` turn off one of the two places.

## Who may do what

| Permission | |
| --- | --- |
| `developer.run` | Run code on the server, and save, change and delete scripts. |
| `developer.runclient` | Run code on your own device and on those of people with a lower role. |
| `developer.code` | Open the page, and see, stop and limit code that you or people with a lower role started. Comes with each of the others, unless a role has `-developer.code`. |

Only `"*"` and their exact names give these. `"developer.*"` doesn't, so that a role that got it for Dex isn't suddenly
able to run code. Permission, role and setting are checked at every run, whichever way it was started. Code is stopped
when the person who started it leaves or loses the permission, also when a temporary role ends.

- A role with one of these permissions can only be given by someone who has that permission too, whatever its level.
- Saved scripts that are meant for the server are only shown to people with `developer.run`.
- **`developer.runclient` lets someone act as the players below them.** Code on a device can send whatever that player's
  own game could, commands included. While such code runs, that player can't run code on the server or change saved
  scripts if whoever started it may not, and the command log notes on each of their commands that it was there. Other
  commands do work. So give `developer.runclient` only a level whose lower roles have nothing that its holder shouldn't.

## Commands

The page **Code** in the panel (`;code`) does all of this with buttons, and each button sends one of these commands.

| Command | |
| --- | --- |
| `run <code>` (`s`, `script`) | Runs code on the server. |
| `runwith <limits> <code>` | The same with limits of its own. |
| `runclient [players] <code>` (`cs`, `ls`) | Runs code on your device or on those of others. |
| `runclientwith <limits> <players> <code>` | The same with limits of its own. |
| `code` (`coderuns`) | Shows what is running. |
| `stopcode [id]` | Stops a run by its number, several as in `12,13`, `all` you may stop, or without a number what you started. |
| `limitcode <id> <limits>` | Changes the limits of code that is running. |
| `restartcode <id> [limits]` | Stops a run and starts its code again as you. The old one goes on if the new one can't start. |
| `scripts [search]` | Shows the saved scripts. |
| `runscript <script> [where] [revision]` (`rs`) | Runs a saved script where it is meant to run, on the `server` or on players' devices. With a revision only if it still has that one. |
| `savescript <name> <code>` | Saves code as a new script. |
| `updatescript <script> <revision> <code>` | Replaces its code, if it still is at that revision. |
| `renamescript <script> <name>`, `copyscript <script> <name>` | |
| `describescript <script> [text]` | Says what it does. |
| `placescript <script> <server or client>` | Where it runs unless told otherwise. |
| `limitscript <script> [limits]` | Its limits. Without any it follows the defaults. |
| `delscript <script>` (`deletescript`) | Deletes it. Asks first. |
| `codelimits [limits]` | Shows or sets the limits that new code starts with, on every server. |
| `forgetauthor <user ID>` | Removes a person from the saved scripts. |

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

`require` takes a ModuleScript or the ID of an asset, and no path such as `"./Beside"`. It gives code Keystone's API but
none of its other modules, and `getfenv` doesn't lead to them either. On the server that keeps accidents away and is no
protection: code can still delete Keystone's instances or change its saved data.

Output goes to the person who ran the code, and is shown to them as plain text. `developer.code` also lets those above
them open it. Each run keeps its newest 300 lines, and a line can have 1,000 characters. The errors of a run are the last
to go.

One person can have 100 pieces of code running at once and everyone together 200. Someone who sends a lot of long code in
a short time has to wait some seconds, because the server stands still while it compiles.

## The editor

The page **Code** and Dex have the same editor: in Dex it is the window Script Editor, and the line at the bottom of the
console works like it too.

- It suggests names while you type, or with Ctrl+Space: variables, globals, members of libraries such as `string`,
  services, and the properties, functions, events and children of an instance as far as it can tell what that is. It
  doesn't know what is in tables of your own. The rest of the chosen name shows after the caret. Tab or Enter takes it,
  the arrow keys choose another, and Escape closes the list. What you picked lately comes first until you leave.
- Enter takes the chosen name also when it only contains what you typed, such as `GetChildren` for `gc`. Type a space or
  press Escape first for a new line instead. After a word that is right already, Enter just starts a new line.
- A picked function gets `()`, with the caret between them.
- Ctrl+/ makes the selected lines comments, or code again. Ctrl+Enter or F5 runs the code, and Ctrl+S saves it.
- It closes brackets, quotes and blocks for you. Enter after `if ready` or `for _, part in parts` also adds the missing
  `then` or `do`.
- Tab and Shift+Tab indent and outdent the selected lines, and Backspace in front of a line's text removes a whole level.
  Faint lines show the levels.
- Ctrl+Z undoes, and Ctrl+Y or Ctrl+Shift+Z does it again. On a Mac, use the command key. Without a keyboard there are
  **Undo** and **Redo**: on the page behind the button with three dots below the code, in Dex behind the one in the
  toolbar. On the page this works until you open another script, also after a look at the details.
- **Beautify** lays the code out again. **Minify** removes comments, puts everything on one line and shortens the names of
  local variables. Neither changes what the code does, and both can be undone. On the page they are behind the same button.
- It underlines mistakes and what looks like one, and marks the line where code failed. Up to 30,000 characters the
  server also compiles what you write, without running it, to find what doesn't.

Most of this can be turned off: on the page under **Details and limits**, in Dex in its settings, where resting the
pointer on a switch says what it does.

Dex keeps code that you didn't save when it is given to you again, and asks before **Unload Dex** throws it away.

## Saved scripts

Saved scripts are shared by everyone who may run code, on all servers of the experience. There can be 100, with 1,000,000
characters in total. They never run by themselves.

- When two people change the same script, the second to save is told so and keeps what they wrote. Nothing is overwritten.
- The page and Dex run the version that they show. If someone changed it since, they say so instead. `runscript` typed
  without a revision runs whatever is saved at that moment.
- Commands need the complete name of a script, in quotes when it has spaces. Tab completes it.
- They are kept in a DataStore. Where there is none, as in an unpublished place, they last until the server ends. The page
  and the answer to saving say so.
- They are saved with the user ID of the person who last changed them. For a request to erase someone's data,
  `;eraseuser <user ID>` removes the ID and leaves the script, also while code execution is off. `forgetauthor <user ID>`
  does only this part, for people who may run code on the server. Look through the code itself as well, since it can name
  anyone.
- A name or a description that you type counts as text for others, of which Roblox allows one a minute. The code doesn't
  go through the text filter.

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

On the page each limit is a field to type in, and its arrow opens common values. Units are understood there: `5 min`,
`1h 30min`, `200 MB`, `20k`, `1.5 million`. A time without a unit is in seconds, and an empty field means no limit. In a
time `m` stands for minutes. Commands only take `k`, `m` and `b`, and there `m` is always a million.

Limits of running code can be changed at once, except `every`, which needs a restart. What it has used so far still
counts. With new defaults, code that is running already keeps its limits.

A script stops at its limit with everything it started: other threads don't go on, and functions connected with
`connect` are disconnected.

## The log

Every run is in the command log before its code starts: who, where, as which number, and the code, also that of a saved
script. The list shows the first 600 characters and opening an entry shows the rest. The newest 4,000,000 characters are
kept for all entries together. Of older ones the entry says how many are missing.

Only its author, and people with `developer.code` and a higher role than the author had, see the code. Others who may read
the log see that code of some length was run. Entries with code have room of their own, so nobody can push them out by
sending other commands.

## What it can't do

- **It can't interrupt one call into Roblox.** `string.rep` with a huge number or a slow pattern runs to its end.
- **What the code did stays done.** Stopping doesn't bring back what it deleted.
- **Functions connected with `:Connect` stay connected** after a stop. They do nothing any more but put an error in the
  console every time. Use `connect` instead.
- **The log is no proof against code on the server.** It is kept in memory, and such code can change that or end the
  server.
- **What a device reports is a claim.** Its player controls it and could change the game there, so output, steps and state
  from it can be made up. The page and the answers of commands say whose device they come from. Stopping asks the device
  first and takes the code's container away 3 seconds later. An exploiter can keep running anything on their own device,
  as they could without Keystone.
- **Runs on the same device aren't walled off from each other.** Each has its own container and reports with its own key,
  but code that is there already can watch for a new one and take its place, or change the game around it.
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
