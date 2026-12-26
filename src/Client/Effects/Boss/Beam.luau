--!strict
--[[
	The beam from its eyes. First they glow and a thin line shows where it looks. Then it burns, follows whoever is nearest slowly, and
	leaves a glow on the ground that fades. Where it ends comes from the server, see Stage.Spot, and the ring around that is what
	burns.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BossTimeline)

--- Pieces of the ring around its end, and glows that it leaves behind, with how many studs apart those are.
local EDGE, SCARS, APART = 18, 26, 2.4
--- Seconds that such a glow takes to go out.
local COOLS = 2.6

type Scar = { Decal: Decal, Part: BasePart, At: number }

return function(scope: Scope.Scope, stage: Stage.Stage): () -> ()
	local size = stage.Size
	local base = stage.Base
	local from: { Attachment } = {
		New(scope, "Attachment", { Name = "Eye", Parent = base }),
		New(scope, "Attachment", { Name = "Eye", Parent = base }),
	}
	local to: Attachment = New(scope, "Attachment", { Name = "Spot", Parent = base })
	local function band(eye: Attachment, color: Color3, order: number): Beam
		return New(scope, "Beam", {
			Name = "Beam",
			Attachment0 = eye,
			Attachment1 = to,
			FaceCamera = true,
			Segments = 1,
			LightEmission = 1,
			LightInfluence = 0,
			Brightness = 2,
			ZOffset = order * 0.3,
			Color = Kit.color(color),
			Enabled = false,
			Parent = base,
		})
	end
	local outer = { band(from[1], Look.BEAM, 0), band(from[2], Look.BEAM, 0) }
	local inner = { band(from[1], Look.BEAM_CORE, 1), band(from[2], Look.BEAM_CORE, 1) }
	local edge: { BasePart } = {}
	for index = 1, EDGE do
		edge[index] = Kit.part(scope, "Part", {
			Name = "Edge",
			Material = Enum.Material.Neon,
			Color = Look.WARN,
			Transparency = 1,
			Size = Vector3.new(0.5, 0.2, 2 * math.pi * Timeline.BEAM_REACH * size / EDGE * 0.7),
			Parent = base,
		})
	end
	local glow = Kit.light(scope, { Name = "Glow", Color = Kit.color(Look.BEAM), ZOffset = 1, Parent = to })
	glow.Size = NumberSequence.new(9 * size)
	local sparks = Kit.emitter(scope, {
		Name = "Sparks",
		Texture = Kit.SPARK,
		LightEmission = 1,
		LightInfluence = 0,
		Brightness = 3,
		Lifetime = NumberRange.new(0.35, 0.9),
		Speed = NumberRange.new(14, 36),
		SpreadAngle = Vector2.new(60, 60),
		Acceleration = Vector3.new(0, -60, 0),
		Size = Kit.numbers({ 0, 0.8, 1, 0.1 }, 1, 0.4),
		Color = Kit.colors({ 0, Look.BEAM_CORE, 0.4, Look.WARN, 1, Look.BEAM }),
		Transparency = Kit.fade({ 0, 1, 0.7, 0.9, 1, 0 }),
		Parent = to,
	})
	local smoke = Kit.emitter(scope, {
		Name = "Smoke",
		Texture = Kit.SMOKE,
		Lifetime = NumberRange.new(0.9, 1.8),
		Speed = NumberRange.new(5, 11),
		SpreadAngle = Vector2.new(24, 24),
		RotSpeed = NumberRange.new(-40, 40),
		Size = Kit.numbers({ 0, 1.6, 1, 5 }, size, 0.3),
		Color = Kit.color(Look.AURA[1]),
		Transparency = Kit.fade({ 0, 0, 0.1, 0.4, 1, 0 }),
		Parent = to,
	})
	local scars: { Scar } = {}
	for index = 1, SCARS do
		local part: BasePart = Kit.part(scope, "Part", {
			Name = "Scar",
			Transparency = 1,
			Size = Vector3.new(5 * size, 0.05, 5 * size),
			Parent = base,
		})
		scars[index] = {
			Part = part,
			Decal = New(scope, "Decal", {
				Face = Enum.NormalId.Top,
				Texture = Kit.FIRE,
				Transparency = 1,
				Parent = part,
			}),
			At = -math.huge,
		}
	end
	local rumble = Shake.Rumble(scope, "Tremble")
	local burning: Sounds.Loop? = nil
	scope:Add(function()
		if burning then
			burning.Stop(0.3)
		end
	end)

	local turn = 0
	local last: Vector3? = nil
	local isShown = false
	glow:Emit(1)
	local renewed = stage.Now
	return function()
		if stage.Now - renewed > 18 then
			renewed = stage.Now
			glow:Clear()
			glow:Emit(1)
		end
		for _, scar in scars do
			local since = stage.Now - scar.At
			if since < COOLS + 0.2 then
				local heat = 1 - math.clamp(since / COOLS, 0, 1)
				scar.Decal.Color3 = Kit.heat(0.75 * heat)
				scar.Decal.Transparency = 1 - 0.85 * math.min(heat * 2, 1)
			end
		end
		local act, spot = stage.Act, stage.Spot
		local t = stage.Now - act.At
		local hits = Timeline.HitAt(act)
		local isOn = act.Kind == "beam" and spot ~= nil and t < hits + Timeline.BEAM and not stage.IsOver
		if not isOn or not spot then
			if isShown then
				isShown, last = false, nil
				for index = 1, 2 do
					outer[index].Enabled, inner[index].Enabled = false, false
				end
				for _, part in edge do
					part.Transparency = 1
				end
				glow.Transparency = Kit.CLEAR
				sparks.Enabled, smoke.Enabled = false, false
				rumble(0)
				if burning then
					burning.Stop(0.35)
					burning = nil
				end
			end
			return
		end
		isShown = true
		local burns = Timeline.Smooth((t - hits) / 0.15)
		local wide = (0.12 + 1.5 * burns * (1 + 0.1 * math.sin(stage.Now * 13))) * size
		local head = stage.Stand * stage.Places.Head
		for index, side in { -1, 1 } do
			from[index].Position = stage.Eyes + head.RightVector * side * 1.05 * size - base.Position
			outer[index].Width0, outer[index].Width1 = wide * 0.7, wide * 1.7
			inner[index].Width0, inner[index].Width1 = wide * 0.3, wide * 0.7
			outer[index].Transparency = NumberSequence.new(0.65 - 0.25 * burns)
			inner[index].Transparency = NumberSequence.new(1 - 0.95 * burns)
			outer[index].Enabled, inner[index].Enabled = true, burns > 0
		end
		to.Position = spot + Vector3.new(0, 0.2, 0) - base.Position
		glow.Transparency = NumberSequence.new(1 - 0.75 * burns)
		sparks.Enabled, smoke.Enabled = burns > 0, burns > 0
		sparks.Rate = 5 * stage.Tier.Sparks * stage.Strain
		smoke.Rate = 1.6 * stage.Tier.Step * stage.Strain
		for index, part in edge do
			local angle = index / EDGE * 2 * math.pi + stage.Now * 0.9
			local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local place = spot + out * Timeline.BEAM_REACH * size + Vector3.new(0, 0.15, 0)
			part.CFrame = CFrame.lookAt(place, place + Vector3.new(-out.Z, 0, out.X))
			part.Color = Look.WARN:Lerp(Look.SOON, burns)
			part.Transparency = 0.1
		end
		rumble(
			0.5
				* burns
				* (1 - math.clamp((workspace.CurrentCamera.CFrame.Position - spot).Magnitude / 120, 0, 1))
		)
		if burns > 0 then
			if not burning then
				burning = Sounds.Loop(
					"HoleHum",
					{ Place = to, Volume = 1, Speed = 2.1, Near = 40, Far = 400, Fade = 0.1 }
				)
			end
			if not last or (spot - last).Magnitude > APART * size then
				last = spot
				turn = turn % SCARS + 1
				scars[turn].At = stage.Now
				scars[turn].Part.CFrame = CFrame.new(spot + Vector3.new(0, 0.06 + 0.004 * turn, 0))
					* CFrame.Angles(0, turn * 2.4, 0)
			end
		end
	end
end
