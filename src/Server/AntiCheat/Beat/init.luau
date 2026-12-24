--!strict
--[[
	Asks the scripts on players' devices whether they still run.

	Not built yet: nothing is asked, nobody is held to have stopped answering, and everything works without it.
]]

local Types = require(script.Parent.Types)

local Beat = {}

function Beat.Start() end

--- Uses a channel for one script of a player from now on, instead of the earlier one for that slot.
function Beat.Attach(_player: Player, _slot: Types.Slot, _channel: RemoteEvent) end

--- What is known about a player's device. "off" while there is nothing to ask.
function Beat.GetState(_player: Player): Types.BeatState
	return { Status = "off", Slots = {} :: { [Types.Slot]: string } }
end

--- False once the scripts of a player's session said that they are being tampered with.
function Beat.Trusted(_player: Player): boolean
	return true
end

return Beat
