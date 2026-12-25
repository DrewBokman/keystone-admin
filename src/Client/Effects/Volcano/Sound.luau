--!strict
--[[
	What is heard of a volcano. The ground rumbles before anything can be seen. Blasts take their time to get here, sharp
	from near and dull from far, and in between it roars like a furnace.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
--- Studs that sound comes far per second here, as for thunder.
local SPEED = 340
--- Studs from which on a blast is dull, and from which on nothing is heard.
local FAR, SILENT = 420, 1800
--- Seconds before a burst in which its sound is planned.
local AHEAD = 0.5
--- What is left of it under a roof, and how dull it is there.
local INSIDE, DULL = 0.6, 0.5
--- Seconds in which the loops are stopped.
local STOP = 0.8
--- Seconds between changes of the loops.
local EVERY = 0.2

--- Began is the second at which this device came in.
return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	bombs: { { At: number, Place: Vector3, Size: number } },
	began: number,
	isIndoors: () -> boolean
): (t: number, camera: Camera) -> ()
	local kind = stage.Kind
	local _, sink, over = Timeline.times(kind)
	scope:Add(Sounds.Preload({
		"VolcanoRumble",
		"VolcanoRoar",
		"VolcanoBlast",
		"VolcanoBurst",
		"VolcanoBlastFar",
		"VolcanoBomb",
		"VolcanoStones",
	}))
	local rumble: Sounds.Loop? = nil
	local roar: Sounds.Loop? = nil
	scope:Add(function()
		for _, loop in { rumble :: any, roar :: any } do
			loop.Stop(STOP)
		end
	end)
	local mouth = stage.Origin + Vector3.new(0, kind.Height, 0)
	local nextBurst, nextBomb = 1, 1
	-- Stones roll while it grows, and when it sinks.
	local stones: { number } = {}
	for _, at in { Timeline.GROW + 0.5, Timeline.GROW + 4.5, Timeline.GROW + 8.5, sink + 1, sink + 5.5 } do
		if at > began then
			table.insert(stones, at)
		end
	end
	local nextStones, looked = 1, -math.huge

	return function(t, camera)
		local eye = camera.CFrame.Position
		local distance = (mouth - eye).Magnitude
		local near = 1 - 0.85 * smooth(100, SILENT, distance)
		if t - looked >= EVERY or t < looked then
			looked = t
			local isInside = isIndoors()
			local share = (if isInside then INSIDE else 1)
				* stage.Left
				* (if distance > SILENT then 0 else near)
			local muffle = math.max(0.5 * smooth(150, SILENT, distance), if isInside then DULL else 0)
			local shakes = if t < over then Timeline.tremor(kind, t) else 0
			local rumbling = rumble or Sounds.Loop("VolcanoRumble", { Volume = 0, Fade = 1.5 })
			rumble = rumbling
			rumbling.Set({
				Volume = math.min(1.25 * shakes, 1) * share,
				Speed = 0.92 - 0.06 * stage.Strength,
				Muffle = muffle,
			}, EVERY)
			if stage.Power > 0 or roar then
				local roaring = roar or Sounds.Loop("VolcanoRoar", { Volume = 0, Fade = 1 })
				roar = roaring
				roaring.Set({
					Volume = math.min(0.25 + 0.75 * stage.Power, 1) * smooth(0, 0.1, stage.Power) * share,
					Speed = 0.95 + 0.12 * math.min(stage.Power, 1),
					Muffle = muffle,
				}, EVERY)
			end
		end

		local bursts = stage.Bursts
		while bursts[nextBurst] and bursts[nextBurst].At - t < AHEAD do
			local burst = bursts[nextBurst]
			nextBurst += 1
			local due = burst.At - t + distance / SPEED
			if due < 0 or burst.At < began or distance > SILENT or stage.Left < 1 then
				continue
			end
			local isFirst = burst.At == Timeline.ERUPT
			local isFar = distance > FAR
			scope:Add(
				Sounds.Play(
					if isFar then "VolcanoBlastFar" elseif isFirst then "VolcanoBlast" else "VolcanoBurst",
					{
						Delay = due,
						Volume = (if isFirst then 1 else 0.35 + 0.5 * burst.Power) * near,
						-- Larger ones are deeper.
						Speed = (if isFirst then 0.9 else 1.02) - 0.07 * stage.Strength,
						Muffle = 0.5 * smooth(150, SILENT, distance),
					}
				)
			)
			if isFirst and not isFar then
				scope:Add(Sounds.Play("VolcanoStones", {
					Delay = due + 1.8,
					Place = stage.Origin,
					Volume = 1,
					Near = kind.Radius,
					Far = 5 * kind.Radius,
				}))
			end
		end
		while bombs[nextBomb] and bombs[nextBomb].At - t < AHEAD do
			local bomb = bombs[nextBomb]
			nextBomb += 1
			local due = bomb.At - t + (bomb.Place - eye).Magnitude / SPEED
			if due > 0 and stage.Left == 1 then
				scope:Add(Sounds.Play("VolcanoBomb", {
					Delay = due,
					Place = bomb.Place,
					Volume = math.clamp(0.4 + 0.25 * bomb.Size, 0.4, 1),
				}))
			end
		end
		if stones[nextStones] and t >= stones[nextStones] then
			nextStones += 1
			scope:Add(Sounds.Play("VolcanoStones", {
				Place = stage.Origin,
				Volume = 0.8,
				Speed = 0.8,
				Near = kind.Radius,
				Far = 5 * kind.Radius,
			}))
		end
	end
end
