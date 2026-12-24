--!strict
--[[
	Read-only data for the panel, such as the ban list or logs.

	Queries never change anything: every action in the interface is a command, so there is a
	single path where permissions are enforced.
]]

local Permissions = require(script.Parent.Permissions)

export type Query = {
	--- Permission needed to read it.
	Permission: string,
	--- Gets the player and an untrusted table of parameters. Returns plain data. May yield.
	Read: (player: Player, params: { [any]: any }) -> any,
}

local Queries = {}

local queries: { [string]: Query } = {}

function Queries.Define(name: string, query: Query)
	assert(not queries[name], `Query "{name}" already exists`)
	queries[name] = query
end

--- Runs a query for a player. Returns false and a reason if they may not or it failed.
function Queries.Run(player: Player, name: string, params: { [any]: any }): (boolean, any)
	local query = queries[name]
	if not query or not Permissions.Has(player, query.Permission) then
		return false, "You don't have access to this."
	end
	local ok, result = pcall(query.Read, player, params)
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
		if Permissions.RoleHas(role, query.Permission) then
			available[name] = true
		end
	end
	return available
end

return Queries
