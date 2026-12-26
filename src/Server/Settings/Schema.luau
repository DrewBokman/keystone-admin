--!strict
--[[
	Every setting there is, with what it may be, what it is without anybody setting it, and the texts of the
	Settings page.

	Whoever adds something to Config.luau adds one entry here, and nothing anywhere else:

		add("moderation", "Warnings", {
			Path = "Moderation.WarningDays",       -- as in Config.luau
			Label = "Warnings are forgotten after",
			Explain = "Old warnings don't count any more after this time.",
			Rule = { Kind = "number", Min = 0, Max = 3650, IsWhole = true, Unit = "days", Zero = "Never" },
			Default = 365,                         -- the same as in Config.luau
		})

	Then Settings.Moderation.WarningDays has the value, checked, and the page shows it. Kinds of rules are in
	Shared/OptionRules, and what else an entry can have is in the type Option below. Read the setting where it is
	used and not when a module loads, since it can change while the server runs. What has to be made anew then
	follows it with Settings.Follow.

	Config.Discord.Webhook has no entry on purpose. It is a password, and what has one is sent to the page. Only
	Features/Discord/Server/Alerts/Webhook reads it, and takes it out of the configuration.

	A table whose keys are names, such as AntiCheat.Checks, has one entry for each name and is listed in Maps.
	Tests/Settings.spec.luau fails when Config.luau and this file don't have the same settings.
]]

local RunService = game:GetService("RunService")

local Keystone = script.Parent.Parent.Parent
local Checks = require("@Features/AntiCheat/Server/AntiCheat/Checks")
local CodeLimits = require("@Shared/CodeLimits")
local Folders = require("../Folders")
local Keys = require("@Shared/Keys")
local Kinds = require("@Features/AntiCheat/Server/AntiCheat/Kinds")
local OptionRules = require("@Shared/OptionRules")
local SettingsTypes = require("@Shared/SettingsTypes")
local SoundList = require("@Shared/SoundList")

type Rule = OptionRules.Rule

--- What a change leads to, as a sentence. It has to be confirmed, unless it is only a note.
export type Warning = string | { Note: string }
--- Says what a change leads to, or nothing. Get has the values of all settings after the change.
export type Risk = (
	old: any,
	new: any,
	after: { Get: (path: string) -> any, DefaultRole: string }
) -> Warning?

export type Option = {
	--- For the page. SettingsTypes.Option explains these.
	Path: string,
	Group: string,
	Section: string?,
	Label: string,
	Explain: string,
	Rule: Rule,
	--- Nil when it has none.
	Default: any,
	None: string?,
	Step: number?,
	Lock: string?,
	OnlyOff: string?,
	When: string?,
	Keywords: string?,

	--- Text above it, for all that come after it under the same heading.
	Intro: string?,
	--- Something to know about a value, as a sentence, or nil.
	Caution: ((value: any) -> string?)?,
	--- What a change leads to, if that has to be confirmed.
	Risk: Risk?,
	--- What scripts get instead of the value as it is in Config.luau.
	Convert: ((value: any) -> any)?,
	--- Tried in this order when what Config.luau says doesn't fit with another setting.
	Spares: { any }?,
	--- Other players read it, so what is typed in the game goes through the text filter.
	IsPublic: boolean?,
	--- Scripts only get it when somebody has set it.
	IsExtra: boolean?,
}

--- A table of Config.luau whose keys are names.
export type Map = {
	--- What is said about a name that doesn't exist.
	Unknown: string,
	--- What is said about one that exists, but can't be set yet.
	WhyNot: ((name: string) -> string?)?,
	--- What changes of any of them lead to. The values are tables by name.
	Risk: Risk?,
}

local Schema = {}

--- The version of what is saved. Only goes up when its shape changes, not with new settings.
Schema.VERSION = 1

--- Of the page, in order.
Schema.Groups = {
	{
		Id = "interface",
		Label = "Interface",
		Icon = "Panel",
		Explain = "How Keystone looks for everyone, and the keys that open it.",
	},
	{
		Id = "roles",
		Label = "Roles and staff",
		Icon = "Key",
		Explain = "Who your staff are and what they may do.",
	},
	{
		Id = "commands",
		Label = "Commands",
		Icon = "Prompt",
		Explain = "Turn single commands off, or make people wait between uses.",
	},
	{
		Id = "moderation",
		Label = "Moderation",
		Icon = "Ban",
		Explain = "Warnings, bans and the rules of your game.",
	},
	{
		Id = "anticheat",
		Label = "Anti-cheat",
		Icon = "Shield",
		Explain = "How strict it is, and who it leaves alone.",
	},
	{
		Id = "discord",
		Label = "Discord",
		Icon = "Chat",
		Explain = "Posts what happens in your game to a channel in Discord. Everyone who can read that channel sees it, so "
			.. "make it one for your staff.",
	},
	{
		Id = "limits",
		Label = "Limits",
		Icon = "Clock",
		Explain = "How much people can send, and how much there can be at once. The usual values suit nearly every game.",
	},
	{ Id = "places", Label = "Warps and tools", Icon = "Server", Explain = "What some commands can use." },
	{
		Id = "media",
		Label = "Sounds and capes",
		Icon = "Play",
		Explain = "What is heard and seen with some commands.",
	},
	{
		Id = "games",
		Label = "Games and photos",
		Icon = "People",
		Explain = "Hide and seek, tag and races, which staff start for everyone, photo mode, gadgets, and weather.",
	},
	{ Id = "dex", Label = "Dex", Icon = "List", Explain = "The explorer that the dex command opens." },
	{
		Id = "code",
		Label = "Running code",
		Icon = "Code",
		Explain = "Lets people type code and run it here. It can only be turned off in the game, never on.",
	},
	{
		Id = "file",
		Label = "Only in Config.luau",
		Icon = "Lock",
		Explain = "These can't be changed in the game. Each says why.",
	},
} :: { SettingsTypes.Group }

Schema.Options = {} :: { Option }
Schema.Maps = {} :: { [string]: Map }

--- What a role and a command can have. Their paths are Roles.<Id>.<field> and Commands.<name>.<field>.
Schema.RoleFields = {} :: { [string]: Option }
Schema.CommandFields = {} :: { [string]: Option }

--- Old names of settings that were renamed: a pattern for the whole path, and what to put in its place. What was
--- saved under the old name counts for the new one. For example:
---   { "^Moderation%.OldName$", "Moderation.NewName" }
---   { "^Roles%.([%w_]+)%.OldName$", "Roles.%1.NewName" }
---   { "^Commands%.oldname%.(%w+)$", "Commands.newname.%1" }
Schema.Renamed = {
	{ "^Commands%.unclone%.(%w+)$", "Commands.clearclones.%1" },
	{ "^Commands%.unbot%.(%w+)$", "Commands.clearbots.%1" },
} :: { { string } }

--- Permissions that no category gives, or that aren't those of a command, in words.
Schema.Permissions = {
	["developer.run"] = "Run code on the server, and change saved scripts",
	["developer.runclient"] = "Run code on their own device and on those of people with a lower role",
	["developer.code"] = "See and stop code that people with a lower role run",
	["developer.remotes"] = "Watch in Dex what everyone's devices send to the server",
} :: { [string]: string }

local byPath: { [string]: Option } = {}

--- What an entry says itself. The rest comes from where it is.
type Entry = {
	Path: string,
	Label: string,
	Explain: string,
	Rule: Rule,
	Default: any,
	None: string?,
	Step: number?,
	Lock: string?,
	OnlyOff: string?,
	When: string?,
	Keywords: string?,
	Intro: string?,
	Caution: ((value: any) -> string?)?,
	Risk: Risk?,
	Convert: ((value: any) -> any)?,
	Spares: { any }?,
	IsPublic: boolean?,
	IsExtra: boolean?,
}

local function add(group: string, section: string?, entry: Entry)
	local option: Option = table.clone(entry) :: any
	option.Group, option.Section = group, section
	assert(not byPath[option.Path], `{option.Path} has two entries`)
	byPath[option.Path] = option
	table.insert(Schema.Options, option)
end

--- A set of the entries of a list.
local function toSet(list: { any }): { [any]: boolean }
	local set: { [any]: boolean } = {}
	for _, value in list do
		set[value] = true
	end
	return set
end

--- The first entry of a list that another one doesn't have, or nil.
local function findNew(old: { any }, new: { any }): any
	for _, value in new do
		if not table.find(old, value) then
			return value
		end
	end
	return nil
end

--- Says something when a switch is turned one way.
local function whenTurned(on: boolean, text: string): Risk
	return function(old, new): Warning?
		return if new == on and old ~= on then text else nil
	end
end

------------------------------------------------------------------------------------------ interface

local themes: { string } = {}
local themeChoices: { OptionRules.Choice } = {}
for _, module in Keystone.Themes:GetChildren() do
	table.insert(themes, module.Name)
end
table.sort(themes)
for index, name in themes do
	themeChoices[index] = { Value = name, Label = name }
end

--- Names of the files in the Themes folder. What is in them is for clients to check.
Schema.Themes = themes

add("interface", "Look", {
	Path = "Interface.Theme",
	Label = "Theme",
	Explain = "How Keystone looks for everyone who hasn't chosen a theme for themselves.",
	Rule = { Kind = "choice", Choices = themeChoices },
	Default = "Graphite",
	Keywords = "design dark light mode colour color font skin appearance look",
})
add("interface", "Look", {
	Path = "Interface.AllowThemeChoice",
	Label = "Everyone can choose their own theme",
	Explain = "With the theme command and on this page. Off, everyone sees the theme above.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "personal",
})
add("interface", "Look", {
	Path = "Interface.Accent",
	Label = "Accent color",
	Explain = "Used for buttons and highlights in every theme.",
	Rule = { Kind = "color" },
	None = "Each theme's own",
	Default = nil,
	Keywords = "color highlight main",
})
add("interface", "Look", {
	Path = "Interface.SignAnnouncements",
	Label = "Announcements and polls say who they are from",
	Explain = "Off, everyone reads that they are from Staff.",
	Rule = { Kind = "boolean" },
	Default = false,
	Keywords = "name anonymous hidden sign announce poll",
})
add("interface", "Look", {
	Path = "Interface.ScreenShake",
	Label = "Screen shake",
	Explain = "How much explosions, thunder and disasters may shake the screen at most. Everyone can turn it down for "
		.. "themselves, and whoever asked Roblox for less motion never gets any.",
	Rule = {
		Kind = "choice",
		Choices = {
			{ Value = "normal", Label = "Normal" },
			{ Value = "low", Label = "Low" },
			{ Value = "off", Label = "Off" },
		},
	},
	Default = "normal",
	Keywords = "camera shaking motion sickness earthquake vibration",
})
add("interface", "Look", {
	Path = "Interface.Blur",
	Label = "Blur behind windows",
	Explain = "Roblox has this in beta, so check that it works in your game before you turn it on for everyone.",
	Rule = {
		Kind = "choice",
		Choices = {
			{ Value = true, Label = "On" },
			{ Value = "studio", Label = "Only in Studio" },
			{ Value = false, Label = "Off" },
		},
	},
	Default = "studio",
	Keywords = "glass background",
	Convert = function(value)
		return if value == "studio" then RunService:IsStudio() else value
	end,
})
add("interface", "Look", {
	Path = "Interface.ReportButton",
	Label = "Report button for players",
	Explain = "A small button in the top bar that reports somebody to your staff. Without it, players can still type "
		.. "the report command in chat.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "report flag players topbar hide",
})
add("interface", "Keys and chat", {
	Path = "Interface.CommandBarKey",
	Label = "Key for the command bar",
	Explain = "Opens the bar that commands are typed into.",
	Rule = { Kind = "key" },
	Default = "Semicolon",
	Spares = { "Semicolon", "F2" },
	Caution = Keys.GetCaution,
	Keywords = "keybind shortcut hotkey bind console cmdbar",
})
add("interface", "Keys and chat", {
	Path = "Interface.PanelKey",
	Label = "Key for the panel",
	Explain = "Opens and closes this window.",
	Rule = { Kind = "key" },
	Default = "F4",
	Spares = { "F4", "F6", "F7" },
	Caution = Keys.GetCaution,
	Keywords = "keybind shortcut hotkey bind menu open",
})
add("interface", "Keys and chat", {
	Path = "Interface.FlightKey",
	Label = "Key for flight",
	Explain = "Lets go of flight and picks it up again, for people who may fly.",
	Rule = { Kind = "key", IsFlight = true },
	Default = "E",
	Spares = { "E", "F", "G", "H" },
	Caution = Keys.GetCaution,
	Convert = function(value)
		return Enum.KeyCode:FromName(value) or Enum.KeyCode.E
	end,
	Keywords = "keybind shortcut hotkey bind fly",
})
add("interface", "Keys and chat", {
	Path = "Interface.UndoShortcut",
	Label = "Ctrl+Z undoes the last command",
	Explain = "For staff who ran one in the last few minutes, while nothing is typed. Turn it off if Ctrl or Z does "
		.. "something else in your game. The undo command and the buttons work either way.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "undo keybind shortcut hotkey control z revert oops",
})
add("interface", "Keys and chat", {
	Path = "Interface.Prefix",
	Label = "Prefix",
	Explain = "Typed before a command in chat, such as ; in ;kick. The command bar works without it.",
	Rule = { Kind = "prefix" },
	Default = ";",
	Caution = function(value)
		return if value == "/" then "Roblox's own commands in chat start with / as well." else nil
	end,
	Keywords = "chat symbol character semicolon",
})
add("interface", "Keys and chat", {
	Path = "ChatCommands",
	Label = "Commands in chat",
	Explain = "Runs commands that are typed in chat with the prefix. Someone who looks for it can read the names "
		.. "of all commands on their device then, but not who may use them.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "disable chat commands type",
})

------------------------------------------------------------------------------------------- moderation

add("moderation", "Warnings", {
	Path = "Moderation.WarningsBeforeKick",
	Label = "Warnings before a kick",
	Explain = "The player is kicked with this many warnings.",
	Rule = { Kind = "number", Min = 0, Max = 100, IsWhole = true, Unit = "warnings", Zero = "Never" },
	Default = 3,
	When = "Counts from the next warning on.",
	Keywords = "warn strikes automatic",
})
add("moderation", "Warnings", {
	Path = "Moderation.WarningDays",
	Label = "Warnings are forgotten after",
	Explain = "Older ones don't count any more. They are deleted with the next warning.",
	Rule = { Kind = "number", Min = 0, Max = 36500, Unit = "days", Zero = "Never" },
	Default = 365,
	Step = 30,
	Risk = function(old, new): Warning?
		return if new ~= 0 and (old == 0 or new < old)
			then `Warnings older than {new} days are deleted for good.`
			else nil
	end,
	Keywords = "warn strikes expire delete reset",
})
add("moderation", "Kicks and bans", {
	Path = "Moderation.AppealText",
	Label = "Last line of kicks and bans",
	Explain = 'Such as "Appeal in our group." Roblox allows no links, usernames or personal details there.',
	Rule = { Kind = "appeal", Max = 200 },
	Default = "",
	When = "Counts from the next kick or ban on.",
	IsPublic = true,
	Keywords = "message reason discord unban",
})
add("moderation", "Kicks and bans", {
	Path = "Moderation.BanAltAccounts",
	Label = "Ban their other accounts too",
	Explain = "Those that Roblox believes belong to the same person.",
	Rule = { Kind = "boolean" },
	Default = true,
	When = "Counts from the next ban on.",
	Keywords = "alt alts evade evasion",
})
add("moderation", "Reports", {
	Path = "Moderation.Reports",
	Label = "Players can report others",
	Explain = "Your staff see who was reported and why, and decide what to do. Nothing happens by itself.",
	Rule = { Kind = "boolean" },
	Default = true,
	Risk = whenTurned(false, "The reports in every server are deleted."),
	Keywords = "report button staff flag complaint",
})
add("moderation", "Reports", {
	Path = "Moderation.CallStaff",
	Label = "Call staff from other servers",
	Explain = "When nobody in a server can look into a report, staff in other servers are told, and can go there with one "
		.. "press.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "report summon cross server join admin help",
})
add("moderation", "Reports", {
	Path = "Moderation.CallAfter",
	Label = "Call them after",
	Explain = "How long staff in the same server have to take a report first. Without any there, others are told at once.",
	Rule = { Kind = "number", Min = 0, Max = 3600, IsWhole = true, Unit = "seconds", Zero = "At once" },
	Default = 90,
	Keywords = "report summon cross server wait delay",
})
add("moderation", "Reports", {
	Path = "Moderation.ArriveInvisible",
	Label = "Staff arrive invisible",
	Explain = "Whoever joins from another server for a report or a player is invisible until they use visible, so that "
		.. "nobody is warned. Only for those who may use invisible.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "report summon cross server vanish hide",
})
add("moderation", "Staff", {
	Path = "Moderation.NotesOnJoin",
	Label = "Show pinned notes when somebody joins",
	Explain = "Staff see what is pinned about a player who comes to their server. The player never does.",
	Rule = { Kind = "boolean" },
	Default = true,
	When = "Counts for whoever joins from now on.",
	Keywords = "note notes pinned private remember",
})
add("moderation", "Staff", {
	Path = "Moderation.StaffStats",
	Label = "Count what staff do",
	Explain = "Reports that they take and close and how fast, warnings, mutes, kicks, bans and active days, for 30 days. "
		.. "Staff who handle reports see their own.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "stats statistics activity numbers staff performance",
})
add("moderation", "Staff", {
	Path = "Moderation.HideInvisibleStaff",
	Label = "Invisible staff can't be found",
	Explain = "Commands such as goto, view and track don't show staff who are invisible to people with a lower role.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "vanish hide admins moderators",
})
add("moderation", "Rules", {
	Path = "Rules",
	Label = "Rules of your game",
	Explain = "Shown with the rules command, one per line. Keep them short, and put them into the game's "
		.. "description as well, since Roblox asks everyone who bans to state them there.",
	Rule = { Kind = "list", Max = 50, Of = { Kind = "text", Min = 1, Max = 500 } },
	Default = {},
	IsPublic = true,
	Keywords = "guidelines text",
})

------------------------------------------------------------------------------------------- anti-cheat

--- Why neither points nor bans do anything with the modes that checks have.
Schema.NO_KICK = "Checks of two different kinds have to be set to Kick first."

--- Whether points can lead to a kick at all, with the settings that get has.
local function canKick(get: (path: string) -> any): boolean
	return Kinds.CanKick(function(check)
		return Checks.Clamp(check, get(`AntiCheat.Checks.{check}`) or Checks.All[check].Mode)
	end, get("AntiCheat.KickAt"), get("AntiCheat.KickForMovement"))
end

add("anticheat", "In general", {
	Path = "AntiCheat.Enabled",
	Label = "Anti-cheat",
	Explain = "Finds and stops cheating. Most checks watch your game for a while before they act.",
	Rule = { Kind = "boolean" },
	Default = true,
	Risk = whenTurned(false, "Nothing looks for cheating any more, and all scores are cleared."),
	Keywords = "exploit exploiter hack hacker cheater anticheat disable",
})
add("anticheat", "In general", {
	Path = "AntiCheat.NoticeAt",
	Label = "Points before staff are told",
	Explain = "Signs of cheating add points, which fade with time. Some checks tell staff at once.",
	Rule = { Kind = "number", Min = 1, Max = 200, Unit = "points" },
	Default = 30,
	Step = 5,
	Spares = { 30 },
	Caution = function(value)
		return if value > 30 then "Above 30, staff are told later, and about some cheaters never." else nil
	end,
	Keywords = "exploiter hacker cheater alert notify threshold false positive score",
})
add("anticheat", "In general", {
	Path = "AntiCheat.KickAt",
	Label = "Points before a kick",
	Explain = "A kick always needs two different kinds of signs as well.",
	Rule = { Kind = "number", Min = 60, Max = 200, Unit = "points" },
	Default = 80,
	Step = 5,
	Caution = function(value)
		return if value < 80
			then "Below 80, honest players with a bad connection are kicked more easily."
			elseif value > 80 then "Above 80, cheaters are kicked later, and some never."
			else nil
	end,
	Keywords = "exploiter hacker cheater threshold false positive score",
})
add("anticheat", "In general", {
	Path = "AntiCheat.KickForMovement",
	Label = "Kick for movement alone",
	Explain = "At 60 points. Only for games in which nothing on players' devices makes them sprint, dash or launch.",
	Rule = { Kind = "boolean" },
	Default = false,
	Risk = whenTurned(true, "Honest players can be kicked if something in your game moves them quickly."),
	Keywords = "speed fly noclip teleport hacker cheater false positive",
})
add("anticheat", "In general", {
	Path = "AntiCheat.Ban",
	Label = "Ban for 7 days",
	Explain = "When somebody is kicked by their points twice in 30 days. Nothing else in the anti-cheat bans.",
	Rule = { Kind = "boolean" },
	Default = false,
	Risk = function(old, new, after): Warning?
		if not new or old then
			return nil
		elseif canKick(after.Get) then
			return "The anti-cheat can ban people without asking anyone."
		end
		return { Note = `Bans do nothing yet. {Schema.NO_KICK}` }
	end,
	Keywords = "exploiter hacker cheater automatic autoban",
})
add("anticheat", "In general", {
	Path = "AntiCheat.Replays",
	Label = "Replays",
	Explain = "Remembers where everyone was during the last 20 seconds, so that staff can play back what somebody did "
		.. "before they were noticed. Nothing is saved for good.",
	Rule = { Kind = "boolean" },
	Default = true,
	Risk = whenTurned(
		false,
		"The replays in every server are deleted. Those that wait for other servers run out within the hours below."
	),
	Keywords = "record recording ghost playback watch lag",
})
add("anticheat", "In general", {
	Path = "AntiCheat.ReplayHours",
	Label = "Replays for other servers",
	Explain = "How long some replays wait where staff in every server can watch them, also when the server they are from "
		.. "has closed.",
	Rule = { Kind = "number", Min = 0, Max = 24, IsWhole = true, Unit = "hours", Zero = "Not at all" },
	Default = 6,
	Keywords = "record recording ghost playback watch cross server share",
})
add("anticheat", "On players' devices", {
	Path = "AntiCheat.Client",
	Label = "Checks on players' devices",
	Explain = "Four small scripts that show the server that Keystone still runs there.",
	Rule = { Kind = "boolean" },
	Default = true,
	Risk = whenTurned(false, "Nobody is told any more when a cheat stops Keystone on a device."),
	Keywords = "client heartbeat integrity exploiter hacker cheater",
})
add("anticheat", "On players' devices", {
	Path = "AntiCheat.ConsoleSignatures",
	Label = "Error messages of cheats",
	Explain = "Looked for in the console of each device, besides those that Keystone knows. Parts of a message are enough.",
	Rule = { Kind = "list", Max = 12, Of = { Kind = "text", Min = 8, Max = 200 } },
	Default = {},
	Caution = function(value)
		return if #value > 0
			then "Honest players are reported if a script of your game causes one of them."
			else nil
	end,
	Keywords = "console output signature exploiter hacker cheater",
})
add("anticheat", "Never checked", {
	Path = "AntiCheat.Exempt.Users",
	Label = "People",
	Explain = "The anti-cheat ignores them. Staff don't need this: what their commands do is allowed already.",
	Rule = { Kind = "list", Max = 200, Of = { Kind = "user" } },
	Default = {},
	Convert = toSet,
	Risk = function(old, new): Warning?
		return if findNew(old, new) ~= nil
			then "People who are never checked can cheat without anyone being told."
			else nil
	end,
	Keywords = "exempt whitelist ignore bypass allow false positive",
})
add("anticheat", "Never checked", {
	Path = "AntiCheat.Exempt.Roles",
	Label = "Roles",
	Explain = "The anti-cheat ignores everyone who has one of them.",
	Rule = { Kind = "list", Max = 50, Of = { Kind = "role" } },
	Default = {},
	Convert = toSet,
	Risk = function(old, new, after): Warning?
		if table.find(new, after.DefaultRole) and not table.find(old, after.DefaultRole) then
			return "Hardly anyone is checked for cheating any more, since every player without another role is left alone."
		end
		return if findNew(old, new) ~= nil
			then "Roles that are never checked can cheat without anyone being told."
			else nil
	end,
	Keywords = "exempt whitelist ignore bypass allow false positive",
})

--- What the modes are called, as on the panel's page about the anti-cheat.
local MODES: { [string]: string } =
	{ off = "Off", watch = "Only watch", notice = "Tell staff", correct = "Undo it", kick = "Kick" }
--- Headings of the checks by their kind, in order.
local FAMILIES: { { Label: string, Families: { string } } } = {
	{ Label = "Checks: movement", Families = { "Movement" } },
	{ Label = "Checks: hits", Families = { "Hits" } },
	{ Label = "Checks: requests", Families = { "Traffic", "Decoys" } },
	{ Label = "Checks: tools", Families = { "Tools" } },
	{ Label = "Checks: your own", Families = { "Developer" } },
}
local ABOUT_MODES = "How far each check may go. Off: it looks at nothing. Only watch: it notes what it sees. Tell staff: "
	.. "it gives points, and staff are told when there are enough. Undo it: it also undoes what happened, such as by "
	.. "putting somebody back. Kick: its points count towards a kick as well."
--- What each check finds.
local ABOUT: { [string]: string } = {
	Speed = "Moving faster than their WalkSpeed allows.",
	Rise = "Going up further than a jump can.",
	Hover = "Staying in the air without falling.",
	Step = "Being on a much higher floor at once.",
	Teleport = "Being far away at once.",
	Walls = "Going through something solid.",
	Fling = "Spinning fast and throwing others.",
	Invalid = "Being in a position that can't exist.",
	Drop = "Coming down faster than anything falls. A bad connection looks the same, so this never does more than watch.",
	Blink = "Jumping ahead after a pause. A bad connection looks the same, so this never does more than watch.",
	Reach = "Hitting or using something from too far away.",
	Rate = "Calling your remotes more often than you allow.",
	Arguments = "Sending the wrong kinds of values to your remotes.",
	Direction = "Calling a remote of Keystone that only the server uses.",
	Flood = "Sending hundreds of requests to Keystone.",
	ServerErrors = "Causing errors in your scripts with odd values.",
	Tools = "Holding several tools at once.",
	Decoy = "Calling a remote that nothing uses. This one kicks without any other signs.",
	Report = "What your own scripts report.",
}

--- What it means that checks do less than before.
local function compareChecks(old: { [string]: any }, new: { [string]: any }): Warning?
	local silent: { string }, weaker = {}, 0
	for id, mode in new do
		if not Checks.IsAtLeast(mode, old[id]) then
			weaker += 1
			if Checks.IsAtLeast(old[id], "notice") and not Checks.IsAtLeast(mode, "notice") then
				table.insert(silent, `"{Checks.All[id].Name}"`)
			end
		end
	end
	if #silent > 0 then
		table.sort(silent)
		local more = #silent - 3
		local names = `{table.concat(silent, ", ", 1, math.min(#silent, 3))}{if more > 0
			then ` and {more} more`
			else ""}`
		return `Staff aren't told any more about what these checks find: {names}.`
	end
	return if weaker > 0
		then {
			Note = `{if weaker == 1 then "One check does" else `{weaker} checks do`} less against cheaters than before.`,
		}
		else nil
end

Schema.Maps["AntiCheat.Checks"] = {
	Unknown = "there is no such check. ;acstatus lists them",
	Risk = compareChecks,
}
do
	local hasIntro = false
	local function addCheck(section: string, id: string)
		local check = Checks.All[id]
		local limit = Checks.GetLimit(id)
		local choices: { OptionRules.Choice } = {}
		local beyond: { any } = {}
		for _, mode in Checks.Modes do
			if Checks.IsAtLeast(limit, mode) then
				table.insert(choices, { Value = mode, Label = MODES[mode] })
			else
				table.insert(beyond, mode)
			end
		end
		local isWaiting = limit ~= check.MaxMode
		local about = ABOUT[id] or "How far this check may go."
		add("anticheat", section, {
			Path = `AntiCheat.Checks.{id}`,
			Label = check.Name,
			Explain = if isWaiting
				then `{about} It can't go further yet, because more hasn't been tried in Roblox.`
				else about,
			Rule = { Kind = "choice", Choices = choices, Beyond = beyond, IsForNow = isWaiting },
			Default = Checks.Clamp(id, check.Mode),
			IsExtra = true,
			Intro = if hasIntro then nil else ABOUT_MODES,
			Keywords = `check {id} cheater hacker false positive`,
			Caution = function(value)
				return if value == "off" then "Off, it isn't even counted for later." else nil
			end,
		})
		hasIntro = true
	end
	--- Those that are listed already.
	local known: { [string]: boolean } = {}
	local function addAll(section: string, families: { string }?)
		local ids: { string } = {}
		for id, check in Checks.All do
			if not known[id] and (not families or table.find(families, check.Family)) then
				known[id] = true
				table.insert(ids, id)
			end
		end
		table.sort(ids, function(a: string, b: string)
			return Checks.All[a].Name < Checks.All[b].Name
		end)
		for _, id in ids do
			addCheck(section, id)
		end
	end
	for _, heading in FAMILIES do
		addAll(heading.Label, heading.Families)
	end
	addAll("Checks: others", nil)
end

--------------------------------------------------------------------------------------------- discord

add("discord", nil, {
	Path = "Discord.Enabled",
	Label = "Post to Discord",
	Explain = "Tests work while this is off as well, so try it first.",
	Rule = { Kind = "boolean" },
	Default = false,
	Keywords = "webhook alerts log channel notify notifications messages",
})
for _, entry in
	{
		{ "Bans", "Bans and unbans", "Who, for how long, why and by whom.", "ban unban" },
		{ "Kicks", "Kicks", "Those by staff. The ones of the anti-cheat are below.", "kick" },
		{ "Warnings", "Warnings", "With how many somebody has by now.", "warn strikes" },
		{
			"Reports",
			"Reports by players",
			"Without the name of who reported. Reports about staff aren't posted, since they could read them there.",
			"report flag complaint",
		},
	}
do
	add("discord", "What is posted", {
		Path = `Discord.{entry[1]}`,
		Label = entry[2],
		Explain = entry[3],
		Rule = { Kind = "boolean" },
		Default = true,
		Keywords = `webhook alerts {entry[4]}`,
	})
end
add("discord", "What is posted", {
	Path = "Discord.AntiCheat",
	Label = "What the anti-cheat finds",
	Explain = "Everyone it kicks, and why.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "webhook alerts exploiter hacker cheater",
})
add("discord", "What is posted", {
	Path = "Discord.AntiCheatAt",
	Label = "Points before it is posted",
	Explain = "Posts players whose score gets this high, before anybody is kicked. They may be innocent. Staff aren't "
		.. "posted, since they could read it there.",
	Rule = { Kind = "number", Min = 10, Max = 200, Unit = "points", Zero = "Only kicks" },
	Default = 50,
	Step = 5,
	Caution = function(value)
		return if value > 0 and value < 30 then "Below 30, many honest players are posted." else nil
	end,
	Keywords = "webhook alerts exploiter hacker cheater score threshold",
})
add("discord", "What is posted", {
	Path = "Discord.StaffJoins",
	Label = "Staff who join",
	Explain = "At most once in 15 minutes for each of them in a server. Those who arrive invisible aren't posted.",
	Rule = { Kind = "boolean" },
	Default = false,
	Keywords = "webhook alerts admin moderator online activity",
})
add("discord", "What is posted", {
	Path = "Discord.Shutdowns",
	Label = "Servers that are shut down",
	Explain = "With the command shutdown. Servers that close because nobody is left aren't posted.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "webhook alerts close",
})
add("discord", "What is posted", {
	Path = "Discord.SettingChanges",
	Label = "Changes to settings",
	Explain = "Who changed which settings, without the values. The change that turns alerts off is still posted.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "webhook alerts settings audit",
})
add("discord", "How it looks", {
	Path = "Discord.Links",
	Label = "Links to profiles and servers",
	Explain = "Into a server only while whoever it is about is still there, and never into a private one.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "webhook alerts join url",
})

---------------------------------------------------------------------------------------------- limits

add("limits", nil, {
	Path = "Limits.CommandBurst",
	Label = "Commands at once",
	Explain = "How many one person can send without waiting.",
	Rule = { Kind = "number", Min = 1, Max = 1000, IsWhole = true, Unit = "commands" },
	Default = 12,
	Caution = function(value)
		return if value < 5
			then "The panel sends several requests when it opens, so it could feel slow."
			else nil
	end,
	Keywords = "spam rate cooldown",
})
add("limits", nil, {
	Path = "Limits.CommandRate",
	Label = "Commands per second after that",
	Explain = "How many they get back each second.",
	Rule = { Kind = "number", Min = 0.1, Max = 100, Unit = "a second" },
	Default = 3,
	Keywords = "spam rate cooldown",
})
add("limits", nil, {
	Path = "Limits.MaxChain",
	Label = "Commands in one line",
	Explain = "Joined by &&.",
	Rule = { Kind = "number", Min = 1, Max = 50, IsWhole = true, Unit = "commands" },
	Default = 8,
	Keywords = "several multiple batch",
})
add("limits", nil, {
	Path = "Limits.MaxInputLength",
	Label = "Length of a line",
	Explain = "For everything that is typed after commands, such as reasons and announcements.",
	Rule = { Kind = "number", Min = 50, Max = 5000, IsWhole = true, Unit = "characters" },
	Default = 600,
	Step = 50,
	Keywords = "characters",
})
add("limits", nil, {
	Path = "Limits.LogLength",
	Label = "Entries kept in each log",
	Explain = "Older ones are forgotten. Logs only last as long as the server.",
	Rule = { Kind = "number", Min = 10, Max = 5000, IsWhole = true, Unit = "entries" },
	Default = 500,
	Step = 50,
	Caution = function(value)
		return if value < 500 then "Entries above this number are lost at once, also those of today." else nil
	end,
	Keywords = "history",
})

add("limits", nil, {
	Path = "Limits.Clones",
	Label = "Clones in a server",
	Explain = "How many dancing clones there can be at once. They stay until somebody takes them away.",
	Rule = { Kind = "number", Min = 1, Max = 1000, IsWhole = true, Unit = "clones" },
	Default = 50,
	Step = 10,
	Caution = function(value)
		return if value > 100
			then "Every device draws and animates each of them, so this many can make the game slow on phones."
			else nil
	end,
	Keywords = "clone copies dancing most maximum",
})

add("limits", nil, {
	Path = "Limits.Bots",
	Label = "Bots in a server",
	Explain = "How many bots there can be at once. Devices draw the nearest ones in full and simplify the others. "
		.. "With hundreds near a player, their device gets up to 30 KB a second.",
	Rule = { Kind = "number", Min = 1, Max = 3000, IsWhole = true, Unit = "bots" },
	Default = 1000,
	Step = 50,
	Caution = function(value)
		return if value > 1000
			then "Each player sees about the nearest 1000 of them, and with this many they think later."
			else nil
	end,
	Keywords = "bot npc walk follow most maximum",
})

----------------------------------------------------------------------------------- places and sounds

add("places", nil, {
	Path = "ToolFolders",
	Label = "Folders with tools",
	Explain = "Where the give command looks for tools, such as ServerStorage or ReplicatedStorage.Items.",
	Rule = {
		Kind = "list",
		Max = 20,
		Of = {
			Kind = "text",
			Min = 1,
			Max = 200,
			-- What players carry isn't for others, and scripts can't look into the rest.
			Except = { "Players", "CoreGui", "CorePackages", "RobloxReplicatedStorage" },
		},
	},
	Default = { "ServerStorage", "ReplicatedStorage" },
	Caution = function(value)
		local missing: { string } = {}
		for _, path in value do
			if not Folders.Find(path) then
				table.insert(missing, `"{path}"`)
			end
		end
		return if #missing > 0
			then `{table.concat(missing, ", ")} {if #missing == 1 then "isn't" else "aren't"} in this place.`
			else nil
	end,
	Keywords = "give items weapons gear",
})

-------------------------------------------------------------------------------------- sounds and capes

add("media", "Sounds", {
	Path = "Sounds.Enabled",
	Label = "Sounds of commands",
	Explain = "Everyone can also turn them down or off for themselves. This isn't about music that staff play.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "audio mute silent quiet disable",
})
add("media", "Sounds", {
	Path = "Sounds.Volume",
	Label = "How loud",
	Explain = "Compared to the usual volume.",
	Rule = { Kind = "number", Min = 0, Max = 100, Unit = "%", Zero = "No sounds" },
	Default = 100,
	Step = 10,
	Keywords = "audio volume loud quiet mute",
})
add("media", "Sounds", {
	Path = "Sounds.PartyMusic",
	Label = "Music at parties",
	Explain = "Plays during the commands disco and party.",
	Rule = { Kind = "boolean" },
	Default = false,
	When = "Counts from the next party on.",
	Keywords = "audio disco dance song",
})
add("media", "Capes", {
	Path = "CapeMesh",
	Label = "Mesh of capes",
	Explain = "The number in the MeshId of the MeshPart that Studio makes of Cape.glb, and not the ID of the model. "
		.. "Without one, the server makes the mesh itself if it may.",
	Rule = { Kind = "asset", Asset = "mesh", Zero = "None" },
	Default = 98160019514091,
	When = "Counts in servers that start from now on.",
	Keywords = "cape cloth bones model",
})
add("media", "Sounds of your own", {
	Path = "NukeSiren",
	Label = "Siren before a nuke",
	Explain = "An old air raid siren without your own. Your game needs permission to play the ones you set.",
	Rule = { Kind = "asset", Asset = "sound", Zero = "None" },
	Default = SoundList.ByName.NukeSiren.Files[1].Id,
	When = "Counts from the next nuke on.",
	Keywords = "sound audio alarm music",
})
Schema.Maps["Sounds.Replace"] = {
	Unknown = "there is no such sound. docs/SOUNDS.md lists them",
	WhyNot = function(name)
		return if name == "NukeSiren" then "this one is set with Config.NukeSiren" else nil
	end,
}
--- What a sound is called on the page: its name in words, such as "Countdown tick".
local function inWords(name: string): string
	local words = string.lower((string.gsub(name, "(%l)(%u)", "%1 %2")))
	return string.upper(string.sub(words, 1, 1)) .. string.sub(words, 2)
end
--- For the first of them.
local aboutOwn: string? =
	'Put in the ID of a sound that your game may play. Leave it empty for the usual one, or type "none" for no sound.'
for _, sound in SoundList.List do
	if sound.Name ~= "NukeSiren" then
		-- Those that belong to one command only have its name there.
		local isName = string.match(sound.Use, "^%l") ~= nil
		add("media", "Sounds of your own", {
			Path = `Sounds.Replace.{sound.Name}`,
			Label = inWords(sound.Name),
			Explain = if isName then `With the command {sound.Use}.` else `{sound.Use}.`,
			Rule = { Kind = "asset", Asset = "sound", Zero = "None" },
			None = "The usual one",
			Default = nil,
			IsExtra = true,
			Intro = aboutOwn,
			Keywords = `audio replace custom {string.lower(sound.Group)}`,
		})
		aboutOwn = nil
	end
end

---------------------------------------------------------------------------------------------- games

add("games", "Games", {
	Path = "Games.InviteSeconds",
	Label = "Time to answer an invitation",
	Explain = "A game starts earlier when everyone has answered.",
	Rule = { Kind = "number", Min = 5, Max = 120, Unit = "s" },
	Default = 20,
	Step = 5,
	When = "Counts from the next game on.",
	Keywords = "hide seek tag race zombies minigame invite wait join",
})
add("games", "Games", {
	Path = "Games.Area",
	Label = "Size of the field",
	Explain = "How far people can go from where hide and seek, tag or zombies start. Whoever stays outside is brought back, or becomes a zombie.",
	Rule = { Kind = "number", Min = 0, Max = 5000, Unit = "studs", Zero = "The whole map" },
	Default = 200,
	Step = 20,
	When = "Counts from the next game on.",
	Keywords = "hide seek tag zombies minigame area border radius distance",
})
add("games", "Games", {
	Path = "Games.Fireworks",
	Label = "Fireworks for the winner",
	Explain = "Everyone in the server sees them. Only for games with three or more players.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "hide seek tag race zombies minigame win celebration",
})

add("games", "Photo mode", {
	Path = "Photo.ForEveryone",
	Label = "Photo mode for every player",
	Explain = "Players stop the moment on their own screen with the photo command, fly around it and take a picture. "
		.. "Staff can always use it if their role allows the camera commands.",
	Rule = { Kind = "boolean" },
	Default = false,
	Keywords = "photo picture screenshot camera filter blur pose everyone",
})
add("games", "Photo mode", {
	Path = "Photo.Range",
	Label = "How far players can fly the camera",
	Explain = "From their character, and never through walls. Staff can go anywhere.",
	Rule = { Kind = "number", Min = 10, Max = 200, Unit = "studs" },
	Default = 40,
	Step = 10,
	When = "Counts from the next time that somebody opens it.",
	Keywords = "photo camera distance limit free",
})
add("games", "Photo mode", {
	Path = "Photo.Safe",
	Label = "Players are safe in photo mode",
	Explain = "They stand still and can't be hurt, for three minutes at most. They can't open it right after they were "
		.. "hurt, or while they fall. When this is off, photo mode ends as soon as something hits them.",
	Rule = { Kind = "boolean" },
	Default = false,
	When = "Counts from the next time that somebody opens it.",
	Keywords = "photo protect god force field invulnerable fight",
})

add("games", "Gadgets", {
	Path = "Gadgets.JetpackFuel",
	Label = "Fuel of a jetpack",
	Explain = "How long it lifts whoever wears one. It fills up again while they stand on something.",
	Rule = { Kind = "number", Min = 0, Max = 60, Unit = "s", Zero = "Never runs empty" },
	Default = 4,
	Step = 1,
	When = "Counts for jetpacks that are given from then on.",
	Keywords = "jetpack fly fuel tank endless infinite unlimited",
})
add("games", "Gadgets", {
	Path = "Gadgets.PortalsForEveryone",
	Label = "Everyone can go through portals",
	Explain = "Off, only whoever shot them with their portal gun can.",
	Rule = { Kind = "boolean" },
	Default = true,
	Keywords = "portal gun teleport walk through",
})

add("games", "Weather", {
	Path = "Weather.Wind",
	Label = "Wind in rain and snow",
	Explain = "How far it tilts what comes down. Without wind it falls straight, which looks better between high walls.",
	Rule = { Kind = "number", Min = 0, Max = 100, Unit = "%", Zero = "Straight down" },
	Default = 100,
	Step = 10,
	When = "Counts from the next rain, snow or storm on.",
	Keywords = "weather storm slant tilt lean roof wall",
})
add("games", "Weather", {
	Path = "Weather.CloudHeight",
	Label = "Height of the clouds",
	Explain = "From the camera up. Set more than the height of your highest walls, or the clouds hide the top of them.",
	Rule = { Kind = "number", Min = 50, Max = 3000, Unit = "studs" },
	Default = 180,
	Step = 50,
	When = "Counts from the next rain, snow or storm on.",
	Keywords = "weather storm rain snow sky cloud wall high",
})

---------------------------------------------------------------------------------------------------- dex

add("dex", nil, {
	Path = "Dex.Sounds",
	Label = "Sounds of Dex",
	Explain = "Everyone can also turn them off for themselves in Dex.",
	Rule = { Kind = "boolean" },
	Default = true,
	When = "Counts when Dex is opened the next time.",
	Keywords = "audio explorer mute click",
})
add("dex", nil, {
	Path = "Dex.SoundVolume",
	Label = "How loud they are",
	Explain = "Times the usual volume. 0.5 is half as loud.",
	Rule = { Kind = "number", Min = 0, Max = 10, Zero = "No sounds" },
	Default = 1,
	Step = 0.1,
	When = "Counts when Dex is opened the next time.",
	Keywords = "audio explorer volume",
})
add("dex", nil, {
	Path = "Dex.IgnoredRemotes",
	Label = "Remotes that aren't watched",
	Explain = "Names that the Remote Spy leaves out, such as one that is called all the time.",
	Rule = { Kind = "list", Max = 100, Of = { Kind = "text", Min = 1, Max = 100 } },
	Default = {},
	Keywords = "remote spy explorer event function spam",
})
Schema.Maps["Dex.CustomSounds"] = { Unknown = "Dex has no such sound. Config.luau lists them" }
for index, entry in
	{
		{ "Click", "A button is pressed." },
		{ "Toggle", "Something is turned on or off." },
		{ "Select", "Something is selected." },
		{ "Open", "A window opens." },
		{ "Close", "A window closes." },
		{ "Snap", "A window is put next to another." },
		{ "Success", "Something worked." },
		{ "Error", "Something didn't work." },
		{ "Ready", "Dex has loaded." },
		{ "GoodbyeOpen", "The goodbye appears." },
		{ "GoodbyeType", "It is typed." },
		{ "GoodbyeBye", "It is finished." },
		{ "GoodbyeClose", "It goes away." },
	}
do
	add("dex", "Sounds of your own", {
		Path = `Dex.CustomSounds.{entry[1]}`,
		Label = inWords(entry[1]),
		Explain = entry[2],
		Rule = { Kind = "asset", Asset = "sound", Zero = "None" },
		None = "Dex's own",
		Default = nil,
		IsExtra = true,
		Intro = if index == 1
			then "Put in the ID of a sound that your game may play. They count when Dex is opened the next time. "
				.. 'Leave one empty for the sound of Dex, or type "none" for no sound.'
			else nil,
		Keywords = "audio replace custom explorer",
	})
end

---------------------------------------------------------------------------------------- running code

local ONLY_IN_FILE = "Can only be turned on in Config.luau, so that nothing in the game ever can."
local WITH_THE_SWITCH = "Only in Config.luau, together with the switch that turns this on."

add("code", nil, {
	Path = "CodeExecution.Enabled",
	Label = "Running code",
	Explain = "Whoever may run code on the server can do everything that your own scripts can. Turning it off "
		.. "stops all code that is running.",
	Rule = { Kind = "boolean" },
	Default = false,
	OnlyOff = ONLY_IN_FILE,
	Risk = whenTurned(true, "People with the permission can run code here again."),
	Keywords = "script execute loadstring run disable",
})
add("code", nil, {
	Path = "CodeExecution.Server",
	Label = "On the server",
	Explain = "With the command run.",
	Rule = { Kind = "boolean" },
	Default = true,
	OnlyOff = ONLY_IN_FILE,
	Risk = whenTurned(true, "People with the permission can run code on the server again."),
})
add("code", nil, {
	Path = "CodeExecution.Clients",
	Label = "On players' devices",
	Explain = "With the command runclient.",
	Rule = { Kind = "boolean" },
	Default = true,
	OnlyOff = ONLY_IN_FILE,
	Risk = whenTurned(true, "People with the permission can run code on players' devices again."),
})
add("code", "Limits", {
	Path = "CodeExecution.MaxCodeLength",
	Label = "Longest code",
	Explain = "That one piece of code can have.",
	Rule = { Kind = "number", Min = 100, Max = 1e6, Unit = "characters" },
	Default = 50000,
	Lock = WITH_THE_SWITCH,
})
for _, limit in CodeLimits.Fields do
	local usual = if limit.Id == "Busy" then 5 elseif limit.Always then limit.Max else 0
	add("code", "Limits", {
		Path = `CodeExecution.Maximum.{limit.Id}`,
		Label = `Most: {string.lower(limit.Label)}`,
		Explain = limit.Explain,
		Rule = {
			Kind = "number",
			Min = limit.Min,
			Max = limit.Max,
			Clamps = true,
			Unit = limit.Unit,
			Zero = if limit.Always then "The most there can be" else "No maximum",
		},
		Default = usual,
		Lock = WITH_THE_SWITCH,
		-- One that code always has can't be without a maximum.
		Convert = if limit.Always
			then function(value)
				return if value == 0 then limit.Max else value
			end
			else nil,
	})
end

------------------------------------------------------------------------------------ only in the file

add("file", nil, {
	Path = "Hidden",
	Label = "Hide Keystone from players",
	Explain = "Players only get the parts that they need, under names that say nothing.",
	Rule = { Kind = "boolean" },
	Default = true,
	Lock = "It is needed before anything that is saved can be read.",
	Keywords = "secret names replicated storage client",
})
add("file", nil, {
	Path = "Discord.Secret",
	Label = "Secret for Discord",
	Explain = "The name of the secret with the address of the webhook, on create.roblox.com.",
	Rule = { Kind = "text", Min = 1, Max = 60, IsSecretName = true },
	Default = "DiscordWebhook",
	Lock = "Nobody should be able to have the game send another secret.",
	Keywords = "webhook alerts address url",
})
add("file", nil, {
	Path = "InGameSettings.Enabled",
	Label = "This page",
	Explain = "Lets the creator change settings in the game. Off, what was saved still counts.",
	Rule = { Kind = "boolean" },
	Default = true,
	Lock = "Nobody should be able to give this to themselves.",
	Keywords = "configure disable access",
})
add("file", nil, {
	Path = "InGameSettings.Users",
	Label = "Others who can use this page",
	Explain = "They can give themselves and others any role.",
	Rule = { Kind = "list", Max = 50, Of = { Kind = "user" } },
	Default = {},
	Convert = toSet,
	Lock = "Nobody should be able to give this to themselves.",
	Keywords = "configure access trust editors managers",
})
add("file", nil, {
	Path = "InGameSettings.IgnoreSaved",
	Label = "Safe start",
	Explain = "Goes by Config.luau alone. Nothing that was saved is lost, and it can be put back on this page.",
	Rule = { Kind = "boolean" },
	Default = false,
	Lock = "The way out when something saved is wrong has to be outside of what is saved.",
	Keywords = "reset everything locked out broken recover",
})
add("file", nil, {
	Path = "CreatorIsOwner",
	Label = "The creator has the highest role",
	Explain = "The owner of the experience, or of the group that owns it.",
	Rule = { Kind = "boolean" },
	Default = true,
	Lock = "So that you can't lock yourself out.",
	Keywords = "owner admin",
})
add("file", nil, {
	Path = "StudioIsOwner",
	Label = "Everyone has the highest role in Studio",
	Explain = "Has no effect in live servers.",
	Rule = { Kind = "boolean" },
	Default = true,
	Lock = "Only matters in Studio, where Config.luau is at hand.",
	Keywords = "owner test",
})
add("file", nil, {
	Path = "DataStoreName",
	Label = "Name of the data store",
	Explain = "Another name starts over, with nothing saved.",
	Rule = { Kind = "text", Min = 1, Max = 50 },
	Default = "Keystone_v1",
	Lock = "These settings are saved in it themselves.",
	Keywords = "datastore save reset storage",
})
add("file", nil, {
	Path = "Warps",
	Label = "Warps of Config.luau",
	Explain = "Add others with setwarp, which saves where you stand.",
	Rule = { Kind = "positions" },
	Default = {},
	Lock = "Set in Config.luau, where they count in every place. Add others with setwarp.",
	Keywords = "teleport places spots location",
})

----------------------------------------------------------------------------------- roles and commands

local function field(fields: { [string]: Option }, group: string, name: string, entry: any)
	entry.Path, entry.Group = name, group
	fields[name] = entry
end

field(Schema.RoleFields, "roles", "Name", {
	Label = "Name",
	Explain = "What others see. Commands go by the Id, which stays.",
	Rule = { Kind = "text", Min = 1, Max = 50 },
	IsPublic = true,
	Keywords = "rename title rank",
})
field(Schema.RoleFields, "roles", "Level", {
	Label = "Level",
	Explain = "Commands only affect people with a lower level.",
	Rule = { Kind = "number", Min = 0, Max = 1e9 },
	Step = 10,
	Keywords = "rank order hierarchy higher",
})
field(Schema.RoleFields, "roles", "Color", {
	Label = "Color",
	Explain = "Used for the role in the interface.",
	Rule = { Kind = "color" },
	Default = "#A3ABB8",
	Keywords = "color rank",
})
field(Schema.RoleFields, "roles", "Inherits", {
	Label = "Also has what this role can do",
	Explain = "And whatever that one gets from others.",
	Rule = { Kind = "role" },
	None = "None",
	Keywords = "inherit rank permissions",
})
field(Schema.RoleFields, "roles", "Permissions", {
	Label = "Can use",
	Explain = "The commands of this role.",
	Rule = { Kind = "list", Max = 500, Of = { Kind = "permission" } },
	Default = {},
	Keywords = "permissions rank allow rights access",
})
field(Schema.RoleFields, "roles", "Members.Users", {
	Label = "People",
	Explain = "Who has this role in every server.",
	Rule = { Kind = "list", Max = 1000, Of = { Kind = "user" } },
	Default = {},
	Keywords = "add admin moderator staff owner give rank promote hire permanent",
})
field(Schema.RoleFields, "roles", "Members.Groups", {
	Label = "Groups",
	Explain = "Everyone with a rank in a group.",
	Rule = { Kind = "list", Max = 50, Of = { Kind = "group" } },
	Default = {},
	Keywords = "group rank clan community staff",
})
field(Schema.RoleFields, "roles", "Members.GamePasses", {
	Label = "Game passes",
	Explain = "Everyone who owns one of them.",
	Rule = { Kind = "list", Max = 50, Of = { Kind = "pass" } },
	Default = {},
	Keywords = "gamepass vip paid buy donor premium robux",
})

field(Schema.CommandFields, "commands", "Disabled", {
	Label = "Turned off",
	Explain = "Nobody can use it then, and nobody is told that it exists.",
	Rule = { Kind = "boolean" },
	Default = false,
	Keywords = "disable remove block hide off",
})
field(Schema.CommandFields, "commands", "Cooldown", {
	Label = "Wait between uses",
	Explain = "For each person.",
	Rule = { Kind = "number", Min = 0, Max = 86400, Unit = "s", Zero = "None" },
	None = "The command's own",
	Keywords = "cooldown delay spam limit rate",
})
field(Schema.CommandFields, "commands", "Permission", {
	Label = "Needs another permission",
	Explain = "Instead of its own.",
	Rule = { Kind = "permission" },
	None = "Its own",
	Lock = "Change what roles can use instead, on the page about roles.",
	Keywords = "permissions who can use rank",
})

------------------------------------------------------------------------------------------- functions

--- Which part of a path is about what. Role is an Id and Command a name, in lower case.
export type Found = { Option: Option, Role: string?, Command: string?, Field: string? }

--- The setting that a path is about, or nil when there is none. Whether the role exists is for others to say.
function Schema.Find(path: string): Found?
	local option = byPath[path]
	if option then
		return { Option = option }
	end
	local family, name, rest = string.match(path, "^(%a+)%.([%w_]+)%.([%w%.]+)$")
	if not family or #(name :: string) > OptionRules.MAX_ROLE_ID or string.lower(name :: string) ~= name then
		return nil
	end
	if family == "Roles" and Schema.RoleFields[rest :: string] then
		return { Option = Schema.RoleFields[rest :: string], Role = name, Field = rest }
	elseif family == "Commands" and Schema.CommandFields[rest :: string] then
		return { Option = Schema.CommandFields[rest :: string], Command = name, Field = rest }
	end
	return nil
end

--- The Id of a role when a path says whether that role exists. Those can be true or false.
function Schema.FindExists(path: string): string?
	local id = string.match(path, "^Roles%.([%w_]+)%.Exists$")
	return if id and #id <= OptionRules.MAX_ROLE_ID and string.lower(id) == id then id else nil
end

--- The present name of a setting that may have had another one.
function Schema.Rename(path: string): string
	for _, entry in Schema.Renamed do
		if string.find(path, entry[1]) then
			return (string.gsub(path, entry[1], entry[2]))
		end
	end
	return path
end

--- What the page may know about a setting.
function Schema.Describe(option: Option): SettingsTypes.Option
	return {
		Path = option.Path,
		Group = option.Group,
		Section = option.Section,
		Label = option.Label,
		Explain = option.Explain,
		Rule = option.Rule,
		Default = option.Default,
		None = option.None,
		Step = option.Step,
		Lock = option.Lock,
		OnlyOff = option.OnlyOff,
		When = option.When,
		Keywords = option.Keywords,
		Intro = option.Intro,
	}
end

return Schema
