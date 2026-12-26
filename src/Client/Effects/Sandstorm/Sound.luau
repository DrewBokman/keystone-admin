--!strict
--[[
	What is heard of a sandstorm: a rumble far away that comes closer, then the howl of the wind and the sand that hits
	everything. Dull and quiet in a room.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)

--- Seconds between two changes, in which it is stopped, and how dull and quiet a room is.
local EVERY, STOP, DULL, INSIDE = 0.25, 1.5, 0.75, 0.45
--- Studs from the front at which it is first heard.
local HEARD = 1200

return function(
	scope: Scope.Scope
): (distance: number, density: number, gust: number, left: number, isInside: boolean) -> ()
	scope:Add(Sounds.Preload({ "TornadoRumble", "TornadoHowl", "TornadoGrit" }))
	local loops: { [string]: Sounds.Loop } = {}
	scope:Add(function()
		for _, loop in loops do
			loop.Stop(STOP)
		end
	end)
	local looked = -math.huge
	return function(distance, density, gust, left, isInside)
		if os.clock() - looked < EVERY then
			return
		end
		looked = os.clock()
		local room = if isInside then INSIDE else 1
		local near = math.clamp(1 - distance / HEARD, 0, 1) ^ 2 * left
		local function set(name: string, volume: number, speed: number)
			local loop = loops[name]
			if not loop then
				if volume < 0.01 then
					return
				end
				loop = Sounds.Loop(name, { Volume = 0, Fade = 0.5 })
				loops[name] = loop
			end
			loop.Set(
				{ Volume = volume * room, Speed = speed, Muffle = if isInside then DULL else 0 },
				2 * EVERY
			)
		end
		-- The rumble is that of the front, so it goes on over us.
		set("TornadoRumble", 0.8 * near * (1 - 0.75 * density), 0.85)
		set("TornadoHowl", math.max(0.3 * near, density * (0.45 + 0.55 * gust)), 0.9 + 0.15 * gust)
		set("TornadoGrit", 0.6 * density * gust * if isInside then 0.6 else 1, 1.05)
	end
end
