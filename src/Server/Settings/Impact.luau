--!strict
--[[
	Says in words what a change of settings does: who can do more or less than before, and what has to be confirmed.

	It compares what roles can really use, through what they inherit and what is changed about commands, and not what
	was typed. So a small change with a large effect can't hide. Nothing in here yields.
]]

local Keystone = script.Parent.Parent.Parent
local Grants = require(Keystone.Shared.Grants)
local Layers = require(script.Parent.Layers)
local OptionRules = require(Keystone.Shared.OptionRules)
local Reader = require(script.Parent.Reader)
local Schema = require(script.Parent.Schema)
local SettingsTypes = require(Keystone.Shared.SettingsTypes)

type Line = SettingsTypes.Line

--- A command, with the permission it needs without any settings.
export type Command = { Name: string, Permission: string, Dangerous: boolean }

--- What is the same before and after.
export type World = {
	--- Every command that isn't off for a reason of its own.
	Commands: { Command },
	--- People who have a role through ;setrole, by the Id of the role.
	Given: { [string]: { number } },
	NameOf: (userId: number) -> string,
}

export type State = {
	Layered: Layers.Layered,
	--- From the highest to the lowest.
	Roles: { Reader.RoleConfig },
	Grants: Grants.Grants,
	--- What is wrong with what roles inherit.
	Problems: { Grants.Problem },
	--- Names of commands and what they need, without those that are off.
	Needs: { [string]: string },
}

local Impact = {}

--- Permissions to run code, and where.
local RUNS_CODE: { [string]: string } =
	{ ["developer.run"] = "on the server", ["developer.runclient"] = "on devices" }
local MAX_NAMES = 12
local MAX_PEOPLE = 5
local MAX_ORDER = 3
local MAX_CROWDS = 3

--- Works out what is needed to compare a state with another one.
function Impact.Read(layered: Layers.Layered, world: World): State
	local roles = Reader.ReadRoles(layered)
	local overrides = Reader.ReadCommands(layered)
	local grants, problems = Grants.Compile(roles :: { any })
	local needs: { [string]: string } = {}
	for _, command in world.Commands do
		local override = overrides[command.Name]
		if not (override and override.Disabled) then
			needs[command.Name] = if override and override.Permission
				then override.Permission
				else command.Permission
		end
	end
	return { Layered = layered, Roles = roles, Grants = grants, Problems = problems, Needs = needs }
end

local function byId(roles: { Reader.RoleConfig }): { [string]: Reader.RoleConfig }
	local found: { [string]: Reader.RoleConfig } = {}
	for _, role in roles do
		found[role.Id] = role
	end
	return found
end

--- Commands that a role can use, or none when there is no such role.
local function getCommands(state: State, id: string): { [string]: boolean }
	local names: { [string]: boolean } = {}
	for name, permission in state.Needs do
		if Grants.Has(state.Grants, id, permission) then
			names[name] = true
		end
	end
	return names
end

local function count(number: number, one: string, many: string): string
	return if number == 1 then `1 {one}` else `{number} {many}`
end

--- Those who have a role without being on its list, as the beginning of a sentence.
local function describeCrowd(role: Reader.RoleConfig): string
	local parts: { string } = {}
	for _, group in role.Groups do
		table.insert(parts, `is in group {group.Id} with {OptionRules.ShowRank(group)}`)
	end
	for _, pass in role.GamePasses do
		table.insert(parts, `owns the game pass {OptionRules.WriteNumber(pass)}`)
	end
	local more = #parts - MAX_CROWDS
	local shown = table.concat(parts, " or ", 1, math.min(#parts, MAX_CROWDS))
	return `Everyone who {shown}{if more > 0 then ` or {more} more like that` else ""}`
end

--- What the highest role can't do, though it should, or nil.
local function findGap(state: State): string?
	local highest = state.Roles[1]
	if not Grants.Has(state.Grants, highest.Id, "*") then
		return "*"
	end
	for permission in Schema.Permissions do
		if not Grants.Has(state.Grants, highest.Id, permission) then
			return permission
		end
	end
	for _, permission in state.Needs do
		if not Grants.Has(state.Grants, highest.Id, permission) then
			return permission
		end
	end
	return nil
end

--- What must not be. Other is a second setting that it can be about.
type Fault = { Path: string?, Other: string?, Text: string }

--- What must not be, by a key that is the same as long as the reason is.
local function findFaults(state: State): { [string]: Fault }
	local faults: { [string]: Fault } = {}
	local roles = state.Roles
	if #roles < 2 then
		faults.none = { Text = "There has to be a role above the one that everyone has." }
		return faults
	end
	if findGap(state) then
		faults.highest = {
			Path = `Roles.{roles[1].Id}.Permissions`,
			Text = `{roles[1].Name} is the highest role, so it has to be able to do everything.`,
		}
	end
	for index = 2, #roles do
		local role, above = roles[index], roles[index - 1]
		if role.Level == above.Level then
			faults[`level {above.Id} {role.Id}`] = {
				Path = `Roles.{role.Id}.Level`,
				Other = `Roles.{above.Id}.Level`,
				Text = `{above.Name} and {role.Name} are both at level {role.Level}. Each role needs its own.`,
			}
		end
	end
	local names = byId(roles)
	for _, problem in state.Problems do
		local name = names[problem.Role].Name
		faults[`inherits {problem.Role} {problem.Parent}`] = {
			Path = `Roles.{problem.Role}.Inherits`,
			Text = if problem.IsMissing
				then `{name} has what "{problem.Parent}" can do, but that role does not exist.`
				elseif problem.Role == problem.Parent then `{name} inherits itself.`
				else `{name} inherits itself, because {names[problem.Parent].Name} has what {name} can do as well.`,
		}
	end
	return faults
end

--- Reasons not to save a change. What was wrong already isn't one, so that it can be put right step by step.
function Impact.Refuse(before: State, after: State): { { Path: string?, Text: string } }
	local old = findFaults(before)
	local reasons: { { Path: string?, Text: string } } = {}
	for key, fault in findFaults(after) do
		if old[key] then
			continue
		end
		-- Leads to the one that was changed.
		local path, other = fault.Path, fault.Other
		local isOther = path ~= nil
			and other ~= nil
			and OptionRules.Same(Layers.Get(before.Layered, path), Layers.Get(after.Layered, path))
			and not OptionRules.Same(Layers.Get(before.Layered, other), Layers.Get(after.Layered, other))
		table.insert(reasons, { Path = if isOther then other else path, Text = fault.Text })
	end
	for _, problem in after.Layered.Problems do
		if not table.find(before.Layered.Problems, problem) then
			local isOld = false
			for _, known in before.Layered.Problems do
				isOld = isOld or (known.Path == problem.Path and known.Text == problem.Text)
			end
			if not isOld then
				table.insert(reasons, { Path = problem.Path, Text = OptionRules.Sentence(problem.Text) })
			end
		end
	end
	table.sort(reasons, function(a: any, b: any)
		return a.Text < b.Text
	end)
	return reasons
end

--- Compares two states for the same place. The lines that have to be confirmed come first.
function Impact.Compare(before: State, after: State, world: World): { Line }
	local lines: { [string]: { Line } } = { danger = {}, gain = {}, lose = {}, note = {} }
	local function say(
		kind: "danger" | "gain" | "lose" | "note",
		text: string,
		role: string?,
		names: { string }?
	)
		local line: Line = { Kind = kind, Role = role, Text = text }
		if names then
			table.sort(names)
			line.Names = table.move(names, 1, math.min(#names, MAX_NAMES), 1, {})
			line.More = if #names > MAX_NAMES then #names - MAX_NAMES else nil
		end
		table.insert(lines[kind], line)
	end
	local dangerous: { [string]: boolean } = {}
	for _, command in world.Commands do
		dangerous[command.Name] = command.Dangerous
	end

	local function namePeople(userIds: { number }): string
		local names: { string } = {}
		for index = 1, math.min(#userIds, MAX_PEOPLE) do
			names[index] = world.NameOf(userIds[index])
		end
		local shown = table.concat(names, ", ")
		return if #userIds > MAX_PEOPLE then `{shown} and {#userIds - MAX_PEOPLE} more` else shown
	end

	local oldRoles, newRoles = byId(before.Roles), byId(after.Roles)
	for _, role in after.Roles do
		local id = role.Id
		local old = oldRoles[id]
		local isDefault = id == after.Layered.DefaultRole
		local has, had = getCommands(after, id), getCommands(before, id)
		local gains: { string }, losses: { string } = {}, {}
		local isDangerous = false
		for name in has do
			if not had[name] then
				table.insert(gains, name)
				isDangerous = isDangerous or dangerous[name]
			end
		end
		for name in had do
			-- What is turned off is off for everyone, which is said once.
			if not has[name] and after.Needs[name] then
				table.insert(losses, name)
			end
		end
		if isDefault and #gains > 0 then
			say("danger", "Everyone who plays can use more commands.", id, gains)
		elseif not old then
			say("gain", `{role.Name} is a new role at level {role.Level}.`, id, gains)
		elseif isDangerous and (#role.Groups > 0 or #role.GamePasses > 0) then
			-- Nobody chose these people one by one.
			say(
				"danger",
				`{role.Name} can use more commands, also ones that ask first. {describeCrowd(role)} has this role.`,
				id,
				gains
			)
		elseif #gains > 0 then
			say(
				"gain",
				if isDangerous
					then `{role.Name} can use more commands, also ones that ask first.`
					else `{role.Name} can use more commands.`,
				id,
				gains
			)
		end
		if #losses > 0 then
			say("lose", `{if isDefault then "Everyone" else role.Name} can use fewer commands.`, id, losses)
		end

		local hasAll = Grants.Has(after.Grants, id, "*")
		if hasAll and not (old and Grants.Has(before.Grants, id, "*")) then
			say("danger", `{role.Name} can do everything, also what is added later.`, id)
		end
		for permission, what in RUNS_CODE do
			if
				Grants.Has(after.Grants, id, permission)
				and not (old and Grants.Has(before.Grants, id, permission))
				and not hasAll
			then
				say("danger", `{role.Name} may run code {what}, wherever that is turned on.`, id)
			end
		end

		-- Who has it.
		local added: { number }, removed: { number } = {}, {}
		for userId in role.Users do
			if not (old and old.Users[userId]) then
				table.insert(added, userId)
			end
		end
		for userId in (if old then old.Users else {}) :: { [number]: boolean } do
			if not role.Users[userId] then
				table.insert(removed, userId)
			end
		end
		table.sort(added)
		table.sort(removed)
		if #added > 0 then
			say(
				if hasAll then "danger" else "gain",
				`{namePeople(added)} {if #added == 1 then "gets" else "get"} {role.Name}`
					.. `{if hasAll then ", which can do everything" else ""}.`,
				id
			)
		end
		if #removed > 0 then
			say(
				"lose",
				`{namePeople(removed)} {if #removed == 1 then "is" else "are"} not on the list of {role.Name} any more.`,
				id
			)
			local given: { number } = {}
			for _, userId in removed do
				if table.find(world.Given[id] or {}, userId) then
					table.insert(given, userId)
				end
			end
			if #given > 0 then
				say(
					"note",
					`{namePeople(given)} still {if #given == 1 then "has" else "have"} {role.Name} through the command `
						.. "setrole. The command removerole takes that away.",
					id
				)
			end
		end
		for _, group in role.Groups do
			local isNew = true
			for _, known in if old then old.Groups else {} do
				isNew = isNew and not OptionRules.Same(known, group)
			end
			if isNew then
				say(
					"danger",
					`Everyone in group {group.Id} with {OptionRules.ShowRank(group)} gets {role.Name}.`,
					id
				)
			end
		end
		for _, pass in role.GamePasses do
			if not (old and table.find(old.GamePasses, pass)) then
				say("danger", `Everyone who owns the game pass {pass} gets {role.Name}.`, id)
			end
		end
		if not old and #(world.Given[id] or {}) > 0 then
			say(
				"danger",
				`{count(#world.Given[id], "person", "people")} had {role.Name} before through the command setrole and `
					.. `{if #world.Given[id] == 1 then "gets" else "get"} it back.`,
				id
			)
		end

		-- What helps against typing errors.
		for _, pattern in role.Permissions do
			if old and table.find(old.Permissions, pattern) then
				continue
			end
			local plain = if string.sub(pattern, 1, 1) == "-" then string.sub(pattern, 2) else pattern
			local category = if string.sub(plain, -2) == ".*" then string.sub(plain, 1, -2) else nil
			local isUsed = plain == "*" or Schema.Permissions[plain] ~= nil
			for _, command in world.Commands do
				for _, permission in { command.Permission, after.Needs[command.Name] or "" } do
					isUsed = isUsed
						or permission == plain
						or (category ~= nil and string.sub(permission, 1, #category) == category)
				end
			end
			if not isUsed then
				say("note", `Nothing in Keystone needs "{plain}", which {role.Name} has now.`, id)
			end
		end
	end

	for _, role in before.Roles do
		if newRoles[role.Id] then
			continue
		end
		local given = #(world.Given[role.Id] or {})
		say(
			"danger",
			`The role {role.Name} is deleted.`
				.. if given > 0
					then ` {count(given, "person has", "people have")} it through the command setrole and `
						.. `{if given == 1 then "loses" else "lose"} it.`
					else "",
			role.Id
		)
	end

	local reversed = 0
	for index, high in after.Roles do
		for other = index + 1, #after.Roles do
			local low = after.Roles[other]
			local oldHigh, oldLow = oldRoles[high.Id], oldRoles[low.Id]
			if oldHigh and oldLow and oldHigh.Level <= oldLow.Level and high.Level > low.Level then
				reversed += 1
				if reversed <= MAX_ORDER then
					say("note", `{high.Name} can act on {low.Name} now.`, high.Id)
				end
			end
		end
	end

	local turnedOff: { string } = {}
	for _, command in world.Commands do
		if before.Needs[command.Name] and not after.Needs[command.Name] then
			table.insert(turnedOff, command.Name)
		end
	end
	if #turnedOff > 0 then
		say(
			"lose",
			if #turnedOff == 1
				then "Nobody can use this command any more."
				else "Nobody can use these commands any more.",
			nil,
			turnedOff
		)
	end

	local function getAfter(path: string): any
		return Layers.Get(after.Layered, path)
	end
	local function warnAbout(risk: Schema.Risk?, old: any, new: any)
		if risk and not OptionRules.Same(old, new) then
			local warning = risk(old, new, { Get = getAfter, DefaultRole = after.Layered.DefaultRole })
			if type(warning) == "string" then
				say("danger", warning)
			elseif warning then
				say("note", warning.Note)
			end
		end
	end
	for _, option in Schema.Options do
		warnAbout(option.Risk, Layers.Get(before.Layered, option.Path), getAfter(option.Path))
	end
	for path, map in Schema.Maps do
		-- All of them in one line, as somebody may change many at once.
		local old: { [string]: any }, new: { [string]: any } = {}, {}
		for _, option in Schema.Options do
			local name = string.match(option.Path, "([^%.]+)$") :: string
			if map.Risk and option.Path == `{path}.{name}` then
				old[name], new[name] = Layers.Get(before.Layered, option.Path), getAfter(option.Path)
			end
		end
		warnAbout(map.Risk, old, new)
	end

	local all: { Line } = {}
	for _, kind in { "danger", "gain", "lose", "note" } do
		table.move(lines[kind], 1, #lines[kind], #all + 1, all)
	end
	return all
end

return Impact
