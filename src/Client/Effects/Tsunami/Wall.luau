--!strict
--[[
	The wave before it breaks: a wall of dark water as wide as the map. Far out it is a long swell with a white edge. The closer it
	is, the higher and steeper it gets, until its front is hollow and its lip hangs over. When it breaks, it comes down into the
	white water of Effects/Flood/Wave, which goes on alone.

	It stands in columns next to one another that belong to places on the map, close ones near the camera and wide ones further
	out. Each is a row of plates from the foot to the lip and down its back, so its front really is hollow. They let no light
	through, which many layers of glass couldn't be drawn with on a phone. That the sun shines through the top of it is painted.
]]

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(Client.Effects.Flood.Stage)
local Timeline = require(Client.Parent.Shared.TsunamiTimeline)
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = FloodTimeline.smooth
local AWAY = CFrame.new(0, -5000, 0)
--- Studs that a column is wide near the camera, and to each side that all of them reach.
local NARROW, REACHES = 17, 1020
--- The front from the foot to the lip, in parts of the height: ahead of the foot, and up. As a swell far out, and as a wall that
--- is about to break. The last one is where the lip curls down.
local SWELL = {
	Vector2.new(0.55, -0.05),
	Vector2.new(0.34, 0.14),
	Vector2.new(0.12, 0.4),
	Vector2.new(-0.06, 0.66),
	Vector2.new(-0.2, 0.86),
	Vector2.new(-0.34, 0.97),
	Vector2.new(-0.36, 0.95),
}
local HOLLOW = {
	Vector2.new(0.16, -0.05),
	Vector2.new(-0.05, 0.14),
	Vector2.new(-0.17, 0.38),
	Vector2.new(-0.18, 0.63),
	Vector2.new(-0.07, 0.86),
	Vector2.new(0.14, 1),
	Vector2.new(0.32, 0.9),
}
--- The top of its back, and where that gets to the water behind it.
local BACKS = { Vector2.new(-0.55, 0.9), Vector2.new(-1.5, 0) }
--- Rows of plates in its front, near the camera and further out.
local ROWS: { [string]: { number } } = { low = { 5, 4 }, medium = { 7, 5 }, high = { 10, 6 } }
--- Studs that a plate is thick, as a part of the height, and how much longer than its place.
local THICK, OVERLAP = 0.09, 1.05
--- Parts of its height that it is uneven, and studs over which that changes.
local UNEVEN, OVER = 0.09, 120
--- What is left of its height after breaking when it has gone under the foam.
local GONE = 0.2

--- A point of a profile, from 0 at the foot to 1 at the end of the lip, on a smooth line through its knots.
local function curve(profile: { Vector2 }, share: number): Vector2
	local at = share * (#profile - 1) + 1
	local index = math.clamp(at // 1, 1, #profile - 1)
	local u = at - index
	local b, c = profile[index], profile[index + 1]
	local a, d = profile[index - 1] or b, profile[index + 2] or c
	return (
		(b * 2)
		+ (c - a) * u
		+ (a * 2 - b * 5 + c * 4 - d) * (u * u)
		+ (b * 3 - a - c * 3 + d) * (u * u * u)
	) * 0.5
end

--- The same for colors.
local function shade(colors: { Color3 }, share: number): Color3
	local at = share * (#colors - 1) + 1
	local index = math.clamp(at // 1, 1, #colors - 1)
	return colors[index]:Lerp(colors[index + 1], at - index)
end

type Column = {
	Set: any,
	Index: number,
	--- Where its plates are in the list of all.
	First: number,
	Cap: number,
	Holder: number,
	Foot: number,
	Emitters: { { Emitter: ParticleEmitter, Rate: number } },
	Streaks: { { From: Attachment, To: Attachment, Beam: Beam, Shift: number } },
	IsOn: boolean,
}

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local tier, surge, Look, frame = stage.Tier, stage.Surge, stage.Look, stage.Frame
	local isLow = tier.Name == "low"
	local whole, breaks = surge.Crest, Timeline.BREAKS
	local falls = breaks + GONE * (surge.Ends - breaks)
	local random = Random.new(surge.Seed + 21)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	--- The plates of its front with how far up they are, for what the light does to them.
	local plates: { { Part: BasePart, Share: number, Shade: number } } = {}
	local columns: { Column } = {}

	local function add(properties: { [string]: any }): number
		properties.CFrame = AWAY
		properties.Parent = stage.Base
		local part: BasePart = Kit.part(scope, "Part", properties)
		table.insert(parts, part)
		table.insert(frames, AWAY)
		return #parts
	end

	local function build(set: any, index: number)
		local wide = set.Wide
		local first = #parts + 1
		local rows: number = set.Rows
		for row = 1, rows + #BACKS do
			local own = add({
				Name = "Wall",
				Material = Enum.Material.SmoothPlastic,
				Color = Look.BACK,
				Reflectance = 0.06,
				-- Its shadow runs ahead of it.
				CastShadow = tier.Name == "high" and set.Hole == 0,
				Size = Vector3.one,
			})
			table.insert(stage.Pieces, parts[own])
			if row <= rows then
				table.insert(plates, {
					Part = parts[own],
					Share = (row - 0.5) / rows,
					Shade = random:NextNumber(-0.02, 0.02),
				})
			end
		end
		local cap = add({
			Name = "Cap",
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.SmoothPlastic,
			Color = Look.CAP,
			Size = Vector3.one,
		})
		table.insert(stage.Pieces, parts[cap])
		local holder =
			add({ Name = "Lip", Transparency = 1, Size = Vector3.new(0.12 * whole, 0.16 * whole, wide) })
		local foot = add({ Name = "Foot", Transparency = 1, Size = Vector3.new(0.3 * whole, 1, wide) })
		parts[holder].AssemblyLinearVelocity = frame.XVector * surge.Speed(surge.Warn + 1)
		local rate = tier.Spray * set.Rate
		local size = whole * set.Size
		local function emitter(parent: number, share: number, properties: { [string]: any })
			properties.Texture = Kit.SMOKE
			local made = Kit.emitter(scope, properties)
			made.Parent = parts[parent]
			return { Emitter = made, Rate = share * rate }
		end
		local all = {
			-- Foam that tumbles over the lip.
			emitter(holder, if isLow then 1.5 else 4.2, {
				Name = "Lip",
				Color = Look.ROLL,
				LockedToPart = true,
				EmissionDirection = Enum.NormalId.Right,
				Speed = NumberRange.new(0, 0.35 * whole),
				SpreadAngle = Vector2.new(60, 60),
				Acceleration = Vector3.new(0, -0.55 * whole, 0),
				Lifetime = NumberRange.new(0.6, 1.2),
				RotSpeed = NumberRange.new(-90, 90),
				Size = Kit.numbers({ 0, 0.1, 0.5, 0.19, 1, 0.24 }, size, 0.5),
				Transparency = Kit.fade({ 0, 0, 0.12, 1, 0.6, 0.85, 1, 0 }),
			}),
			-- Spray that the wind tears off it and blows back over it, in the light.
			emitter(holder, 0.7, {
				Name = "Mist",
				Color = Look.MIST,
				LightEmission = 0.15,
				EmissionDirection = Enum.NormalId.Top,
				Speed = NumberRange.new(0.15 * whole, 0.55 * whole),
				SpreadAngle = Vector2.new(35, 35),
				VelocityInheritance = 0.55,
				Drag = 0.7,
				Acceleration = frame.XVector * -0.5 * whole + Vector3.new(0, -0.12 * whole, 0),
				Lifetime = NumberRange.new(1.4, 2.8),
				RotSpeed = NumberRange.new(-30, 30),
				Size = Kit.numbers({ 0, 0.1, 0.4, 0.34, 1, 0.75 }, size, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.12, 0.42, 0.5, 0.2, 1, 0 }),
			}),
			-- Water that is torn up at its foot.
			emitter(foot, if isLow then 0.8 else 2.4, {
				Name = "Boil",
				Color = Look.BOIL,
				LockedToPart = true,
				EmissionDirection = Enum.NormalId.Top,
				Speed = NumberRange.new(0.04 * whole, 0.22 * whole),
				SpreadAngle = Vector2.new(50, 50),
				Acceleration = Vector3.new(0, -0.35 * whole, 0),
				Lifetime = NumberRange.new(0.5, 1),
				RotSpeed = NumberRange.new(-80, 80),
				Size = Kit.numbers({ 0, 0.1, 0.5, 0.2, 1, 0.24 }, size, 0.4),
				Transparency = Kit.fade({ 0, 0, 0.2, 0.9, 0.6, 0.6, 1, 0 }),
			}),
		}
		local streaks = {}
		for number = 1, if set.Hole == 0 then math.min(tier.Falls, 3) elseif isLow then 0 else 1 do
			-- Foam that the wave draws up its hollow front.
			local from: Attachment = New(scope, "Attachment", { Parent = stage.Base })
			local to: Attachment = New(scope, "Attachment", { Parent = stage.Base })
			streaks[number] = {
				From = from,
				To = to,
				Shift = random:NextNumber(-0.5, 0.5),
				Beam = New(scope, "Beam", {
					Name = "Streak",
					Attachment0 = from,
					Attachment1 = to,
					Segments = 8,
					FaceCamera = true,
					Texture = Kit.SMOKE,
					TextureMode = Enum.TextureMode.Wrap,
					TextureLength = random:NextNumber(0.5, 0.9) * whole,
					TextureSpeed = random:NextNumber(0.25, 0.5),
					Width0 = 0.5 * wide * random:NextNumber(0.5, 1),
					Width1 = 0.9 * wide * random:NextNumber(0.6, 1),
					Color = Look.STREAK,
					LightInfluence = 1,
					Transparency = Kit.fade({ 0, 0, 0.2, 0.2, 0.7, 0.45, 1, 0.8 }),
					Enabled = false,
					Parent = stage.Base,
				}),
			}
		end
		table.insert(
			columns,
			{
				Set = set,
				Index = index,
				First = first,
				Cap = cap,
				Holder = holder,
				Foot = foot,
				Emitters = all,
				Streaks = streaks,
				IsOn = false,
			} :: Column
		)
	end

	local reach = tier.Lumps * NARROW / 2
	local many = math.ceil(tier.Lumps / 2) + 5
	local wide = math.ceil(2 * REACHES / many)
	for _, set in
		{
			{ Wide = NARROW, Count = tier.Lumps, Hole = 0, Rate = 1, Size = 1, Rows = ROWS[tier.Name][1] },
			{ Wide = wide, Count = many, Hole = reach, Rate = 1, Size = 1.6, Rows = ROWS[tier.Name][2] },
		}
	do
		for index = 1, set.Count do
			build(set, index)
		end
	end

	--- How much light comes through it: all when the sun is right behind it.
	local lit, litAt = -1, -math.huge
	local function light()
		local sun = Lighting:GetSunDirection()
		local behind = smooth(-0.2, 0.75, -sun:Dot(frame.XVector)) * (1 - stage.Night)
		local wanted = math.round((0.25 + 0.75 * behind) * 20) / 20
		if wanted == lit then
			return
		end
		lit = wanted
		for _, plate in plates do
			local color = shade(Look.WALL, plate.Share):Lerp(shade(Look.LIT, plate.Share), lit)
			plate.Part.Color =
				color:Lerp(Look.CAP, math.max(plate.Shade, 0)):Lerp(Look.WALL[1], math.max(-plate.Shade, 0))
		end
	end

	--- The knots of its profile on the line between two columns, in the frame of the wave.
	local function edge(z: number, rows: number, t: number, grown: number): { Vector3 }
		local front = surge.Front(z, t)
		local uneven = 1 + UNEVEN * 2 * math.noise(z / OVER, 0.12 * t, surge.Seed % 100 + 0.5)
		local left = 1 - smooth(breaks + 0.5 * (falls - breaks), falls, front)
		local tall = (surge.At(front, z).Crest :: number) * grown * uneven
		-- It gets steep on the way, and leans over when it breaks.
		local steep = smooth(-0.75 * -surge.Begins, breaks - 40, front)
		local leans = smooth(breaks - 30, falls, front)
		local line: { Vector3 } = {}
		-- What is left of it stays behind the white water that takes over.
		local x0 = front - 1.1 * leans * tall
		local low = (1 - left) * tall
		for number = 0, rows do
			local at = curve(SWELL, number / rows):Lerp(curve(HOLLOW, number / rows), steep)
			local x, y = at.X + leans * at.Y * at.Y * 0.7, at.Y * (1 - 0.45 * leans)
			line[number + 1] = Vector3.new(x0 + x * tall, y * tall - low, z)
		end
		local behind = math.max(stage.Over, 0)
		for number, at in BACKS do
			local y = if number == 1 then math.max(at.Y * tall * (1 - 0.45 * leans), behind) else behind - 0.4
			line[rows + 1 + number] = Vector3.new(x0 + at.X * tall, y - low, z)
		end
		return line
	end

	--- Lays a plate between two pairs of knots. Inside is on its lower side.
	local function lay(index: number, a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3, thick: number)
		local low, high = (a0 + b0) / 2, (a1 + b1) / 2
		local along, up = (b0 + b1 - a0 - a1) / 2, high - low
		local long, tall = along.Magnitude, up.Magnitude
		if tall < 0.05 then
			frames[index] = AWAY
			return
		end
		local z = along / long
		local out = up:Cross(z).Unit
		local y = z:Cross(out)
		local size = Vector3.new(thick, math.ceil(tall * OVERLAP * 4) / 4, math.ceil(long * 2) / 2 + 1)
		if parts[index].Size ~= size then
			parts[index].Size = size
		end
		frames[index] = frame * CFrame.fromMatrix((low + high) / 2 - out * thick / 2, out, y, z)
	end

	return function(_: Camera, _: number)
		local t, eye = stage.T, stage.Eye
		local isThere = t > surge.Warn - 0.3 and stage.Front < falls + 60
		local grown = surge.Grown(t) * stage.Left
		if t - litAt > 1 or t < litAt then
			litAt = t
			light()
		end
		local known: { [number]: { [number]: { Vector3 } } } = {}
		for _, column in columns do
			local set = column.Set
			local span, count = set.Wide, set.Count
			local start = math.floor(eye.Z / span - count / 2) + 1
			local place = start + (column.Index - start) % count
			local z = (place + 0.5) * span
			local aside = math.abs(z - eye.Z)
			local z0, z1 = place * span, (place + 1) * span
			local isOn = isThere
				and aside >= set.Hole - 0.5 * span
				and surge.Front(z, t) < falls
				and stage.Left > 0
			if column.IsOn ~= isOn then
				column.IsOn = isOn
				for _, one in column.Emitters do
					one.Emitter.Enabled = isOn
				end
				for _, streak in column.Streaks do
					streak.Beam.Enabled = isOn
				end
			end
			if not isOn then
				for index = column.First, column.Foot do
					frames[index] = AWAY
				end
				continue
			end
			local rows: number = set.Rows
			-- The two sets have lines of their own.
			local edges: { [number]: { Vector3 } } = known[set.Hole] or ({} :: any)
			known[set.Hole] = edges
			local left: { Vector3 } = edges[z0] or edge(z0, rows, t, grown)
			local right: { Vector3 } = edges[z1] or edge(z1, rows, t, grown)
			edges[z0], edges[z1] = left, right
			local front = (surge.Front(z0, t) + surge.Front(z1, t)) / 2
			local tall = (surge.At(front, z).Crest :: number) * grown
			local thick = math.max(THICK * tall, 0.6)
			for row = 1, rows + #BACKS do
				lay(column.First + row - 1, left[row], right[row], left[row + 1], right[row + 1], thick)
			end
			local steep = smooth(-0.75 * -surge.Begins, breaks - 40, front)
			local tip = rows + 1
			local a, b = left[tip], right[tip]
			local middle = (a + b) / 2
			local along = (b - a).Unit
			-- A white edge, which is all that is seen of it from far away.
			local round = math.max(tall * (0.05 + 0.02 * steep), 0.5)
			local cap = Vector3.new(math.ceil((b - a).Magnitude) + 1, round, round)
			if parts[column.Cap].Size ~= cap then
				parts[column.Cap].Size = cap
			end
			frames[column.Cap] = frame
				* CFrame.fromMatrix(middle, along, (Vector3.yAxis - along * along.Y).Unit)
			-- Foam spills over the edge, so nothing is as straight as what it is built of.
			frames[column.Holder] = frame * CFrame.new(middle + Vector3.new(0.09 * tall, 0.05 * tall, 0))
			frames[column.Foot] = frame * CFrame.new((left[1] + right[1]) / 2 + Vector3.new(0, 0.5, 0))
			local distance = math.sqrt((front - eye.X) ^ 2 + aside ^ 2)
			local much = stage.Strain
				* (0.35 + 0.65 * steep)
				* math.min(1.4 * tall / whole, 1.2)
				* (1 - smooth(breaks, breaks + 0.6 * (falls - breaks), front))
				* (1 - 0.6 * smooth(500, 1200, distance))
			for _, one in column.Emitters do
				one.Emitter.Rate = one.Rate * much
			end
			for _, streak in column.Streaks do
				local share = 0.5 + streak.Shift
				local down, up = left[1]:Lerp(right[1], share), left[rows]:Lerp(right[rows], share)
				local hollow = left[2]:Lerp(right[2], share)
				-- Its X axis is where the beam goes.
				streak.From.CFrame = CFrame.fromMatrix(
					down + Vector3.new(0.05 * tall, 0, 0),
					(hollow - down).Unit,
					Vector3.zAxis
				)
				streak.To.CFrame = CFrame.fromMatrix(
					up + Vector3.new(0.06 * tall, 0, 0),
					Vector3.new(0.75, 0.6, 0).Unit,
					Vector3.zAxis
				)
				local bend = 0.36 * tall
				streak.Beam.CurveSize0, streak.Beam.CurveSize1 = bend, bend
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
