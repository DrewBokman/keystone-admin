--!strict
--- Values of settings and where they come from, in words.

local Client = script.Parent.Parent.Parent.Parent
local Duration = require(Client.Parent.Shared.Duration)
local GameSettings = require(Client.Stores.GameSettings)
local OptionRules = require(Client.Parent.Shared.OptionRules)
local Values = require(Client.Stores.GameSettings.Values)

local Say = {}

--- Entries of a list that are named before the rest is counted.
local MAX_NAMED = 3

--- Kinds of rules whose entries have names that the server knows, and what those are kept as.
local NAMED: { [string]: string } = { user = "Users", group = "Groups", pass = "Passes" }

local function one(view: Values.View, rule: OptionRules.Rule, value: any): string
	if rule.Kind == "user" or rule.Kind == "pass" then
		GameSettings.Want(NAMED[rule.Kind], { value })
		return GameSettings.NameOf(NAMED[rule.Kind], value) or tostring(value)
	elseif rule.Kind == "group" and type(value) == "table" then
		GameSettings.Want("Groups", { value.Id })
		local name = GameSettings.NameOf("Groups", value.Id) or `Group {value.Id}`
		return `{name}, {Say.Rank(value)}`
	elseif rule.Kind == "role" then
		for _, role in Values.GetRoles(view) do
			if role.Id == value then
				return role.Name
			end
		end
	elseif rule.Kind == "number" and type(value) == "number" then
		if rule.Zero and value == 0 then
			return rule.Zero
		elseif rule.Unit == "s" then
			return Duration.Format(value)
		elseif value == 1 and rule.Unit and string.sub(rule.Unit, -1) == "s" then
			return `1 {string.sub(rule.Unit, 1, -2)}`
		end
	elseif rule.Kind == "text" and value == "" then
		return "Nothing"
	end
	return OptionRules.Show(rule, value)
end

--- Which people of a group an entry is about, e.g. "Admin (200) and above".
function Say.Rank(entry: { Id: number, Rank: number?, MinRank: number? }): string
	local known = GameSettings.Names:get().Groups[tostring(entry.Id)]
	local function name(wanted: number): string
		for _, rank in if type(known) == "table" then known.Ranks or {} else {} do
			if rank.Rank == wanted then
				return `{rank.Name} ({wanted})`
			end
		end
		return `rank {wanted}`
	end
	local least = if entry.MinRank then `{name(entry.MinRank)} and above` else nil
	-- Only Config.luau can have both in one entry.
	return if entry.Rank and least
		then `{name(entry.Rank)}, or {least}`
		else least or `only {name(entry.Rank or 0)}`
end

--- A value of a setting. Asks for names that it needs, so whatever shows it has to follow GameSettings.Names.
function Say.Value(view: Values.View, path: string, value: any): string
	local option = Values.FindOption(view, path)
	if not option then
		return if value == false then "Deleted" else "There"
	elseif value == nil then
		return option.None or "Nothing"
	end
	local _, _, field = Values.Split(path)
	if field == "Disabled" then
		return if value then "Off" else "On"
	end
	local rule = option.Rule
	if type(value) == "string" and (rule.Kind == "appeal" or rule.Kind == "text") and value == "" then
		return "Nothing"
	elseif rule.Kind == "list" and type(value) == "table" then
		local of = rule.Of :: OptionRules.Rule
		if of.Kind == "permission" then
			return if #value == 1 then "1 rule" else `{#value} rules`
		elseif #value == 0 then
			return if of.Kind == "text" then "None" else "Nobody"
		end
		local parts: { string } = {}
		for index = 1, math.min(#value, MAX_NAMED) do
			local shown = one(view, of, value[index])
			-- Sentences have stops and commas of their own.
			parts[index] = if of.Kind == "text" then `"{shown}"` else shown
		end
		local text = table.concat(parts, ", ")
		return if #value > MAX_NAMED then `{text} and {#value - MAX_NAMED} more` else text
	end
	return one(view, rule, value)
end

--- Where a value comes from, as in "Goes back to ...".
function Say.Level(level: Values.Level): string
	return if level == "place"
		then "This place"
		elseif level == "all" then "All places"
		elseif level == "config" then "Config.luau"
		elseif level == "instead" then "A command"
		else "Keystone's default"
end

--- A setting with what it belongs to, for lists of changes: "Moderator: Level".
function Say.Path(view: Values.View, path: string): string
	local option = Values.FindOption(view, path)
	local family, id, field = Values.Split(path)
	if family == "Roles" then
		local name = id :: string
		for _, role in Values.GetRoles(view) do
			if role.Id == id then
				name = role.Name
			end
		end
		return if field == "Exists" then `{name} (role)` elseif option then `{name}: {option.Label}` else path
	elseif family == "Commands" and option then
		return if field == "Disabled" then `{id}: Can be used` else `{id}: {option.Label}`
	elseif
		option
		and option.Group == "code"
		and option.Section == nil
		and path ~= "CodeExecution.Enabled"
	then
		return `Running code: {option.Label}`
	elseif option and string.match(path, "^AntiCheat%.Exempt%.") then
		return `Never checked: {option.Label}`
	end
	return if option then option.Label else path
end

--- Who did something, by user ID. 0 stands for someone who isn't known any more.
function Say.Who(userId: number): string
	if userId == 0 then
		return "Someone"
	end
	GameSettings.Want("Users", { userId })
	return GameSettings.NameOf("Users", userId) or `User {userId}`
end

--- The name of this place, or nil when nobody knows it.
function Say.ThisPlace(view: Values.View): string?
	local name = view.Snapshot.Place.Name
	return if name ~= "This place" then name else nil
end

--- One of the places that settings can be saved for.
function Say.Where(view: Values.View, where: string): string
	if where == "all" then
		return "All places"
	elseif where == view.Snapshot.Place.Id then
		return "This place"
	end
	local id = tonumber(where)
	if id then
		GameSettings.Want("Places", { id })
	end
	return GameSettings.NameOf("Places", where) or `Place {where}`
end

return Say
