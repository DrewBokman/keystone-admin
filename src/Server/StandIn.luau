--!strict
--[[
	Stands in for somebody who isn't in the server, where a command wants to know who runs it.

	A scheduled event runs with the rights of the person who saved it, whether they are here or not. So it gets a
	stand-in with their ID, name and role instead of a Player. Permissions, Targets, Filter and the log treat it as that
	person. It has no character, no device and no team, and it never is somebody: "me" finds nobody.

	Only commands that say so with Unattended run for one, see Registry. They have to do without everything that is
	missing here.
]]

local Players = game:GetService("Players")

local StandIn = {}

--- What a stand-in may do, by the stand-in. Forgotten with it.
local roles: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any

--- Makes one for a user. The role is one of Permissions.
function StandIn.New(userId: number, name: string, role: any): Player
	local standIn = { UserId = userId, Name = name, DisplayName = name, Parent = Players }
	roles[standIn] = role
	return standIn :: any
end

--- Whether this is a stand-in and not a player.
function StandIn.Is(player: Player): boolean
	return roles[player] ~= nil
end

--- The role of a stand-in, or nil for players.
function StandIn.GetRole(player: Player): any?
	return roles[player]
end

--- Gives a stand-in another role, when the person got one.
function StandIn.SetRole(player: Player, role: any)
	assert(roles[player], "That is a player.")
	roles[player] = role
end

--- Somebody in this server in whose name Roblox can be asked: the person themselves if they are here, or anybody.
--- Nil when nobody is.
function StandIn.GetPresent(player: Player): Player?
	return Players:GetPlayerByUserId(player.UserId) or Players:GetPlayers()[1]
end

return StandIn
