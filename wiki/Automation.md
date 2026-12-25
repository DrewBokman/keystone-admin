![Automation](images/header-automation.svg)

Keep the commands you use most on a button or a key, put several under one name, and let things happen by themselves, all without code.

<p align="center"><img src="images/automation.png" width="720" alt="The Automation page of the panel: a command called bossfight with its steps, a pause, and buttons to add more and to try it out (preview)"></p>

Open the panel and choose **Automation**. You only see the parts that your role may use.

| Part | What it is | From role |
| --- | --- | --- |
| Shortcuts | Your own pins and keys | Helper |
| Commands | Commands made out of others | Helper to use them, Admin to make them |
| Events | What happens by itself | Owner |

## Pins

A pin is a line that is first in your [command bar](Command-Bar.md) while it is empty. You can have 8.

1. Type a command in the command bar, for example `heal me`.
2. Press the pin beside it.
3. Next time, open the bar and press <img src="images/key-ctrl-1.svg" align="absmiddle" alt="Ctrl and 1">, or click the line.

When you leave something out, as in `kick`, the bar fills in what you have and you type the rest. The Automation page has all your pins. You can also pin a line, move your third pin to the first place, or take the first one away by typing:

```text
;pin heal me
;movepin 3 1
;unpin 1
```

## Keys

A key runs a line while you play. You can have 16.

```text
;bindkey K heal me
;bindkey Ctrl+Shift+F fly
;unbindkey K
```

Keys do nothing while you type. Commands that ask first still ask. Pins and keys are saved for you, in every place of the game. Phones only have pins.

## Your own commands

Let's make `;bossfight`, which turns the server dark and stormy.

1. On the Automation page open **Commands** and press **New**.
2. Write the name `bossfight`.
3. Add the steps: `night`, a pause of 3 seconds, `storm`, and `announce The boss is awake!`
4. Press **Try it out** to see it once, then **Save**.
5. Type `;bossfight`.

A command can have 10 steps, and a pause can be up to 5 minutes, or 10 for all of them together. There can be 50 commands.

They count for the place you are in. If your game has several places, make them in each.

### Asking for something

Write a word in curly brackets for what changes each time:

| In a step | Asks for |
| --- | --- |
| `{player}` | One player |
| `{players}` | One or more players |
| `{text}` | Any text |
| `{number}` | A number |
| `{duration}` | A length of time, such as `10m` |

A command can ask for up to 3 things.

So the steps `heal {player}` and `announce Say hi to {player}!` under the name `welcome` make `;welcome bob`.

**Nobody can do more with it than without it.** Every step is checked for whoever runs it. If they may not use one of them, nothing runs.

`;stopcustom` ends the ones you started that are still running. `;restorecommand bossfight` brings back one that was deleted in this server.

## Events

An event runs by itself: again and again, at a time of day, or some minutes after a server starts. At first only the owner of the game can make them.

**Fireworks every hour:**

1. Open **Events** and press **New**.
2. Give it a name, such as `Hourly fireworks`.
3. Choose **Again and again** and 60 minutes.
4. Add the step `fireworks`.
5. Save it.

**A restart with a warning:**

1. Choose **At a time of day**.
2. Add the steps `announce This server restarts in one minute`, a pause of 60 seconds, and `shutdown`.
3. Turn on **Run it without asking**, because `shutdown` asks first otherwise.
4. Save it.

What to know about events:

- **They count for the place you are in.** If your game has several places, make them in each.
- **Every running server does it for itself.** A restart at 18:00 restarts all of them.
- They run with the rights of whoever saved them last. If that person loses their role, the event pauses.
- `me` can't be used, since nobody is there to be "me".
- After failing three times in a row, an event pauses in that server.
- You can have 20. Times are shown on your own clock.

```text
;pauseevent "Hourly fireworks"
;resumeevent "Hourly fireworks"
;runevent "Hourly fireworks"
```

> [!NOTE]
> Roblox wants a minute between two texts from the same person that everybody sees, such as two announcements. Keystone tells you when a longer pause is needed.

Everything else is in [docs/AUTOMATION.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/AUTOMATION.md).

## See also

[All pages](Home.md#all-pages) · [Command bar](Command-Bar.md) · [Panel](Panel.md) · [Adding commands](Adding-Commands.md) with code
