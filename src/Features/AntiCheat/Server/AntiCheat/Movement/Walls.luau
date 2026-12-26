--!strict
--[[
	Finds players who go through something solid.

	A ray from where they were to where they are is only the start. A door may have been open on their device, they
	may have gone around a corner between two samples, and some places have things that only look solid to the
	server. So a hit has to survive all of that, and one alone is only enough when it is very clear.
]]

local PhysicsService = game:GetService("PhysicsService")
local Workspace = game:GetService("Workspace")

--- Studs of the thinnest wall that counts. Rays cut corners and edges that are thinner than this.
local THIN = 1
--- Studs of a wall that nobody gets through by accident.
local THICK = 4
--- Seconds after a change in which a part is left alone, and that a hit waits to see whether it changes.
local CHANGED = 2
local WAIT = 0.5
--- Hits within so many seconds that are enough, and the same for those after a pause.
local HITS = 3
local HIT_MEMORY = 20
local UNSURE_MEMORY = 300
--- Trusted players who have to pass a part before everyone may.
local PASSERS = 3
--- Things that a ray can go through on its way, such as loose parts.
local MAX_LAYERS = 4
--- Studs that are too far for a ray to say anything.
local MAX_WAY = 100
--- Parts that are remembered.
local MAX_KNOWN = 300
--- Studs that are no way yet. They add up until they are one.
local SHORT = 0.05
--- A ray goes this many times as far as somebody did, up to so many studs. Until that is so many seconds ago, whoever
--- goes on along it needs no other one, also up to so many studs beside it.
local AHEAD = 4
local MAX_AHEAD = 40
local AHEAD_SECONDS = 0.5
local ASIDE = 0.25

type Known = {
	--- When it last moved, or let players through or not.
	ChangedAt: number,
	--- Which trusted players went through it, by user ID, and how many.
	Passers: { [number]: boolean },
	Passed: number,
	SeenAt: number,
	Connections: { RBXScriptConnection },
}
type Waiting = {
	Part: BasePart,
	Place: CFrame,
	Thickness: number,
	At: number,
	IsUnsure: boolean,
}

export type Track = {
	Character: Model,
	Rays: RaycastParams,
	--- Collision groups that the character was in before, and when it left them.
	Groups: { [string]: number },
	Waiting: { Waiting },
	Hits: { { At: number, IsUnsure: boolean, Part: BasePart } },
	--- What they went through before.
	Before: { [BasePart]: boolean },
	--- The end of the last way, and the point close to it that rays have reached. The next way goes on from there, so
	--- that nobody gets into a wall between two rays.
	End: Vector3?,
	Reached: Vector3,
	--- What the last ray found free: from where, which way, how far and when.
	FreeFrom: Vector3,
	FreeDirection: Vector3,
	FreeLength: number,
	FreeAt: number,
}

export type Way = {
	From: Vector3,
	To: Vector3,
	--- Studs that they can have gone meanwhile, and the height of a jump.
	Reach: number,
	JumpHeight: number,
	--- Whether it came after a pause.
	IsUnsure: boolean,
	At: number,
}

local Walls = {}

local known: { [BasePart]: Known } = {}
local knownCount = 0

function Walls.new(character: Model, root: BasePart): Track
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = { character }
	rays.RespectCanCollide = true
	rays.IgnoreWater = true
	-- What this character can walk through, a ray in its group goes through as well.
	rays.CollisionGroup = root.CollisionGroup
	return {
		Character = character,
		Rays = rays,
		Groups = {},
		Waiting = {},
		Hits = {},
		Before = setmetatable({}, { __mode = "k" }) :: any,
		Reached = Vector3.zero,
		FreeFrom = Vector3.zero,
		FreeDirection = Vector3.zero,
		FreeLength = 0,
		FreeAt = -math.huge,
	}
end

--- Whether characters of a collision group go through a part.
local function isOpenTo(part: BasePart, group: string): boolean
	return not PhysicsService:CollisionGroupsAreCollidable(group, part.CollisionGroup)
end

--- Takes note of the collision group that a character is in now. Scripts for teams and passes change it while somebody
--- lives. Their device hears of that later, so what the group before went through is open to them for a moment longer.
function Walls.SetGroup(track: Track, group: string, now: number)
	local rays = track.Rays
	if rays.CollisionGroup == group then
		return
	end
	track.Groups[rays.CollisionGroup] = now
	rays.CollisionGroup = group
	track.FreeAt = -math.huge
	-- A script on their device can have let them through already.
	for index = #track.Waiting, 1, -1 do
		if isOpenTo(track.Waiting[index].Part, group) then
			table.remove(track.Waiting, index)
		end
	end
end

--- Whether a character could go through a part until a moment ago, because of the group that it was in.
local function wasOpen(track: Track, part: BasePart, now: number): boolean
	for group, at in track.Groups do
		if now - at > CHANGED then
			track.Groups[group] = nil
		elseif isOpenTo(part, group) then
			return true
		end
	end
	return false
end

--- Whether a script on the server lets a character through a part.
local function letsThrough(part: BasePart, character: Model): boolean
	for _, found in part:GetNoCollisionConstraints() do
		local constraint = found :: NoCollisionConstraint
		local other = if constraint.Part0 == part then constraint.Part1 else constraint.Part0
		if constraint.Enabled and other and other:IsDescendantOf(character) then
			return true
		end
	end
	return false
end

local function forget(part: BasePart)
	local entry = known[part]
	if entry then
		known[part] = nil
		knownCount -= 1
		for _, connection in entry.Connections do
			connection:Disconnect()
		end
	end
end

--- What is remembered about a part. From the first time on, its changes are watched.
local function recall(part: BasePart, now: number): Known
	local entry = known[part]
	if not entry then
		if knownCount >= MAX_KNOWN then
			local oldest, since = nil, math.huge
			for other, values in known do
				if values.SeenAt < since then
					oldest, since = other, values.SeenAt
				end
			end
			if oldest then
				forget(oldest)
			end
		end
		local new: Known =
			{ ChangedAt = -math.huge, Passers = {}, Passed = 0, SeenAt = now, Connections = {} }
		local function onChange()
			new.ChangedAt = os.clock()
		end
		for _, property in { "CFrame", "CanCollide", "CollisionGroup", "Size" } do
			table.insert(new.Connections, part:GetPropertyChangedSignal(property):Connect(onChange))
		end
		table.insert(
			new.Connections,
			part.Destroying:Connect(function()
				forget(part)
			end)
		)
		known[part] = new
		knownCount += 1
		entry = new
	end
	entry.SeenAt = now
	return entry
end

local THROUGH_RAYS = RaycastParams.new()
THROUGH_RAYS.FilterType = Enum.RaycastFilterType.Include
THROUGH_RAYS.RespectCanCollide = true

--- Studs of a part along a way that enters it at a point, for somebody in a collision group.
local function getThickness(part: BasePart, entry: Vector3, direction: Vector3, group: string): number
	local rays = THROUGH_RAYS
	rays.CollisionGroup = group
	rays.FilterDescendantsInstances = { part }
	local through = direction * (part.Size.Magnitude + 1)
	local back = Workspace:Raycast(entry + through, -through, rays)
	return if back then (back.Position - entry).Magnitude else 0
end

local function isClear(rays: RaycastParams, from: Vector3, to: Vector3): boolean
	local hit = Workspace:Raycast(from, to - from, rays)
	-- Loose things can have been elsewhere.
	return not hit or not (hit.Instance :: BasePart).Anchored
end

--- Whether they could have gone around, over one of eight points on the way. All ways of the same length are an
--- ellipse, so that is how far to the side they can have been. It begins where the rays have got to, since whoever is slow
--- can already be in the wall at the start of the way, and rays from in there don't hit it.
local function hasWayAround(rays: RaycastParams, start: Vector3, way: Way): boolean
	local offset = way.To - start
	local aside = math.sqrt(math.max(0, way.Reach ^ 2 - offset.Magnitude ^ 2)) / 2
	if aside < 0.5 then
		return false
	end
	local flat = Vector3.new(offset.X, 0, offset.Z)
	local side = if flat.Magnitude > 0.01 then flat.Unit:Cross(Vector3.yAxis) else Vector3.xAxis
	local up = Vector3.yAxis * math.min(1, way.JumpHeight / aside)
	local middle = (start + way.To) / 2
	for _, direction in
		{
			side,
			-side,
			side / 2,
			-side / 2,
			up,
			up / 2,
			(side + up) * 0.7,
			(up - side) * 0.7,
		}
	do
		local point = middle + direction * aside
		if isClear(rays, start, point) and isClear(rays, point, way.To) then
			return true
		end
	end
	return false
end

--- The point of the way that the last ray found free that is next to a position, or nil when that is too far away.
local function getFree(track: Track, position: Vector3): Vector3?
	local along = (position - track.FreeFrom):Dot(track.FreeDirection)
	if not (along >= 0 and along <= track.FreeLength) then
		return nil
	end
	local point = track.FreeFrom + track.FreeDirection * along
	return if (position - point).Magnitude <= ASIDE then point else nil
end

--- Looks whether something solid is in the way that someone went. What it finds is only decided later, by
--- Settle. Teachers are those whose way says what is normal here: when enough of them went through a part, it
--- isn't solid for players. The way isn't kept.
function Walls.Check(track: Track, player: Player, way: Way, isTeacher: (player: Player) -> boolean)
	local start = if track.End == way.From then track.Reached else way.From
	local from = start
	local offset = way.To - from
	local length = offset.Magnitude
	track.End, track.Reached = way.To, way.To
	if length < SHORT then
		track.Reached = from
		return
	elseif length > MAX_WAY then
		return
	end
	if way.At - track.FreeAt <= AHEAD_SECONDS and getFree(track, from) then
		local free = getFree(track, way.To)
		if free then
			track.Reached = free
			return
		end
	end

	local direction = offset / length
	-- The first one also looks where they will be next if they go on like this.
	local reach = math.max(length, math.min(length * AHEAD, MAX_AHEAD))
	for layer = 1, MAX_LAYERS do
		local hit =
			Workspace:Raycast(from, if layer == 1 then direction * reach else way.To - from, track.Rays)
		if layer == 1 then
			local free = if hit then (hit.Position - from).Magnitude else reach
			if free > length then
				track.FreeFrom, track.FreeDirection = from, direction
				-- Not up to the surface, since a ray that starts on it may already be inside.
				track.FreeLength, track.FreeAt = math.max(length, free - SHORT), way.At
				return
			end
		end
		if not hit then
			return
		end
		local part = hit.Instance :: BasePart
		-- From just inside, a ray goes on to what is behind.
		from = hit.Position + direction * 0.01
		if not part.Anchored or part:IsA("Terrain") then
			continue
		end
		local thickness = getThickness(part, hit.Position, direction, track.Rays.CollisionGroup)
		if thickness < THIN then
			continue
		end
		local entry = recall(part, way.At)
		if
			entry.Passed >= PASSERS
			or way.At - entry.ChangedAt <= CHANGED
			or letsThrough(part, track.Character)
			or wasOpen(track, part, way.At)
		then
			continue
		end
		if hasWayAround(track.Rays, start, way) then
			return
		end
		if not entry.Passers[player.UserId] and isTeacher(player) then
			entry.Passers[player.UserId] = true
			entry.Passed += 1
		end
		table.insert(track.Waiting, {
			Part = part,
			Place = part.CFrame,
			Thickness = thickness,
			At = way.At,
			IsUnsure = way.IsUnsure,
		})
		return
	end
end

--- Forgets what isn't decided yet, for someone who turned out to have an excuse.
function Walls.Drop(track: Track)
	table.clear(track.Waiting)
end

--- What Settle found: how thick the wall was, when it began, whether that is unsure, and whether they only went through
--- something that they went through before. A door that opens on their own device looks like that, and a cheat goes
--- through other walls as well.
export type Pass = { Thickness: number, At: number, IsUnsure: boolean, IsAgain: boolean }

--- Decides about hits that are old enough. Returns something once there is something to blame someone for.
function Walls.Settle(track: Track, now: number): Pass?
	local waiting = track.Waiting[1]
	if not waiting or now - waiting.At < WAIT then
		return nil
	end
	table.remove(track.Waiting, 1)
	local part = waiting.Part
	local entry = known[part]
	-- A door that was closing, or something that moves all the time.
	if
		not part.Parent
		or part.CFrame ~= waiting.Place
		or not part.CanCollide
		or (entry and (entry.ChangedAt >= waiting.At - CHANGED or entry.Passed >= PASSERS))
	then
		return nil
	end

	local hits = track.Hits
	table.insert(hits, { At = waiting.At, IsUnsure = waiting.IsUnsure, Part = part })
	while now - hits[1].At > UNSURE_MEMORY do
		table.remove(hits, 1)
	end
	local sure = 0
	for _, hit in hits do
		if not hit.IsUnsure and now - hit.At <= HIT_MEMORY then
			sure += 1
		end
	end
	local isClearCase = (not waiting.IsUnsure and waiting.Thickness > THICK) or sure >= HITS
	if not isClearCase and #hits < HITS then
		return nil
	end
	local before = track.Before
	local isAgain = true
	for _, hit in hits do
		-- Three times through the same one is the same thing again, also when it is the first time that it counts.
		isAgain = isAgain and (before[hit.Part] or (#hits >= HITS and hit.Part == part))
		before[hit.Part] = true
	end
	-- Several that are sure, but far apart, are no more than those after a pause.
	local since = if isClearCase then waiting.At else hits[1].At
	table.clear(hits)
	return { Thickness = waiting.Thickness, At = since, IsUnsure = not isClearCase, IsAgain = isAgain }
end

return Walls
