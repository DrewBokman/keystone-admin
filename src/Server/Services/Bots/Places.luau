--!strict
--[[
	Where bots can walk and stand, and where it makes sense to go. Everything is asked of the map at that moment, so it works
	in any experience, and nothing of the map is changed.

	Bots don't touch anything, so nothing hurts them and no pad works for them. To look sensible they keep away from it all the
	same: from what is called lava or the like, from parts that wait for a touch until somebody has stood on them, from water,
	from edges, and from where they would be in the way. Where nothing else is left, an edge or a narrow way has to do.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Characters = require(Server.Characters)
local Rays = require(script.Parent.Rays)
local Readings = require(Server.Services.Readings)

--- A place on the ground, and somebody who stands in the world as bots see them.
export type Person = {
	Player: Player,
	--- Where their eyes, their middle and their feet are.
	Eyes: Vector3,
	Place: Vector3,
	Feet: Vector3,
	--- Studs per second to the sides.
	Speed: Vector3,
}

local Places = {
	--- How many studs high a step may be.
	STEP = 2.2,
	--- Studs from the middle of a body to where walls are looked for, which is right over the highest step, and to its head.
	KNEE = -0.55,
	HEAD = 1.6,
	--- A gap between walls that is narrower than twice this is a door or a corridor.
	NARROW = 3.2,
}

local FLAT = Vector3.new(1, 0, 1)
--- Ground that is steeper can't be walked on, and nobody stops where it is steeper than that.
local STEEP, SLOPED = 0.5, 0.85
--- Studs of free height that a body needs over the ground.
local HEADROOM = 6
--- Studs around a place in which the ground has to go on, or it is the edge of something, and how deep that may be.
local EDGE, EDGE_DROP = 5, 2.5
--- The same where there is no better place, such as on the small platforms of an obstacle course.
local TIGHT_EDGE = 1.8
--- Studs around spawns that stay free, and around things that people use.
local SPAWN_ROOM, USED_ROOM = 12, 5
--- How many things around a place are looked at.
local LOOKED_AT = 60
--- Words in the names of parts that nobody wants to stand in, and those that also are the end of harmless ones, such as of
--- "Skill", "Avoid" and "Strap". These only count where a word begins.
local DEADLY =
	{ "lava", "magma", "acid", "toxic", "spike", "death", "deadly", "poison", "danger", "damage", "hurt" }
local DEADLY_WORDS = { "kill", "void", "trap" }
--- Studs up to which a part that waits for a touch is taken for a pad or something worse. The ground of a whole map isn't.
local PAD = 200
--- How many kinds of parts that somebody has stood on are remembered, and how many seconds they have to stand there unhurt
--- for that.
local MOST_SAFE, SURE = 300, 2.5
--- Studs that the feet of somebody who stands may be over the ground.
local STANDS = 0.7
--- Tries to find a place around somebody or something.
local TRIES = 10
--- Rays that one of those takes at most.
local TRY = 24
--- Studs over somewhere from which the ground is looked for. Seldom it is much more, which finds the floor above.
local ABOVE, FLOOR_ABOVE, UPSTAIRS = 6, 22, 0.12

local random = Random.new()

--- What somebody has stood on unhurt, so nothing can be wrong with it. Whatever looks the same is meant as well, or bots
--- would never get off the first of many tiles.
local safe: { [string]: boolean } = {}
local safeCount = 0
--- Whoever stands on something that looks bad right now, and since when.
local trial: { Player: Player, Part: BasePart, Health: number, Since: number }? = nil

------------------------------------------------------------------------------------- what is below

local function isNamedDeadly(part: Instance): boolean
	local name = string.lower(part.Name)
	for _, word in DEADLY do
		if string.find(name, word, 1, true) then
			return true
		end
	end
	for _, word in DEADLY_WORDS do
		local first = string.find(name, word, 1, true)
		if first then
			-- At the beginning, after something that is no letter, or as in "RedKillBrick".
			local before, own =
				string.sub(part.Name, first - 1, first - 1), string.sub(part.Name, first, first)
			if first == 1 or not string.match(before, "%a") or string.match(before .. own, "%l%u") then
				return true
			end
		end
	end
	return false
end

--- What parts have in common that somebody would take for the same.
local function kindOf(part: BasePart): string
	return `{part.Name} {part.Size} {part.Material.Name} {part.Color}`
end

--- Whether nobody in their right mind would walk on a part.
function Places.IsBad(hit: RaycastResult): boolean
	if hit.Material == Enum.Material.Water or hit.Material == Enum.Material.CrackedLava then
		return true
	end
	local part = hit.Instance
	if part:IsA("Terrain") or not part:IsA("BasePart") then
		return false
	end
	local looksBad = isNamedDeadly(part)
		or (
			math.max(part.Size.X, part.Size.Z) < PAD
			and not part:IsA("SpawnLocation")
			and part:FindFirstChildOfClass("TouchTransmitter") ~= nil
		)
	return looksBad and not safe[kindOf(part)]
end

--- Remembers that something isn't bad after all.
local function trust(part: BasePart)
	local kind = kindOf(part)
	if not safe[kind] then
		if safeCount >= MOST_SAFE then
			table.clear(safe)
			safeCount = 0
		end
		safe[kind] = true
		safeCount += 1
	end
end

--- What looks bad and is right below the feet of somebody, or nil.
local function findBadBelow(parts: Characters.Parts): BasePart?
	local ground = Places.Below(parts.Root.Position, Readings.StandingHeight(parts) + STANDS)
	local part = ground and ground.Instance
	if ground and part and part:IsA("BasePart") and not part:IsA("Terrain") and Places.IsBad(ground) then
		return part
	end
	return nil
end

--- Watches somebody who can be hurt. What they stand on for some seconds without harm is no trap, however it looks: jumping
--- over lava or dying in it says nothing. Returns whether they have to be watched on, so it is one at a time.
function Places.Learn(player: Player, parts: Characters.Parts): boolean
	local part, health, now = findBadBelow(parts), parts.Humanoid.Health, os.clock()
	if not part then
		trial = nil
		return false
	end
	local before = trial
	if
		not before
		or before.Player ~= player
		or before.Part ~= part
		or health < before.Health
		or parts.Humanoid.MaxHealth == math.huge
		or parts.Character:FindFirstChildOfClass("ForceField")
	then
		-- Whoever is hurt there or can't be hurt proves nothing.
		local isNew = not before or before.Player ~= player
		trial = { Player = player, Part = part, Health = health, Since = now }
		return isNew
	end
	if now - before.Since > SURE then
		trial = nil
		trust(part)
		return false
	end
	return true
end

--- Takes a floor that waits for touches for what it is, when somebody stands on it who wants bots around them. What is called
--- lava or the like has to prove itself.
function Places.TrustBelow(parts: Characters.Parts)
	local part = findBadBelow(parts)
	if part and not isNamedDeadly(part) then
		trust(part)
	end
end

--- Forgets who was being watched and what places are like, for when there are no bots.
function Places.Rest()
	trial = nil
	Places.Forget()
end

--- The ground so many studs below a place.
function Places.Below(place: Vector3, studs: number): RaycastResult?
	return Rays.Cast(place, Vector3.new(0, -studs, 0))
end

--- Whether something deadly fills the air right over a place on the ground, also when one could walk through it.
function Places.IsDeadly(ground: Vector3): boolean
	local params = OverlapParams.new()
	params.MaxParts = 12
	for _, part in Workspace:GetPartBoundsInRadius(ground + Vector3.new(0, 1.6, 0), 1, params) do
		if isNamedDeadly(part) and not safe[kindOf(part)] then
			return true
		end
	end
	return false
end

------------------------------------------------------------------------------------- where to stop

--- Whether there are walls on both sides of somebody, as in a door.
function Places.IsNarrow(middle: Vector3, scale: number): boolean
	for _, way in { Vector3.xAxis, Vector3.zAxis, Vector3.new(0.7, 0, 0.7), Vector3.new(0.7, 0, -0.7) } do
		local reach = way * Places.NARROW * scale
		if Rays.Cast(middle, reach) and Rays.Cast(middle, -reach) then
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

--- Whether the ground goes on around the middle of a body, for so many studs.
local function isOverGround(middle: Vector3, scale: number, studs: number): boolean
	for _, way in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local reach = way * studs * scale
		-- Behind a wall there is no edge.
		if not Rays.Cast(middle, reach) then
			local around = Places.Below(middle + reach, 3 * scale + EDGE_DROP)
			if not around or Places.IsBad(around) then
				return false
			end
		end
	end
	return true
end

--- What was found out about places lately: 2 for good ones, 1 for where one can stand, and until when that is believed.
local known: { [number]: { Kind: number, Until: number } } = {}
local knownCount = 0
--- Seconds for that, how many places at most, and how many studs are one place.
local REMEMBERED, MOST_KNOWN, KNOWN_CELL = 20, 4000, 1

--- One number for each place of a grid.
local function keyOf(x: number, y: number, z: number, cell: number, storey: number): number
	return ((x // cell % 131072) * 131072 + z // cell % 131072) * 8192 + y // storey % 8192
end

local function judge(ground: RaycastResult, scale: number): (boolean, boolean)
	if ground.Normal.Y < SLOPED or Places.IsBad(ground) then
		return false, false
	end
	local spot = ground.Position
	if Rays.Cast(spot + Vector3.new(0, 0.1, 0), Vector3.new(0, HEADROOM * scale, 0)) then
		return false, false
	end
	local middle = spot + Vector3.new(0, 3 * scale, 0)
	if Places.IsInside(middle, scale) or Places.IsDeadly(spot) then
		return false, false
	end
	local isWide = isOverGround(middle, scale, EDGE)
	local canStand = (isWide or isOverGround(middle, scale, TIGHT_EDGE))
		and not ground.Instance:IsA("SpawnLocation")
	if not isWide or Places.IsNarrow(middle, scale) then
		return false, canStand
	end
	local overlap = OverlapParams.new()
	overlap.MaxParts = LOOKED_AT
	for _, part in Workspace:GetPartBoundsInRadius(spot, SPAWN_ROOM, overlap) do
		if part:IsA("SpawnLocation") then
			return false, canStand
		elseif
			part:FindFirstChildWhichIsA("ProximityPrompt", true)
			or part:FindFirstChildOfClass("ClickDetector")
		then
			local offset = (part.Position - spot) * FLAT
			if offset.Magnitude < USED_ROOM then
				return false, canStand
			end
		end
	end
	return true, true
end

--- Whether a body can stop at a place on the ground without looking lost or being in anybody's way. The second result is
--- whether it can stand there at least, for when there is nothing better.
function Places.IsGood(ground: RaycastResult, scale: number): (boolean, boolean)
	-- It takes a lot of rays, and with many bots somebody has asked for about the same place before.
	local spot = ground.Position
	local key = keyOf(spot.X, spot.Y, spot.Z, KNOWN_CELL, 1) + math.clamp(scale * 8 // 1, 1, 63) / 64
	local before, now = known[key], os.clock()
	if before and now < before.Until and ground.Normal.Y >= SLOPED and not Places.IsBad(ground) then
		return before.Kind == 2, before.Kind >= 1
	end
	local isGood, canStand = judge(ground, scale)
	if not before then
		if knownCount >= MOST_KNOWN then
			table.clear(known)
			knownCount = 0
		end
		knownCount += 1
	end
	known[key] = { Kind = if isGood then 2 elseif canStand then 1 else 0, Until = now + REMEMBERED }
	return isGood, canStand
end

--- A place on the ground where a body can stop, between so many studs away from somewhere, or nil. Accept can say no to it.
--- Heading is the way to look in first, as an angle around Y, and spread how far to both sides of it. The second result, when
--- there is none, is a place where it can stand at least: near an edge, in a narrow way or next to a spawn.
function Places.Around(
	center: Vector3,
	least: number,
	most: number,
	scale: number,
	accept: ((spot: Vector3) -> boolean)?,
	heading: number?,
	spread: number?
): (Vector3?, Vector3?)
	local tight: Vector3? = nil
	local first = heading or random:NextNumber(0, 2 * math.pi)
	for index = 1, TRIES do
		-- Also before the first one: somebody may look for several places in one thought.
		if not Rays.HasAny(TRY) then
			break
		end
		-- Farther and farther to the sides, so that it isn't somewhere else in vain.
		local share = if spread then spread * index / TRIES else math.pi
		local angle = first + random:NextNumber(-share, share)
		local away = random:NextNumber(least, most)
		local above = if random:NextNumber() < UPSTAIRS then FLOOR_ABOVE else ABOVE
		local from = center + Vector3.new(-math.sin(angle) * away, above, -math.cos(angle) * away)
		local ground = Places.Below(from, above + 40)
		if ground and (not accept or accept(ground.Position)) then
			local isGood, canStand = Places.IsGood(ground, scale)
			if isGood then
				return ground.Position, nil
			elseif canStand and not tight then
				tight = ground.Position
			end
		end
	end
	return nil, tight
end

--- The middle of something around a place where a body can stand at least, or nil. For where there is so little ground that
--- looking anywhere finds none, such as on a row of small platforms.
function Places.OnSomething(
	center: Vector3,
	reach: number,
	scale: number,
	accept: (spot: Vector3) -> boolean
): Vector3?
	local params = OverlapParams.new()
	params.FilterDescendantsInstances = Readings.SolidParams().FilterDescendantsInstances
	params.RespectCanCollide = true
	params.MaxParts = LOOKED_AT
	local parts = Workspace:GetPartBoundsInRadius(center, reach, params)
	for _ = 1, math.min(TRIES, #parts) do
		if not Rays.HasAny(TRY) then
			break
		end
		local part = table.remove(parts, random:NextInteger(1, #parts)) :: BasePart
		-- From over its highest corner, however it is turned.
		local half = part.Size.Magnitude / 2
		local ground = Places.Below(part.Position + Vector3.new(0, half + 1, 0), half + 1)
		if ground and accept(ground.Position) then
			local isGood, canStand = Places.IsGood(ground, scale)
			if isGood or canStand then
				return ground.Position
			end
		end
	end
	return nil
end

--- Whether something deadly that rays go through, such as lava without collisions, is on a straight way.
local function isDeadlyBetween(from: Vector3, to: Vector3): boolean
	local params = OverlapParams.new()
	params.MaxParts = 40
	local over = Vector3.new(0, 1.6, 0)
	local size = Vector3.new(1.5, 2, (to - from).Magnitude)
	local frame = CFrame.lookAt(from:Lerp(to, 0.5) + over, to + over)
	for _, part in Workspace:GetPartBoundsInBox(frame, size, params) do
		if not part.CanCollide and isNamedDeadly(part) and not safe[kindOf(part)] then
			return true
		end
	end
	return false
end

--- Whether one can walk straight from the middle of a body to a place on the ground, over steps and slopes, without a wall,
--- a gap or anything bad on the way.
function Places.IsStraight(middle: Vector3, goal: Vector3, foot: number, scale: number): boolean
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
			Rays.Cast(from + knee + side, to - from)
			or Rays.Cast(from + knee - side, to - from)
			or Rays.Cast(from + head, to - from)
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
		and not isDeadlyBetween(middle - Vector3.new(0, foot, 0), goal)
end

------------------------------------------------------------------------------------- straight ways

--- What rays found out about the ground lately, for all bots that ask about the same few studs soon after each other: how high
--- it is, whether that is a place to walk on, and until when it is believed.
type Ground = { Height: number?, IsGood: boolean, Until: number, HasRoom: boolean? }
local grounds: { [number]: Ground } = {}
local groundCount = 0
--- Studs that are one place, seconds for which that is believed, how many there are at most, and how far over and under a height the
--- ground is looked for.
local GROUND_CELL, GROUND_SECONDS, MOST_GROUNDS, OVER, UNDER = 3, 4, 6000, 3, 5
--- Studs over the feet at which walls are looked for: right over the highest step, and at the head.
local KNEE_HIGH, HEAD_HIGH = 2.45, 4.6
--- Studs to the side of the middle at which that is done, and up or down that the ground may be off a straight line.
local SHOULDER, UNEVEN = 0.9, 2.2

--- The ground around a height: whether somebody can walk there, and how high it is, or nil when there is none. It may be that of up
--- to three studs next to it and some seconds ago, so it is good for finding out about a way and not for putting feet on it.
function Places.Ground(x: number, y: number, z: number): (boolean, number?)
	local key, now = keyOf(x, y, z, GROUND_CELL, 3), os.clock()
	local before = grounds[key]
	if before and now < before.Until then
		return before.IsGood, before.Height
	end
	local hit = Places.Below(Vector3.new(x, y + OVER, z), OVER + UNDER)
	local isGood = hit ~= nil
		and hit.Normal.Y >= STEEP
		and not Places.IsBad(hit)
		and not Places.IsDeadly(hit.Position)
	if before then
		before.Height, before.IsGood, before.Until = hit and hit.Position.Y, isGood, now + GROUND_SECONDS
		before.HasRoom = nil
		return isGood, before.Height
	elseif groundCount >= MOST_GROUNDS then
		table.clear(grounds)
		groundCount = 0
	end
	groundCount += 1
	grounds[key] = { Height = hit and hit.Position.Y, IsGood = isGood, Until = now + GROUND_SECONDS }
	return isGood, hit and hit.Position.Y
end

--- Whether somebody has room on the ground that Ground has just found there, and isn't in a wall or under a floor. Just as
--- old and just as exact.
function Places.HasRoom(x: number, y: number, z: number, scale: number): boolean
	local ground = grounds[keyOf(x, y, z, GROUND_CELL, 3)]
	if not ground or not ground.Height then
		return false
	end
	local hasRoom = ground.HasRoom
	if hasRoom == nil then
		hasRoom = not Places.IsInside(Vector3.new(x, ground.Height + 3 * scale, z), scale)
		ground.HasRoom = hasRoom
	end
	return hasRoom :: boolean
end

--- Whether good ground goes on all along a straight line between two places on it. Nil when there are no rays left to find out.
function Places.HasGround(from: Vector3, to: Vector3, scale: number): boolean?
	local way = to - from
	local count = math.ceil((way * FLAT).Magnitude / GROUND_CELL)
	for index = 1, count do
		local spot = from + way * (index / count)
		if not Rays.Has(1) then
			return nil
		end
		local isGood, height = Places.Ground(spot.X, spot.Y, spot.Z)
		if not isGood or math.abs((height or 0) - spot.Y) > UNEVEN * scale then
			-- That can have been the ground next to it.
			local hit = Places.Below(spot + Vector3.new(0, OVER, 0), OVER + UNDER)
			if
				not hit
				or math.abs(hit.Position.Y - spot.Y) > UNEVEN * scale
				or hit.Normal.Y < STEEP
				or Places.IsBad(hit)
				or Places.IsDeadly(hit.Position)
			then
				return false
			end
		end
	end
	return true
end

--- Whether nothing solid is on a straight line between two places on the ground, at both knees and at the head.
function Places.IsOpen(from: Vector3, to: Vector3, scale: number): boolean
	local way = to - from
	local flat = way * FLAT
	if flat.Magnitude < 0.1 then
		return true
	end
	local side = Vector3.new(-flat.Z, 0, flat.X).Unit * SHOULDER * scale
	local knee = Vector3.new(0, KNEE_HIGH * scale, 0)
	return Rays.Cast(from + side + knee, way) == nil
		and Rays.Cast(from - side + knee, way) == nil
		and Rays.Cast(from + Vector3.new(0, HEAD_HIGH * scale, 0), way) == nil
end

--- Whether somebody can walk straight from one place on the ground to another. It costs three rays, and a few more where nobody
--- has asked lately. Nil when there are none left to find out.
function Places.IsFree(from: Vector3, to: Vector3, scale: number): boolean?
	local rise, length = math.abs(to.Y - from.Y), ((to - from) * FLAT).Magnitude
	if rise > length + UNEVEN * scale then
		return false
	elseif not Rays.Has(3) then
		return nil
	elseif not Places.IsOpen(from, to, scale) then
		return false
	end
	return Places.HasGround(from, to, scale)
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

--- Forgets what was found out about places.
function Places.Forget()
	table.clear(known)
	table.clear(grounds)
	knownCount, groundCount = 0, 0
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
