![Your responsibilities](images/header-your-responsibilities.svg)

Keystone gives you the tools, but it is your game, and this page lists what Roblox and your players expect from you.

> [!NOTE]
> This is a summary to help you and not legal advice. Roblox's rules change, so [its own documentation](https://create.roblox.com/docs) and Community Standards always win.

## Before you open your game

1. **Write down your rules.** Players should be able to read them before they break one. Put them in the game's description and in `Config.Rules`, which `;rules` shows.
2. **Say where to appeal.** Roblox doesn't handle appeals against your bans. Put a sentence such as "Appeal in our group." into `Config.Moderation.AppealText`. It ends every kick and ban message. Leave out links, usernames and personal details.
3. **Fill in the maturity questionnaire again.** See below.
4. **Set up deletion.** See [When somebody wants to be forgotten](#when-somebody-wants-to-be-forgotten).
5. **Choose your staff with care.** Give each role only what it needs. See [Roles and permissions](Roles-and-Permissions.md).

## Be fair

- Apply the rules the same way to everyone, your friends included.
- Look before you act. A report or a finding of the anti-cheat is a hint. `;why` and `;replay` show more.
- Prefer a short ban to a long one. Keystone warns you before a ban of more than 14 days, because that also cancels a player's subscription to your game, without a refund.
- You moderate your game, not Roblox. Don't speak in Roblox's name. If you see something that breaks Roblox's Community Standards, also report it to Roblox.

## The maturity questionnaire

Answer for the most extreme thing that a player can see, also when only your staff can cause it. These commands are violence against people, even if the rest of your game has none: `;kill`, `;damage`, `;explode`, `;smite`, `;volcano`, `;flood`, `;blackhole`, `;boss`, `;rocketlauncher` and `;lightningtool`, and `;nuke`, `;tornado`, `;meteors`, `;tsunami` and `;avalanche` with harm turned on.

If you don't want that in your game, turn them off in `Config`:

```lua
Config.Commands = {
	kill = { Disabled = true },
	explode = { Disabled = true },
	smite = { Disabled = true },
}
```

[Disasters and effects](Disasters-and-Effects.md) and [Tools, clones and bots](Tools-Clones-and-Bots.md) say what the others do. Whenever an update changes one of your answers, submit the questionnaire again.

## Bots and clones are not players

Everyone made by `;bot` has a tag that says it is a bot. Leave it there. Don't use bots or clones to make your game look fuller than it is, neither in the game nor in thumbnails and videos. Roblox's Community Standards forbid misleading content that is used to get more players or money.

## Text and chat

Announcements, messages, titles, polls, names of warps and other text that your staff write for others go through Roblox's filter, and each person can send one a minute, whatever it is for. This can't be changed in the settings.

If players of your game can write signs or names, that text needs the filter as well. [SubmitText](Scripting-API.md#submittext) does it for your own scripts.

Roblox is changing its chat in 2027: from February for games that don't opt out, and from May for all. Games can't read the new chat, so the chat log then stays empty and says so. Give your moderators Roblox's read-only chat instead. Commands in chat go on working.

## What Keystone saves

In your game's own data store, until you delete it:

- the user IDs, names and roles of your staff
- warnings, mutes and bans, with the reason, the time and the user ID of who gave them. A ban also has the username. Warnings are forgotten after a year, unless you change `Config.Moderation.WarningDays`. What has ended is deleted with the next change to the same person
- private notes of your staff about players, with the user ID of who wrote them, until somebody removes them
- for each person of your staff how many reports, warnings, mutes, kicks and bans they had on each of the last 30 days, how long reports took, and on which days they were there. It never says whom something was about
- the code and date of a kick by the anti-cheat, for 30 days
- what a person chose for themselves: theme, capes, sounds, screen shake, and pinned lines and keys
- warps, race courses, custom commands, events and saved scripts, some with the user ID of who changed them last
- settings that you changed in the game, with the latest changes and the user ID of who made them
- what the anti-cheat learned about your game, without names or user IDs

**Only while a server runs:** chat, commands, and who joined and left.

**For some hours, shared between your servers.** Roblox's shared memory (a MemoryStore) forgets these by itself:

- Reports that call staff in other servers: who was reported, by whom, in which words, and who looks into it. They go 10 minutes after they were closed, or after 12 hours.
- How many reports somebody sent and about whom, for 10 minutes, and who wrote a text for others in the last minute, so that the next server knows it too.
- Replays: where a player and up to eight others near them were in about 20 seconds, how fast they were, how good their connection was, their names and user IDs, and what the anti-cheat found. They are made for reports, for what the anti-cheat counted, and when staff ask. They go after 6 hours, unless you change `Config.AntiCheat.ReplayHours`. With `0` none leave their server.

Nothing leaves Roblox, unless you turn on [Discord alerts](Discord-Alerts.md). Those messages stay in Discord until you delete them there.

## When somebody wants to be forgotten

Players can ask Roblox to delete their data, and Roblox then tells you. Prepare it once, so that Roblox does most of it:

1. Open your game in the [Creator Dashboard](https://create.roblox.com/dashboard/creations).
2. Go to **Configurations**, **Data stores manager**, and the tab **RTBF Deletion**.
3. Press **Create Template** and choose the type **Standard Key**.
4. Enter the data store `Keystone_v1`, the scope `global`, and the first key from the list below. If you changed `Config.DataStoreName`, use that name. Check the example that is shown, and press **Create**.
5. Do the same for each other key:

```text
user/{UserId}
theme_{UserId}
capes_{UserId}
sounds_{UserId}
shake_{UserId}
shortcuts_{UserId}
notes/{UserId}
staffstats/{UserId}
```

Write `{UserId}` exactly like this, with both capital letters.

When a request comes:

1. Check in Roblox's message that the keys were found.
2. In your published game, open the command bar with your highest role and type `;eraseuser` with the user ID from the message:

   ```text
   ;eraseuser 123456
   ```

3. Confirm. This also takes the person out of the roles, the ban list, the warps, the settings you saved in the game, the saved scripts, the custom commands and events, the notes about them, the numbers of staff, the reports and the replays, also those of others that they are only seen in.
4. Read the answer. It lists what is left for you to do.

> [!WARNING]
> `;eraseuser` can't be undone. It also ends a mute and takes away a role. A ban stays with Roblox until you lift it, and so does its note with the name of who banned.

It can't reach names that you wrote into `Config` yourself, or messages in Discord. Delete those by hand. If the person was staff, warnings and mutes that they gave and notes that they wrote keep their user ID. Look also through notes about others in which they are mentioned.

## See also

[All pages](Home.md#all-pages) · [Moderation](Moderation.md) · [Discord alerts](Discord-Alerts.md) · [Settings](Settings.md)
