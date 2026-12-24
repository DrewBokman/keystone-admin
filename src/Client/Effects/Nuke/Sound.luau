--!strict
--[[
	What is heard: a siren far away, the bomb whistling down, silence, and then the bang, when the shock front
	gets to where this player is. Farther away it is later, quieter and duller.

	All but the siren ship with the engine. The siren needs an id in Config, and is left out without one.
]]

local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local Client = script.Parent.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.NukeTimeline)

local smooth = Timeline.smooth

local BOOM = "rbxasset://sounds/impact_explosion_03.mp3"
local RUSH = "rbxasset://sounds/impact_water.mp3"
local WHISTLE = "rbxasset://sounds/action_falling.ogg"

--- Everything goes quiet this many seconds before the detonation.
local HUSH = -0.5
--- Someone who comes later than this many seconds after the bang doesn't hear it any more.
local MISSED = 0.4
--- Seconds after the bang for its echo.
local ECHO = 0.35

return function(scope: Scope.Scope, stage: Stage.Stage, siren: string?): (t: number, camera: Camera) -> ()
	local R = stage.Radius

	local function sound(id: string, properties: { [string]: any }): Sound
		properties.Name = "KeystoneNuke"
		properties.SoundId = id
		properties.Parent = SoundService
		return New(scope, "Sound", properties)
	end
	local whistle = sound(WHISTLE, { Looped = true, Volume = 0 })
	local wail = if siren then sound(siren, { Looped = true, Volume = 0 }) else nil

	--- What plays when the front arrives.
	local booms: { { Sound: Sound, Volume: number, Delay: number, Near: number? } } = {
		{ Sound = sound(BOOM, { PlaybackSpeed = 0.8 }), Volume = 1, Delay = 0 },
		{ Sound = sound(BOOM, { PlaybackSpeed = 1.5 }), Volume = 0.5, Delay = 0, Near = 6 },
		{ Sound = sound(BOOM, { PlaybackSpeed = 0.7 }), Volume = 0.5, Delay = ECHO },
		{ Sound = sound(RUSH, { PlaybackSpeed = 0.35 }), Volume = 0.35, Delay = 0.1 },
	}
	-- Air takes away high notes first.
	local filters: { EqualizerSoundEffect } = {}
	local all: { Instance } = { whistle }
	for index, boom in booms do
		filters[index] = New(scope, "EqualizerSoundEffect", { LowGain = 0, Parent = boom.Sound })
		all[index + 1] = boom.Sound
	end
	scope:Add(task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, all)
	end))

	local heard = false
	return function(t, camera)
		local distance = (camera.CFrame.Position - stage.Origin).Magnitude
		local falling = t > Timeline.BOMB and t < HUSH
		if falling then
			if not whistle.Playing then
				whistle:Play()
			end
			local close = 1 - t / Timeline.BOMB
			whistle.Volume = 8 * (0.15 + 0.85 * close * close) * math.min(1, 5 * R / distance)
			-- It sinks as the bomb comes down.
			whistle.PlaybackSpeed = 1.5 - 0.6 * close
		elseif whistle.Playing then
			whistle:Stop()
		end
		if wail then
			if t < HUSH then
				if not wail.Playing then
					wail:Play()
				end
				wail.Volume = 0.35
					* smooth(Timeline.START, Timeline.START + 3, t)
					* (1 - smooth(-2.5, HUSH, t))
			elseif wail.Playing then
				wail:Stop()
			end
		end

		if heard or t <= 0 then
			return
		end
		local since = t - Timeline.arrival(distance, R)
		if since < 0 then
			return
		end
		heard = true
		if since > MISSED then
			return
		end
		local loud = math.min(1, (4 * R / distance) ^ 0.7)
		local dull = smooth(3 * R, 20 * R, distance)
		for index, boom in booms do
			if not boom.Near or distance < boom.Near * R then
				filters[index].HighGain = -30 * dull
				filters[index].MidGain = -12 * dull
				boom.Sound.Volume = boom.Volume * loud
				scope:Delay(boom.Delay, function()
					boom.Sound:Play()
				end)
			end
		end
	end
end
