--!strict
--[[
	How the land lies around a place, for what comes over the map from one side: where the sea is, where there is a slope that
	something can come down, and how high the ground is along the way of it.

	Nothing on the map has to be prepared for that. It looks with rays, a few hundred at once, so only ask when somebody starts a
	show.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local AvalancheTimeline = require(Server.Parent.Shared.AvalancheTimeline)
local Ground = require(script.Parent.Ground)
local Readings = require(script.Parent.Readings)

--- The side where the sea is, as an angle around Y, studs to where it begins, and how high it is.
export type Sea = { Angle: number, Away: number, Height: number }
--- The side where a slope goes up, studs to its foot and to its top, and how much higher that is.
export type Slope = { Angle: number, Foot: number, Top: number, Rise: number }

local Land = {}

--- Words for the sides of a map, and the angle at which each is. A new camera looks north.
Land.SIDES = { "north", "east", "south", "west" }
local ANGLES = { north = -math.pi / 2, east = 0, south = math.pi / 2, west = math.pi }

--- Ways around a place that are looked at.
local WAYS = 16
--- For the sea: studs between places, how far out, how many places in a row have to be water, and what is one when it isn't
--- terrain: a large part with one of these words in its name.
local SEA_STEP, SEA_FAR, SEA_LEAST = 40, 880, 4
local SEA_NAMES = { water = true, ocean = true, sea = true, lake = true, seawater = true, waves = true }
local SEA_PART = 90
--- Studs over somebody from which the sea is looked for, and how far down, since they can be on a tower or a hill.
local SEA_ABOVE, SEA_BELOW = 80, 680
--- For slopes: studs between places, how far out, how far the next place can be up or down before it is a cliff, the least that
--- it has to rise in all, on average per stud, and the farthest that its foot can be away.
local STEP, FAR, JUMP, RISE, STEEP, NEAR = 15, 660, 20, 32, 0.2, 330
--- Studs that the ground can go up more than that behind a tree or a house, for each place that is passed.
local CLIMBS = 8
--- What the way to it costs, in studs of its height per stud.
local COSTS = 0.12
--- Studs over the ground from which the next place is looked for, and how far down.
local ABOVE, BELOW = 45, 130
--- Places on both sides of one that it is compared with, so that houses don't count as ground.
local HOUSES = 2

function Land.AngleOf(side: string): number?
	return (ANGLES :: { [string]: number })[side]
end

local function wayOf(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

--- The ways to look, all around or only to one side.
local function waysOf(only: number?): { number }
	if only then
		return { only, only - 0.3, only + 0.3 }
	end
	local ways = {}
	for index = 1, WAYS do
		ways[index] = index / WAYS * 2 * math.pi
	end
	return ways
end

local function isWater(hit: RaycastResult): boolean
	if hit.Material == Enum.Material.Water then
		return true
	end
	local part = hit.Instance
	if not part:IsA("BasePart") or part:IsA("Terrain") or math.min(part.Size.X, part.Size.Z) < SEA_PART then
		return false
	end
	-- Whole words, also in "OceanWater2", or every research center would be a sea.
	local name = string.gsub(part.Name, "(%l)(%u)", "%1 %2")
	for word in string.gmatch(string.lower(name), "%a+") do
		if SEA_NAMES[word] then
			return true
		end
	end
	return false
end

--- The largest water around a place, or to one side of it. Nil where there is none that a wave could come from.
function Land.FindSea(middle: Vector3, only: number?): Sea?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = Readings.SolidParams().FilterDescendantsInstances
	-- People can swim through what parts are used as water.
	params.RespectCanCollide = false
	params.IgnoreWater = false
	local best: Sea?, most = nil, 0
	for _, angle in waysOf(only) do
		local row, first, height = 0, 0, 0
		for away = SEA_STEP, SEA_FAR, SEA_STEP do
			local from = middle + wayOf(angle) * away + Vector3.new(0, SEA_ABOVE, 0)
			local hit = Workspace:Raycast(from, Vector3.new(0, -SEA_BELOW, 0), params)
			if hit and isWater(hit) then
				if row == 0 then
					first, height = away, hit.Position.Y
				end
				row += 1
				-- Closer water counts for more, or it would be a lake behind the hills.
				local score = row - 0.004 * first
				if row >= SEA_LEAST and score > most then
					best, most = { Angle = angle, Away = first - SEA_STEP / 2, Height = height }, score
				end
			else
				row = 0
			end
		end
	end
	return best
end

--- Heights of the ground on a way over the map, each as far from the last one, until there is a cliff or nothing. A tree or a
--- house on the way isn't one: the ground goes on behind it.
local function follow(middle: Vector3, way: Vector3, step: number, far: number): { number }
	local heights = { middle.Y }
	local passed = 0
	for away = step, far, step do
		local last = heights[#heights - passed]
		local place = middle + way * away
		local hit = Ground.Cast(Vector3.new(place.X, last + ABOVE, place.Z), Vector3.new(0, -BELOW, 0))
		if not hit or hit.Material == Enum.Material.Water then
			break
		end
		local rises = hit.Position.Y - last
		if math.abs(rises) <= JUMP + CLIMBS * passed then
			passed = 0
			table.insert(heights, hit.Position.Y)
		elseif rises > 0 and passed < HOUSES then
			passed += 1
			table.insert(heights, last)
		else
			break
		end
	end
	-- What it doesn't get past is a cliff.
	for _ = 1, passed do
		table.remove(heights)
	end
	return heights
end

--- The best slope around a place on the ground for something to come down to it, or on one side only.
function Land.FindSlope(middle: Vector3, only: number?): Slope?
	local best: Slope?, most = nil, 0
	for _, angle in waysOf(only) do
		local heights = follow(middle, wayOf(angle), STEP, FAR)
		local top = 1
		for index, height in heights do
			if height > heights[top] + 0.5 then
				top = index
			end
		end
		local lowest = math.huge
		for index = 1, top do
			lowest = math.min(lowest, heights[index])
		end
		local rise = heights[top] - lowest
		local foot = 1
		for index = 1, top do
			if heights[index] <= lowest + 0.08 * rise then
				foot = index
			end
		end
		local long = (top - foot) * STEP
		local away = (foot - 1) * STEP
		if rise >= RISE and rise >= STEEP * long and away <= NEAR then
			local score = rise - COSTS * away
			if score > most then
				most = score
				best = { Angle = angle, Foot = away, Top = (top - 1) * STEP, Rise = rise }
			end
		end
	end
	return best
end

--- Takes houses and trees out of a row of heights: what is higher than all around it within a few places is none of the ground.
local function clear(row: { number }): { number }
	local function pick(list: { number }, choose: (...number) -> number): { number }
		local picked = {}
		for index = 1, #list do
			local found = list[index]
			for other = math.max(index - HOUSES, 1), math.min(index + HOUSES, #list) do
				found = choose(found, list[other])
			end
			picked[index] = found
		end
		return picked
	end
	return pick(pick(row, math.min), math.max)
end

--- How high the ground is along the way of an avalanche, as AvalancheTimeline wants it. Frame is its frame, and the place in its
--- middle is on the ground. What can't be seen, since the map ends there, is as high as what is next to it.
function Land.Survey(frame: CFrame, strength: number, from: number, to: number): { number }
	local step, lanes = AvalancheTimeline.STEP, AvalancheTimeline.LANES
	local rows = AvalancheTimeline.rows(from, to)
	local base = frame.Position.Y
	local function look(x: number, z: number, near: number): number
		local place = frame * Vector3.new(x, 0, z)
		local hit = Ground.Cast(Vector3.new(place.X, base + near + ABOVE, place.Z), Vector3.new(0, -BELOW, 0))
		return if hit then hit.Position.Y - base else near
	end
	-- Out from the middle, where it is known, to both ends.
	local spine: { number } = table.create(rows, 0)
	local start = math.clamp(math.round(-from / step) + 1, 1, rows)
	spine[start] = look(from + (start - 1) * step, 0, 0)
	for row = start + 1, rows do
		spine[row] = look(from + (row - 1) * step, 0, spine[row - 1])
	end
	for row = start - 1, 1, -1 do
		spine[row] = look(from + (row - 1) * step, 0, spine[row + 1])
	end
	local grid: { number } = table.create(rows * lanes, 0)
	local middle = (lanes + 1) / 2
	for lane = 1, lanes do
		local z, own = AvalancheTimeline.lane(strength, lane), spine
		if lane ~= middle then
			own = {}
			for row = 1, rows do
				own[row] = look(from + (row - 1) * step, z, spine[row])
			end
		end
		for row, height in clear(own) do
			-- Every device gets this, so it is only as exact as snow has to be.
			grid[(row - 1) * lanes + lane] = math.round(height * 4) / 4
		end
	end
	return grid
end

return Land
