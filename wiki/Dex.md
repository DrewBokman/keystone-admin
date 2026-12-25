![Dex](images/header-dex.svg)

Dex is an explorer that shows everything in the running server and lets you change it, much like the Explorer and Properties windows in Studio.

<p align="center"><img src="images/dex.png" width="720" alt="Dex with its Explorer and Properties windows (preview)"></p>

> [!WARNING]
> Whoever has Dex can change or delete almost anything in that server, and there is no undo. They can read ServerStorage and the server's console, delete the map or your scripts, change values such as money, delete players with a lower role, show text that Roblox hasn't filtered, and make the server lag or crash. Give it only to people whom you would also let edit your game in Studio.

## Open it

1. Type `;dex` in the command bar. `;explorer` and `;newdex` do the same.
2. Press the **Dex** button at the top of the screen for its windows: Explorer, Properties, Console, Model Viewer, Settings and more.
3. Choose **Unload Dex** there when you are done, or type `;undex`.

Only the Owner role has it at first. The permission is `developer.dex`, see [Roles and permissions](Roles-and-Permissions.md).

## Client and server

Explorer and Properties have a switch with **Client** and **Server**:

- **Client** is the game as your own device has it. What you change there, only you see.
- **Server** is the real thing. What you change there counts for everyone in this server.

When a change does nothing for others, look at this switch first.

## Things to do

- **Find something.** Type a name into the search field at the top of the Explorer.
- **Change a property.** Click the instance, then edit the value in Properties.
- **Do more with it.** Right-click for the menu: copy, paste, delete, rename, group, insert an object, show its path, or teleport to it.
- **See errors.** The Console shows the output of your device and of the server.

These keys work while the pointer is over the Explorer:

| Key | |
| --- | --- |
| Arrow keys | Move through the list, open and close |
| F2 | Rename |
| Del | Delete |
| Ctrl+C, Ctrl+X, Ctrl+Shift+V | Copy, cut, paste into |
| Ctrl+D | Duplicate |
| Ctrl+G, Ctrl+U | Group, ungroup |
| Ctrl+A | Select everything in the list |

## Remote Spy

The Remote Spy shows what players' devices send to your remotes, as it happens, and lets you send a call again. It is the quickest way to see what a remote really gets before you [guard it](Guarding-Your-Remotes.md).

- **Record** starts and stops it.
- **Mine** shows only your own calls.
- **Keystone** also shows what Keystone itself sends, of you and of people with a lower role. That can only be looked at, and `hidden` stands for keys and for what isn't meant for you, such as what others typed.
- A remote that is called all the time can be left out: right-click a call and choose **Ignore this remote**, or put its name into `Config.Dex.IgnoredRemotes`.

What others send can be private. So it needs a second permission, `developer.remotes`. `"developer.*"` doesn't include it, but `"*"` does. The command log says when somebody starts and stops watching.

It can't see calls of a RemoteFunction, or what your server sends to one other player, unless your scripts [tell it](Scripting-API.md#dexs-remote-spy).

> [!TIP]
> Turn the Remote Spy off when you don't need it. A call to a remote that no script listens to yet goes to the spy, instead of waiting for your script.

## What Dex can't do

- Change Keystone, read its `Config`, or pass for somebody else.
- Change players with the same or a higher role, their characters or their chat. Through the rest of the world it can still reach them, for example with gravity.
- Change other servers. But if your scripts save what was changed here, it is saved.
- Run code, unless you [turn that on](Running-Code.md). Then Dex also has a Script Editor.

It doesn't stop a mistake. Deleting the map deletes the map, until the server is new. Changes are in the command log, where the entry says who made them, and the log only holds the newest entries.

## Settings

`Config.Dex` has its sounds, how loud they are, and the remotes that the spy leaves out. Dex's own Settings window is for whoever uses it.

Dex has its own history and authors: see [Credits](Credits.md).

## See also

[All pages](Home.md#all-pages) · [Running code](Running-Code.md) · [Guarding your remotes](Guarding-Your-Remotes.md) · [Credits](Credits.md)
