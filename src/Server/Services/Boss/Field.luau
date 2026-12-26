--!strict
--[[
	Where the giant of ;boss can stand, walk and land. It needs flat ground under its feet and nothing solid around its body, so it
	never stands in a house. Things that reach it to the knee it steps over.

	Everything it does begins and ends at a place that was checked here, and nothing of the map is ever moved or broken.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Ground = require(Server.Services.Ground)
local Readings = require(Server.Services.Readings)
local Timeline = require(Server.Parent.Shared.BossTimeline)

--- All in studs for a giant of the usual size. How high it steps over things, how much its feet can differ, how wide it is, and
--- how much room it needs above its head.
local STEP, UNEVEN, WIDE, FREE = 6.5, 4, 13, 4
--- Studs above and below a place in which its ground is looked for.
local UP, DOWN = 12, 26
--- Studs between two places of a way that are looked at, for any size.
local STRIDE = 7
--- How tall it can be in studs, the best first.
local TALL = { 34, 29, 24, 19, 15 }
--- Studs in front of somebody at which it comes, and to which sides in degrees.
local AHEAD, SIDES = { 78, 64, 50, 95, 38 }, { 0, 25, -25, 55, -55, 100, -100, 180 }
--- Studs above somebody in which there is a ceiling.
local CEILING = 80
--- Around somebody, how far away and on how many sides it looks for a place to land.
local LANDS, WAYS = { 0, 9, 18, 28 }, 6

local LEVEL = Vector3.new(1, 0, 1)

local Field = {}

--- The ground at a place, not far above or below it.
function Field.Ground(place: Vector3, size: number): Vector3?
	local up = UP * size
	local hit = Ground.Cast(place + Vector3.new(0, up, 0), Vector3.new(0, -up - DOWN * size, 0))
	return if hit then hit.Position else nil
end

--- Where a ray meets something solid that can be seen, or nil.
function Field.Cast(from: Vector3, way: Vector3): Vector3?
	local hit = Ground.Cast(from, way)
	return if hit then hit.Position else nil
end

--- Whether something is above a place that nothing could fall through.
function Field.IsInside(place: Vector3): boolean
	return Workspace:Raycast(place + Vector3.new(0, 1, 0), Vector3.new(0, 400, 0), Readings.SolidParams())
		~= nil
end

--- Whether anything solid is where its body would be.
local function isBlocked(place: Vector3, size: number): boolean
	local tall = (Timeline.USUAL - STEP) * size
	local params = OverlapParams.new()
	params.RespectCanCollide = true
	params.MaxParts = 1
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = Readings.SolidParams().FilterDescendantsInstances
	local middle = place + Vector3.new(0, STEP * size + tall / 2, 0)
	local found =
		Workspace:GetPartBoundsInBox(CFrame.new(middle), Vector3.new(WIDE * size, tall, WIDE * size), params)
	-- Terrain isn't a part.
	return #found > 0
		or Workspace:Raycast(
				place + Vector3.new(0, 1, 0),
				Vector3.new(0, (Timeline.USUAL + FREE) * size, 0),
				Readings.SolidParams()
			)
			~= nil
end

--- The ground at a place when it can stand there, or nil.
function Field.Stand(place: Vector3, size: number): Vector3?
	local middle = Field.Ground(place, size)
	if not middle then
		return nil
	end
	for _, side in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local foot = Field.Ground(middle + side * 5 * size, size)
		if not foot or math.abs(foot.Y - middle.Y) > UNEVEN * size then
			return nil
		end
	end
	return if isBlocked(middle, size) then nil else middle
end

--- The way over the ground from where it stands to a place, as far as it can walk there, and whether that is all of it.
function Field.Walk(from: Vector3, to: Vector3, size: number): ({ Vector3 }, boolean)
	local way = (to - from) * LEVEL
	local count = math.max(math.ceil(way.Magnitude / STRIDE), 1)
	local spots, last = { from }, from
	for index = 1, count do
		local next = from + way * (index / count)
		local ground = Field.Ground(Vector3.new(next.X, last.Y, next.Z), size)
		if not ground or math.abs(ground.Y - last.Y) > UNEVEN * size or isBlocked(ground, size) then
			return spots, false
		end
		table.insert(spots, ground)
		last = ground
	end
	return spots, true
end

--- Where it can land at or near a place, as near as possible, no farther than so many studs from its middle. Nil when there is no
--- such place, for example on somebody's tower.
function Field.Near(place: Vector3, size: number, home: Vector3, reach: number): Vector3?
	for _, away in LANDS do
		for index = 1, if away == 0 then 1 else WAYS do
			local angle = index / WAYS * 2 * math.pi + away
			local spot = place + Vector3.new(math.cos(angle), 0, math.sin(angle)) * away * math.max(size, 0.7)
			if ((spot - home) * LEVEL).Magnitude <= reach then
				local ground = Field.Stand(spot, size)
				if ground then
					return ground
				end
			end
		end
	end
	return nil
end

--- Looks for a place in front of somebody. Ceiling is how many studs above them there is one, for a place in the same hall.
local function choose(from: Vector3, look: Vector3, ceiling: number?): (Vector3?, number)
	for _, tall in TALL do
		if ceiling and tall + FREE > ceiling then
			continue
		end
		for _, ahead in AHEAD do
			for _, side in SIDES do
				local spot = from + CFrame.Angles(0, math.rad(side), 0) * (look * ahead)
				-- Outdoors the ground can be much higher or lower than they are.
				local ground = if ceiling then spot else Ground.Find(spot)
				local place = if ground then Field.Stand(ground, tall / Timeline.USUAL) else nil
				if place then
					return place, tall
				end
			end
		end
	end
	return nil, 0
end

--- Where it comes in front of somebody, and how tall it can be there. Nil when there is no room for any.
function Field.Choose(root: CFrame): (Vector3?, number)
	local look = root.LookVector * LEVEL
	look = if look.Magnitude > 0.1 then look.Unit else -Vector3.zAxis
	local from = root.Position
	local ceiling = Workspace:Raycast(from, Vector3.new(0, CEILING, 0), Readings.SolidParams())
	if ceiling then
		local place, tall = choose(from, look, ceiling.Distance)
		if place then
			return place, tall
		end
	end
	-- From a small house they have to go outside to it.
	return choose(from, look)
end

return Field
