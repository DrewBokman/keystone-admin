![Command bar](images/header-command-bar.svg)

The command bar is where staff type commands: it finishes words for you, shows whom a command will reach, and asks before anything serious happens.

<p align="center"><img src="images/ui-command-bar.gif" width="720" alt="A command being typed in the command bar: words are finished, and the line below says what will happen and to whom. Then a ban is typed, and the question before it is cancelled (preview)"></p>

## Your first command

1. Press <img src="images/key-semicolon.svg" align="absmiddle" alt="Semicolon"> on your keyboard. On a phone or with a gamepad, press <img src="images/tile-command-bar.svg" align="absmiddle" alt="the command bar's icon, an arrow and a line"> at the right of the top bar. The flag next to it is for reports.
2. Type `heal me`.
3. Read the line below. It says in words and faces what will happen.
4. Press <img src="images/key-enter.svg" align="absmiddle" alt="Enter">. The bar closes and a small message tells you the result.

Only people with a role have the command bar. Everybody else can type the commands they may use in chat, such as `;rules`. See [Roles and permissions](Roles-and-Permissions.md).

## Reading the line below

<p align="center"><img src="images/command-bar-people.png" width="720" alt="The command bar with a command for four people, and their faces and names below it (preview)"></p>

While you type, the bar shows the command, the people with their pictures, and the rest, such as the reason. When something is missing, it says what. **Enter runs exactly what is written there**, so look at the faces before you press it.

You don't need to know a command by its exact name. The bar also finds it by another name it has, by words from its description, and with small typing mistakes.

## Keys

| Key | What it does |
| --- | --- |
| <img src="images/key-tab.svg" align="absmiddle" alt="Tab"> | Takes the suggestion |
| <img src="images/key-enter.svg" align="absmiddle" alt="Enter"> | Runs the line. When it isn't complete yet, finishes the word |
| <img src="images/key-right.svg" align="absmiddle" alt="Right arrow"> | At the end of the line, takes the gray rest |
| <img src="images/key-up.svg" align="absmiddle" alt="Up arrow"> <img src="images/key-down.svg" align="absmiddle" alt="Down arrow"> | Move through suggestions. In a fresh bar, Up brings back earlier lines |
| <img src="images/key-ctrl-enter.svg" align="absmiddle" alt="Ctrl and Enter"> | Runs the line and keeps the bar open |
| <img src="images/key-ctrl-1.svg" align="absmiddle" alt="Ctrl and 1"> to <img src="images/key-ctrl-8.svg" align="absmiddle" alt="Ctrl and 8"> | Runs a line that you pinned, while the bar is empty |
| <img src="images/key-esc.svg" align="absmiddle" alt="Esc"> | Closes the bar. A click next to it does too |

On a phone the line sits right above the keyboard, with buttons for the things that are hard to type: Complete, `me`, `all`, `others`, `,`, `&&` and Run. With a gamepad, A chooses and B closes.

An empty bar shows your pinned lines first, then what you used last. [Automation](Automation.md) explains pins.

## How to write a command

First comes the command, then whom it is for, then the rest:

```text
kick bob being rude
speed bob,ada 40
ban bob 7d being rude
```

- **In the command bar** you can leave out the `;`. **In chat** you need it: `;heal me`.
- **Names** can be shortened, as long as they fit one person. [Choosing players](Choosing-Players.md) has all the ways to pick people.
- **Reasons and messages** come last and need no quotes.
- **Quotes** hold several words together in the middle of a line, as in `ban bob 7d "being rude" && night`. For a quote inside of them write `\"`.
- **Times** are written as `30s`, `10m`, `2h`, `7d`, `1w`, `2mo` or `1y`. You can join them, as in `1h30m`. A number alone means minutes, and `perm` means for good.
- **Yes or no** can be `yes`, `no`, `on` or `off`.
- **Colors** are a name, such as `red` or `cyan`, or a code, such as `#5EC2B7`.

### Several commands in one line

Put `&&` with a space on each side between them:

```text
heal all && night && storm
```

They run in order. If one fails, the rest doesn't run. There can be 8 in a line.

## When it asks first

<p align="center"><img src="images/command-bar-confirm.png" width="720" alt="The question that appears before a ban (preview)"></p>

Some commands can't be taken back, or reach everybody. The bar asks before it runs those:

- **Always:** for example `ban`, `shutdown`, `broadcast`, `nuke` and the other disasters.
- **Only for groups:** for example `kick`, `mute` and `warn`, when they are for `all` or another group.

Enter agrees. Esc or a click next to the question cancels.

> [!WARNING]
> **Chat never asks.** `;ban bob` typed in chat bans at once. Use the command bar for anything serious. The largest disasters can't be started from chat at all.

To turn commands in chat off, set `Config.ChatCommands = false`. See [Settings](Settings.md).

## Finding commands

- `;help` opens the list of everything you can use.
- `;help ban` explains one command.
- [The command list](https://github.com/DrewBokman/keystone-admin/blob/main/docs/COMMANDS.md) has every command, who may use it, and what it takes.

## See also

[All pages](Home.md#all-pages) · [Panel](Panel.md) · [Choosing players](Choosing-Players.md) · [Automation](Automation.md)
