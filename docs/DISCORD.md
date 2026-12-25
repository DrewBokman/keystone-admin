# Alerts in Discord

Keystone can post what happens in your game to a channel in Discord: bans, kicks, warnings, reports, what the anti-cheat
finds and more. It is off until you set it up, and until then nothing leaves Roblox.

## Setting it up

1. **Make a private channel.** Everyone who can read it sees who was banned and why, so make it one for your staff.
2. **Make a webhook.** In Discord, open the settings of that channel, then Integrations, Webhooks, New Webhook. Give it a
   name and a picture if you like, and press Copy Webhook URL. It has to be an ordinary text channel, not a forum.
3. **Put it into a secret.** Go to [create.roblox.com](https://create.roblox.com/dashboard/creations), open your
   experience, then Secrets, Create Secret:
   - Name: `DiscordWebhook`
   - Secret: what you copied
   - Domain: `discord.com`. If what you copied begins with something else, such as `ptb.discord.com`, change it to
     `discord.com` in the address.

   Only the owner of the experience or of its group can do that.
4. **Allow HTTP requests.** In Studio, open File, Experience Settings, Security, and turn on Allow HTTP Requests.
5. **Try it.** Join the live game, open the panel with Settings, Discord, and press Send a test. When "It works" is in your
   channel, turn on Post to Discord. Servers that were running before may need a restart to see the secret.

That address is like a password: anyone who has it can post in your channel. Don't put it into chat, a script or a picture.
If it got out, delete the webhook in Discord, make a new one and change the secret. Keystone never shows the address,
writes it nowhere, sends it to no device and posts to no site other than discord.com.

**Whoever may [run code](CODE.md) on the server can still get it,** also from a secret: their code can use the same secret, and
Discord answers with the whole address. The same goes for every other script in your game. So only let people do that whom you
would give the address.

**Without a secret,** `Config.Discord.Webhook` in `Config.luau` takes the address too. Everyone who can open the place in
Studio or gets a copy of it can then read it, so Keystone warns about it in the output and on the page. An address that is
in `Config.Discord.Secret` by mistake works the same way. If there are both, the secret counts. Export on the Settings page
leaves the address out, so put it back in if you use that text.

**In Studio** secrets only exist under File, Experience Settings, Security, as local secrets. Send a test works there with one.
Nothing else is posted from Studio, so that trying things out doesn't fill your channel.

## What is posted

Every message has the time, the name of the place and a short number of the server.

| Setting | | Posts |
| --- | --- | --- |
| Bans and unbans | on | Who, for how long, why and by whom |
| Kicks | on | Who, why and by whom |
| Warnings | on | Who, why, by whom, how many they have, and whether they were kicked for it |
| Reports by players | on | Who was reported, why, and by how many. Then again at 3, 5, 10 and 20 players |
| What the anti-cheat finds | on | Everyone it kicks or bans, with what it saw |
| Points before it is posted | 50 | Players whose score gets this high, before anybody is kicked. Often that is nobody's fault, so look first |
| Staff who join | off | Who and with which role, once in 15 minutes. Not those who are invisible 15 seconds after joining |
| Servers that are shut down | on | Who used `;shutdown`, why, and how many players there were |
| Changes to settings | on | Who changed which settings, without the values |
| Links to profiles and servers | on | A link to the profile, and into the server while whoever it is about is still there |

Everything goes to one channel. When a lot happens at once it becomes one message with a list for each kind.

- **Reports about staff and their points in the anti-cheat aren't posted,** since they may be able to read the channel. The
  Reports page shows the reports to those above, and the Anti-cheat page the points. Who reported isn't posted either.
- **Who did something is named** also when they are invisible, as in the command log. When a scheduled event did it, the
  message names who made the event and says so.
- **Chat is never posted,** nor commands or where somebody is.
- **Turning alerts off is posted** one last time, so that nobody can do it unnoticed. What was still waiting then is not.
- **Names and reasons can't do anything in Discord.** They mention nobody, not even with @everyone, and links and
  formatting in them are shown as plain text. Reasons have passed the text filter of Roblox.

The link into a server uses Roblox's address for starting a game with the number of the server. Roblox doesn't promise that a
browser gets to exactly that server, and the server may be full or closed by then. There is none for private servers.

## When nothing arrives

The top of the page says what this server knows. `;doctor` says it too.

| It says | Do this |
| --- | --- |
| Not set up yet | There is no secret by that name. Look at its spelling, or join a new server |
| HTTP requests are off | Turn them on, as in step 4, and join a new server |
| Wrong address | The webhook was deleted, or the secret has something else in it. Copy the address again |
| Discord wants a pause | Nothing. The rest is sent when Discord allows it |
| No answer from Discord | It is tried again. If it stays, look whether the domain of the secret is `discord.com` |
| Discord doesn't let this server in | It is tried again after 15 minutes. Discord sometimes turns away servers of Roblox |
| Discord didn't take the last message | The webhook has to be one of an ordinary text channel |

**Alerts can get lost.** Discord allows a webhook only a few messages, which all servers of your game share, and it promises
nothing to games. Keystone waits as long as Discord asks, sends what is left when a server closes, and gives up after 15
minutes or when more than 80 alerts wait. Then the next message says how many were left out. So use the channel to notice
things, and the panel and `;warnings` to look them up.

## Data of players

Messages in Discord have names, user IDs and reasons, and Keystone can't delete them there. **When a player asks for their data
to be deleted, or Roblox asks you to for them, you have to delete the messages about them yourself.** Search the channel
for their user ID, which every message has next to the name. `;eraseuser` reminds you of it.

Old messages stay until somebody deletes them, so it helps to clear the channel now and then. If your game has a privacy
policy, say there that moderation messages go to Discord.
