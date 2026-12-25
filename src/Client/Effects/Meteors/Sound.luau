--!strict
--[[
	What is heard of a shower. A rock that comes down close by rushes, and the bang of every impact takes its time to get
	here: sharp and heavy from near, a dull thud from far. The giant roars all the way down.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth
--- Studs that sound comes far per second here, as for thunder.
local SPEED = 340
--- Studs from which on a bang is dull, and from which on it isn't heard.
local FAR, SILENT = 330, 1500
--- Seconds before an impact at which its rush begins, and studs up to where it is heard.
local RUSH, RUSHES = 1.35, 260
--- Studs across from which a rock makes the heavier bang.
local HEAVY = 3.2
--- Seconds in which a roar is stopped.
local STOP = 0.6

local Sound = {}

function Sound.preload(scope: Scope.Scope, strength: number)
	scope:Add(Sounds.Preload(if strength == 1
		then { "MeteorBurst" }
		else {
			"MeteorHit",
			"MeteorHitBig",
			"MeteorHitFar",
			"MeteorRush",
			"MeteorBurst",
			"MeteorGiant",
			"MeteorRubble",
		}))
end

--- Plans the sounds of a rock that lands in so many seconds.
function Sound.rock(scope: Scope.Scope, rock: Timeline.Rock, left: number, eye: Vector3)
	local distance = (rock.Place - eye).Magnitude
	if distance > SILENT then
		return
	end
	local size = rock.Size
	if left > RUSH and distance < RUSHES then
		scope:Add(Sounds.Play("MeteorRush", {
			Delay = left - RUSH,
			Place = rock.Place,
			Volume = math.clamp(0.4 + 0.12 * size, 0.4, 1),
			Speed = 1.25 - 0.06 * math.min(size, 6),
		}))
	end
	local due = left + distance / SPEED
	local quiet = math.clamp(0.45 + 0.11 * size, 0.45, 1) * (1 - 0.75 * smooth(60, SILENT, distance))
	if distance < FAR then
		scope:Add(Sounds.Play(if size >= HEAVY then "MeteorHitBig" else "MeteorHit", {
			Delay = due,
			Volume = quiet,
			Speed = 1.16 - 0.05 * math.min(size, 6),
			Muffle = 0.5 * smooth(120, FAR, distance),
		}))
	else
		scope:Add(
			Sounds.Play(
				"MeteorHitFar",
				{ Delay = due, Volume = quiet, Muffle = 0.6 * smooth(FAR, SILENT, distance) }
			)
		)
	end
end

--- The burst of a fireball.
function Sound.burst(scope: Scope.Scope, left: number, place: Vector3, eye: Vector3)
	scope:Add(
		Sounds.Play(
			"MeteorBurst",
			{ Delay = left + (place - eye).Magnitude / SPEED, Volume = 0.8, Muffle = 0.25 }
		)
	)
end

--- The giant. Returns what has to run every frame.
function Sound.giant(scope: Scope.Scope, rock: Timeline.Rock, began: number): (t: number, eye: Vector3) -> ()
	local roar: Sounds.Loop? = nil
	local isPlanned = false
	scope:Add(function()
		if roar then
			roar.Stop(STOP)
		end
	end)
	return function(t, eye)
		local left = rock.At - t
		local distance = (rock.Place - eye).Magnitude
		local near = 1 - 0.7 * smooth(200, SILENT, distance)
		if left > 0 and left < Timeline.GIANT_FLIGHT then
			local sounding = roar or Sounds.Loop("MeteorRoar", { Volume = 0, Fade = 1 })
			roar = sounding
			local close = 1 - left / Timeline.GIANT_FLIGHT
			-- It gets deeper as it comes closer, like everything huge.
			sounding.Set({
				Volume = (0.1 + 0.9 * close ^ 2.2) * near,
				Speed = 1.05 - 0.3 * close,
				Muffle = 0.7 * (1 - close),
			})
		end
		if left < 0.5 and not isPlanned then
			isPlanned = true
			local due = left + distance / SPEED
			if due > -0.4 and began < rock.At then
				scope:Add(
					Sounds.Play(
						"MeteorGiant",
						{ Delay = due, Volume = near, Muffle = 0.4 * smooth(200, SILENT, distance) }
					)
				)
				scope:Add(Sounds.Play("MeteorHitBig", { Delay = due + 0.25, Volume = near, Speed = 0.7 }))
				scope:Add(Sounds.Play("MeteorRubble", { Delay = due + 1.6, Volume = near, Speed = 0.8 }))
			end
		end
		if roar and left < -distance / SPEED then
			roar.Stop(1.5)
			roar = nil
		end
	end
end

return Sound
