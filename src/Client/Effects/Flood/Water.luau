--!strict
--[[
	The water: strips that lie next to one another along the way of the wave and reach from one side of the map to the
	other, narrow ones near the camera and wider ones further out. Each begins exactly where the one before it ends, and none
	has a neighbour to its side, so nobody can see where one piece ends and the next begins. The waves are therefore told by the
	place along the way alone, as they are where the camera is. Right behind the front, which is no straight line, there is one
	piece for every column of the wave, all of them in one plane. Slabs go on out to the horizon.

	They don't let light through, as water full of earth doesn't, which also is the cheapest for a device to draw.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)

--- Studs that a piece is thick, and how much longer than its place it is. More would stand out over the next one, and be seen
--- by whoever swims right over it.
local THICK, OVERLAP = 5, 0.004
--- Studs that a strip reaches to the sides together, which is the most that a part can have.
local ACROSS = 2048
--- Studs of the middle one of the three pieces of which each strip is made. They are in one plane, so that isn't seen, but
--- the edges of something very long are painted a few hundredths of a stud off right in front of the camera.
local MIDDLE = 192
--- Where those begin and end to the side.
local THIRDS = { { -ACROSS / 2, -MIDDLE / 2 }, { -MIDDLE / 2, MIDDLE / 2 }, { MIDDLE / 2, ACROSS / 2 } }
--- How much of the sky is seen in it.
local SHINE = 0.05
--- Studs over the ground at which the water is gone.
local LOWEST = -1.4
--- Studs that it keeps away from the camera, and that the camera has to get beyond it to be on the other side.
local APART, STAYS = 0.6, 0.2
--- Where pieces wait that aren't needed.
local AWAY = CFrame.new(0, -5000, 0)

--- Where strips end, in studs from the camera, from behind it to ahead of it.
local function rule(cell: number, near: number, far: number): { number }
	local ends = {}
	local half = cell * near / 2
	for index = far, 1, -1 do
		-- Every fourth one is twice as wide as the one before it.
		local out = half
		for step = 1, index do
			out += cell * 2 ^ (1 + (step - 1) // 4)
		end
		table.insert(ends, -out)
	end
	for index = 0, near do
		table.insert(ends, -half + index * cell)
	end
	for index = 1, far do
		table.insert(ends, -ends[far + 1 - index])
	end
	return ends
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local tier, surge, Look = stage.Tier, stage.Surge, stage.Look
	local ends = rule(tier.Cell, tier.Near, tier.Far)
	local last = #ends
	--- Heights at those ends.
	local tops: { number } = table.create(last, 0)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local function piece(size: Vector3): number
		local part: BasePart = Kit.part(scope, "Part", {
			Name = "Water",
			Material = Enum.Material.SmoothPlastic,
			Color = Look.WATER,
			Reflectance = SHINE,
			Size = size,
			CFrame = AWAY,
			Parent = stage.Base,
		})
		table.insert(stage.Pieces, part)
		table.insert(parts, part)
		table.insert(frames, AWAY)
		return #parts
	end
	for index = 1, last - 1 do
		for _, third in THIRDS do
			piece(Vector3.new(ends[index + 1] - ends[index] + OVERLAP, THICK, third[2] - third[1]))
		end
	end
	local columns: { number } = {}
	for index in stage.Columns do
		columns[index] = piece(Vector3.one)
	end
	--- Behind the strips and ahead of them, on each side and in the middle, and beside their ends.
	local out = ends[last]
	local places = {}
	for side = -1, 1 do
		for _, way in { -1, 1 } do
			local x0, x1 = way * out, way * (out + ACROSS)
			table.insert(places, {
				math.min(x0, x1),
				math.max(x0, x1),
				(side - 0.5) * ACROSS,
				(side + 0.5) * ACROSS,
			})
		end
		if side ~= 0 then
			table.insert(places, { -out, out, (side - 0.5) * ACROSS, (side + 0.5) * ACROSS })
		end
	end
	local slabs: { number } = {}
	for index in places do
		slabs[index] = piece(Vector3.new(ACROSS, THICK, ACROSS))
	end

	local frame = stage.Frame
	--- Studs per second at which the wave comes, and whether it has done so all the time.
	local speed, isEven = surge.Speed(surge.Warn + 1), false
	--- Where the camera's strips are, up to where they reach ahead, and how high they are there.
	local base, edge, over = 0, -math.huge, 0
	--- Studs that all of it is moved up or down to keep away from the camera.
	local moved = 0

	--- How high the pieces are at a place along the way, and how they slope there.
	local function at(x: number): (number, number)
		if x > edge then
			return over, 0
		end
		local low, high = 1, last
		x -= base
		if x <= ends[1] or x >= ends[last] then
			return tops[if x < 0 then 1 else last], 0
		end
		while high - low > 1 do
			local middle = (low + high) // 2
			if ends[middle] <= x then
				low = middle
			else
				high = middle
			end
		end
		local slope = (tops[high] - tops[low]) / (ends[high] - ends[low])
		return tops[low] + slope * (x - ends[low]), slope
	end
	stage.Drawn = function(x, z)
		-- The front is only asked for near it, since that takes longer.
		local since = (stage.Front - x) / speed
		if math.abs(since) < 1.2 or not isEven then
			since = surge.Since(x, z, stage.T)
		end
		if since < 0 then
			return Stage.DRY, 0, since
		end
		local y, slope = at(x)
		return y, slope, since
	end

	--- Makes a piece as long as it has to be, and gives back how much longer it is. That hardly changes when the water is
	--- calm. One that is exact is hardly any longer.
	local function fit(index: number, long: number, isExact: boolean): number
		local size = parts[index].Size
		local least, most, best = 0.5 * OVERLAP, 2 * OVERLAP, OVERLAP
		if isExact then
			least, most, best = 0, 0.004, 0.001
		end
		if size.X < long + least or size.X > long + most then
			parts[index].Size = Vector3.new(long + best, size.Y, size.Z)
			return best
		end
		return size.X - long
	end

	--- Whether a strip can reach a little under its neighbour at an end, since they bend towards the camera there. Everywhere
	--- else it would stick out, which is seen as a dotted line.
	local function isHollow(index: number, sign: number): boolean
		if index == 1 or index == last then
			return true
		end
		local before = (tops[index] - tops[index - 1]) / (ends[index] - ends[index - 1])
		local after = (tops[index + 1] - tops[index]) / (ends[index + 1] - ends[index])
		return (after - before) * sign > 0
	end

	--- Lays a piece from one place along the way to another. Its lower side is the surface for a camera below that, which would
	--- be inside of the pieces otherwise.
	local side = -THICK / 2
	local function lay(index: number, x0: number, y0: number, x1: number, y1: number, z: number)
		if math.min(y0, y1) < LOWEST then
			frames[index] = AWAY
			return
		end
		local along = Vector3.new(x1 - x0, y1 - y0, 0).Unit
		local up = Vector3.new(-along.Y, along.X, 0)
		frames[index] = frame
			* CFrame.fromMatrix(Vector3.new((x0 + x1) / 2, (y0 + y1) / 2, z) + up * side, along, up)
	end

	--- Whether the camera sees them from below, where light comes through. All others of them are out of sight then.
	local isBelow = false
	return function()
		local t = stage.T
		-- The whole strips end where the wave isn't yet somewhere, and each column goes on up to its own part of it.
		local first = math.huge
		for _, column in stage.Columns do
			if column.IsThere then
				first = math.min(first, column.Inside)
			end
		end
		base = math.round(stage.Eye.X / tier.Cell) * tier.Cell
		local isOut = t > surge.Warn
		isEven = t > surge.Warn + 1 and surge.Speed(t) == speed
		edge = -math.huge
		for index, offset in ends do
			tops[index] = stage.Height(base + offset)
			if isOut and base + offset <= first then
				edge = base + offset
			end
		end
		-- What is closer to the camera than the nearest that it can see looks cut open. So the water keeps away from it a
		-- little, and only goes over it at once, and not at every ripple.
		over = if edge > -math.huge then stage.Height(edge) else stage.Crest
		moved = 0
		stage.Under = 0
		local wasBelow = isBelow
		isBelow = false
		if stage.Since >= 0 and isOut then
			local high = stage.Eye.Y - (at(stage.Eye.X))
			isBelow = if wasBelow then high < STAYS else high < -STAYS
			local shift = if isBelow then math.max(high + APART, 0) else math.min(high - APART, 0)
			if shift ~= 0 then
				for index, top in tops do
					tops[index] = top + shift
				end
			end
			moved = shift
			if isBelow then
				stage.Under = shift - high
			end
		end
		stage.Over = over
		over += moved
		side = if isBelow then THICK / 2 else -THICK / 2
		if isBelow ~= wasBelow then
			for _, part in parts do
				part.Color = if isBelow then Look.CEILING else Look.WATER
				part.Reflectance = if isBelow then 0 else SHINE
			end
		end
		local sign = if isBelow then -1 else 1
		local wasHollow = true
		for index = 2, last do
			local x0, x1 = base + ends[index - 1], base + ends[index]
			local y0, y1 = tops[index - 1], tops[index]
			local long = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
			local hollow = isHollow(index, sign)
			-- What it is longer goes to the end where it isn't seen.
			local way = (if hollow then 0.5 else 0) - (if wasHollow then 0.5 else 0)
			local isExact = not hollow and not wasHollow
			wasHollow = hollow
			for number, third in THIRDS do
				local own = #THIRDS * (index - 2) + number
				if x1 > edge then
					frames[own] = AWAY
					continue
				end
				local more = fit(own, long, isExact and number == 2) * way / long
				local x, y = more * (x1 - x0), more * (y1 - y0)
				lay(own, x0 + x, y0 + y, x1 + x, y1 + y, stage.Middle + (third[1] + third[2]) / 2)
			end
		end
		-- Where there are no strips, slabs go up to there.
		local from = if edge > -math.huge and first < base + out then edge else first
		for index, column in stage.Columns do
			local own = columns[index]
			local long = column.Inside - from
			if not isOut or not column.IsThere or long < 0.05 then
				frames[own] = AWAY
				continue
			end
			local size = Vector3.new(math.ceil(long), THICK, column.Wide)
			if parts[own].Size ~= size then
				parts[own].Size = size
			end
			-- It is a little too long, and ends inside of the wave.
			lay(own, from, over, from + size.X, over, column.Z)
		end

		-- The slabs end where the wave is.
		for index, place in places do
			local x0, x1, z0, z1 = place[1], place[2], place[3], place[4]
			local middle = stage.Middle + (z0 + z1) / 2
			local begins = base + x0
			local to =
				math.min(base + x1, if z0 < 0 and z1 > 0 then first else surge.Front(middle, t) - surge.Long)
			local own = slabs[index]
			local y = Stage.DRY
			if isOut and to - begins > 1 then
				local _, level =
					stage.Height(if x0 < 0 and x1 > 0 then base else math.clamp(base, begins, to))
				y = level + moved
			end
			if y < LOWEST then
				frames[own] = AWAY
				continue
			end
			local size = Vector3.new(to - begins, THICK, ACROSS)
			if parts[own].Size ~= size then
				parts[own].Size = size
			end
			lay(own, begins, y, to, y, middle)
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
