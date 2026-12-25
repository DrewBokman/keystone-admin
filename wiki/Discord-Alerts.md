![Discord alerts](images/header-discord-alerts.svg)

Get a message in your Discord server when somebody is banned, kicked, warned or reported in your game.

It is off until you set it up. Until then nothing leaves Roblox.

## Setting it up

You need to be the owner of the game, or of the group that owns it. It takes a few minutes.

1. **Make a private channel** in Discord. Everybody who can read it sees who was banned and why, so make it one for your staff. It has to be an ordinary text channel.
2. **Make a webhook.** A webhook is an address that lets your game post in that channel. Open the settings of the channel, then Integrations, Webhooks, New Webhook. Press **Copy Webhook URL**.
3. **Save it as a secret.** Go to [create.roblox.com](https://create.roblox.com/dashboard/creations), open your game, then Secrets, Create Secret:
   - Name: `DiscordWebhook`
   - Secret: the address that you copied
   - Domain: `discord.com`
4. **Allow HTTP requests.** In Studio, open File, Experience Settings, Security, and turn on **Allow HTTP Requests**.
5. **Try it.** Join your live game and open the panel. Go to Settings, then Discord, and press **Send a test**.
6. When the message is in your channel, turn on **Post to Discord**.

If the address begins with something else, such as `ptb.discord.com`, change that part to `discord.com`.

> [!WARNING]
> The address is like a password. Anybody who has it can post in your channel. Don't put it into chat, a script or a picture. If it got out, delete the webhook in Discord, make a new one, and change the secret.

## What is posted

| | At first |
| --- | --- |
| Bans and unbans | On |
| Kicks | On |
| Warnings | On |
| Reports by players | On |
| What the [anti-cheat](Anti-Cheat.md) finds | On, from 50 points |
| Servers that somebody shut down | On |
| Changes to settings, without the values | On |
| Links to profiles and servers | On |
| Staff who join | Off |

You can turn each of them on or off on the same page, or in `Config.Discord`.

**Never posted:** chat, where somebody is, who sent a report, and reports about your own staff.

Names and reasons can't mention anybody in Discord, not even with `@everyone`.

## When nothing arrives

Look at the top of the Discord page in the panel, or type `;doctor`.

| It says | What to do |
| --- | --- |
| Not set up yet | Check the name of the secret, or join a new server |
| HTTP requests are off | Do step 4, then join a new server |
| Wrong address | Copy the address again. The webhook may have been deleted |
| Discord wants a pause | Nothing. The rest is sent later |
| No answer from Discord | It is tried again. If it stays like this, check that the domain is `discord.com` |
| Discord doesn't let this server in | Nothing. It is tried again by itself, and other servers may still get through |
| Discord didn't take the last message | Use an ordinary text channel |

Servers that ran before you made the secret may need a restart to see it. From Studio only the test is posted, and only with a secret that you make in Studio.

**Alerts can get lost,** because Discord only takes a few at a time. Use the channel to notice things, and the panel to look them up.

## Data of players

The messages contain names, user IDs and reasons. Keystone can't delete them. When a player or Roblox asks you to delete somebody's data, search the channel for their user ID and delete those messages yourself.

The full guide is [docs/DISCORD.md](https://github.com/DrewBokman/keystone-admin/blob/main/docs/DISCORD.md).

## See also

[All pages](Home.md#all-pages) · [Moderation](Moderation.md) · [Reports and replays](Reports-and-Replays.md) · [Your responsibilities](Your-Responsibilities.md)
