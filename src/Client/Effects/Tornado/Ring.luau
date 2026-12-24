--!strict
--[[
	A ring of particles that are locked to a turning part, for the cloud above the funnel and the dust around its foot.
	It keeps to its share of the screen, and is full at once for someone who comes in the middle.
]]

local Client = script.Parent.Parent.Parent
local Budget = require(script.Parent.Budget)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

--- Smallest change of a rate that is worth setting, as a part of it.
local RATE_STEP = 0.04
--- Of what is alive usually, how much is made at once at the start.
local FILLED = 0.8

export type Options = {
	Name: string,
	--- Particles alive, and seconds that each of them lives.
	Count: number,
	Life: NumberRange,
	--- Studs across on average, for how much of the screen they cover.
	Across: number,
	Radius: number,
	Height: number,
	--- A flat layer that is seen from below, instead of a ring that stands.
	IsFlat: boolean?,
	--- Radians per second.
	Spin: number,
	--- For one that has the colour of the soil: how bright, and how far its two tones are apart.
	Soil: { Tone: number, Apart: number }?,
	Properties: New.Properties,
}

export type Ring = (camera: Camera, place: Vector3, opacity: number, share: number) -> ()

--- The function that is returned puts the ring somewhere, for every frame. Share is how much of it is wanted there.
return function(scope: Scope.Scope, stage: Stage.Stage, options: Options): Ring
	local part = Stage.part(scope, options.Name, {
		Size = if options.IsFlat
			then Vector3.new(2 * options.Radius, options.Height, 2 * options.Radius)
			-- Cylinders lie on their side.
			else Vector3.new(options.Height, 2 * options.Radius, 2 * options.Radius),
		Parent = stage.Base,
	})
	local usual = options.Count / ((options.Life.Min + options.Life.Max) / 2)
	local emitter: ParticleEmitter = New(scope, "ParticleEmitter", {
		Name = options.Name,
		LockedToPart = true,
		Shape = if options.IsFlat then Enum.ParticleEmitterShape.Box else Enum.ParticleEmitterShape.Cylinder,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		Lifetime = options.Life,
		Rate = usual,
		LightInfluence = 1,
		Transparency = NumberSequence.new(1),
		Enabled = false,
		Parent = part,
	}, nil, options.Properties)
	local upright = if options.IsFlat then CFrame.identity else CFrame.Angles(0, 0, math.pi / 2)
	local looks, isFilled = 0, false
	local rate, fade = usual, 0
	local soil, skyKey = options.Soil, -1
	return function(camera, place, opacity, share)
		local isOn = opacity > 0.01
		if emitter.Enabled ~= isOn then
			emitter.Enabled = isOn
		end
		if not isOn then
			return
		end
		part.CFrame = CFrame.new(place) * CFrame.Angles(0, options.Spin * stage.Turned, 0) * upright
		Budget.want(stage, camera, options.Count * share, options.Across, place, options.Radius)
		local now = usual * share * stage.Share
		if math.abs(now - rate) > RATE_STEP * usual then
			rate = now
			emitter.Rate = now
		end
		if soil and skyKey ~= stage.SkyKey then
			skyKey = stage.SkyKey
			emitter.Color = Look.tones(stage.Soil, soil.Tone, soil.Apart)
		end
		local sequence, step = Look.fade(opacity)
		if step ~= fade then
			fade = step
			emitter.Transparency = sequence
		end
		-- Its share of the screen is known from the second frame on.
		looks += 1
		if not isFilled and looks > 1 then
			isFilled = true
			emitter:Emit(math.ceil(options.Count * FILLED * share * stage.Share))
		end
	end
end
