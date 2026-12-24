--!strict
--[[
	Draws the shells that Server/Services/Fireworks.luau sends: rockets that rise, burst into a round shell of
	stars with a second colour in the middle, and fall glittering.

		At        number, server time at which they all burst
		Rise      number, seconds from the ground up
		Shells    { { From: Vector3, To: Vector3, Color: number } }

	Each start is one volley. They overlap and end by themselves, so neither a later one nor stopping the effect
	ends those in the air. Nothing twinkles: every spark comes and goes once, and only their number makes it glitter.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

type Shell = { From: Vector3, To: Vector3, Color: number }
type Look = { [string]: any }

local DOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local STAR = "rbxasset://textures/particles/sparkles_main.dds"

--- Studs from the camera from which a shell isn't worth drawing.
local FARTHEST = 600
--- Shells that late aren't drawn, because they could burst too soon before the next ones.
local LATEST = 0.3
--- Seconds after the burst until the last spark is gone.
local LINGER = 3.6
--- Shells at once that get all of their sparks. With more, each has fewer.
local FULL_SHELLS = 5
local FEWEST = 14
--- Shells of a volley that light up the ground, and those that glow. The glows of a volley come at once and may
--- lie over each other, so more of them would add up to one bright flash.
local LIGHTS = 2
local GLOWS = 3

--- What a device draws of each shell.
type Detail = { Stars: number, Glitter: number, Dust: number, Lights: boolean }
local FULL: Detail = { Stars = 100, Glitter = 45, Dust = 80, Lights = true }
local PHONE: Detail = { Stars = 60, Glitter = 20, Dust = 40, Lights = false }
local LOW: Detail = { Stars = 36, Glitter = 0, Dust = 20, Lights = false }

local rgb = Color3.fromRGB
--- The stars outside and those in the middle.
local COLORS = {
	{ rgb(255, 70, 70), rgb(255, 214, 110) },
	{ rgb(70, 160, 255), rgb(235, 245, 255) },
	{ rgb(255, 190, 60), rgb(255, 95, 60) },
	{ rgb(80, 230, 120), rgb(190, 120, 255) },
	{ rgb(215, 100, 255), rgb(110, 225, 255) },
}

local function keys(...: { number }): NumberSequence
	local points = {}
	for _, point in { ... } do
		table.insert(points, NumberSequenceKeypoint.new(point[1], point[2]))
	end
	return NumberSequence.new(points)
end

--- White at first, then its own colour, and darker in the end.
local function burning(color: Color3): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.15, color),
		ColorSequenceKeypoint.new(0.7, color),
		ColorSequenceKeypoint.new(1, color:Lerp(rgb(90, 40, 20), 0.5)),
	})
end

--- Stars that fly apart and are soon held back by the air, which keeps the shell round.
local function stars(color: Color3, speed: number, size: number): Look
	return {
		Texture = DOT,
		Color = burning(color),
		Size = keys({ 0, size }, { 0.5, size * 0.85 }, { 1, size * 0.35 }),
		Transparency = keys({ 0, 0 }, { 0.6, 0 }, { 1, 1 }),
		Squash = keys({ 0, -1 }, { 0.35, -0.4 }, { 1, 0 }),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Speed = NumberRange.new(speed * 0.94, speed * 1.04),
		Lifetime = NumberRange.new(1.5, 2.1),
		Drag = 2.6,
		Acceleration = Vector3.new(0, -8, 0),
		LightEmission = 0.35,
		Brightness = 1.6,
	}
end

local function glitter(speed: number): Look
	return {
		Texture = STAR,
		Color = ColorSequence.new(rgb(255, 244, 205), rgb(255, 200, 110)),
		Size = keys({ 0, 0 }, { 0.35, 0 }, { 0.55, 1.5 }, { 1, 0.2 }),
		Transparency = keys({ 0, 1 }, { 0.35, 1 }, { 0.5, 0 }, { 1, 1 }),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-60, 60),
		Speed = NumberRange.new(speed * 0.7, speed),
		Lifetime = NumberRange.new(2, LINGER - 0.4),
		Drag = 2.6,
		Acceleration = Vector3.new(0, -9, 0),
		LightEmission = 0.6,
		Brightness = 1.6,
	}
end

local function glow(color: Color3): Look
	return {
		Texture = DOT,
		Color = ColorSequence.new(color),
		Size = NumberSequence.new(40, 62),
		Transparency = keys({ 0, 1 }, { 0.15, 0.55 }, { 1, 1 }),
		Speed = NumberRange.new(0),
		Lifetime = NumberRange.new(0.65),
		LightEmission = 1,
	}
end

--- What the rocket leaves behind, besides its tail.
local SPARKS: Look = {
	Texture = DOT,
	Color = ColorSequence.new(rgb(255, 240, 200), rgb(255, 150, 60)),
	Size = NumberSequence.new(0.9, 0.2),
	Transparency = NumberSequence.new(0, 1),
	Speed = NumberRange.new(1, 5),
	Lifetime = NumberRange.new(0.35, 0.7),
	Acceleration = Vector3.new(0, -8, 0),
	LightEmission = 0.4,
	Brightness = 1.6,
}

--- By day, light that is only added can't be seen in front of the sky. Everything is solid then, larger and in
--- a deeper colour.
local function forDaylight(look: Look): Look
	local solid = table.clone(look)
	local sizes = {}
	for _, point in (look.Size :: NumberSequence).Keypoints do
		table.insert(sizes, NumberSequenceKeypoint.new(point.Time, point.Value * 1.6))
	end
	local colors = {}
	for _, point in (look.Color :: ColorSequence).Keypoints do
		local hue, saturation, value = point.Value:ToHSV()
		local color = Color3.fromHSV(hue, math.min(1, saturation * 1.3), value * 0.92)
		table.insert(colors, ColorSequenceKeypoint.new(point.Time, color))
	end
	solid.Size, solid.Color = NumberSequence.new(sizes), ColorSequence.new(colors)
	solid.LightEmission, solid.Brightness = 0, 1
	return solid
end

local function getDetail(): Detail
	if Device.LowQuality:get() then
		return LOW
	end
	return if Device.Compact:get() or Device.Input:get() == "touch" then PHONE else FULL
end

return function(params: { [string]: any }): () -> ()
	local wait: number = params.At - Workspace:GetServerTimeNow()
	local eye = Workspace.CurrentCamera.CFrame.Position
	local shells: { Shell } = {}
	for _, shell: Shell in params.Shells do
		if (shell.To - eye).Magnitude < FARTHEST then
			table.insert(shells, shell)
		end
	end
	if #shells == 0 or wait < -LATEST then
		return function() end
	end

	local detail = getDetail()
	local reduced = Motion.Reduced:get()
	local isDay = Lighting.ClockTime > 6 and Lighting.ClockTime < 18
	local hasGlow = not isDay and not reduced
	local share = math.min(1, FULL_SHELLS / #shells)
	local starCount = math.max(FEWEST, math.floor(detail.Stars * share))
	local glitterCount = if reduced then 0 else math.floor(detail.Glitter * share)

	local scope = Scope.new()
	local folder: Folder = New(scope, "Folder", { Name = "KeystoneFireworks" })
	local rockets: { { Part: Part, Shell: Shell } } = {}
	local bursts: { () -> () } = {}
	for index, shell in shells do
		local rocket: Part = New(scope, "Part", {
			Name = "Shell",
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Transparency = 1,
			Size = Vector3.one,
			Position = shell.From,
			Parent = folder,
		})
		table.insert(rockets, { Part = rocket, Shell = shell })
		local function newEmitter(look: Look): ParticleEmitter
			return New(scope, "ParticleEmitter", {
				-- Evenly in every direction, away from the middle.
				Shape = Enum.ParticleEmitterShape.Sphere,
				ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
				LightInfluence = 0,
				Rate = 0,
				Parent = rocket,
			}, nil, if isDay then forDaylight(look) else look)
		end

		local colors = COLORS[shell.Color % #COLORS + 1]
		local dust = newEmitter(SPARKS)
		dust.Rate = if reduced then 0 else detail.Dust * share
		local tail: Trail = New(scope, "Trail", {
			Color = ColorSequence.new(rgb(255, 236, 190), rgb(255, 140, 50)),
			Transparency = NumberSequence.new(0, 1),
			WidthScale = NumberSequence.new(1, 0),
			Lifetime = 0.45,
			LightEmission = if isDay then 0 else 0.5,
			LightInfluence = 0,
			FaceCamera = true,
			Attachment0 = New(scope, "Attachment", { Position = Vector3.new(-0.2, 0, 0), Parent = rocket }),
			Attachment1 = New(scope, "Attachment", { Position = Vector3.new(0.2, 0, 0), Parent = rocket }),
			Parent = rocket,
		})
		local outer = newEmitter(stars(colors[1], 27, 2.1))
		local inner = newEmitter(stars(colors[2], 13, 1.7))
		local sparks = newEmitter(glitter(27))
		local flash = if hasGlow and index <= GLOWS then newEmitter(glow(colors[1])) else nil
		local light: PointLight? = if detail.Lights
				and hasGlow
				and index <= LIGHTS
			then New(scope, "PointLight", {
				Color = colors[1],
				Range = 60,
				Brightness = 0,
				Parent = rocket,
			})
			else nil
		table.insert(bursts, function()
			dust.Enabled = false
			tail.Enabled = false
			rocket.Position = shell.To
			outer:Emit(starCount)
			inner:Emit(starCount // 3)
			sparks:Emit(glitterCount)
			if flash then
				flash:Emit(1)
			end
			if light then
				light.Brightness = 3
				TweenService:Create(light, TweenInfo.new(0.65), { Brightness = 0 }):Play()
			end
		end)
	end
	folder.Parent = Workspace

	local rise: number = params.Rise
	local climb: RBXScriptConnection
	climb = scope:Connect(RunService.PreRender, function()
		local left = params.At - Workspace:GetServerTimeNow()
		if left > 0 then
			-- Fast at first, and almost standing still at the top.
			local rest = math.clamp(left / rise, 0, 1) ^ 2
			for _, rocket in rockets do
				rocket.Part.Position = rocket.Shell.To:Lerp(rocket.Shell.From, rest)
			end
			return
		end
		climb:Disconnect()
		for _, burst in bursts do
			burst()
		end
		scope:Delay(LINGER, function()
			scope:Destroy()
		end)
	end)
	return function() end
end
