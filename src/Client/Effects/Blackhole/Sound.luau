--!strict
--[[
	What is heard of a black hole. Space itself is silent, but the air and the ground around it are not: a deep hum that is
	more felt than heard, a hollow wind that is drawn in, and when it falls in a sound that swells backwards into nothing,
	with the blow of the flash after it, later from farther away.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

--- Seconds between changes of what goes on, and in which it is stopped.
local EVERY, STOP = 0.15, 0.7
--- How dull and how quiet it is under a roof.
local DULL, INSIDE = 0.4, 0.8
--- Studs from the middle in which the hum and the wind are loudest, and where nothing is left of them.
local HUM, HUM_REACH, WIND, WIND_REACH = 60, 520, 40, 240
--- Seconds before the end of falling in that the backward sound begins: it swells as long as that.
local SWELLS = 1.9
--- Something that is over for longer is not played any more.
local LATE = 0.4

return function(live: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	live:Add(Sounds.Preload({ "HoleOpens", "HoleHum", "HoleWind", "HoleFalls", "HoleFlash", "HoleEats" }))
	local loops: { [string]: Sounds.Loop } = {}
	live:Add(function()
		for _, loop in loops do
			loop.Stop(STOP)
		end
	end)
	local falls, flash = Timeline.times(stage.Seconds)
	local hush = flash - Timeline.HUSH
	local looked = -math.huge
	local played: { [string]: true } = {}

	local function set(name: string, volume: number, speed: number)
		local loop = loops[name]
		if not loop then
			if volume <= 0.005 then
				return
			end
			loop = Sounds.Loop(name, { Volume = 0, Fade = 0.4 })
			loops[name] = loop
		end
		loop.Set({
			Volume = volume * if stage.IsInside then INSIDE else 1,
			Speed = speed,
			Muffle = if stage.IsInside then DULL else 0,
		}, EVERY)
	end
	local function once(name: string, at: number, options: Sounds.Options)
		if played[name] or stage.T < at then
			return
		end
		played[name] = true
		if stage.T - at < LATE then
			options.Muffle = if stage.IsInside then DULL else 0
			live:Add(Sounds.Play(name, options))
		end
	end

	return function(camera)
		if stage.Left < 1 then
			return
		end
		local t = stage.T
		once("HoleOpens", Timeline.WAKES, { Place = stage.Middle })
		once("HoleFalls", hush - SWELLS, { Place = stage.Middle })
		once("HoleFlash", flash, { Place = stage.Middle, Travels = true })
		if t - looked < EVERY then
			return
		end
		looked = t
		local away = (camera.CFrame.Position - stage.Middle).Magnitude
		local fallen = math.clamp((t - falls) / Timeline.COLLAPSE, 0, 1)
		local size = math.min(stage.Radius / (Timeline.RADIUS * stage.Scale), 1)
		-- Nothing at all is heard in the moment before the flash.
		local is = if t < hush - 0.1 then 1 else 0
		set(
			"HoleHum",
			is * size * Shake.Falloff(away, HUM, HUM_REACH),
			0.62 + 0.03 * math.sin(0.5 * t) + 0.5 * fallen
		)
		set(
			"HoleWind",
			is * stage.Pull * Shake.Falloff(away, WIND, WIND_REACH),
			0.75 + 0.1 * math.sin(0.8 * t) + 0.4 * fallen
		)
	end
end
