--!strict
--[[
	Draws the lights and the confetti of a disco or party. Server/Services/Party.luau says where.

		Places      { Vector3 }, middles of the balls
		Began       number, server time at which it started, so that everyone sees the same turn
		Confetti    boolean, for a party
		Music       boolean

	Every light keeps its colour and brightness and only moves, slowly enough that no spot gets brighter or
	darker more than three times a second. Beams near the camera fade away: they always turn their broad side to
	it, so one that it is in would fill the picture. With reduced motion nothing turns. Neither does it while there are
	fireworks or a nuke, whose flashes would be too many together with the beams that pass.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local EffectRunner = require(Client.EffectRunner)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)

local DOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local STAR = "rbxasset://textures/particles/sparkles_main.dds"
local PAPER = "rbxasset://textures/particles/SquareParticle.png"

local COLORS = {
	Color3.fromRGB(255, 70, 80),
	Color3.fromRGB(255, 195, 50),
	Color3.fromRGB(60, 225, 120),
	Color3.fromRGB(60, 140, 255),
	Color3.fromRGB(205, 85, 255),
}
--- Every beam that passes is two changes of brightness, and there may be 3 per second. A look through the beams
--- meets each of them twice per turn, in front and at the back.
local TURNS_PER_SECOND = 3 / (4 * #COLORS)
--- Shows that flash and don't wait for others, and the seconds in which the turning stops for them. Nothing in them
--- flashes that early.
local FLASHING = { "Fireworks", "Nuke" }
local STOPPING = 1
--- How far down the lights point, in degrees, and how long their beams are.
local TILT = 55
local LENGTH = 17
--- Thin beams that go up into the open sky.
local SKY_TILT = -42
local SKY_LENGTH = 45
--- How close the edge of a beam is to the camera when it is gone, and when it starts to fade.
local GONE = 3
local FADING = 13
--- Steps in which beams fade, so that few of them change in a frame.
local STEPS = 16
--- The space that confetti and glitter fill, as wide as the light reaches.
local FLOOR = 38
--- Seconds that confetti falls.
local FALL_SECONDS = 3.6
--- Studs from the camera from which a ball has no particles, and no light on the ground.
local PARTICLES_DISTANCE = 130
local LIGHTS_DISTANCE = 220
--- The same for its music, and seconds in which it fades.
local MUSIC_NEAR, MUSIC_FAR = 60, 160
local MUSIC_FADE = 1

--- What a device draws at each ball. Confetti and glitter are per second and colour.
type Detail = { Lights: number, SkyBeams: boolean, Confetti: number, Glitter: number }
local FULL: Detail = { Lights = 5, SkyBeams = true, Confetti = 14, Glitter = 4 }
local PHONE: Detail = { Lights = 3, SkyBeams = false, Confetti = 7, Glitter = 2 }
local LOW: Detail = { Lights = 2, SkyBeams = false, Confetti = 3, Glitter = 0 }

type Shaft = {
	Beam: Beam,
	--- Transparency at both ends when the camera is far away.
	Near: number,
	Far: number,
	--- Where it goes from the middle of the ball, before it turns.
	Along: Vector3,
	Length: number,
	Radius: number,
	Step: number,
}
type Ball = {
	Part: Part,
	Shafts: { Shaft },
	Lights: { Light },
	Emitters: { ParticleEmitter },
	--- Whether these are on, or nil before the first frame.
	IsLit: boolean?,
	HasParticles: boolean?,
}

local function getDetail(): Detail
	if Device.LowQuality:get() then
		return LOW
	end
	return if Device.Compact:get() or Device.Input:get() == "touch" then PHONE else FULL
end

--- Neither pops up nor vanishes at once.
local function fading(transparency: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, transparency),
		NumberSequenceKeypoint.new(0.6, transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
end

--- Flat pieces of paper that seem to turn over while they fall.
local TURNING = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.2, 0.9),
	NumberSequenceKeypoint.new(0.4, 0),
	NumberSequenceKeypoint.new(0.6, 0.9),
	NumberSequenceKeypoint.new(0.8, 0),
	NumberSequenceKeypoint.new(1, 0.9),
})

local function newBall(scope: Scope.Scope, parent: Instance, place: Vector3, confetti: boolean): Ball
	local detail = getDetail()
	local isNight = Lighting.ClockTime < 6 or Lighting.ClockTime > 18
	local function newPart(name: string, size: Vector3, position: Vector3, properties: New.Properties): Part
		return New(scope, "Part", {
			Name = name,
			Size = size,
			Position = position,
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Parent = parent,
		}, nil, properties)
	end
	local part = newPart("Ball", Vector3.one * 2.4, place, {
		Shape = Enum.PartType.Ball,
		-- There is nothing to mirror at night, so it glows a little.
		Color = if isNight then Color3.fromRGB(105, 112, 135) else Color3.fromRGB(205, 210, 222),
		Material = if isNight then Enum.Material.Neon else Enum.Material.Foil,
		Reflectance = 0.35,
	})
	local ball: Ball = { Part = part, Shafts = {}, Lights = {}, Emitters = {} }

	--- A beam from the middle of the ball. Both ends are soft with a texture, or the far one without.
	local function addShaft(
		turn: CFrame,
		color: Color3,
		length: number,
		widths: { number },
		transparency: { number },
		texture: string?
	)
		local beam: Beam = New(scope, "Beam", {
			Color = ColorSequence.new(color),
			LightEmission = if isNight then 1 else 0.5,
			LightInfluence = 0,
			FaceCamera = true,
			Segments = 1,
			Width0 = widths[1],
			Width1 = widths[2],
			Attachment0 = New(scope, "Attachment", { CFrame = turn, Parent = part }),
			Attachment1 = New(
				scope,
				"Attachment",
				{ CFrame = turn * CFrame.new(0, 0, -length), Parent = part }
			),
			Parent = part,
		})
		if texture then
			beam.Texture = texture
			beam.TextureMode = Enum.TextureMode.Stretch
			beam.TextureLength = 1
			beam.TextureSpeed = 0
		end
		table.insert(ball.Shafts, {
			Beam = beam,
			Near = transparency[1],
			Far = transparency[2],
			Along = turn.LookVector,
			Length = length,
			Radius = widths[2] / 2,
			Step = -1,
		})
	end

	for index, color in COLORS do
		local around = CFrame.Angles(0, index / #COLORS * 2 * math.pi, 0)
		local turn = around * CFrame.Angles(-math.rad(TILT), 0, 0)
		addShaft(turn, color, LENGTH, { 0.25, 2 }, { if isNight then 0.45 else 0.3, 1 })
		addShaft(turn, color, LENGTH * 1.15, { 1, 9 }, { 0.45, 0.45 }, DOT)
		if index <= detail.Lights then
			local lamp: Attachment = New(scope, "Attachment", { CFrame = turn, Parent = part })
			local light: SpotLight = New(scope, "SpotLight", {
				Color = color,
				Face = Enum.NormalId.Front,
				Angle = 44,
				Range = 45,
				Brightness = 6,
				Parent = lamp,
			})
			table.insert(ball.Lights, light)
		end
	end
	if detail.SkyBeams and not Workspace:Raycast(place, Vector3.yAxis * SKY_LENGTH) then
		for index, color in COLORS do
			local around = CFrame.Angles(0, (index + 0.5) / #COLORS * 2 * math.pi, 0)
			local turn = around * CFrame.Angles(-math.rad(SKY_TILT), 0, 0)
			addShaft(turn, color, SKY_LENGTH, { 0.3, 3 }, { 0.7, 1 })
		end
	end

	local function addEmitter(from: Instance, rate: number, properties: New.Properties)
		if rate > 0 then
			local emitter = New(
				scope,
				"ParticleEmitter",
				{ Rate = rate, Enabled = false, Parent = from },
				nil,
				properties
			)
			table.insert(ball.Emitters, emitter)
		end
	end
	addEmitter(part, detail.Glitter * 2, {
		-- Glints on the ball.
		Texture = STAR,
		Shape = Enum.ParticleEmitterShape.Sphere,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		Speed = NumberRange.new(0),
		Lifetime = NumberRange.new(0.7, 1),
		Size = NumberSequence.new(2),
		Transparency = fading(0),
		LightEmission = 1,
		LightInfluence = 0,
		ZOffset = 0.5,
	})
	local air = newPart("Air", Vector3.new(FLOOR, 12, FLOOR), place - Vector3.yAxis * 7, { Transparency = 1 })
	local top = newPart("Top", Vector3.new(FLOOR * 0.8, 1, FLOOR * 0.8), place, { Transparency = 1 })
	for _, color in COLORS do
		addEmitter(air, detail.Glitter, {
			Texture = STAR,
			Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.35)),
			Speed = NumberRange.new(0.5, 1.5),
			Lifetime = NumberRange.new(2, 3),
			Size = NumberSequence.new(0.8),
			Transparency = fading(0.1),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-40, 40),
			LightEmission = if isNight then 0.8 else 0.3,
			LightInfluence = 0,
		})
		addEmitter(top, if confetti then detail.Confetti else 0, {
			Texture = PAPER,
			Color = ColorSequence.new(color),
			LightInfluence = 0.3,
			EmissionDirection = Enum.NormalId.Bottom,
			Speed = NumberRange.new(0, 3),
			SpreadAngle = Vector2.new(60, 60),
			Lifetime = NumberRange.new(FALL_SECONDS * 0.85, FALL_SECONDS),
			Drag = 1.5,
			Acceleration = Vector3.new(0, -5, 0),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.45, 0.12),
				NumberSequenceKeypoint.new(1, 0.45, 0.12),
			}),
			Squash = TURNING,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-120, 120),
		})
	end
	return ball
end

--- Fades the beams that are close to the camera.
local function fadeShafts(ball: Ball, camera: Vector3)
	local eye = ball.Part.CFrame:PointToObjectSpace(camera)
	for _, shaft in ball.Shafts do
		local along = math.clamp(eye:Dot(shaft.Along), 0, shaft.Length)
		local gap = (eye - shaft.Along * along).Magnitude - shaft.Radius * along / shaft.Length
		local step = math.floor(math.clamp((gap - GONE) / (FADING - GONE), 0, 1) * STEPS)
		if step ~= shaft.Step then
			shaft.Step = step
			local rest = step / STEPS
			shaft.Beam.Enabled = step > 0
			shaft.Beam.Transparency =
				NumberSequence.new(1 - (1 - shaft.Near) * rest, 1 - (1 - shaft.Far) * rest)
		end
	end
end

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local folder: Folder = New(scope, "Folder", { Name = "KeystoneDisco" })
	local balls: { Ball } = {}
	for _, place in params.Places do
		table.insert(balls, newBall(scope, folder, place, params.Confetti))
	end

	local function getNearest(): (Vector3?, number)
		local camera = Workspace.CurrentCamera.CFrame.Position
		local nearest: Vector3?, least = nil, math.huge
		for _, place: Vector3 in params.Places do
			local distance = (camera - place).Magnitude
			if distance < least then
				nearest, least = place, distance
			end
		end
		return nearest, least
	end
	local place = getNearest()
	if params.Confetti and place then
		scope:Add(Sounds.Play("Confetti", {
			Place = place,
			Delay = params.Began - Workspace:GetServerTimeNow(),
		}))
	end
	local music: Sounds.Loop? = nil
	--- Only those who are there hear it, and not while staff play something else. It isn't loaded before.
	local function updateMusic()
		local _, distance = getNearest()
		local share = math.clamp((MUSIC_FAR - distance) / (MUSIC_FAR - MUSIC_NEAR), 0, 1)
		if SoundService:FindFirstChild(Disguise.Get("KeystoneMusic")) then
			share = 0
		end
		if music then
			music.Set({ Volume = share }, MUSIC_FADE)
		elseif share > 0 then
			local made = Sounds.Loop(
				if params.Confetti then "PartyMusic" else "DiscoMusic",
				{ Volume = share, Fade = MUSIC_FADE }
			)
			music = made
			scope:Add(function()
				made.Stop(MUSIC_FADE)
			end)
		end
	end

	local function isFlashing(): boolean
		for _, name in FLASHING do
			if EffectRunner.IsRunning(name) then
				return true
			end
		end
		return false
	end
	--- How fast it turns, from 0 to 1, and the seconds of turning that were left out so far. Those stay left out, so
	--- that it never jumps or hurries.
	local speed, missed = if isFlashing() then 0 else 1, 0
	local last = Workspace:GetServerTimeNow()

	local function update()
		if params.Music then
			updateMusic()
		end
		local camera = Workspace.CurrentCamera.CFrame.Position
		local now = Workspace:GetServerTimeNow()
		local passed = math.max(now - last, 0)
		last = now
		local change = passed / STOPPING
		speed = math.clamp(speed + (if isFlashing() then -change else change), 0, 1)
		missed += passed * (1 - speed)
		local turns = (now - params.Began - missed) * TURNS_PER_SECOND % 1
		local turn = CFrame.Angles(0, if Motion.Reduced:get() then 0 else turns * 2 * math.pi, 0)
		for _, ball in balls do
			local part = ball.Part
			local distance = (camera - part.Position).Magnitude
			local hasParticles, isLit = distance < PARTICLES_DISTANCE, distance < LIGHTS_DISTANCE
			if hasParticles ~= ball.HasParticles then
				ball.HasParticles = hasParticles
				for _, emitter in ball.Emitters do
					emitter.Enabled = hasParticles
				end
			end
			if isLit ~= ball.IsLit then
				ball.IsLit = isLit
				for _, light in ball.Lights do
					light.Enabled = isLit
				end
			end
			if isLit then
				part.CFrame = CFrame.new(part.Position) * turn
			end
			fadeShafts(ball, camera)
		end
	end
	update()
	folder.Parent = Workspace
	scope:Connect(RunService.PreRender, update)
	return function()
		scope:Destroy()
	end
end
