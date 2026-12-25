--!strict
--!native
--[[
	Places for everybody who follows somebody: a disc of them that the leader pulls behind him as if on a rope. Each follower
	has one of his own, so nobody has to push anybody, and nobody moves while the leader walks back through them.

	The places are those of a hexagonal grid, the nearest to the middle first, each moved a little so that they don't look
	drilled. The disc doesn't turn. It only knows numbers and nothing of the map.
]]

--- How far a place is moved at most, for the usual spacing of 3.5. Two of them are never nearer than 2 studs then.
local ASIDE, USUAL = 0.6, 3.5
--- Studs from the leader to the edge of the disc while he pulls it: at least, at most, and as the share of its radius.
local ROPE, LONGEST_ROPE, ROPE_SHARE = 3, 6, 0.25
--- A new one gets the nearest of the free places, of as many as there will be, such a share more, and at most so many more.
local MORE_SHARE, MOST_MORE = 0.5, 12

--- The places for a spacing of 1, the nearest to the middle first. Shared by all, and made as far as somebody needs them.
local gridX: { number }, gridZ: { number }, gridFar: { number } = {}, {}, {}

export type Crew = {
	Spacing: number,
	--- The middle of the disc.
	X: number,
	Z: number,
	Count: number,
	--- The number of its place by id, and the other way around.
	Places: { [number]: number },
	Ids: { [number]: number },
	--- The outermost place that somebody has.
	Last: number,
}

local Crew = {}

--- Makes at least so many places.
local function makeGrid(count: number)
	if #gridX >= count then
		return
	end
	-- All within a circle, so that what was there already stays the same: the order only goes by where they are.
	local radius = math.max(math.sqrt(count) * 0.62 + 2, 12)
	local rows = math.ceil(radius / 0.8660254)
	local all: { { number } } = {}
	for row = -rows, rows do
		local z = row * 0.8660254
		for line = -rows * 2, rows * 2 do
			local x = line + row / 2
			local far = x * x + z * z
			if far <= radius * radius then
				table.insert(all, { math.round(far * 1000), math.atan2(z, x), x, z })
			end
		end
	end
	table.sort(all, function(a: { number }, b: { number }): boolean
		if a[1] ~= b[1] then
			return a[1] < b[1]
		end
		return a[2] < b[2]
	end)
	for index = #gridX + 1, #all do
		local place = all[index]
		-- The golden angle spreads these evenly without looking like a pattern.
		local angle, share = index * 2.39996, (index * 0.618034) % 1
		gridX[index] = place[3] + math.cos(angle) * share * ASIDE / USUAL
		gridZ[index] = place[4] + math.sin(angle) * share * ASIDE / USUAL
		gridFar[index] = math.sqrt(place[1] / 1000)
	end
end

--- The radius of the disc in studs.
local function getRadius(crew: Crew): number
	return if crew.Last == 0 then 0 else gridFar[crew.Last] * crew.Spacing
end

--- Begins without anybody, with the middle of the disc at a place. Move pulls it to the leader.
function Crew.new(middle: Vector3, spacing: number): Crew
	return {
		Spacing = spacing,
		X = middle.X,
		Z = middle.Z,
		Count = 0,
		Places = {},
		Ids = {},
		Last = 0,
	}
end

--- Gives somebody a place: the free one that is nearest to where they are, or else to the middle.
function Crew.Add(crew: Crew, id: number, place: Vector3?)
	if crew.Places[id] then
		return
	end
	local most = crew.Count + 1 + math.min(math.ceil((crew.Count + 1) * MORE_SHARE), MOST_MORE)
	makeGrid(most)
	local x = if place then (place.X - crew.X) / crew.Spacing else 0
	local z = if place then (place.Z - crew.Z) / crew.Spacing else 0
	local best, nearest = 0, math.huge
	local left = most - crew.Count
	-- Those that are free are at the end, as whoever leaves is replaced by the outermost one.
	for index = most, 1, -1 do
		if not crew.Ids[index] then
			local far = (gridX[index] - x) ^ 2 + (gridZ[index] - z) ^ 2
			if far < nearest then
				best, nearest = index, far
			end
			left -= 1
			if left <= 0 then
				break
			end
		end
	end
	crew.Places[id], crew.Ids[best] = best, id
	crew.Count += 1
	crew.Last = math.max(crew.Last, best)
end

--- Takes somebody out. The one with the outermost place gets theirs, if that is farther in.
function Crew.Remove(crew: Crew, id: number)
	local place = crew.Places[id]
	if not place then
		return
	end
	crew.Places[id], crew.Ids[place] = nil, nil
	crew.Count -= 1
	local last = crew.Last
	if place < last then
		local other = crew.Ids[last]
		crew.Ids[last], crew.Ids[place] = nil, other
		crew.Places[other] = place
	end
	while crew.Last > 0 and not crew.Ids[crew.Last] do
		crew.Last -= 1
	end
end

--- Pulls the disc to where the leader is now.
function Crew.Move(crew: Crew, leader: Vector3)
	local x, z = crew.X - leader.X, crew.Z - leader.Z
	local radius = getRadius(crew)
	local far = math.sqrt(x * x + z * z)
	local rope = radius + math.min(ROPE + radius * ROPE_SHARE, LONGEST_ROPE)
	if far > rope then
		crew.X, crew.Z = leader.X + x * rope / far, leader.Z + z * rope / far
	end
end

--- Where somebody should be, along x and z.
function Crew.PlaceOf(crew: Crew, id: number): (number?, number)
	local place = crew.Places[id]
	if not place then
		return nil, 0
	end
	return crew.X + gridX[place] * crew.Spacing, crew.Z + gridZ[place] * crew.Spacing
end

--- How far somebody's place is to the side of a way through the middle, from -1 at the left edge of the disc to 1 at the right one.
function Crew.SideOf(crew: Crew, id: number, wayX: number, wayZ: number): number
	local place, radius = crew.Places[id], getRadius(crew)
	if not place or radius == 0 then
		return 0
	end
	return math.clamp((gridZ[place] * wayX - gridX[place] * wayZ) * crew.Spacing / radius, -1, 1)
end

--- Studs from the middle to the outermost place.
function Crew.RadiusOf(crew: Crew): number
	return getRadius(crew)
end

--- How many are in it.
function Crew.Count(crew: Crew): number
	return crew.Count
end

return Crew
