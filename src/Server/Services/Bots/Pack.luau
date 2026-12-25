--!strict
--[[
	Everybody who walks with the same player, those that follow them all the time and those that do for a while. Each has a place of
	its own in a disc that is pulled along, see Crew, whether there are two of them or two thousand. This finds the ground there.

	Whoever can't be seen is followed nowhere: the disc stays where they were last.
]]

local Crew = require(script.Parent.Crew)
local Places = require(script.Parent.Places)

export type Pack = {
	Crew: Crew.Crew,
	--- Where whoever they follow was last, on the ground, also while they jump or fly.
	Leader: Vector3,
	--- How high the ground is in the middle of the disc.
	Floor: number,
	--- The way from the middle to the leader, which is that of all of them.
	WayX: number,
	WayZ: number,
}

--- Studs between two places, for a scale of 1.
local SPACING = 3.5
--- Studs around the leader in which nobody has their place.
local ROOM = 3
--- Studs that the ground of a place may be over or under that of the leader, and how much more for each stud away from them.
local STEP, SLOPE = 3, 0.6
--- Studs below somebody who jumps or flies in which there is ground.
local DEEP = 100
--- Studs up or down that are as good as level.
local LEVEL = 1
--- Where else the ground is looked for, in studs over and under where it should be.
local LEVELS = { 0, -7, 7 }
--- The studs that the group is wide to each side while it walks: at least, at most, and as the share of the radius of the disc.
local NARROWEST, WIDEST, SHARE = 1.5, 18, 0.6

local FLAT = Vector3.new(1, 0, 1)

local Pack = {}

local packs: { [Player]: Pack } = {}

--- Adds one that walks with somebody. Its place is one near where it is on the ground.
function Pack.Join(leader: Player, id: number, place: Vector3, scale: number)
	local pack = packs[leader]
	if not pack then
		pack = {
			Crew = Crew.new(place, SPACING * math.max(scale, 0.6)),
			Leader = place,
			Floor = place.Y,
			WayX = 0,
			WayZ = -1,
		}
		packs[leader] = pack
	end
	Crew.Add((pack :: Pack).Crew, id, place)
end

function Pack.Leave(leader: Player, id: number)
	local pack = packs[leader]
	if pack then
		Crew.Remove(pack.Crew, id)
		if Crew.Count(pack.Crew) == 0 then
			packs[leader] = nil
		end
	end
end

function Pack.Get(leader: Player?): Pack?
	return if leader then packs[leader] else nil
end

--- Pulls all of them to where whoever they follow is now. Once in each tick.
function Pack.Step(people: { Places.Person })
	for _, person in people do
		local pack = packs[person.Player]
		if not pack then
			continue
		end
		local ground = Places.Below(person.Feet + Vector3.new(0, 1, 0), DEEP)
		pack.Leader = if ground then ground.Position else person.Feet
		local crew = pack.Crew
		Crew.Move(crew, pack.Leader)
		local wayX, wayZ = pack.Leader.X - crew.X, pack.Leader.Z - crew.Z
		local length = math.sqrt(wayX * wayX + wayZ * wayZ)
		if length > 1 then
			pack.WayX, pack.WayZ = wayX / length, wayZ / length
		end
		-- From where that was the last time, and else as high as the leader.
		local middle: number? = nil
		for _, y in { pack.Floor, pack.Leader.Y } do
			local _, height = Places.Ground(crew.X, y, crew.Z)
			if height and Places.HasRoom(crew.X, y, crew.Z, 1) then
				middle = height
				break
			end
		end
		pack.Floor = middle or pack.Leader.Y
	end
end

--- Where one should be along x and z. Next to the leader and not in them.
function Pack.PlaceOf(pack: Pack, id: number): (number?, number)
	local x, z = Crew.PlaceOf(pack.Crew, id)
	if not x then
		return nil, 0
	end
	local offX, offZ = x - pack.Leader.X, z - pack.Leader.Z
	local away = math.sqrt(offX * offX + offZ * offZ)
	if away >= ROOM then
		return x, z
	elseif away < 0.1 then
		offX, offZ, away = math.sin(id * 2.4), math.cos(id * 2.4), 1
	end
	return pack.Leader.X + offX / away * ROOM, pack.Leader.Z + offZ / away * ROOM
end

--- The ground at a place of the disc, if somebody can stand there and get there from where the leader walks.
local function groundAt(pack: Pack, x: number, z: number): Vector3?
	-- As high as a slope between the middle of the disc and the leader goes on.
	local crew, leader = pack.Crew, pack.Leader
	local wayX, wayZ = leader.X - crew.X, leader.Z - crew.Z
	local length = wayX * wayX + wayZ * wayZ
	local share = if length > 1 then ((x - crew.X) * wayX + (z - crew.Z) * wayZ) / length else 0
	local y = pack.Floor + (leader.Y - pack.Floor) * math.clamp(share, -2, 2)
	local most = STEP + SLOPE * ((Vector3.new(x, 0, z) - leader) * FLAT).Magnitude
	for _, level in LEVELS do
		local isGood, height = Places.Ground(x, y + level, z)
		if height and math.abs(height - leader.Y) < most then
			if not isGood or not Places.HasRoom(x, y + level, z, 1) then
				return nil
			end
			local place = Vector3.new(x, height, z)
			if math.abs(height - y) > LEVEL and length > 1 then
				-- It may be next to a ramp that they go up, or below a bridge.
				share = math.clamp(share, 0, 1)
				local beside = Vector3.new(
					crew.X + wayX * share,
					pack.Floor + (leader.Y - pack.Floor) * share,
					crew.Z + wayZ * share
				)
				if Places.HasGround(beside, place, 1) == false then
					return nil
				end
			end
			return place
		end
	end
	return nil
end

--- Where one should go, on the ground, and whether that is its own place. Where that is over an edge or in something bad it is
--- nearer to the leader.
function Pack.GoalOf(pack: Pack, id: number): (Vector3, boolean)
	local x, z = Pack.PlaceOf(pack, id)
	if not x then
		return pack.Leader, false
	end
	local leader = pack.Leader
	for _, share in { 1, 0.66, 0.33 } do
		local ground = groundAt(pack, leader.X + (x - leader.X) * share, leader.Z + (z - leader.Z) * share)
		if ground then
			return ground, share == 1
		end
	end
	return leader, false
end

--- A place on the ground, moved on along with everybody. Nil when there is nowhere to stand.
function Pack.Ahead(place: Vector3, way: Vector3, scale: number): Vector3?
	local x, z = place.X + way.X, place.Z + way.Z
	for _, level in LEVELS do
		local isGood, height = Places.Ground(x, place.Y + level, z)
		if height then
			return if isGood and Places.HasRoom(x, place.Y + level, z, scale)
				then Vector3.new(x, height, z)
				else nil
		end
	end
	return nil
end

--- Its lane while all of them walk, from -1 on the left to 1 on the right, and the studs that they are wide to each side.
function Pack.LaneOf(pack: Pack, id: number): (number, number)
	-- A disc has most of its places in the middle. Lanes are all as full as each other.
	local side = Crew.SideOf(pack.Crew, id, pack.WayX, pack.WayZ)
	return 2 / math.pi * (side * math.sqrt(1 - side * side) + math.asin(side)),
		math.clamp(Crew.RadiusOf(pack.Crew) * SHARE, NARROWEST, WIDEST)
end

--- Studs from the middle of the disc to its edge.
function Pack.RadiusOf(pack: Pack): number
	return Crew.RadiusOf(pack.Crew)
end

--- Forgets everybody.
function Pack.Clear()
	table.clear(packs)
end

return Pack
