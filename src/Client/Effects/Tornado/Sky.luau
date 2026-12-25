--!strict
--[[
	The dark sheet of cloud over everything, the picture, and the shaking of the ground close by.

	Haze, clouds and light of the game are left alone. The nuke bends some of them, and takes what anyone else writes
	for the game's own value, so two that did it would never let go of each other. All that is used here is our own.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shake = require(Client.Shake)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

local LEVEL = Vector3.new(1, 0, 1)
--- Studs across, of the wide sheet and of the denser one under it.
local WIDE, DENSE = 9000, 4000
--- Where the sheets are: this many heights of the funnel above its foot, and studs above a camera that is higher.
local SHEET_UP, SHEET_ABOVE = 1.12, 40
--- The least change of the sheets that is worth new sequences.
local STEP = 0.01

--- What the picture becomes under the darkest sky. A night is dark enough already.
local BRIGHTNESS, CONTRAST, SATURATION = -0.075, 0.1, -0.34
--- At night low clouds have a faint glow of their own, as over a town, and the funnel is seen against it.
local GLOW = 0.7
--- How closed the sheets are for the weakest, as a part of the darkest sky. No tornado hangs from a blue sky.
local OVERCAST = 0.5

--- The ground shakes from this strength of a tornado on, up to so many radii of the dust away, and this much. That is little,
--- because one goes on for a minute.
local SHAKES_FROM, SHAKE_REACH, SHAKE = 3, 1.4, 0.34

--- Buffets the camera of whoever is close.
local function shaking(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind = stage.Kind
	local buffet = Shake.Rumble(scope, "Buffet")
	return function(camera)
		local distance = ((camera.CFrame.Position - stage.Foot) * LEVEL).Magnitude
		local near = 1 - Timeline.smooth(0.4, SHAKE_REACH, distance / kind.Dust)
		buffet(SHAKE * near * Timeline.power(kind, stage.T) * kind.Gloom)
	end
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind = stage.Kind
	local above = Stage.part(scope, "Sheet", { Size = Vector3.one, Parent = stage.Base })
	local function newSheet(across: number, turn: number): Beam
		local out = Vector3.new(math.cos(turn), 0, math.sin(turn)) * across / 2
		return New(scope, "Beam", {
			Name = "Sheet",
			Texture = Look.SPOT,
			TextureMode = Enum.TextureMode.Stretch,
			TextureLength = 1,
			TextureSpeed = 0,
			FaceCamera = true,
			LightInfluence = 1,
			-- Light and haze may be worked out only where segments meet, and most of it is far away.
			Segments = 20,
			Width0 = across,
			Width1 = across,
			Color = Look.sheet(stage),
			Transparency = NumberSequence.new(1),
			Attachment0 = New(scope, "Attachment", { Position = -out, Parent = above }),
			Attachment1 = New(scope, "Attachment", { Position = out, Parent = above }),
			Parent = above,
		})
	end
	local sheets: { { Beam: Beam, Opacity: number } } = { { Beam = newSheet(WIDE, 0), Opacity = 1.1 } }
	if stage.Tier.Sheets > 1 then
		table.insert(sheets, { Beam = newSheet(DENSE, 1), Opacity = 0.9 })
	end

	-- The effect sits in the camera, where only this player sees it and commands don't look. It ends with the
	-- camera, so a new one gets a new effect.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil

	local shake = if stage.Strength >= SHAKES_FROM then shaking(scope, stage) else nil

	local drawn, skyKey = -1, -1
	return function(camera)
		if shake then
			shake(camera)
		end
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneTornado", Parent = camera })
		end
		-- Fullbright promises to show everything.
		local isOn = not EffectRunner.Has("Fullbright")
		grade.Enabled = isOn
		local cover = Timeline.cover(kind, stage.T) * kind.Gloom
		for _, sheet in sheets do
			sheet.Beam.Enabled = isOn and cover > 0.005
		end
		if not isOn then
			return
		end

		local eye = camera.CFrame.Position
		above.CFrame =
			CFrame.new(eye.X, math.max(stage.Foot.Y + kind.Height * SHEET_UP, eye.Y + SHEET_ABOVE), eye.Z)
		local day = 1 - stage.Night
		if skyKey ~= stage.SkyKey or math.abs(cover - drawn) > STEP or (cover == 0) ~= (drawn == 0) then
			drawn, skyKey = cover, stage.SkyKey
			for _, sheet in sheets do
				-- Stars don't shine through clouds.
				local closed = Timeline.cover(kind, stage.T) * (OVERCAST + (1 - OVERCAST) * kind.Gloom)
				-- Without haze a blue sky would shine through them.
				local more = if stage.IsHazy then stage.Night else 1
				local opacity = math.min(closed * (sheet.Opacity + more), 1)
				sheet.Beam.Transparency = NumberSequence.new(1 - opacity)
				sheet.Beam.LightInfluence = 1 - GLOW * stage.Night
				sheet.Beam.Color = Look.sheet(stage)
			end
		end
		grade.Brightness = BRIGHTNESS * cover * day
		grade.Contrast = CONTRAST * cover * day
		grade.Saturation = SATURATION * cover
		grade.TintColor = Look.WHITE
			:Lerp(Look.GLOOM, cover * day)
			:Lerp(Look.INSIDE, 0.55 * stage.Dusty * Timeline.power(kind, stage.T))
	end
end
