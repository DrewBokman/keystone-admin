--!strict
--!native
--[[
	What this device knows of every bot, and where each is drawn between two news of it. Knows nothing about instances.

	News of one come up to ten times a second, seldom for those far away, sometimes late, in the wrong order or not at all. So
	each is drawn a little behind: from where it is seen to where it is said to be, for a bit longer than news usually take. A
	walking one goes on for a moment when nothing comes, and then stands. One that is left behind catches up without racing.
]]

local Client = script.Parent.Parent.Parent
local Turn = require(script.Parent.Turn)
local Wire = require(Client.Parent.Shared.HordeWire)

export type Entry = {
	Id: number,
	Look: number,
	--- How it is drawn, see Levels, and how it should be. Slot is its place in the list of those like it.
	Level: number,
	Want: number,
	Slot: number,
	--- What is drawn. Y is the height of its lowest point, Yaw how far it looks to the side, and Lean how far it leans back.
	X: number,
	Y: number,
	Z: number,
	Facing: number,
	Yaw: number,
	Pitch: number,
	Lean: number,
	--- Studs per second that it is seen to go. Below zero while it only slides back into place.
	Speed: number,
	Pose: number,
	--- When that pose began, and when this device first heard of it.
	PoseSince: number,
	FirstAt: number,
	--- Where that comes from and goes, since when and in how many seconds.
	FromX: number,
	FromY: number,
	FromZ: number,
	ToX: number,
	ToY: number,
	ToZ: number,
	ToFacing: number,
	ToYaw: number,
	ToPitch: number,
	FromLean: number,
	ToLean: number,
	--- Studs per second at which it was drawn lately, in each direction, and those at both ends of the way.
	GoesX: number,
	GoesY: number,
	GoesZ: number,
	StartX: number,
	StartY: number,
	StartZ: number,
	VelocityX: number,
	VelocityY: number,
	VelocityZ: number,
	Since: number,
	Takes: number,
	--- For how many seconds after that it goes on if it walks, until there should be news.
	GoesOn: number,
	--- Where it is by the last news, their tick, and when they came.
	HeardX: number,
	HeardY: number,
	HeardZ: number,
	Tick: number,
	HeardAt: number,
	--- When it was last worked out what is drawn, and whether nothing changes until there are news.
	EasedAt: number,
	IsStill: boolean,
	--- Whether it still walks to where it stands by now, and whether it only slides back a little.
	IsArriving: boolean,
	IsSliding: boolean,
	--- Whether a body of the server stands for it, which this device draws by itself.
	IsReal: boolean,
	--- Whether what draws it was made for another look, or without knowing its look.
	IsStale: boolean,
	--- Whether no figure looks like its avatar, so that a doll has to do for that.
	IsWhole: boolean,
	--- Whether the camera sees it, whether it didn't the time before, and how far away it counts as. See Levels.
	IsSeen: boolean,
	ComesIntoView: boolean,
	Ring: number,
	--- When it got its level.
	LevelSince: number,
	--- The size of its avatar, as far as that is known.
	Scale: number,
	--- What it does, how far it is in that from 0 to 1, its speed for that, evened out, and when that was worked out. See Act.
	Act: string,
	Phase: number,
	Pace: number,
	ActAt: number,
	--- Studs that the ground here is higher than the server says, what that follows, what the last ray said, when that was, and
	--- when this was worked out. See Ground.
	Ground: number,
	GroundPull: number,
	GroundGoal: number,
	GroundAt: number,
	GroundSeen: number,
	--- What draws it, and what is about to.
	Body: any,
	Coming: any,
}

export type Book = {
	Epoch: number,
	--- In no particular order, and where each is in it.
	List: { Entry },
	ById: { [number]: Entry },
	Places: { [Entry]: number },
	--- When ids that are gone for good can be taken as new ones.
	Forgotten: { [number]: number },
	--- Those that fell apart since somebody last emptied this list.
	Broken: { Entry },
	--- Whether there are bots that weren't there before, until somebody takes note of it.
	HasNew: boolean,
}

local Book = {
	--- Seconds after which one is forgotten that nobody hears of. Those that stand are sent every 2 to 9 seconds, and whatever is out
	--- of reach isn't any more. Within reach that only happens when packets get lost, or when the server hangs, and what is gone for
	--- good is said for sure. So there it takes longer, or somebody who stands in plain sight would vanish for a moment.
	SILENT = 21,
	SILENT_NEAR = 63,
}

local TICK = 1 / Wire.RATE
local PI2 = 2 * math.pi
local POSE = Wire.Pose
local WALKS, CLIMBS, THROWN, LIES, BROKEN = POSE.Walks, POSE.Climbs, POSE.Thrown, POSE.Lies, POSE.Broken

--- By pose, whether it goes on moving, so that how fast it went says where it will be.
local MOVES: { [number]: boolean } = {
	[POSE.Walks] = true,
	[POSE.Jumps] = true,
	[POSE.Falls] = true,
	[POSE.Climbs] = true,
	[POSE.Thrown] = true,
}

--- How much longer than until the next news it takes to its new place, and to the first one after it stood.
local LONGER, STARTS = 1.15, 1.5
--- For what share of that a walking one goes on without news, and for how many seconds at least: one packet that is lost
--- shouldn't be seen near by.
local GOES_ON, GOES_ON_LEAST = 0.5, 0.11
--- The least share of its speed at which one walks that has less of a way than until the next news. That is so when they begin to come
--- less often.
local SLOWEST = 0.65
--- One that is behind goes about half as fast again as it does, and never more. That is on average this much of its speed from
--- rest to rest, and that much more for each end at which it walks. How fast it does is taken as so many studs per second at
--- least, and it hurries for so many seconds at most, and one more time until the next news.
local HASTE, HASTE_AT_END, LEAST_PACE, LONGEST = 0.9, 0.2, 10, 1.5
--- Studs per second that are likely for one that began to walk while news of it got lost.
local LIKELY = 22
--- Studs at once from which it doesn't walk there but is there, and how many more for each second since the last news.
local LEAP, LEAP_PACE = 25, 30
--- The most ticks between two news that say how fast it goes.
local MOST_TICKS = 30
--- Studs that one can be ahead of its new place without turning around, and with which it slides back while it stands, and how
--- fast it does.
local AHEAD, SLIDE, SLIDES = 3, 1.5, 4
--- How fast it turns, as the share of what is left in a second, and the radians that nobody sees any more.
local TURNS, NOTHING = 9, 0.004
--- Seconds in which an id that is gone isn't believed to be back, because news can overtake each other.
local GONE = 3
--- Curves aren't steeper at their ends than this many times the straight way.
local STEEPEST = 1.5
--- The level from which on it goes in curves, which are only seen near by.
local CURVED = 4
--- Within how many studs of whoever looks one is well within reach. The last tiles may be sent or not.
local WELL_WITHIN = Wire.REACH - 1.5 * Wire.TILE
--- Less than this many seconds don't say how fast something goes.
local BLINK = 1e-3

function Book.new(epoch: number): Book
	return {
		Epoch = epoch,
		List = {},
		ById = {},
		Places = {},
		Forgotten = {},
		Broken = {},
		HasNew = false,
	}
end

--- The angle from one to another one, the short way around.
local function between(from: number, to: number): number
	return (to - from + math.pi) % PI2 - math.pi
end

--- Puts it where it is by the last news, at once.
function Book.Snap(entry: Entry, now: number)
	entry.X, entry.Y, entry.Z = entry.HeardX, entry.HeardY, entry.HeardZ
	entry.FromX, entry.FromY, entry.FromZ = entry.X, entry.Y, entry.Z
	entry.ToX, entry.ToY, entry.ToZ = entry.X, entry.Y, entry.Z
	entry.Facing, entry.Yaw, entry.Pitch = entry.ToFacing, entry.ToYaw, entry.ToPitch
	entry.Lean, entry.FromLean = entry.ToLean, entry.ToLean
	entry.GoesX, entry.GoesY, entry.GoesZ = entry.VelocityX, entry.VelocityY, entry.VelocityZ
	entry.StartX, entry.StartY, entry.StartZ = entry.VelocityX, entry.VelocityY, entry.VelocityZ
	entry.Speed, entry.Since, entry.Takes, entry.GoesOn, entry.EasedAt = 0, now, 0, GOES_ON_LEAST, now
	entry.IsStill, entry.IsArriving, entry.IsSliding = false, false, false
end

--- Puts it somewhere else than the last news say, from where it goes there. For one that was seen in that place just now.
function Book.PutAt(entry: Entry, now: number, x: number, y: number, z: number)
	Book.Snap(entry, now)
	local wayX, wayY, wayZ = entry.ToX - x, entry.ToY - y, entry.ToZ - z
	if wayX * wayX + wayY * wayY + wayZ * wayZ < LEAP * LEAP then
		entry.X, entry.Y, entry.Z = x, y, z
		entry.FromX, entry.FromY, entry.FromZ = x, y, z
		entry.Takes = TICK * LONGER
	end
end

--- Goes on from where it is drawn, for a change of its level, since not all of them take the same way between two news.
function Book.Rejoin(entry: Entry, now: number)
	local left = entry.Takes - (now - entry.Since)
	if left > 0 then
		entry.FromX, entry.FromY, entry.FromZ, entry.FromLean = entry.X, entry.Y, entry.Z, entry.Lean
		entry.StartX, entry.StartY, entry.StartZ = entry.GoesX, entry.GoesY, entry.GoesZ
		entry.Since, entry.Takes = now, left
	end
end

--- Works out what is drawn at a moment.
function Book.Ease(entry: Entry, now: number)
	local delta = now - entry.EasedAt
	entry.EasedAt = now
	if entry.IsStill or delta <= 0 then
		return
	end
	local passed, takes = now - entry.Since, entry.Takes
	local wasX, wasY, wasZ = entry.X, entry.Y, entry.Z
	local isThere = passed >= takes
	if not isThere then
		local share = passed / takes
		if entry.Level >= CURVED or entry.Pose == THROWN then
			-- A curve that begins and ends at the speeds that it has there.
			local toX, toY, toZ = entry.ToX - entry.FromX, entry.ToY - entry.FromY, entry.ToZ - entry.FromZ
			local most = STEEPEST * math.sqrt(toX * toX + toY * toY + toZ * toZ)
			local startX, startY, startZ = entry.StartX * takes, entry.StartY * takes, entry.StartZ * takes
			local endX, endY, endZ = entry.VelocityX * takes, entry.VelocityY * takes, entry.VelocityZ * takes
			local first = math.sqrt(startX * startX + startY * startY + startZ * startZ)
			local last = math.sqrt(endX * endX + endY * endY + endZ * endZ)
			local squared = share * share
			local cubed = squared * share
			local leaves = (cubed - 2 * squared + share) * if first > most then most / first else 1
			local comes = (cubed - squared) * if last > most then most / last else 1
			local goes = 3 * squared - 2 * cubed
			entry.X = entry.FromX + toX * goes + startX * leaves + endX * comes
			entry.Y = entry.FromY + toY * goes + startY * leaves + endY * comes
			entry.Z = entry.FromZ + toZ * goes + startZ * leaves + endZ * comes
		else
			entry.X = entry.FromX + (entry.ToX - entry.FromX) * share
			entry.Y = entry.FromY + (entry.ToY - entry.FromY) * share
			entry.Z = entry.FromZ + (entry.ToZ - entry.FromZ) * share
		end
		entry.Lean = entry.FromLean + (entry.ToLean - entry.FromLean) * share
	else
		local on = 0
		local speedX, speedY, speedZ = entry.VelocityX, entry.VelocityY, entry.VelocityZ
		entry.IsArriving, entry.IsSliding = false, false
		if entry.Pose == WALKS and (speedX ~= 0 or speedZ ~= 0) then
			on = math.min(passed - takes, entry.GoesOn)
			isThere = on == entry.GoesOn
		end
		entry.Speed = if isThere then 0 else math.sqrt(speedX * speedX + speedZ * speedZ)
		entry.X, entry.Y, entry.Z = entry.ToX + speedX * on, entry.ToY + speedY * on, entry.ToZ + speedZ * on
		entry.Lean = entry.ToLean
	end
	if delta > BLINK then
		entry.GoesX, entry.GoesY, entry.GoesZ =
			(entry.X - wasX) / delta, (entry.Y - wasY) / delta, (entry.Z - wasZ) / delta
	end

	local around = between(entry.Facing, entry.ToFacing)
	entry.Facing += around * (1 - math.exp(-TURNS * delta))
	entry.Yaw = Turn.Step(entry.Yaw, entry.ToYaw, delta)
	entry.Pitch = Turn.Step(entry.Pitch, entry.ToPitch, delta)
	entry.IsStill = isThere
		and math.abs(around) < NOTHING
		and math.abs(entry.ToYaw - entry.Yaw) < NOTHING
		and math.abs(entry.ToPitch - entry.Pitch) < NOTHING
end

local function add(book: Book, bot: Wire.Shown, tick: number, now: number)
	local isLeaning = bot.Pose == THROWN or bot.Pose == LIES
	local entry: Entry = {
		Id = bot.Id,
		Look = bot.Look,
		Level = 0,
		Want = 0,
		Slot = 0,
		X = bot.X,
		Y = bot.Y,
		Z = bot.Z,
		Facing = bot.Facing,
		Yaw = 0,
		Pitch = 0,
		Lean = 0,
		Speed = 0,
		Pose = bot.Pose,
		PoseSince = now,
		FirstAt = now,
		FromX = bot.X,
		FromY = bot.Y,
		FromZ = bot.Z,
		ToX = bot.X,
		ToY = bot.Y,
		ToZ = bot.Z,
		ToFacing = bot.Facing,
		ToYaw = if isLeaning then 0 else bot.Yaw,
		ToPitch = if isLeaning then 0 else bot.Pitch,
		FromLean = 0,
		ToLean = if isLeaning then bot.Yaw else 0,
		GoesX = 0,
		GoesY = 0,
		GoesZ = 0,
		StartX = 0,
		StartY = 0,
		StartZ = 0,
		VelocityX = 0,
		VelocityY = 0,
		VelocityZ = 0,
		Since = now,
		Takes = 0,
		GoesOn = 0,
		HeardX = bot.X,
		HeardY = bot.Y,
		HeardZ = bot.Z,
		Tick = tick,
		HeardAt = now,
		EasedAt = now,
		IsStill = false,
		IsArriving = false,
		IsSliding = false,
		IsReal = false,
		IsStale = false,
		IsWhole = false,
		IsSeen = true,
		ComesIntoView = false,
		Ring = 0,
		LevelSince = 0,
		Scale = 1,
		Act = "",
		Phase = 0,
		Pace = 0,
		ActAt = 0,
		Ground = 0,
		GroundPull = 0,
		GroundGoal = 0,
		GroundAt = 0,
		GroundSeen = 0,
		Body = nil,
		Coming = nil,
	}
	Book.Snap(entry, now)
	table.insert(book.List, entry)
	book.ById[bot.Id] = entry
	book.Places[entry] = #book.List
	book.HasNew = true
end

--- Takes in where one is by now.
local function hear(book: Book, bot: Wire.Shown, every: number, tick: number, now: number)
	local forgottenUntil = book.Forgotten[bot.Id]
	if forgottenUntil then
		if now < forgottenUntil then
			return
		end
		book.Forgotten[bot.Id] = nil
	end
	local entry = book.ById[bot.Id]
	if not entry then
		add(book, bot, tick, now)
		return
	elseif not Wire.IsNewer(tick, entry.Tick) then
		return
	elseif
		entry.IsStill
		and bot.X == entry.HeardX
		and bot.Y == entry.HeardY
		and bot.Z == entry.HeardZ
		and bot.Pose == entry.Pose
		and bot.Facing == entry.ToFacing
		and bot.Look == entry.Look
		and if bot.Pose == LIES
			then math.abs(between(entry.ToLean, bot.Yaw)) < NOTHING
			else bot.Yaw == entry.ToYaw and bot.Pitch == entry.ToPitch
	then
		-- Those that do nothing are sent now and then, in case somebody missed them.
		entry.Tick, entry.HeardAt = tick, now
		return
	end
	Book.Ease(entry, now)

	-- How fast it goes. One that stood wasn't heard of for a while, which says nothing about that.
	every = math.max(every, 1)
	local ticks = (tick - entry.Tick) % 65536
	local oldX, oldY, oldZ = entry.VelocityX, entry.VelocityY, entry.VelocityZ
	local hasStood = oldX == 0 and oldY == 0 and oldZ == 0
	local pose, oldPose = bot.Pose, entry.Pose
	local speedX, speedY, speedZ = 0, 0, 0
	local movedX, movedY, movedZ = bot.X - entry.HeardX, bot.Y - entry.HeardY, bot.Z - entry.HeardZ
	local moved = math.sqrt(movedX * movedX + movedY * movedY + movedZ * movedZ)
	local seconds = math.min(ticks, if hasStood then every else MOST_TICKS) * TICK
	if hasStood and moved > LIKELY * seconds then
		seconds = math.max(seconds, math.min(ticks, MOST_TICKS) * TICK)
	end
	local leap = LEAP + LEAP_PACE * seconds
	local isLeap = moved > leap
	local isMoving = MOVES[pose] == true
	if isMoving and not isLeap then
		speedX, speedY, speedZ = movedX / seconds, movedY / seconds, movedZ / seconds
	end
	entry.VelocityX, entry.VelocityY, entry.VelocityZ = speedX, speedY, speedZ
	entry.HeardX, entry.HeardY, entry.HeardZ = bot.X, bot.Y, bot.Z
	entry.Tick, entry.HeardAt, entry.IsStill = tick, now, false

	-- What it does, and where it looks.
	local isLeaning = pose == THROWN or pose == LIES
	entry.ToFacing = bot.Facing
	entry.ToYaw, entry.ToPitch = if isLeaning then 0 else bot.Yaw, if isLeaning then 0 else bot.Pitch
	entry.FromLean = entry.Lean
	entry.ToLean = entry.Lean + between(entry.Lean, if isLeaning then bot.Yaw else 0)
	if pose ~= oldPose then
		entry.Pose, entry.PoseSince = pose, now
		if pose == BROKEN then
			table.insert(book.Broken, entry)
		end
	end
	if bot.Look ~= entry.Look then
		entry.Look, entry.IsStale, entry.IsWhole = bot.Look, true, false
	end

	-- The way there, from where it is seen.
	local wayX, wayY, wayZ = bot.X - entry.X, bot.Y - entry.Y, bot.Z - entry.Z
	local way = math.sqrt(wayX * wayX + wayY * wayY + wayZ * wayZ)
	if isLeap or way > leap then
		Book.Snap(entry, now)
		return
	end
	entry.FromX, entry.FromY, entry.FromZ = entry.X, entry.Y, entry.Z
	entry.ToX, entry.ToY, entry.ToZ = bot.X, bot.Y, bot.Z
	entry.StartX, entry.StartY, entry.StartZ = entry.GoesX, entry.GoesY, entry.GoesZ
	local pace = math.sqrt(
		math.max(
			speedX * speedX + speedY * speedY + speedZ * speedZ,
			oldX * oldX + oldY * oldY + oldZ * oldZ,
			LEAST_PACE * LEAST_PACE
		)
	)
	local takes = every * TICK * LONGER * if hasStood and isMoving then STARTS else 1
	local goes = math.sqrt(entry.GoesX * entry.GoesX + entry.GoesY * entry.GoesY + entry.GoesZ * entry.GoesZ)
	local comes = math.sqrt(speedX * speedX + speedY * speedY + speedZ * speedZ)
	local haste = HASTE + HASTE_AT_END * (math.min(goes / pace, 1) + math.min(comes / pace, 1))
	takes = math.max(takes, math.min(way / (pace * haste), LONGEST + every * TICK))
	local due, isSliding = takes, false
	if pose == WALKS and way < AHEAD and wayX * speedX + wayZ * speedZ < 0 then
		-- It went on too far. It gets slower until it is right again, since nobody walks backwards for that.
		local on = every * TICK * 0.5
		entry.ToX, entry.ToY, entry.ToZ = entry.X + speedX * on, bot.Y, entry.Z + speedZ * on
	elseif not isMoving and way < SLIDE and wayX * oldX + wayZ * oldZ < 0 then
		takes, isSliding = math.max(takes, way / SLIDES), true
	elseif pose == WALKS and oldPose == WALKS and comes > 0 then
		takes = math.min(takes, math.max(way / (comes * SLOWEST), TICK))
	end
	entry.GoesOn = math.max(due * GOES_ON, GOES_ON_LEAST, due - takes)
	entry.Since, entry.Takes, entry.IsSliding = now, takes, isSliding
	entry.IsArriving = not isMoving and not isLeaning and (oldPose == WALKS or entry.IsArriving)
	local goX, goY, goZ = entry.ToX - entry.X, entry.ToY - entry.Y, entry.ToZ - entry.Z
	local speed = math.sqrt(goX * goX + goZ * goZ + if pose == CLIMBS then goY * goY else 0) / takes
	entry.Speed = if isSliding then 0 else speed
end

--- Takes in a packet. Those of another epoch are of no use.
function Book.Read(book: Book, packet: buffer, now: number)
	local epoch, tick = Wire.Head(packet)
	if epoch ~= book.Epoch then
		return
	end
	Wire.Read(packet, function(bot, every)
		hear(book, bot, every, tick, now)
	end)
end

local function remove(book: Book, entry: Entry)
	local place, last = book.Places[entry], book.List[#book.List]
	book.List[place] = last
	book.Places[last] = place
	book.List[#book.List] = nil
	book.Places[entry] = nil
	book.ById[entry.Id] = nil
end

--- Forgets those that are gone for good, and returns what was known of them.
function Book.Forget(book: Book, ids: { number }, now: number): { Entry }
	local gone: { Entry } = {}
	for _, id in ids do
		book.Forgotten[id] = now + GONE
		local entry = book.ById[id]
		if entry then
			remove(book, entry)
			table.insert(gone, entry)
		end
	end
	return gone
end

--- Takes back some seconds in which this device couldn't hear anything.
function Book.Forgive(book: Book, seconds: number)
	for _, entry in book.List do
		entry.HeardAt += seconds
	end
end

--- Forgets those that nobody heard of for long, and returns what was known of them. Center is the place around which the server sends
--- them, as far as that is known.
function Book.Tidy(book: Book, now: number, center: Vector3?): { Entry }
	local gone: { Entry } = {}
	for index = #book.List, 1, -1 do
		local entry = book.List[index]
		local silent = now - entry.HeardAt
		if silent <= Book.SILENT then
			continue
		end
		local x = if center then entry.HeardX - center.X else 0
		local z = if center then entry.HeardZ - center.Z else 0
		if x * x + z * z > WELL_WITHIN * WELL_WITHIN or silent > Book.SILENT_NEAR then
			remove(book, entry)
			table.insert(gone, entry)
		end
	end
	for id, back in book.Forgotten do
		if now >= back then
			book.Forgotten[id] = nil
		end
	end
	return gone
end

return Book
