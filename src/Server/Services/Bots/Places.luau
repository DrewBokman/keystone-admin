--!strict
--[[
	Where bots can walk and stand, and where it makes sense to go. Everything is asked of the map at that moment, so it works
	in any experience, and nothing of the map is changed.

	Bots don't touch anything, so nothing hurts them and no pad works for them. To look sensible they keep away from it all the
	same: from what is called lava or the like, from parts that wait for a touch until somebody has stood on them, from water,
	from edges, and from where they would be in the way.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Readings = require(Server.Services.Readings)

--- A place on the ground, and somebody who stands in the world as bots see them.
export type Person = {
	Player: Player,
	Head: BasePart,
	Place: Vector3,
	--- Studs per second to the sides.
	Speed: Vector3,
}

local Places = {
	--- How many studs high a step may be.
	STEP = 2.2,
	--- Studs from the middle of a body to where walls are looked for, which is right over the highest step, and to its head.
	KNEE = -0.55,
	HEAD = 1.6,
}

local FLAT = Vector3.new(1, 0, 1)
--- Ground that is steeper can't be walked on, and nobody stops where it is steeper than that.
local STEEP, SLOPED = 0.5, 0.85
--- Studs of free height that a body needs over the ground.
local HEADROOM = 6
--- Studs around a place in which the ground has to go on, or it is the edge of something, and how deep that may be.
local EDGE, EDGE_DROP = 5, 2.5
--- A gap between walls that is narrower than twice this is a door or a corridor.
local NARROW = 3.2
--- Studs around spawns that stay free, and around things that people use.
local SPAWN_ROOM, USED_ROOM = 12, 5
--- How many things around a place are looked at.
local LOOKED_AT = 60
--- Words in the names of parts that nobody wants to stand in.
local DEADLY = {
	"lava",
	"kill",
	"acid",
	"spike",
	"death",
	"deadly",
	"poison",
	"danger",
	"damage",
	"hurt",
	"void",
	"trap",
}
--- Studs up to which a part that waits for a touch is taken for a pad or something worse. The ground of a whole map isn't.
local PAD = 200
--- How many parts that somebody has stood on are remembered.
local MOST_SAFE = 600
--- Tries to find a place around somebody or something.
local TRIES = 10
--- Studs over somewhere from which the ground is looked for. Seldom it is much more, which finds the floor above.
local ABOVE, FLOOR_ABOVE, UPSTAIRS = 6, 22, 0.12

local random = Random.new()

--- Pads that somebody has stood on, so nothing bad can be wrong with them.
local safe: { [BasePart]: boolean } = {}
local safeCount = 0

------------------------------------------------------------------------------------- what is below

local function isNamedDeadly(part: Instance): boolean
	local name = string.lower(part.Name)
	for _, word in DEADLY do
		if string.find(name, word, 1, true) then
			return true
		end
	end
	return false
end

--- Whether nobody in their right mind would walk on a part.
function Places.IsBad(hit: RaycastResult): boolean
	if hit.Material == Enum.Material.Water or hit.Material == Enum.Material.CrackedLava then
		return true
	end
	local part = hit.Instance
	if part:IsA("Terrain") or not part:IsA("BasePart") or safe[part] then
		return false
	end
	return isNamedDeadly(part)
		or (
			math.max(part.Size.X, part.Size.Z) < PAD
			and not part:IsA("SpawnLocation")
			and part:FindFirstChildOfClass("TouchTransmitter") ~= nil
		)
end

--- Remembers that somebody stands on a pad and lives.
function Places.Learn(place: Vector3)
	local hit = Workspace:Raycast(place, Vector3.new(0, -8, 0), Readings.SolidParams())
	local part = hit and hit.Instance
	if not part or not part:IsA("BasePart") or part:IsA("Terrain") or safe[part] then
		return
	end
	safe[part] = true
	safeCount += 1
	if safeCount > MOST_SAFE then
		-- Forgets what isn't in the map any more, or everything when that isn't enough.
		safeCount = 0
		for known in safe do
			if known:IsDescendantOf(Workspace) then
				safeCount += 1
			else
				safe[known] = nil
			end
		end
		if safeCount > MOST_SAFE / 2 then
			table.clear(safe)
			safeCount = 0
		end
	end
end

--- The ground so many studs below a place.
function Places.Below(place: Vector3, studs: number): RaycastResult?
	return Workspace:Raycast(place, Vector3.new(0, -studs, 0), Readings.SolidParams())
end

--- Whether something deadly fills the air right over a place on the ground, also when one could walk through it.
function Places.IsDeadly(ground: Vector3): boolean
	local params = OverlapParams.new()
	params.MaxParts = 12
	for _, part in Workspace:GetPartBoundsInRadius(ground + Vector3.new(0, 1.6, 0), 1, params) do
		if isNamedDeadly(part) and not safe[part] then
			return true
		end
	end
	return false
end

------------------------------------------------------------------------------------- where to stop

--- Whether there are walls on both sides of somebody, as in a door.
function Places.IsNarrow(middle: Vector3, scale: number): boolean
	local params = Readings.SolidParams()
	for _, way in { Vector3.xAxis, Vector3.zAxis, Vector3.new(0.7, 0, 0.7), Vector3.new(0.7, 0, -0.7) } do
		local reach = way * NARROW * scale
		if Workspace:Raycast(middle, reach, params) and Workspace:Raycast(middle, -reach, params) then
			return true
		end
	end
	return false
end

--- Whether a middle is inside of something solid. Rays don't see what they begin in.
function Places.IsInside(middle: Vector3, scale: number): boolean
	local params = OverlapParams.new()
	params.FilterDescendantsInstances = Readings.SolidParams().FilterDescendantsInstances
	params.RespectCanCollide = true
	params.MaxParts = 1
	return #Workspace:GetPartBoundsInRadius(middle, 0.9 * scale, params) > 0
end

--- Whether a body can stop at a place on the ground without looking lost or being in anybody's way.
function Places.IsGood(ground: RaycastResult, scale: number): boolean
	if ground.Normal.Y < SLOPED or Places.IsBad(ground) then
		return false
	end
	local params = Readings.SolidParams()
	local spot = ground.Position
	if Workspace:Raycast(spot + Vector3.new(0, 0.1, 0), Vector3.new(0, HEADROOM * scale, 0), params) then
		return false
	end
	local middle = spot + Vector3.new(0, 3 * scale, 0)
	if Places.IsInside(middle, scale) then
		return false
	end
	for _, way in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local reach = way * EDGE * scale
		-- Behind a wall there is no edge.
		if not Workspace:Raycast(middle, reach, params) then
			local around = Places.Below(middle + reach, 3 * scale + EDGE_DROP)
			if not around or Places.IsBad(around) then
				return false
			end
		end
	end
	if Places.IsNarrow(middle, scale) then
		return false
	end
	local overlap = OverlapParams.new()
	overlap.MaxParts = LOOKED_AT
	for _, part in Workspace:GetPartBoundsInRadius(spot, SPAWN_ROOM, overlap) do
		if part:IsA("SpawnLocation") then
			return false
		elseif
			part:FindFirstChildWhichIsA("ProximityPrompt", true)
			or part:FindFirstChildOfClass("ClickDetector")
		then
			local offset = (part.Position - spot) * FLAT
			if offset.Magnitude < USED_ROOM then
				return false
			end
		end
	end
	return not Places.IsDeadly(spot)
end

--- A place on the ground where a body can stop, between so many studs away from somewhere, or nil. Accept can say no to it.
--- Heading is the way to look in first, as an angle around Y, and spread how far to both sides of it.
function Places.Around(
	center: Vector3,
	least: number,
	most: number,
	scale: number,
	accept: ((spot: Vector3) -> boolean)?,
	heading: number?,
	spread: number?
): Vector3?
	local first = heading or random:NextNumber(0, 2 * math.pi)
	for index = 1, TRIES do
		-- Farther and farther to the sides, so that it isn't somewhere else in vain.
		local share = if spread then spread * index / TRIES else math.pi
		local angle = first + random:NextNumber(-share, share)
		local away = random:NextNumber(least, most)
		local above = if random:NextNumber() < UPSTAIRS then FLOOR_ABOVE else ABOVE
		local from = center + Vector3.new(-math.sin(angle) * away, above, -math.cos(angle) * away)
		local ground = Places.Below(from, above + 40)
		if ground and (not accept or accept(ground.Position)) and Places.IsGood(ground, scale) then
			return ground.Position
		end
	end
	return nil
end

--- Whether one can walk straight from the middle of a body to a place on the ground, over steps and slopes, without a wall,
--- a gap or anything bad on the way.
function Places.IsStraight(middle: Vector3, goal: Vector3, foot: number, scale: number): boolean
	local params = Readings.SolidParams()
	local way = (goal - middle) * FLAT
	local length = way.Magnitude
	if length < 0.1 then
		return true
	end
	local along = way.Unit
	local side = Vector3.new(-along.Z, 0, along.X) * 0.9 * scale
	local knee, head = Vector3.new(0, Places.KNEE * scale, 0), Vector3.new(0, Places.HEAD * scale, 0)
	local count = math.ceil(length / 1.5)
	local from = middle
	for index = 1, count do
		local flat = middle + way * (index / count)
		local to = Vector3.new(flat.X, from.Y, flat.Z)
		if
			Workspace:Raycast(from + knee + side, to - from, params)
			or Workspace:Raycast(from + knee - side, to - from, params)
			or Workspace:Raycast(from + head, to - from, params)
		then
			return false
		end
		local ground = Places.Below(to + knee, foot + (Places.KNEE + Places.STEP) * scale)
		if not ground or ground.Normal.Y < STEEP or Places.IsBad(ground) then
			return false
		end
		local rise = ground.Position.Y + foot - from.Y
		if rise > Places.STEP * scale then
			return false
		end
		from = Vector3.new(to.X, from.Y + rise, to.Z)
	end
	return math.abs(from.Y - foot - goal.Y) < 2
end

------------------------------------------------------------------------------------- seats

--- Whether a bot could sit on a seat: a free one that stands still and does nothing else.
function Places.IsFreeSeat(seat: Seat): boolean
	if seat.Occupant or seat.Disabled or not seat.CanTouch or not seat:IsDescendantOf(Workspace) then
		return false
	end
	-- One that isn't anchored is part of something that drives, turns or falls over.
	if not seat.Anchored or seat.CFrame.UpVector.Y < 0.95 then
		return false
	end
	return seat:FindFirstChildWhichIsA("ProximityPrompt", true) == nil
		and seat:FindFirstChildWhichIsA("LuaSourceContainer", true) == nil
end

--- Free seats around a place.
function Places.FindSeats(place: Vector3, reach: number): { Seat }
	local params = OverlapParams.new()
	params.MaxParts = 400
	local seats: { Seat } = {}
	for _, part in Workspace:GetPartBoundsInRadius(place, reach, params) do
		if part:IsA("Seat") and Places.IsFreeSeat(part) then
			table.insert(seats, part)
		end
	end
	return seats
end

return Places
