--!strict
--[[
	Light, haze, falling ash and the shaking of the camera.

	Nothing here may outlast the nuke, whatever commands and the game do meanwhile. Most of it are effects of
	our own in the camera. Haze and clouds belong to the game: they are bent from the value they really have,
	which is read again every time, so changes made meanwhile are kept, and restored in the end.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Cloud = require(script.Parent.Cloud)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.NukeTimeline)

local smooth = Timeline.smooth
local point = NumberSequenceKeypoint.new

local UNDO = "KeystoneNukeUnshake"
local SHAKE = "KeystoneNukeShake"
--- Smallest change of haze that is worth setting.
local BEND_STEP = 0.01
--- Studs that a lamp reaches, the most that the engine allows, and how far one can be from the camera.
local LAMP_RANGE, LAMP_REACH = 120, 75

type Update = (t: number, camera: Camera) -> ()
type Bend = { Property: string, Change: (real: any, amount: number) -> any }

local AIR: { Bend } = {
	{
		Property = "Density",
		Change = function(real: number, amount)
			return math.min(real + 0.05 * amount, 1)
		end,
	},
	{
		Property = "Haze",
		Change = function(real: number, amount)
			return math.min(real + 1.4 * amount, 10)
		end,
	},
	{
		Property = "Color",
		Change = function(real: Color3, amount)
			return real:Lerp(Look.HAZE, 0.8 * amount)
		end,
	},
	{
		Property = "Decay",
		Change = function(real: Color3, amount)
			return real:Lerp(Look.DECAY, 0.8 * amount)
		end,
	},
}
local CLOUDS: { Bend } = {
	{
		Property = "Color",
		Change = function(real: Color3, amount)
			return real:Lerp(Look.SMOG, 0.7 * amount)
		end,
	},
}

--- Whether an effect of Keystone is on for this player.
local function hasEffect(name: string): boolean
	return Players.LocalPlayer:GetAttribute(`Keystone_{name}`) == true
end

--- Bends properties of something that isn't ours. Returns what sets the amount, and what ends it.
local function bend(instance: Instance, bends: { Bend }): ((amount: number) -> (), () -> ())
	local target = instance :: any
	--- The value that the game wants, and what we made of it.
	local real: { [string]: any } = {}
	local mine: { [string]: any } = {}
	--- Someone else has written to it when it isn't what we left there.
	local function read(property: string)
		local now = target[property]
		if real[property] == nil or now ~= mine[property] then
			real[property] = now
			mine[property] = now
			return true
		end
		return false
	end
	local last = 0
	return function(amount)
		local moved = math.abs(amount - last) >= BEND_STEP or (amount == 0 and last ~= 0)
		if moved then
			last = amount
		end
		for _, one in bends do
			if read(one.Property) or moved then
				target[one.Property] = one.Change(real[one.Property], last)
				-- What the engine made of it, which can be rounded.
				mine[one.Property] = target[one.Property]
			end
		end
	end, function()
		for _, one in bends do
			read(one.Property)
			target[one.Property] = real[one.Property]
		end
	end
end

--- Darkens the game's own haze and clouds. Adding an Atmosphere would hide its fog, so without one there is
--- none. Fullbright holds the same property, so this keeps out of its way.
local function haze(scope: Scope.Scope, stage: Stage.Stage): Update
	local bent: { [Instance]: { Set: (amount: number) -> (), Finish: () -> () } } = {}
	local ended = hasEffect("Fullbright")

	local function watch(instance: Instance?, bends: { Bend })
		if instance and not bent[instance] and not ended then
			local set, finish = bend(instance, bends)
			bent[instance] = { Set = set, Finish = finish }
		end
	end
	local function finish()
		ended = true
		for _, one in bent do
			one.Finish()
		end
		table.clear(bent)
	end
	watch(Lighting:FindFirstChildOfClass("Atmosphere"), AIR)
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	watch(terrain and terrain:FindFirstChildOfClass("Clouds"), CLOUDS)
	-- Commands about fog take an atmosphere out and put it back. The client can get a new one then.
	scope:Connect(Lighting.ChildAdded, function(child)
		if child:IsA("Atmosphere") then
			watch(child, AIR)
		end
	end)
	-- The attribute changes before Fullbright starts, so it finds the real values.
	scope:Connect(Players.LocalPlayer:GetAttributeChangedSignal("Keystone_Fullbright"), finish)
	scope:Add(finish)

	return function(t)
		local amount = Timeline.gloom(t) * (1 - 0.7 * stage.Night)
		for _, one in bent do
			one.Set(amount)
		end
	end
end

--- Shakes the camera when the front arrives. It comes after the camera scripts and is taken out again before
--- they run, or it would add up.
local function shaking(scope: Scope.Scope, stage: Stage.Stage): Update
	local R = stage.Radius
	local shaken: CFrame? = nil
	local steady = CFrame.identity
	local time = -math.huge
	local function undo()
		local camera = Workspace.CurrentCamera
		if shaken and camera and camera.CFrame == shaken then
			camera.CFrame = steady
		end
		shaken = nil
	end
	RunService:BindToRenderStep(UNDO, Enum.RenderPriority.Camera.Value - 10, undo)
	RunService:BindToRenderStep(SHAKE, Enum.RenderPriority.Camera.Value + 10, function()
		local camera = Workspace.CurrentCamera
		if not camera or time < 0 or stage.Reduced or hasEffect("Freecam") then
			return
		end
		local strength = Timeline.shake(time, (camera.CFrame.Position - stage.Origin).Magnitude, R)
		if strength < 0.004 then
			return
		end
		local function rattle(seed: number): number
			return math.noise(seed, time * 7) + 0.5 * math.noise(seed + 40, time * 13)
		end
		steady = camera.CFrame
		camera.CFrame = steady
			* CFrame.new(Vector3.new(rattle(1), 1.3 * rattle(2), 0) * strength)
			* CFrame.Angles(math.rad(1.9 * strength * rattle(3)), 0, math.rad(1.6 * strength * rattle(4)))
		shaken = camera.CFrame
	end)
	scope:Add(function()
		RunService:UnbindFromRenderStep(UNDO)
		RunService:UnbindFromRenderStep(SHAKE)
		undo()
	end)
	return function(t)
		time = t
	end
end

return function(scope: Scope.Scope, stage: Stage.Stage): Update
	local R, tier, base = stage.Radius, stage.Tier, stage.Base
	local updates: { Update } = {}

	-- Lamps. The engine lets no light reach farther than this, while the fire lights up the whole place. So the
	-- first lamp stays between the fire and the camera, and lights what this player sees from the side of the fire.
	-- The others are at the fire.
	local lamps: { { Attachment: Attachment, Light: PointLight, Out: Vector3 } } = {}
	for index = 1, tier.Lights do
		local attachment: Attachment = New(scope, "Attachment", { Name = "Lamp", Parent = base })
		local angle = index / math.max(tier.Lights - 1, 1) * 2 * math.pi
		lamps[index] = {
			Attachment = attachment,
			Out = if index == 1 or tier.Lights == 2
				then Vector3.zero
				else Vector3.new(math.cos(angle), 0, math.sin(angle)) * 1.5 * R,
			Light = New(scope, "PointLight", {
				Range = LAMP_RANGE,
				Brightness = 0,
				Shadows = false,
				Enabled = false,
				Parent = attachment,
			}),
		}
	end
	table.insert(updates, function(t: number, camera: Camera)
		local glow = Timeline.glow(t) * smooth(0, if stage.Reduced then 0.5 else 0.06, t)
		local fire = Vector3.new(0, math.min(Timeline.capHeight(t, R), 1.6 * R), 0)
		local toEye = (camera.CFrame.Position :: Vector3) - stage.Origin - fire
		local distance = math.max(toEye.Magnitude, 1)
		-- Higher up on the way, or it would be right in front of what stands there.
		local along = math.max(distance - LAMP_REACH, 0)
		local before = fire
			+ toEye * (along / distance)
			+ Vector3.new(0, 0.2 * math.min(along, LAMP_REACH), 0)
		for index, lamp in lamps do
			lamp.Light.Enabled = glow > 0.02
			if glow > 0.02 then
				lamp.Light.Brightness = 1.2 * glow * if index == 1 then math.min(1, 7 * R / distance) else 1
				lamp.Light.Color = Look.fire(math.clamp(Look.heat(t) + 0.1, 0.3, 1))
				lamp.Attachment.Position = if index == 1 then before else fire + lamp.Out
			end
		end
	end)

	-- Our own effects sit in the camera, where only this player sees them and commands don't look.
	-- They end with it, so a new camera gets new ones.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local bloom: BloomEffect? = nil
	local seenBy: Camera? = nil
	table.insert(updates, function(t: number, camera: Camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneNuke", Parent = camera })
			if tier.Bloom then
				bloom = New(lens, "BloomEffect", {
					Name = "KeystoneNuke",
					Intensity = 0,
					Size = 32,
					Threshold = 0.95,
					Parent = camera,
				})
			end
		end
		local offset = stage.Origin
			+ Vector3.new(0, Timeline.capHeight(math.max(t, 0), R), 0)
			- camera.CFrame.Position
		local distance = math.max(offset.Magnitude, 1)
		local ahead = math.max(camera.CFrame.LookVector:Dot(offset / distance), 0)
		local near = math.min(1, math.sqrt(12 * R / distance))
		local flash = Timeline.flash(t, stage.Reduced) * (0.55 + 0.45 * ahead) * near
		local glow = Timeline.glow(t) / 8 * near * smooth(0, if stage.Reduced then 0.6 else 0.1, t)
		local gloom = Timeline.gloom(t) * near
		-- A night is dark enough already.
		local day = 1 - stage.Night
		grade.Brightness = (if stage.Reduced then 0.12 else 0.5) * flash - 0.03 * day * gloom
		grade.Contrast = 0.08 * day * gloom
		grade.Saturation = -0.2 * gloom
		-- Inside there is nothing to see but dust.
		local dusty = 0.85 * gloom * Cloud.inside(stage, camera.CFrame.Position)
		grade.TintColor = Look.WHITE
			:Lerp(Look.WARM, math.min(glow * 1.15, 1))
			:Lerp(Look.GLOOM, gloom)
			:Lerp(Look.INSIDE, dusty)
		if bloom then
			bloom.Intensity = 0.9 * glow
		end
	end)

	if tier.Air then
		table.insert(updates, haze(scope, stage))
	end
	-- In VR the view has to stay with the head.
	if not stage.Reduced and not UserInputService.VREnabled then
		table.insert(updates, shaking(scope, stage))
	end

	-- In the stem the puffs give way to the camera. Slow dust around it takes their place.
	local room: Part = New(scope, "Part", {
		Name = "Dust",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		Transparency = 1,
		Size = Vector3.new(50, 16, 50),
		Position = stage.Origin,
		Parent = base,
	})
	local dust: ParticleEmitter = New(scope, "ParticleEmitter", {
		Texture = Look.SOFT,
		Rate = tier.Dust / 5,
		Lifetime = NumberRange.new(4, 6),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-8, 8),
		Size = NumberSequence.new({ point(0, 16, 3), point(1, 26, 4) }),
		Transparency = NumberSequence.new({ point(0, 1), point(0.3, 0.1), point(0.7, 0.1), point(1, 1) }),
		LightInfluence = 0.9,
		Enabled = false,
		Parent = room,
	})
	local nextDust = 0
	table.insert(updates, function(t: number, camera: Camera)
		local eye = camera.CFrame.Position
		dust.Enabled = t > 1.5
			and t < 26
			and Cloud.inside(stage, eye) > 0.3
			and eye.Y - stage.Origin.Y < Cloud.stemTop(t, R)
		if dust.Enabled then
			room.Position = eye + camera.CFrame.LookVector * Vector3.new(1, 0, 1) * 22
			if t >= nextDust then
				nextDust = t + 0.5
				dust.Color = Look.blend(Look.dust(t))
			end
		end
	end)

	-- Ash around the camera.
	if not stage.Reduced then
		local flakes: Part = New(scope, "Part", {
			Name = "Ash",
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Transparency = 1,
			Size = Vector3.new(70, 1, 70),
			Position = stage.Origin,
			Parent = base,
		})
		local ash: ParticleEmitter = New(scope, "ParticleEmitter", {
			Texture = Look.GLOW,
			EmissionDirection = Enum.NormalId.Bottom,
			Rate = tier.Ash,
			Lifetime = NumberRange.new(7, 9),
			Speed = NumberRange.new(3, 5),
			SpreadAngle = Vector2.new(20, 20),
			Acceleration = stage.Downwind * 0.6 + Vector3.new(0, -1.2, 0),
			Drag = 0.4,
			Size = NumberSequence.new({ point(0, 0.3, 0.12), point(1, 0.3, 0.12) }),
			Squash = NumberSequence.new(-0.4),
			RotSpeed = NumberRange.new(-60, 60),
			Rotation = NumberRange.new(0, 360),
			Color = Look.blend(Look.ASH),
			Transparency = NumberSequence.new({
				point(0, 1),
				point(0.1, 0.15),
				point(0.85, 0.2),
				point(1, 1),
			}),
			LightInfluence = 1,
			Enabled = false,
			Parent = flakes,
		})
		table.insert(updates, function(t: number, camera: Camera)
			local eye = camera.CFrame.Position
			ash.Enabled = not stage.Reduced and t > 9 and t < 28 and (eye - stage.Origin).Magnitude < 8 * R
			if ash.Enabled then
				local forward = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
				flakes.Position = eye + Vector3.new(0, 22, 0) + forward * 22
			end
		end)
	end

	return function(t, camera)
		for _, update in updates do
			update(t, camera)
		end
	end
end
