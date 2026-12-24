--!strict
--[[
	What the cloud is made of: puffs. Each is an attachment with one emitter whose few particles are locked
	to it, so it goes exactly where it is told, and someone who joins late sees the same shape.

		puffs:Add({ Alive = 3 }, function(t, full)
			-- Position on the stage. When `full`, also: normal, size, opacity, heat and smoke colour.
		end)

	Puffs that face away aren't drawn: the near ones hide them, it halves the fill, and it leaves the engine
	little to sort wrongly. When the rest would still cover too many screens, spare puffs go first.
]]

local Look = require(script.Parent.Look)
local Stage = require(script.Parent.Stage)
local Timeline = require(script.Parent.Parent.Parent.Parent.Shared.NukeTimeline)

local smooth = Timeline.smooth

--- Returns the position, and if asked for everything: the direction away from the cloud (zero for puffs that
--- are seen from all sides), size, opacity, heat from 0 to 1, and the colour of its smoke in daylight.
export type Pose = (t: number, full: boolean) -> (Vector3, ...any)

export type Options = {
	--- Particles alive.
	Alive: number,
	--- Soft smoke instead of a crisp puff.
	Soft: boolean?,
	--- From 0 to 1 for puffs the cloud can do without. The lowest go first.
	Spare: number?,
	--- More properties of the emitter.
	Properties: { [string]: any }?,
}

type Puff = {
	Options: Options,
	Pose: Pose,
	--- Nil until it is needed.
	Attachment: Attachment?,
	Emitter: ParticleEmitter?,
	On: boolean,
	--- Screens that it covers, or would cover.
	Fill: number,
	--- How much of a spare one is left, 0 to 1.
	Left: number,
	Kept: number,
	SizeStep: number,
	FadeStep: number,
	--- What its colour and its light were made for.
	Tone: number,
	LightStep: number,
}

--- Seconds before the detonation from which puffs are kept ready, too small to see.
local READY = -4
--- Emitters made per frame before that.
local MADE_PER_FRAME = 6
--- Seconds for which everything moves every frame. Later it is slow enough to take turns.
local FAST = 3
local LIFETIME = NumberRange.new(2.6, 3.8)
local MEAN_LIFE = 3.2
--- Part of the particles that stays in every puff when there are too many.
local LEAST = 0.67
--- Steps of heat and of colour that can be told apart.
local HEAT_STEPS, COLOR_STEPS = 60, 80
--- Too small to see.
local TINY = 0.05

local Puffs = {}
Puffs.__index = Puffs

function Puffs.new(stage: Stage.Stage)
	return setmetatable({
		Stage = stage,
		List = {} :: { Puff },
		Made = 0,
		Frame = 0,
		--- Part of the particles that is kept, and of the spare puffs that is left out.
		Keep = 1,
		Drop = 0,
		Clear = 1,
		--- Of the camera: tangent of half its field of view, height by width, and direction.
		View = 0.7,
		Aspect = 0.5625,
		Toward = Vector3.zAxis,
	}, Puffs)
end

function Puffs.Add(self: any, options: Options, pose: Pose)
	table.insert(self.List, {
		Options = options,
		Pose = pose,
		On = false,
		Fill = 0,
		Left = 1,
		Kept = options.Alive,
		SizeStep = math.huge,
		FadeStep = -1,
		Tone = -1,
		LightStep = -1,
	})
end

local function make(stage: Stage.Stage, puff: Puff)
	local R, options = stage.Radius, puff.Options
	local attachment = Instance.new("Attachment")
	attachment.Name = "Puff"
	local emitter: any = Instance.new("ParticleEmitter")
	emitter.Texture = if options.Soft then Look.SOFT else Look.PUFF
	emitter.Enabled = false
	emitter.LockedToPart = true
	emitter.LightInfluence = 1
	emitter.LightEmission = 0
	emitter.Lifetime = LIFETIME
	emitter.Rate = options.Alive / MEAN_LIFE
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-13, 13)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Speed = NumberRange.new(0.05 * R, 0.16 * R)
	emitter.Drag = 0.8
	emitter.Size = Look.size(TINY)
	emitter.Transparency = Look.fade(0)
	for property, value in options.Properties or {} do
		emitter[property] = value
	end
	emitter.Parent = attachment
	attachment.Parent = stage.Base
	puff.Attachment, puff.Emitter = attachment, emitter
end

--- Renews one puff: colour, size, opacity, and whether it is drawn at all.
local function refresh(
	self: any,
	puff: Puff,
	t: number,
	eye: Vector3,
	place: Vector3,
	normal: Vector3,
	size: number,
	opacity: number,
	heat: number,
	smoke: Color3
)
	local stage: Stage.Stage = self.Stage
	local options, emitter = puff.Options, puff.Emitter :: ParticleEmitter
	local position = stage.Origin + place
	local toEye = eye - position
	if normal ~= Vector3.zero then
		opacity *= smooth(-0.62, -0.3, normal:Dot(toEye.Unit))
	end
	-- What is seen from the first moment on is kept ready.
	local ready = t <= 0 and opacity > 0.02
	if t <= 0 then
		opacity = 0
	end
	-- Nobody should lose sight of the game because a puff is in their face, and those cost the most.
	local distance = toEye.Magnitude
	opacity *= smooth(0.45 * size * self.Clear, 1.5 * size * self.Clear, distance)

	local across = size / (2 * math.max(distance, 1) * self.View)
	puff.Fill = if opacity > 0.02 and self.Toward:Dot(-toEye) > -0.5 * size
		then options.Alive * math.min(across * across * self.Aspect, 1)
		else 0
	if options.Spare then
		puff.Left = smooth(self.Drop - 0.12, self.Drop, options.Spare)
		opacity *= puff.Left
	end

	local on = opacity > 0.02 or ready
	if on ~= puff.On then
		puff.On = on
		emitter.Enabled = on
		if on then
			emitter:Emit(options.Alive)
		else
			emitter:Clear()
		end
	end
	if not on then
		return
	end
	local kept = if options.Alive > 1 then math.max(options.Alive * self.Keep, 1.5) else 1
	if math.abs(kept - puff.Kept) > 0.2 then
		puff.Kept = kept
		emitter.Rate = kept / MEAN_LIFE
	end

	local sizes, sizeStep = Look.size(if t <= 0 then TINY else size)
	if sizeStep ~= puff.SizeStep then
		puff.SizeStep = sizeStep
		emitter.Size = sizes
	end
	local fades, fadeStep = Look.fade(opacity)
	if fadeStep ~= puff.FadeStep then
		puff.FadeStep = fadeStep
		emitter.Transparency = fades
	end
	local heatStep = math.round(math.clamp(heat, 0, 1) * HEAT_STEPS)
	heat = heatStep / HEAT_STEPS
	local own = smooth(0.06, 0.3, heat)
	local tone = (
		(heatStep * 100 + math.round(smoke.R * COLOR_STEPS)) * 100 + math.round(smoke.G * COLOR_STEPS)
	)
			* 100
		+ math.round(smoke.B * COLOR_STEPS)
	if tone ~= puff.Tone then
		puff.Tone = tone
		-- Particles darken as they age, so that every puff has folds of its own.
		emitter.Color = Look.blend(
			Look.scale(smoke:Lerp(Look.fire(heat), own), 1.1),
			Look.scale(smoke:Lerp(Look.fire(heat * 0.78), own), 0.8)
		)
	end
	local lightStep = heatStep * 100 + math.round(stage.Night * 20)
	if lightStep ~= puff.LightStep then
		puff.LightStep = lightStep
		-- A little light of its own keeps the cloud readable, more of it at night.
		emitter.LightInfluence = (0.96 - 0.14 * stage.Night) * (1 - own)
		-- Light that is added to a blue sky turns fire pink.
		emitter.LightEmission = (if stage.Tier.Bloom then 0.1 + 0.3 * stage.Night else 0.05) * own
		emitter.Brightness = 1.15 + 2.6 * heat * heat
	end
end

--- Looks at the camera again and decides what there is too much of.
local function budget(self: any, camera: Camera)
	local size = camera.ViewportSize
	self.View = math.tan(math.rad(camera.FieldOfView) / 2)
	self.Aspect = size.Y / math.max(size.X, 1)
	self.Toward = camera.CFrame.LookVector
	--- What they would cover, and what they do.
	local fill, covered = 0, 0
	for _, puff: Puff in self.List do
		fill += puff.Fill
		if puff.Left > 0 then
			covered += puff.Fill * puff.Kept / puff.Options.Alive
		end
	end
	local allowed = self.Stage.Tier.Fill * self.Stage.Strain
	self.Keep = math.clamp(allowed / math.max(fill, 0.01), LEAST, 1)
	-- Slowly, or puffs would pop. Nothing comes back until there is clearly room, or they would come and go.
	if covered > allowed then
		self.Drop = math.min(self.Drop + 0.08, 1.12)
	elseif covered < 0.6 * allowed then
		self.Drop = math.max(self.Drop - 0.04, 0)
	end
	-- In the middle of it that isn't enough, so the closest ones make more room.
	local crowded = math.clamp(self.Clear * math.sqrt(fill * LEAST / (1.4 * allowed)), 1, 3)
	self.Clear += math.clamp(crowded - self.Clear, -0.05, 0.3)
end

--- Moves the puffs to where they are at a time, and renews the look of a share of them.
function Puffs.Update(self: any, t: number, camera: Camera)
	local stage: Stage.Stage = self.Stage
	local list: { Puff } = self.List
	if self.Made < #list then
		local last = if t < READY then math.min(self.Made + MADE_PER_FRAME, #list) else #list
		for index = self.Made + 1, last do
			make(stage, list[index])
		end
		self.Made = last
	end
	if t < READY then
		return
	end
	self.Frame += 1
	local tier = stage.Tier
	-- The first seconds change fast. Later a few per frame are enough.
	local share = if t > 0 and t < 1.2 then 1 elseif t < 4 then 3 else tier.Share
	local turns = if t < FAST then 1 else tier.Turns
	local turn = self.Frame % share
	if turn == 0 then
		budget(self, camera)
	end
	local eye = camera.CFrame.Position
	local at = math.max(t, 0.02)
	for index, puff in list do
		if index % share == turn then
			local position, normal, size, opacity, heat, smoke = puff.Pose(at, true);
			(puff.Attachment :: Attachment).Position = position
			refresh(
				self,
				puff,
				t,
				eye,
				position,
				normal :: Vector3,
				size :: number,
				opacity :: number,
				heat :: number,
				smoke :: Color3
			)
		elseif puff.On and (index + self.Frame) % turns == 0 then
			(puff.Attachment :: Attachment).Position = puff.Pose(at, false)
		end
	end
end

return Puffs
