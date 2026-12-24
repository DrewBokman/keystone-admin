# Commands of your own, shortcuts and events

The panel has a page called **Automation**. It keeps what you use a lot close, puts several commands under one name, and
lets things happen by themselves. None of it needs code, and people only see the parts they may use.

| Part | Who has it at first | Permission |
| --- | --- | --- |
| Shortcuts | Everyone from Helper up, each for themselves | `shortcuts.use` |
| Using custom commands | Everyone from Helper up | `custom.<name>`, or `custom.*` for all |
| Making custom commands | Admins | `automation.commands` |
| Scheduled events | Only the owner | `automation.events` |

## Shortcuts

**Pins** are lines that come first in the command bar while nothing is typed. Choosing one runs it: with a click or tap,
with the arrows and Enter, or with `Ctrl` and its number. When something is missing, as in `kick`, the bar fills it in and
you type the rest. Pin a line with the pin in the command bar or on the Commands page. There can be 8.

**Keys** run a line while you play. Choose a key on the page, alone or with Ctrl, Alt or Shift. The page says when Roblox or
Keystone needs that key, and when the game does something with it, as far as the game tells. There can be 16.

- They do nothing while you type, while something is being asked, or while the command bar is open.
- Holding a key down runs its line once.
- What asks before it runs still asks.
- Pins and keys are saved for you and work in every place of the experience. Phones have the pins only.

## Custom commands

A custom command has a name, a description if you like, and steps: up to 10 commands, each as you would type it,
with pauses in between. So `night`, a pause of 3 seconds, `storm` and `music 1837` can be `;bossfight`.

Write a **placeholder** in a step for what changes each time:

| Placeholder | Asks for |
| --- | --- |
| `{player}` | One player |
| `{players}` | One or more players |
| `{text}` | Any text. It is the last thing that is typed |
| `{number}` | A number |
| `{duration}` | A length of time, such as `10m` |

`heal {player}` and `announce Say hi to {player}!` make `;welcome <player>`. The same placeholder twice is asked for once.
For two different players use `{player}` and `{player2}`. There can be 3.

- **Nobody can do more with it than without it.** Each step is checked and logged for whoever runs it, with the role they
  have right then. When they may not use one of them, it says which, and nothing runs.
- What people type for a placeholder stays one value, whatever is in it. It can't start another command.
- When one of the steps asks before it runs, the custom command asks once for the whole and names everything it runs.
- When a step acts on people it names itself, such as `kick bob`, whoever wrote the custom command must be able to do that
  as well. So nobody can get you to act on somebody they couldn't touch.
- It ends when a step fails, and says which. A step that finds nothing to do, such as `clearweather` on a clear day, is no
  failure. `;stopcustom` ends the ones you started that are still running.
- The words in steps go through Roblox's text filter when you save them.
- A custom command can't run another, or have the name of a command that exists. If your game adds one with that name
  later, yours is off until you rename it.
- Roblox wants a minute between two texts for others, such as two announcements by the same person. The page says when a
  longer pause is needed.
- Pauses are at most 5 minutes each and 10 minutes together. There can be 50 custom commands.

They count for the place you are in. Running servers have a change within seconds. **Try it out** runs the steps once
without saving them, and Delete has an Undo.

## Scheduled events

An event runs steps by itself, in the same way: again and again, such as every 60 minutes, at a time of day on the days you
choose, or some minutes after a server starts. **Every running server does it for itself**, so "at 18:00" means in all of
them. To warn before a restart, use `announce This server restarts in one minute`, a pause of 60 seconds, and `shutdown`.

- It has the **rights of whoever saved it last**, looked up each time it runs. When they have no role any more, or lost one
  of the commands, it pauses in that server and says why.
- Only commands that make sense without anybody there can be steps, your custom commands included, and
  "me" can't be used. `all` is everyone that person could act on.
- When somebody with fewer rights changes a custom command in it, the event pauses until somebody looks at it and saves it
  again.
- Whoever may schedule events can also run one right away or pause it. It keeps the rights of whoever saved it.
- Commands that ask before they run need **Run it without asking**, which you turn on yourself.
- It pauses in a server after failing 3 times in a row. Resume lets it go on.
- Nothing is caught up on. If a server stood still, what it missed is left out.
- The page shows when it runs next and how the last time went, and the command log has every step.

Times are shown on your own clock and saved in UTC. When the clocks change in your country, a time of day moves by an
hour for you: open the event, set the time again and save it. There can be 20 events.
