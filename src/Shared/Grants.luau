--!strict
--[[
	What roles may do. The server decides with it, and the Settings page shows with it what a change would do.

	A role's own rules win over inherited ones, and taking a permission away wins over granting it.
]]

export type Role = { Id: string, Inherits: string?, Permissions: { string } }

type Rules = {
	Allow: { [string]: boolean },
	Deny: { [string]: boolean },
	Parent: Rules?,
}

--- A role that says it inherits another one, though it can't.
export type Problem = {
	Role: string,
	Parent: string,
	--- There is no such role. Otherwise it leads back to where it began.
	IsMissing: boolean,
}

--- By role ID.
export type Grants = { [string]: Rules }

local Grants = {}

--- Permissions that a category such as "developer.*" doesn't give. A role has them when it names them or
--- has "*", so that nobody gets to run code because they were given something else.
Grants.EXPLICIT = {
	["developer.run"] = true,
	["developer.runclient"] = true,
	["developer.code"] = true,
	["developer.remotes"] = true,
} :: { [string]: boolean }

--- Permissions that come with others, unless they are taken away. Whoever may run code has to be able to
--- see and stop it.
local COMES_WITH: { [string]: { string } } =
	{ ["developer.code"] = { "developer.run", "developer.runclient" } }

--- Turns the permissions of roles into something that can be asked. Also returns what is wrong with what they
--- inherit, which is left out.
function Grants.Compile(roles: { Role }): (Grants, { Problem })
	local byId: { [string]: Role } = {}
	for _, role in roles do
		byId[role.Id] = role
	end
	local compiled: Grants = {}
	local problems: { Problem } = {}

	local function compile(role: Role, visiting: { [string]: boolean }): Rules
		if compiled[role.Id] then
			return compiled[role.Id]
		end
		visiting[role.Id] = true
		local rules: Rules = { Allow = {}, Deny = {} }
		for _, pattern in role.Permissions do
			if string.sub(pattern, 1, 1) == "-" then
				rules.Deny[string.sub(pattern, 2)] = true
			else
				rules.Allow[pattern] = true
			end
		end
		local parentId = role.Inherits
		if parentId then
			local parent = byId[parentId]
			if not parent then
				table.insert(problems, { Role = role.Id, Parent = parentId, IsMissing = true })
			elseif visiting[parentId] then
				table.insert(problems, { Role = role.Id, Parent = parentId, IsMissing = false })
			else
				rules.Parent = compile(parent, visiting)
			end
		end
		visiting[role.Id] = nil
		compiled[role.Id] = rules
		return rules
	end
	for _, role in roles do
		compile(role, {})
	end
	return compiled, problems
end

--- Whether a set covers a permission exactly, through its category or through "*".
local function covers(set: { [string]: boolean }, permission: string, isExact: boolean?): boolean
	if set[permission] or set["*"] then
		return true
	elseif isExact then
		return false
	end
	local position = 0
	while true do
		local dot = string.find(permission, ".", position + 1, true)
		if not dot then
			return false
		end
		if set[string.sub(permission, 1, dot) .. "*"] then
			return true
		end
		position = dot
	end
end

--- Whether a role can do everything there is: it has "*" and nothing is taken away from it.
function Grants.HasAll(grants: Grants, roleId: string): boolean
	local current: Rules? = grants[roleId]
	while current do
		if next(current.Deny) ~= nil then
			return false
		elseif current.Allow["*"] then
			return true
		end
		current = current.Parent
	end
	return false
end

--- Whether a role grants a permission.
function Grants.Has(grants: Grants, roleId: string, permission: string): boolean
	local current: Rules? = grants[roleId]
	while current do
		if covers(current.Deny, permission) then
			return false
		end
		if covers(current.Allow, permission, Grants.EXPLICIT[permission]) then
			return true
		end
		current = current.Parent
	end
	for _, other in COMES_WITH[permission] or {} do
		if Grants.Has(grants, roleId, other) then
			return true
		end
	end
	return false
end

return Grants
