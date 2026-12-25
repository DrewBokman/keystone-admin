--!strict
--[[
	What the water does at everything that stands in it: foam along the walls, a trail of foam behind the corners where the
	current tears off, and water that is thrown up when the wave hits, less and less of it as the current gets weak.

	Every now and then it looks which large parts stick out of the water near the camera, and takes the most noticeable ones.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
local AWAY = CFrame.new(0, -5000, 0)
--- Seconds between two looks around, studs that it looks, and the most parts that it looks at.
local LOOKS, SEES, MOST = 0.35, 230, 300
--- Studs that a part has to be long in the water.
local SMALLEST = 3
--- Studs from which on everything is left out.
local ENDS = 105
--- The most corners that a box has where a plane cuts it, and how much smaller than its box something round is.
local CORNERS, ROUND = 6, 0.78
--- Corners of a box, and which of them have an edge between them.
local BOX: { Vector3 }, EDGES: { { number } } = {}, {}
for index = 0, 7 do
	BOX[index + 1] = Vector3.new(
		if index % 2 == 0 then -0.5 else 0.5,
		if index // 2 % 2 == 0 then -0.5 else 0.5,
		if index // 4 == 0 then -0.5 else 0.5
	)
end
for a = 1, 8 do
	for b = a + 1, 8 do
		if math.abs((BOX[a] - BOX[b]).Magnitude - 1) < 0.01 then
			table.insert(EDGES, { a, b })
		end
	end
end

type Noticed = { Part: BasePart, Score: number }
type Strip = {
	Part: BasePart,
	--- Pictures that run along it, or one that fills it.
	Textures: { Decal },
	Across: number,
	Index: number,
	Shown: number,
}
type Wall = {
	--- What it stands for, unless it is free.
	Part: BasePart?,
	Collar: { Strip },
	Wake: { Strip },
	Splash: BasePart,
	Emitters: { ParticleEmitter },
	Grown: number,
	Seed: number,
}

--- Corners of what a part takes up in its box, and of a wedge, whose upper edge is at its back.
local WEDGE: { Vector3 } = {}
for index, corner in BOX do
	WEDGE[index] = if corner.Y > 0 then Vector3.new(corner.X, corner.Y, 0.5) else corner
end

--- Where the water around a part ends, as places in the frame of the flood in order around it.
local function outline(part: BasePart, frame: CFrame, level: number): { Vector3 }?
	local at, size = frame:ToObjectSpace(part.CFrame), part.Size
	if part:IsA("Part") and (part.Shape == Enum.PartType.Cylinder or part.Shape == Enum.PartType.Ball) then
		size *= ROUND
	end
	local corners = {}
	for index, corner in if part:IsA("WedgePart") then WEDGE else BOX do
		corners[index] = at * (corner * size)
	end
	local found: { Vector3 } = {}
	local middle = Vector3.zero
	for _, edge in EDGES do
		local a, b = corners[edge[1]], corners[edge[2]]
		if (a.Y > level) ~= (b.Y > level) then
			local place = a:Lerp(b, (level - a.Y) / (b.Y - a.Y))
			table.insert(found, place)
			middle += place
		end
	end
	if #found < 3 then
		return nil
	end
	middle /= #found
	table.sort(found, function(a: Vector3, b: Vector3)
		return math.atan2(a.Z - middle.Z, a.X - middle.X) < math.atan2(b.Z - middle.Z, b.X - middle.X)
	end)
	return found
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local tier, flood, frame = stage.Tier, stage.Flood, stage.Frame
	local crest = Timeline.crest(flood)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local walls: { Wall } = {}
	local random = Random.new(flood.Seed + 77)

	--- A band of foam. Without studs that its picture is stretched by, that fills all of it, so its ends are as soft as its sides.
	local function strip(name: string, across: number, stretched: number?): Strip
		local part: BasePart = Kit.part(scope, "Part", {
			Name = name,
			Transparency = 1,
			Size = Vector3.new(4, 0.05, across),
			CFrame = AWAY,
			Parent = stage.Base,
		})
		table.insert(parts, part)
		table.insert(frames, AWAY)
		local textures: { Decal } = {}
		if not stretched then
			textures[1] = New(scope, "Decal", {
				Texture = Kit.SMOKE,
				Face = Enum.NormalId.Top,
				Color3 = Look.FOAM,
				Transparency = 1,
				Parent = part,
			})
			return { Part = part, Textures = textures, Across = across, Index = #parts, Shown = 1 }
		end
		-- Two of different lengths over each other never look the same twice.
		for layer = 1, if tier.Name == "low" then 1 else 2 do
			textures[layer] = New(scope, "Texture", {
				Texture = Kit.SMOKE,
				Face = Enum.NormalId.Top,
				Color3 = Look.FOAM,
				StudsPerTileU = across * random:NextNumber(1, 1.5) * stretched * layer,
				StudsPerTileV = across,
				OffsetStudsU = random:NextNumber(0, 10),
				Transparency = 1,
				Parent = part,
			})
		end
		return { Part = part, Textures = textures, Across = across, Index = #parts, Shown = 1 }
	end
	local function scroll(one: Strip, studs: number)
		for layer, texture in one.Textures do
			(texture :: Texture).OffsetStudsU += studs * (1.3 - 0.4 * layer)
		end
	end
	for index = 1, tier.Walls do
		local splash: BasePart = Kit.part(scope, "Part", {
			Name = "Splash",
			Transparency = 1,
			Size = Vector3.new(2, 0.5, 4),
			CFrame = AWAY,
			Parent = stage.Base,
		})
		local collar, wake = {}, {}
		for corner = 1, if tier.Name == "low" then 4 else CORNERS do
			collar[corner] = strip("Foam", random:NextNumber(3, 4.4), 1.5)
		end
		for side = 1, 2 do
			wake[side] = strip("Wake", random:NextNumber(6, 9))
		end
		local gravity = Vector3.new(0, -Workspace.Gravity * 0.32, 0)
		walls[index] = {
			Collar = collar,
			Wake = wake,
			Splash = splash,
			Emitters = {
				Kit.emitter(scope, {
					Name = "Splash",
					Texture = Kit.SMOKE,
					Color = Look.SPLASH,
					Orientation = Enum.ParticleOrientation.VelocityParallel,
					Rotation = NumberRange.new(-10, 10),
					Squash = NumberSequence.new(-0.7),
					EmissionDirection = Enum.NormalId.Top,
					SpreadAngle = Vector2.new(24, 24),
					Acceleration = gravity,
					Lifetime = NumberRange.new(0.6, 1.2),
					Speed = NumberRange.new(10, 34),
					Size = Kit.numbers({ 0, 1.6, 0.5, 4, 1, 6 }, 1, 0.4),
					Transparency = Kit.fade({ 0, 0, 0.12, 0.95, 0.5, 0.6, 1, 0 }),
					Parent = splash,
				}),
				Kit.emitter(scope, {
					Name = "Drops",
					Texture = Kit.PUFF,
					Color = Look.DROPS,
					EmissionDirection = Enum.NormalId.Top,
					SpreadAngle = Vector2.new(38, 38),
					Acceleration = gravity * 1.2,
					Lifetime = NumberRange.new(0.6, 1.3),
					Speed = NumberRange.new(14, 40),
					Size = Kit.numbers({ 0, 0.35, 1, 0.5 }, 1, 0.6),
					Transparency = Kit.fade({ 0, 0, 0.1, 0.9, 0.7, 0.6, 1, 0 }),
					Parent = splash,
				}),
			},
			Grown = 0,
			Seed = random:NextNumber(0, 500),
		}
	end

	local params = OverlapParams.new()
	params.MaxParts = MOST
	local nextLook = 0
	--- Gives the most noticeable parts in the water a wall each. Those that have one keep it.
	local function lookAround(camera: Camera)
		local place = camera.CFrame.Position
		local middle = Vector3.new(place.X, frame.Position.Y + math.max(stage.Level, 0.6 * crest), place.Z)
		local wanted: { [BasePart]: number } = {}
		local list: { Noticed } = {}
		for _, part in Workspace:GetPartBoundsInBox(CFrame.new(middle), Vector3.new(SEES, 1.5, SEES), params) do
			if part.Transparency > 0.9 or not part.CanCollide then
				continue
			end
			local size = part.Size
			-- The second largest side, so that floors and thin poles come last.
			local much = size.X + size.Y + size.Z - math.max(size.X, size.Y, size.Z)
			local model = part:FindFirstAncestorOfClass("Model")
			local isAlive = model and model:FindFirstChildOfClass("Humanoid")
			if isAlive or math.max(size.X, size.Y, size.Z) < SMALLEST then
				continue
			end
			local distance = (part.Position - place).Magnitude
			table.insert(list, { Part = part, Score = math.min(much, 30) / (distance + 12) })
		end
		table.sort(list, function(a: Noticed, b: Noticed)
			return a.Score > b.Score
		end)
		for index = 1, math.min(#list, #walls) do
			wanted[list[index].Part] = index
		end
		for _, wall in walls do
			if wall.Part and wanted[wall.Part] then
				wanted[wall.Part] = nil
			else
				wall.Part = nil
			end
		end
		local free = 1
		for part in wanted do
			while walls[free].Part do
				free += 1
			end
			walls[free].Part = part
			walls[free].Grown = 0
		end
	end

	local function hide(one: Strip)
		frames[one.Index] = AWAY
	end
	local function show(one: Strip, opacity: number)
		local shown = math.round((1 - opacity) * 40) / 40
		if shown ~= one.Shown then
			one.Shown = shown
			for _, texture in one.Textures do
				texture.Transparency = shown
			end
		end
	end
	--- Lays a strip on the water from one place to another, for so many studs on both sides of that line.
	local function lay(one: Strip, a: Vector3, b: Vector3, aside: Vector3, width: number)
		local along = b - a
		if along.Magnitude < 0.5 then
			hide(one)
			return
		end
		local up = aside:Cross(along).Unit
		if up.Y < 0 then
			up = -up
		end
		one.Part.Size = Vector3.new(along.Magnitude, 0.05, width)
		frames[one.Index] = frame * CFrame.fromMatrix((a + b) / 2, along.Unit, up)
	end

	return function(camera, dt)
		local t = stage.T
		if t >= nextLook then
			nextLook = t + LOOKS
			if t > Timeline.WARN then
				lookAround(camera)
			end
		end
		local eye = stage.Eye
		for _, wall in walls do
			local part = wall.Part
			local at = if part then frame:PointToObjectSpace(part.Position) else Vector3.zero
			local since, begins = -1, 0
			if part then
				-- From when it gets to the side that faces the wave.
				local way = part.CFrame:VectorToObjectSpace(frame.XVector) * part.Size
				begins = at.X - (math.abs(way.X) + math.abs(way.Y) + math.abs(way.Z)) / 2
				since = Timeline.since(flood, begins, at.Z, t)
			end
			-- Where the water stands at it, and how fast it runs there.
			local level = if since > 0 then (stage.Drawn(begins, at.Z)) else -1
			local corners = if part and part.Parent and level > 0.3 then outline(part, frame, level) else nil
			wall.Grown = if corners then math.min(wall.Grown + dt / 0.5, 1) else 0
			if not corners then
				for _, one in wall.Collar do
					hide(one)
				end
				for _, one in wall.Wake do
					hide(one)
				end
				for _, emitter in wall.Emitters do
					emitter.Enabled = false
				end
				continue
			end
			local current = Timeline.current(flood, since, t)
			local rush = math.clamp(math.abs(current) / 26, 0, 1)
			local near = 1 - smooth(0.6 * ENDS, ENDS, Vector3.new(at.X - eye.X, 0, at.Z - eye.Z).Magnitude)
			local shown = wall.Grown * near
			local count = #corners
			-- Every corner lies on the waves.
			local first, second, left, right = 1, 1, math.huge, -math.huge
			local against, dam0, dam1 = -math.huge, corners[1], corners[2]
			for index, corner in corners do
				local y = stage.Drawn(corner.X, corner.Z)
				corners[index] = Vector3.new(corner.X, math.max(y, level - 3) + 0.16, corner.Z)
				if corner.Z < left then
					first, left = index, corner.Z
				end
				if corner.Z > right then
					second, right = index, corner.Z
				end
			end
			local flow = if current < 0 then -1 else 1
			for index, one in wall.Collar do
				if index > count then
					hide(one)
					continue
				end
				local a, b = corners[index], corners[index % count + 1]
				local along = b - a
				local outwards = Vector3.new(along.Z, 0, -along.X).Unit
				-- The side that the current runs against has the most.
				local hit = -outwards.X * flow
				if hit * along.Magnitude > against then
					against, dam0, dam1 = hit * along.Magnitude, a, b
				end
				local breath = 0.8 + 0.35 * math.noise(wall.Seed + index, 0.6 * t)
				local width = one.Across * (0.7 + 0.7 * rush * math.max(hit, 0)) * breath
				scroll(one, (0.6 + 0.6 * math.abs(current)) * dt * (if along.X * flow > 0 then 1 else -1))
				show(one, shown * math.clamp(0.62 + 0.4 * rush * hit, 0.3, 1))
				local aside = outwards * (0.22 * width)
				lay(one, a + aside, b + aside, outwards, width)
			end
			for side, one in wall.Wake do
				local long = 3 + 0.9 * math.abs(current)
				if math.abs(current) < 5 or long < 4 then
					hide(one)
					continue
				end
				local from = corners[if side == 1 then first else second]
				local out = if side == 1 then -1 else 1
				local x = from.X + flow * long
				local z = from.Z + out * long * (0.16 + 0.1 * math.noise(wall.Seed + side, 0.8 * t))
				local y = stage.Drawn(x, z)
				show(one, shown * 0.85 * smooth(5, 16, math.abs(current)))
				-- It is faint where it begins, so that is ahead of the corner.
				lay(
					one,
					from:Lerp(Vector3.new(x, y + 0.14, z), -0.12),
					Vector3.new(x, y + 0.14, z),
					Vector3.zAxis,
					one.Across
				)
			end
			-- Water that is thrown up on the side that is hit.
			local dam = dam1 - dam0
			local hits = 5 * math.exp(-1.6 * since) + 0.5 * smooth(0.45, 1, rush)
			local rate = hits * tier.Spray * near * stage.Strain * math.clamp(dam.Magnitude / 14, 0.25, 2)
			wall.Splash.Size = Vector3.new(1.5, 0.5, math.max(dam.Magnitude, 1))
			wall.Splash.CFrame = frame
				* CFrame.lookAlong((dam0 + dam1) / 2, if dam.Magnitude > 0.1 then dam else Vector3.zAxis)
			local strong = 0.55 + 0.6 * math.exp(-1.2 * since)
			for _, emitter in wall.Emitters do
				emitter.Enabled = rate > 0.4
				emitter.Rate = rate
				emitter.Speed = NumberRange.new(9 * strong, (16 + 1.9 * crest) * strong)
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
