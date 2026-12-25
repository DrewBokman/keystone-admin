--!strict
--[[
	The wave: a steep front of water, or of snow, that tumbles over itself all the time. It is built in columns next to one another
	that belong to places on the map, close ones near the camera and wide ones further out, up to where nobody can tell.

	Each has a round body, broad falls of foam that run down over its front and hide it, foam that tumbles over its top and
	piles up at its foot, water that is thrown into the air, and spray over all of it.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local AWAY = CFrame.new(0, -5000, 0)
--- Studs that a column is wide near the camera, and further out.
local NARROW, WIDE = 13, 39
--- The body is made of two rolls of water behind each other, round so that the light goes softly over them: how thick they
--- are and how high their top is, of the crest, how far behind the foot of the wave they begin, and how uneven they are.
local ROLLS = {
	{ Thick = 1.12, Top = 1.08, Back = 0.02, Rough = 0.13 },
	{ Thick = 1.0, Top = 0.93, Back = 0.8, Rough = 0.07 },
}
--- How far behind the foot the water ends in them, of the crest.
local INSIDE = 0.7
--- Studs from the camera at which a roll isn't drawn.
local CLOSE = 3
--- Studs from the camera at which the body of one of loose heaps is clear, and from which on it is all there, and how much
--- farther that is for each stud that it is high.
local BARE, BARE_HIGH = NumberRange.new(45, 90), NumberRange.new(3, 6)
--- Parts of its usual height below which there is nothing, and by which rolls grow and shrink at once.
local LEAST, STEP = 0.06, 0.05

type Column = {
	Index: number,
	Holder: BasePart,
	Foot: BasePart,
	Emitters: { { Emitter: ParticleEmitter, Rate: number, IsClear: boolean } },
	Falls: { Beam },
	Set: any,
	--- Where its parts are in the list of all, and what the water knows of it.
	First: number,
	Place: Stage.Column,
	IsOn: boolean,
	--- How much of its falls is hidden.
	Folded: number,
	--- How clear its body is.
	Bare: number,
}

--- How else it can be, for what isn't a wave of a flood all the time.
export type Options = {
	--- Studs that it is made for, which its foam is as large as. It gets as high as the surge says where it is.
	Crest: number?,
	--- 0 to 1: how much of it is there right now. The water still ends where it would be.
	Share: ((t: number) -> number)?,
	--- How much more or less foam it throws up.
	Rate: number?,
	--- Whether its body is left out close to the camera, for what is made of heaps there, since a roll looks like a pipe.
	IsLoose: boolean?,
}

return function(scope: Scope.Scope, stage: Stage.Stage, options: Options?): (camera: Camera, dt: number) -> ()
	local tier, surge, Look = stage.Tier, stage.Surge, stage.Look
	local crest = (options and options.Crest) or surge.Crest
	local shareOf, foams = options and options.Share, (options and options.Rate) or 1
	local isLoose = options ~= nil and options.IsLoose == true
	local bareFrom, bareTo = BARE.Min + BARE_HIGH.Min * crest, BARE.Max + BARE_HIGH.Max * crest
	--- What is left out right in front of the camera, where a few pieces of the foam of a very high one fill the screen.
	local spares = if options then 0.75 * Timeline.smooth(18, 60, crest) else 0
	--- Studs from the foot of the wave to its top.
	local long = 1.25 * crest + 5
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local random = Random.new(surge.Seed + 5)
	local columns: { Column } = {}
	--- The pieces of its body with their colors, and whether they are the ones for a camera under water.
	local bodies: { { Part: BasePart, Color: Color3 } } = {}
	local isBelow = false
	local frame = stage.Frame

	local function track(part: BasePart): number
		table.insert(parts, part)
		table.insert(frames, AWAY)
		return #parts
	end

	local function build(set: any, index: number)
		local wide, size = set.Wide, crest * set.Size
		local first = #parts + 1
		for number, roll in ROLLS do
			for _, shape in { Enum.PartType.Cylinder, Enum.PartType.Ball } do
				local part: BasePart = Kit.part(scope, "Part", {
					Name = "Wave",
					Shape = shape,
					Size = Vector3.one * roll.Thick * crest,
					Color = Look.WAVE:Lerp(Look.WATER, number - 1),
					Material = Enum.Material.SmoothPlastic,
					CFrame = AWAY,
					Parent = stage.Base,
				})
				track(part)
				table.insert(stage.Pieces, part)
				table.insert(bodies, { Part = part, Color = part.Color })
			end
		end
		local holder: BasePart = Kit.part(scope, "Part", {
			Name = "Top",
			Transparency = 1,
			Size = Vector3.new(0.45 * long, 0.25 * crest, wide),
			CFrame = AWAY,
			Parent = stage.Base,
		})
		-- It is only ever placed, so what it throws up has to be told that it moves, or that would stay behind.
		holder.AssemblyLinearVelocity = frame.XVector * surge.Speed(surge.Warn + 1)
		local foot: BasePart = Kit.part(scope, "Part", {
			Name = "Foot",
			Transparency = 1,
			Size = Vector3.new(0.35 * long, 0.12 * crest, wide),
			CFrame = AWAY,
			Parent = stage.Base,
		})
		track(holder)
		track(foot)
		local radius = ROLLS[1].Thick * crest / 2
		local falls: { Beam } = {}
		-- Broad ones would look like a fan from the side.
		local broad = math.min(wide, 17)
		for number = 1, tier.Falls do
			-- One behind the other over the whole width, each with its own speed, so they never look the same twice.
			local aside = ((number - 0.5 + random:NextNumber(-0.3, 0.3)) / tier.Falls - 0.5) * wide
			local from: Attachment = New(scope, "Attachment", {
				CFrame = CFrame.new(-0.05 * radius, 0.05 * crest, aside),
				Parent = holder,
			})
			-- Its X axis is where the fall goes: straight down.
			local to: Attachment = New(scope, "Attachment", {
				CFrame = CFrame.new(
					random:NextNumber(0.1, 0.3) * radius,
					0,
					aside + random:NextNumber(-2, 2)
				) * CFrame.Angles(0, 0, -math.pi / 2),
				Parent = foot,
			})
			falls[number] = New(scope, "Beam", {
				Name = "Falls",
				Attachment0 = from,
				Attachment1 = to,
				CurveSize0 = random:NextNumber(1.25, 1.5) * radius,
				CurveSize1 = 1.2 * radius,
				Segments = 7,
				FaceCamera = true,
				Texture = Kit.SMOKE,
				TextureMode = Enum.TextureMode.Wrap,
				TextureLength = random:NextNumber(0.7, 1.3) * crest,
				TextureSpeed = random:NextNumber(1, 1.7),
				Width0 = broad * random:NextNumber(0.7, 1),
				Width1 = broad * random:NextNumber(0.9, 1.3),
				Color = Look.FALLS,
				LightInfluence = 1,
				LightEmission = 0,
				Transparency = Kit.fade({ 0, 0, 0.14, 1, 0.85, 0.95, 1, 0.4 }),
				Enabled = false,
				Parent = holder,
			})
		end
		local spray = tier.Spray * set.Rate * foams
		local gravity = Vector3.new(0, -1, 0)
		local function emitter(rate: number, parent: BasePart, properties: { [string]: any })
			local made = Kit.emitter(scope, properties)
			made.Parent = parent
			return { Emitter = made, Rate = rate * spray, IsClear = properties.Texture == Kit.PUFF }
		end
		local all = {
			-- What falls over the top and runs down the front, in long streaks.
			emitter(2.6, holder, {
				Name = "Roll",
				Texture = Kit.SMOKE,
				Color = Look.ROLL,
				LockedToPart = true,
				Orientation = Enum.ParticleOrientation.VelocityParallel,
				Rotation = NumberRange.new(-12, 12),
				Squash = Kit.numbers({ 0, -0.3, 1, -1.1 }),
				EmissionDirection = Enum.NormalId.Right,
				Speed = NumberRange.new(0.5 * crest, 1.5 * crest),
				SpreadAngle = Vector2.new(24, 24),
				Acceleration = gravity * 2.6 * crest,
				Lifetime = NumberRange.new(0.6, 1),
				Size = Kit.numbers({ 0, 0.22, 0.4, 0.4, 1, 0.5 }, size, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.12, 1, 0.6, 0.85, 1, 0 }),
			}),
			-- What piles up at the foot.
			emitter(3, foot, {
				Name = "Boil",
				Texture = Kit.SMOKE,
				Color = Look.BOIL,
				LockedToPart = true,
				EmissionDirection = Enum.NormalId.Top,
				Speed = NumberRange.new(0.1 * crest, 0.7 * crest),
				SpreadAngle = Vector2.new(50, 50),
				Acceleration = gravity * 1.1 * crest,
				Lifetime = NumberRange.new(0.45, 0.9),
				RotSpeed = NumberRange.new(-120, 120),
				Size = Kit.numbers({ 0, 0.2, 0.5, 0.42, 1, 0.5 }, size, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.2, 1, 0.6, 0.8, 1, 0 }),
			}),
			-- What is left on the water behind it.
			emitter(1.6, holder, {
				Name = "Wake",
				Texture = Kit.SMOKE,
				Color = Look.WAKE,
				EmissionDirection = Enum.NormalId.Top,
				Speed = NumberRange.new(0, 0.25 * crest),
				SpreadAngle = Vector2.new(60, 60),
				VelocityInheritance = 0.5,
				Drag = 1.4,
				Acceleration = gravity * 0.2 * crest,
				Lifetime = NumberRange.new(1.2, 2.4),
				RotSpeed = NumberRange.new(-50, 50),
				Size = Kit.numbers({ 0, 0.3, 1, 0.75 }, size, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.1, 0.85, 0.5, 0.45, 1, 0 }),
			}),
			emitter(0.45, holder, {
				Name = "Spray",
				Texture = Kit.SMOKE,
				Color = Look.SPRAY,
				EmissionDirection = Enum.NormalId.Top,
				Speed = NumberRange.new(0.2 * crest, 1.1 * crest),
				SpreadAngle = Vector2.new(28, 28),
				VelocityInheritance = 0.75,
				Drag = 0.8,
				Acceleration = gravity * 1.2 * crest,
				Lifetime = NumberRange.new(1, 1.9),
				RotSpeed = NumberRange.new(-40, 40),
				Size = Kit.numbers({ 0, 0.2, 1, 0.75 }, size, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.15, 0.4, 0.5, 0.2, 1, 0 }),
			}),
		}
		if set.Hole == 0 then
			-- Nobody can see these from afar.
			for _, one in
				{
					-- Lumps of foam that tumble with it.
					emitter(1.6, holder, {
						Name = "Lumps",
						Texture = Kit.SMOKE,
						Color = Look.LUMPS,
						LockedToPart = true,
						EmissionDirection = Enum.NormalId.Right,
						Speed = NumberRange.new(0.3 * crest, 1.5 * crest),
						SpreadAngle = Vector2.new(50, 50),
						Acceleration = gravity * 2.2 * crest,
						Lifetime = NumberRange.new(0.5, 1.1),
						RotSpeed = NumberRange.new(-200, 200),
						Size = Kit.numbers({ 0, 0.07, 0.4, 0.15, 1, 0.2 }, size, 0.6),
						Transparency = Kit.fade({ 0, 0, 0.15, 0.8, 0.6, 0.6, 1, 0 }),
					}),
					emitter(1.4, foot, {
						Name = "Fringe",
						Texture = Kit.SMOKE,
						Color = Look.LUMPS,
						LockedToPart = true,
						EmissionDirection = Enum.NormalId.Top,
						Speed = NumberRange.new(0.1 * crest, 1 * crest),
						SpreadAngle = Vector2.new(60, 60),
						Acceleration = gravity * 1.8 * crest,
						Lifetime = NumberRange.new(0.4, 0.9),
						RotSpeed = NumberRange.new(-200, 200),
						Size = Kit.numbers({ 0, 0.07, 0.5, 0.15, 1, 0.2 }, size, 0.6),
						Transparency = Kit.fade({ 0, 0, 0.2, 0.8, 0.6, 0.6, 1, 0 }),
					}),
					-- Water in the air.
					emitter(1.2, holder, {
						Name = "Drops",
						Texture = Kit.PUFF,
						Color = Look.DROPS,
						EmissionDirection = Enum.NormalId.Top,
						Speed = NumberRange.new(1.0 * crest, 3.1 * crest),
						SpreadAngle = Vector2.new(35, 35),
						VelocityInheritance = 0.8,
						Acceleration = gravity * 5 * crest,
						Lifetime = NumberRange.new(0.6, 1.1),
						RotSpeed = NumberRange.new(-200, 200),
						Size = Kit.numbers({ 0, 0.014, 1, 0.026 }, size, 0.7),
						Transparency = Kit.fade({ 0, 0, 0.1, 0.9, 0.7, 0.6, 1, 0 }),
					}),
				}
			do
				table.insert(all, one)
			end
		end
		table.insert(
			columns,
			{
				Index = index,
				Holder = holder,
				Foot = foot,
				Emitters = all,
				Set = set,
				First = first,
				Falls = falls,
				Place = { Z = 0, Wide = wide, Inside = 0, IsThere = false },
				IsOn = false,
				Bare = 0,
				Folded = 0,
			} :: Column
		)
	end

	local near = {
		Wide = NARROW,
		Count = tier.Lumps,
		Hole = 0,
		Rate = 1,
		Size = 1,
	}
	local far = {
		Wide = WIDE,
		Count = math.ceil(tier.Lumps / 2) + 6,
		Hole = tier.Lumps * NARROW / 2,
		Rate = 0.9,
		Size = 1.7,
	}
	for _, set in { near, far } do
		for index = 1, set.Count do
			build(set, index)
		end
	end

	for index, column in columns do
		stage.Columns[index] = column.Place
	end

	--- How high it is there, as a part of what it is made for, how much of that is there now, and how high the ground is.
	local function tallOf(front: number, z: number, t: number): (number, number, number)
		local high = surge.At(front, z).Crest
		local tall = if high then high / crest else 1
		local ground = if surge.Ground then surge.Ground(front, z) else 0
		return tall, if shareOf then tall * shareOf(t) else tall, ground
	end

	--- The middle of each roll on the line between two columns, and how high it is there.
	local function edge(z: number, t: number, grown: number): { Vector3 }
		-- A little smoother than the wave is, since round pieces show every bend.
		local front = 0.5 * surge.Front(z, t) + 0.25 * (surge.Front(z - 9, t) + surge.Front(z + 9, t))
		local _, tall, ground = tallOf(front, z, t)
		local high = crest * tall
		local knots = {}
		for number, roll in ROLLS do
			local rough = math.noise(z / 42, 0.9 * t, number * 7.3 + surge.Seed)
			local bulge = math.noise(z / 70 + 40, 1.1 * t, number * 3.1 + surge.Seed)
			knots[number] = Vector3.new(
				front - high * (roll.Back + roll.Thick / 2 + 0.14 * bulge),
				ground + high * (grown * (roll.Top + roll.Rough * rough) - roll.Thick / 2),
				z
			)
		end
		return knots
	end

	return function(_, _)
		local t = stage.T
		local eye = stage.Eye
		local isThere = t > surge.Warn - 0.3 and stage.Front < surge.Ends + 900
		-- It rises out of the ground where it begins, and collapses when somebody stops it.
		local grown = surge.Grown(t) * stage.Left
		-- From below, some light comes through it.
		if isBelow ~= (stage.Under > 0) then
			isBelow = not isBelow
			for _, body in bodies do
				body.Part.Color = if isBelow then body.Color:Lerp(Look.CEILING, 0.6) else body.Color
			end
		end
		local edges: { [number]: { Vector3 } } = {}
		local fronts: { [number]: number } = {}
		for _, column in columns do
			local set = column.Set
			local wide, count = set.Wide, set.Count
			-- The place on the map that this column has for now.
			local start = math.floor(eye.Z / wide - count / 2) + 1
			local place = start + (column.Index - start) % count
			local z = (place + 0.5) * wide
			local aside = math.abs(z - eye.Z)
			local first = column.First
			column.Place.IsThere = isThere and aside >= set.Hole - 0.5 * wide
			local z0, z1 = place * wide, (place + 1) * wide
			local front0, front1, whole, tall, ground = 0, 0, 0, 0, 0
			if column.Place.IsThere then
				front0, front1 = fronts[z0] or surge.Front(z0, t), fronts[z1] or surge.Front(z1, t)
				fronts[z0], fronts[z1] = front0, front1
				whole, tall, ground = tallOf((front0 + front1) / 2, z, t)
				column.Place.Z = z
				column.Place.Inside = math.min(front0, front1) - INSIDE * crest * whole
			end
			local isOn = column.Place.IsThere and tall > LEAST
			if column.IsOn ~= isOn then
				column.IsOn = isOn
				for _, fall in column.Falls do
					fall.Enabled = column.IsOn
				end
				for _, one in column.Emitters do
					one.Emitter.Enabled = column.IsOn
				end
			end
			if not column.IsOn then
				for index = first, first + 2 * #ROLLS + 1 do
					frames[index] = AWAY
				end
				continue
			end
			local left, right = edges[z0] or edge(z0, t, grown), edges[z1] or edge(z1, t, grown)
			edges[z0], edges[z1] = left, right
			local distance = math.sqrt(((front0 + front1) / 2 - eye.X) ^ 2 + aside ^ 2)
			local bare = if isLoose
				then math.round((1 - Timeline.smooth(bareFrom, bareTo, distance)) * 10) / 10
				else 0
			if bare ~= column.Bare then
				column.Bare = bare
				for index = first, first + 2 * #ROLLS - 1 do
					parts[index].Transparency = bare
				end
			end
			local high = crest * tall
			local stepped = crest * math.ceil(tall / STEP) * STEP
			for number, roll in ROLLS do
				local a, b = left[number], right[number]
				local index = first + 2 * (number - 1)
				-- Every stud is close enough: the balls between them cover the ends.
				local size = Vector3.new(math.round((b - a).Magnitude), 1, 1)
					* Vector3.new(1, roll.Thick * stepped, roll.Thick * stepped)
				if parts[index].Size ~= size then
					parts[index].Size = size
				end
				if parts[index + 1].Size.X ~= size.Y then
					parts[index + 1].Size = Vector3.one * size.Y
				end
				local along = (b - a).Unit
				frames[index] = frame
					* CFrame.fromMatrix((a + b) / 2, along, (Vector3.yAxis - along * along.Y).Unit)
				frames[index + 1] = frame * CFrame.new(b)
				-- Whoever is in it only sees white water, and no roll from the inside.
				local middle = (a + b) / 2
				local isAround = math.abs(middle.X - eye.X) < 0.5 * roll.Thick * high + CLOSE
					and eye.Y < middle.Y + 0.5 * roll.Thick * high + 1
				if bare >= 1 or isAround and aside < wide + CLOSE then
					frames[index], frames[index + 1] = AWAY, AWAY
				end
			end
			local front = (front0 + front1) / 2
			local turn = CFrame.Angles(0, math.atan((front1 - front0) / wide), 0)
			local at = CFrame.new(front, 0, z) * turn
			local top = (left[1].Y + right[1].Y) / 2 + ROLLS[1].Thick * high / 2
			frames[first + 2 * #ROLLS] = frame * at * CFrame.new(-0.6 * high, top - 0.05 * high, 0)
			frames[first + 2 * #ROLLS + 1] = frame * at * CFrame.new(0, ground + 0.06 * high, 0)
			-- The most where it is best seen: not right in front of the camera, where little fills the screen, and less
			-- once it runs away, when mostly its back is seen.
			local much = stage.Strain
				* math.min(tall, 1.3)
				* (0.9 + 0.6 * Timeline.smooth(8, 45, distance))
				* (1 - 0.35 * Timeline.smooth(60, 130, distance))
				* (1 - 0.7 * Timeline.smooth(200, 700, distance))
				* (if front > eye.X then 1 - 0.7 * Timeline.smooth(100, 260, distance) else 1)
				* (1 - spares * (1 - Timeline.smooth(0.3 * crest, 1.5 * crest, distance)))
			-- Lumps with a clear edge look wrong right in front of the camera, so what is there is soft.
			local clear = Timeline.smooth(18, 60, distance)
			-- Falls are bands that turn to the camera. Right next to it one would see them fold.
			local folded = math.round((1 - Timeline.smooth(8, 24, distance)) * 20) / 20
			if folded ~= column.Folded then
				column.Folded = folded
				for _, fall in column.Falls do
					fall.LocalTransparencyModifier = folded
				end
			end
			for _, one in column.Emitters do
				one.Emitter.Rate = one.Rate * much * (if one.IsClear then clear else 1)
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
