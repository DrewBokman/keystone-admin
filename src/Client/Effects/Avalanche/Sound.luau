--!strict
--[[
	What is heard of it: the crack of the slab, a rumble that grows into a roar, the air that comes before the snow, and then
	hardly anything, since snow swallows what is heard. That silence is the point when somebody is stuck in it.
]]

local Client = script.Parent.Parent.Parent
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local FrontRun = require(Client.Parent.Shared.FrontRun)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(Client.Effects.Flood.Stage)
local Timeline = require(Client.Parent.Shared.AvalancheTimeline)

local smooth = FloodTimeline.smooth
--- Studs from which on it is only a rumble, and from which on it can't be heard.
local FAR, SILENT = 360, 1200
--- Seconds between changes of the loops, and in which they are stopped.
local EVERY, STOP = 0.15, 0.8
local INSIDE, DULL = 0.7, 0.45

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	run: FrontRun.Run,
	isSlope: boolean,
	isIndoors: () -> boolean
): (camera: Camera, dt: number) -> ()
	local surge = stage.Surge
	scope:Add(Sounds.Preload({
		"AvalancheCrack",
		"AvalancheRumble",
		"AvalancheRoar",
		"AvalancheWind",
		"AvalancheGust",
		"AvalancheTumble",
		"AvalancheThud",
		"AvalancheDig",
		"AvalancheDug",
	}))
	local loops: { [string]: Sounds.Loop } = {}
	local function set(name: string, volume: number, speed: number, muffled: number)
		local loop = loops[name]
		if not loop then
			if volume < 0.01 then
				return
			end
			loop = Sounds.Loop(name, { Volume = 0, Fade = 0.5 })
			loops[name] = loop
		end
		loop.Set(
			{ Volume = math.clamp(volume, 0, 1), Speed = speed, Muffle = math.clamp(muffled, 0, 1) },
			EVERY
		)
	end
	scope:Add(function()
		for _, loop in loops do
			loop.Stop(STOP)
		end
	end)
	local looked = -math.huge
	local hasCracked = stage.T > Timeline.CRACKS + 0.5
	local hasBlown = surge.Since(stage.Eye.X, stage.Eye.Z, stage.T + surge.Gust) > 0

	return function(_: Camera, _: number)
		local t, eye = stage.T, stage.Eye
		local front = surge.Front(eye.Z, t)
		local away = math.abs(front - eye.X)
		if not hasCracked and t > Timeline.CRACKS then
			hasCracked = true
			if stage.Left == 1 then
				-- From the slope, but it has to be heard at its foot.
				scope:Add(Sounds.Play("AvalancheCrack", {
					Volume = (if isSlope then 1 else 0.6) * (1 - 0.7 * smooth(300, 1200, away)),
					Muffle = 0.5 * smooth(150, 700, away),
				}))
			end
		end
		if not hasBlown and surge.Since(eye.X, eye.Z, t + surge.Gust) > 0 then
			hasBlown = true
			if stage.Left == 1 and t < run.Stops then
				scope:Add(Sounds.Play("AvalancheGust", { Volume = 0.9 }))
			end
		end
		if t - looked < EVERY then
			return
		end
		looked = t
		local isInside = isIndoors()
		local share = stage.Left * (if isInside then INSIDE else 1)
		local dull = if isInside then DULL else 0
		local runs = smooth(surge.Warn - 0.2, surge.Warn + 2.5, t)
			* (1 - smooth(run.Stops - 2.5, run.Stops + 0.6, t))
		local close = 1 - smooth(30, FAR, away)
		local since = surge.Since(eye.X, eye.Z, t)
		local roar = runs * (0.12 * (1 - smooth(FAR, SILENT, away)) + 0.88 * close * close)
		set("AvalancheRoar", roar * share, 0.7 + 0.15 * close, math.max(dull, 0.75 * smooth(50, FAR, away)))
		set(
			"AvalancheRumble",
			math.max(0.3 * smooth(Timeline.CRACKS, surge.Warn, t), runs * (0.4 + 0.6 * close))
				* (1 - smooth(run.Stops - 1, run.Stops + 1.5, t))
				* (1 - 0.8 * smooth(FAR, SILENT, away))
				* share,
			0.8,
			math.max(dull, 0.3)
		)
		-- The wind in the cloud.
		local inside = if since > -surge.Gust then 1 - smooth(1, 7, since) else 0
		set("AvalancheWind", 0.9 * inside * (1 - smooth(run.Stops, run.Stops + 4, t)) * share, 1.15, dull)
	end
end
