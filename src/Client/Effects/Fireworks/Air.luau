--!strict
--[[
	What the shells do to everything around them: smoke that later ones light up, a glow in the sky, light on the
	ground and on people, and a camera that shines over the edges of what is bright.

	Every burst counts with a brightness that comes up in a moment and goes down slowly. They are added up, and the
	sum follows even more slowly. So a quick row of bursts gives one long light and doesn't flicker.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kinds = require(script.Parent.Kinds)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Show = require(Client.Parent.Shared.FireworksShow)
local Stage = require(script.Parent.Stage)

--- Seconds in which a burst gets bright.
local ATTACK = 0.16
--- How fast the light follows, per second, when it gets brighter and darker.
local UP, DOWN = 5, 1.3
--- The same for what goes out because the player asked for less motion, and what is too dark to be seen.
local CALM_DOWN, DARK = 4, 0.02
--- The farthest that the engine lets a light reach, and how far ours is from the camera.
local LAMP_RANGE, LAMP_AWAY = 120, 55
local LAMP_BRIGHTNESS = 1.1
--- Studs from the mortars up to which it is that bright. Farther away the sky lights up less and less.
local LAMP_NEAR = 300
--- Height of the one over the mortars.
local FIELD_HEIGHT = 60
--- Seconds between two changes of the colour of smoke, and the smallest one that is worth it.
local SMOKE_STEP, SMOKE_CHANGE = 0.1, 0.03
--- Largest glow in studs, and as a part of the way from the camera to it.
local LARGEST, WIDEST = 180, 0.6
local BLOOM = 0.9
--- Shells from this radius on always leave smoke.
local LARGE = 60

--- Studs of the flash and of the smoke of a mortar, and seconds between two of them.
local MUZZLE, MUZZLE_SMOKE, MUZZLE_GAP = 7, 13, 0.1

type Glow = { Position: Vector3, Color: Color3, At: number, Strength: number, Seconds: number, Size: number }
type Cloud = {
	Attachment: Attachment,
	Emitter: ParticleEmitter,
	Position: Vector3,
	Until: number,
	Level: Vector3,
}

local Air = {}
Air.__index = Air

function Air.new(scope: Scope.Scope, stage: Stage.Stage)
	local self = setmetatable({
		Scope = scope,
		Stage = stage,
		Glows = {} :: { Glow },
		Clouds = {} :: { Cloud },
		NextCloud = 1,
		NextStep = 0,
		--- What the lamps show, as colour times brightness.
		Level = Vector3.zero,
		Lamps = {} :: { PointLight },
		Halos = scope:Child(),
		HaloCount = 0,
		Lens = scope:Child(),
		Bloom = nil :: BloomEffect?,
		SeenBy = nil :: Camera?,
		--- How much the camera shines now.
		Shine = 0,
		--- The place of whatever leaves the ground, its flash and its smoke.
		Muzzle = nil :: { Attachment: Attachment, Flash: ParticleEmitter, Smoke: ParticleEmitter }?,
		LastLaunch = -math.huge,
		--- How clear smoke was before it faded.
		Clear = {} :: { [ParticleEmitter]: NumberSequence },
	}, Air)
	return self
end

--- As many lamps as this device may have now, or none.
local function countLamps(self: any, wanted: number)
	local lamps: { PointLight } = self.Lamps
	while #lamps < wanted do
		local attachment = New(self.Scope, "Attachment", {
			Name = "Lamp",
			Position = Vector3.new(0, FIELD_HEIGHT, 0),
			Parent = self.Stage.Base,
		})
		table.insert(
			lamps,
			New(self.Scope, "PointLight", {
				Range = LAMP_RANGE,
				Brightness = 0,
				Shadows = false,
				Enabled = false,
				Parent = attachment,
			})
		)
	end
	while #lamps > wanted do
		local lamp = table.remove(lamps) :: PointLight
		(lamp.Parent :: Attachment):Destroy()
	end
end

--- Something leaves the ground at a place: a small flash, and smoke that stays there for a while.
function Air.Launch(self: any, t: number, position: Vector3)
	local stage: Stage.Stage = self.Stage
	if stage.Reduced or stage.Tier.Clouds < 5 or t - self.LastLaunch < MUZZLE_GAP then
		return
	end
	self.LastLaunch = t
	local muzzle = self.Muzzle
	if not muzzle then
		local attachment = New(self.Scope, "Attachment", { Name = "Mortar", Parent = stage.Base })
		muzzle = {
			Attachment = attachment,
			Flash = New(self.Scope, "ParticleEmitter", {
				Texture = Look.GLOW,
				Color = Look.plain(Look.SPARK),
				Size = Look.keys({ 0, MUZZLE }, { 1, MUZZLE * 1.4 }),
				Transparency = Look.keys({ 0, 0.2 }, { 1, 1 }),
				Rate = 0,
				Speed = NumberRange.new(4),
				Lifetime = NumberRange.new(0.18),
				LightInfluence = 0,
				Parent = attachment,
			}),
			Smoke = New(self.Scope, "ParticleEmitter", {
				Texture = Look.SMOKE,
				Size = Look.keys({ 0, 0.3 * MUZZLE_SMOKE }, { 1, 1.5 * MUZZLE_SMOKE, 0.4 * MUZZLE_SMOKE }),
				Transparency = Look.keys({ 0, 0.5 }, { 0.4, 0.75 }, { 1, 1 }),
				Rate = 0,
				Speed = NumberRange.new(5, 16),
				SpreadAngle = Vector2.new(20, 20),
				Drag = 1.6,
				Rotation = NumberRange.new(0, 360),
				RotSpeed = NumberRange.new(-10, 10),
				Lifetime = NumberRange.new(2, 3.5),
				LightInfluence = 0,
				Parent = attachment,
			}),
		}
		self.Muzzle = muzzle
	end
	muzzle.Attachment.WorldPosition = position
	muzzle.Flash.LightEmission = if stage.IsDay then 0 else 1
	muzzle.Flash:Emit(1)
	muzzle.Smoke.Acceleration = stage.Wind * 0.5
	muzzle.Smoke.LightInfluence = if stage.IsDay then 0.5 else 0
	muzzle.Smoke.Color = Look.plain(if stage.IsDay then Look.PALE else Look.WARM)
	muzzle.Smoke:Emit(2)
end

--- Smoke that stays behind at a place.
local function puff(self: any, t: number, position: Vector3, size: number, amount: number)
	local stage: Stage.Stage = self.Stage
	local index = self.NextCloud
	local cloud: Cloud = self.Clouds[index]
	-- With all of them in the sky, only a large shell may take the oldest one's place.
	if cloud and t < cloud.Until then
		if size < LARGE then
			return
		end
		cloud.Emitter:Clear()
	end
	self.NextCloud = index % stage.Tier.Clouds + 1
	if not cloud then
		local attachment = New(self.Scope, "Attachment", { Name = "Smoke", Parent = stage.Base })
		cloud = {
			Attachment = attachment,
			Emitter = New(self.Scope, "ParticleEmitter", {
				Texture = Look.SMOKE,
				Rate = 0,
				Lifetime = NumberRange.new(0.7 * stage.Tier.SmokeSeconds, stage.Tier.SmokeSeconds),
				Rotation = NumberRange.new(0, 360),
				RotSpeed = NumberRange.new(-7, 7),
				SpreadAngle = Vector2.new(180, 180),
				Drag = 0.7,
				Parent = attachment,
			}),
			Position = position,
			Until = 0,
			Level = Vector3.zero,
		}
		self.Clouds[index] = cloud
	end
	cloud.Position = position
	cloud.Until = t + stage.Tier.SmokeSeconds
	cloud.Attachment.WorldPosition = position
	local emitter = cloud.Emitter
	local day = stage.IsDay
	emitter.Acceleration = stage.Wind * 0.7
	emitter.Speed = NumberRange.new(size * 0.12, size * 0.4)
	emitter.Size = Look.keys(
		{ 0, size * 0.35, size * 0.08 },
		{ 0.25, size * 0.8, size * 0.15 },
		{ 1, size * 1.3, size * 0.2 }
	)
	local clear = if day then 0.12 else 0.35
	emitter.Transparency = Look.keys({ 0, 1 }, { 0.06, clear }, { 0.35, clear + 0.2 }, { 1, 1 })
	emitter.LightInfluence = if day then 0.5 else 0
	emitter.LightEmission = 0
	emitter.Color = Look.plain(if day then Look.PALE else Look.DARK)
	emitter:Emit(math.max(1, math.round(stage.Tier.Smoke * amount)))
end

--- Something bursts at a place. T is the time of the show.
function Air.Burst(self: any, t: number, shell: Show.Shell, position: Vector3)
	local stage: Stage.Stage = self.Stage
	local kind = Kinds[shell.Kind]
	local palette = Look.PALETTES[shell.Palette]
	-- That of a mine is its height.
	local size = if kind.Pattern == "fan" then 0.4 * shell.Size else shell.Size
	puff(self, t, position, size, kind.Smoke)
	if stage.Reduced or kind.Light == 0 then
		return
	end
	table.insert(self.Glows, {
		Position = position,
		Color = palette.Light,
		At = t,
		Strength = kind.Light * (size / 60) ^ 0.7,
		Seconds = 0.35 * kind.Burn,
		Size = size,
	})
	if not stage.IsDay and self.HaloCount < stage.Tier.Halos then
		self.HaloCount += 1
		local own = self.Halos:Child()
		local away = (Workspace.CurrentCamera.CFrame.Position - position).Magnitude
		local wide = math.min(size * 3, LARGEST, WIDEST * away)
		local halo: ParticleEmitter = New(own, "ParticleEmitter", {
			Texture = Look.GLOW,
			Color = Look.plain(palette.Light),
			Size = Look.keys({ 0, wide * 0.7 }, { 1, wide }),
			Transparency = Look.keys({ 0, 1 }, { 0.12, 0.9 }, { 0.4, 0.95 }, { 1, 1 }),
			Rate = 0,
			Speed = NumberRange.new(0),
			Lifetime = NumberRange.new(1.6),
			LightInfluence = 0,
			LightEmission = 1,
			Parent = New(own, "Attachment", {
				Name = "Halo",
				Position = stage.Base.CFrame:PointToObjectSpace(position),
				Parent = stage.Base,
			}),
		})
		halo:Emit(1)
		own:Delay(2, function()
			self.HaloCount -= 1
			own:Destroy()
		end)
	end
end

--- How bright a burst is, 0 to 1.
local function brightness(glow: Glow, t: number): number
	local since = t - glow.At
	return math.min(since / ATTACK, 1) * math.exp(-math.max(since - ATTACK, 0) / glow.Seconds)
end

--- Colours the smoke with what still burns near it.
local function lightSmoke(self: any, t: number)
	for _, cloud: Cloud in self.Clouds do
		if t > cloud.Until then
			continue
		end
		local level = Vector3.zero
		for _, glow: Glow in self.Glows do
			local far = (glow.Position - cloud.Position).Magnitude / (1.2 * glow.Size)
			level += Look.toVector(glow.Color) * (0.8 * glow.Strength * brightness(glow, t) / (1 + far * far))
		end
		-- Never brighter than smoke can be.
		local most = math.max(level.X, level.Y, level.Z)
		if most > 0.5 then
			level *= 0.5 / most
		end
		if (level - cloud.Level).Magnitude > SMOKE_CHANGE then
			cloud.Level = level
			cloud.Emitter.Color = Look.plain(Look.litSmoke(level))
		end
	end
end

--- Keeps an effect of our own in the camera, where only this player sees it and no command looks.
local function shine(self: any, camera: Camera, amount: number)
	if self.SeenBy ~= camera then
		self.SeenBy = camera
		self.Lens:Clear()
		self.Bloom = New(self.Lens, "BloomEffect", {
			Name = "KeystoneFireworks",
			Intensity = 0,
			Size = 22,
			Threshold = 1.2,
			Parent = camera,
		})
	end
	(self.Bloom :: BloomEffect).Intensity = amount
end

--- Leaves only a part of all smoke, from 0 to 1, when a show is stopped.
function Air.Fade(self: any, part: number)
	self.Halos:Clear()
	local muzzle = self.Muzzle
	local emitters: { ParticleEmitter } = if muzzle then { muzzle.Smoke } else {}
	for _, cloud: Cloud in self.Clouds do
		table.insert(emitters, cloud.Emitter)
	end
	for _, emitter in emitters do
		local clear = self.Clear[emitter]
		if not clear then
			clear = emitter.Transparency
			self.Clear[emitter] = clear
		end
		emitter.Transparency = Look.fade(clear, part)
	end
end

--- Part is how much of the show there is, for its beginning and end: 0 to 1.
function Air.Update(self: any, t: number, dt: number, camera: Camera, part: number)
	local stage: Stage.Stage = self.Stage
	local glows: { Glow } = self.Glows
	for index = #glows, 1, -1 do
		if t - glows[index].At > 5 * glows[index].Seconds then
			table.remove(glows, index)
		end
	end
	-- A player can ask for less motion in the middle of it, because it is too much. So that counts at once.
	if stage.Reduced and #glows > 0 then
		table.clear(glows)
		self.Halos:Clear()
		self.HaloCount = 0
	end
	local shines = stage.Tier.Bloom and not stage.Reduced
	self.Shine += ((if shines and not stage.IsDay then BLOOM else 0) - self.Shine) * (1 - math.exp(
		-dt * CALM_DOWN
	))
	if shines or self.Shine > DARK then
		shine(self, camera, self.Shine * part)
	elseif self.SeenBy then
		self.SeenBy = nil
		self.Lens:Clear()
	end
	if not stage.IsDay and t >= self.NextStep then
		self.NextStep = t + SMOKE_STEP
		lightSmoke(self, t)
	end

	-- Lamps
	local wanted, middle, weight = Vector3.zero, Vector3.zero, 0
	if not stage.IsDay and not stage.Reduced then
		for _, glow in glows do
			local strength = glow.Strength * brightness(glow, t)
			wanted += Look.toVector(glow.Color) * strength
			middle += glow.Position * strength
			weight += strength
		end
	end
	local most = math.max(wanted.X, wanted.Y, wanted.Z)
	if most > 1 then
		wanted /= most
	end
	local level: Vector3 = self.Level
	local speed = if stage.Reduced then CALM_DOWN elseif wanted.Magnitude > level.Magnitude then UP else DOWN
	level = level:Lerp(wanted, 1 - math.exp(-dt * speed))
	self.Level = level
	local bright = math.max(level.X, level.Y, level.Z)
	countLamps(self, if stage.Reduced and bright < DARK then 0 else math.max(stage.Tier.Lights, #self.Lamps))
	for index, lamp: PointLight in self.Lamps do
		lamp.Enabled = bright > DARK
		if bright > DARK then
			lamp.Color = Look.lamp(level / bright)
			lamp.Brightness = LAMP_BRIGHTNESS * bright * part
			if index == 1 then
				local away = (camera.CFrame.Position - stage.Frame.Position).Magnitude
				lamp.Brightness *= math.min(1, LAMP_NEAR / math.max(away, 1)) ^ 3
				-- No light reaches from the sky to the ground here. So the first one is between this camera and
				-- what burns, and lights what the player sees from that side.
				local eye = camera.CFrame.Position
				local toSky = (if weight > 0.01 then middle / weight else stage.Frame.Position) - eye
				local place = eye
					+ toSky.Unit * math.min(LAMP_AWAY, 0.5 * toSky.Magnitude)
					+ Vector3.new(0, 12, 0)
				local attachment = lamp.Parent :: Attachment
				attachment.WorldPosition = if weight > 0.01
					then attachment.WorldPosition:Lerp(place, 1 - math.exp(-dt * 6))
					else attachment.WorldPosition
			end
		end
	end
end

return Air
