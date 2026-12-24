--!strict
--[[
	What is heard: a siren far away, the bomb whistling down, silence, and then the bang, when the shock front
	gets to where this player is. After it the fire roars, and near it the wind of the blast. Farther away all of it
	is later, quieter and duller.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.NukeTimeline)

local smooth = Timeline.smooth

--- Everything goes quiet this many seconds before the detonation. The siren begins to fade before that.
local HUSH = -0.5
local FADING = -2.5
--- Seconds in which the siren comes up.
local RISING = 3
--- Seconds before the front arrives at which the bang is planned, so that it has loaded by then.
local AHEAD = 0.5
--- Seconds in which a loop fades out when the nuke is stopped.
local STOP_SECONDS = 1
--- Someone who comes later than this many seconds after it doesn't hear the bang any more.
local MISSED = -0.4
--- In radii of the fireball: up to where the bang is sharp, and the wind is felt.
local SHARP, WINDY = 6, 12
--- Seconds after the front in which the fire has died down, and in which the wind comes and goes.
local FIRE_LASTS = 7
local WIND_RISES, WIND_LASTS = 0.3, 7

return function(scope: Scope.Scope, stage: Stage.Stage, began: number): (t: number, camera: Camera) -> ()
	local R = stage.Radius
	local siren: Sounds.Loop?, falling: Sounds.Loop?, wind: Sounds.Loop? = nil, nil, nil
	local function endWithNuke(loop: Sounds.Loop)
		scope:Add(function()
			loop.Stop(STOP_SECONDS)
		end)
	end
	--- When it reaches this player, once the bang is planned.
	local arrival: number? = nil
	if began < 0 then
		scope:Add(
			Sounds.Preload({ "NukeSiren", "NukeFalling", "NukeBlast", "NukeBlastFar", "NukeFire", "NukeWind" })
		)
		if began < HUSH then
			siren = Sounds.Loop("NukeSiren", {
				Fade = RISING,
				Since = math.max(began - Timeline.START, 0),
			})
			endWithNuke(siren :: Sounds.Loop)
		end
	end

	local function bang(due: number, distance: number)
		if due < MISSED then
			return
		end
		local loud = math.min(1, (4 * R / distance) ^ 0.7)
		local options: Sounds.Options =
			{ Delay = due, Volume = loud, Muffle = smooth(3 * R, 20 * R, distance) }
		scope:Add(Sounds.Play(if distance < SHARP * R then "NukeBlast" else "NukeBlastFar", options))
		local stopFire = scope:Add(Sounds.Play("NukeFire", options))
		scope:Delay(math.max(due, 0) + 1, function()
			stopFire(FIRE_LASTS - 1)
		end)
		if distance < WINDY * R then
			scope:Delay(math.max(due, 0), function()
				local blowing = Sounds.Loop("NukeWind", {
					Volume = loud,
					Muffle = options.Muffle,
					Fade = WIND_RISES,
				})
				wind = blowing
				endWithNuke(blowing)
			end)
		end
	end

	return function(t, camera)
		local distance = math.max((camera.CFrame.Position - stage.Origin).Magnitude, 1)
		if siren and t > FADING then
			siren.Stop(HUSH - FADING)
			siren = nil
		end
		if t > Timeline.BOMB and t < HUSH then
			local whistle = falling
			if not whistle then
				whistle = Sounds.Loop("NukeFalling", { Volume = 0, Fade = 0 })
				falling = whistle
				endWithNuke(whistle :: Sounds.Loop)
			end
			local close = 1 - t / Timeline.BOMB;
			(whistle :: Sounds.Loop).Set({
				Volume = (0.12 + 0.88 * close * close) * math.min(1, 5 * R / distance),
				-- It sinks as the bomb comes down.
				Speed = 1 - 0.16 * close,
			})
		elseif falling then
			falling.Stop(0.1)
			falling = nil
		end

		if not arrival then
			local due = Timeline.arrival(distance, R) - t
			if due < AHEAD then
				arrival = t + due
				bang(due, distance)
			end
		elseif wind and t > arrival + WIND_RISES + 1 then
			wind.Stop(WIND_LASTS)
			wind = nil
		end
	end
end
