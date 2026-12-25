--!strict
--[[
	What a zombie does: it rises, goes for the nearest of the living that it can get at, and wanders and sniffs when it notices none.

	Where the way is free it runs straight at them, some a little ahead of where they are, so that a horde closes in from more than
	one side. Otherwise it asks for a way, see Services/Bots/Routes. When no way leads to somebody, zombies climb on each other below
	them, see Heap.

	This only moves them. Who can be hunted, how fast everything is by now, and who is caught is decided next door.
]]

local Server = script.Parent.Parent.Parent.Parent
local Heap = require(script.Parent.Heap)
local Joins = require(Server.Services.Bots.Joins)
local Legs = require(Server.Services.Bots.Legs)
local Mind = require(Server.Services.Bots.Mind)
local Places = require(Server.Services.Bots.Places)
local Rays = require(Server.Services.Bots.Rays)
local HordeWire = require(Server.Parent.Shared.HordeWire)

type Bot = Mind.Bot

--- One of the living, as far as zombies know.
export type Prey = {
	--- The middle of their body, the ground under it, and how they move, without up and down.
	Place: Vector3,
	Feet: Vector3,
	--- Whether they are higher over that ground than anybody jumps, such as on a rope or a ladder.
	IsHigh: boolean,
	Moves: Vector3,
	--- How fast they can walk, as a share of what is usual.
	Quick: number,
	--- How many hunt them now.
	Hunters: number,
	--- Where they last had come a few studs, when that was, and when one last was close to them.
	Mark: Vector3,
	MarkAt: number,
	--- When somebody last had a way to them, and how often one looked for a way since and found none.
	WayAt: number,
	Misses: number,
	--- When one that grabs at them may look again whether there is a wall in between.
	FeelsAt: number,
	Heap: Heap.Heap?,
	--- How many heaps they have got away from since somebody had a way to them.
	HeapsLeft: number,
	IsGone: boolean,
}

--- All of them, as they are by now.
export type Horde = {
	Preys: { Prey },
	--- Studs from which they notice somebody.
	Senses: number,
	--- Studs per second of whoever hunts, for somebody who walks as fast as usual.
	Pace: number,
	--- How many there are.
	Count: number,
}

type Climb = {
	Heap: Heap.Heap,
	Index: number?,
	Since: number,
	IsThere: boolean,
	IsOver: boolean,
	IsUp: boolean,
}

--- What one of them remembers.
export type Own = {
	Prey: Prey?,
	--- When it can do anything, and when it looks again whom to hunt and whether it can go straight.
	UpAt: number,
	PicksAt: number,
	LooksAt: number,
	IsDirect: boolean,
	--- When it may ask for a way again, and where the last one led.
	AsksAt: number,
	Goal: Vector3?,
	--- Until when it stands or walks around without anybody to hunt.
	RoamsUntil: number,
	Climb: Climb?,
	--- How often in a row it got nowhere.
	Fails: number,
}

local Hunt = {}

local FLAT = Vector3.new(1, 0, 1)
--- From the ground to where nothing low is in the way.
local CHEST = Vector3.new(0, 3, 0)
local Pose = HordeWire.Pose

--- Seconds between two looks for somebody nearer, and studs that one has to be nearer than the one it hunts already.
local PICKS, KEEPS = 1.1, 9
--- Studs that each other hunter of somebody counts, up to so many, and each stud up or down. Otherwise all would run after one.
local CROWD, MOST_CROWD, FLOOR = 0.6, 25, 1.6
--- Studs to run straight at most, and seconds between two looks whether that goes.
local STRAIGHT, LOOKS = 60, 0.45
--- Seconds between two requests for a way, by the studs that are left, and how many zombies make that twice as long.
local ASKS, MANY = { { 40, 0.7 }, { 120, 1.4 }, { math.huge, 2.5 } }, 250
--- Studs that somebody has to get away from where the last way led until another one is asked for, as a share of what is left.
local MOVED, MOVED_SHARE = 3, 0.15
--- The share of zombies that run to where somebody will be, and the most seconds that they look ahead.
local CLEVER, AHEAD = 0.45, 1.1
--- Studs from somebody at which it stands and grabs, and from which it goes on, and seconds between two looks whether that is
--- through a wall.
local GRABS, LETS_GO, FEELS = 2.1, 2.9, 0.3
--- Studs from somebody at which a way ends right there. From farther away one has to see them from its end.
local EXACT = 1
--- Studs per second without anybody to hunt, and of those climbing on others.
local ROAMS, CLIMBS = 6, 9
--- Seconds that one sniffs, and studs that it walks after that.
local SNIFFS, LEAST_WALK, MOST_WALK = 2.6, 14, 42
--- Studs from the foot of a heap within which it begins to climb, and seconds on top of a heap that is full until it gets over the edge.
local STARTS, HOLDS = 6, 0.7
--- Seconds after which they get over the edge although there aren't enough for a whole heap.
local TOO_FEW = 9

--- Studs from somebody whom it can't get to at which it stands in front of them.
local BESIEGES = 13
--- After how many tries in a row without getting anywhere one is lost, and how many studs from everybody.
local LOST_FAILS, LOST_AWAY = 6, 70

local random = Random.new()

function Hunt.NewOwn(now: number, rises: number): Own
	return {
		Prey = nil,
		UpAt = now + rises,
		PicksAt = 0,
		LooksAt = 0,
		IsDirect = false,
		AsksAt = 0,
		Goal = nil,
		RoamsUntil = 0,
		Climb = nil,
		Fails = 0,
	}
end

local function awayFrom(a: Vector3, b: Vector3): number
	return ((a - b) * FLAT).Magnitude
end

local function feetOf(legs: Legs.Legs): Vector3
	return legs.Place - Vector3.new(0, legs.Foot, 0)
end

--- Lets it get off a heap.
local function leaveHeap(bot: Bot, own: Own)
	local climb = own.Climb
	if climb then
		own.Climb = nil
		Heap.Release(climb.Heap, bot)
		if bot.Legs then
			-- It hangs in the air, and falls.
			Legs.Reset(bot.Legs, bot.Legs.Place, bot.Legs.Facing)
		end
	end
end

--- Lets it hunt somebody, or nobody.
local function hunt(bot: Bot, own: Own, prey: Prey?)
	if own.Prey == prey then
		return
	end
	if own.Prey then
		own.Prey.Hunters -= 1
	end
	if prey then
		prey.Hunters += 1
	end
	leaveHeap(bot, own)
	own.Prey, own.IsDirect, own.LooksAt, own.AsksAt, own.Goal, own.Fails = prey, false, 0, 0, nil, 0
	own.RoamsUntil = 0
	if bot.Unask then
		bot.Unask()
		bot.Unask = nil
	end
end

--- Whoever it can get at best, or nil when it notices nobody.
local function pick(horde: Horde, own: Own, place: Vector3): Prey?
	local best: Prey?, bestScore = nil, math.huge
	for _, prey in horde.Preys do
		local way = prey.Place - place
		local far = (way * FLAT).Magnitude
		if prey.IsGone or far > horde.Senses then
			continue
		end
		local score = far + math.abs(way.Y) * FLOOR + math.min(prey.Hunters * CROWD, MOST_CROWD)
		if prey == own.Prey then
			score -= KEEPS
		end
		if score < bestScore then
			best, bestScore = prey, score
		end
	end
	return best
end

--- Where it runs to get somebody.
local function goalOf(bot: Bot, prey: Prey, from: Vector3, pace: number): Vector3
	if bot.Nature.Share > CLEVER then
		return prey.Feet
	end
	local far = awayFrom(prey.Feet, from)
	return prey.Feet + prey.Moves * math.min(far / math.max(pace, 1), AHEAD) * 0.8
end

local function paceOf(horde: Horde, bot: Bot, prey: Prey): number
	return horde.Pace * prey.Quick * (0.9 + 0.2 * bot.Nature.Share)
end

--- Turns to somebody and stretches its arms.
local function grab(bot: Bot, legs: Legs.Legs, prey: Prey)
	if legs.Mode == "walks" then
		Legs.Stop(legs)
	end
	Legs.Face(legs, prey.Place)
	Mind.Play(bot, "point", 0.6)
end

--- Walks a little toward somebody, as far as that goes.
local function drift(
	bot: Bot,
	own: Own,
	legs: Legs.Legs,
	toward: Vector3?,
	least: number,
	most: number,
	pace: number,
	now: number
)
	local heading = if toward then Legs.AngleOf(toward - legs.Place) else random:NextNumber(0, 2 * math.pi)
	local spot = Places.Around(legs.Place, least, most, legs.Scale, nil, heading, 1.2)
	if spot and Mind.IsStraightTo(bot, spot, most + 5) then
		Mind.Aim(bot, spot, pace * random:NextNumber(0.8, 1.15))
		own.RoamsUntil = now + 0.5
	else
		own.RoamsUntil = now + random:NextNumber(0.6, 1.6)
	end
end

--- Walks around a little toward the living and sniffs in between.
local function roam(horde: Horde, bot: Bot, own: Own, legs: Legs.Legs, now: number)
	if legs.Mode ~= "stands" or now < own.RoamsUntil then
		return
	elseif random:NextNumber() < 0.45 then
		Mind.Play(bot, "wave", SNIFFS)
		own.RoamsUntil = now + SNIFFS + random:NextNumber(0, 1)
		return
	end
	local prey = horde.Preys[random:NextInteger(1, math.max(#horde.Preys, 1))]
	drift(bot, own, legs, if prey then prey.Place else nil, LEAST_WALK, MOST_WALK, ROAMS, now)
end

--- Gathers around somebody whom it knows no way to, and grabs at what is between them.
local function besiege(
	bot: Bot,
	own: Own,
	legs: Legs.Legs,
	prey: Prey,
	far: number,
	pace: number,
	now: number
)
	if legs.Mode ~= "stands" or now < own.RoamsUntil then
		return
	elseif far > BESIEGES then
		drift(bot, own, legs, prey.Place, 5, math.clamp(far - 4, 8, MOST_WALK), pace, now)
	else
		grab(bot, legs, prey)
		own.RoamsUntil = now + 0.5
		if random:NextNumber() < 0.15 then
			drift(bot, own, legs, prey.Place, 4, 12, ROAMS, now)
		end
	end
end

--- Climbs, or waits for its turn.
local function heapUp(
	bot: Bot,
	own: Own,
	legs: Legs.Legs,
	prey: Prey,
	heap: Heap.Heap,
	pace: number,
	now: number
)
	local climb = own.Climb
	if climb then
		local index = climb.Index
		if index and climb.IsThere and Heap.IsOnTop(heap, index) then
			local isFull = heap.Count >= #heap.Slots
			if isFull and now - climb.Since > HOLDS or now - heap.Since > TOO_FEW then
				Heap.Release(heap, bot)
				climb.Index, climb.IsThere, climb.IsOver = nil, false, true
			end
		end
		return
	end
	local far = awayFrom(heap.Foot, legs.Place)
	if far < STARTS and Legs.IsFree(legs) then
		local index = Heap.Claim(heap, bot)
		if index then
			Legs.Stop(legs)
			own.Climb =
				{ Heap = heap, Index = index, Since = now, IsThere = false, IsOver = false, IsUp = false }
		else
			grab(bot, legs, prey)
		end
	elseif now >= own.LooksAt then
		own.LooksAt = now + LOOKS
		if Mind.IsStraightTo(bot, heap.Foot, STRAIGHT) then
			Mind.Aim(bot, heap.Foot, pace)
		elseif now >= own.AsksAt then
			own.AsksAt = now + 1.5
			Mind.Ask(bot, heap.Foot, function(route, start)
				if route and own.Prey == prey then
					Mind.Take(bot, route, start, pace)
				end
			end)
		end
	end
end

--- Remembers that there is a way to somebody.
local function noteWay(prey: Prey, own: Own)
	own.Fails = 0
	if not prey.IsHigh then
		prey.WayAt, prey.Misses, prey.HeapsLeft = os.clock(), 0, 0
	end
end

--- Whether nothing is between two places on the ground, at the height of a chest. Nil when nobody can look right now.
local function isOpen(from: Vector3, to: Vector3): boolean?
	if not Rays.HasAny(1) then
		return nil
	end
	return Rays.Cast(from + CHEST, to - from) == nil
end

--- The same for one that is right next to somebody. That doesn't count through a wall, or a thin one would be the best place to be.
local function noteGrab(prey: Prey, own: Own, feet: Vector3)
	local now = os.clock()
	if now - prey.WayAt < 1 or now < prey.FeelsAt then
		return
	end
	prey.FeelsAt = now + FEELS
	if isOpen(feet, prey.Feet) then
		noteWay(prey, own)
	end
end

--- Whether a way ends where it should. Roblox may know one that only leads as near as it gets.
local function leadsTo(route: { Joins.Leg }, goal: Vector3): boolean
	local last = route[#route]
	if not last or math.abs(last.Place.Y - goal.Y) >= 4 then
		return false
	end
	local away = awayFrom(last.Place, goal)
	return away <= EXACT or away < 6 and isOpen(last.Place, goal) ~= false
end

--- Runs after somebody.
local function chase(horde: Horde, bot: Bot, own: Own, legs: Legs.Legs, prey: Prey, pace: number, now: number)
	local feet = feetOf(legs)
	local far = awayFrom(prey.Feet, feet)
	local isLevel = math.abs(prey.Feet.Y - feet.Y) < 3.5
	if far < GRABS and isLevel then
		noteGrab(prey, own, feet)
		grab(bot, legs, prey)
		return
	elseif not Legs.IsFree(legs) or now < own.LooksAt then
		return
	end
	own.LooksAt = now + LOOKS * random:NextNumber(0.8, 1.2)
	local goal = goalOf(bot, prey, feet, pace)
	local isFree = Mind.IsStraightTo(bot, goal, STRAIGHT)
	if isFree == nil and own.IsDirect then
		-- Nobody could look, so it goes on.
		return
	elseif isFree then
		if bot.Unask then
			bot.Unask()
			bot.Unask = nil
		end
		-- Where they will be can be on the other side of a wall.
		if awayFrom(goal, prey.Feet) <= EXACT then
			noteWay(prey, own)
		end
		own.Fails, own.IsDirect, own.Goal = 0, true, nil
		return
	end
	own.IsDirect = false
	if own.Fails > 0 then
		besiege(bot, own, legs, prey, far, pace, now)
	end
	local before = own.Goal
	if
		now < own.AsksAt
		or bot.Unask
		or before
			and legs.Mode == "walks"
			and awayFrom(before, prey.Feet) < math.max(MOVED, far * MOVED_SHARE)
			and math.abs(before.Y - prey.Feet.Y) < 3
	then
		return
	end
	for _, step in ASKS do
		if far <= step[1] then
			own.AsksAt = now + step[2] * (1 + horde.Count / MANY) * (1 + math.min(own.Fails, 4) * 0.5)
			break
		end
	end
	local wanted = prey.Feet
	Mind.Ask(bot, wanted, function(route, start)
		if own.Prey ~= prey or own.IsDirect or own.Climb then
			return
		elseif not route or not leadsTo(route, wanted) then
			own.Goal = nil
			own.Fails += 1
			if (prey.Feet - wanted).Magnitude < 6 then
				prey.Misses += 1
			end
		elseif Mind.Take(bot, route, start, pace) then
			own.Goal = wanted
			noteWay(prey, own)
		end
	end)
end

--- Whether one is of no use where it is: far from everybody and without a way to them. Then another one can rise somewhere else.
function Hunt.IsLost(horde: Horde, bot: Bot, own: Own): boolean
	if own.Fails < LOST_FAILS or not bot.Legs then
		return false
	end
	for _, prey in horde.Preys do
		if awayFrom(prey.Place, bot.Legs.Place) < LOST_AWAY then
			return false
		end
	end
	return true
end

--- One thought.
function Hunt.Think(horde: Horde, bot: Bot, own: Own, now: number)
	local legs = bot.Legs
	if not legs or now < own.UpAt then
		return
	end
	if own.Prey and own.Prey.IsGone then
		hunt(bot, own, nil)
		own.PicksAt = 0
	end
	if now >= own.PicksAt then
		own.PicksAt = now + PICKS * random:NextNumber(0.8, 1.2)
		-- Whoever is on a heap stays there.
		if not own.Climb then
			hunt(bot, own, pick(horde, own, legs.Place))
		end
	end
	local prey = own.Prey
	if not prey then
		roam(horde, bot, own, legs, now)
		return
	end
	local pace = paceOf(horde, bot, prey)
	local heap = prey.Heap
	if own.Climb and own.Climb.Heap ~= heap then
		leaveHeap(bot, own)
	end
	if heap and (own.Climb or feetOf(legs).Y < heap.Top.Y - 2) then
		own.IsDirect = false
		heapUp(bot, own, legs, prey, heap, pace, now)
	else
		chase(horde, bot, own, legs, prey, pace, now)
	end
end

--- Moves one that climbs over others by itself, and keeps those that run straight at somebody to that. What it returns is for
--- Bots.Troop.
function Hunt.Step(horde: Horde, bot: Bot, own: Own, now: number, delta: number): (Vector3?, number?, number?)
	local legs, prey = bot.Legs, own.Prey
	if not legs or not prey then
		return nil, nil, nil
	end
	local climb = own.Climb
	if climb then
		local heap = climb.Heap
		if prey.Heap ~= heap then
			leaveHeap(bot, own)
			return nil, nil, nil
		end
		local edge, top = Heap.EdgeOf(heap, legs.Foot)
		local goal = if climb.IsUp
			then top
			elseif climb.IsOver then edge
			else Heap.PlaceOf(heap, climb.Index :: number, legs.Foot)
		local way = goal - legs.Place
		local studs = CLIMBS * (0.85 + 0.3 * bot.Nature.Share) * delta
		local place = if way.Magnitude <= studs then goal else legs.Place + way.Unit * studs
		if place == goal then
			if climb.IsUp then
				own.Climb = nil
				Legs.Reset(legs, place, Legs.AngleOf(-heap.Out))
				own.LooksAt = 0
				return nil, nil, nil
			elseif climb.IsOver then
				climb.IsUp = true
			elseif not climb.IsThere then
				climb.IsThere, climb.Since = true, now
			end
		end
		return place, Legs.AngleOf(-heap.Out), Pose.Climbs
	end
	if own.IsDirect and now >= own.UpAt then
		local feet = feetOf(legs)
		local far = awayFrom(prey.Feet, feet)
		if far < (if legs.Mode == "stands" then LETS_GO else GRABS) then
			if Legs.IsFree(legs) then
				grab(bot, legs, prey)
			end
		elseif Legs.IsFree(legs) then
			local pace = paceOf(horde, bot, prey)
			Mind.Aim(bot, goalOf(bot, prey, feet, pace), pace)
		end
	end
	return nil, nil, nil
end

--- What its legs or somebody else have to say.
function Hunt.Hear(bot: Bot, own: Own, news: string)
	if news == "taken" or news == "gone" then
		if own.Climb then
			Heap.Release(own.Climb.Heap, bot)
			own.Climb = nil
		end
		own.IsDirect, own.Goal, own.LooksAt = false, nil, 0
		if news == "gone" then
			hunt(bot, own, nil)
		end
	elseif news == "arrived" or news == "stuck" then
		own.Goal, own.IsDirect, own.LooksAt = nil, false, 0
		if news == "stuck" then
			own.Fails += 1
			own.AsksAt = 0
			if own.Prey then
				own.Prey.Misses += 1
			end
		end
	end
end

return Hunt
