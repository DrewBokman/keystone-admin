--[[
	Keystone configuration.

	This file stays on the server. Players are never sent anything from it except the Interface section and
	their own role. Only roles with "roles.view" are sent the names, levels and colours of the others, and only
	the creator's Settings page in the game shows the rest.

	What the creator saves on that page wins over this file, see Config.InGameSettings.
]]

local Config = {}

--[[
	Roles, in any order. A player gets the highest role they qualify for.

	Id           Short name used in commands, e.g. ;setrole bob moderator
	Level        Rank. Commands only affect people with a lower level than yours.
	Color        Hex colour used in the interface.
	Inherits     Id of a role whose permissions this one also has.
	Permissions  What the role may do. "moderation.kick" is one command, "moderation.*" is a
	             category and "*" is everything. A leading "-" takes a permission away, even if
	             it is inherited.
	Members      Who has the role. All parts are optional:
	             Users       = { 1, 156 }                      user IDs
	             Groups      = { { Id = 7, MinRank = 200 } }   or { Id = 7, Rank = 100 }
	             GamePasses  = { 123456 }

	The role with level 0 is everyone's default. Exactly one is required.
	docs/COMMANDS.md lists every permission.
]]
Config.Roles = {
	{
		Id = "owner",
		Name = "Owner",
		Level = 1000,
		Color = "#F2B84B",
		Permissions = { "*" },
		Members = { Users = {}, Groups = {} },
	},
	{
		Id = "admin",
		Name = "Admin",
		Level = 500,
		Color = "#E5736B",
		Inherits = "moderator",
		Permissions = {
			"roles.*",
			"server.*",
			"world.*",
			"tools.*",
			"fun.*",
			"moderation.*",
			"logs.*",
			"anticheat.*",
			"staff.*",
			-- Making custom commands. Scheduled events need "automation.events", which only the owner has.
			"automation.commands",
		},
		Members = { Users = {}, Groups = {} },
	},
	{
		Id = "moderator",
		Name = "Moderator",
		Level = 200,
		Color = "#5BA8F5",
		Inherits = "helper",
		Permissions = {
			"moderation.*",
			"character.*",
			"movement.*",
			"teleport.*",
			"anticheat.view",
			"anticheat.alerts",
			"anticheat.replay",
		},
		Members = { Users = {}, Groups = {} },
	},
	{
		Id = "helper",
		Name = "Helper",
		Level = 100,
		Color = "#5EC2B7",
		Inherits = "player",
		Permissions = {
			"camera.*",
			"roles.view",
			"logs.logs",
			"logs.joinlogs",
			"moderation.warn",
			"moderation.warnings",
			"moderation.mute",
			"moderation.unmute",
			"moderation.kick",
			"moderation.reports",
			"moderation.notes",
			"teleport.goto",
			"teleport.return",
			"shortcuts.*",
			-- Custom commands. Each step in one still needs its own permission.
			"custom.*",
		},
		Members = { Users = {}, Groups = {} },
	},
	{
		Id = "player",
		Name = "Player",
		Level = 0,
		Color = "#A3ABB8",
		Permissions = { "general.*" },
	},
}

--- Give the owner of the experience (or of the group that owns it) the highest role.
Config.CreatorIsOwner = true

--- Give everyone the highest role while testing in Studio. Has no effect in live servers.
Config.StudioIsOwner = true

--[[
	Changes to individual commands, by name.

	Config.Commands = {
		kick = { Permission = "moderation.warn" },  -- needs a different permission
		explode = { Disabled = true },
		announce = { Cooldown = 60 },               -- seconds between uses, per player
	}
]]
Config.Commands = {}

--- Named places for ;warp, e.g. { Lobby = Vector3.new(0, 10, 0) }. More can be added in game.
Config.Warps = {}

--- Folders searched by ;give, as paths from the DataModel. Only Tools inside are offered.
Config.ToolFolders = { "ServerStorage", "ReplicatedStorage" }

--- ID of the siren that is heard before ;nuke. This one is of an old air raid siren. 0 leaves it out.
Config.NukeSiren = 9113073742

--- What players hear of commands. Each of them can turn it down or off with ;sounds or in the panel. This isn't about
--- ;music, which has a volume of its own.
Config.Sounds = {
	Enabled = true,
	--- From 0 to 100. 0 is the same as Enabled = false.
	Volume = 100,
	--- Plays music during ;disco and ;party.
	PartyMusic = false,
	--- IDs of your own sounds, by the names in docs/SOUNDS.md. 0 leaves one out.
	-- Replace = { Explode = 1234567890, CountdownTick = 0 },
	Replace = {},
}

--- Games that people in a server play together: ;hideandseek, ;tag, ;race and ;zombies.
Config.Games = {
	--- Seconds that people have to accept an invitation, from 5 to 120.
	InviteSeconds = 20,
	--- Studs around the start that hide and seek, tag and zombies are played in, from 40 on. 0 is the whole map.
	Area = 200,
	--- Fireworks for the winner, which everyone in the server sees. Only for games with three or more players.
	Fireworks = true,
}

--- Photo mode, which ;photo opens. Staff with the permission "camera.photo" always have it, without a limit.
Config.Photo = {
	--- Lets every player use it.
	ForEveryone = false,
	--- Studs that players can fly the camera away from their character, from 10 to 200. It can't go through walls.
	Range = 40,
	--- Whether players can't be hurt meanwhile. They can't open it in a fight or a fall then, and not for longer than
	--- three minutes. Otherwise it ends as soon as somebody hits them.
	Safe = false,
}

--- The jetpack and the portal gun, which staff give with ;jetpack and ;portalgun.
Config.Gadgets = {
	--- Seconds that a jetpack burns with a full tank, which fills up while its wearer stands on something. Up to 60, and 0
	--- never runs empty.
	JetpackFuel = 4,
	--- Whether everyone can go through portals, or only whoever shot them.
	PortalsForEveryone = true,
}

--- Rain, snow and storms, which ;rain, ;snow and ;storm bring.
Config.Weather = {
	--- How far the wind tilts what comes down, in percent of the usual, from 0 to 100. With 0 it falls straight down. Choose that for
	--- a map with walls higher than about 100 studs, where wind would leave a dry strip next to each of them.
	Wind = 100,
	--- Studs from the camera up to the clouds, from 50 to 3000. More than your highest walls keeps those in sight.
	CloudHeight = 180,
}

--- The mesh of capes: the number in the MeshId of the MeshPart that Studio makes when you import assets/Cape.glb.
--- The ID of the imported model is another one and doesn't work. With 0 the server makes the mesh itself, which
--- needs "Allow Mesh / Image APIs" in Experience Settings, Security, and an ID-verified owner. docs/CAPES.md has the
--- steps.
Config.CapeMesh = 98160019514091

Config.Interface = {
	--- Typed before commands in chat. Optional in the command bar.
	Prefix = ";",
	--- KeyCode names.
	CommandBarKey = "Semicolon",
	PanelKey = "F4",
	--- Lets go of flight and picks it up again while someone may fly. Not a key that steers it, nor one of
	--- the two above.
	FlightKey = "E",
	--- Undoes your last command with Ctrl+Z, for staff, while nothing is typed and the command bar is closed. Turn it off
	--- if Ctrl or Z does something else in your game.
	UndoShortcut = true,
	--- The name of a file in the Themes folder. Graphite, Paper and Terminal come with Keystone.
	Theme = "Graphite",
	--- Lets everyone pick another theme for themselves, with ;theme or in the panel.
	AllowThemeChoice = true,
	--- Replaces the accent colour of every theme when set.
	-- Accent = "#5EC2B7",
	--- Shows everyone who wrote an announcement or started a poll. Otherwise they are from "Staff".
	SignAnnouncements = false,
	--- Shows every player a small button in the top bar that reports somebody to your staff. Without it they can still
	--- type ;report in chat.
	ReportButton = true,
	--- How much the screen of players may shake at most, from explosions, thunder and disasters: "normal", "low" or "off".
	--- Everyone can turn it down for themselves, with ;screenshake or in the panel.
	ScreenShake = "normal",
	--- Blurs what is behind windows: true, false or "studio" for Studio only. Roblox has the
	--- object for it, UIBlur, in beta, so check that it works in your experience before using true.
	Blur = "studio",
}

--[[
	Sends players only what they need, and gives everything they can see names that say nothing.

	Only people with a role get the command bar, the panel and what belongs to them. Effects are sent to whoever has
	them. The names are different in every server. This makes Keystone harder to look into. What protects it is
	that the server checks every request, which it does either way. The names of all commands can still be read
	while ChatCommands below is on.

	false puts everything into ReplicatedStorage under names you can read, also what only staff use. That is easier
	to follow in Studio while you change Keystone itself.
]]
Config.Hidden = true

--[[
	Run commands typed in chat with the prefix.

	Roblox needs an object for them that every player's device gets. Someone who looks for it there can
	read the names of all commands, but not who may use them. Set this to false to avoid that.
]]
Config.ChatCommands = true

--[[
	The rules of your game, one per line, for ;rules. Keep them short, as long ones are cut off until
	someone presses them. Roblox asks everyone who bans to state the rules where all players can read
	them, so also put them in the game's description.

	Config.Rules = { "Be kind.", "Don't cheat." }
]]
Config.Rules = {}

Config.Moderation = {
	--- Warnings before the player is kicked automatically. 0 turns this off.
	WarningsBeforeKick = 3,
	--- Days until a warning is forgotten. 0 keeps them for good.
	WarningDays = 365,
	--- Shown at the end of every kick and ban message, such as "Appeal in our group." Roblox allows no
	--- links, usernames or personal details there.
	AppealText = "",
	--- Lets players report others to your staff, with ;report or a button. Reports are kept while the server runs. They
	--- never do anything to anybody by themselves.
	Reports = true,
	--- Tell staff in other servers of a report when nobody in its own server can look into it, or nobody took it. They get
	--- a button that brings them there. Only works in a published game.
	CallStaff = true,
	--- Seconds that a report waits for staff in its own server first. 0 tells the others at once.
	CallAfter = 90,
	--- Make staff invisible who come to a server for a report or with ;joinplayer, if they may use ;invisible, so that
	--- nobody is warned.
	ArriveInvisible = true,
	--- Show staff the pinned notes about a player when that player joins their server. Only those who may read them.
	NotesOnJoin = true,
	--- Count what staff do, such as reports they close and how fast, for you to see in the panel. Staff who handle reports
	--- see their own numbers. Only numbers of the last 30 days are kept.
	StaffStats = true,
	--- Also ban accounts Roblox believes belong to the same person.
	BanAltAccounts = true,
	--- Keep staff who used ;invisible hidden from lower ranks as well: esp, track, inspect, trace,
	--- hitboxes, view, goto and send don't show them or lead to them. false lets those find everyone.
	HideInvisibleStaff = true,
}

--[[
	Posts what happens in your game to a channel in Discord. Off until you set it up, which docs/DISCORD.md shows step by
	step: make a webhook in Discord, put its address into a secret of your experience, and turn this on.
]]
Config.Discord = {
	Enabled = false,
	--- The name of the secret that has the address of the webhook. Secrets are on create.roblox.com, below your
	--- experience. The address itself doesn't belong here.
	Secret = "DiscordWebhook",
	--- Only if you can't use a secret: the address itself. WARNING: anyone who has it can post in your channel, and here
	--- everyone reads it who can open the place in Studio or gets a copy of it. Only addresses of Discord work.
	Webhook = "",
	--- What is posted. AntiCheat is every kick by the anti-cheat, and everyone whose score reaches AntiCheatAt points, from
	--- 10 on. 0 is only the kicks.
	Bans = true,
	Kicks = true,
	Warnings = true,
	Reports = true,
	AntiCheat = true,
	AntiCheatAt = 50,
	--- Staff who join, but not those who arrive invisible while HideInvisibleStaff is on.
	StaffJoins = false,
	--- When somebody shuts a server down with ;shutdown. Servers that close because nobody is left aren't posted.
	Shutdowns = true,
	--- Who changed settings in the game and which, without the values.
	SettingChanges = true,
	--- Links to the profiles of people, and into the server while whoever it is about is still there.
	Links = true,
}

--[[
	Finds and stops cheating. Works as it is.

	Most checks first watch your game for a while and only act once they know what is normal in it.
	;acstatus shows how far they are. See docs/ANTICHEAT.md.

	Every check can be:
	  "off"      not looked at
	  "watch"    counted, shown in ;why, nothing happens
	  "notice"   staff are told
	  "correct"  also undone, such as by putting the player back
	  "kick"     may also lead to a kick, together with other signs
	Requests that break the rules of API.Guard are refused whatever is set here.
]]
Config.AntiCheat = {
	Enabled = true,
	--- Changes to single checks, e.g. { Speed = "kick", Walls = "off" }. Names are in ;acstatus.
	Checks = {},
	--- Points before staff are told and before a kick. A kick always needs two different kinds of signs.
	NoticeAt = 30,
	KickAt = 80,
	--- Kick for movement alone as well, at 60 points. Only for games without client-side sprinting,
	--- dashing or launching.
	KickForMovement = false,
	--- Ban for 7 days when somebody is kicked by score twice in 30 days. Nothing else ever bans.
	Ban = false,
	--- Remembers where everyone was during the last 20 seconds, so that staff can play it back with ;replay and see
	--- whether somebody cheated or had a bad connection. Nothing of it is saved for good.
	Replays = true,
	--- Hours that some of these replays wait in memory that all servers share, so that staff can watch in one server what
	--- somebody did in another, also when that one has closed. At most 24. 0 keeps every replay in its own server.
	ReplayHours = 6,
	--- Sends every player four small scripts that show the server that Keystone still runs on their device. What they
	--- look at and what they send is in docs/ANTICHEAT.md. ;acmode client off does the same without a new version.
	Client = true,
	--- More error messages known from cheats, for those scripts to look for. Only the number of a match is sent. Use
	--- parts that no script of your game could cause.
	ConsoleSignatures = {},
	--- Never checked, by user ID and by the Id of a role. Staff don't need this: what Keystone lets them do is
	--- already allowed.
	Exempt = { Users = {}, Roles = {} },
}

--[[
	Lets people type code and run it here, with ;run, on the panel's Code page and in Dex.

	Anyone who may run code on the server can do everything that your own scripts can: change what
	players own, read and overwrite saved data, ban, spend and break things, in ways that no rank of
	Keystone stops. So this is off, only owners have it once it is on, and it can only be turned on here.
	Leave it off while you don't need it. docs/CODE.md has the details.
]]
Config.CodeExecution = {
	Enabled = false,
	--- On the server, and on the devices of players.
	Server = true,
	Clients = true,
	--- Characters that one piece of code can have.
	MaxCodeLength = 50000,
	--- What nobody can go above when they set limits for code. 0 is no maximum, except for Busy.
	Maximum = {
		--- Seconds without a pause, for which the whole server stands still. Never more than 10.
		Busy = 5,
		--- Seconds from start to end, steps in total and per second, and megabytes. A step is one turn of a
		--- loop or one call of a function. CheckEvery can be here, too.
		Timeout = 0,
		Steps = 0,
		Rate = 0,
		Memory = 0,
	},
}

--- For Dex, the explorer that ;dex opens.
Config.Dex = {
	--- Whether it plays sounds at all, and how loud: 0.5 is half as loud. Everyone can also turn them off for
	--- themselves in its settings.
	Sounds = true,
	SoundVolume = 1,
	--- Your own sounds, e.g. { Click = 123456, Open = 0 }. 0 is none. The names are Click, Toggle, Select, Open,
	--- Close, Snap, Success, Error, Ready, GoodbyeOpen, GoodbyeType, GoodbyeBye and GoodbyeClose.
	CustomSounds = {},
	--- Names of remotes that its Remote Spy leaves out, such as one that is called all the time.
	IgnoredRemotes = {},
}

Config.Limits = {
	--- Commands a player can send at once, and how many they regain per second.
	CommandBurst = 12,
	CommandRate = 3,
	--- Commands in one line joined by &&.
	MaxChain = 8,
	MaxInputLength = 600,
	--- Dancing clones of ;clone that can be in a server. Every device draws and animates each of them, so more than about
	--- 100 can make the game slow on phones.
	Clones = 50,
	--- Bots of ;bot that can be in a server, 3000 at most. Devices draw the nearest ones in full and simplify the others.
	Bots = 1000,
	--- Entries kept for each log. The commands of staff and those of everyone else count separately.
	LogLength = 500,
}

--[[
	Lets the creator change settings in the game, on the panel's Settings page, for one place or for all of
	them. For a group's experience the creator is the owner of the group. None of this can be changed there.
]]
Config.InGameSettings = {
	--- false closes the page. What was saved still counts.
	Enabled = true,
	--- User IDs of others who may use it. They can give themselves and others any role.
	Users = {},
	--- Safe start: true goes by this file alone, for when something that was saved is wrong. Nothing is
	--- lost, and it can be put back on the page.
	IgnoreSaved = false,
}

--- Changing this starts over with no saved settings, roles, warnings, mutes or warps.
Config.DataStoreName = "Keystone_v1"

return Config
