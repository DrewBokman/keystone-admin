--!strict
--[[
	Lava: the lake in the crater, and streams that run down the slope of the mountain. The front of a stream goes fast at
	first and then ever slower, white-hot at the rim and red further down. Plates of black crust float down on it, and it
	runs between banks of rock that it has pushed aside. In the end it turns black from above.

	A stream is made of flat pieces that are sunk halfway into the slope and overlap, with soft light on them, so that it
	has no straight edges.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Cone = require(script.Parent.Cone)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Parent.Shared.VolcanoShape)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
--- Pieces whose colour is looked at again in one frame, and how many steps of heat there are.
local AT_ONCE, STEPS = 9, 30
--- Below these it has a crust with glowing cracks, and is only rock.
local CRACKED, COLD = 0.3, 0.07
--- Every so many pieces of a stream have a light that lies on the rock.
local CAST = 3
--- Seconds that crust takes from the rim to the front.
local RIDE = 15
local BLACK, BANK = Look.CRUST, Look.BANK
--- Hotter lava comes down in waves that are longer than a piece, so that no piece stands out: how much hotter, and how many
--- waves there are per stud.
local WAVE, WAVES = 0.13, 0.045
--- Crust near the rim, which still glows from below.
local HOT = Look.HOT_CRUST
--- Studs that a lamp reaches at the most in Roblox.
local LAMP = 60

type Cell = {
	Stream: Timeline.Stream,
	Out: number,
	Part: BasePart,
	Mesh: SpecialMesh,
	Gleam: ParticleEmitter?,
	Cast: ParticleEmitter?,
	Banks: { BasePart },
	Step: number,
	Wide: number,
}
type Plate = {
	Stream: Timeline.Stream,
	Part: BasePart,
	Phase: number,
	Side: number,
	Turn: number,
	Size: number,
	--- How long it is, and the color that it has further down, with the step of it that is shown.
	Long: number,
	Cold: Color3,
	Shown: number,
}
type Front = {
	Stream: Timeline.Stream,
	Place: Attachment,
	Light: ParticleEmitter,
	Smoke: ParticleEmitter,
	Lamp: PointLight?,
}

return function(scope: Scope.Scope, stage: Stage.Stage, cone: Cone.Cone): (t: number, camera: Camera) -> ()
	local kind, shape, tier = stage.Kind, stage.Shape, stage.Tier
	local random = Random.new(stage.Seed + 17)
	local wane = Timeline.times(kind)
	local cells: { Cell }, plates: { Plate }, fronts: { Front } = {}, {}, {}

	--- The surface there. Beyond the foot it is the ground around the mountain.
	local function surface(angle: number, out: number): (Vector3, Vector3)
		local place, normal = shape.At(angle, out)
		if place.Y < 0 then
			return place * Kit.LEVEL, Vector3.yAxis
		end
		return place, normal
	end
	local function onStream(stream: Timeline.Stream, out: number): (Vector3, Vector3, number)
		local angle, wide = Timeline.course(kind, stream, out)
		local place, normal = surface(angle, out)
		return place, normal, wide
	end

	for _, stream in stage.Streams do
		local first, last = kind.Crater * 0.9, stream.Reach * kind.Radius
		local gap = (last - first) / tier.Cells
		for index = 0, tier.Cells do
			local out = first + index * gap
			local place, normal, wide = onStream(stream, out)
			local ahead = onStream(stream, out + 0.5 * gap)
			local behind = onStream(stream, math.max(out - 0.5 * gap, first * 0.98))
			local along = ahead - behind
			local slope = along.Magnitude / gap
			along = (along - normal * along:Dot(normal)).Unit
			local thick = (0.2 + 0.1 * out / kind.Radius) * wide
			local isLast = index == tier.Cells
			local size = Vector3.new(
				wide * random:NextNumber(0.95, 1.2) * if isLast then 1.25 else 1,
				thick * if isLast then 1.5 else 1,
				gap * slope * random:NextNumber(1.85, 2.25) * if isLast then 0.8 else 1
			)
			local at =
				CFrame.fromMatrix(place - normal * 0.12 * thick, normal:Cross(-along).Unit, normal, -along)
			local part: Part = Kit.part(scope, "Part", {
				Name = "Lava",
				Material = Enum.Material.Neon,
				Transparency = 1,
				Size = size,
				Parent = stage.Base,
			})
			cone.Add(part, at)
			local cell: Cell = {
				Stream = stream,
				Out = out,
				Part = part,
				Mesh = New(scope, "SpecialMesh", { MeshType = Enum.MeshType.Sphere, Parent = part }),
				Banks = {},
				Step = -1,
				Wide = wide,
			}
			if index % tier.Gleam == 0 then
				local holder: Attachment = New(scope, "Attachment", { Parent = stage.Mount })
				holder.CFrame = at * CFrame.new(0, 0.62 * thick, 0)
				cell.Gleam = Kit.light(scope, {
					Texture = Kit.FIRE,
					Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
					Lifetime = NumberRange.new(200),
					Rotation = NumberRange.new(0, 360),
					Size = NumberSequence.new(1.25 * math.max(wide, 0.8 * gap * tier.Gleam)),
					ZOffset = 0.6,
					Parent = holder,
				})
			end
			-- The light that it throws on the rock beside it.
			if index % CAST == 1 then
				local holder: Attachment = New(scope, "Attachment", { Parent = stage.Mount })
				holder.CFrame = at * CFrame.new(0, 0.9 * thick, 0)
				cell.Cast = Kit.light(scope, {
					Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
					Lifetime = NumberRange.new(200),
					Size = NumberSequence.new(math.max(3.6 * wide, 2.6 * CAST * gap)),
					Brightness = 1.6,
					ZOffset = 1.5,
					Parent = holder,
				})
			end
			for bank = 1, tier.Banks do
				local side = if (bank + index) % 2 == 0 then 1 else -1
				local across = wide * random:NextNumber(0.14, 0.31)
				local rock: BasePart =
					Kit.part(scope, if random:NextNumber() < 0.8 then "WedgePart" else "Part", {
						Name = "Bank",
						Material = Enum.Material.Basalt,
						Color = Kit.scale(BANK, random:NextNumber(0.75, 1.35)),
						Size = across * Vector3.new(
							random:NextNumber(0.7, 1.1),
							random:NextNumber(0.6, 1),
							random:NextNumber(1, 1.9)
						),
						Transparency = 1,
						Parent = stage.Base,
					})
				cone.Add(
					rock,
					at
						* CFrame.new(
							side * size.X * random:NextNumber(0.42, 0.56),
							0.05 * across,
							gap * random:NextNumber(-0.4, 0.4)
						)
						* CFrame.Angles(
							random:NextNumber(-0.7, 0.7),
							random:NextNumber(-3, 3),
							random:NextNumber(-0.7, 0.7)
						)
				)
				table.insert(cell.Banks, rock)
			end
			table.insert(cells, cell)
		end
		for index = 1, tier.Crust do
			local crust: Part = Kit.part(scope, "Part", {
				Name = "Crust",
				Material = Enum.Material.Basalt,
				Color = Kit.scale(BLACK, random:NextNumber(0.9, 1.7)),
				Transparency = 1,
				Size = Vector3.one,
				Position = stage.Origin,
				Parent = stage.Base,
			})
			New(scope, "SpecialMesh", { MeshType = Enum.MeshType.Sphere, Parent = crust })
			table.insert(plates, {
				Stream = stream,
				Part = crust,
				Phase = (index + random:NextNumber(-0.3, 0.3)) / tier.Crust,
				Side = random:NextNumber(-0.42, 0.42),
				Turn = random:NextNumber(0, 6),
				-- Many small ones and a few large ones.
				Size = stream.Wide * (0.04 + 0.13 * random:NextNumber() ^ 2),
				Long = random:NextNumber(1.8, 4.5),
				Cold = crust.Color,
				Shown = -1,
			})
		end
		local place: Attachment = New(scope, "Attachment", { Name = "Front", Parent = stage.Mount })
		local front: Front = {
			Stream = stream,
			Place = place,
			Light = Kit.light(scope, {
				Brightness = 1.3,
				Lifetime = NumberRange.new(200),
				Color = Look.CAST,
				Size = NumberSequence.new(2.8 * stream.Wide),
				ZOffset = 2,
				Parent = place,
			}),
			Smoke = Kit.emitter(scope, {
				Name = "Smoke",
				Texture = Kit.SMOKE,
				Enabled = false,
				Rate = if tier.IsSmoky then 5 else 2,
				Lifetime = NumberRange.new(3, 5),
				Speed = NumberRange.new(4, 8),
				SpreadAngle = Vector2.new(30, 30),
				RotSpeed = NumberRange.new(-16, 16),
				Acceleration = stage.Wind * 2.5 + Vector3.new(0, 1, 0),
				Color = Look.FRONT_SMOKE,
				Size = Kit.numbers({ 0, 0.5, 1, 2.6 }, stream.Wide, 0.25),
				Transparency = Kit.fade({ 0, 0, 0.12, 0.42, 1, 0 }),
				Parent = place,
			}),
		}
		if #fronts < tier.Lamps - 1 then
			front.Lamp = New(scope, "PointLight", {
				Color = Look.STREAM_LAMP,
				Range = LAMP,
				Brightness = 0,
				Shadows = false,
				Parent = place,
			})
		end
		table.insert(fronts, front)
	end

	-- The lake, with soft light on it so that it isn't one flat disc.
	local level = Shape.LAKE * kind.Height
	local lake: Part = Kit.part(scope, "Part", {
		Name = "Lava",
		Material = Enum.Material.Neon,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2, 2.1 * kind.Crater, 2.1 * kind.Crater),
		-- Or whoever falls in would get under the mountain.
		CanCollide = true,
		Parent = stage.Base,
	})
	cone.Add(lake, CFrame.new(0, level - 0.6, 0) * CFrame.Angles(0, 0, math.pi / 2))
	local swirls: { { Place: Attachment, Light: ParticleEmitter, Angle: number, Out: number } } = {}
	for index = 1, if tier.Name == "low" then 3 else 6 do
		local place: Attachment = New(scope, "Attachment", { Parent = stage.Mount })
		local light = Kit.light(scope, {
			Texture = Kit.FIRE,
			Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
			Lifetime = NumberRange.new(200),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-9, 9),
			Size = NumberSequence.new(kind.Crater * random:NextNumber(0.9, 1.3)),
			Parent = place,
		})
		table.insert(swirls, {
			Place = place,
			Light = light,
			Angle = index * 2.4,
			Out = kind.Crater * 0.4 * math.sqrt(index / 6),
		})
	end
	local above: Attachment = New(
		scope,
		"Attachment",
		{ Position = Vector3.new(0, level + 0.3 * kind.Crater, 0), Parent = stage.Mount }
	)
	local shine = Kit.light(scope, {
		Lifetime = NumberRange.new(200),
		Brightness = 1.5,
		Size = NumberSequence.new(8 * kind.Crater),
		ZOffset = 2 * kind.Crater,
		Parent = above,
	})
	local lamp: PointLight = New(scope, "PointLight", {
		Color = Look.LAKE_LAMP,
		Range = LAMP,
		Brightness = 0,
		Shadows = false,
		Parent = above,
	})
	local lakeStep = -1

	--- Shows the heat of a piece.
	local function paint(cell: Cell, t: number)
		local reached = Timeline.front(kind, cell.Stream, t)
		if t < cell.Stream.From or reached < cell.Out then
			return
		end
		-- One that is stopped cools while it sinks.
		local heat = Timeline.heat(kind, cell.Stream, cell.Out, t) * stage.Left
		local come = smooth(0, 0.09 * kind.Radius, reached - cell.Out)
		local step = math.round(heat * STEPS) + 100 * math.round(come * 10)
		if step == cell.Step then
			return
		end
		if cell.Step < 0 then
			cell.Part.Transparency = 0
			for _, bank in cell.Banks do
				bank.Transparency = 0
			end
			for _, light in { cell.Gleam :: any, cell.Cast :: any } do
				light:Emit(1)
			end
		end
		cell.Step = step
		local grown = 0.35 + 0.65 * come
		cell.Mesh.Scale = Vector3.new(grown, grown, 0.7 + 0.3 * come)
		local material = if heat > CRACKED
			then Enum.Material.Neon
			elseif heat > COLD then Enum.Material.CrackedLava
			else Enum.Material.Basalt
		cell.Part.Material = material
		cell.Part.Color = if material == Enum.Material.Neon
			then Kit.heat(
				0.16 + 0.5 * heat + WAVE * math.noise(cell.Stream.Seed, WAVES * cell.Out - 0.45 * t, 0.5)
			)
			elseif material == Enum.Material.CrackedLava then Look.CRACKED
			else BLACK
		if cell.Cast then
			cell.Cast.Color = Kit.glow(0.28 + 0.3 * heat)
			cell.Cast.LightEmission = 0.4 + 0.6 * stage.Night
			cell.Cast.Transparency =
				NumberSequence.new(1 - (0.12 + 0.3 * stage.Night) * smooth(0.04, 0.6, heat) * come)
		end
		if cell.Gleam then
			cell.Gleam.Color = Kit.glow(0.42 + 0.58 * heat)
			cell.Gleam.Brightness = 1 + 1.3 * heat
			cell.Gleam.LightEmission = 0.3 + 0.5 * stage.Night
			cell.Gleam.Transparency = NumberSequence.new(1 - 0.95 * smooth(0.04, 0.5, heat) * come)
		end
	end

	local turn = 0
	local moved: { BasePart }, frames: { CFrame } = {}, {}
	return function(t)
		-- The one that just came sees all of it at once.
		for _ = 1, if turn == 0 then #cells else AT_ONCE do
			turn = turn % #cells + 1
			paint(cells[turn], t)
		end

		table.clear(moved)
		table.clear(frames)
		-- Crust floats on for as long as something runs, and then stays where it is.
		local stops = wane + Timeline.WANE
		local ridden = if t < stops then t else stops + 3 * (1 - math.exp(-(t - stops) / 3))
		local lift = stage.Origin + Vector3.new(0, stage.Sunk, 0)
		for _, plate in plates do
			local stream = plate.Stream
			if t < stream.From then
				continue
			end
			local ride = (plate.Phase + ridden / RIDE) % 1
			local out = kind.Crater + (Timeline.front(kind, stream, t) - kind.Crater) * ride ^ 0.8
			local angle, wide = Timeline.course(kind, stream, out)
			local place, normal = surface(angle + plate.Side * wide / out, out)
			-- It forms on the way, and is broken up at the front.
			local grown = smooth(0.06, 0.35, ride) * (1 - smooth(0.93, 1, ride))
			local size = 1.35 * plate.Size * grown
			plate.Part.Transparency = if grown > 0.05 then 0 else 1
			if ridden == t or t - stops < 12 then
				plate.Part.Size = Vector3.new(
					math.max(size * 1.2, 0.05),
					math.max(0.26 * size, 0.05),
					math.max(size * plate.Long, 0.05)
				)
				local shown = math.round(8 * smooth(0.1, 0.9, ride))
				if shown ~= plate.Shown then
					plate.Shown = shown
					plate.Part.Color = HOT:Lerp(plate.Cold, shown / 8)
				end
			end
			table.insert(moved, plate.Part)
			table.insert(
				frames,
				Kit.upright(
					place + normal * 0.075 * wide + lift,
					normal,
					plate.Turn + 1.5 * math.noise(plate.Turn, 0.2 * ridden)
				)
					* CFrame.Angles(
						0.09 * math.sin(1.3 * ridden + plate.Turn),
						0,
						0.09 * math.sin(1.1 * ridden + 2 * plate.Turn)
					)
			)
		end
		if #moved > 0 then
			Workspace:BulkMoveTo(moved, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end

		for _, front in fronts do
			local stream = front.Stream
			if t < stream.From then
				continue
			end
			local out = Timeline.front(kind, stream, t)
			local heat = Timeline.heat(kind, stream, out - 0.02 * kind.Radius, t) * stage.Left
			local place, normal, wide = onStream(stream, out)
			if front.Smoke.Enabled ~= (heat > 0.1) then
				front.Smoke.Enabled = heat > 0.1
				front.Light:Clear()
				if heat > 0.1 then
					front.Light:Emit(1)
				end
			end
			front.Place.Position = place + normal * 0.45 * wide
			local flicker = 0.85 + 0.3 * math.noise(stream.Seed, 2.3 * t)
			front.Light.LightEmission = 0.3 + 0.7 * stage.Night
			front.Light.Transparency =
				NumberSequence.new(1 - math.clamp((0.12 + 0.13 * stage.Night) * heat * flicker, 0, 1))
			if front.Lamp then
				front.Lamp.Brightness = 3.4 * heat * flicker
			end
		end

		local heat = Timeline.lake(kind, t) * stage.Left
		local flicker = 0.88 + 0.24 * math.noise(stage.Seed, 1.7 * t)
		local bright = math.clamp(heat * flicker * (0.6 + 0.5 * stage.Power), 0, 1)
		local step = math.round(bright * 40)
		if step ~= lakeStep then
			if lakeStep < 0 then
				shine:Emit(1)
				for _, swirl in swirls do
					swirl.Light:Emit(1)
				end
			end
			lakeStep = step
			lake.Color = Kit.heat(0.1 + 0.55 * bright)
			lake.Material = if heat > 0.1 then Enum.Material.Neon else Enum.Material.Basalt
			-- Light that is added to a blue sky turns pink.
			shine.LightEmission = 0.2 + 0.8 * stage.Night
			local color = Look.LAKE_BY_DAY:Lerp(Look.LAKE_LAMP, stage.Night)
			shine.Color, lamp.Color = Kit.color(color), color
			shine.Transparency = NumberSequence.new(1 - (0.09 + 0.55 * stage.Night) * bright)
			-- It lights smoke as well, which would all be red in the sun.
			lamp.Brightness = (1.5 + 2.7 * stage.Night) * bright
			for _, swirl in swirls do
				swirl.Light.Color = Kit.glow(0.3 + 0.7 * bright)
				swirl.Light.Transparency = NumberSequence.new(1 - 0.9 * bright)
			end
		end
		for _, swirl in swirls do
			local angle = swirl.Angle + 0.12 * t
			swirl.Place.Position =
				Vector3.new(math.cos(angle) * swirl.Out, level + 0.8, math.sin(angle) * swirl.Out)
		end
	end
end
