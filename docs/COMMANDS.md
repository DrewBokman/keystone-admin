# Commands

<!-- Written by scripts/commands.luau. Change the commands and run it again instead of editing this file. -->

`<name>` has to be filled in and `[name]` can be left out. If you leave out the players, a command is for you. These
are different: `;esp`, `;hitboxes` and `;conga` take everyone else, `;clearclones` and `;clearbots` take all clones or bots,
and `;hideandseek`, `;tag` and `;race` ask everyone. Disasters and fireworks without a target come in front of you.
"Asks first" means that the command bar and the panel ask for confirmation, and "for a group" that they
only do so for words such as `all`.

"Who" is the lowest role that has the command with the roles that `src/Config.luau` comes with. To change
that, give the permission to a role, or its whole category, as in `"moderation.*"`. `Config.Commands` can
also turn a command off, move it to another permission or give it a cooldown.

One permission belongs to no command alone: `roles.view` lets someone see who has which role, also in the panel. Without it
people only learn their own, and `staff`, `nonstaff` and `role:` stand for nobody.

`;help <command>` shows what each argument takes.

## General

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;capes <style>` | Changes how capes look on your screen: smooth moves them like cloth, simple costs less. Until you choose, capes follow your graphics quality. |  | `general.capes` | Player |
| `;choose <options>` | Picks one of the things you list and tells you. People near you see which number it was. |  | `general.choose` | Player |
| `;coinflip` | Flips a coin. People near you see the result. | `flipcoin` | `general.coinflip` | Player |
| `;eightball <question>` | Answers a question by chance. People near you see the answer, but not the question. | `8ball` | `general.eightball` | Player |
| `;help [command]` | Lists the commands you can use, or explains one. | `commands`, `cmds` | `general.help` | Player |
| `;joingame` | Joins the game that you were asked to play, or one that is on already. |  | `general.joingame` | Player |
| `;leavegame` | Leaves the game that you play, or says no to one that you were asked to play. |  | `general.leavegame` | Player |
| `;panel` | Opens the panel, or a list of what you can type. |  | `general.panel` | Player |
| `;ping` | Shows how long messages take between you and the server. |  | `general.ping` | Player |
| `;rejoin` | Leaves and joins this server again. | `rj` | `general.rejoin` | Player |
| `;report <player> <reason>` | Tells the staff of this game about a player. To report them to Roblox, use Report in its menu. |  | `general.report` | Player |
| `;roll [sides]` | Rolls a die. People near you see the result. |  | `general.roll` | Player |
| `;rules` | Shows the rules of this game. |  | `general.rules` | Player |
| `;screenshake <level>` | Turns down or off how much your screen shakes from explosions, thunder and disasters. It is off anyway while your animations are reduced. | `shake` | `general.screenshake` | Player |
| `;serverinfo` | Shows details about this server. |  | `general.serverinfo` | Player |
| `;sounds <level>` | Turns the sounds of commands down or off for you. Music that staff play stays as it is. |  | `general.sounds` | Player |
| `;theme <name>` | Changes how Keystone looks for you, here and wherever else you play this experience. |  | `general.theme` | Player |
| `;undo [commands]` | Puts back what your last command did, or your last few. Works for a few minutes. | `oops` | `shortcuts.use` | Helper |
| `;vote <option>` | Votes in the poll that is running. Voting again changes your vote. |  | `general.vote` | Player |
| `;whois [player]` | Shows who a player is. |  | `general.whois` | Player |

## Moderation

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;ban <user> [duration] [reason]` | Bans someone from the whole experience, even if they are offline. Asks first. |  | `moderation.ban` | Moderator |
| `;baninfo <user>` | Shows whether someone is banned, and their ban history. |  | `moderation.baninfo` | Moderator |
| `;bans` | Opens the ban list. | `banlist` | `moderation.ban` | Moderator |
| `;closereport <number> <result>` | Closes a report. Nothing happens to the player because of it. |  | `moderation.reports` | Helper |
| `;dropreport <number>` | Leaves a report that you took to other staff. |  | `moderation.reports` | Helper |
| `;jail <players>` | Locks players in a cell until they are released. Ends flight and noclip. |  | `moderation.jail` | Moderator |
| `;joinplayer <player> [now]` | Takes you to the server of this game that a player is in. |  | `moderation.reports` | Helper |
| `;joinreport <number> [now]` | Takes you to the server that a report is from. The report is yours on the way there. |  | `moderation.reports` | Helper |
| `;kick <players> [reason]` | Removes players from this server. They can join again. Asks first for a group. |  | `moderation.kick` | Helper |
| `;lastserver` | Takes you back to the server that you came from with a join command, if it still runs. |  | `moderation.reports` | Helper |
| `;lock [role]` | Lets only people with a role, or a higher one, join this server. | `serverlock` | `moderation.lock` | Moderator |
| `;mute <players> [duration] [reason]` | Stops players from using text and voice chat, also after they rejoin. Asks first for a group. |  | `moderation.mute` | Helper |
| `;mutes` | Lists muted players in this server. | `muted` | `moderation.mute` | Helper |
| `;note <user> <text>` | Saves a private note about someone, which only staff above them can read. | `addnote` | `moderation.notes` | Helper |
| `;notes <user>` | Shows the private notes of your team about someone. |  | `moderation.notes` | Helper |
| `;pinnote <user> [number]` | Shows a note to staff when that player joins, the newest one unless you give a number. |  | `moderation.notes` | Helper |
| `;reopenreport <number>` | Opens a closed report again. |  | `moderation.reports` | Helper |
| `;reports [search]` | Opens the list of players who were reported. |  | `moderation.reports` | Helper |
| `;staffstats` | Opens what staff did in the last weeks. Without the permission for all of it, that is what you did. | `mystats` | `moderation.reports` | Helper |
| `;takereport <number>` | Shows other staff that you are looking at a report. Takes over from lower roles. |  | `moderation.reports` | Helper |
| `;unban <user>` | Lifts a ban. | `pardon` | `moderation.unban` | Moderator |
| `;unjail <players>` | Releases players from jail and puts them back where they were. | `release` | `moderation.unjail` | Moderator |
| `;unlock` | Lets everyone join this server again. | `unserverlock` | `moderation.unlock` | Moderator |
| `;unmute <user>` | Lets someone use chat again, even if they are offline. |  | `moderation.unmute` | Helper |
| `;unnote <user> [number]` | Removes a note of yours or a lower role, the newest one unless you give a number. | `removenote`, `deletenote` | `moderation.notes` | Helper |
| `;unpinnote <user> [number]` | Unpins a note, the newest one unless you give a number. It stays in the list. |  | `moderation.notes` | Helper |
| `;unwarn <user> [number]` | Removes a warning, the latest one unless you give a number. |  | `moderation.unwarn` | Moderator |
| `;warn <players> <reason>` | Shows players a warning and keeps a record of it. Asks first for a group. |  | `moderation.warn` | Helper |
| `;warnings <user>` | Shows someone's warnings. | `warns` | `moderation.warnings` | Helper |

## Anti-cheat

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;acalerts <on>` | Turns the notices of the anti-cheat on or off for you, in this server. |  | `anticheat.alerts` | Moderator |
| `;acanswer <check> <answer>` | Answers what the anti-cheat asked about a check: whether it saw a feature of your game or cheating. |  | `anticheat.configure` | Admin |
| `;acclear <player>` | Sets a player's anti-cheat score to 0, and lets go of them if they are held. What was found stays, marked as cleared. Asks first. |  | `anticheat.manage` | Admin |
| `;acmode <check> <mode>` | Sets how far a check may go in this place. "on" lets it act without learning first, and "default" undoes both. "client" stands for the scripts on players' devices, which can be on or off. |  | `anticheat.configure` | Admin |
| `;acstatus` | Shows what each check of the anti-cheat does here, and how far it is with learning. |  | `anticheat.view` | Moderator |
| `;allow <player> [minutes]` | Turns the movement checks off for a player for a while. With 0 minutes they are on again. |  | `anticheat.manage` | Admin |
| `;doctor` | Looks at how the game is set up, and says what the anti-cheat can't protect. |  | `anticheat.configure` | Admin |
| `;replay <player>` | Plays back the last 20 seconds of a player as a ghost, also of one in another server, or the newest replay of one who left. Only you see it. |  | `anticheat.replay` | Moderator |
| `;rewatch <number>` | Plays a replay that was kept, by its number. They are on the anti-cheat page of each player. |  | `anticheat.replay` | Moderator |
| `;unreplay` | Closes the replay that you are watching. |  | `anticheat.replay` | Moderator |
| `;why <player>` | Shows what the anti-cheat found about a player, and what they are allowed right now. |  | `anticheat.view` | Moderator |

## Roles

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;removerole <user>` | Takes away a role given with setrole or temprole. | `unrank` | `roles.removerole` | Admin |
| `;role [player]` | Shows which role you have, or another player. |  | `general.role` | Player |
| `;roles` | Lists the roles and who has them in this server. | `ranks` | `roles.view` | Helper |
| `;setrole <user> <role>` | Gives someone a role below yours, in every server and until it is removed. | `rank` | `roles.setrole` | Admin |
| `;temprole <user> <role> <duration>` | Gives someone a role below yours for a limited time. | `temprank` | `roles.temprole` | Admin |

## Logs

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;chatlogs [search]` | Shows what was said in this server, as long as Roblox lets games know. | `clogs` | `logs.chatlogs` | Admin |
| `;joinlogs [search]` | Shows who joined and left this server. | `jlogs` | `logs.joinlogs` | Helper |
| `;logs [search]` | Shows the commands used in this server. | `cmdlogs` | `logs.logs` | Helper |

## Character

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;become <players> <user>` | Gives players the avatar of any Roblox user. Names stay the same. | `char` | `character.become` | Moderator |
| `;damage <players> <amount>` | Takes health away. |  | `character.damage` | Moderator |
| `;forcefield [players]` | Puts a force field around players. | `ff` | `character.forcefield` | Moderator |
| `;freeze <players>` | Holds players in place. |  | `character.freeze` | Moderator |
| `;god [players]` | Makes players immune to damage. |  | `character.god` | Moderator |
| `;heal [players]` | Restores full health. |  | `character.heal` | Moderator |
| `;health <players> <amount>` | Sets health and maximum health until the next respawn. Ends god mode. | `hp` | `character.health` | Moderator |
| `;hipheight <players> <height>` | Sets how far the character floats above the ground until resetstats. |  | `character.hipheight` | Moderator |
| `;invisible [players]` | Hides characters and what they carry from everyone. |  | `character.invisible` | Moderator |
| `;jump [players]` | Makes players jump. |  | `character.jump` | Moderator |
| `;jumppower <players> <power>` | Sets jump power until resetstats. The usual power is 50. | `jp` | `character.jumppower` | Moderator |
| `;kill <players>` | Kills players, even in god mode. |  | `character.kill` | Moderator |
| `;refresh [players]` | Respawns players where they are. They keep their tools. | `re` | `character.refresh` | Moderator |
| `;removehats [players]` | Removes hats, hair and other accessories until the next respawn. | `nohats` | `character.removehats` | Moderator |
| `;resetstats [players]` | Puts walking speed, jump power, hip height and size back to normal. |  | `character.resetstats` | Moderator |
| `;respawn [players]` | Respawns players at a spawn point. |  | `character.respawn` | Moderator |
| `;sit [players]` | Makes players sit down. Ends flight. |  | `character.sit` | Moderator |
| `;size <players> <scale>` | Scales characters until resetstats. 1 is the normal size. | `scale` | `character.size` | Moderator |
| `;speed <players> <speed>` | Sets walking speed until resetstats. The usual speed is 16. | `ws`, `walkspeed` | `character.speed` | Moderator |
| `;stun <players>` | Knocks players down so they can't move. Ends flight. |  | `character.stun` | Moderator |
| `;team <players> <team>` | Moves players to a team. |  | `character.team` | Moderator |
| `;thaw [players]` | Lets frozen players move again, also those in the ice of a freeze ray. | `unfreeze` | `character.thaw` | Moderator |
| `;trip <players>` | Makes players fall over. |  | `character.trip` | Moderator |
| `;unbecome [players]` | Gives players their own avatar back. | `unchar` | `character.unbecome` | Moderator |
| `;unforcefield [players]` | Removes force fields. | `unff` | `character.unforcefield` | Moderator |
| `;ungod [players]` | Ends god mode. |  | `character.ungod` | Moderator |
| `;unstun [players]` | Lets stunned players move again. |  | `character.unstun` | Moderator |
| `;visible [players]` | Shows invisible characters again. |  | `character.visible` | Moderator |

## Movement

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;clip [players]` | Ends noclip. | `unnoclip` | `movement.clip` | Moderator |
| `;float [players]` | Lets players walk on air at their current height. E raises it and Q lowers it. |  | `movement.float` | Moderator |
| `;fly [players] [speed] [noclip]` | Lets players fly, by default through everything, at a speed in studs per second. Space goes up and Q goes down. | `flight`, `flynoclip` | `movement.fly` | Moderator |
| `;flyspeed <players> <speed>` | Changes the speed of players who are flying, in studs per second. | `flightspeed` | `movement.flyspeed` | Moderator |
| `;infinitejump [players]` | Lets players jump again in the air. |  | `movement.infinitejump` | Moderator |
| `;noclip [players]` | Lets players walk and fly through things. |  | `movement.noclip` | Moderator |
| `;unfloat [players]` | Ends float. |  | `movement.unfloat` | Moderator |
| `;unfly [players]` | Ends flight. | `ground` | `movement.unfly` | Moderator |
| `;uninfinitejump [players]` | Ends infinite jump. |  | `movement.uninfinitejump` | Moderator |

## Teleport

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;bring <players>` | Brings players to you. |  | `teleport.bring` | Moderator |
| `;coords [player]` | Shows a player's coordinates, ready to use with position. | `coordinates` | `teleport.coords` | Moderator |
| `;goto <player>` | Takes you to a player. | `to` | `teleport.goto` | Helper |
| `;offset <right> <up> <forward>` | Moves you by a number of studs in the direction you face. |  | `teleport.offset` | Moderator |
| `;place <players> <placeId>` | Moves players to another place, by its ID. Asks first. |  | `teleport.place` | Moderator |
| `;position <x> <y> <z>` | Takes you to coordinates. | `pos` | `teleport.position` | Moderator |
| `;removewarp <warp>` | Deletes a warp made with setwarp. | `delwarp` | `teleport.removewarp` | Moderator |
| `;return [players]` | Puts players back where they were before their last teleport. | `back` | `teleport.return` | Helper |
| `;send <players> <destination>` | Sends players to another player. | `tp`, `teleport` | `teleport.send` | Moderator |
| `;setwarp <name>` | Saves where you stand as a warp, for every server of this place. |  | `teleport.setwarp` | Moderator |
| `;spawnpoint [players]` | Makes players respawn where they are standing now. |  | `teleport.spawnpoint` | Moderator |
| `;unspawnpoint [players]` | Makes players respawn at the usual spawns again. |  | `teleport.unspawnpoint` | Moderator |
| `;warp <warp> [players]` | Takes players to a warp. |  | `teleport.warp` | Moderator |
| `;warps` | Lists every warp. |  | `teleport.warps` | Moderator |

## Camera

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;esp [players] [style]` | Shows everyone else, or the players you name, through walls with their name, health, tool and distance. Only you see it. |  | `camera.esp` | Helper |
| `;film [film]` | Makes a flight of the camera: set a few points, and it goes smoothly through them. Only you see it. | `cinematic`, `cinema` | `camera.film` | Helper |
| `;films` | Lists every saved film of this place. |  | `camera.films` | Helper |
| `;fov <degrees>` | Sets your field of view. The usual value is 70. |  | `camera.fov` | Helper |
| `;freecam` | Moves the camera on its own while your character stays put. | `fc` | `camera.freecam` | Helper |
| `;fullbright` | Lights up everything on your own screen. | `fb` | `camera.fullbright` | Helper |
| `;hitboxes [players]` | Shows the real size of everyone else's body parts, or of the players you name, and which ones are enlarged. Only you see it. |  | `camera.hitboxes` | Helper |
| `;inspect <player>` | Shows a small card with a player's speed, height, health, ping and more, as the server sees them. |  | `camera.inspect` | Helper |
| `;photo` | Stops the moment on your screen, so you can fly around it, choose a look and take a picture. | `photomode` | `camera.photo` | Helper |
| `;playfilm <film> [players] [about]` | Shows a saved film to players. They stand still and are safe meanwhile, and can skip it. Asks first for a group. | `showfilm` | `fun.playfilm` | Admin |
| `;removefilm <film>` | Deletes a saved film. Whoever may use this may also save films. | `delfilm` | `camera.removefilm` | Helper |
| `;resetfov` | Puts your field of view back to what it was. | `unfov` | `camera.resetfov` | Helper |
| `;stopfilm [players]` | Ends the film that players are shown. | `unplayfilm` | `fun.playfilm` | Admin |
| `;trace <player> [seconds]` | Draws the path a player takes, to spot flying, teleporting and walking through walls. Only you see it. |  | `camera.trace` | Helper |
| `;track <players>` | Marks players with an outline, their name and how far away they are, and points to those out of view. Only you see it. |  | `camera.track` | Helper |
| `;unesp` | Stops showing players through walls. |  | `camera.unesp` | Helper |
| `;unfilm` | Closes the film that you are making. Its points are still there the next time. | `uncinematic` | `camera.unfilm` | Helper |
| `;unfreecam` | Puts the camera back on your character after freecam. | `unfc` | `camera.unfreecam` | Helper |
| `;unfullbright` | Shows normal lighting on your screen again. | `unfb` | `camera.unfullbright` | Helper |
| `;unhitboxes` | Stops showing hitboxes. |  | `camera.unhitboxes` | Helper |
| `;uninspect` | Closes the card of inspect. |  | `camera.uninspect` | Helper |
| `;unphoto` | Leaves photo mode and puts everything back. | `unphotomode` | `camera.photo` | Helper |
| `;untrace` | Removes the path drawn by trace. |  | `camera.untrace` | Helper |
| `;untrack` | Removes the marks from tracked players. |  | `camera.untrack` | Helper |
| `;unview` | Puts the camera back on your character. | `unspectate`, `unwatch` | `camera.unview` | Helper |
| `;unxray` | Makes the map solid on your screen again. |  | `camera.unxray` | Helper |
| `;view <player>` | Shows what is happening around a player. | `spectate`, `watch` | `camera.view` | Helper |
| `;xray [transparency]` | Makes the map see-through on your own screen. Terrain stays as it is. |  | `camera.xray` | Helper |

## World

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;ambient <color>` | Sets the color of light in shade and indoors. |  | `world.ambient` | Admin |
| `;brightness <amount>` | Sets how strong sunlight and moonlight are. |  | `world.brightness` | Admin |
| `;cleartools` | Removes tools and accessories that lie loose in the world. |  | `world.cleartools` | Admin |
| `;clearweather` | Ends rain, snow and storms. |  | `world.clearweather` | Admin |
| `;day` | Makes it day. |  | `world.day` | Admin |
| `;fog <distance>` | Fills the world with fog. |  | `world.fog` | Admin |
| `;gravity [amount]` | Sets gravity, or puts it back to normal when no amount is given. | `grav` | `world.gravity` | Admin |
| `;music <soundId>` | Plays a sound for everyone, repeating until it is stopped. |  | `world.music` | Admin |
| `;musicvolume <percent>` | Sets how loud the music is, now and for the next sounds. |  | `world.musicvolume` | Admin |
| `;night` | Makes it night. |  | `world.night` | Admin |
| `;nofog` | Removes all fog and haze. | `unfog` | `world.nofog` | Admin |
| `;rain` | Makes it rain for everyone, until clearweather. |  | `world.rain` | Admin |
| `;restorelighting` | Undoes every change to light, time, fog and gravity. | `restoreworld` | `world.restorelighting` | Admin |
| `;snow` | Makes it snow for everyone, until clearweather. |  | `world.snow` | Admin |
| `;stopmusic` | Stops the music started with music. | `unmusic` | `world.stopmusic` | Admin |
| `;storm` | Brings heavy rain with wind, lightning and thunder, until clearweather. |  | `world.storm` | Admin |
| `;time <time>` | Sets the time of day. |  | `world.time` | Admin |

## Tools

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;backpack <player>` | Shows the tools a player carries. |  | `tools.backpack` | Admin |
| `;copytools <player> [to]` | Gives players copies of the tools someone carries. |  | `tools.copytools` | Admin |
| `;give <players> <tool>` | Gives players a tool. |  | `tools.give` | Admin |
| `;removetools [players]` | Takes away the tools players carry. Starter tools come back when they respawn. | `notools` | `tools.removetools` | Admin |
| `;tools` | Lists the tools you can give. |  | `tools.tools` | Admin |

## Fun

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;army <first> <second> [count] [target]` | Lets two armies of bots charge at each other while everybody watches. They hurt no player. | `battle`, `armies` | `fun.army` | Admin |
| `;aurora [style] [seconds]` | Lights up the northern sky with an aurora. By day it gets night for it, and day again afterwards. | `northernlights` | `fun.aurora` | Admin |
| `;avalanche [strength] [target] [deadly]` | Sends an avalanche down a slope nearby, or over flat ground without one. It sweeps people along and buries them to the chest. Asks first. | `snowslide` | `fun.avalanche` | Admin |
| `;balloon [players] [color]` | Gives players a balloon on a string. |  | `fun.balloon` | Admin |
| `;bighead [players]` | Gives players a big head. |  | `fun.bighead` | Admin |
| `;blackhole [target] [seconds]` | Opens a black hole that pulls in loose things and people below your role. They come back at a spawn. Asks first. | `hole` | `fun.blackhole` | Admin |
| `;boss <user> [difficulty] [players]` | Starts a fight against a giant that looks like somebody. Everybody gets a blaster and nobody loses real health. |  | `fun.boss` | Admin |
| `;bot [players] [count] [behavior] [duration]` | Makes bots that look like players and walk around by themselves, with a tag that says so. |  | `fun.bot` | Admin |
| `;bots` | Lists the bots in this server and what they are doing. |  | `fun.bots` | Admin |
| `;bounce [players]` | Makes players bounce whenever they touch the ground. |  | `fun.bounce` | Admin |
| `;bubbles [players]` | Lets bubbles float around players. |  | `fun.bubbles` | Admin |
| `;cape [players] [color]` | Puts a cape on players. |  | `fun.cape` | Admin |
| `;clearbots [players]` | Takes bots away: those that look like some players, also people who have left, or all. | `unbot`, `nobots` | `fun.clearbots` | Admin |
| `;clearclones [players]` | Takes dancing clones away: those of some players, also of people who have left, or all. | `unclone` | `fun.clearclones` | Admin |
| `;clearfx [players]` | Ends every fun effect on players and gives them their normal size. |  | `fun.clearfx` | Admin |
| `;clone [players] [count] [duration]` | Makes dancing clones of players that stay. Tools such as the gravity gun and the rocket launcher work on them. |  | `fun.clone` | Admin |
| `;color <players> <color>` | Covers players in one color from head to toe. |  | `fun.color` | Admin |
| `;confetti [players]` | Throws confetti over players. |  | `fun.confetti` | Admin |
| `;conga <leader> [players]` | Makes players walk behind a leader in a line. Jumping gets them out. |  | `fun.conga` | Admin |
| `;crown [players]` | Puts a golden crown on players. |  | `fun.crown` | Admin |
| `;dance <players> [dance]` | Makes players dance until they walk. |  | `fun.dance` | Admin |
| `;disco [seconds]` | Puts up moving lights in many colors where people are. |  | `fun.disco` | Admin |
| `;dizzy <players> [seconds]` | Makes players see the world sway for a moment, unless they asked for less motion. |  | `fun.dizzy` | Admin |
| `;earthquake [strength] [target]` | Shakes the whole server. From 5 on the ground cracks, and from 6 on people stumble. Nobody gets hurt. Asks first. | `quake` | `fun.earthquake` | Admin |
| `;eclipse [seconds]` | Lets the moon cover the sun. It gets dark, stars come out, and then it is day again. At night the sun comes up for it. | `solareclipse` | `fun.eclipse` | Admin |
| `;emote <players> <emote>` | Makes players do an emote. It ends when they walk. |  | `fun.emote` | Admin |
| `;explode <players>` | Blows players up. Nothing and nobody else is harmed. |  | `fun.explode` | Admin |
| `;face [players]` | Gives players their face back after noface. | `unnoface` | `fun.face` | Admin |
| `;fire [players]` | Surrounds players with harmless fire. |  | `fun.fire` | Admin |
| `;fireworks [target] [length] [style]` | Shows fireworks in the sky, for everyone to see. |  | `fun.fireworks` | Admin |
| `;flood [height] [seconds] [deadly]` | Lets a wave flood the whole map. It sweeps people away, they swim, and the water runs off again. Asks first. |  | `fun.flood` | Admin |
| `;freezeray [players] [seconds]` | Gives players a ray that freezes people in a block of ice. | `icegun` | `fun.freezeray` | Admin |
| `;giant [players]` | Makes players three times as big. |  | `fun.giant` | Admin |
| `;grapple [players]` | Gives players a hook on a rope that they swing on. It also pulls small loose things and bots. | `grapplehook`, `grapplinghook` | `fun.grapple` | Admin |
| `;gravitygun [players]` | Gives players a gun that carries and throws loose things and people. | `gravgun`, `physgun` | `fun.gravitygun` | Admin |
| `;halo [players]` | Puts a halo above players. |  | `fun.halo` | Admin |
| `;hat <players> <catalogId>` | Puts a hat or another accessory from the Roblox catalogue on players. |  | `fun.hat` | Admin |
| `;headsize <players> <scale>` | Changes the size of players' heads. 1 is the normal size. |  | `fun.headsize` | Admin |
| `;hearts [players]` | Lets hearts circle around players. |  | `fun.hearts` | Admin |
| `;hideandseek [players] [minutes] [found] [when]` | Asks players to play hide and seek. Some of them search, the others hide first. | `hide`, `hns` | `fun.hideandseek` | Admin |
| `;hoverboard [players]` | Gives players a hoverboard. It rides over ground and water. | `board` | `fun.hoverboard` | Admin |
| `;jetpack [players]` | Puts a jetpack on players. They fly while they hold jump. | `jet` | `fun.jetpack` | Admin |
| `;launch <players> [height]` | Shoots players into the air. They come down gently. |  | `fun.launch` | Admin |
| `;light [players] [color]` | Makes players give off light. |  | `fun.light` | Admin |
| `;lightningtool [players] [damage]` | Gives players a staff that calls lightning to where they click. | `zeus` | `fun.lightningtool` | Admin |
| `;material <players> <material>` | Makes players look like gold, ice, glass, a ghost and more. |  | `fun.material` | Admin |
| `;meteors [strength] [target] [deadly]` | Starts a meteor shower. Nobody gets hurt, unless deadly is on. Asks first. | `meteorshower` | `fun.meteors` | Admin |
| `;moongravity [players]` | Gives players the gravity of the moon. It stays normal for everyone else. |  | `fun.moongravity` | Admin |
| `;noface [players]` | Takes away players' faces. |  | `fun.noface` | Admin |
| `;nuke [target] [size] [deadly]` | Drops a huge bomb with a mushroom cloud. People are only pushed, unless deadly is on. Asks first. |  | `fun.nuke` | Admin |
| `;paper [players]` | Makes players as flat as paper. |  | `fun.paper` | Admin |
| `;party [seconds]` | Starts a short party with disco lights, confetti and dancing. |  | `fun.party` | Admin |
| `;portalgun [players]` | Gives players a gun that opens two linked portals. People, bots, rockets and loose things go through. | `portals` | `fun.portalgun` | Admin |
| `;race [players] [laps] [when]` | Asks players to race along the course that was set with racepoint. |  | `fun.race` | Admin |
| `;racepoint [what]` | Sets the course for races: the start line, checkpoints and the finish, each where you stand. | `checkpoint` | `fun.racepoint` | Admin |
| `;rainbow [players]` | Lets players shine in slowly changing colors. |  | `fun.rainbow` | Admin |
| `;rocket [players]` | Takes players for a short ride on a rocket. They come down gently. |  | `fun.rocket` | Admin |
| `;rocketlauncher [players] [damage]` | Gives players a launcher whose rockets hurt and push people. The map stays whole. | `rpg`, `bazooka` | `fun.rocketlauncher` | Admin |
| `;sandstorm [strength] [target] [seconds]` | Sends a wall of sand over the map. Nobody sees far in it, and walking against the wind is slow. Nobody gets hurt. | `duststorm`, `haboob` | `fun.sandstorm` | Admin |
| `;slippery [players]` | Makes players slide as if they walked on ice. |  | `fun.slippery` | Admin |
| `;smite <players> [damage]` | Strikes players down with lightning. Nobody next to them is harmed. |  | `fun.smite` | Admin |
| `;smoke [players]` | Surrounds players with smoke. |  | `fun.smoke` | Admin |
| `;sparkles [players]` | Makes players sparkle. |  | `fun.sparkles` | Admin |
| `;spin <players> [speed]` | Makes players spin. |  | `fun.spin` | Admin |
| `;startgame` | Starts the game that people are being asked for, without waiting for the others. |  | `fun.startgame` | Admin |
| `;stoparmy` | Takes both armies away, whoever is winning. | `stoparmies`, `stopbattle`, `unarmy` | `fun.stoparmy` | Admin |
| `;stopaurora` | Lets an aurora fade, and gives everyone the time of day back. | `unaurora` | `fun.stopaurora` | Admin |
| `;stopavalanche` | Lets the snow of an avalanche vanish right away, and frees whoever is in it. | `unavalanche` | `fun.stopavalanche` | Admin |
| `;stopblackhole` | Lets a black hole fade right now. Everybody and everything that it took comes back. | `unblackhole`, `stophole` | `fun.stopblackhole` | Admin |
| `;stopboss` | Ends a boss fight. The giant leaves, and blasters are taken back. | `unboss`, `endboss` | `fun.stopboss` | Admin |
| `;stopearthquake` | Lets an earthquake calm down right now, and the ground close. | `unearthquake`, `stopquake` | `fun.stopearthquake` | Admin |
| `;stopeclipse` | Ends an eclipse and gives everyone the light back. | `uneclipse` | `fun.stopeclipse` | Admin |
| `;stopfireworks` | Ends the fireworks, which fade within a moment. | `unfireworks` | `fun.stopfireworks` | Admin |
| `;stopflood` | Lets the water of a flood run off right away. | `unflood` | `fun.stopflood` | Admin |
| `;stopgame` | Ends the game that is on, or calls it off. Everybody goes back to where they were. | `endgame` | `fun.stopgame` | Admin |
| `;stopmeteors` | Lets a meteor shower fade away right now. | `unmeteors` | `fun.stopmeteors` | Admin |
| `;stopnuke` | Ends a nuke at once and cleans up after it. | `unnuke` | `fun.stopnuke` | Admin |
| `;stopsandstorm` | Lets a sandstorm clear up. | `unsandstorm` | `fun.stopsandstorm` | Admin |
| `;stoptornado` | Ends a tornado at once and cleans up after it. | `untornado` | `fun.stoptornado` | Admin |
| `;stoptsunami` | Lets a tsunami run off right away. | `untsunami` | `fun.stoptsunami` | Admin |
| `;stopvolcano` | Lets a volcano sink back into the ground right away. | `unvolcano` | `fun.stopvolcano` | Admin |
| `;swap <first> [second]` | Makes two players trade places. |  | `fun.swap` | Admin |
| `;tag [players] [minutes] [mode] [when]` | Asks players to play tag. In freeze tag friends free each other, and an infection spreads. |  | `fun.tag` | Admin |
| `;tiny [players]` | Makes players less than half as big. |  | `fun.tiny` | Admin |
| `;title <players> <text>` | Shows a text above players, filtered by Roblox. |  | `fun.title` | Admin |
| `;tornado [strength] [target] [deadly]` | Sends a tornado over the map. People are only thrown around, unless deadly is on. Asks first. | `twister` | `fun.tornado` | Admin |
| `;trail [players] [color]` | Leaves a colored trail behind players. |  | `fun.trail` | Admin |
| `;tsunami [strength] [target] [deadly]` | Sends one huge wave over the map that everyone sees coming. It carries people away and pulls back out. Asks first. | `tidalwave` | `fun.tsunami` | Admin |
| `;unballoon [players]` | Removes balloon. |  | `fun.unballoon` | Admin |
| `;unbounce [players]` | Stops players from bouncing. |  | `fun.unbounce` | Admin |
| `;unbubbles [players]` | Removes bubbles. |  | `fun.unbubbles` | Admin |
| `;uncape [players]` | Removes cape. |  | `fun.uncape` | Admin |
| `;uncolor [players]` | Gives players their own colors back after color. |  | `fun.uncolor` | Admin |
| `;unconga [players]` | Takes players out of a conga line, or ends the line behind a leader. |  | `fun.unconga` | Admin |
| `;uncrown [players]` | Removes crown. |  | `fun.uncrown` | Admin |
| `;undance [players]` | Stops players from dancing. |  | `fun.undance` | Admin |
| `;undizzy [players]` | Ends dizziness early. |  | `fun.undizzy` | Admin |
| `;unemote [players]` | Ends the emote that players are doing. |  | `fun.unemote` | Admin |
| `;unfire [players]` | Removes fire. |  | `fun.unfire` | Admin |
| `;unfreezeray [players]` | Takes freeze rays away. | `unicegun` | `fun.unfreezeray` | Admin |
| `;ungrapple [players]` | Takes grapple hooks away. | `ungrapplehook`, `ungrapplinghook` | `fun.ungrapple` | Admin |
| `;ungravitygun [players]` | Takes gravity guns away. | `ungravgun`, `unphysgun` | `fun.ungravitygun` | Admin |
| `;unhalo [players]` | Removes halo. |  | `fun.unhalo` | Admin |
| `;unhat [players]` | Takes off what hat put on. Other accessories stay. |  | `fun.unhat` | Admin |
| `;unheadsize [players]` | Undoes headsize and bighead. | `unbighead` | `fun.unheadsize` | Admin |
| `;unhearts [players]` | Removes hearts. |  | `fun.unhearts` | Admin |
| `;unhoverboard [players]` | Takes hoverboards away. | `unboard` | `fun.unhoverboard` | Admin |
| `;unjetpack [players]` | Takes jetpacks away. Whoever is in the air comes down unharmed. | `unjet` | `fun.unjetpack` | Admin |
| `;unlight [players]` | Removes light. |  | `fun.unlight` | Admin |
| `;unlightningtool [players]` | Takes lightning staffs away. | `unzeus` | `fun.unlightningtool` | Admin |
| `;unmaterial [players]` | Undoes material. |  | `fun.unmaterial` | Admin |
| `;unmoongravity [players]` | Gives players normal gravity again. |  | `fun.unmoongravity` | Admin |
| `;unpaper [players]` | Makes flat players normal again. |  | `fun.unpaper` | Admin |
| `;unparty` | Ends the party or disco early. | `undisco` | `fun.unparty` | Admin |
| `;unportalgun [players]` | Takes portal guns away. | `unportals` | `fun.unportalgun` | Admin |
| `;unrainbow [players]` | Removes rainbow. |  | `fun.unrainbow` | Admin |
| `;unrocketlauncher [players]` | Takes rocket launchers away. | `unrpg`, `unbazooka` | `fun.unrocketlauncher` | Admin |
| `;unsize [players]` | Puts players back to their normal size after giant, tiny or size. | `ungiant`, `untiny` | `fun.unsize` | Admin |
| `;unslippery [players]` | Lets players walk normally again. |  | `fun.unslippery` | Admin |
| `;unsmoke [players]` | Removes smoke. |  | `fun.unsmoke` | Admin |
| `;unsparkles [players]` | Removes sparkles. |  | `fun.unsparkles` | Admin |
| `;unspin [players]` | Stops players from spinning. |  | `fun.unspin` | Admin |
| `;untitle [players]` | Removes title. |  | `fun.untitle` | Admin |
| `;untrail [players]` | Removes trail. |  | `fun.untrail` | Admin |
| `;unwidth [players]` | Puts the width of players back to normal. |  | `fun.unwidth` | Admin |
| `;volcano [strength] [target] [deadly]` | Lets a volcano grow out of the ground and erupt. Its lava hurts, unless deadly is off. Asks first. | `eruption` | `fun.volcano` | Admin |
| `;width <players> <scale>` | Makes players wider or thinner. 1 is the normal width. |  | `fun.width` | Admin |
| `;zombies [players] [count] [minutes] [when]` | Asks players to run from a horde of zombies. Whoever is caught becomes one, and the last one alive wins. | `zombie`, `horde` | `fun.zombies` | Admin |

## Server

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;announce <text>` | Shows a large message to everyone in this server. |  | `server.announce` | Admin |
| `;broadcast <text>` | Shows a large message to everyone in every server. Asks first. |  | `server.broadcast` | Admin |
| `;countdown <seconds>` | Counts down on everyone's screen. A new one replaces it. |  | `server.countdown` | Admin |
| `;endpoll` | Ends the poll early and shows everyone the result. |  | `server.endpoll` | Admin |
| `;message <players> <text>` | Shows a notice from the staff to the players you choose. They can't answer it. |  | `server.message` | Admin |
| `;poll <question> \| [option 1] \| [option 2] \| ...` | Lets everyone vote for a minute, by pressing a button. Shows everyone the result. |  | `server.poll` | Admin |
| `;shutdown [reason]` | Removes everyone and closes this server. Asks first. |  | `server.shutdown` | Admin |
| `;stopcountdown` | Stops the countdown. |  | `server.stopcountdown` | Admin |

## Data

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;eraseuser <userId>` | Deletes everything Keystone saved about someone, for a request to be forgotten. This also ends their mute and takes away their saved role, and it can't be undone. Asks first. |  | `data.eraseuser` | Owner |

## Developer

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;dex` | Opens Dex, an explorer that can view and change anything in this server. | `explorer`, `newdex` | `developer.dex` | Owner |
| `;undex` | Closes Dex. |  | `developer.dex` | Owner |

## Shortcuts

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;bindkey <key> <line>` | Lets a key on your keyboard run a line. Commands that ask first still do. |  | `shortcuts.use` | Helper |
| `;movepin <from> <to>` | Moves a pinned line up or down. |  | `shortcuts.use` | Helper |
| `;pin <line>` | Keeps a line at the top of your command bar, where one press runs it. |  | `shortcuts.use` | Helper |
| `;shortcuts` | Opens the page with your pinned lines and your keys. |  | `shortcuts.use` | Helper |
| `;unbindkey <key>` | Frees a key that runs a line. |  | `shortcuts.use` | Helper |
| `;unpin <number>` | Takes a line from the top of your command bar. |  | `shortcuts.use` | Helper |

## Automation

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;customcommands` | Opens the page where you make commands out of others, without code. |  | `automation.commands` | Admin |
| `;deletecommand <command>` | Deletes a custom command in every server of this place. restorecommand brings it back. |  | `automation.commands` | Admin |
| `;deleteevent <event>` | Deletes a scheduled event in every server of this place. restoreevent brings it back. |  | `automation.events` | Owner |
| `;events` | Opens the page with what this place does by itself, such as fireworks every hour. |  | `automation.events` | Owner |
| `;pauseevent <event>` | Keeps a scheduled event from running, in every server of this place, until resumeevent. |  | `automation.events` | Owner |
| `;restorecommand <command>` | Brings back a custom command that was deleted in this server. |  | `automation.commands` | Admin |
| `;restoreevent <number>` | Brings back a scheduled event that was deleted in this server. |  | `automation.events` | Owner |
| `;resumeevent <event>` | Lets a paused event go on. |  | `automation.events` | Owner |
| `;runevent <event>` | Runs a scheduled event right now, in this server. Its schedule stays as it is. |  | `automation.events` | Owner |
| `;savecommand <command> <revision> <name> <description> <steps>` | Saves a custom command. The Automation page writes this for you. |  | `automation.commands` | Admin |
| `;saveevent <event> <revision> <name> <when> <unasked> <steps>` | Saves a scheduled event, which runs with your rights. The Automation page writes this for you. |  | `automation.events` | Owner |
| `;testcommand <steps>` | Runs steps once without saving them. Placeholders stand for you and for examples. |  | `automation.commands` | Admin |

## Custom

| Command | What it does | Other names | Permission | Who |
| --- | --- | --- | --- | --- |
| `;stopcustom` | Ends the custom commands you started that are still running. |  | `custom.stopcustom` | Helper |

## Choosing players

Arguments for players take names, beginnings of names, and these words. Join several with commas, as in
`;heal bob,%red,-ada`. People with the same role as you or a higher one are always left out, except for
commands that only look at them or go to them.

| Write | To choose |
| --- | --- |
| `me` | Yourself |
| `all` | Everyone in the server |
| `others` | Everyone except you |
| `random` | One random player |
| `nearest` | The player closest to you |
| `farthest` | The player farthest from you |
| `team` | Everyone on your team |
| `enemies` | Everyone on another team |
| `staff` | Everyone ranked above the default role |
| `nonstaff` | Everyone with the default role |
| `friends` | Your friends in this server |
| `alive` | Players who are alive |
| `dead` | Players who are dead |
| `%red` | Everyone on a team |
| `role:admin` | Everyone with a role |
| `radius:10` | Players within this many studs of you |
| `newer:10` | Accounts younger than this many days |
| `#10` | This many random players |
| `@bob` | An exact username |
| `-bob` | Leave these players out |
