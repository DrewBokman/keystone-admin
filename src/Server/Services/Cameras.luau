--!strict
--[[
	One thing at a time has the camera of a player: watching somebody, freecam, a replay, a film or a photo.

		Cameras.Register("Freecam", function(player) Effects.Stop(player, "Freecam") end)
		Cameras.Take(player, "Freecam")      -- ends whatever else has it
]]

local Cameras = {}

local stops: { [string]: (player: Player) -> ...any } = {}

--- Says how something that takes the camera ends. It is also called for players who don't have it on.
function Cameras.Register(name: string, stop: (player: Player) -> ...any)
	assert(not stops[name], `"{name}" is registered already`)
	stops[name] = stop
end

--- Ends everything else that has the camera of a player.
function Cameras.Take(player: Player, name: string)
	for other, stop in stops do
		if other ~= name then
			stop(player)
		end
	end
end

return Cameras
