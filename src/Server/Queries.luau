--!strict
--[[
	Read-only data for the panel, such as the ban list or logs.

	Queries never change anything: every action in the interface is a command, so there is a
	single path where permissions are enforced.
]]

local Permissions = require(script.Parent.Permissions)

export type Query = {
	--- Permission needed to read it. A function when settings can change that. It returns nil when nobody may.
	Permission: string | () -> string?,
	--- For data that only exists while something is on.
	IsOn: (() -> boolean)?,
	--- Gets the player and an untrusted table of parameters. Returns plain data. May yield.
	Read: (player: Player, params: { [any]: any }) -> any,
}

local Queries = {}

local queries: { [string]: Query } = {}

--- The permission that a query needs now, or nil when nobody may read it.
local function getPermission(query: Query): string?
	if query.IsOn and not query.IsOn() then
		return nil
	end
	local permission = query.Permission
	return if type(permission) == "function" then permission() else permission
end

function Queries.Define(name: string, query: Query)
	assert(not queries[name], `Query "{name}" already exists`)
	queries[name] = query
end

--- Whether a player may read a query.
function Queries.MayRead(player: Player, name: string): boolean
	local query = queries[name]
	local permission = if query then getPermission(query) else nil
	return permission ~= nil and Permissions.Has(player, permission)
end

--- Runs a query for a player. Returns false and a reason if they may not or it failed.
function Queries.Run(player: Player, name: string, params: { [any]: any }): (boolean, any)
	if not Queries.MayRead(player, name) then
		return false, "You don't have access to this."
	end
	local ok, result = pcall(queries[name].Read, player, params)
	if not ok then
		warn(`[Keystone] Query "{name}" failed: {result}`)
		return false, "Something went wrong while loading this."
	end
	return true, result
end

--- Names of the queries a role may run.
function Queries.GetAvailable(role: Permissions.Role): { [string]: boolean }
	local available = {}
	for name, query in queries do
		local permission = getPermission(query)
		if permission and Permissions.RoleHas(role, permission) then
			available[name] = true
		end
	end
	return available
end

return Queries
