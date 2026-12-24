--!strict
--[[
	Dust that the wind picks up around the foot: a low wide ring, a higher one, and dense puffs right at the foot.
	Around a camera in the middle of it they give way to clouds of dust that rush past.
]]

local Client = script.Parent.Parent.Parent
local Budget = require(script.Parent.Budget)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Ring = require(script.Parent.Ring)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

local LEVEL = Vector3.new(1, 0, 1)
--- How far out the densest dust is, in radii of the foot.
local CORE = 1.1
--- Studs ahead of the camera where dust that passes it is made.
local ROOM_AHEAD = 26

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind, tier = stage.Kind, stage.Tier
	local radius, height = kind.Dust, kind.DustHeight
	local grown = tier.Dust ^ -0.3
	local rings: { { Update: Ring.Ring, Up: number, Opacity: number } } = {}
	--- Lengths in heights and radii of the dust, spin in that of the funnel.
	local function ring(count: number, up: number, out: number, high: number, look: any)
		local across = look.Across * height * grown
		table.insert(rings, {
			Up = up * height,
			Opacity = look.Opacity,
			Update = Ring(scope, stage, {
				Name = "Dust",
				Count = count * tier.Dust,
				Life = NumberRange.new(1.8, 3),
				Across = across,
				Radius = out * radius,
				Height = high * height,
				Spin = look.Spin * kind.Spin,
				Soil = { Tone = look.Tone, Apart = 0.15 },
				Properties = {
					Texture = look.Texture,
					Speed = NumberRange.new(0.2),
					Rotation = NumberRange.new(-25, 25),
					RotSpeed = NumberRange.new(-20, 20),
					Squash = NumberSequence.new(-0.4),
					Size = Look.size(across * 0.6, across * 1.25, across * 0.18),
				},
			}),
		})
	end
	ring(30, 0.14, 1.1, 0.18, { Across = 1, Texture = Look.SOFT, Spin = 0.5, Tone = 1.05, Opacity = 1 })
	ring(24, 0.42, 0.7, 0.5, { Across = 1.1, Texture = Look.SOFT, Spin = 0.7, Tone = 0.92, Opacity = 1 })
	-- Right at the foot, which nobody should see the end of.
	local core = (CORE * kind.Foot + 0.12 * height) / radius
	ring(34, 0.16, core, 0.26, { Across = 0.5, Texture = Look.PUFF, Spin = 0.9, Tone = 0.95, Opacity = 0.8 })

	local room = Stage.part(scope, "Room", { Size = Vector3.new(60, 18, 60), Parent = stage.Base })
	local haze: ParticleEmitter = New(scope, "ParticleEmitter", {
		Name = "Room",
		Texture = Look.SOFT,
		Rate = tier.Room,
		Lifetime = NumberRange.new(1.6, 2.4),
		Speed = NumberRange.new(14, 22),
		SpreadAngle = Vector2.new(20, 12),
		EmissionDirection = Enum.NormalId.Left,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-20, 20),
		Size = NumberSequence.new(18, 30),
		LightInfluence = 0.95,
		Enabled = false,
		Parent = room,
	})
	local fade, skyKey = -1, -1
	return function(camera)
		local power = Timeline.power(kind, stage.T)
		if skyKey ~= stage.SkyKey then
			skyKey = stage.SkyKey
			haze.Color = Look.tones(stage.Soil, 1, 0)
		end
		for _, one in rings do
			one.Update(
				camera,
				stage.Foot + Vector3.new(0, one.Up, 0),
				one.Opacity * power * (1 - 0.6 * stage.Dusty),
				1 - 0.65 * stage.Dusty
			)
		end

		local thick = stage.Dusty * power
		local isOn = thick > 0.15 and not stage.Reduced
		haze.Enabled = isOn
		if isOn then
			local eye = camera.CFrame.Position
			local out = (eye - stage.Foot) * LEVEL
			local place = eye + camera.CFrame.LookVector * LEVEL * ROOM_AHEAD + Vector3.new(0, 2, 0)
			-- Across the way out, so that it runs around as everything else does.
			room.CFrame = CFrame.lookAlong(place, if out.Magnitude > 1 then out.Unit else Vector3.zAxis)
			Budget.want(stage, camera, haze.Rate * 2, 24, place, 0)
			local sequence, step = Look.fade(thick)
			if step ~= fade then
				fade = step
				haze.Transparency = sequence
			end
		end
	end
end
