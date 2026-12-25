![How it works](images/header-how-it-works.svg)

This page is for the curious: how Keystone is put together, and why a cheater can't simply give themselves a command.

## The server decides

A player's device belongs to that player. A cheater can change any script on it and send anything. So Keystone never believes it.

When a button in the panel does something to a player or the game, it sends the server the **text** of a command. A button that says Kick sends `kick bob`, just as you would type it. The server then does all the thinking, whether that text came from the command bar, a button or chat.

A few parts, such as the Settings page, reports and Dex, have requests of their own. The server checks those as well.

## What happens to a command

You type `;kick bob being rude`. On the server:

1. The text is checked. Is it short enough, and are you sending too many?
2. It is split into the command and its words.
3. Does your role have the permission for it, right now?
4. "bob" becomes a player. Someone with the same or a higher role than you is refused.
5. The command runs, and you get an answer.
6. It goes into the command log.

If any step says no, nothing happens. Someone without the permission gets the same answer as for a command that doesn't exist.

## Who gets to see what

| Who | What their device gets |
| --- | --- |
| Everyone | What shows messages, polls and effects, and the button for reports |
| People with a role | The command bar and the panel, with the commands of their role |
| Staff who may see roles, from Helper up | Also the names of the roles, and who has them |
| The owner of the game | On the Settings page, also what is set |
| Nobody | The server's code, and `Config` as a file |

Hiding things makes Keystone harder to look into, but that isn't what protects your game. The checks on the server are. `Config.Hidden = false` turns the hiding off.

One thing can be found: for commands in chat, Roblox gives every device a list of all their names, without who may use them. `Config.ChatCommands = false` avoids that, and with it commands in chat.

If the panel doesn't come for your staff, see [Troubleshooting](Troubleshooting.md).

## What runs on the device

Roblox lets each device move its own character. So flying, noclip and the camera commands run on the device of whoever has them. The server starts and stops them, and no device can ask for one.

That is also why a cheater can move as they like for a moment. The [anti-cheat](Anti-Cheat.md) sees it from the server and puts them back.

Big shows such as `;nuke` or `;tornado` work differently. The server decides where, when and who is hurt, and sends that once. Each device then draws it by itself from the same clock, so that everybody sees the same without much being sent.

## What is remembered

Roles, warnings, mutes and bans are saved with Roblox's data stores, for all servers of your game. Logs are only kept while the server runs. [Your responsibilities](Your-Responsibilities.md#what-keystone-saves) has the whole list.

## How it is tested

Tests run the real code in a simulated Roblox outside of Studio. That covers rules, permissions, saved data and where things are on the screen. It doesn't cover physics, animations, real bans or real devices. Keystone is new, and its makers haven't verified it in Roblox beyond what the owner tried. So try it in a test place first.

## More

[docs/ARCHITECTURE.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/ARCHITECTURE.md) goes through all of it for programmers. If you want to change something yourself, start with [Contributing](Contributing.md).

## See also

[All pages](Home.md#all-pages) · [Your responsibilities](Your-Responsibilities.md) · [Contributing](Contributing.md) · [Anti-cheat](Anti-Cheat.md)
