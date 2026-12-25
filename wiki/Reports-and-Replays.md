![Reports and replays](images/header-reports-and-replays.svg)

Players tell your staff about somebody with a report, and a replay shows staff what that player did, so that they can decide fairly.

## For players: reporting somebody

1. Press the flag in the top bar, or type `;report bob flying` in chat.
2. Choose the player.
3. Choose a reason: Cheating, Being mean, Ruining the game, Spam, Scamming, Bad name or look. Or write it in your own words.
4. Send it.

The person never finds out who reported them, or that anybody did, and it is in no log. Nothing happens to them by itself: a person of your staff has to look.

To keep it fair there are limits. A player can send three reports at once, then one every 2 minutes, and one about the same person every 10 minutes.

> [!NOTE]
> This goes to the staff of your game, not to Roblox. For something that breaks Roblox's own rules, players should also use Report in the Roblox menu.

## For staff: working through reports

<p align="center"><img src="images/reports.png" width="720" alt="The Reports page with a list of reports and one of them open (preview)"></p>

You need to be Helper or higher. When a report comes in you get a notice, and the flag shows how many are open.

1. Open the **Reports** page of the panel, or type `;reports`.
2. Choose a report. Several reports about one player are one entry, with the number of people who sent one.
3. Take it, so that others know you are on it: `;takereport 3`.
4. Look into it with the buttons: view, trace, replay, go to, or freeze.
5. Do what is needed: warn, mute, jail, kick or ban.
   You only see the buttons that your role may use. Replay, freeze, jail and ban need Moderator.
6. Close it and say how it ended: **Dealt with it**, **Nothing wrong** or **Can't tell**.

| Command | What it does |
| --- | --- |
| `;takereport 3` | You look into report 3 |
| `;dropreport 3` | You leave it to somebody else |
| `;closereport 3 handled` | Closes it. Instead of `handled` you can use `nothing` or `unclear` |
| `;reopenreport 3` | Opens it again |

Players who reported are thanked when staff in their own server close it, but not told what came of it. When staff in another server close it they hear nothing, because that would tell them that staff are online. Reports about somebody of your staff are only shown to people with a higher role.

Reports aren't saved for good. They are gone when the server closes, or after 12 hours when they wait for staff in other servers.

## Reports in other servers

If nobody in a server may handle a report, Keystone tells your staff in the other servers of your game at once. If there is somebody, but nobody takes it, the others hear of it after 90 seconds. The notice says what was reported, where it is and how many players are there, and has two buttons:

- **Join** takes you there, also into another place of the game. `;joinreport 3` does the same. If the player has moved on, you follow them to the server where they are now.
- **Open** shows the report on your **Reports** page. **Ask for a replay** there plays the player's last 20 seconds without going anywhere.

What to know when you join:

- You arrive invisible, if your role may use `;invisible`, so that nobody is warned. The report is open, with a button to view the player.
- **Whoever takes a report first has it,** in all servers. If they don't arrive within a minute, it is free again. Whoever arrives later, up to five minutes, still gets it when nobody else has taken it, and is invisible either way.
- **Back to your server** on the same page, or `;lastserver`, brings you back to where you were.
- `;joinplayer bob` joins a player in another server without a report. You arrive invisible too.
- Nobody can join a reserved server. A private one only works if Roblox lets you in, and a full one has to be tried again.

Only the five reports with the most people behind them are shown for each server.

### Trying it out

This needs a published game with two servers, and does nothing in Studio. `;doctor` tells you whether Roblox's shared memory and messages work for it. Without them, reports work in each server as before.

1. Get two people without a role, such as a friend and a second account of yours.
2. Join your game yourself, and let the two join a private server of it by its link. They can also go to a second place of the game, if it has Keystone too.
3. Let one of them report the other. The notice should reach you within some seconds.

## Replays

<p align="center"><img src="images/replay.gif" width="560" alt="A replay in the preview: a ghost walks the way that a player took, with a timeline below"></p>

```text
;replay bob
```

You need to be Moderator or higher. You see the last 20 seconds of the player as a ghost, in the place where it happened. **Only you see it.** People who were near are gray ghosts. The path is drawn, and what the anti-cheat noticed is marked on the timeline.

| On the card | On the keyboard |
| --- | --- |
| Play and pause | K |
| One second back, one second on | J, L |
| Speed: 0.25x, 0.5x or 1x | |
| Camera: follow the ghost, or look around freely | |
| Close | `;unreplay` |

A replay also works for a player in another server, and for the last one of somebody who has just left. Older ones are on the player's page under Anti-cheat, each with a number for `;rewatch 3`.

> [!TIP]
> A bad connection can look like cheating. Watch it slowly, more than once, before you decide.

Replays aren't saved for good. Some of them wait in the shared memory of your servers for 6 hours.

## Settings

In `Config.Moderation`:

- **`Reports`** (`true`): reports at all. Turning them off also empties the list that your servers share.
- **`CallStaff`** (`true`): tells staff in other servers.
- **`CallAfter`** (`90`): seconds that the staff of the same server have first.
- **`ArriveInvisible`** (`true`): whether you arrive invisible.

In `Config.Interface`:

- **`ReportButton`** (`true`): the flag in the top bar. Without it, `;report` still works.

In `Config.AntiCheat`:

- **`Replays`** (`true`): replays at all.
- **`ReplayHours`** (`6`): hours that replays wait for other servers. At most 24, and 0 keeps them in their own.

## See also

[All pages](Home.md#all-pages) · [Moderation](Moderation.md) · [Anti-cheat](Anti-Cheat.md) · [Discord alerts](Discord-Alerts.md)
