--!strict
--[[
	The cloud that the funnel comes out of. Two flat layers under the dark sky, and under them a lowered ring that
	turns, the wall cloud, with a tighter collar where the funnel begins. It gathers and sinks at the start.
]]

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local Ring = require(script.Parent.Ring)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

--- Studs that it sinks at the start.
local SINK = 14
--- How far the wall cloud is to one side of the funnel, in radii of its own.
local ASIDE = 0.35

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind, share = stage.Kind, stage.Tier.Cloud
	local wall = kind.Wall
	--- Fewer puffs are larger.
	local grown = share ^ -0.3
	local rings: { { Update: Ring.Ring, V: number, Opacity: number, IsAside: boolean? } } = {}

	local function layer(count: number, v: number, radius: number, across: number, spin: number, look: any)
		across *= grown
		table.insert(rings, {
			V = v,
			Opacity = look.Opacity,
			Update = Ring(scope, stage, {
				Name = "Deck",
				Count = count * share,
				Life = NumberRange.new(6, 9),
				-- They lie flat, so from the side there is less of them.
				Across = across * 0.6,
				Radius = radius,
				Height = 6,
				IsFlat = true,
				Spin = spin,
				Properties = {
					Texture = look.Texture,
					Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
					EmissionDirection = Enum.NormalId.Bottom,
					Speed = NumberRange.new(0.05),
					Rotation = NumberRange.new(0, 360),
					Size = Look.size(across * 0.85, across, across * 0.12),
					Color = Look.tones(Look.cloud(stage), look.Tone, 0.05),
				},
			}),
		})
	end
	local function ring(name: string, count: number, v: number, radius: number, high: number, look: any)
		local across = look.Across * grown
		table.insert(rings, {
			V = v,
			Opacity = look.Opacity,
			IsAside = name == "Wall",
			Update = Ring(scope, stage, {
				Name = name,
				Count = count * share,
				Life = NumberRange.new(5, 8),
				Across = across * look.Flat,
				Radius = radius,
				Height = high,
				Spin = look.Spin,
				Properties = {
					Texture = Look.SOFT,
					Speed = NumberRange.new(0.05),
					Rotation = NumberRange.new(-look.Leans, look.Leans),
					RotSpeed = NumberRange.new(-3, 3),
					Squash = NumberSequence.new(look.Squash :: number),
					Size = Look.size(across * 0.85, across * 1.1, across * 0.15),
					Color = Look.tones(Look.cloud(stage), look.Tone, 0.1),
				},
			}),
		})
	end

	-- Wide and pale at first, so that it runs into the sky, and darker towards the funnel.
	local deck = 130 + 0.9 * wall
	layer(20, 1.17, 2 * deck, 240, 0.05, { Texture = Look.SPOT, Tone = 1.25, Opacity = 0.55 })
	layer(16, 1.1, 1.15 * deck, 180, 0.1, { Texture = Look.SOFT, Tone = 1.05, Opacity = 0.9 })
	-- Those of a wide one are so large that fewer of them do.
	local fewer = math.min(150 / wall, 1) ^ 0.7
	-- And they are flat and higher up, as a shelf, or not much of its short funnel would be seen.
	local shelf = Timeline.smooth(100, 200, wall)
	ring("Wall", 20 * fewer, 1.04 + 0.12 * shelf, 1.1 * wall, 8, {
		Across = 0.95 * wall,
		Squash = -1 - 0.7 * shelf,
		Leans = 20 - 12 * shelf,
		Flat = 1,
		Spin = 0.22,
		Tone = 1.02,
		Opacity = 0.9,
	})
	ring("Collar", 28 * fewer, 0.985 + 0.08 * shelf, 0.48 * wall, 14, {
		Across = 0.46 * wall,
		Squash = -0.7 - 0.7 * shelf,
		Leans = 20 - 12 * shelf,
		Flat = 1,
		Spin = 0.45,
		Tone = 0.92,
		Opacity = 0.9,
	})
	-- It hangs lower on one side, where the air streams in.
	local side = Random.new(stage.Seed + 3):NextNumber(0, 2 * math.pi)
	local aside = Vector3.new(math.cos(side), 0, math.sin(side)) * ASIDE * wall
	return function(camera)
		local cover = Timeline.cover(kind, stage.T)
		local top = Stage.axis(stage, 1)
		local sink = SINK * (1 - Timeline.smooth(2, 8, stage.T))
		for _, one in rings do
			local place = top + Vector3.new(0, (one.V - 1) * kind.Height + sink, 0)
			if one.IsAside then
				place += aside
			end
			one.Update(camera, place, one.Opacity * cover, 1)
		end
	end
end
