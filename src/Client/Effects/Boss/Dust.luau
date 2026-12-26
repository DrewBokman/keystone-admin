--!strict
--[[
	Dust and earth that something heavy throws up: under its feet with every step, all around where it lands, and in a line where it
	runs. Each kind has a few sets of emitters which are used in turn, so that a set never has to be in two places in one moment.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

--- Throws dust up at a place. Radius is how far it goes in studs, much from 0 to 1 how much of it there is.
export type Puff = (place: Vector3, radius: number, much: number) -> ()

--- Sets that are used in turn.
local SETS = 4

type Set = {
	Place: Attachment,
	Low: ParticleEmitter,
	High: ParticleEmitter,
	Clods: ParticleEmitter,
	Ring: ParticleEmitter,
}

return function(scope: Scope.Scope, stage: Stage.Stage): Puff
	local sets: { Set } = {}
	for index = 1, SETS do
		local place: Attachment = New(scope, "Attachment", { Name = "Dust", Parent = stage.Base })
		sets[index] = {
			Place = place,
			-- Runs outwards over the ground.
			Low = Kit.emitter(scope, {
				Name = "Low",
				Texture = Kit.SMOKE,
				Lifetime = NumberRange.new(0.9, 1.9),
				SpreadAngle = Vector2.new(84, 84),
				RotSpeed = NumberRange.new(-40, 40),
				Drag = 3.2,
				Acceleration = Vector3.new(0, 1.5, 0),
				LightInfluence = 0.75,
				Transparency = Kit.fade({ 0, 0.1, 0.08, 0.85, 0.4, 0.55, 1, 0 }),
				Parent = place,
			}),
			High = Kit.emitter(scope, {
				Name = "High",
				Texture = Kit.SMOKE,
				Lifetime = NumberRange.new(1.4, 3),
				SpreadAngle = Vector2.new(38, 38),
				RotSpeed = NumberRange.new(-24, 24),
				Drag = 1.6,
				LightInfluence = 0.75,
				Transparency = Kit.fade({ 0, 0, 0.08, 0.7, 0.4, 0.45, 1, 0 }),
				Parent = place,
			}),
			Clods = Kit.emitter(scope, {
				Name = "Clods",
				Texture = Kit.PUFF,
				Lifetime = NumberRange.new(0.6, 1.3),
				SpreadAngle = Vector2.new(44, 44),
				RotSpeed = NumberRange.new(-200, 200),
				Acceleration = Vector3.new(0, -90, 0),
				Transparency = Kit.fade({ 0, 1, 0.8, 0.9, 1, 0 }),
				Parent = place,
			}),
			Ring = Kit.emitter(scope, {
				Name = "Ring",
				Texture = Kit.RING,
				LightInfluence = 0.7,
				LightEmission = 0.15,
				Lifetime = NumberRange.new(0.45),
				Speed = NumberRange.new(0.001),
				Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
				Transparency = Kit.fade({ 0, 0.55, 0.3, 0.35, 1, 0 }),
				Parent = place,
			}),
		}
	end
	local turn = 0
	return function(place, radius, much)
		turn = turn % SETS + 1
		local set = sets[turn]
		set.Place.Position = place - stage.Base.Position + Vector3.new(0, 0.6, 0)
		local soil = Kit.ground(place, Vector3.yAxis)
		local pale = soil:Lerp(Look.DUST, 0.6)
		local color = Kit.colors({ 0, Kit.scale(pale, 0.72), 0.4, pale, 1, Kit.scale(pale, 1.12) })
		local tier = stage.Tier
		local function count(most: number): number
			return math.max(1, math.round(most * much * stage.Strain))
		end
		set.Low.Color, set.High.Color, set.Ring.Color = color, color, Kit.color(pale)
		set.Low.Speed = NumberRange.new(1.6 * radius, 5 * radius)
		set.Low.Size = Kit.numbers({ 0, 0.3, 0.2, 0.7, 1, 1.25 }, radius, 0.3)
		set.Low:Emit(count(tier.Dust))
		if much > 0.35 then
			set.High.Speed = NumberRange.new(0.8 * radius, 2.6 * radius)
			set.High.Acceleration = stage.Wind * 0.4 + Vector3.new(0, 1, 0)
			set.High.Size = Kit.numbers({ 0, 0.35, 0.2, 0.85, 1, 1.7 }, radius, 0.3)
			set.High:Emit(count(tier.Dust * 0.6))
			set.Clods.Color = Kit.color(Kit.scale(soil:Lerp(Look.EARTH, 0.5), 0.6))
			set.Clods.Speed = NumberRange.new(22 + radius, 40 + 2.6 * radius)
			set.Clods.Size = NumberSequence.new(math.clamp(0.09 * radius, 0.5, 2), 0.1)
			set.Clods:Emit(count(tier.Clods))
			if not stage.Reduced then
				set.Ring.Size = Kit.numbers({ 0, 0.6, 0.4, 2.6, 1, 4 }, radius)
				set.Ring:Emit(1)
			end
		end
	end
end
