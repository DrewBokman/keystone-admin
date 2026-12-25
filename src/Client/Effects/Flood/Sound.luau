--!strict
--[[
	What is heard of a flood. First there is a rumble that can't be told from where it comes. The roar of the wave gets louder
	and brighter as it comes, breaks over whoever stands there, and goes on dull and far away. Then water gurgles all around,
	and pours away in the end. With the head under water everything is dull, and there is little but a hum.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
--- Studs from which on the wave is a rumble, and from which on it can't be heard.
local FAR, SILENT = 380, 1300
--- Seconds between changes of the loops, and in which they are stopped.
local EVERY, STOP = 0.15, 0.8
--- What is left of sounds under a roof, how dull they are there, and how dull under water.
local INSIDE, DULL, DROWNED = 0.7, 0.45, 0.85
--- Seconds between two swells of the water against walls, at least and at most.
local SURGES = NumberRange.new(5, 10)

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	isIndoors: () -> boolean
): (camera: Camera, dt: number) -> ()
	local flood = stage.Flood
	local crest = Timeline.crest(flood)
	local _, ebb, gone = Timeline.times(flood)
	scope:Add(Sounds.Preload({
		"FloodRumble",
		"FloodWave",
		"FloodRush",
		"FloodStands",
		"FloodUnder",
		"FloodBreaks",
		"FloodSurge",
		"FloodPlunge",
		"FloodRunsOff",
	}))
	local loops: { [string]: Sounds.Loop } = {}
	--- Sets a loop, which only begins when it is heard for the first time.
	local function set(name: string, volume: number, speed: number, muffled: number)
		local loop = loops[name]
		if not loop then
			if volume < 0.01 then
				return
			end
			loop = Sounds.Loop(name, { Volume = 0, Fade = 0.6 })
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
	local looked, isInside = -math.huge, false
	local hasBroken = stage.Since > 0.5
	local hasRunOff = stage.T > ebb + 2
	local wasUnder = stage.Under > 0
	local random = Random.new(flood.Seed + 5)
	local nextSurge = 0

	return function(camera)
		local t = stage.T
		local isUnder = stage.Under > 0
		if isUnder and not wasUnder and stage.Left == 1 then
			scope:Add(
				Sounds.Play(
					"FloodPlunge",
					{ Volume = 0.35 + 0.65 * math.min(math.abs(stage.Current) / 20, 1) }
				)
			)
		end
		if not hasBroken and stage.Since > -0.15 then
			hasBroken = true
			if stage.Since < 1 and stage.Left == 1 then
				-- It is less loud from far above.
				local over = 1 - 0.8 * smooth(crest, crest + 120, stage.Eye.Y)
				scope:Add(
					Sounds.Play(
						"FloodBreaks",
						{ Volume = over, Speed = 1.05 - 0.2 * math.min(crest / 26, 1) }
					)
				)
			end
		end
		if not hasRunOff and t > ebb + 1 then
			hasRunOff = true
			if stage.Left == 1 then
				scope:Add(
					Sounds.Play("FloodRunsOff", { Volume = 0.8, Muffle = if isUnder then DROWNED else 0 })
				)
			end
		end
		if t - looked < EVERY and isUnder == wasUnder then
			return
		end
		wasUnder = isUnder
		looked = t
		isInside = isIndoors() and not isUnder
		local share = stage.Left * (if isInside then INSIDE else 1)
		local dull = if isUnder then DROWNED elseif isInside then DULL else 0
		local front = Timeline.front(flood, stage.Eye.Z, t)
		local away = math.sqrt((front - stage.Eye.X) ^ 2 + (0.6 * math.max(stage.Eye.Y - crest, 0)) ^ 2)
		-- What runs away from somebody is heard less than what comes towards them.
		local passed = if front > stage.Eye.X then 0.75 else 1
		local comes = smooth(0, Timeline.WARN, t) * (1 - smooth(ebb - 3, ebb, t))
		local close = 1 - smooth(30, FAR, away)
		local wave = comes * passed * (0.12 * (1 - smooth(FAR, SILENT, away)) + 0.88 * close * close)
		set("FloodWave", wave * share, 0.86 + 0.12 * close, math.max(dull, 0.7 * smooth(60, FAR, away)))
		set(
			"FloodRumble",
			comes
				* (1 - 0.8 * smooth(FAR, SILENT, away))
				* (0.35 + 0.65 * smooth(1, 6, t))
				* (if stage.Since > 6 then 0.4 else 1)
				* share,
			0.82,
			math.max(dull, 0.35)
		)
		-- The water right here, by how fast it runs, less of it from above.
		local over = math.max(stage.Eye.Y - math.max(stage.Level, 0), 0)
		local here = (if stage.Since > 0 and stage.Level > 0 then 1 else 0) * (1 - 0.9 * smooth(8, 110, over))
		local rush = math.clamp(math.abs(stage.Current) / 26, 0, 1)
		set("FloodRush", here * smooth(0.12, 0.8, rush) * share, 0.92 + 0.1 * rush, dull)
		set("FloodStands", 0.75 * here * (1 - 0.6 * rush) * share, 1, dull)
		set("FloodUnder", (if isUnder then 1 else 0) * stage.Left, 1, 0)

		if t > nextSurge then
			nextSurge = t + random:NextNumber(SURGES.Min, SURGES.Max)
			if here > 0.3 and stage.Since > 5 and t < gone - 6 and stage.Left == 1 and not isUnder then
				local angle = random:NextNumber(0, 2 * math.pi)
				local place = camera.CFrame.Position
					+ Vector3.new(math.cos(angle) * 45, -over, math.sin(angle) * 45)
				scope:Add(Sounds.Play("FloodSurge", {
					Place = place,
					Volume = random:NextNumber(0.5, 1),
					Muffle = dull,
				}))
			end
		end
	end
end
