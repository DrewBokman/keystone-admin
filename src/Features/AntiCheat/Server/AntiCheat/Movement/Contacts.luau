--!strict
--[[
	Finds out whether something else pushed a player, and whether another player did it on purpose.

	To fling others, a cheat makes its own character spin so fast that whoever touches it is thrown away. The one
	who is thrown moves like a cheater and must not be blamed. The one who spun may be.
]]

local Workspace = game:GetService("Workspace")

--- Studs within which something could have touched them, and seconds that it may be ago. Longer than a throw
--- takes, because somebody who stood still before has credit, which hides the beginning.
local REACH = 15
local MEMORY = 1.5
--- Seconds between being close and spinning or being fast that still belong together.
local TOGETHER = 0.5
--- Turns, in radians per second, that throw others, and those that nobody has by accident. The spin command goes
--- up to 63, so this has to be more.
local SPIN = 30
local FLING_SPIN = 70
--- Seconds that a flinger has to have spun before the contact. Two who bump into each other don't.
local FLING_SECONDS = 0.5
--- Studs per second of a body or part that can throw someone.
local FAST = 60
--- Seconds after being pushed for which someone can't be the one who flings.
local PUSHED = 2
--- Studs between two bodies that may have touched, and studs that the thrown one has to have moved away since.
local TOUCH = 6
local AWAY = 4
--- How many different people somebody has to have thrown, within so many seconds, to be the one who does it. Whoever
--- was hit by something spins as well, and then others only have to run past.
local VICTIMS = 2
local VICTIM_MEMORY = 120
--- The same for one person whom they keep throwing, and the seconds between two times. Longer than a contact is
--- remembered, so that none counts twice.
local THROWS = 3
local THROW_SECONDS = 2
--- Seconds before a contact in which somebody has to have moved like anyone does, and studs that they may seem to have
--- gone too far then, because positions don't arrive evenly.
local CALM_SECONDS = 0.6
local CALM_STUDS = 3
--- What throws somebody makes them this many times as fast as they can be at once, or sends them up faster than FAST. The
--- studs are for how unevenly that arrives. Together with those above, nobody who keeps up any speed looks like it.
local THROW_FACTOR = 2
local THROW_STUDS = 4
--- Parts around somebody that are looked at. Nearly all of them belong to the map in a place full of detail, and the engine
--- can't leave those out.
local MAX_PARTS = 1000

--- How a body moved lately.
export type Body = {
	Character: Model,
	--- Since when it spins as fast as a flinger, or nil.
	SpinsSince: number?,
	--- When it last spun fast enough to throw others, was fast, and was pushed itself.
	SpunAt: number,
	RacedAt: number,
	PushedAt: number,
	Spin: number,
	--- Who was thrown right beside it while it spun.
	Victims: { [Player]: Victim },
	--- Where it was, for as long as a contact is remembered. The newest last.
	Trail: { Point },
	--- The fastest that it may go, in studs per second.
	Limit: number,
}

--- When somebody was last thrown, and each of the times at which it was certain that they were.
type Victim = { At: number, Throws: { number } }

--- Where a body was, and whether it moved like anyone does until then.
type Point = { At: number, Position: Vector3, IsCalm: boolean }

--- IsThrown is for somebody who certainly was thrown by another player: who moved like anyone does until they met one who
--- spun or was fast, and flew off from there. By is who did it on purpose, which is only said of those who spin.
export type Push = { Kind: string, By: Player?, Spin: number, IsThrown: boolean }

local Contacts = {}

function Contacts.new(character: Model, position: Vector3): Body
	return {
		Character = character,
		SpunAt = -math.huge,
		RacedAt = -math.huge,
		PushedAt = -math.huge,
		Spin = 0,
		Victims = {},
		Trail = { { At = -math.huge, Position = position, IsCalm = false } },
		Limit = 0,
	}
end

local function getWay(from: Vector3, to: Vector3): number
	return Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
end

--- Whether a body went no further than it may in the last moments of its trail, and not up like something that was
--- thrown. Its velocity alone doesn't say so, since its device can claim any. Not when it isn't known for long enough.
local function isCalm(trail: { Point }, limit: number): boolean
	local newest = trail[#trail]
	local way = 0
	for index = #trail - 1, 1, -1 do
		local point = trail[index]
		way += getWay(point.Position, trail[index + 1].Position)
		local seconds = newest.At - point.At
		if seconds >= CALM_SECONDS then
			-- The first one of all has no time.
			return seconds < math.huge
				and way <= limit * seconds + CALM_STUDS
				and newest.Position.Y - point.Position.Y <= FAST * seconds
		end
	end
	return false
end

--- Takes note of how a body moves now, with where its root is and the fastest that it may go. Once per sample.
function Contacts.Read(body: Body, root: BasePart, position: Vector3, now: number, limit: number)
	local spin = root.AssemblyAngularVelocity.Magnitude
	body.Spin, body.Limit = spin, limit
	local trail = body.Trail
	local point: Point = { At = now, Position = position, IsCalm = false }
	table.insert(trail, point)
	-- One from before that time stays, since somebody who is thrown is far away at the next sample.
	while trail[2] and now - trail[2].At > MEMORY do
		table.remove(trail, 1)
	end
	-- Written so that a velocity that isn't a number counts as fast.
	if not (spin < SPIN) then
		body.SpunAt = now
	end
	if not (spin < FLING_SPIN) then
		body.SpinsSince = body.SpinsSince or now
	else
		body.SpinsSince = nil
	end
	if not (root.AssemblyLinearVelocity.Magnitude < FAST) then
		body.RacedAt = now
	end
	point.IsCalm = body.SpunAt ~= now and body.RacedAt ~= now and isCalm(trail, limit)
end

--- When the first body was last close to where the second one was, or nil when it wasn't lately.
local function getMeeting(a: Body, b: Body): number?
	for index = #a.Trail, 1, -1 do
		for _, other in b.Trail do
			if (a.Trail[index].Position - other.Position).Magnitude <= REACH then
				return a.Trail[index].At
			end
		end
	end
	return nil
end

--- Whether the first body was right beside the second one, and has moved away from there since.
local function wasThrown(a: Body, b: Body): boolean
	local now = a.Trail[#a.Trail].Position
	for index = #a.Trail, 1, -1 do
		for _, other in b.Trail do
			local before = (a.Trail[index].Position - other.Position).Magnitude
			if before <= TOUCH and (now - other.Position).Magnitude >= before + AWAY then
				return true
			end
		end
	end
	return false
end

--- Whether the first body moved like anyone does until it was right beside the second one, and flew off from there at
--- once. Two who move on side by side, one of them spinning, don't look like that: whoever is too fast afterwards was so
--- before.
local function wasHurled(a: Body, b: Body): boolean
	local trail = a.Trail
	for index = 1, #trail - 1 do
		local from = trail[index]
		if not from.IsCalm then
			continue
		end
		local isBeside = false
		for _, other in b.Trail do
			if (from.Position - other.Position).Magnitude <= TOUCH then
				isBeside = true
				break
			end
		end
		if not isBeside then
			continue
		end
		for later = index + 1, #trail do
			local to = trail[later]
			local seconds = to.At - from.At
			if
				getWay(from.Position, to.Position) >= THROW_FACTOR * a.Limit * seconds + THROW_STUDS
				or to.Position.Y - from.Position.Y >= FAST * seconds + THROW_STUDS
			then
				return true
			end
		end
	end
	return false
end

--- Whether somebody has thrown several people lately, this one included, or this one several times. Those only count when
--- it is certain that they were thrown.
local function hasVictims(body: Body, victim: Player, isThrown: boolean, now: number): boolean
	local entry = body.Victims[victim]
	if not entry then
		entry = { At = now, Throws = {} }
		body.Victims[victim] = entry
	end
	entry.At = now
	local throws = entry.Throws
	while throws[1] and now - throws[1] > VICTIM_MEMORY do
		table.remove(throws, 1)
	end
	if isThrown and now - (throws[#throws] or -math.huge) >= THROW_SECONDS then
		table.insert(throws, now)
	end
	local victims = 0
	for player, other in body.Victims do
		if now - other.At > VICTIM_MEMORY then
			body.Victims[player] = nil
		else
			victims += 1
		end
	end
	return victims >= VICTIMS or #throws >= THROWS
end

--- What pushed a player just now, if anything did: "spin" for another body that spun and "fast" for a body or part
--- that was fast. Not cheap, so only ask when somebody is about to be blamed.
function Contacts.Find(bodies: { [Player]: Body }, player: Player, now: number): Push?
	local own = bodies[player]
	if not own then
		return nil
	end
	local spin: Push? = nil
	local fast, isHurled = false, false
	for other, body in bodies do
		if other == player or now - math.max(body.SpunAt, body.RacedAt) > MEMORY then
			continue
		end
		local metAt = getMeeting(own, body)
		if not metAt then
			continue
		end
		if metAt - body.SpunAt <= TOGETHER then
			own.PushedAt = now
			local since = body.SpinsSince
			-- However short the spin was, it threw them. Only a long one says that it was on purpose.
			local isThrown = wasHurled(own, body)
			local isFlinger = since ~= nil
				and metAt - since >= FLING_SECONDS
				and now - body.PushedAt > PUSHED
				and wasThrown(own, body)
				and hasVictims(body, player, isThrown, now)
			-- Others can tumble beside them because of the same one, so whoever did it comes first.
			if not spin or isFlinger or (isThrown and not spin.IsThrown) then
				spin = {
					Kind = "spin",
					By = if isFlinger then other else nil,
					Spin = body.Spin,
					IsThrown = isThrown,
				}
			end
			if isFlinger then
				break
			end
			continue
		end
		if metAt - body.RacedAt <= TOGETHER then
			fast = true
			-- Some cheats give their body a huge speed for a moment instead of spinning.
			isHurled = isHurled or wasHurled(own, body)
		end
	end
	if spin then
		return spin
	end
	if not fast then
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { own.Character }
		params.MaxParts = MAX_PARTS
		for _, part in Workspace:GetPartBoundsInRadius(own.Trail[1].Position, REACH, params) do
			if
				part.Anchored
				or (
					part.AssemblyLinearVelocity.Magnitude < FAST
					and part.AssemblyAngularVelocity.Magnitude < SPIN
				)
			then
				continue
			end
			-- Their own could be thrown at themselves as an excuse.
			local ok, owner = pcall(part.GetNetworkOwner, part)
			if ok and owner ~= player then
				fast = true
				break
			end
		end
	end
	if not fast then
		return nil
	end
	own.PushedAt = now
	return { Kind = "fast", Spin = 0, IsThrown = isHurled }
end

return Contacts
