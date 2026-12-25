--!strict
--[[
	The snow itself: heaps that lie next to and into one another, as deep as the avalanche is there. While it runs they run along
	with it, when it stops they stop, and in the end they sink away as it melts. So what buries somebody is what they saw coming.

	Each heap belongs to a place in the snow. There are small ones around the camera, and large ones where nobody looks closely.
	When it lies there nothing is moved any more, until the camera is somewhere else.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local FrontRun = require(Client.Parent.Shared.FrontRun)
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(Client.Effects.Flood.Stage)

local smooth = FloodTimeline.smooth
local AWAY = CFrame.new(0, -5000, 0)
--- Rings of heaps: how many side by side are left out in the middle, since the ones before are there, how many times as far
--- they are from one another, and studs that they lie lower, so that they don't stick out of the small ones.
local LARGE, LOWER = 2.2, 0.35
--- How much wider than the space that it has a heap is.
local OVERLAP = NumberRange.new(1.7, 2.5)
--- Studs behind the front, for each stud that the snow is deep, in which it gets that deep. It ends flat and not in balls.
local NOSE = 5
--- Studs of snow below which there is no heap.
local LEAST = 0.12
--- How often per second they are moved while the snow only melts.
local SLOWLY = 1 / 12

type Heap = { Index: number, I: number, J: number }

return function(scope: Scope.Scope, stage: Stage.Stage, run: FrontRun.Run): (camera: Camera, dt: number) -> ()
	local tier, surge, Look, frame = stage.Tier, stage.Surge, stage.Look, stage.Frame
	local ground = surge.Ground :: (number, number) -> number
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local near = math.floor(math.sqrt(tier.Foam))
	local space = tier.Spread / near
	local sets = {}

	for number, set in
		{
			{ Count = near, Space = space, Hole = 0, Low = 0 },
			{
				Count = math.ceil(near * 0.72),
				Space = LARGE * space,
				Hole = 0.5 * tier.Spread - LARGE * space,
				Low = LOWER,
			},
		}
	do
		local heaps: { Heap } = {}
		for i = 0, set.Count - 1 do
			for j = 0, set.Count - 1 do
				local part: BasePart = Kit.part(scope, "Part", {
					Name = "Snow",
					Material = Enum.Material.Snow,
					Color = Look.SNOW,
					CastShadow = number == 1 and tier.Name == "high",
					CFrame = AWAY,
					Size = Vector3.one,
					Parent = stage.Base,
				})
				New(scope, "SpecialMesh", { MeshType = Enum.MeshType.Sphere, Parent = part })
				table.insert(stage.Pieces, part)
				table.insert(parts, part)
				table.insert(frames, AWAY)
				table.insert(heaps, { Index = #parts, I = i, J = j })
			end
		end
		sets[number] = { Set = set, Heaps = heaps, X = math.huge, Z = math.huge }
	end

	local movedAt = -math.huge
	return function(_: Camera, _: number)
		local t, eye = stage.T, stage.Eye
		local isRunning = t < run.Stops + 1.5
		local isLying = t > run.Stops + 1.5 and t < surge.Ebb
		-- Heaps move with the snow, and it carries their places along.
		local shift = run.At(t)
		local isDue = isRunning or t - movedAt > SLOWLY or t < movedAt
		if not isDue then
			return
		end
		local hasMoved = false
		for number, one in sets do
			local set, wide = one.Set, one.Set.Space
			local i0 = math.floor((eye.X - shift) / wide - set.Count / 2 + 0.5)
			local j0 = math.floor(eye.Z / wide - set.Count / 2 + 0.5)
			if isLying and one.X == i0 and one.Z == j0 and t - movedAt < 5 then
				continue
			end
			one.X, one.Z = i0, j0
			hasMoved = true
			for _, heap in one.Heaps do
				local i, j = i0 + (heap.I - i0) % set.Count, j0 + (heap.J - j0) % set.Count
				-- What is always the same about this place in the snow.
				local a = math.noise(i * 0.713 + 0.31, j * 0.927 + 0.17, surge.Seed % 211 + 0.5)
				local b = math.noise(i * 1.319 + 7.7, j * 0.541 + 3.3, surge.Seed % 173 + 0.5)
				local x, z = shift + (i + 0.5 + 0.9 * a) * wide, (j + 0.5 + 0.9 * b) * wide
				local index = heap.Index
				local since = surge.Since(x, z, t)
				local isHidden = set.Hole > 0
					and math.max(math.abs(x - eye.X), math.abs(z - eye.Z)) < set.Hole
				local under = ground(x, z)
				local deep = if since < 0 or isHidden
					then 0
					else (surge.Level(x, z, since, t) - under + 0.4) * stage.Left - 0.4 - set.Low
				if isRunning and deep > 0 then
					deep *= smooth(-0.1, 1, (surge.Front(z, t) - x) / (NOSE * deep + 4))
				end
				if deep < LEAST then
					frames[index] = AWAY
					continue
				end
				local over = OVERLAP.Min + (OVERLAP.Max - OVERLAP.Min) * math.clamp(0.5 + a + b, 0, 1)
				-- Large steps while it runs, since sizes cost more than places.
				local tall = 2 * deep * (1 + 0.22 * (a - b)) + 0.8
				tall = if isRunning then math.ceil(tall) else math.ceil(tall * 5) / 5
				-- None sticks out of the snow at the front, where it gets larger as the snow comes.
				local long = math.max(math.min(over * wide, 1.9 * (surge.Front(z, t) - x)), 2)
				local size = Vector3.new(long, tall, math.min(over + 0.4 * b, 3 * long / wide) * wide)
				if parts[index].Size ~= size then
					parts[index].Size = size
				end
				local top = under + deep * (1 + 0.3 * a)
				local dx, dz = (ground(x + 3, z) - under) / 3, (ground(x, z + 3) - under) / 3
				local up = Vector3.new(-dx, 1, -dz).Unit
				local along = Vector3.new(1, dx, 0).Unit
				frames[index] = frame
					* CFrame.fromMatrix(Vector3.new(x, top, z) - up * tall / 2, along, up)
					* CFrame.Angles(0, 6 * a, 0.12 * b)
				-- Hollows are bluer than what sticks out.
				local color =
					Look.SNOW:Lerp(Look.HOLLOW, smooth(0.15, -0.35, a) * (if number == 1 then 0.8 else 0.3))
				if parts[index].Color ~= color then
					parts[index].Color = color
				end
			end
		end
		if hasMoved then
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
			movedAt = t
		end
	end
end
