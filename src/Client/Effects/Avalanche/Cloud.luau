--!strict
--[[
	The cloud of powder over the snow: it boils at the front, is several times as high as the snow in it, stays behind for a while,
	and rolls on a little when everything below it has stopped. What is close to the ground is in its own shadow, and that makes
	it look solid. Smoke alone is flat, so round bulges push out of it that have a lit side and a dark one.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local FrontRun = require(Client.Parent.Shared.FrontRun)
local Kit = require(Client.Effects.Disaster.Kit)
local Scope = require(Client.Core.Scope)
local Stage = require(Client.Effects.Flood.Stage)
local Timeline = require(Client.Parent.Shared.AvalancheTimeline)

local smooth = FloodTimeline.smooth
local AWAY = CFrame.new(0, -5000, 0)
--- Places next to one another from which it boils up, and what each gives off.
local COLUMNS: { [string]: number } = { low = 5, medium = 8, high = 11 }
local RATES: { [string]: number } = { low = 0.85, medium = 0.95, high = 1 }
--- How close to the camera billows would fill the screen, in sizes of one, and what is left of them there.
local CLOSE, LEFT = NumberRange.new(0.5, 2.7), 0.12

--- Bulges, the seconds that one takes to swell up and be overrun, and how large one gets as a part of the height of the cloud.
local BULGES: { [string]: number } = { low = 9, medium = 28, high = 52 }
local SWELLS = NumberRange.new(1.9, 3.1)
--- How little one can be seen through at most, so that they are part of the smoke and no balls.
local SOLID = 0.26
local LARGE = NumberRange.new(0.3, 0.7)

type Bulge = { Part: BasePart, Index: number, Seed: number, Seconds: number, Late: number, Size: number }
type Column = {
	Z: number,
	Head: BasePart,
	Tail: BasePart,
	Emitters: { { Emitter: ParticleEmitter, Rate: number } },
	IsOn: boolean,
}

return function(scope: Scope.Scope, stage: Stage.Stage, run: FrontRun.Run): (camera: Camera, dt: number) -> ()
	local surge, Look, frame, name = stage.Surge, stage.Look, stage.Frame, stage.Tier.Name
	local ground = surge.Ground :: (number, number) -> number
	local wide = surge.Wide :: number
	local high = Timeline.CLOUD * surge.Crest
	local count, rate = COLUMNS[name], RATES[name]
	local apart = 1.9 * wide / count
	--- Billows are as large as it takes to have no gaps between two columns.
	local size = math.max(0.95 * high, 1.1 * apart)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local columns: { Column } = {}

	local function holder(properties: { [string]: any }): BasePart
		properties.Transparency = 1
		properties.CFrame = AWAY
		properties.Parent = stage.Base
		local part: BasePart = Kit.part(scope, "Part", properties)
		table.insert(parts, part)
		table.insert(frames, AWAY)
		return part
	end

	for index = 1, count do
		local head = holder({ Name = "Head", Size = Vector3.new(0.4 * high, 0.45 * high, apart) })
		local tail = holder({ Name = "Tail", Size = Vector3.new(1.2 * high, 0.5 * high, apart) })
		local function emitter(parent: BasePart, share: number, properties: { [string]: any })
			properties.Texture = Kit.SMOKE
			properties.VelocityInheritance = properties.VelocityInheritance or 0.9
			local made = Kit.emitter(scope, properties)
			made.Parent = parent
			return { Emitter = made, Rate = share * rate }
		end
		columns[index] = {
			Z = (index - (count + 1) / 2) * apart,
			Head = head,
			Tail = tail,
			IsOn = false,
			Emitters = {
				-- What boils up at the front and is overrun by what comes after it.
				emitter(head, 7, {
					Name = "Billow",
					Color = Look.BILLOW,
					LightEmission = 0.05,
					EmissionDirection = Enum.NormalId.Top,
					Speed = NumberRange.new(0.12 * high, 0.55 * high),
					SpreadAngle = Vector2.new(55, 55),
					Drag = 0.9,
					Acceleration = Vector3.new(0, 0.05 * high, 0),
					Lifetime = NumberRange.new(1.8, 3.2),
					RotSpeed = NumberRange.new(-55, 55),
					Size = Kit.numbers({ 0, 0.34, 0.25, 0.7, 1, 1.15 }, size, 0.35),
					Transparency = Kit.fade({ 0, 0, 0.07, 1, 0.55, 0.85, 1, 0 }),
				}),
				-- What hangs over the snow behind it for longer.
				emitter(tail, 2, {
					Name = "Haze",
					Color = Look.HAZE,
					EmissionDirection = Enum.NormalId.Top,
					Speed = NumberRange.new(0.05 * high, 0.3 * high),
					SpreadAngle = Vector2.new(70, 70),
					VelocityInheritance = 0.6,
					Drag = 1.1,
					Lifetime = NumberRange.new(3.5, 6),
					RotSpeed = NumberRange.new(-18, 18),
					Size = Kit.numbers({ 0, 0.6, 1, 1.5 }, size, 0.3),
					Transparency = Kit.fade({ 0, 0, 0.12, 0.75, 0.5, 0.48, 1, 0 }),
				}),
				-- Its own shadow, low at the front.
				emitter(head, 4, {
					Name = "Shade",
					Color = Look.SHADE,
					ZOffset = 2,
					EmissionDirection = Enum.NormalId.Right,
					Speed = NumberRange.new(0.05 * high, 0.3 * high),
					SpreadAngle = Vector2.new(35, 60),
					Drag = 0.8,
					Lifetime = NumberRange.new(1.2, 2.2),
					RotSpeed = NumberRange.new(-70, 70),
					Size = Kit.numbers({ 0, 0.24, 0.4, 0.42, 1, 0.6 }, size, 0.35),
					Transparency = Kit.fade({ 0, 0, 0.1, 0.85, 0.6, 0.55, 1, 0 }),
				}),
				-- Tongues that shoot out ahead of it.
				emitter(head, 2.2, {
					Name = "Tongue",
					Color = Look.BILLOW,
					EmissionDirection = Enum.NormalId.Right,
					Speed = NumberRange.new(0.5 * high, 1.3 * high),
					SpreadAngle = Vector2.new(22, 30),
					Drag = 1.8,
					Lifetime = NumberRange.new(0.8, 1.5),
					RotSpeed = NumberRange.new(-90, 90),
					Size = Kit.numbers({ 0, 0.14, 0.4, 0.38, 1, 0.6 }, size, 0.4),
					Transparency = Kit.fade({ 0, 0, 0.12, 0.8, 0.5, 0.45, 1, 0 }),
				}),
			},
		}
	end

	local random = Random.new(surge.Seed + 17)
	local bulges: { Bulge } = {}
	for index = 1, BULGES[name] do
		local part: BasePart = Kit.part(scope, "Part", {
			Name = "Bulge",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Snow,
			CastShadow = false,
			CFrame = AWAY,
			Size = Vector3.one,
			Parent = stage.Base,
		})
		table.insert(stage.Pieces, part)
		table.insert(parts, part)
		table.insert(frames, AWAY)
		bulges[index] = {
			Part = part,
			Index = #parts,
			Seed = random:NextNumber(0, 1000),
			Seconds = random:NextNumber(SWELLS.Min, SWELLS.Max),
			Late = random:NextNumber(),
			Size = LARGE.Min + (LARGE.Max - LARGE.Min) * random:NextNumber() ^ 1.6,
		}
	end
	local function bulge(one: Bulge, t: number, much: number)
		local round = t / one.Seconds + one.Late
		local u = round % 1
		-- Somewhere else every time, the same for everybody.
		local z = 1.35 * wide * (math.noise(one.Seed, round // 1 + 0.5, 0.5) % 1 - 0.5)
		local front = surge.Front(z, t)
		local tall = high * (surge.At(front, z).Crest :: number) / surge.Crest * much
		local across = one.Size * tall * (0.35 + 0.65 * smooth(0, 0.7, u)) * (1 - 0.5 * smooth(0.75, 1, u))
		local x = front - 0.12 * high - 0.95 * high * u
		local y = 0.1 * tall + 0.62 * tall * math.sqrt(u) - 0.4 * across
		local place = Vector3.new(x, ground(x, z) + y, z)
		-- There is less smoke around those that are close, so there one would see what they are.
		local solid = SOLID * smooth(0.7 * high, 1.8 * high, (place - stage.Eye).Magnitude)
		if across < 1 or t < surge.Warn or solid <= 0 then
			frames[one.Index] = AWAY
			return
		end
		across = math.ceil(across * 2) / 2
		if one.Part.Size.X ~= across then
			one.Part.Size = Vector3.one * across
		end
		one.Part.Color = Look.UNDER:Lerp(Look.BULGE, smooth(0, 0.45, u))
		one.Part.Transparency = 1 - solid * smooth(0, 0.18, u) * smooth(1, 0.5, u)
		frames[one.Index] = frame * CFrame.new(place)
	end

	return function(_: Camera, _: number)
		local t, eye = stage.T, stage.Eye
		local speed = run.Speed(t)
		local usual = run.Speed(math.max(surge.Warn + 0.1, 0))
		usual = math.max(usual, 30)
		-- It goes on for a moment when the snow has stopped.
		local on = 2.4 * smooth(run.Stops - 1.5, run.Stops + 2.5, t)
		local drifts = 26 * smooth(run.Stops - 2.5, run.Stops + 3, t)
		local much = smooth(surge.Warn - 0.1, surge.Warn + 1.6, t)
			* math.max(smooth(0, 0.7 * usual, speed), 1 - on)
			* stage.Strain
			* (if stage.Left < 1 then 0 else 1)
		for index, column in columns do
			local z = column.Z
			local front = surge.Front(z, t) + drifts
			local tall = (surge.At(front, z).Crest :: number) / surge.Crest
			local isOn = much > 0.02 and tall > 0.08 and t < run.Stops + 3
			if column.IsOn ~= isOn then
				column.IsOn = isOn
				for _, one in column.Emitters do
					one.Emitter.Enabled = isOn
				end
			end
			if not isOn then
				frames[2 * index - 1], frames[2 * index] = AWAY, AWAY
				continue
			end
			local under = ground(front - 4, z)
			local slope = Vector3.new(4, ground(front, z) - under, 0).Unit
			local at = CFrame.fromMatrix(
				Vector3.new(front - 0.15 * high, under + 0.24 * high * tall, z),
				slope,
				Vector3.new(-slope.Y, slope.X, 0)
			)
			frames[2 * index - 1] = frame * at
			local behind = front - 1.1 * high
			frames[2 * index] = frame * CFrame.new(behind, ground(behind, z) + 0.3 * high * tall, z)
			local velocity = frame:VectorToWorldSpace(slope) * math.max(speed, 4 * much)
			if (column.Head.AssemblyLinearVelocity - velocity).Magnitude > 3 then
				column.Head.AssemblyLinearVelocity, column.Tail.AssemblyLinearVelocity = velocity, velocity
			end
			local distance = (Vector3.new(front, under, z) - eye).Magnitude
			local fills = LEFT + (1 - LEFT) * smooth(CLOSE.Min * size, CLOSE.Max * size, distance)
			for _, one in column.Emitters do
				one.Emitter.Rate = one.Rate * much * fills * (0.4 + 0.6 * tall)
			end
		end
		local boils = smooth(surge.Warn, surge.Warn + 2, t)
			* (1 - smooth(run.Stops - 3, run.Stops, t))
			* stage.Left
		for _, one in bulges do
			bulge(one, t, boils)
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
