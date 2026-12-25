--!strict
--[[
	What every setting is now: Config.luau, changed by what the creator saved in the game. Everything is checked and
	filled in.

	Read a setting where it is used, never into a local when a module loads, since it can change at any time. What has to
	be made anew then follows it with Settings.Follow. Settings that other modules keep themselves, such as what
	;setrole or ;setwarp save, aren't here.

	Schema has the list of all settings. Until Server/Saved.luau has loaded what was saved, Config.luau counts.
]]

local Keystone = script.Parent.Parent
local CheckTypes = require(script.Parent.AntiCheat.Types)
local CodeLimits = require(Keystone.Shared.CodeLimits)
local Document = require(script.Document)
local File = require(script.File)
local Layers = require(script.Layers)
local OptionRules = require(Keystone.Shared.OptionRules)
local Reader = require(script.Reader)
local Signal = require(Keystone.Shared.Signal)

export type GroupRule = Reader.GroupRule
export type RoleConfig = Reader.RoleConfig
export type CommandOverride = Reader.CommandOverride

--- The types of settings that have been here for longer. A new one doesn't need an entry: without it, its type is any.
type Values = {
	--- From the highest to the lowest. The last one is always the default role at level 0. A role stays the same
	--- table while it changes.
	Roles: { RoleConfig },
	CreatorIsOwner: boolean,
	StudioIsOwner: boolean,
	Commands: { [string]: CommandOverride },
	Warps: { [string]: Vector3 },
	ToolFolders: { string },
	Rules: { string },
	ChatCommands: boolean,
	DataStoreName: string,
	Interface: {
		Prefix: string,
		CommandBarKey: string,
		PanelKey: string,
		FlightKey: Enum.KeyCode,
		UndoShortcut: boolean,
		Theme: string,
		--- Names of all themes.
		Themes: { string },
		AllowThemeChoice: boolean,
		--- Nil leaves every theme its own.
		Accent: string?,
		Blur: boolean,
		SceneBlur: boolean,
		[string]: any,
	},
	Moderation: {
		WarningsBeforeKick: number,
		WarningDays: number,
		AppealText: string,
		BanAltAccounts: boolean,
		HideInvisibleStaff: boolean,
		CallStaff: boolean,
		CallAfter: number,
		ArriveInvisible: boolean,
		[string]: any,
	},
	--- What single checks do is up to AntiCheat/Calibration, which also knows what ;acmode changed.
	AntiCheat: {
		Enabled: boolean,
		--- Only those that somebody has set, by the name of the check.
		Checks: { [string]: CheckTypes.Mode },
		NoticeAt: number,
		KickAt: number,
		KickForMovement: boolean,
		Ban: boolean,
		ReplayHours: number,
		Exempt: { Users: { [number]: boolean }, Roles: { [string]: boolean } },
		[string]: any,
	},
	--- Whether people can run code. More than this decides about that, so ask Code.IsOn.
	CodeExecution: {
		Enabled: boolean,
		Server: boolean,
		Clients: boolean,
		MaxCodeLength: number,
		Maximum: CodeLimits.Limits,
		[string]: any,
	},
	Limits: {
		CommandBurst: number,
		CommandRate: number,
		MaxChain: number,
		MaxInputLength: number,
		LogLength: number,
		Clones: number,
		Bots: number,
		[string]: any,
	},
	InGameSettings: { Enabled: boolean, Users: { [number]: boolean }, IgnoreSaved: boolean },

	Changed: Signal.Signal<{ [string]: boolean }>,
	Follow: (paths: { string }, apply: () -> ()) -> (),
	Use: (document: Document.Document?, blocked: { [string]: boolean }?) -> (),
	GetFile: () -> File.File,
	GetLayered: () -> Layers.Layered,
	[string]: any,
}

type Follower = { Paths: { string }, Apply: () -> () }

local Settings = {} :: any

--- Fires after settings have changed and everything that follows them has caught up, with the paths of those that did.
Settings.Changed = Signal.new() :: Signal.Signal<{ [string]: boolean }>

local place = tostring(game.PlaceId)
local followers: { Follower } = {}
--- Mistakes in Config.luau that were reported already.
local reported: { [string]: boolean } = {}

local function report(path: string, text: string)
	local message = `[Keystone] Config.{path}: {text}`
	if not reported[message] then
		reported[message] = true
		warn(message)
	end
end

local file = File.Read(require(Keystone.Config) :: any, report)
local layered: Layers.Layered

--- Puts new values into the tables that others may hold on to.
local function apply(new: Reader.Tree)
	local known: { [string]: RoleConfig } = {}
	for _, role in Settings.Roles or {} do
		known[role.Id] = role
	end
	local roles: { RoleConfig } = Settings.Roles or {}
	table.clear(roles)
	for index, role in new.Roles do
		local kept = known[role.Id]
		if kept then
			for _, name in
				{ "Name", "Level", "Color", "Inherits", "Permissions", "Users", "Groups", "GamePasses" }
			do
				(kept :: any)[name] = (role :: any)[name]
			end
		end
		roles[index] = kept or role
	end
	new.Roles = roles

	for name, value in new do
		local current = Settings[name]
		if name ~= "Roles" and type(value) == "table" and type(current) == "table" then
			table.clear(current)
			for key, entry in value do
				current[key] = entry
			end
		else
			Settings[name] = value
		end
	end
end

--- Takes over what counts now.
local function use(new: Layers.Layered)
	local tree, problems = Reader.Read(new)
	for _, problem in problems do
		report(problem.Path, problem.Text)
	end
	layered = new
	apply(tree)
end

use(Layers.Build(file, nil, place))

--- Paths whose value isn't the same in two states. A role that comes or goes is Roles.<Id>.
local function compare(old: Layers.Layered, new: Layers.Layered): { [string]: boolean }
	local changed: { [string]: boolean } = {}
	for _, state in { old, new } do
		for path in state.Values do
			if not OptionRules.Same(Layers.Get(old, path), Layers.Get(new, path)) then
				changed[path] = true
			end
		end
		for id in state.Roles do
			local before, after = old.Roles[id], new.Roles[id]
			if (before ~= nil and before.Exists) ~= (after ~= nil and after.Exists) then
				changed[`Roles.{id}`] = true
			end
		end
	end
	return changed
end

--- Calls a function whenever one of some settings has changed. A path can also be the beginning of others, such as
--- "Interface" or "Roles". The function must not yield, and it isn't called for the values from the start.
function Settings.Follow(paths: { string }, follow: () -> ())
	table.insert(followers, { Paths = paths, Apply = follow })
end

local function isAbout(follower: Follower, changed: { [string]: boolean }): boolean
	for path in changed do
		for _, wanted in follower.Paths do
			if path == wanted or string.sub(path, 1, #wanted + 1) == `{wanted}.` then
				return true
			end
		end
	end
	return false
end

--- Goes by what is saved from now on, and by Config.luau. Without a document, by Config.luau alone. Texts that are
--- blocked don't count. Doesn't yield.
function Settings.Use(document: Document.Document?, blocked: { [string]: boolean }?)
	local ignored = if Settings.InGameSettings.IgnoreSaved
		then "Safe start is on in Config.luau, so nothing that was saved counts."
		else nil
	local before = layered
	use(Layers.Build(file, document, place, { Blocked = blocked, Ignored = ignored }))
	local changed = compare(before, layered)
	if next(changed) == nil then
		return
	end
	for _, follower in followers do
		if isAbout(follower, changed) then
			-- One that fails must not keep the others from the new values.
			local ok, problem = pcall(follower.Apply)
			if not ok then
				warn(`[Keystone] A setting could not be applied: {problem}`)
			end
		end
	end
	Settings.Changed:Fire(changed)
end

--- What Config.luau says.
function Settings.GetFile(): File.File
	return file
end

--- Where the value of each setting comes from. Don't change it.
function Settings.GetLayered(): Layers.Layered
	return layered
end

return Settings :: Values
