--!strict
--[[
	The dark sheet of cloud over everything, the picture, and the shaking of the ground close by.

	Haze, clouds and light of the game are left alone. The nuke bends some of them, and takes what anyone else writes
	for the game's own value, so two that did it would never let go of each other. All that is used here is our own.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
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

local UNDO = "KeystoneTornadoUnshake"
local SHAKE = "KeystoneTornadoShake"
--- The ground shakes from this strength on, up to so many radii of the dust away. Studs and degrees at most.
local SHAKES_FROM = 3
local SHAKE_REACH = 1.4
local SHAKE_STUDS, SHAKE_DEGREES = 0.25, 0.4

--- Whether an effect of Keystone is on for this player.
local function hasEffect(name: string): boolean
	return Players.LocalPlayer:GetAttribute(`Keystone_{name}`) == true
end

--- Shakes the camera a little. It comes after the camera scripts and is taken out again before they run, or it would
--- add up. A nuke does the same between the two, so that each finds the camera as it left it.
local function shaking(scope: Scope.Scope, stage: Stage.Stage)
	local kind = stage.Kind
	local shaken: CFrame? = nil
	local steady = CFrame.identity
	local function undo()
		local camera = Workspace.CurrentCamera
		if shaken and camera and camera.CFrame == shaken then
			camera.CFrame = steady
		end
		shaken = nil
	end
	RunService:BindToRenderStep(UNDO, Enum.RenderPriority.Camera.Value - 11, undo)
	RunService:BindToRenderStep(SHAKE, Enum.RenderPriority.Camera.Value + 11, function()
		local camera = Workspace.CurrentCamera
		if not camera or stage.Reduced or hasEffect("Freecam") then
			return
		end
		local t = stage.T
		local distance = ((camera.CFrame.Position - stage.Foot) * LEVEL).Magnitude
		local near = 1 - Timeline.smooth(0.4, SHAKE_REACH, distance / kind.Dust)
		local strength = near * Timeline.power(kind, t) * kind.Gloom
		if strength < 0.02 then
			return
		end
		local function rattle(seed: number): number
			return math.noise(seed, t * 3.1) + 0.5 * math.noise(seed + 40, t * 5)
		end
		local turn = math.rad(SHAKE_DEGREES) * strength
		steady = camera.CFrame
		camera.CFrame = steady
			* CFrame.new(Vector3.new(rattle(1), rattle(2), 0) * SHAKE_STUDS * strength)
			* CFrame.Angles(turn * rattle(3), 0, turn * rattle(4))
		shaken = camera.CFrame
	end)
	scope:Add(function()
		RunService:UnbindFromRenderStep(UNDO)
		RunService:UnbindFromRenderStep(SHAKE)
		undo()
	end)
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

	-- In VR the view has to stay with the head.
	if stage.Strength >= SHAKES_FROM and not stage.Reduced and not UserInputService.VREnabled then
		shaking(scope, stage)
	end

	local drawn, skyKey = -1, -1
	return function(camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneTornado", Parent = camera })
		end
		-- Fullbright promises to show everything.
		local isOn = not hasEffect("Fullbright")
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
