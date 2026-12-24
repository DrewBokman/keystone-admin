--!strict
--[[
	Works out what counts for each setting. There are three levels: Config.luau, what was saved for all places, and what
	was saved for this place. The last one that has a usable value wins, setting by setting.

	What is saved was checked when it was saved, but Config.luau and Keystone can have changed since, and other scripts
	can write to the data store. So it is checked again here. A value that can't be used costs as little as possible: the
	next lower level counts instead, and the page says why. Nothing in here yields, raises or changes what it is given.
]]

local Keystone = script.Parent.Parent.Parent
local Document = require(script.Parent.Document)
local File = require(script.Parent.File)
local Grants = require(Keystone.Shared.Grants)
local OptionRules = require(Keystone.Shared.OptionRules)
local Schema = require(script.Parent.Schema)
local SettingChecks = require(Keystone.Shared.SettingChecks)
local SettingsTypes = require(Keystone.Shared.SettingsTypes)

type Box = SettingsTypes.Box
type Cell = SettingsTypes.Cell
type Value = SettingsTypes.Value

export type RoleState = {
	From: "config" | "all" | "place",
	Gone: ("all" | "place")?,
	--- Whether it exists in this place.
	Exists: boolean,
}

export type Layered = {
	--- Every option, every field of every role there is or was, and what is set about commands.
	Values: { [string]: Value },
	Roles: { [string]: RoleState },
	DefaultRole: string,
	--- Saved, but about nothing that is known here.
	Unused: { { Path: string, In: SettingsTypes.Where, Text: string } },
	--- What doesn't fit together in Config.luau.
	Problems: { { Path: string, Text: string } },
}

export type Options = {
	--- Texts that the text filter doesn't let through any more.
	Blocked: { [string]: boolean }?,
	--- Why nothing that was saved counts. For a safe start.
	Ignored: string?,
}

local Layers = {}

local DEFAULT_ROLE_LOCK = "Everyone who plays has this role, so this can only be changed in Config.luau."
local BLOCKED = "The text filter of Roblox doesn't allow it any more."
local NOT_HIGHEST = "The highest role has to be able to do everything, and with this it wouldn't be."
--- More than there can be settings that depend on each other.
local MAX_ROUNDS = 100

--- The value that counts, or nil when the setting has none.
local function getCurrent(value: Value): any
	if value.Place and not value.Place.Unused then
		return value.Place.V
	elseif value.All and not value.All.Unused then
		return value.All.V
	end
	return value.Config.V
end
Layers.GetCurrent = getCurrent

--- The value of a setting that counts, in the form of Config.luau.
function Layers.Get(layered: Layered, path: string): any
	local value = layered.Values[path]
	return if value then getCurrent(value) else nil
end

--- The cell that counts, or nil when it is Config.luau.
local function getCell(value: Value): Cell?
	if value.Place and not value.Place.Unused then
		return value.Place
	elseif value.All and not value.All.Unused then
		return value.All
	end
	return nil
end

--- Why a setting of a role can't be changed in the game, or nil.
function Layers.GetLock(option: Schema.Option, role: string?, defaultRole: string): string?
	if role and role == defaultRole then
		local field = option.Path
		if field == "Level" or string.sub(field, 1, 8) == "Members." then
			return DEFAULT_ROLE_LOCK
		end
	end
	return option.Lock
end

--- Checks a value that was saved, or is about to be. Returns what can be used of it, what is wrong, and why none of it
--- counts.
function Layers.ReadSaved(
	option: Schema.Option,
	role: string?,
	defaultRole: string,
	value: any
): (any, { string }, string?)
	local lock = Layers.GetLock(option, role, defaultRole)
	if lock then
		return nil, {}, lock
	elseif option.OnlyOff and type(value) ~= "boolean" then
		-- It can only have been saved to turn something off, so that stays off.
		return false, { "is neither on nor off, so it counts as off" }, nil
	elseif option.OnlyOff and value then
		return nil, {}, option.OnlyOff
	elseif value == nil then
		return nil, {}, if option.None then nil else "It has no value."
	end
	local usable, problems = OptionRules.Read(option.Rule, value)
	if usable == nil then
		return nil, problems, OptionRules.Sentence(problems[1] or "can't be used")
	elseif role and option.Path == "Level" and usable < 1 then
		return nil, problems, "Must be at least 1. Only the role that everyone has is at 0."
	end
	return usable, problems, nil
end

--- Whether the highest role can do everything. Only looks at the levels and at what that role inherits.
local function isHighestWhole(layered: Layered): boolean
	local highest: string? = nil
	local most = -math.huge
	for id, state in layered.Roles do
		local level = if state.Exists then Layers.Get(layered, `Roles.{id}.Level`) else nil
		-- In the order that Reader has.
		if level and (level > most or (level == most and id < highest :: string)) then
			highest, most = id, level
		end
	end
	local chain: { Grants.Role } = {}
	local known: { [string]: boolean } = {}
	local id = highest
	while id and not known[id] and layered.Roles[id] and layered.Roles[id].Exists do
		known[id] = true
		local parent: string? = Layers.Get(layered, `Roles.{id}.Inherits`)
		table.insert(
			chain,
			{ Id = id, Inherits = parent, Permissions = Layers.Get(layered, `Roles.{id}.Permissions`) }
		)
		id = parent
	end
	return highest ~= nil and Grants.HasAll((Grants.Compile(chain)), highest)
end

--- The creator has the highest role, which can do everything. What is saved can't change that, whatever Config.luau
--- says by now: what is in the way doesn't count, the newest first and no more than has to. If the highest role of
--- Config.luau can't do everything, that is how somebody wants it. dropped gets entries about whether roles exist, and
--- readRole works out again whether one does.
local function keepHighest(
	file: File.File,
	layered: Layered,
	all: Document.Level,
	own: Document.Level,
	place: string,
	dropped: { [Document.Entry]: boolean },
	readRole: (id: string) -> ()
)
	if isHighestWhole(layered) then
		return
	end
	type Suspect = {
		Path: string,
		In: SettingsTypes.Where,
		R: number,
		Role: string,
		Cell: Cell?,
		Entry: Document.Entry?,
	}
	local suspects: { Suspect } = {}
	for id in layered.Roles do
		for _, field in { "Level", "Permissions", "Inherits" } do
			local path = `Roles.{id}.{field}`
			local value = layered.Values[path]
			for where, cell in { all = value.All, [place] = value.Place } :: { [string]: Cell } do
				if not cell.Unused then
					table.insert(suspects, { Path = path, In = where, R = cell.R, Role = id, Cell = cell })
				end
			end
		end
	end
	for where, level in { all = all, [place] = own } :: { [string]: Document.Level } do
		for path, entry in level do
			local id = Schema.FindExists(path)
			if id and layered.Roles[id] and type(entry.V) == "boolean" and id ~= file.DefaultRole then
				table.insert(suspects, { Path = path, In = where, R = entry.R, Role = id, Entry = entry })
			end
		end
	end
	table.sort(suspects, function(a: Suspect, b: Suspect)
		if a.R ~= b.R then
			return a.R > b.R
		end
		return if a.Path == b.Path then a.In < b.In else a.Path < b.Path
	end)
	local function use(suspect: Suspect, counts: boolean)
		if suspect.Cell then
			suspect.Cell.Unused = if counts then nil else NOT_HIGHEST
		elseif suspect.Entry then
			dropped[suspect.Entry] = if counts then nil else true
		end
		readRole(suspect.Role)
	end

	local taken = 0
	for index, suspect in suspects do
		use(suspect, false)
		taken = index
		if isHighestWhole(layered) then
			break
		end
	end
	if not isHighestWhole(layered) then
		for _, suspect in suspects do
			use(suspect, true)
		end
		return
	end
	for index = taken, 1, -1 do
		use(suspects[index], true)
		if not isHighestWhole(layered) then
			use(suspects[index], false)
		end
	end
	for index = 1, taken do
		local suspect = suspects[index]
		if suspect.Entry and dropped[suspect.Entry] then
			table.insert(layered.Unused, { Path = suspect.Path, In = suspect.In, Text = NOT_HIGHEST })
		end
	end
end

function Layers.Build(
	file: File.File,
	document: Document.Document?,
	place: string,
	options: Options?
): Layered
	local extra: Options = options or {}
	local blocked: { [string]: boolean } = extra.Blocked or {}
	local all: Document.Level = if document then document.All else {}
	local own: Document.Level = if document then document.Places[place] or {} else {}
	local layered: Layered = {
		Values = {},
		Roles = {},
		DefaultRole = file.DefaultRole,
		Unused = {},
		Problems = {},
	}

	--- Puts a saved value next to the others, unless there is none.
	local function toCell(entry: Document.Entry?, option: Schema.Option, role: string?): Cell?
		if not entry then
			return nil
		end
		local usable, _, unused = Layers.ReadSaved(option, role, file.DefaultRole, entry.V)
		if option.IsPublic and not unused then
			if type(usable) == "table" then
				local allowed: { any } = {}
				for _, text in usable do
					if not blocked[text] then
						table.insert(allowed, text)
					end
				end
				usable = allowed
			elseif blocked[usable] then
				unused = BLOCKED
			end
		end
		return {
			V = if unused then entry.V else usable,
			R = entry.R,
			At = entry.At,
			By = entry.By,
			Unused = extra.Ignored or unused,
		}
	end

	local function addValue(path: string, option: Schema.Option, role: string?, default: any)
		local box = file.Values[path]
		layered.Values[path] = {
			Config = { V = if box then box.V else default },
			IsSet = box ~= nil,
			All = toCell(all[path], option, role),
			Place = toCell(own[path], option, role),
		}
	end

	for _, option in Schema.Options do
		addValue(option.Path, option, nil, option.Default)
	end

	--- What is saved about whether roles exist, but doesn't count.
	local dropped: { [Document.Entry]: boolean } = {}
	--- Whether a level says that a role exists there, or nil when it says nothing.
	local function saysExists(level: Document.Level, id: string): boolean?
		local entry = level[`Roles.{id}.Exists`]
		return if entry
				and type(entry.V) == "boolean"
				and id ~= file.DefaultRole
				and not extra.Ignored
				and not dropped[entry]
			then entry.V
			else nil
	end
	local ids: { [string]: boolean } = table.clone(file.Roles)
	for _, level in { all, own } do
		for path in level do
			local id = Schema.FindExists(path)
			if id and saysExists(level, id) then
				ids[id] = true
			end
		end
	end
	--- Works out whether a role is there, and where that comes from.
	local function readRole(id: string)
		local inFile, inAll, inPlace = file.Roles[id] == true, saysExists(all, id), saysExists(own, id)
		local existsForAll = if inAll == nil then inFile else inAll
		local state: RoleState = {
			From = if inFile then "config" elseif inAll then "all" else "place",
			Exists = if inPlace == nil then existsForAll else inPlace,
		}
		if not state.Exists then
			state.Gone = if inPlace == false then "place" else "all"
		end
		if Layers.Get(layered, `Roles.{id}.Level`) == nil then
			state.Exists = false
		end
		layered.Roles[id] = state
	end
	for id in ids do
		for name, option in Schema.RoleFields do
			addValue(`Roles.{id}.{name}`, option, id, if name == "Name" then id else option.Default)
		end
		readRole(id)
	end
	keepHighest(file, layered, all, own, place, dropped, readRole)

	for _, level in { file.Values, all, own } :: { { [string]: any } } do
		for path in level do
			local found = if string.sub(path, 1, 9) == "Commands." then Schema.Find(path) else nil
			if found and not layered.Values[path] then
				addValue(path, found.Option, nil, found.Option.Default)
			end
		end
	end

	-- What fits on its own may not fit together. The newest that was saved gives way, and Config.luau last.
	local function get(path: string): any
		return Layers.Get(layered, path)
	end
	for _ = 1, MAX_ROUNDS do
		local problem = SettingChecks.Find(get)[1]
		if not problem then
			break
		end
		local newest: Cell? = nil
		local newestPath = ""
		for _, path in problem.Paths do
			local cell = getCell(layered.Values[path])
			if cell and (not newest or cell.R > newest.R) then
				newest, newestPath = cell, path
			end
		end
		if newest then
			local other = Schema.Find(problem.Path) :: Schema.Found
			newest.Unused = if newestPath == problem.Path
				then OptionRules.Sentence(problem.Text)
				else `It doesn't go together with "{other.Option.Label}".`
			continue
		end
		local value = layered.Values[problem.Path]
		local wrong, hasFound = value.Config.V, false
		for _, spare in (Schema.Find(problem.Path) :: Schema.Found).Option.Spares or {} do
			value.Config = { V = spare }
			local isFree = true
			for _, other in SettingChecks.Find(get) do
				isFree = isFree and other.Path ~= problem.Path
			end
			if isFree then
				hasFound = true
				table.insert(
					layered.Problems,
					{ Path = problem.Path, Text = `{problem.Text}. Using {spare}.` }
				)
				break
			end
		end
		if not hasFound then
			value.Config = { V = wrong }
			table.insert(layered.Problems, { Path = problem.Path, Text = `{problem.Text}.` })
			break
		end
	end

	-- What is about something that isn't here.
	for where, level in { all = all, [place] = own } do
		for path in level do
			if layered.Values[path] then
				continue
			end
			local role = Schema.FindExists(path)
			if role and (layered.Roles[role] or level[path].V == false) and role ~= file.DefaultRole then
				-- Deleting a role that Config.luau doesn't have any more is no problem either.
				continue
			end
			local found = Schema.Find(path)
			table.insert(layered.Unused, {
				Path = path,
				In = where,
				Text = if role
					then DEFAULT_ROLE_LOCK
					elseif found and found.Role then `There is no role with the Id "{found.Role}".`
					else "This version of Keystone doesn't have this setting.",
			})
		end
	end
	return layered
end

return Layers
