--!strict
--[[
	The mountain: triangles of dark rock with ribs and gullies, rust red around the crater and dusty at the foot, rocks that
	lie on it, and broken blocks on the rim.

	Its slope is solid on this device, for the character that is simulated here. Everyone stands on their own, and the server
	knows where it is, see Server/Services/Mountain.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
--- Studs that a face is thick, which is all below its surface.
local THICK = 3
--- Studs across of each layer of ash on the ground, in radii of the foot.
local SKIRTS = { 4.6, 3, 3.3 }
--- Triangles thinner than this can't be seen.
local SLIVER = 0.06

local DARK, BROWN, RUST, ASH, THROAT = Look.ROCK, Look.BROWN, Look.RUST, Look.ASH, Look.THROAT

export type Cone = {
	--- Adds a part that goes up and down with the mountain, from where it is when the mountain is grown.
	Add: (part: BasePart, at: CFrame) -> (),
	--- Moves everything to where it belongs now.
	Update: () -> (),
}

return function(scope: Scope.Scope, stage: Stage.Stage): Cone
	local kind, shape, tier = stage.Kind, stage.Shape, stage.Tier
	local random = Random.new(stage.Seed + 7)
	local parts: { BasePart }, places: { CFrame }, frames: { CFrame } = {}, {}, {}
	local origin = stage.Origin
	local sunk = math.huge

	local function add(part: BasePart, at: CFrame)
		table.insert(parts, part)
		table.insert(places, at)
		part.CFrame = at + origin + Vector3.new(0, stage.Sunk, 0)
	end

	--- What the rock is like at a place.
	local function rock(place: Vector3): (Color3, Enum.Material)
		local out = (place * Kit.LEVEL).Magnitude
		local up = place.Y / kind.Height
		local patch = math.noise(stage.Seed + place.X * 0.045, place.Y * 0.045, place.Z * 0.045)
		if out < kind.Crater * 0.98 then
			return THROAT:Lerp(RUST, 0.35 + 0.5 * patch), Enum.Material.Basalt
		end
		local color = DARK:Lerp(BROWN, math.clamp(0.75 - up + 0.5 * patch, 0, 1))
		color = color:Lerp(RUST, math.clamp(1.7 * (up - 0.5) + 0.55 * patch, 0, 0.7))
		color = color:Lerp(
			ASH,
			math.clamp(0.8 * math.noise(place.Z * 0.06, stage.Seed, place.X * 0.06) - 0.1, 0, 0.3)
		)
		-- At the foot it goes over into the land.
		color = color:Lerp(stage.Soil, math.clamp(0.7 - 5 * up, 0, 0.6))
		return Kit.scale(color, random:NextNumber(0.97, 1.03)),
			if up > 0.3 then Enum.Material.Basalt else Enum.Material.Slate
	end

	local function wedge(size: Vector3, at: CFrame, color: Color3, material: Enum.Material)
		if size.Y < SLIVER or size.Z < SLIVER then
			return
		end
		add(
			Kit.part(scope, "WedgePart", {
				Name = "Slope",
				Size = size,
				Color = color,
				Material = material,
				CastShadow = tier.Shadows,
				CanCollide = true,
				Parent = stage.Base,
			}),
			at
		)
	end

	for _, face in shape.Faces do
		local a, b, c = face.A, face.B, face.C
		local color, material = rock((a + b + c) / 3)
		local normal = (b - a):Cross(c - a)
		if normal.Magnitude < 0.01 then
			continue
		end
		normal = normal.Unit * if normal.Y < 0 then -1 else 1
		-- A triangle is two wedges on both sides of the height on its longest side.
		local ab, ac, bc = b - a, c - a, c - b
		if ab.Magnitude > ac.Magnitude and ab.Magnitude > bc.Magnitude then
			a, c = c, a
		elseif ac.Magnitude > bc.Magnitude then
			a, b = b, a
		end
		ab, ac, bc = b - a, c - a, c - b
		local right = ac:Cross(ab).Unit
		local up = bc:Cross(right).Unit
		local back = bc.Unit
		local high = math.abs(ab:Dot(up))
		local below = normal * -THICK / 2
		wedge(
			Vector3.new(THICK, high, math.abs(ab:Dot(back))),
			CFrame.fromMatrix((a + b) / 2 + below, right, up, back),
			color,
			material
		)
		wedge(
			Vector3.new(THICK, high, math.abs(ac:Dot(back))),
			CFrame.fromMatrix((a + c) / 2 + below, -right, up, -back),
			color,
			material
		)
	end

	-- Rocks that lie on the slope, half in it, and more of them further down where they have rolled to.
	for index = 1, tier.Rocks do
		local angle = random:NextNumber(0, 2 * math.pi)
		local isRim = index % 4 == 0
		-- Some have rolled over the foot onto the land.
		local isLoose = index % 4 == 1
		local out = if isRim
			then kind.Crater * random:NextNumber(0.98, 1.3)
			elseif isLoose then kind.Radius * random:NextNumber(0.97, 1.14)
			else kind.Crater + (kind.Radius - kind.Crater) * math.sqrt(random:NextNumber(0.02, 1))
		local place, normal = shape.At(angle, out)
		if place.Y < 0 then
			place, normal = place * Kit.LEVEL, Vector3.yAxis
		end
		local across = kind.Crater
			* (
				if isRim
					then random:NextNumber(0.12, 0.26)
					elseif isLoose then random:NextNumber(0.04, 0.14)
					else random:NextNumber(0.06, 0.3) * random:NextNumber(0.5, 1)
			)
		local color, material = rock(place)
		add(
			Kit.part(scope, if random:NextNumber() < 0.6 then "WedgePart" else "Part", {
				Name = "Rock",
				Size = across * Vector3.new(
					random:NextNumber(0.8, 1.6),
					random:NextNumber(0.6, 1.1),
					random:NextNumber(0.8, 1.5)
				),
				Color = Kit.scale(color, random:NextNumber(0.75, 1.1)),
				Material = material,
				CastShadow = tier.Shadows,
				Parent = stage.Base,
			}),
			Kit.upright(
				place - normal * (if isRim then 0.3 else 0.16) * across,
				normal,
				random:NextNumber(0, 6)
			) * CFrame.Angles(random:NextNumber(-0.5, 0.5), 0, random:NextNumber(-0.5, 0.5))
		)
	end

	-- Rubble that has rolled down to the foot and out onto the land, in heaps, so that the slope doesn't end at a line.
	for _ = 1, tier.Rubble do
		local angle = random:NextNumber(0, 2 * math.pi)
		-- More of it where there are heaps, which reach further out as well.
		local heap = 0.5 + 0.9 * math.noise(3 * math.cos(angle), 3 * math.sin(angle), stage.Seed % 997 + 0.5)
		if random:NextNumber() > heap + 0.35 then
			angle += random:NextNumber(-0.3, 0.3)
		end
		local far = random:NextNumber() ^ 1.6
		local place = shape.At(angle, kind.Radius * (0.93 + (0.06 + 0.12 * math.clamp(heap, 0, 1)) * far))
		if place.Y < 0 then
			place *= Kit.LEVEL
		end
		-- Many small ones and a few large ones, which don't get far.
		local across = kind.Radius * (0.012 + 0.06 * random:NextNumber() ^ 2.2 * (1 - 0.5 * far))
		local color, material = rock(place)
		add(
			Kit.part(scope, if random:NextNumber() < 0.6 then "WedgePart" else "Part", {
				Name = "Rubble",
				Size = across * Vector3.new(
					random:NextNumber(0.8, 1.5),
					random:NextNumber(0.6, 1),
					random:NextNumber(0.8, 1.5)
				),
				Color = Kit.scale(color:Lerp(DARK, random:NextNumber(0, 0.5)), random:NextNumber(0.8, 1.1)),
				Material = material,
				CastShadow = tier.Shadows,
				Parent = stage.Base,
			}),
			CFrame.new(place + Vector3.new(0, 0.12 * across, 0))
				* CFrame.Angles(
					random:NextNumber(-0.6, 0.6),
					random:NextNumber(0, 6.28),
					random:NextNumber(-0.6, 0.6)
				)
		)
	end

	-- Ash and cinders on the land around it, so that its foot doesn't end at a line.
	local skirts: { Decal } = {}
	for index, across in SKIRTS do
		skirts[index] = New(scope, "Decal", {
			Face = Enum.NormalId.Top,
			-- The inner ones are dense and like the rock right at the foot, where the land would end at the slope in a line.
			Texture = if index > 1 then Kit.PUFF else Kit.SOOT,
			Color3 = if index > 1
				then Kit.scale(stage.Soil:Lerp(BROWN, 0.55), 0.8)
				else Kit.scale(stage.Soil:Lerp(DARK, 0.75), 0.6),
			Transparency = 1,
			Parent = Kit.part(scope, "Part", {
				Name = "Ash",
				Transparency = 1,
				Size = Vector3.new(across * kind.Radius, 0.05, across * kind.Radius),
				CFrame = CFrame.new(origin + Vector3.new(0, 0.05 + 0.01 * index, 0))
					* CFrame.Angles(0, random:NextNumber(0, 6.28), 0)
					* CFrame.new(0.12 * kind.Radius, 0, 0),
				Parent = stage.Base,
			}),
		})
	end

	return {
		Add = add,
		Update = function()
			if math.abs(sunk - stage.Sunk) < 0.01 then
				return
			end
			sunk = stage.Sunk
			local clear = 1 - 0.9 * smooth(0.1, 1, stage.Risen)
			for _, skirt in skirts do
				skirt.Transparency = clear
			end
			local move = origin + Vector3.new(0, sunk, 0)
			for index, place in places do
				frames[index] = place + move
			end
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
			stage.Mount.CFrame = CFrame.new(move)
		end,
	}
end
