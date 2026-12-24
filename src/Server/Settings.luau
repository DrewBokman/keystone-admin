--!strict
--[[
	Reads Config.luau once, checks it and exposes it with every field filled in.
	Mistakes are reported with the path of the offending field instead of failing later.
]]

local RunService = game:GetService("RunService")

local Keystone = script.Parent.Parent
local Config = require(Keystone.Config) :: any
local Checks = require(script.Parent.AntiCheat.Checks)
local CheckTypes = require(script.Parent.AntiCheat.Types)
local CodeLimits = require(Keystone.Shared.CodeLimits)
local Flight = require(Keystone.Shared.Flight)
local SoundList = require(Keystone.Shared.SoundList)

--- The theme that is used when the configured one doesn't exist.
local DEFAULT_THEME = "Graphite"
--- The lowest score that may lead to a kick. No kind of sign gives more than this alone.
local MIN_KICK_AT = 60
--- Leaves room for a reason in the 400 characters that Roblox allows for a ban.
local MAX_APPEAL_BYTES = 200

export type GroupRule = { Id: number, Rank: number?, MinRank: number? }

export type RoleConfig = {
	Id: string,
	Name: string,
	Level: number,
	Color: string,
	Inherits: string?,
	Permissions: { string },
	Users: { [number]: boolean },
	Groups: { GroupRule },
	GamePasses: { number },
}

export type CommandOverride = { Permission: string?, Disabled: boolean?, Cooldown: number? }

local function problem(path: string, message: string)
	warn(`[Keystone] Config.{path}: {message}`)
end

--- Returns the field when it has the same type as the fallback, and the fallback otherwise.
local function field<T>(container: any, path: string, key: string, fallback: T): T
	local value = if type(container) == "table" then container[key] else nil
	if value == nil then
		return fallback
	end
	if typeof(value) ~= typeof(fallback) then
		problem(
			`{path}{key}`,
			`expected {typeof(fallback)}, got {typeof(value)}. Using {tostring(fallback)}.`
		)
		return fallback
	end
	return value
end

local function numberField(container: any, path: string, key: string, fallback: number, min: number): number
	local value = field(container, path, key, fallback)
	if value ~= value or value < min then
		problem(`{path}{key}`, `must be at least {min}. Using {fallback}.`)
		return fallback
	end
	return value
end

--- The setting for blur: on, off, or on in Studio only.
local function readBlur(container: any): boolean
	local value = if container.Blur == nil then "studio" else container.Blur
	if value == "studio" then
		return RunService:IsStudio()
	elseif type(value) ~= "boolean" then
		problem("Interface.Blur", 'must be true, false or "studio". Using false.')
		return false
	end
	return value
end

--- The number of the uploaded mesh for capes, or 0 for none.
local function readCapeMesh(): number
	local id = Config.CapeMesh
	if id == nil then
		return 0
	elseif type(id) ~= "number" or id < 0 or id % 1 ~= 0 then
		problem(
			"CapeMesh",
			`must be the number in the MeshId of the mesh, or 0, not {tostring(id)}. Using 0.`
		)
		return 0
	end
	return id
end

--- The key that toggles flight. It has to exist and to be free.
local function readFlightKey(container: any, commandBarKey: string, panelKey: string): Enum.KeyCode
	local function read(name: string): (Enum.KeyCode?, string?)
		local key = Enum.KeyCode:FromName(name)
		if not key or key == Enum.KeyCode.None then
			return nil, `there is no key called "{name}"`
		elseif table.find(Flight.RESERVED_KEYS, key) then
			return nil, `{name} already does something else in flight`
		elseif name == commandBarKey then
			return nil, `{name} already opens the command bar`
		elseif name == panelKey then
			return nil, `{name} already opens the panel`
		end
		return key, nil
	end

	local wanted = field(container, "Interface.", "FlightKey", "E")
	local key, reason = read(wanted)
	if key then
		return key
	end
	-- The command bar and the panel can't have taken all of these.
	for _, name in { "E", "F", "G" } do
		local free = read(name)
		if free then
			problem("Interface.FlightKey", `{reason}. Using {name}.`)
			return free
		end
	end
	return Enum.KeyCode.E
end

local function hexField(container: any, path: string, key: string, fallback: string): string
	local value = field(container, path, key, fallback)
	if not string.match(value, "^#%x%x%x%x%x%x$") then
		problem(`{path}{key}`, `"{value}" is not a colour like "#5EC2B7".`)
		return fallback
	end
	return value
end

local function readRole(source: any, index: number): RoleConfig?
	local path = `Roles[{index}].`
	if type(source) ~= "table" or type(source.Id) ~= "string" or not string.match(source.Id, "^[%w_]+$") then
		problem(`Roles[{index}]`, "needs an Id made of letters, digits or underscores. Role ignored.")
		return nil
	end
	if type(source.Level) ~= "number" or source.Level < 0 or source.Level ~= source.Level then
		problem(`{path}Level`, "must be a number, 0 or higher. Role ignored.")
		return nil
	end

	local members = field(source, path, "Members", {} :: any)
	local users: { [number]: boolean } = {}
	for _, userId in field(members, `{path}Members.`, "Users", {} :: any) do
		if type(userId) == "number" then
			users[userId] = true
		else
			problem(
				`{path}Members.Users`,
				`{tostring(userId)} is not a user ID. Names are not accepted because they can change.`
			)
		end
	end

	local groups: { GroupRule } = {}
	for _, rule in field(members, `{path}Members.`, "Groups", {} :: any) do
		local hasRank = type(rule) == "table"
			and (type(rule.Rank) == "number" or type(rule.MinRank) == "number")
		if hasRank and type(rule.Id) == "number" then
			table.insert(groups, { Id = rule.Id, Rank = rule.Rank, MinRank = rule.MinRank })
		else
			problem(
				`{path}Members.Groups`,
				"each entry needs an Id and either a Rank or a MinRank. Entry ignored."
			)
		end
	end

	local passes: { number } = {}
	for _, passId in field(members, `{path}Members.`, "GamePasses", {} :: any) do
		if type(passId) == "number" then
			table.insert(passes, passId)
		end
	end

	local permissions: { string } = {}
	for _, pattern in field(source, path, "Permissions", {} :: any) do
		if type(pattern) == "string" and string.match(pattern, "^%-?[%w_%.%*]+$") then
			table.insert(permissions, string.lower(pattern))
		else
			problem(`{path}Permissions`, `{tostring(pattern)} is not a permission. Entry ignored.`)
		end
	end

	return {
		Id = string.lower(source.Id),
		Name = field(source, path, "Name", source.Id :: string),
		Level = source.Level,
		Color = hexField(source, path, "Color", "#A3ABB8"),
		Inherits = if type(source.Inherits) == "string" then string.lower(source.Inherits) else nil,
		Permissions = permissions,
		Users = users,
		Groups = groups,
		GamePasses = passes,
	}
end

--- Roles sorted from highest to lowest. The last one is always the default role at level 0.
local function readRoles(): { RoleConfig }
	local roles: { RoleConfig } = {}
	local seen: { [string]: boolean } = {}
	local default: RoleConfig? = nil

	for index, source in field(Config, "", "Roles", {} :: any) do
		local role = readRole(source, index)
		if not role then
			continue
		end
		if seen[role.Id] then
			problem(`Roles[{index}]`, `another role already uses the Id "{role.Id}". Role ignored.`)
			continue
		end
		if role.Level == 0 then
			if default then
				problem(
					`Roles[{index}]`,
					`"{default.Id}" is already the default role at level 0. Role ignored.`
				)
				continue
			end
			default = role
		end
		seen[role.Id] = true
		table.insert(roles, role)
	end

	if not default then
		problem("Roles", "no role has level 0. Adding a default role without permissions.")
		local id = if seen.player then "default_player" else "player"
		table.insert(roles, {
			Id = id,
			Name = "Player",
			Level = 0,
			Color = "#A3ABB8",
			Permissions = {},
			Users = {},
			Groups = {},
			GamePasses = {},
		})
	end

	table.sort(roles, function(a: RoleConfig, b: RoleConfig)
		return a.Level > b.Level
	end)
	return roles
end

local function readWarps(): { [string]: Vector3 }
	local warps: { [string]: Vector3 } = {}
	for name, position in field(Config, "", "Warps", {} :: any) do
		if type(name) == "string" and typeof(position) == "Vector3" then
			warps[name] = position
		else
			problem(`Warps.{tostring(name)}`, "must be a Vector3. Warp ignored.")
		end
	end
	return warps
end

--- The sounds that the experience has of its own, by their name in SoundList. 0 is for none.
local function readSounds(container: any): { [string]: number }
	local own: { [string]: number } = {}
	local function read(path: string, name: string, id: any)
		if type(id) == "number" and id >= 0 and id % 1 == 0 then
			own[name] = id
		else
			problem(path, "needs the ID of a sound, or 0 for none. Using the usual one.")
		end
	end
	for name, id in field(container, "Sounds.", "Replace", {} :: any) do
		local path = `Sounds.Replace.{tostring(name)}`
		if SoundList.ByName[name] then
			read(path, name, id)
		else
			problem(path, "there is no such sound. docs/SOUNDS.md lists them.")
		end
	end
	if Config.NukeSiren ~= nil and Config.NukeSiren ~= SoundList.ByName.NukeSiren.Files[1].Id then
		read("NukeSiren", "NukeSiren", Config.NukeSiren)
	end
	return own
end

--- How loud sounds are, in percent.
local function readVolume(container: any): number
	local volume = field(container, "Sounds.", "Volume", 100)
	if not (volume >= 0 and volume <= 100) then
		problem("Sounds.Volume", "must be from 0 to 100. Using 100.")
		return 100
	end
	return volume
end

--- The highest limits for code that people run. 0 is none, except where there always has to be one.
local function readCodeMaximum(container: any): CodeLimits.Limits
	local maximum: any = {}
	for _, limit in CodeLimits.Fields do
		local fallback = if limit.Always then limit.Max else 0
		local value = numberField(container, "CodeExecution.Maximum.", limit.Id, fallback, 0)
		if value ~= 0 and (value < limit.Min or value > limit.Max) then
			problem(
				`CodeExecution.Maximum.{limit.Id}`,
				`must be from {limit.Min} to {limit.Max}. Using {math.clamp(value, limit.Min, limit.Max)}.`
			)
			value = math.clamp(value, limit.Min, limit.Max)
		end
		maximum[limit.Id] = if value == 0 then fallback else value
	end
	return maximum
end

--- Lines of the rules, without empty ones.
local function readRules(): { string }
	local rules: { string } = {}
	for index, line in field(Config, "", "Rules", {} :: any) do
		if type(line) == "string" and string.find(line, "%S") then
			table.insert(rules, line)
		else
			problem(`Rules[{index}]`, "must be a text. Line ignored.")
		end
	end
	return rules
end

--- What kicked and banned people are told last. Roblox doesn't allow links or personal details there.
local function readAppealText(container: any): string
	local text = field(container, "Moderation.", "AppealText", "")
	local lowered = string.lower(text)
	if #text > MAX_APPEAL_BYTES or not utf8.len(text) then
		problem("Moderation.AppealText", `can be at most {MAX_APPEAL_BYTES} characters long. Leaving it out.`)
		return ""
	end
	for _, pattern in { "://", "www%.", "%w%.%a%a+/", "%w%.com", "%w%.gg", "@" } do
		if string.find(lowered, pattern) then
			problem(
				"Moderation.AppealText",
				"must not contain links or usernames, which Roblox doesn't allow there. Leaving it out."
			)
			return ""
		end
	end
	return text
end

--- The modes that single checks of the anti-cheat were given, by the name of the check.
local function readChecks(container: any): { [string]: CheckTypes.Mode }
	local modes: { [string]: CheckTypes.Mode } = {}
	for name, value in field(container, "AntiCheat.", "Checks", {} :: any) do
		local path = `AntiCheat.Checks.{tostring(name)}`
		local id = if type(name) == "string" then Checks.Find(name) else nil
		local mode = Checks.ParseMode(value)
		if not id then
			problem(path, "there is no such check. ;acstatus lists them.")
		elseif Checks.All[id].Later then
			problem(path, "this check isn't built yet, so the setting does nothing.")
		elseif not mode then
			problem(
				path,
				`must be one of "{table.concat(Checks.Modes, '", "')}". Using "{Checks.All[id].Mode}".`
			)
		else
			local strictest = Checks.All[id].MaxMode
			if not Checks.IsAtLeast(strictest, mode) then
				problem(path, `can be "{strictest}" at most. Using that.`)
				mode = strictest
			end
			local limit = Checks.GetLimit(id)
			if not Checks.IsAtLeast(limit, mode) then
				problem(path, `stays at "{limit}" for now, because more hasn't been tried in Roblox yet.`)
			end
			modes[id] = mode
		end
	end
	return modes
end

--- Who the anti-cheat leaves alone. Roles have to be among those that were read before.
local function readExempt(
	container: any,
	roles: { RoleConfig }
): { Users: { [number]: boolean }, Roles: { [string]: boolean } }
	local source = field(container, "AntiCheat.", "Exempt", {} :: any)
	local users: { [number]: boolean } = {}
	for _, userId in field(source, "AntiCheat.Exempt.", "Users", {} :: any) do
		if type(userId) == "number" then
			users[userId] = true
		else
			problem("AntiCheat.Exempt.Users", `{tostring(userId)} is not a user ID. Entry ignored.`)
		end
	end
	local exempt: { [string]: boolean } = {}
	for _, id in field(source, "AntiCheat.Exempt.", "Roles", {} :: any) do
		local wanted = string.lower(tostring(id))
		local exists = false
		for _, role in roles do
			exists = exists or role.Id == wanted
		end
		if exists then
			exempt[wanted] = true
		else
			problem("AntiCheat.Exempt.Roles", `there is no role with the Id "{tostring(id)}". Entry ignored.`)
		end
	end
	return { Users = users, Roles = exempt }
end

--- Sounds that Dex plays instead of its own, by the name of the sound: an asset ID, or "" for none.
local function readDexSounds(container: any): { [string]: string | number }
	local sounds: { [string]: string | number } = {}
	for name, sound in field(container, "Dex.", "CustomSounds", {} :: any) do
		if type(name) ~= "string" or not string.find(name, "^%a+$") then
			problem("Dex.CustomSounds", `{tostring(name)} is not the name of a sound. Entry ignored.`)
		elseif type(sound) ~= "string" and type(sound) ~= "number" then
			problem(`Dex.CustomSounds.{name}`, 'must be an asset ID, or "" for none. Entry ignored.')
		else
			sounds[name] = sound
		end
	end
	return sounds
end

--- Names of remotes that Dex's Remote Spy leaves out.
local function readIgnoredRemotes(container: any): { string }
	local names: { string } = {}
	for index, name in field(container, "Dex.", "IgnoredRemotes", {} :: any) do
		if type(name) == "string" then
			table.insert(names, name)
		else
			problem(`Dex.IgnoredRemotes[{tostring(index)}]`, "must be the name of a remote. Entry ignored.")
		end
	end
	return names
end

local antiCheat = field(Config, "", "AntiCheat", {} :: any)
local code = field(Config, "", "CodeExecution", {} :: any)
local dex = field(Config, "", "Dex", {} :: any)
local interface = field(Config, "", "Interface", {} :: any)
local moderation = field(Config, "", "Moderation", {} :: any)
local limits = field(Config, "", "Limits", {} :: any)
local sounds = field(Config, "", "Sounds", {} :: any)

local prefix = field(interface, "Interface.", "Prefix", ";")
if prefix == "" or string.find(prefix, '[%s%w"]') then
	problem("Interface.Prefix", "must be punctuation. Using ;")
	prefix = ";"
end

--- Names of the modules in the Themes folder. The clients check what is in them.
local themes: { string } = {}
for _, module in Keystone.Themes:GetChildren() do
	table.insert(themes, module.Name)
end
table.sort(themes)

local theme = field(interface, "Interface.", "Theme", DEFAULT_THEME)
if not table.find(themes, theme) then
	problem("Interface.Theme", `there is no theme called "{theme}". Using {DEFAULT_THEME}.`)
	theme = DEFAULT_THEME
end

local commandBarKey = field(interface, "Interface.", "CommandBarKey", "Semicolon")
local panelKey = field(interface, "Interface.", "PanelKey", "F4")

local commandOverrides: { [string]: CommandOverride } = {}
for name, override in field(Config, "", "Commands", {} :: any) do
	if type(override) == "table" then
		commandOverrides[string.lower(tostring(name))] = {
			Permission = if type(override.Permission) == "string"
				then string.lower(override.Permission)
				else nil,
			Disabled = override.Disabled == true,
			Cooldown = if type(override.Cooldown) == "number" then override.Cooldown else nil,
		}
	else
		problem(`Commands.{tostring(name)}`, "must be a table.")
	end
end

local roles = readRoles()

local kickAt = numberField(antiCheat, "AntiCheat.", "KickAt", 80, MIN_KICK_AT)
local noticeAt = numberField(antiCheat, "AntiCheat.", "NoticeAt", 30, 1)
if noticeAt > kickAt then
	problem("AntiCheat.NoticeAt", `is above KickAt, so staff would only hear of a kick. Using 30.`)
	noticeAt = 30
end

local volume = readVolume(sounds)

local Settings = {
	Roles = roles,
	CreatorIsOwner = field(Config, "", "CreatorIsOwner", true),
	StudioIsOwner = field(Config, "", "StudioIsOwner", true),
	Commands = commandOverrides,
	Warps = readWarps(),
	ToolFolders = field(Config, "", "ToolFolders", {} :: { string }),
	Rules = readRules(),
	CapeMesh = readCapeMesh(),
	Sounds = {
		--- Without any volume there is nothing to choose or to send either.
		Enabled = field(sounds, "Sounds.", "Enabled", true) and volume > 0,
		Volume = volume,
		PartyMusic = field(sounds, "Sounds.", "PartyMusic", false),
		Replace = readSounds(sounds),
	},
	ChatCommands = field(Config, "", "ChatCommands", true),
	DataStoreName = field(Config, "", "DataStoreName", "Keystone_v1"),
	Interface = {
		Prefix = prefix,
		CommandBarKey = commandBarKey,
		PanelKey = panelKey,
		FlightKey = readFlightKey(interface, commandBarKey, panelKey),
		Theme = theme,
		Themes = themes,
		AllowThemeChoice = field(interface, "Interface.", "AllowThemeChoice", true),
		--- Nil leaves every theme its own.
		Accent = if interface.Accent ~= nil
			then hexField(interface, "Interface.", "Accent", "#5EC2B7")
			else nil,
		Blur = readBlur(interface),
		--- Not in beta, so only turned off along with the rest.
		SceneBlur = interface.Blur ~= false,
	},
	Moderation = {
		WarningsBeforeKick = numberField(moderation, "Moderation.", "WarningsBeforeKick", 3, 0),
		WarningDays = numberField(moderation, "Moderation.", "WarningDays", 365, 0),
		AppealText = readAppealText(moderation),
		BanAltAccounts = field(moderation, "Moderation.", "BanAltAccounts", true),
		HideInvisibleStaff = field(moderation, "Moderation.", "HideInvisibleStaff", true),
	},
	--- What single checks do is up to AntiCheat/Calibration, which also knows what was changed in game.
	AntiCheat = {
		Enabled = field(antiCheat, "AntiCheat.", "Enabled", true),
		--- Only those that Config changes, by the name of the check.
		Checks = readChecks(antiCheat),
		NoticeAt = noticeAt,
		KickAt = kickAt,
		KickForMovement = field(antiCheat, "AntiCheat.", "KickForMovement", false),
		Ban = field(antiCheat, "AntiCheat.", "Ban", false),
		Exempt = readExempt(antiCheat, roles),
	},
	--- Whether people can run code. Server/Code also needs the Lumen folder, so ask Code.IsOn.
	CodeExecution = {
		Enabled = field(code, "CodeExecution.", "Enabled", false),
		Server = field(code, "CodeExecution.", "Server", true),
		Clients = field(code, "CodeExecution.", "Clients", true),
		MaxCodeLength = numberField(code, "CodeExecution.", "MaxCodeLength", 50000, 100),
		Maximum = readCodeMaximum(field(code, "CodeExecution.", "Maximum", {} :: any)),
	},
	Dex = {
		Sounds = field(dex, "Dex.", "Sounds", true),
		SoundVolume = numberField(dex, "Dex.", "SoundVolume", 1, 0),
		CustomSounds = readDexSounds(dex),
		IgnoredRemotes = readIgnoredRemotes(dex),
	},
	Limits = {
		CommandBurst = numberField(limits, "Limits.", "CommandBurst", 12, 1),
		CommandRate = numberField(limits, "Limits.", "CommandRate", 3, 0.1),
		MaxChain = numberField(limits, "Limits.", "MaxChain", 8, 1),
		MaxInputLength = numberField(limits, "Limits.", "MaxInputLength", 600, 50),
		LogLength = numberField(limits, "Limits.", "LogLength", 500, 10),
	},
}

return Settings
