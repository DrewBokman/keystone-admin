--!strict
--[[
	What is heard before anything is seen: the siren of the town, two or three wails from somewhere behind the houses, and the
	water that hisses away over the sand. The rumble and the roar are those of a flood, see Effects/Flood/Sound.
]]

local Client = script.Parent.Parent.Parent
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(Client.Effects.Flood.Stage)

local smooth = FloodTimeline.smooth
--- Seconds at which the siren begins and has died away, and in which it still makes sense to begin it for whoever joins.
local BEGINS, FADES, LATE = 0.3, 4, 8
--- Seconds between changes.
local EVERY = 0.2

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	params: { [string]: any }
): (camera: Camera, dt: number) -> ()
	local surge = stage.Surge
	-- When the wave is about to be here nobody needs it any more, and the roar is louder.
	local ends = -surge.Since(0, 0, 0) - 1.5
	scope:Add(Sounds.Preload({ "TsunamiSiren", "TsunamiDrains" }))
	local loops: { [string]: Sounds.Loop } = {}
	local looked = -math.huge
	scope:Add(function()
		for _, loop in loops do
			loop.Stop(0.6)
		end
	end)
	local function set(name: string, volume: number, muffled: number)
		local loop = loops[name]
		if not loop then
			if volume < 0.01 then
				return
			end
			loop = Sounds.Loop(name, { Volume = 0, Fade = 0.6 })
			loops[name] = loop
		end
		loop.Set({ Volume = math.clamp(volume, 0, 1), Muffle = muffled }, EVERY)
	end
	return function(_, _)
		local t = stage.T
		if t - looked < EVERY then
			return
		end
		looked = t
		if loops.TsunamiSiren or t < LATE then
			set(
				"TsunamiSiren",
				smooth(BEGINS, BEGINS + 1.2, t) * (1 - smooth(ends - FADES, ends, t)) * stage.Left,
				0.35
			)
		end
		if params.Shore then
			local away = math.abs(stage.Eye.X - params.Shore)
			set(
				"TsunamiDrains",
				smooth(0.4, 2, t)
					* (1 - smooth(surge.Warn + 2, surge.Warn + 6, t))
					* (1 - smooth(40, 420, away))
					* stage.Left,
				0
			)
		end
	end
end
