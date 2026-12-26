--!strict
--!native
--[[
	Decides from where a player was, one sample after the other, whether an honest device could have done that.

	No instances and no clock in here: samples go in, findings come out, so tests can drive it with recorded
	movement. What it needs to know about the world beyond a sample it asks through Look, and only right before
	it would blame someone, because looking costs time.

	The idea for speed is a bucket. It fills with the distance that an honest player can cover, and holds as much
	as can arrive at once when the connection was bad. What was moved beyond it is excess. For height it is the
	last thing that the player stood on, how high a jump gets from there, and how fast everything falls.

	All numbers were tried out with made-up movement and made-up connections, see Tests/Fixtures/anticheat. When
	changing one, run Tests/AntiCheatMovement.spec.luau, whose limits come from there.
]]

local Launch = require("./Launch")

--- Seconds of ping that anyone gets credit for. It can be made longer on purpose.
local MAX_PING = 0.4
--- Seconds that nothing arrives before it is a pause, and before that casts doubt on what came after it.
local PAUSE = 0.15
local LONG_PAUSE = 0.3
--- Seconds for which a pause is remembered.
local PAUSE_MEMORY = 3

--- Studs of excess that open a case, and how many are forgiven per second.
local CASE = 8
local FORGIVEN = 0.5
--- Credit for a pause, in seconds of movement. It is lost this many times as fast as it was earned.
local MAX_CREDIT = 3.5
local CREDIT_LOSS = 3
--- A case looks at this much time before it was opened, and waits this long for what comes after. What comes
--- after LATE has to have faded to less than the share FADED of what came before, as every throw does.
local BEFORE = 0.9
local SETTLE = 2
local LATE = 1.3
local FADED = 0.5
--- A single sample with more than this share of a case and more than so many studs is a jump, not a throw.
local JUMP_SHARE = 0.7
local JUMP_STUDS = 20
--- Seconds over which a speed is measured.
local SPEED_SPAN = 2.2
--- Studs at once that are a teleport, and how many times what would have been possible.
local TELEPORT_STUDS = 25
local TELEPORT_FACTOR = 3

--- Studs per second that anyone may move, also with a WalkSpeed of 0, because others push them.
local PUSHED_SPEED = 10

--- What is added to the height of a jump: its share, and studs for steps and slopes.
local JUMP_SLACK = 1.15
local RISE_STUDS = 3.5
local STEP_STUDS = 1.5
--- Slopes and stairs go up this many times as fast as players run.
local CLIMB = 1.2
--- Points of a way through the air after which it is judged, and after which it has to be settled.
local FEW_POINTS = 7
local ENOUGH_POINTS = 14
--- Gravity that a throw can seem to have, as a share of the real one: with few and with enough points.
local FEW_FROM, FEW_TO = 0.55, 1.6
local ENOUGH_FROM, ENOUGH_TO = 0.4, 1.8
--- Within so many seconds: throws into the air and to the side that need no explanation, and jumps that a script on
--- the server may have made where it isn't heard of those. A shape alone doesn't show who made it, so more of them
--- count, but only a little, and nothing is undone because of them: launch pads and sword fights look like that.
--- Beyond MANY nothing that a place does to its players explains it.
local THROW_MEMORY = 120
local FREE_THROWS = 4
local FREE_FADES = 12
local FREE_JUMPS = 8
local MANY = 30
local SOFT = 0.25
--- Seconds of staying up that are too much.
local HOVER = 1
--- Studs that somebody can be further up than the speed at which they may climb takes them: a jump, and steps.
local LEAPS = 14
--- Seconds in which nothing arrives from somebody who hangs in the air, before that is too much as well. Whoever is
--- without a connection for that long doesn't mind being put on the ground.
local FROZEN = 10
--- Jumps from wall to wall without anything to stand on.
local WALL_HOPS = 6
--- Longest time in seconds in which somebody can land and jump again without being seen on the ground.
local UNSEEN = 0.25
--- Seconds that a position can be older than the one before it was when it arrived.
local UNEVEN = 0.05
--- Studs over the ground that still are on it.
local GROUND = 1.5

--- Studs around a destination that count as arrived.
local ARRIVED = 12
--- Seconds by which the time to follow is longer at most while nothing arrives from the device.
local FOLLOW_LATER = 2
--- Seconds that the speed of a floor stays with those who step off, and that of a vehicle.
local FLOOR_MEMORY = 2
local SEAT_MEMORY = 5
--- Studs that getting up from a seat may move someone, and those that sitting down may.
local SEAT_STUDS = 15
local SIT_STUDS = 100
--- Seconds after a spawn without a verdict.
local SPAWN = 5
--- Seconds for which nothing counts after something else pushed a player.
local STRUCK = 5
--- Pushes within THROW_MEMORY that are an excuse: by something that was only fast, and by somebody who spun. What comes
--- after more of them counts, but only a little when it is certain that somebody threw them.
local FREE_PUSHES = { fast = 4, spin = 6 }
--- Seconds after riding something loose that their own device moves in which that may be the reason.
local LOOSE = 3
--- Seconds between findings that only count.
local QUIET = 5
--- Positions beyond this can't be meant.
local MAX_POSITION = 1e6

--- What a player may do beyond the usual. Speed is infinite when Any was given without one.
--- Hover is the seconds in the air that something such as a jetpack gives them, and Climb the studs per second at which they
--- may go up. Without a Climb nothing says how fast that is.
export type Limits = {
	Speed: number,
	Rise: number,
	FreeAir: boolean,
	Walls: boolean,
	Any: boolean,
	Hover: number?,
	Climb: number?,
}

export type Sample = {
	--- By os.clock.
	At: number,
	--- Of the root part.
	X: number,
	Y: number,
	Z: number,
	--- Where Y would be standing on what is below. Nil when that is far away.
	Floor: number?,
	--- How far what they stood on has carried them since the last sample, and its speed over ground.
	CarriedX: number,
	CarriedY: number,
	CarriedZ: number,
	FloorSpeed: number,
	--- As the server has set them, the last two for a jump's first studs per second and height.
	WalkSpeed: number,
	JumpSpeed: number,
	JumpHeight: number,
	Gravity: number,
	--- What WalkSpeed is multiplied with here.
	Factor: number,
	--- What the experience says is its top speed, or 0.
	NormalSpeed: number,
	Ping: number,
	Limits: Limits,
	--- How fast a seat may go when they sit in one. Nothing else is looked at then.
	SeatSpeed: number?,
	--- Whether to take the new position as it is, because the server or the device had a pause of its own.
	Skip: boolean,
	--- Whether being thrown is usual here.
	HasPads: boolean,
	--- Whether the server is known to hear of teleports by its scripts. Otherwise a long jump may have been one.
	KnowsTeleports: boolean,
	--- Whether what they stand on is loose and moved by their own device, so that nobody else can say what did it.
	IsLoose: boolean,
}

export type Look = {
	--- What holds a player up apart from a floor: "held" for ladders and water, "wall" for something to jump
	--- off from.
	GetHold: () -> string?,
	--- What pushed a player just now: "spin" for somebody who spun, "fast" for something that only was fast. And whether
	--- it is certain that this threw them, since they moved like anyone does until then.
	GetPush: () -> (string?, boolean?),
}

export type Found = {
	Check: string,
	Strength: number,
	Numbers: { number },
	At: number,
	Band: number?,
	--- Whether it is a clear case: flying, walls, more than twice the speed.
	Gross: boolean,
	--- Whether it may as well be how the place works, so that nothing is undone because of it.
	IsSoft: boolean?,
}

type Moment = { At: number, Excess: number, Distance: number, Span: number }
type Case = { At: number, Moments: { Moment }, IsUnsure: boolean, Limit: number, Walk: number }
type Setting = {
	Since: number,
	Until: number,
	Walk: number,
	JumpSpeed: number,
	Height: number,
	Gravity: number,
}
type Arrival = {
	FromX: number,
	FromZ: number,
	FromY: number,
	ToX: number,
	ToY: number,
	ToZ: number,
	Since: number,
	Until: number,
	--- Seconds that Until was put off by, since nothing arrived.
	Later: number,
	MustArrive: boolean,
}

export type State = {
	At: number,
	X: number,
	Y: number,
	Z: number,
	Floor: number?,
	--- What the server has set lately, the newest last.
	Settings: { Setting },

	Tokens: number,
	Credit: number,
	Excess: number,
	--- Seconds since the position was last new.
	Still: number,
	LongestPause: number,
	LongestAt: number,
	PausedAt: number,
	Moments: { Moment },
	Case: Case?,

	--- What they come from: the floor they last stood on, or where they were last held up.
	Support: number,
	--- Height of the last floor, to tell staff how far up someone is.
	Ground: number,
	Peak: number,
	PeakAt: number,
	Hover: number,
	--- Studs that they went up beyond what the speed at which they may climb explains. Below 0 after a pause.
	Climbed: number,
	IsFalling: boolean,
	--- Seconds between the last two positions that differ.
	Span: number,
	--- Whether they are in the air because something threw them.
	IsThrown: boolean,
	IsHeld: boolean,
	WallHops: number,
	Points: Launch.Points?,
	--- When they were thrown into the air and to the side, and jumped further than anyone can.
	Throws: { number },
	Fades: { number },
	Jumps: { number },
	--- Seconds that nothing arrived while they were in the air.
	Frozen: number,
	LooseUntil: number,

	MovingSpeed: number,
	MovingUntil: number,
	SeatSpeed: number,
	WasSeated: boolean,
	SeatTokens: number,
	Arrival: Arrival?,
	--- Until when nothing counts because they have just spawned, and where that was.
	SpawnUntil: number,
	SpawnX: number,
	SpawnZ: number,
	StruckUntil: number,
	--- Until when what is found only counts a little, because somebody has thrown them once more than is an excuse.
	ThrownUntil: number,
	Pushes: { [string]: { number } },
	QuietUntil: { [string]: number },

	--- The fastest honest speed at the last sample, and the seconds that can arrive at once.
	Limit: number,
	Burst: number,
	--- Whether the last sample was a jump that nobody can walk, and whether it is taken for one by a script.
	HasJumped: boolean,
	IsExcused: boolean,
	--- How often something was dismissed, for staff.
	Dismissed: { Thrown: number, Struck: number },
}

local Model = {}

Model.ARRIVED = ARRIVED
Model.GROUND = GROUND
Model.LONG_PAUSE = LONG_PAUSE
Model.SOFT = SOFT

local NOTHING: { Found } = table.freeze({}) :: any

--- Starts judging a character that is at a position. hasSpawned leaves it alone for the first seconds.
function Model.new(at: number, x: number, y: number, z: number, hasSpawned: boolean?): State
	return {
		At = at,
		X = x,
		Y = y,
		Z = z,
		Settings = {},
		Tokens = math.huge,
		Credit = 0,
		Excess = 0,
		Still = 0,
		LongestPause = 0,
		LongestAt = -math.huge,
		PausedAt = -math.huge,
		Moments = {},
		Support = y,
		Ground = y,
		Peak = y,
		PeakAt = at,
		Hover = 0,
		Climbed = 0,
		IsFalling = false,
		Span = 0,
		IsThrown = false,
		IsHeld = false,
		WallHops = 0,
		Throws = {},
		Fades = {},
		Jumps = {},
		Frozen = 0,
		LooseUntil = -math.huge,
		MovingSpeed = 0,
		MovingUntil = -math.huge,
		SeatSpeed = 0,
		WasSeated = false,
		SeatTokens = math.huge,
		SpawnUntil = if hasSpawned then at + SPAWN else -math.huge,
		SpawnX = x,
		SpawnZ = z,
		StruckUntil = -math.huge,
		ThrownUntil = -math.huge,
		Pushes = { fast = {}, spin = {} },
		QuietUntil = {},
		Limit = 0,
		Burst = 0.5,
		HasJumped = false,
		IsExcused = false,
		Dismissed = { Thrown = 0, Struck = 0 },
	}
end

--- Whether a position is one that a character can be at.
function Model.IsValid(x: number, y: number, z: number): boolean
	-- Written so that a number that isn't one fails.
	return math.abs(x) <= MAX_POSITION and math.abs(y) <= MAX_POSITION and math.abs(z) <= MAX_POSITION
end

local function distance(x: number, z: number): number
	return math.sqrt(x * x + z * z)
end

--- Starts over with the height: whatever is below now is where they come from.
local function resetHeight(state: State, at: number, y: number)
	state.Support, state.Peak, state.PeakAt = y, y, at
	state.Hover = 0
	state.IsFalling, state.IsThrown, state.IsHeld = false, false, false
	state.WallHops = 0
	state.Frozen = 0
	state.Points = nil
end

--- Adds a time to those of the last THROW_MEMORY seconds, and returns how many there are now.
local function count(times: { number }, at: number): number
	while times[1] and at - times[1] > THROW_MEMORY do
		table.remove(times, 1)
	end
	table.insert(times, at)
	if #times > MANY + 1 then
		table.remove(times, 1)
	end
	return #times
end

--- Whether a jump that nobody can walk may have been a script of the place, which the server isn't known to hear.
--- Not for ever, or jumping would be a way to go anywhere.
local function hasFreeJump(state: State, sample: Sample): boolean
	if sample.KnowsTeleports then
		return false
	end
	local jumps = state.Jumps
	while jumps[1] and sample.At - jumps[1] > THROW_MEMORY do
		table.remove(jumps, 1)
	end
	if #jumps >= FREE_JUMPS then
		return false
	end
	table.insert(jumps, sample.At)
	return true
end

--- Takes a sample as it is, without a verdict about how they got there. The bucket stays as it was, or pauses
--- would be a way to fill it.
local function accept(state: State, sample: Sample)
	state.At, state.X, state.Y, state.Z = sample.At, sample.X, sample.Y, sample.Z
	state.Floor = sample.Floor
	state.Still = 0
	state.Climbed = 0
	resetHeight(state, sample.At, sample.Y)
end

--- Drops an open case. For when something else has dealt with it.
function Model.DropCase(state: State)
	state.Case = nil
	state.Excess = 0
	table.clear(state.Moments)
end

--- Takes note that the server puts them somewhere, for the time in seconds that their device needs to follow.
--- Meanwhile they may appear at either end. With mustArrive, being at the old one afterwards counts as going
--- back there.
function Model.Arrive(state: State, x: number, y: number, z: number, seconds: number, mustArrive: boolean)
	state.Arrival = {
		FromX = state.X,
		FromY = state.Y,
		FromZ = state.Z,
		ToX = x,
		ToY = y,
		ToZ = z,
		Since = state.At,
		Until = state.At + seconds,
		Later = 0,
		MustArrive = mustArrive,
	}
	if state.At < state.SpawnUntil then
		state.SpawnX, state.SpawnZ = x, z
	end
	Model.DropCase(state)
end

--- Whether they walk or stand on something and there is no doubt about how they got there, which makes it a place
--- that they can be put back to.
function Model.IsCalm(state: State): boolean
	return state.Case == nil
		and state.Arrival == nil
		and state.Points == nil
		and state.Excess == 0
		and state.Hover == 0
		and not state.HasJumped
		and not state.WasSeated
		and state.Floor ~= nil
		and state.Y - state.Floor <= GROUND
		and state.At >= state.SpawnUntil
		and state.At >= state.StruckUntil
		and state.At >= state.ThrownUntil
end

--- Studs at once that nobody can walk within so many seconds.
function Model.GetJump(state: State, seconds: number): number
	return math.max(TELEPORT_STUDS, TELEPORT_FACTOR * (state.Limit * seconds + 2 + state.Credit))
end

--- Whether the last movement came after a pause, so that it can't be told what happened meanwhile.
function Model.IsUnsure(state: State): boolean
	return state.At - state.PausedAt <= PAUSE_MEMORY
end

--- Keeps what the server has set for as long as it can still matter, and returns the most that it allows: walking
--- speed, speed and height of a jump, and the least and the most gravity.
local function recall(state: State, sample: Sample, ping: number): (number, number, number, number, number)
	local settings = state.Settings
	local newest = settings[#settings]
	if
		newest
		and newest.Walk == sample.WalkSpeed
		and newest.JumpSpeed == sample.JumpSpeed
		and newest.Height == sample.JumpHeight
		and newest.Gravity == sample.Gravity
	then
		newest.Until = sample.At
	else
		table.insert(settings, {
			Since = sample.At,
			Until = sample.At,
			Walk = sample.WalkSpeed,
			JumpSpeed = sample.JumpSpeed,
			Height = sample.JumpHeight,
			Gravity = sample.Gravity,
		})
	end
	-- A lower speed takes effect on the device after the way there, and is seen after the way back.
	local oldest = sample.At - math.max(1, 3 * ping) - math.max(state.Still, state.LongestPause) - 0.3
	while settings[1].Until < oldest do
		table.remove(settings, 1)
	end
	local walk, speed, height, least, most = 0, 0, 0, math.huge, 0
	for _, setting in settings do
		walk = math.max(walk, setting.Walk)
		speed = math.max(speed, setting.JumpSpeed)
		height = math.max(height, setting.Height)
		least = math.min(least, setting.Gravity)
		most = math.max(most, setting.Gravity)
	end
	return walk, speed, height, least, most
end

--- Whether something else pushed them just now. Then nothing counts for a while, since victims don't score. Somebody who
--- does this to them again and again is no excuse for ever, or two could do it together, but nothing is undone then.
local function isStruck(state: State, at: number, look: Look?): boolean
	if at < state.StruckUntil then
		return true
	end
	if not look then
		return false
	end
	local push, isThrown = look.GetPush()
	if not push then
		return false
	end
	-- Two who race or spin next to each other would excuse each other for ever.
	local pushes = state.Pushes[push]
	while pushes[1] and at - pushes[1] > THROW_MEMORY do
		table.remove(pushes, 1)
	end
	if #pushes >= FREE_PUSHES[push] then
		if isThrown then
			state.ThrownUntil = at + STRUCK
		end
		return false
	end
	table.insert(pushes, at)
	state.StruckUntil = at + STRUCK
	state.Dismissed.Struck += 1
	return true
end

--- The highest speed that was kept up for a while. The time of a pause counts for what arrived after it.
local function measure(moments: { Moment }): number
	local best, whole, wholeSpan = 0, 0, 0
	for first = 1, #moments do
		local way, span = 0, 0
		for index = first, #moments do
			way += moments[index].Distance
			span += moments[index].Span
			if span >= SPEED_SPAN then
				best = math.max(best, way / span)
			end
		end
		if first == 1 then
			whole, wholeSpan = way, span
		end
	end
	return if best > 0 then best elseif wholeSpan > 0 then whole / wholeSpan else 0
end

--- What a case was that has settled: a throw, which fades, a single jump, or something that was too fast. And what
--- to say about it when that has no excuse.
local function settle(case: Case): ("throw" | "jump" | "speed", Found)
	local early, late, lateSpan, top = 0, 0, 0, 0
	local previous = case.Moments[1].At
	for _, moment in case.Moments do
		if moment.At - case.At > LATE then
			late += moment.Excess
			lateSpan += moment.At - previous
		else
			early += moment.Excess
		end
		top = math.max(top, moment.Excess)
		previous = moment.At
	end
	local isJump = top > JUMP_SHARE * (early + late) and top > JUMP_STUDS
	local hasFaded = late / math.max(PAUSE, lateSpan) <= FADED * early / (BEFORE + LATE)
	local speed = measure(case.Moments)
	return if isJump then "jump" elseif hasFaded then "throw" else "speed",
		{
			Check = "Speed",
			-- Not more for a higher speed: the hardest honest throws are the fastest.
			Strength = if case.IsUnsure then 0.5 else 1,
			Numbers = { speed, case.Limit },
			At = case.At,
			Band = if case.Walk > 0 then speed / case.Walk else nil,
			Gross = speed > 2 * case.Limit,
		}
end

--- Handles the time around being put somewhere by the server. Returns whether the sample needs no verdict.
local function isArriving(state: State, sample: Sample): boolean
	local arrival = state.Arrival
	if not arrival then
		return false
	end
	-- They can walk on from either end.
	local reach = ARRIVED + state.Limit * (sample.At - arrival.Since)
	local toNew = distance(sample.X - arrival.ToX, sample.Z - arrival.ToZ)
	local toOld = distance(sample.X - arrival.FromX, sample.Z - arrival.FromZ)
	-- And fall from there for all of that time.
	local highest = reach + 0.5 * sample.Gravity
	local lowest = -reach - 0.5 * sample.Gravity * math.max(1, sample.At - arrival.Since) ^ 2
	local upNew, upOld = sample.Y - arrival.ToY, sample.Y - arrival.FromY
	local isNew = toNew <= reach and upNew <= highest and upNew >= lowest
	local isOld = toOld <= reach and upOld <= highest and upOld >= lowest
	if
		not arrival.MustArrive
		and sample.X == state.X
		and sample.Y == state.Y
		and sample.Z == state.Z
		and arrival.Later < FOLLOW_LATER
	then
		-- That is where the server has put them until their device is heard again, which then can tell of the old place first. How
		-- long that takes says nothing about how long it needs to follow. It is a pause like any other as well, after which they
		-- have gone as far as they could meanwhile.
		local later = math.min(sample.At - state.At, FOLLOW_LATER - arrival.Later)
		arrival.Later += later
		arrival.Until += later
		return false
	end
	if sample.At < arrival.Until and (isNew or isOld) then
		accept(state, sample)
		return true
	end

	state.Arrival = nil
	local wentBack = arrival.MustArrive
		and distance(state.X - arrival.ToX, state.Z - arrival.ToZ) > ARRIVED
		and toNew > toOld
	if wentBack or not (isNew or isOld) then
		-- What follows is judged from where the server has put them.
		state.X, state.Y, state.Z = arrival.ToX, arrival.ToY, arrival.ToZ
		state.Floor = nil
		resetHeight(state, state.At, state.Y)
	end
	return false
end

--- Someone in a seat. The vehicle moves them, so there is only a limit for how fast vehicles are here.
local function judgeSeat(state: State, sample: Sample, limit: number, span: number, burst: number): Found?
	local way = distance(sample.X - state.X, sample.Z - state.Z)
	local wasSeated = state.WasSeated
	local possible = SIT_STUDS + 2 * state.Limit * (span + burst)
	accept(state, sample)
	state.WasSeated = true
	if not wasSeated then
		-- Sitting down moves people to the seat. From far away it is a teleport like any other.
		state.SeatSpeed, state.SeatTokens = 0, math.huge
		Model.DropCase(state)
		if way > possible then
			state.HasJumped = true
			return { Check = "Teleport", Strength = 0.5, Numbers = { way }, At = sample.At, Gross = false }
		end
		return nil
	end
	-- Fades slowly, since it is what they have when they jump off.
	state.SeatSpeed = math.max(state.SeatSpeed * 0.9, math.min(way / span, limit))
	if limit == math.huge then
		return nil
	end
	state.SeatTokens = math.min(limit * burst + TELEPORT_STUDS, state.SeatTokens + limit * span)
	possible = math.max(state.SeatTokens, limit * span + TELEPORT_STUDS)
	if way <= possible then
		state.SeatTokens = math.max(0, state.SeatTokens - way)
		return nil
	end
	state.SeatTokens = math.huge
	return {
		Check = "Speed",
		Strength = if span > LONG_PAUSE + PAUSE then 0.5 else 1,
		Numbers = { way / span, limit },
		At = sample.At,
		Gross = false,
	}
end

--- Seconds that somebody who falls needs to land where they last stood, jump, and be at a height again.
local function getBounceTime(state: State, y: number, jumpSpeed: number, gravity: number): number
	local whole = math.sqrt(2 * math.max(0, state.Peak - state.Ground) / gravity)
	local fall = math.max(0, whole - math.max(0, state.At - state.PeakAt))
	-- Whoever gets higher than this got there on the way up to the highest point.
	local speedThere =
		math.sqrt(math.max(0, jumpSpeed * jumpSpeed - 2 * gravity * math.max(0, y - state.Ground)))
	return fall + (jumpSpeed - speedThere) / gravity
end

-- What follows are parts of Step. They take what they need instead of sharing its variables, because functions made
-- inside of it would be new ones with every sample of every player.

--- Adds a finding to the list, which is only made for the first one. Soft ones only count.
local function hand(found: { Found }?, state: State, at: number, entry: Found, isSoft: boolean?): { Found }
	if isSoft or at < state.LooseUntil or at < state.ThrownUntil then
		entry.Strength, entry.Gross, entry.IsSoft = SOFT, false, true
	end
	local list: { Found } = found or {}
	table.insert(list, entry)
	return list
end

local function add(
	found: { Found }?,
	state: State,
	at: number,
	check: string,
	strength: number,
	numbers: { number },
	since: number,
	gross: boolean,
	isSoft: boolean?
): { Found }
	return hand(
		found,
		state,
		at,
		{ Check = check, Strength = strength, Numbers = numbers, At = since, Gross = gross },
		isSoft
	)
end

--- Whether enough time has passed since the last finding of a kind that only counts.
local function isDue(state: State, at: number, check: string): boolean
	if at < (state.QuietUntil[check] or 0) then
		return false
	end
	state.QuietUntil[check] = at + QUIET
	return true
end

--- Whether something else holds them up, which then is where they come from.
local function isHeldUp(state: State, at: number, y: number, look: Look?): boolean
	local hold = if look then look.GetHold() else nil
	if hold == "held" then
		resetHeight(state, at, y)
		state.IsHeld = true
		return true
	elseif hold == "wall" and state.WallHops < WALL_HOPS then
		local hops = state.WallHops
		resetHeight(state, at, y)
		state.WallHops = hops + 1
		return true
	end
	return false
end

local function addRise(
	found: { Found }?,
	state: State,
	at: number,
	look: Look?,
	allowed: number,
	since: number,
	isSoft: boolean?
): { Found }?
	if isStruck(state, at, look) then
		return found
	end
	return add(found, state, at, "Rise", 1, { state.Peak - state.Support, allowed }, since, true, isSoft)
end

--- Somebody who went up and comes down like a ball. That is what being thrown looks like, up to a point.
local function countThrow(
	found: { Found }?,
	state: State,
	sample: Sample,
	look: Look?,
	allowed: number,
	since: number
): { Found }?
	local throws = count(state.Throws, sample.At)
	if sample.HasPads or throws <= FREE_THROWS then
		state.Dismissed.Thrown += 1
		return found
	end
	return addRise(found, state, sample.At, look, allowed, since, throws <= MANY)
end

--- Judges one more sample. look may be left out, as long as nothing needs to be excused. The findings are in no
--- order. Neither the sample nor their list is kept, so the caller can use the same table for every sample.
function Model.Step(state: State, sample: Sample, look: Look?): { Found }
	local at, dt = sample.At, sample.At - state.At
	if dt <= 0 then
		return NOTHING
	end
	if not Model.IsValid(sample.X, sample.Y, sample.Z) then
		-- The last good position stays, and the next one is judged from there.
		local arrival = state.Arrival
		if arrival and at >= arrival.Until then
			-- They won't get there any more, and until then nobody could put them back.
			state.Arrival = nil
			state.X, state.Y, state.Z = arrival.ToX, arrival.ToY, arrival.ToZ
			state.Floor = nil
			resetHeight(state, at, state.Y)
		end
		state.At = at
		state.Still += dt
		if isStruck(state, at, look) or at < (state.QuietUntil.Invalid or 0) then
			return NOTHING
		end
		state.QuietUntil.Invalid = at + 1
		return { { Check = "Invalid", Strength = 1, Numbers = {}, At = at, Gross = true } }
	end

	local ping = math.min(sample.Ping, MAX_PING)
	local burst = math.clamp(0.5 + 1.5 * ping, 0.5, 1.1)
	local walk, jumpSpeed, jumpHeight, gravity, mostGravity = recall(state, sample, ping)
	local limits = sample.Limits
	local span = dt + state.Still
	state.HasJumped, state.IsExcused = false, false
	state.Burst = burst
	if sample.IsLoose then
		state.LooseUntil = at + LOOSE
	end

	-- The speed of what they stood on stays with them for a while.
	if sample.FloorSpeed >= state.MovingSpeed or at > state.MovingUntil then
		state.MovingSpeed, state.MovingUntil = sample.FloorSpeed, at + FLOOR_MEMORY
	end
	local limit = math.max(walk * sample.Factor, sample.NormalSpeed * 1.12, limits.Speed, PUSHED_SPEED)
		+ state.MovingSpeed
	state.Limit = limit

	if isArriving(state, sample) then
		return NOTHING
	elseif sample.Skip then
		accept(state, sample)
		if state.Case then
			-- What comes after a throw can't be seen meanwhile.
			state.Case.At += dt
		end
		return NOTHING
	elseif sample.SeatSpeed then
		local found = judgeSeat(state, sample, sample.SeatSpeed, span, burst)
		return if found and not isStruck(state, at, look) then { found } else NOTHING
	end

	local stepX, stepZ = sample.X - state.X, sample.Z - state.Z
	local way = math.min(
		distance(stepX, stepZ),
		-- As seen from what carries them.
		distance(stepX - sample.CarriedX, stepZ - sample.CarriedZ)
	)
	if state.WasSeated then
		state.WasSeated = false
		if state.SeatSpeed > state.MovingSpeed then
			state.MovingSpeed, state.MovingUntil = state.SeatSpeed, at + SEAT_MEMORY
			limit += state.SeatSpeed
			state.Limit = limit
		end
		if way <= SEAT_STUDS + state.SeatSpeed * span then
			accept(state, sample)
			return NOTHING
		end
	end

	if at < state.SpawnUntil then
		if (at < state.SpawnUntil - SPAWN + 1 and not sample.KnowsTeleports) or limits.Any then
			-- Spawning itself takes a moment. Where the server hears of it, it says so.
			state.SpawnX, state.SpawnZ = sample.X, sample.Z
		end
		accept(state, sample)
		return NOTHING
	elseif state.SpawnUntil > 0 then
		state.SpawnUntil = -math.huge
		local far = distance(sample.X - state.SpawnX, sample.Z - state.SpawnZ)
		accept(state, sample)
		if far > TELEPORT_STUDS + 2 * SPAWN * limit and not isStruck(state, at, look) then
			state.HasJumped = true
			return { { Check = "Teleport", Strength = 0.5, Numbers = { far }, At = at, Gross = false } }
		end
		return NOTHING
	end

	if limit == math.huge then
		Model.DropCase(state)
		accept(state, sample)
		return NOTHING
	end

	local found: { Found }? = nil
	local isSame = stepX * stepX + stepZ * stepZ + (sample.Y - state.Y) ^ 2 < 1e-6

	---------------------------------------------------------------------------------------- speed

	local cap = limit * burst + 2
	local wasLong = state.Still > LONG_PAUSE
	if not isSame and wasLong then
		state.PausedAt = at
	end

	-- With a full bucket, however empty it is: a hard throw empties it and then arrives in jumps.
	if way > Model.GetJump(state, dt + burst) then
		state.HasJumped = true
		if isStruck(state, at, look) then
			state.IsExcused = true
			way = 0
		else
			if wasLong then
				-- A long pause looks the same, whoever made it.
				if isDue(state, at, "Blink") then
					found = add(found, state, at, "Blink", 0.5, { way }, at, false)
				end
			else
				found = add(found, state, at, "Teleport", 1, { way }, at, false)
			end
			if hasFreeJump(state, sample) then
				state.IsExcused = true
				way = 0
			end
		end
	end

	if isSame then
		state.Still += dt
		-- Only with a full bucket. Who moves in hops would earn credit while spending it.
		if state.Still > PAUSE and state.Tokens >= cap - 1e-6 then
			state.Credit = math.min(MAX_CREDIT * limit, state.Credit + limit * dt)
		end
	elseif state.Still == 0 then
		state.Credit = math.max(0, state.Credit - CREDIT_LOSS * limit * dt)
	end
	state.Tokens = math.min(cap, state.Tokens + limit * dt)
	local excess = 0
	local need = way - state.Tokens
	if need > 0 then
		state.Tokens = 0
		local paid = math.min(need, state.Credit)
		state.Credit -= paid
		excess = need - paid
	else
		state.Tokens -= way
	end

	local moment: Moment = {
		At = at,
		Excess = math.max(0, way / span - limit) * dt,
		Distance = way,
		Span = if isSame then 0 else span,
	}
	local case = state.Case
	if case then
		table.insert(case.Moments, moment)
		if at - case.At >= SETTLE then
			local kind, verdict = settle(case)
			local throws = if kind == "throw" then count(state.Fades, at) else 0
			local isFree = if kind == "throw"
				then throws <= FREE_FADES
				else kind == "jump" and hasFreeJump(state, sample)
			if isFree then
				state.Dismissed.Thrown += 1
			elseif not isStruck(state, at, look) then
				found = hand(found, state, at, verdict, kind == "throw" and throws <= MANY)
			end
			Model.DropCase(state)
			state.Tokens = cap
		end
	else
		local moments = state.Moments
		table.insert(moments, moment)
		while at - moments[1].At > BEFORE do
			table.remove(moments, 1)
		end
		state.Excess = math.max(0, state.Excess + excess - FORGIVEN * dt)
		if state.Excess > CASE then
			if isStruck(state, at, look) then
				Model.DropCase(state)
				state.Tokens = cap
			else
				state.Case = {
					At = at,
					Moments = table.clone(moments),
					IsUnsure = Model.IsUnsure(state),
					Limit = limit,
					Walk = walk,
				}
			end
		end
	end

	---------------------------------------------------------------------------------------- height

	local y, floor = sample.Y, sample.Floor
	local climb = limits.Climb
	if climb and not state.IsExcused then
		-- What didn't arrive in a pause comes all at once after it.
		local least = -climb * math.min(state.Still, MAX_CREDIT)
		local isStanding = floor ~= nil and y <= floor + GROUND
		state.Climbed = math.max(least, state.Climbed - climb * dt)
			+ math.max(0, y - state.Y - math.max(0, sample.CarriedY))
		if state.Climbed > climb * burst + LEAPS then
			if not isStruck(state, at, look) then
				local studs, most = state.Climbed + climb * burst, climb * burst
				found = add(found, state, at, "Rise", 1, { studs, most }, at, true)
			end
			state.Climbed = 0
		elseif isStanding then
			state.Climbed = math.min(state.Climbed, 0)
		end
	else
		state.Climbed = 0
	end
	if limits.Any or limits.FreeAir or state.IsExcused then
		resetHeight(state, at, y)
	else
		local isOnFloor = floor ~= nil and y <= floor + GROUND
		local up, down = y - state.Y, state.Y - y
		local highest = JUMP_SLACK * jumpHeight

		if isOnFloor and floor then
			-- From a floor to another one, or out of the air when nothing threw them before.
			local wasOnFloor = state.Floor ~= nil and state.Y - state.Floor <= GROUND
			local from = if wasOnFloor then state.Y else math.max(state.Y, state.Support)
			local climbed = y - from - math.max(0, sample.CarriedY)
			local reach = math.max(highest, limits.Rise) + STEP_STUDS + CLIMB * limit * span
			local isThrown = not wasOnFloor and (state.Points ~= nil or state.IsThrown or wasLong)
			if
				climbed > reach
				and math.abs(floor - (state.Floor or -math.huge)) > 1
				and not isThrown
				and not isStruck(state, at, look)
				-- A teleport up some floors looks the same.
				and not hasFreeJump(state, sample)
			then
				local strength = if Model.IsUnsure(state) then 0.5 else 1
				found = add(found, state, at, "Step", strength, { climbed, reach }, at, false)
			end
		end

		-- Faster down than anything falls.
		local falling = math.max(at - state.PeakAt, span) + 0.6 * burst
		local fallen = math.max(0.5 * mostGravity * falling * falling, CLIMB * limit * span) + 4
		if down > 0 and y < math.max(state.Peak, state.Y) - fallen then
			if isDue(state, at, "Drop") then
				local drop = math.max(state.Peak, state.Y) - y
				found = add(found, state, at, "Drop", 0.5, { drop, fallen }, at, false)
			end
			state.Peak, state.PeakAt = y, at
		end

		-- They may have touched the ground between two samples. That shows in the one after the lowest, so it can also
		-- have been between the two before. Positions don't arrive evenly either.
		local unseen = math.min(math.max(span, state.Span) + UNEVEN, UNSEEN)
		local bounced = state.IsFalling
			and up > 0
			and state.Floor ~= nil
			and state.Y - state.Floor <= jumpSpeed * unseen / 2 + 0.75
		-- A pause can hide all of it: the rest of the fall, the ground and the way up again.
		bounced = bounced
			or (
				state.IsFalling
				and state.Still > 0
				and y >= state.Ground
				and y - state.Ground <= highest
				and getBounceTime(state, y, jumpSpeed, mostGravity) <= span + UNEVEN
			)
		if down > 0 then
			state.IsFalling = true
		elseif up > 0 then
			state.IsFalling = false
		end

		local allowed = math.max(highest, limits.Rise)
		if isOnFloor or bounced then
			local points = state.Points
			if points then
				-- Down again before it could be told what it was.
				found = countThrow(found, state, sample, look, allowed, points.At[1])
			end
			local hover = math.max(0, state.Hover - 2 * dt)
			resetHeight(state, at, y)
			state.Hover = hover
			state.Support = if isOnFloor and floor then floor else state.Floor or math.min(y, state.Ground)
			state.Ground = state.Support
			state.Peak = math.max(y, state.Support)
		elseif not (state.IsHeld and isHeldUp(state, at, y, look)) then
			state.IsHeld = false
			if y > state.Peak then
				state.Peak, state.PeakAt = y, at
			end

			local points = state.Points
			if points and not isSame then
				table.insert(points.At, at)
				table.insert(points.Y, y)
			elseif not points and not state.IsThrown and y - state.Support > allowed + RISE_STUDS then
				if not isHeldUp(state, at, y, look) then
					points = { At = { state.At, at }, Y = { state.Y, y } }
					state.Points = points
				end
			end
			local known = if points then #points.At else 0
			if points and (known == FEW_POINTS or known >= ENOUGH_POINTS) then
				local share = Launch.Fit(points) / sample.Gravity
				local isEnough = known >= ENOUGH_POINTS
				local isBall = if isEnough
					then share > ENOUGH_FROM and share < ENOUGH_TO
					else share > FEW_FROM and share < FEW_TO
				if isBall then
					found = countThrow(found, state, sample, look, allowed, points.At[1])
					state.IsThrown = true
					state.Points = nil
				elseif isEnough and not isHeldUp(state, at, y, look) then
					found = addRise(found, state, at, look, allowed, points.At[1])
					state.Points = nil
					state.Support, state.Peak, state.PeakAt = y, y, at
				end
			end

			if isSame then
				-- Nothing arrives, so nothing falls either.
				state.PeakAt += dt
				state.Frozen += dt
				if state.Frozen > FROZEN then
					state.Frozen = 0
					local hold = if look then look.GetHold() else nil
					if not hold and not isStruck(state, at, look) then
						local above = y - (floor or state.Ground)
						found = add(found, state, at, "Hover", 0.5, { above }, at - FROZEN, true)
					end
				end
			else
				state.Frozen = 0
				local fall = math.max(0, at - state.PeakAt - (0.25 + 0.6 * burst))
				local mayHover = limits.Hover or 0
				if
					y > state.Peak - 0.5 * gravity * fall * fall + 2
					-- What holds somebody up only for a while also brings them up only for as long.
					or (mayHover > 0 and up > 0)
				then
					state.Hover += dt
				end
				if state.Hover > HOVER + mayHover and not isHeldUp(state, at, y, look) then
					if not isStruck(state, at, look) then
						local above = y - (floor or state.Ground)
						found = add(found, state, at, "Hover", 1, { above }, at - HOVER, true)
					end
					state.Hover = mayHover
				end
			end
		end
	end

	if not isSame then
		if state.Still >= state.LongestPause or at - state.LongestAt > PAUSE_MEMORY then
			state.LongestPause, state.LongestAt = state.Still, at
		end
		state.Still = 0
		state.Span = span
	end
	state.At, state.X, state.Y, state.Z = at, sample.X, sample.Y, sample.Z
	state.Floor = floor
	return found or NOTHING
end

return Model
