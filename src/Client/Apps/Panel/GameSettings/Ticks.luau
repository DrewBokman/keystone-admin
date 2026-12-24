--!strict
--[[
	Turns "this role can use these" into the list of permissions that a role has.

		local list = Ticks.Set(roles, "helper", everything, { "moderation.kick" }, true)

	Shared/Grants alone decides what a role can do. This only changes the list until that gives the wanted answer for
	every permission, and leaves the answers for all others as they were.
]]

local Client = script.Parent.Parent.Parent.Parent
local Grants = require(Client.Parent.Shared.Grants)

export type Roles = { Grants.Role }

local Ticks = {}

--- Roles with another list for one of them.
local function withList(roles: Roles, id: string, list: { string }): Roles
	local copy: Roles = {}
	for index, role in roles do
		copy[index] = if role.Id == id
			then { Id = id, Inherits = role.Inherits, Permissions = list }
			else role
	end
	return copy
end

--- What a role can do of some permissions.
local function getAnswers(roles: Roles, id: string, everything: { string }): { [string]: boolean }
	local grants = Grants.Compile(roles)
	local answers: { [string]: boolean } = {}
	for _, permission in everything do
		answers[permission] = Grants.Has(grants, id, permission)
	end
	return answers
end

--- Names each permission whose answer isn't the wanted one yet. An entry of its own always decides, but it can also
--- bring another permission along, which is why this may need a second time.
local function complete(
	roles: Roles,
	id: string,
	everything: { string },
	wanted: { [string]: boolean },
	list: { string }
)
	for _ = 1, 3 do
		local answers = getAnswers(withList(roles, id, list), id, everything)
		local isDone = true
		for _, permission in everything do
			if answers[permission] ~= wanted[permission] then
				isDone = false
				local opposite = if wanted[permission] then `-{permission}` else permission
				local index = table.find(list, opposite)
				if index then
					table.remove(list, index)
				else
					table.insert(list, if wanted[permission] then permission else `-{permission}`)
				end
			end
		end
		if isDone then
			return true
		end
	end
	return false
end

--- "moderation.*" when it stands for exactly these permissions among all there are, or nil.
local function getPattern(everything: { string }, chosen: { [string]: boolean }): string?
	local prefix: string? = nil
	for permission in chosen do
		local own = string.match(permission, "^(.*%.)[^%.]+$")
		if not own or (prefix and prefix ~= own) then
			return nil
		end
		prefix = own
	end
	if not prefix then
		return nil
	end
	for _, permission in everything do
		if
			string.sub(permission, 1, #prefix) == prefix
			and not chosen[permission]
			and not Grants.EXPLICIT[permission]
		then
			return nil
		end
	end
	return `{prefix}*`
end

--- Entries that do nothing any more are taken out, the newest first.
local function shorten(
	roles: Roles,
	id: string,
	everything: { string },
	list: { string },
	known: { [string]: boolean }
)
	local wanted = getAnswers(withList(roles, id, list), id, everything)
	for index = #list, 1, -1 do
		local entry = list[index]
		-- What isn't about anything here was written for a command that may come later.
		if not known[string.gsub(entry, "^%-", "")] then
			continue
		end
		local shorter = table.clone(list)
		table.remove(shorter, index)
		local answers = getAnswers(withList(roles, id, shorter), id, everything)
		local isSame = true
		for _, permission in everything do
			isSame = isSame and answers[permission] == wanted[permission]
		end
		if isSame then
			table.remove(list, index)
		end
	end
end

--- The new list of a role once it can or can't use some permissions. everything has all there are, also those of
--- commands that nobody asked about, whose answers stay the same.
function Ticks.Set(
	roles: Roles,
	id: string,
	everything: { string },
	permissions: { string },
	isOn: boolean
): { string }
	local current: { string } = {}
	for _, role in roles do
		if role.Id == id then
			current = role.Permissions
		end
	end
	local wanted = getAnswers(roles, id, everything)
	local chosen: { [string]: boolean } = {}
	for _, permission in permissions do
		chosen[permission] = true
		wanted[permission] = isOn
	end
	local known: { [string]: boolean } = {}
	for _, permission in everything do
		known[permission] = true
	end

	-- A whole category becomes one entry, so that what is added to it later counts as well.
	local list = table.clone(current)
	local pattern = if #permissions > 1 then getPattern(everything, chosen) else nil
	if pattern then
		for index = #list, 1, -1 do
			local entry = string.gsub(list[index], "^%-", "")
			if entry == pattern or (chosen[entry] and not Grants.EXPLICIT[entry]) then
				table.remove(list, index)
			end
		end
		local answers = getAnswers(withList(roles, id, list), id, everything)
		for permission in chosen do
			if answers[permission] ~= isOn then
				table.insert(list, if isOn then pattern else `-{pattern}`)
				break
			end
		end
	end
	if not complete(roles, id, everything, wanted, list) then
		-- Something wider is in the way, so everything is named.
		list = {}
		complete(roles, id, everything, wanted, list)
	end
	shorten(roles, id, everything, list, known)
	return list
end

--- Why a role can or can't do something: from a role that it inherits, or taken away although it inherits it.
function Ticks.Why(
	roles: Roles,
	id: string,
	permission: string
): ("own" | "inherited" | "taken" | "none", string?)
	local grants = Grants.Compile(roles)
	local inherits: string? = nil
	for _, role in roles do
		if role.Id == id then
			inherits = role.Inherits
		end
	end
	local isInherited = inherits ~= nil and Grants.Has(grants, inherits, permission)
	if Grants.Has(grants, id, permission) then
		return if isInherited then "inherited" else "own", if isInherited then inherits else nil
	end
	return if isInherited then "taken" else "none", if isInherited then inherits else nil
end

return Ticks
