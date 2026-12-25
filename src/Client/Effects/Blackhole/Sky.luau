--!strict
--[[
	What a black hole does to the picture: it gets darker and colder, as if light was drawn out of it, so that the disk is what
	lights the place. The ground trembles, the more the closer the camera is. The light and the haze of the game are left alone.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)

--- Changes of the picture at full pull, by day. By night there is less to take away.
local DIMMER, CONTRAST, PALER, NIGHT = -0.13, 0.16, -0.12, 0.25
--- How much brighter it is at the flash.
local BURST = 0.4
--- How much darker it is after that, while the gas that is left still lights the place.
local AFTER = -0.05
--- Studs from the middle in which most and in which any of the gloom and the trembling is there.
local FULL, REACH = 160, 700
local SHAKES, SHAKES_REACH = 45, 260
--- Strength of the trembling. It lasts for long, so it stays weak.
local HUM = 0.32
--- Studs around the disk that its light gets to, and how bright that is.
local RANGE, BRIGHT = 60, 2.6

return function(scope: Scope.Scope, live: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	-- Only this player sees it there, and commands don't look there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil
	local hums = Shake.Rumble(live, "Tide")

	local lamps: { PointLight } = {}
	for index = 1, stage.Tier.Lamps do
		-- Below it, where the ground is, and to its brighter side.
		local holder: Attachment = New(scope, "Attachment", { Parent = stage.Base })
		holder.WorldPosition = stage.Middle
			+ Vector3.new(if index == 1 then 0 else 16, if index == 1 then -22 else -12, 0) * stage.Scale
		lamps[index] = New(scope, "PointLight", {
			Color = Look.LAMP,
			Range = RANGE,
			Brightness = 0,
			Shadows = stage.Tier.Shadows and index == 1,
			Parent = holder,
		})
	end

	return function(camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneBlackhole", Parent = camera })
		end
		-- Fullbright promises to show everything.
		grade.Enabled = stage.Dark > 0 or not EffectRunner.Has("Fullbright")
		local away = (camera.CFrame.Position - stage.Middle).Magnitude
		local size = stage.Radius / (Timeline.RADIUS * stage.Scale)
		local gloom = math.min(size, 1)
			* Shake.Falloff(away, FULL * stage.Scale, REACH * stage.Scale)
			* stage.Left
		local much = gloom * (NIGHT + (1 - NIGHT) * (1 - stage.Night))
		local after = stage.After * Shake.Falloff(away, FULL, REACH)
		grade.Brightness = DIMMER * much
			+ AFTER * after * (1 - stage.Night)
			+ BURST * (1 - 0.5 * stage.Night) * stage.Burst * Shake.Falloff(away, FULL, REACH)
		grade.Contrast = CONTRAST * much
		grade.Saturation = PALER * much
		grade.TintColor =
			Look.WHITE:Lerp(Look.GLOOM, much):Lerp(Look.EMBERS, after):Lerp(Look.BLACK, stage.Dark)
		hums(HUM * stage.Pull * Shake.Falloff(away, SHAKES * stage.Scale, SHAKES_REACH * stage.Scale))
		for _, lamp in lamps do
			-- Gas is never quite even.
			local flicker = 1 + 0.12 * math.noise(3 * stage.T, stage.Seed % 97, 0.5)
			lamp.Brightness = BRIGHT * stage.Glow * flicker * stage.Left
		end
	end
end
