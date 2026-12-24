--[[
	Keystone configuration.

	This file stays on the server. Players are never sent anything from it except the
	Interface section and the names, levels and colours of roles.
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
		Permissions = { "roles.*", "server.*", "world.*", "tools.*", "fun.*", "moderation.*" },
		Members = { Users = {}, Groups = {} },
	},
	{
		Id = "moderator",
		Name = "Moderator",
		Level = 200,
		Color = "#5BA8F5",
		Inherits = "helper",
		Permissions = { "moderation.*", "character.*", "movement.*", "teleport.*" },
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
			"logs.*",
			"moderation.warn",
			"moderation.warnings",
			"moderation.mute",
			"moderation.unmute",
			"moderation.kick",
			"teleport.goto",
			"teleport.return",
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

Config.Interface = {
	--- Typed before commands in chat. Optional in the command bar.
	Prefix = ";",
	--- KeyCode names.
	CommandBarKey = "Semicolon",
	PanelKey = "F4",
	--- Lets go of flight and picks it up again while someone may fly. Not a key that steers it, nor one of
	--- the two above.
	FlightKey = "E",
	--- The name of a file in the Themes folder. Graphite, Paper and Terminal come with Keystone.
	Theme = "Graphite",
	--- Lets everyone pick another theme for themselves, with ;theme or in the panel.
	AllowThemeChoice = true,
	--- Replaces the accent colour of every theme when set.
	-- Accent = "#5EC2B7",
	--- Blurs what is behind windows: true, false or "studio" for Studio only. Roblox has the
	--- object for it, UIBlur, in beta, so check that it works in your experience before using true.
	Blur = "studio",
}

--- Run commands typed in chat with the prefix.
Config.ChatCommands = true

Config.Moderation = {
	--- Warnings before the player is kicked automatically. 0 turns this off.
	WarningsBeforeKick = 3,
	--- Also ban accounts Roblox believes belong to the same person.
	BanAltAccounts = true,
	--- Keep staff who used ;invisible hidden from lower ranks as well: esp, track, inspect, trace,
	--- hitboxes, view, goto and send don't show them or lead to them. false lets those find everyone.
	HideInvisibleStaff = true,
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
	--- What nobody can go above when they set limits for code. 0 is no maximum.
	Maximum = {
		--- Seconds without a pause, for which the whole server stands still.
		Busy = 5,
		--- Seconds from start to end, steps in total and per second, and megabytes.
		Timeout = 0,
		Steps = 0,
		Rate = 0,
		Memory = 0,
	},
}

Config.Limits = {
	--- Commands a player can send at once, and how many they regain per second.
	CommandBurst = 12,
	CommandRate = 3,
	--- Commands in one line joined by &&.
	MaxChain = 8,
	MaxInputLength = 600,
	--- Entries kept for each log.
	LogLength = 500,
}

--- Changing this starts over with no saved roles, warnings, mutes or warps.
Config.DataStoreName = "Keystone_v1"

return Config
