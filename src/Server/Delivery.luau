--!strict
--[[
	Sends each player only the parts of Keystone that they need.

	Not built yet: everyone gets the same folder in ReplicatedStorage, with the remotes in it, and these do nothing.
]]

local Types = require(script.Parent.AntiCheat.Types)

export type Bundle = "base" | "face" | "staff" | "listing"

local Delivery = {}

--- Sends what a player is still missing of a bundle.
function Delivery.Give(_player: Player, _bundle: Bundle) end

--- Takes the staff's bundle away again.
function Delivery.Take(_player: Player, _bundle: "staff") end

--- Sends a new copy of one script in a new container. Returns its channel, or nil when nothing was sent.
function Delivery.Replace(_player: Player, _slot: Types.Slot): RemoteEvent?
	return nil
end

--- The containers that a player has of their own.
function Delivery.GetContainers(_player: Player): { Instance }
	return {}
end

--- Whether an instance is part of what was sent to somebody.
function Delivery.IsOwn(_instance: Instance): boolean
	return false
end

return Delivery
