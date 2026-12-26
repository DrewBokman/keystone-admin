--!strict
--[[
	What a bot does next. It thinks a few times a second and has one plan at a time:

		"stands"   looks around for a while, and then thinks of something
		"goes"     is on its way somewhere, or waits for one to be found. What it does there comes with it
		"escorts"  keeps next to somebody
		"greets"   turns to somebody and waves
		"talks"    stands together with another bot
		"sits", "leaves" (its seat), "dances", "flees"

	It never looks at all other bots, only at those that the grid of Legs has near it, so a thought costs the same however many
	there are. Where it can see that the way is free it goes straight, and otherwise it asks for a way, see Routes. Until that is there it goes
	on along the one that it has, and then joins the new one where it is.

	Every bot has a nature of its own, drawn once, so that they don't all do the same. Whoever can't be seen doesn't exist for
	them: nobody may find out from a bot where somebody invisible is.
]]

local Server = script.Parent.Parent.Parent
local Apart = require(script.Parent.Apart)
local Dangers = require(Server.Services.Dangers)
local HordeWire = require(Server.Parent.Shared.HordeWire)
local Joins = require(script.Parent.Joins)
local Legs = require(script.Parent.Legs)
local Pack = require(script.Parent.Pack)
local Places = require(script.Parent.Places)
local Rays = require(script.Parent.Rays)
local Routes = require(script.Parent.Routes)
local Wonders = require(Server.Services.Wonders)

type Person = Places.Person

export type Behavior = "wander" | "follow" | "stay"

export type Plan = {
	Kind: string,
	--- When it is over, whatever happens.
	Until: number,
	--- For "goes": where to, how fast, and what comes then. Asked is whether a way is being looked for.
	Goal: Vector3?,
	Pace: number?,
	Then: (() -> ())?,
	Asked: boolean?,
	Retries: number?,
	--- Whom it is about.
	Person: Player?,
	Other: Bot?,
	Seat: Seat?,
	--- When it does the next small thing, such as looking somewhere else.
	Next: number?,
	--- For "stands": whether it knows that it isn't in a door.
	IsClear: boolean?,
	--- For "escorts": since when whom it is about has been standing.
	StandsSince: number?,
	--- Whether it goes straight to its place while that moves, and when it looks again whether it can.
	IsDirect: boolean?,
	LooksAt: number?,
	--- When it may ask for a way again, and until when only somewhere near the leader is good enough, because no way leads to its place.
	AsksAt: number?,
	NearUntil: number?,
}

export type Nature = {
	--- Studs per second at which it likes to walk.
	Pace: number,
	--- How long it stands around, as a factor.
	Calm: number,
	--- How much it cares about others, from 0 to 1.
	Social: number,
	--- A number of its own from 0 to 1, spread evenly over all bots: when it starts after others, how fast it is among them, and its lane.
	Share: number,
}

--- A bot, as far as thinking needs it. The rest is in Bots.
export type Bot = {
	--- Its number in the grids.
	Id: number,
	Behavior: Behavior,
	--- Whom it follows, if that is what it does.
	Leader: Player?,
	--- Where it stays, if that is what it does, and which way it faces there.
	Home: Vector3,
	HomeFacing: number,
	Nature: Nature,
	Legs: Legs.Legs?,
	Plan: Plan,
	--- What it does on top of standing, by the names of HordeWire.Pose, and until when.
	Gesture: string?,
	GestureUntil: number,
	--- From when on it may look for a seat again. Whoever gets up has sat enough for a while.
	SitsAgainAt: number?,
	--- Takes back the request for a way that it waits for, and how often in a row the answer was of no use any more.
	Unask: (() -> ())?,
	Misses: number,
	--- Whom it has greeted, by their user ID, and when.
	Greeted: { [number]: number },
	--- Places where it couldn't get through or was hurt: until when it keeps away from them, and how far.
	Avoids: { { Place: Vector3, Radius: number, Until: number } },
	--- The way it went last, as an angle, so that it doesn't walk back and forth.
	Heading: number,
	--- How often in a row it didn't get anywhere, and since when.
	Fails: number,
	FailsSince: number,
	--- When it last got somewhere, so that it doesn't stand with others for ever.
	WalkedAt: number,
	--- Whom its head follows, somebody or another bot, or how far to the side it looks, in radians.
	Watches: Player?,
	WatchesBot: Bot?,
	Aside: number?,
	--- Since when somebody has been too close to it.
	CrowdedSince: number?,
	--- Studs to the nearest person.
	Away: number,
	--- For one that others think for, see Bots.Enlist: those, and whatever they remember about it.
	Troop: any,
	Own: any,
}

--- What a thought can see: everybody who stands in the world, and the bots by their number.
export type Sight = { People: { Person }, Bots: { [number]: Bot }, Count: number }

local Mind = {}

local FLAT = Vector3.new(1, 0, 1)
--- Studs per second of someone who hurries.
local HURRY, FASTEST = 17, 22
--- How far bots look for people to be near to, for others to talk to, for seats, and see somebody come.
local INTERESTED, TALKS, SEATS, NOTICES = 260, 45, 45, 13
--- Studs from everybody beyond which it would rather go back to where people are.
local LONELY = 60
--- Studs from which it turns around to somebody.
local TURNS_TO = 9
--- Studs that it wanders at a time.
local LEAST_WALK, MOST_WALK = 16, 70
--- Studs in which it looks for anything to stand on when it finds no other place.
local PLATFORMS = 24
--- Seconds after which somebody is greeted again.
local GREETS_AGAIN = 100
--- How likely it is that it notices somebody in a thought, and how many greet at once in one place.
local NOTICES_AT_ONCE, GREETERS = 0.25, 3
--- Studs between those who talk.
local TALK_ROOM = 4.5
--- Studs that it looks ahead for a straight way: to a place of its own choice, and to one that moves.
local STRAIGHT, STRAIGHT_AFTER = 70, 45
--- Seconds for which it looks ahead where its place is going.
local LOOKS_AHEAD = 0.75
--- Seconds between two looks whether it can go straight to its place.
local LOOKS_AFTER = 0.45
--- Seconds between two requests for a way after somebody, by the studs that are left.
local ASKS = { { 40, 0.5 }, { 120, 1 }, { math.huge, 2 } }
--- Studs that the goal has to have moved until it asks again, at least and as the share of what is left to go.
local MOVED, MOVED_SHARE = 3, 0.15
--- How often in a row an answer can come too late until it waits for the next one where it is.
local MISSES = 3
--- Studs to each side that those who go somewhere by themselves are off the shortest way at most, and those who run from something.
local BY_ITSELF, IN_PANIC = 2.5, 6
--- Seconds in which it doesn't try to get to its own place again when no way leads there.
local ELSEWHERE = 4
--- Studs up or down from which on somebody is on another floor.
local FLOOR = 3.5
--- Studs that a leader can be away, or seconds without a way to them, until a bot appears next to them.
local LEFT_BEHIND = 200
--- Studs and seconds after which somebody is too close to a bot that stands.
local PERSONAL, PATIENCE = 2.3, 0.6
--- Studs between two bots that stand in each other.
local TWINS = 2.2
--- Studs around a spot where it was stuck, and seconds in which it isn't tried again.
local STUCK_ROOM, STUCK_SECONDS = 3, 45
--- Studs beyond a danger that feel safe.
local SAFETY = 12
--- Seconds after which one that can't get anywhere has to be put elsewhere.
local TRAPPED = 40
--- Seconds that it stays with somebody who doesn't walk on.
local WAITS = 7
--- Seconds in one place after which it goes on, whoever is there.
local LINGERS = 20
--- How far it may look to the side with head and waist, in radians. For more its whole body turns.
local NECK = 1.6
--- Studs from a seat to where somebody stands up in front of it, over it to the middle of whoever sits, and the seconds that
--- sitting down takes.
local SEAT_FRONT, SEAT_HEIGHT, SEAT_SECONDS = 2.6, 1.5, 0.45
local GESTURES = { "wave", "point", "cheer", "laugh" }
--- Seconds that a gesture takes.
local GESTURE_SECONDS = 2.2
--- With more bots than this in a server they look for others only near by.
local FEW = 20
--- Farther around than this it doesn't look at anybody.
local BEHIND = 1.9
--- Studs from its place among many at which one stops, and at which each starts again, at least and how much more some wait.
local STARTS, STARTS_MORE = 3, 4
local TALK_GESTURES = { "point", "laugh", "point", "cheer" }
local DANCES = { "dance", "dance2", "dance3" }

local random = Random.new()

--- Seats that a bot sits on or goes to.
local taken: { [Seat]: Bot } = {}
--- Where bots are going to, so that no other one goes there.
local goals = Apart.new()
local around: { number } = {}

local function away(a: Vector3, b: Vector3): number
	return ((a - b) * FLAT).Magnitude
end

local function between(least: number, most: number): number
	return random:NextNumber(least, most)
end

--- Lets its head follow somebody or another bot, or turn to the side by so many radians, or look ahead.
local function lookAt(bot: Bot, player: Player?, other: Bot?, aside: number?)
	bot.Watches, bot.WatchesBot, bot.Aside = player, other, aside
end

--- Waves, points, cheers, laughs or dances. Dances go on until something else begins.
local function play(bot: Bot, name: string)
	bot.Gesture = name
	bot.GestureUntil = if string.find(name, "dance", 1, true) then math.huge else os.clock() + GESTURE_SECONDS
end

--- Other bots around a place, in no particular order.
local function botsNear(bot: Bot, sight: Sight, place: Vector3, reach: number): { Bot }
	local found: { Bot } = {}
	for index = 1, Apart.Near(Legs.Grid, place.X, place.Z, reach, around) do
		local other = sight.Bots[around[index]]
		if other and other ~= bot and other.Legs then
			table.insert(found, other)
		end
	end
	return found
end

--- Whether no other bot is nearer to a place than so many studs, or on its way there.
local function isUntaken(bot: Bot, place: Vector3, reach: number): boolean
	for _, grid in { Legs.Grid, goals } do
		for index = 1, Apart.Near(grid, place.X, place.Z, reach, around) do
			if around[index] ~= bot.Id and math.abs(grid.Y[around[index]] - place.Y) < 6 then
				return false
			end
		end
	end
	return true
end

--- Whether there are walls on both sides of where it stands, as in a door.
local function isNarrow(legs: Legs.Legs): boolean
	return Rays.Has(8) and Places.IsNarrow(legs.Place, legs.Scale)
end

--- Where its feet are.
local function feetOf(legs: Legs.Legs): Vector3
	return legs.Place - Vector3.new(0, legs.Foot, 0)
end

------------------------------------------------------------------------------------- plans

--- Ends what it does now, so that something else can begin.
local function drop(bot: Bot)
	local plan = bot.Plan
	if bot.Unask then
		bot.Unask()
		bot.Unask = nil
	end
	if plan.Seat and taken[plan.Seat] == bot then
		taken[plan.Seat] = nil
	end
	if plan.Goal then
		Apart.Remove(goals, bot.Id)
	end
	if plan.Kind == "escorts" and plan.Person and bot.Behavior ~= "follow" then
		Pack.Leave(plan.Person, bot.Id)
	end
	bot.Gesture = nil
end

local function begin(bot: Bot, plan: Plan): Plan
	drop(bot)
	bot.Plan = plan
	return plan
end

--- Stands around for some seconds.
local function rest(bot: Bot, seconds: number)
	begin(bot, { Kind = "stands", Until = os.clock() + seconds * bot.Nature.Calm })
	if bot.Legs then
		Legs.Stop(bot.Legs)
	end
end

--- Forgets everything that it was doing, for when something else had it.
function Mind.Forget(bot: Bot)
	begin(bot, { Kind = "stands", Until = os.clock() + between(0.6, 1.6) })
	bot.CrowdedSince = nil
	lookAt(bot)
end

--- Remembers to keep away from a place for a while.
function Mind.Avoid(bot: Bot, place: Vector3, radius: number, seconds: number)
	local now = os.clock()
	for index = #bot.Avoids, 1, -1 do
		if bot.Avoids[index].Until < now then
			table.remove(bot.Avoids, index)
		end
	end
	table.insert(bot.Avoids, { Place = place, Radius = radius, Until = now + seconds })
	if #bot.Avoids > 12 then
		table.remove(bot.Avoids, 1)
	end
end

local function isAvoided(bot: Bot, place: Vector3): boolean
	local now = os.clock()
	for _, avoided in bot.Avoids do
		if avoided.Until > now and (avoided.Place - place).Magnitude < avoided.Radius then
			return true
		end
	end
	return Dangers.Find(place, 0) ~= nil
end

--- The same for a straight way between two places. What it stands in already doesn't count, so that it can leave that. Those of a
--- troop fear nothing.
local function isAvoidedBetween(bot: Bot, from: Vector3, to: Vector3): boolean
	if bot.Troop then
		return false
	end
	local now = os.clock()
	local way = to - from
	local square = math.max(way:Dot(way), 0.01)
	for _, avoided in bot.Avoids do
		if avoided.Until > now and (avoided.Place - from).Magnitude >= avoided.Radius then
			local share = math.clamp((avoided.Place - from):Dot(way) / square, 0, 1)
			if (from + way * share - avoided.Place).Magnitude < avoided.Radius then
				return true
			end
		end
	end
	return Dangers.Find(from, 0) == nil
		and (Dangers.Find(to, 0) ~= nil or Dangers.Find(from:Lerp(to, 0.5), 0) ~= nil)
end

--- Counts that it didn't get anywhere.
local function countFail(bot: Bot)
	if bot.Fails == 0 then
		bot.FailsSince = os.clock()
	end
	bot.Fails += 1
end

--- It didn't get anywhere. After a few times it only looks for what is straight ahead, and thinks longer.
local function fail(bot: Bot)
	countFail(bot)
	rest(bot, if bot.Fails < 3 then between(0.3, 0.9) else between(1.5, 3.5))
end

--- Whether it can walk straight to a place on the ground. Nil when there are no rays left to find out.
local function canWalk(bot: Bot, place: Vector3): boolean?
	local legs = bot.Legs :: Legs.Legs
	return Places.IsFree(feetOf(legs), place, legs.Scale)
end

--- The same if it isn't farther than so many studs, and nothing that it keeps away from is on the way.
local function isStraightTo(bot: Bot, place: Vector3, most: number): boolean?
	local from = feetOf(bot.Legs :: Legs.Legs)
	return away(place, from) < most and not isAvoidedBetween(bot, from, place) and canWalk(bot, place)
end

--- Takes a way that has come, from where it is on it now. Returns false when it doesn't lead past here any more.
local function take(bot: Bot, route: { Joins.Leg }, start: Vector3, pace: number): boolean
	local legs = bot.Legs :: Legs.Legs
	-- In the middle of a jump or a climb a way from somewhere else is of no use.
	if not Legs.IsFree(legs) then
		return false
	end
	local feet = feetOf(legs)
	local first, aside = Joins.Find(feet, start, route, legs.Speed * 0.3)
	if not first then
		return false
	elseif legs.Mode == "walks" then
		if Joins.IsOldBetter(feet, Legs.WayOf(legs.Facing), legs.Route, legs.Index, route, first) then
			return true
		elseif aside > 1.5 and route[first].How == "walk" and canWalk(bot, route[first].Place) == false then
			return false
		end
	end
	Legs.Go(legs, if first == 1 then route else table.move(route, first, #route, 1, {}), pace)
	return true
end

--- Asks for a way to a place on the ground, instead of what it waits for now. Done gets it, or nil when there is none.
local function ask(bot: Bot, goal: Vector3, done: (route: { Joins.Leg }?, start: Vector3) -> ())
	local legs = bot.Legs :: Legs.Legs
	if bot.Unask then
		bot.Unask()
	end
	bot.Unask = Routes.Ask({
		From = function(seconds)
			return Legs.Ahead(legs, seconds)
		end,
		Goal = goal,
		Scale = legs.Scale,
		Away = bot.Away,
		IsAvoided = function(from, to)
			return isAvoidedBetween(bot, from, to)
		end,
		Answer = function(route, start)
			bot.Unask = nil
			if bot.Legs == legs then
				done(route, start)
			end
		end,
	})
end

--- Sends it to a place on the ground. What comes there is done when it has arrived.
local function go(bot: Bot, goal: Vector3, pace: number, afterwards: (() -> ())?, base: Plan?): boolean
	local legs = bot.Legs :: Legs.Legs
	local plan = base
		or begin(bot, { Kind = "goes", Until = os.clock() + 60, Goal = goal, Pace = pace, Then = afterwards })
	plan.Goal, plan.Pace = goal, pace
	Apart.Set(goals, bot.Id, goal.X, goal.Z, goal.Y)
	legs.Lane = bot.Nature.Share * 2 - 1
	legs.Width = if plan.Kind == "flees" then IN_PANIC else BY_ITSELF
	local ahead = goal - legs.Place
	if (ahead * FLAT).Magnitude > 3 then
		bot.Heading = Legs.AngleOf(ahead)
	end
	if isStraightTo(bot, goal, STRAIGHT) then
		if bot.Unask then
			bot.Unask()
			bot.Unask = nil
		end
		plan.Asked = false
		Legs.Go(legs, { { Place = goal, How = "walk" } }, pace)
		return true
	end
	plan.Asked = true
	local function answer(route: { Joins.Leg }?, start: Vector3)
		if bot.Plan ~= plan then
			return
		end
		plan.Asked = false
		if not route then
			fail(bot)
		elseif not take(bot, route, start, plan.Pace or pace) then
			go(bot, goal, pace, nil, plan)
		end
	end
	ask(bot, goal, answer)
	return false
end

------------------------------------------------------------------------------------- what there is to do

local function wander(bot: Bot, sight: Sight)
	local legs = bot.Legs :: Legs.Legs
	local goal: Vector3? = nil
	local nearest = math.huge
	for _, person in sight.People do
		nearest = math.min(nearest, (person.Place - legs.Place).Magnitude)
	end
	--- Whether nobody else goes there, and it isn't bad.
	local function accept(spot: Vector3): boolean
		if isAvoided(bot, spot) or away(spot, legs.Place) < 6 then
			return false
		end
		return isUntaken(bot, spot, 5)
	end
	if bot.Fails >= 2 then
		-- Nothing is known about ways, so it takes what it sees.
		for _ = 1, 4 do
			local spot, tight = Places.Around(legs.Place, 6, 22, legs.Scale, function(place)
				return accept(place) and canWalk(bot, place) == true
			end)
			goal = spot or tight
			if goal then
				break
			end
		end
		goal = goal or Places.OnSomething(legs.Place, PLATFORMS, legs.Scale, accept)
	elseif random:NextNumber() < 0.15 + 0.3 * bot.Nature.Social + (if nearest > LONELY then 0.4 else 0) then
		-- Where people are, not always the nearest ones.
		local person = sight.People[random:NextInteger(1, math.max(#sight.People, 1))]
		if person and (person.Place - legs.Place).Magnitude < INTERESTED then
			goal = Places.Around(person.Place, 7, 24, legs.Scale, accept)
		end
	end
	if not goal then
		local spot, tight = Places.Around(
			legs.Place,
			LEAST_WALK,
			MOST_WALK * between(0.4, 1),
			legs.Scale,
			accept,
			bot.Heading,
			math.pi * 0.95
		)
		-- Where everything is small or narrow, that has to do.
		goal = spot or if bot.Fails > 0 then tight else nil
	end
	if not goal then
		fail(bot)
		return
	end
	local pace = bot.Nature.Pace * between(0.9, 1.1)
	if random:NextNumber() < 0.12 then
		pace = HURRY
	end
	go(bot, goal, pace, function()
		bot.Fails = 0
		rest(bot, if random:NextNumber() < 0.4 then between(0.2, 1) else between(1.5, 5.5))
	end)
end

local function escort(bot: Bot, player: Player, seconds: number)
	local legs = bot.Legs :: Legs.Legs
	begin(bot, { Kind = "escorts", Until = os.clock() + seconds, Person = player })
	Pack.Join(player, bot.Id, feetOf(legs), legs.Scale)
end

--- How many greet anybody right now around a place. A whole crowd that waves at once isn't what people do.
local function countGreeters(bot: Bot, sight: Sight, place: Vector3): number
	local count = 0
	for _, other in botsNear(bot, sight, place, NOTICES * 2) do
		if other.Plan.Kind == "greets" then
			count += 1
		end
	end
	return count
end

local function greet(bot: Bot, person: Person)
	local legs = bot.Legs :: Legs.Legs
	bot.Greeted[person.Player.UserId] = os.clock()
	begin(bot, { Kind = "greets", Until = os.clock() + between(2.2, 3.2), Person = person.Player })
	Legs.Stop(legs)
	Legs.Face(legs, person.Place)
	lookAt(bot, person.Player)
	play(bot, if random:NextNumber() < 0.8 then "wave" else GESTURES[random:NextInteger(1, #GESTURES)])
end

--- Goes to another bot that stands around too, to stand together for a while.
local function meet(bot: Bot, sight: Sight): boolean
	local legs = bot.Legs :: Legs.Legs
	local tries = 0
	for _, other in botsNear(bot, sight, legs.Place, if sight.Count > FEW then TALKS / 2 else TALKS) do
		local others = other.Legs
		if
			not others
			or other.Plan.Kind ~= "stands"
			or other.Behavior == "follow"
			or math.abs(others.Place.Y - legs.Place.Y) > TALKS / 2
			or isNarrow(others)
		then
			continue
		end
		local toward = Legs.AngleOf(legs.Place - others.Place)
		local spot =
			Places.Around(others.Place, TALK_ROOM, TALK_ROOM + 0.5, legs.Scale, nil, toward, math.pi / 2)
		if not spot then
			tries += 1
			if tries >= 3 then
				return false
			end
			continue
		end
		go(bot, spot, bot.Nature.Pace, function()
			-- The other one may have gone on.
			local now = os.clock()
			if other.Legs ~= others or away(others.Place, legs.Place) > TALK_ROOM + 3 then
				rest(bot, between(0.5, 2))
				return
			end
			local ends = now + between(6, 13)
			begin(bot, { Kind = "talks", Until = ends, Other = other, Next = now + 0.8 })
			begin(other, { Kind = "talks", Until = ends + between(0.3, 1.5), Other = bot, Next = now + 2.6 })
		end)
		-- It waits, but not for ever.
		other.Plan.Until = math.max(other.Plan.Until, os.clock() + 7)
		return true
	end
	return false
end

local function sit(bot: Bot): boolean
	local legs = bot.Legs :: Legs.Legs
	if os.clock() < (bot.SitsAgainAt or 0) then
		return false
	end
	local seats = Places.FindSeats(legs.Place, SEATS)
	random:Shuffle(seats)
	for index = 1, math.min(#seats, 3) do
		local seat = seats[index]
		if taken[seat] then
			continue
		end
		local ahead = (seat.CFrame.LookVector * FLAT).Unit
		local front = seat.Position + ahead * (seat.Size.Z / 2 + SEAT_FRONT * legs.Scale)
		local ground = Places.Below(front + Vector3.new(0, 2, 0), 8)
		if not ground or Places.IsBad(ground) or isAvoided(bot, ground.Position) then
			continue
		end
		go(bot, ground.Position, bot.Nature.Pace, function()
			if not Places.IsFreeSeat(seat) or away(legs.Place, front) > 3 then
				rest(bot, between(0.3, 1))
				return
			end
			local ends = os.clock() + between(14, 45)
			bot.SitsAgainAt = ends + between(20, 60)
			begin(bot, { Kind = "sits", Until = ends, Seat = seat, Next = 0 })
			taken[seat] = bot
			local top = seat.CFrame * Vector3.new(0, seat.Size.Y / 2 + SEAT_HEIGHT * legs.Scale, 0)
			Legs.Slide(legs, top, Legs.AngleOf(ahead), SEAT_SECONDS, true)
		end)
		bot.Plan.Seat = seat
		taken[seat] = bot
		return true
	end
	return false
end

--- Gets up from its seat, to where it came from.
local function leaveSeat(bot: Bot)
	local legs = bot.Legs :: Legs.Legs
	local look = Legs.WayOf(legs.Facing)
	local front = legs.Place + look * SEAT_FRONT * 1.2 * legs.Scale
	local ground = Places.Below(front + Vector3.new(0, 1, 0), 8)
	begin(bot, { Kind = "leaves", Until = os.clock() + SEAT_SECONDS + 0.2 })
	local to = if ground
		then ground.Position + Vector3.new(0, legs.Foot, 0)
		else legs.Place + Vector3.new(0, 2, 0)
	Legs.Slide(legs, to, legs.Facing, SEAT_SECONDS, false)
end

local function dance(bot: Bot, sight: Sight)
	local legs = bot.Legs :: Legs.Legs
	local ends, name = os.clock() + between(6, 12), DANCES[random:NextInteger(1, #DANCES)]
	begin(bot, { Kind = "dances", Until = ends })
	lookAt(bot)
	play(bot, name)
	-- It is catching.
	for _, other in botsNear(bot, sight, legs.Place, 14) do
		if other.Legs and other.Plan.Kind == "stands" and random:NextNumber() < 0.5 then
			begin(other, { Kind = "dances", Until = ends + between(-1.5, 1.5) })
			Legs.Face(other.Legs, legs.Place)
			lookAt(other)
			play(other, name)
		end
	end
end

--- Runs away from something that goes off. Returns false when there were too few rays for finding out where to, so that it has to
--- try again soon.
local function flee(bot: Bot, sight: Sight, danger: Dangers.Danger): boolean
	local legs = bot.Legs :: Legs.Legs
	local out = (legs.Place - danger.Place) * FLAT
	local heading = if out.Magnitude > 0.5 then Legs.AngleOf(out) else between(0, 2 * math.pi)
	local plan = begin(bot, { Kind = "flees", Until = os.clock() + between(2.5, 4) })
	lookAt(bot)
	-- What is straight ahead is good enough, and quicker.
	local pace = HURRY + between(-1, 2)
	local from = feetOf(legs)
	for _, studs in { 45, 30, 18, 9 } do
		for step = 0, 4 do
			if not Rays.Has(6) then
				return false
			end
			local aside = (step + 1) // 2 * (if step % 2 == 0 then 0.35 else -0.35) + between(-0.15, 0.15)
			local to = from + Legs.WayOf(heading + aside) * studs * between(0.8, 1)
			local isGood, height = Places.Ground(to.X, to.Y, to.Z)
			if isGood and height then
				to = Vector3.new(to.X, height, to.Z)
				if Places.IsFree(from, to, legs.Scale) then
					plan.Goal = to
					Legs.Go(legs, { { Place = to, How = "walk" } }, pace)
					return true
				end
			end
		end
	end
	-- Not on along the way that it was on, which may lead right into it.
	Legs.Stop(legs)
	if sight.Count > FEW * 5 then
		-- Whoever has nowhere to go stands there with the others.
		return true
	end
	local good, tight = Places.Around(legs.Place, 15, 45, legs.Scale, nil, heading, math.pi * 0.6)
	local spot = good or tight
	if spot then
		go(bot, spot, HURRY, nil, plan)
	end
	return true
end

--- Thinks of something to do.
local function decide(bot: Bot, sight: Sight)
	local legs = bot.Legs :: Legs.Legs
	local nature = bot.Nature
	if bot.Behavior == "stay" then
		local isTaken = false
		for _, person in sight.People do
			isTaken = isTaken or away(person.Place, bot.Home) < PERSONAL * 1.5
		end
		if away(legs.Place, bot.Home) > 3 and bot.Fails < 4 and not isTaken then
			go(bot, bot.Home, nature.Pace, function()
				bot.Fails = 0
				rest(bot, between(3, 8))
				legs.Towards = bot.HomeFacing
			end)
		elseif #sight.People > 0 and random:NextNumber() < 0.12 * nature.Social then
			dance(bot, sight)
		else
			rest(bot, between(3, 8))
		end
		return
	end
	if bot.Fails == 0 and os.clock() - bot.WalkedAt < LINGERS then
		local nearest: Person?, distance = nil, 40
		for _, person in sight.People do
			local studs = (person.Place - legs.Place).Magnitude
			if studs < distance then
				nearest, distance = person, studs
			end
		end
		local roll = random:NextNumber()
		if nearest and roll < 0.1 * nature.Social then
			escort(bot, nearest.Player, between(10, 22))
			return
		elseif roll < 0.24 and roll > 0.24 - 0.2 * nature.Social and meet(bot, sight) then
			return
		elseif roll > 0.86 and sit(bot) then
			return
		elseif nearest and roll > 0.78 and roll < 0.78 + 0.08 * nature.Social then
			dance(bot, sight)
			return
		end
	end
	wander(bot, sight)
end

------------------------------------------------------------------------------------- one thought

local function findPerson(sight: Sight, player: Player?): Person?
	for _, person in sight.People do
		if person.Player == player then
			return person
		end
	end
	return nil
end

--- Lets its head follow whoever is near, or look around.
local function look(bot: Bot, sight: Sight, now: number)
	local legs, plan = bot.Legs :: Legs.Legs, bot.Plan
	local nearest: Person?, distance = nil, NOTICES
	for _, person in sight.People do
		local studs = (person.Place - legs.Place).Magnitude
		if studs < distance then
			nearest, distance = person, studs
		end
	end
	if nearest then
		local way = (nearest.Place - legs.Place) * FLAT
		local turn = (Legs.AngleOf(way) - legs.Facing + math.pi) % (2 * math.pi) - math.pi
		if math.abs(turn) < NECK then
			lookAt(bot, nearest.Player)
			return
		elseif plan.Kind == "stands" and distance < TURNS_TO and now > (plan.Next or 0) then
			plan.Next = now + between(2, 4)
			Legs.Face(legs, nearest.Place)
			return
		end
	end
	if now < (plan.Next or 0) then
		return
	end
	plan.Next = now + between(1.2, 4)
	local roll = random:NextNumber()
	if roll < 0.55 then
		lookAt(bot, nil, nil, between(-0.9, 0.9))
	else
		lookAt(bot)
		if roll > 0.75 and plan.Kind == "stands" then
			legs.Towards = legs.Facing + between(0.5, 1.8) * (if roll > 0.87 then 1 else -1)
		end
	end
end

--- Whether somebody has stood in its place for a while. It is the one that makes room.
local function isCrowded(bot: Bot, sight: Sight, now: number): Person?
	local legs = bot.Legs :: Legs.Legs
	for _, person in sight.People do
		local offset = person.Place - legs.Place
		if (offset * FLAT).Magnitude < PERSONAL * legs.Scale and math.abs(offset.Y) < 4 then
			bot.CrowdedSince = bot.CrowdedSince or now
			return if now - (bot.CrowdedSince :: number) > PATIENCE then person else nil
		end
	end
	bot.CrowdedSince = nil
	return nil
end

--- Whether another bot stands in the same place. Only one of both is told, so that they don't both go.
local function hasTwin(bot: Bot, sight: Sight): boolean
	local legs = bot.Legs :: Legs.Legs
	for index = 1, Apart.Near(Legs.Grid, legs.Place.X, legs.Place.Z, TWINS * legs.Scale, around) do
		local other = sight.Bots[around[index]]
		if other and other.Id < bot.Id then
			local others = other.Legs
			if others and others.Mode == "stands" and math.abs(others.Place.Y - legs.Place.Y) < 3 then
				return true
			end
		end
	end
	return false
end

--- Goes a few steps away from somewhere, and looks back.
local function makeRoom(bot: Bot, from: Vector3)
	local legs = bot.Legs :: Legs.Legs
	bot.CrowdedSince = nil
	local out = (legs.Place - from) * FLAT
	local good, tight = Places.Around(legs.Place, 4, 8, legs.Scale, function(place)
		for _, other in legs.Others do
			if away(other, place) < 3.5 then
				return false
			end
		end
		return isUntaken(bot, place, 3) and canWalk(bot, place) == true
	end, if out.Magnitude > 0.1 then Legs.AngleOf(out) else nil, math.pi * 0.7)
	local spot = good or tight
	if spot then
		go(bot, spot, bot.Nature.Pace, function()
			rest(bot, between(1, 4))
			Legs.Face(legs, from)
		end)
	end
end

--- Sends it straight to a place, which may be another one all the time.
local function aim(bot: Bot, place: Vector3, pace: number)
	local legs = bot.Legs :: Legs.Legs
	local leg = legs.Route[legs.Index]
	if
		legs.Mode == "walks"
		and leg
		and legs.Index == #legs.Route
		and leg.How == "walk"
		and not leg.IsAside
	then
		if (leg.Place - place).Magnitude > 0.5 then
			legs.Nearest, legs.NearestAt = math.huge, os.clock()
		end
		leg.Place, leg.Spot, legs.Pace = place, nil, pace
	else
		Legs.Go(legs, { { Place = place, How = "walk" } }, pace)
	end
end

--- How fast it goes with so many studs left to somebody who goes at a speed. Each a little faster or slower than the others, so
--- that they don't walk like one.
local function paceTo(bot: Bot, studs: number, speed: number): number
	local wanted = math.max(7 + 1.5 * studs, speed + 1.5 * (studs - 2))
	return math.min(wanted * (0.94 + 0.12 * bot.Nature.Share), FASTEST)
end

--- Lets one that goes straight to its place keep to it while that moves. In every step.
function Mind.Trail(bot: Bot, sight: Sight)
	local plan, legs = bot.Plan, bot.Legs
	local pack = if plan.IsDirect then Pack.Get(plan.Person) else nil
	if not pack or not legs or legs.Mode ~= "walks" or legs.Index ~= #legs.Route then
		return
	end
	local x, z = Pack.PlaceOf(pack, bot.Id)
	if x then
		local place = Vector3.new(x, legs.Route[legs.Index].Place.Y, z)
		local person = findPerson(sight, plan.Person)
		aim(bot, place, paceTo(bot, away(place, legs.Place), if person then person.Speed.Magnitude else 0))
	end
end

--- Whether one that isn't at its place stays where it is all the same: it is nearly there, has gone a little too far because the
--- leader stopped, or is as near as it gets among others.
local function isNearEnough(bot: Bot, pack: Pack.Pack, goal: Vector3, isOwn: boolean, far: number): boolean
	local legs = bot.Legs :: Legs.Legs
	if
		far < STARTS + bot.Nature.Share * STARTS_MORE
		and (legs.Mode == "stands" or Legs.WayOf(legs.Facing):Dot((goal - legs.Place) * FLAT) < 0)
	then
		return true
	elseif isOwn then
		return false
	end
	return far < 5
		or far < Pack.RadiusOf(pack) + 6
			and Apart.Near(Legs.Grid, legs.Place.X, legs.Place.Z, 2.8 * legs.Scale, around) > 2
end

--- Goes to its own place next to somebody, and stays there while they stand.
local function keepPlace(bot: Bot, sight: Sight, now: number, person: Person, pack: Pack.Pack)
	local legs, plan = bot.Legs :: Legs.Legs, bot.Plan
	local goal, isOwn = Pack.GoalOf(pack, bot.Id)
	if now < (plan.NearUntil or 0) then
		goal, isOwn = pack.Leader, false
	end
	local feet = feetOf(legs)
	local far = away(goal, feet)
	local isLevel = math.abs(goal.Y - feet.Y) < FLOOR * legs.Scale + far * 0.3
	local isCalm = person.Speed.Magnitude < 2
	if isLevel and isNearEnough(bot, pack, goal, isOwn, far) and (legs.Mode == "stands" or isCalm) then
		if legs.Mode == "walks" then
			Legs.Stop(legs)
		end
		-- Whatever went wrong on the way here doesn't count any more.
		bot.Fails, bot.Misses = 0, 0
		if far < 1 or not (isCalm and isCrowded(bot, sight, now) or hasTwin(bot, sight)) then
			if isCalm and away(person.Place, feet) > 1 then
				Legs.Face(legs, person.Place)
			end
			look(bot, sight, now)
			return
		end
	end

	if legs.Mode == "stands" then
		legs.Lane, legs.Width = Pack.LaneOf(pack, bot.Id)
	end
	local left = if legs.Mode == "walks" and not plan.IsDirect
		then math.max(Legs.LengthOf(legs), far)
		else far
	local speed = person.Speed.Magnitude
	local pace = paceTo(bot, left, speed)
	legs.Pace = pace
	-- Its place may be about to go behind a wall. Then it takes the way around right now, and doesn't run into that first.
	local soon = if speed > 4 then Pack.Ahead(goal, person.Speed * LOOKS_AHEAD, legs.Scale) else nil
	if now >= (plan.LooksAt or 0) and not Legs.IsInLane(legs, goal) then
		local isStraight = isStraightTo(bot, goal, STRAIGHT_AFTER)
		if isStraight and soon then
			isStraight = isStraightTo(bot, soon, math.huge)
		end
		if isStraight == nil then
			-- Next time. It has a way or a place to go to.
			return
		end
		plan.LooksAt = now + LOOKS_AFTER * between(0.9, 1.1)
		plan.IsDirect = isStraight and isOwn
		if isStraight then
			if bot.Unask then
				bot.Unask()
				bot.Unask = nil
			end
			bot.Fails, bot.Misses = 0, 0
			plan.Goal = goal
			aim(bot, goal, pace)
			return
		end
	elseif plan.IsDirect then
		return
	end

	goal = soon or goal
	if bot.Unask or now < (plan.AsksAt or 0) then
		return
	elseif
		legs.Mode == "walks"
		and plan.Goal
		and (goal - plan.Goal).Magnitude < math.max(MOVED, left * MOVED_SHARE)
	then
		return
	end
	for _, step in ASKS do
		if left < step[1] then
			plan.AsksAt = now + step[2] * between(0.9, 1.1)
			break
		end
	end
	plan.Goal = goal
	ask(bot, goal, function(route, start)
		if bot.Plan ~= plan or plan.IsDirect then
			return
		elseif not route then
			countFail(bot)
			if isOwn then
				plan.NearUntil = os.clock() + ELSEWHERE
			end
			plan.Goal, plan.AsksAt = nil, os.clock() + between(0.3, 1)
		elseif take(bot, route, start, paceTo(bot, Joins.LengthOf(start, route, 1), speed)) then
			bot.Misses = 0
		else
			-- It asks again from where it is by then, and waits for that if this goes on.
			bot.Misses += 1
			plan.Goal, plan.AsksAt = nil, 0
			if bot.Misses >= MISSES and legs.Mode == "walks" then
				Legs.Stop(legs)
			end
		end
	end)
end

--- Keeps next to somebody.
local function keepUp(bot: Bot, sight: Sight, now: number)
	local legs, plan = bot.Legs :: Legs.Legs, bot.Plan
	local person, pack = findPerson(sight, plan.Person), Pack.Get(plan.Person)
	if not person or not pack then
		if bot.Behavior == "follow" then
			-- They are dead, on their way back or can't be seen.
			if legs.Mode == "walks" then
				Legs.Stop(legs)
			end
			look(bot, sight, now)
		else
			rest(bot, between(1, 3))
		end
		return
	end
	plan.StandsSince = if person.Speed.Magnitude < 2 then plan.StandsSince or now else nil
	if bot.Behavior ~= "follow" and plan.StandsSince and now - plan.StandsSince > WAITS then
		rest(bot, between(0.5, 2))
		return
	end
	keepPlace(bot, sight, now, person, pack)
end

--- Whether it can't get anywhere by itself any more, or not to whom it follows, and has to be put somewhere else.
function Mind.IsTrapped(bot: Bot, sight: Sight): boolean
	local legs = bot.Legs
	if not legs or not Legs.IsFree(legs) then
		return false
	end
	if bot.Behavior == "follow" then
		local person = findPerson(sight, bot.Leader)
		return person ~= nil
			and (
				(person.Place - legs.Place).Magnitude > LEFT_BEHIND
				or (bot.Fails > 3 and os.clock() - bot.FailsSince > 8)
			)
	end
	return bot.Behavior == "wander" and bot.Fails > 5 and os.clock() - bot.FailsSince > TRAPPED
end

--- News of its legs: "arrived" or "stuck".
function Mind.Hear(bot: Bot, news: string)
	local plan, legs = bot.Plan, bot.Legs :: Legs.Legs
	if news == "arrived" then
		bot.WalkedAt = os.clock()
		if plan.Kind == "goes" and plan.Then then
			plan.Then()
		elseif plan.Kind == "goes" or plan.Kind == "leaves" then
			rest(bot, between(0.5, 2))
		end
		return
	end
	-- Something is in the way that wasn't there when the way was found, or that Roblox doesn't know of.
	local isPerson = false
	for _, other in legs.Others do
		isPerson = isPerson or away(other, legs.Place) < 3.5
	end
	isPerson = isPerson or Apart.Near(Legs.Grid, legs.Place.X, legs.Place.Z, 3, around) > 1
	if not isPerson then
		Mind.Avoid(
			bot,
			legs.Place - Vector3.new(0, legs.Foot, 0) + Legs.WayOf(legs.Facing) * 2,
			STUCK_ROOM,
			STUCK_SECONDS
		)
	end
	local retries = plan.Retries or 0
	if plan.Kind == "goes" and plan.Goal and retries < 1 then
		-- The same place, another way. Past somebody who doesn't move it goes the second time, since it touches nobody.
		plan.Retries = retries + 1
		if isPerson then
			legs.ThroughUntil = os.clock() + 2.5
		end
		go(bot, plan.Goal, plan.Pace or bot.Nature.Pace, nil, plan)
	elseif plan.Kind == "escorts" then
		plan.Goal, plan.IsDirect = nil, false
		plan.AsksAt = os.clock() + 0.3
		legs.ThroughUntil = os.clock() + 2
		countFail(bot)
	else
		-- Somewhere else, and not that way again.
		bot.Heading += math.pi
		fail(bot)
	end
end

--- Thinks once. Only for a bot that nothing else has.
function Mind.Think(bot: Bot, sight: Sight, now: number)
	local legs, plan = bot.Legs :: Legs.Legs, bot.Plan
	if legs.Mode ~= "stands" and legs.Mode ~= "walks" then
		return
	end

	local danger = Dangers.Find(legs.Place, SAFETY)
	if danger and plan.Kind ~= "sits" and plan.Kind ~= "leaves" then
		if plan.Kind ~= "flees" or ((legs.Mode == "stands" or not plan.Goal) and now > (plan.Next or 0)) then
			local hasLooked = flee(bot, sight, danger)
			bot.Plan.Next = if hasLooked then now + 1 else now
		end
		return
	end

	local wonder = Wonders.Find(bot.Nature.Share)
	if
		wonder
		and (plan.Kind == "stands" or plan.Kind == "goes" or plan.Kind == "greets" or plan.Kind == "talks")
	then
		begin(bot, { Kind = "gazes", Until = math.huge })
		Legs.Stop(legs)
	elseif plan.Kind == "gazes" and not wonder then
		rest(bot, between(0.5, 3))
	end
	plan = bot.Plan

	local kind = plan.Kind
	if kind == "gazes" then
		Legs.Face(legs, legs.Place + (wonder :: Vector3) * 100)
	elseif kind == "sits" then
		local seat = plan.Seat :: Seat
		local isWanted = danger ~= nil or not Places.IsFreeSeat(seat)
		for _, person in sight.People do
			-- They may want to sit down here.
			isWanted = isWanted or (person.Place - seat.Position).Magnitude < 4
		end
		if isWanted or now > plan.Until then
			leaveSeat(bot)
		else
			look(bot, sight, now)
		end
		return
	elseif kind == "leaves" then
		if now > plan.Until then
			rest(bot, between(0.5, 2))
		end
		return
	elseif kind == "goes" then
		if now > plan.Until then
			fail(bot)
		elseif plan.Asked and legs.Mode == "stands" then
			-- It looks where it wants to go.
			Legs.Face(legs, plan.Goal :: Vector3)
		elseif legs.Mode == "walks" then
			look(bot, sight, now)
		end
	elseif kind == "flees" then
		if now > plan.Until or not plan.Goal or (legs.Mode == "stands" and not plan.Asked) then
			-- It looks back at what that was.
			rest(bot, between(1.5, 3))
			legs.Towards = legs.Facing + math.pi
		end
		return
	elseif kind == "escorts" then
		if now > plan.Until then
			rest(bot, between(1, 3))
		else
			keepUp(bot, sight, now)
		end
		return
	elseif kind == "greets" then
		local closest = isCrowded(bot, sight, now)
		if closest or hasTwin(bot, sight) then
			makeRoom(bot, if closest then closest.Place else legs.Place)
			return
		end
		local person = findPerson(sight, plan.Person)
		if person then
			Legs.Face(legs, person.Place)
		end
		if now > plan.Until or not person then
			if person and bot.Behavior == "wander" and random:NextNumber() < 0.35 * bot.Nature.Social then
				escort(bot, person.Player, between(10, 25))
			else
				rest(bot, between(0.8, 3))
			end
		end
		return
	elseif kind == "talks" then
		local other = plan.Other
		local others = if other and other.Plan.Kind == "talks" then other.Legs else nil
		if now > plan.Until or not others or away(others.Place, legs.Place) > TALK_ROOM + 4 then
			rest(bot, between(0.5, 3))
			return
		end
		Legs.Face(legs, others.Place)
		lookAt(bot, nil, other)
		if now > (plan.Next or 0) then
			plan.Next = now + between(3, 6)
			play(bot, TALK_GESTURES[random:NextInteger(1, #TALK_GESTURES)])
		end
	elseif kind == "dances" then
		if now > plan.Until then
			rest(bot, between(1, 3))
		end
	else
		look(bot, sight, now)
	end

	-- Everybody who stands makes room, and greets who comes near.
	if legs.Mode == "stands" and kind ~= "goes" then
		local person = isCrowded(bot, sight, now)
		if person or hasTwin(bot, sight) then
			makeRoom(bot, if person then person.Place else legs.Place)
			return
		end
	end
	if kind == "stands" or kind == "goes" then
		for _, person in sight.People do
			if
				(person.Place - legs.Place).Magnitude < NOTICES - 2
				and now - (bot.Greeted[person.Player.UserId] or -math.huge) > GREETS_AGAIN
				and legs.Mode ~= "jumps"
				and not isNarrow(legs)
			then
				if random:NextNumber() > NOTICES_AT_ONCE then
					break
				elseif
					countGreeters(bot, sight, person.Place) < GREETERS
					and random:NextNumber() < 0.3 + 0.7 * bot.Nature.Social
				then
					greet(bot, person)
					return
				end
				-- Not in the mood.
				bot.Greeted[person.Player.UserId] = now - GREETS_AGAIN * 0.7
			end
		end
	end
	if kind == "stands" then
		if bot.Behavior == "follow" and bot.Leader then
			escort(bot, bot.Leader, math.huge)
		elseif now > plan.Until then
			decide(bot, sight)
		elseif not plan.IsClear and bot.Behavior == "wander" then
			plan.IsClear = true
			if isNarrow(legs) then
				-- Nobody has to squeeze past it in a door.
				plan.Until = math.min(plan.Until, now + 0.5)
			end
		end
	end
end

--- What everybody who walks gets to know: whom to go around.
function Mind.SeeOthers(bot: Bot, sight: Sight)
	local legs = bot.Legs :: Legs.Legs
	table.clear(legs.Others)
	for _, person in sight.People do
		if (person.Place - legs.Place).Magnitude < 12 then
			table.insert(legs.Others, person.Place)
		end
	end
end

--- Where it looks, in radians to the side of where it faces and up. Whoever can't be seen any more isn't looked at from that
--- moment on, or its eyes would tell where they are. What is behind it isn't followed.
function Mind.Gaze(bot: Bot, sight: Sight): (number, number)
	local target: Vector3? = nil
	local legs = bot.Legs :: Legs.Legs
	local wonder = if bot.Plan.Kind == "gazes" then Wonders.Find(bot.Nature.Share) else nil
	if wonder then
		target = legs.Place + wonder * 1000
	elseif bot.Watches then
		local person = findPerson(sight, bot.Watches)
		if not person then
			bot.Watches = nil
			return 0, 0
		end
		target = person.Eyes
	elseif bot.WatchesBot then
		local others = bot.WatchesBot.Legs
		target = if others then others.Place + Vector3.new(0, 1.5 * others.Scale, 0) else nil
	elseif bot.Aside then
		return bot.Aside, 0
	end
	if not target then
		return 0, 0
	end
	local offset = target - legs.Place - Vector3.new(0, 1.5 * legs.Scale, 0)
	local flat = math.sqrt(offset.X * offset.X + offset.Z * offset.Z)
	if flat < 0.05 then
		return 0, 0
	end
	local yaw = (math.atan2(-offset.X, -offset.Z) - legs.Facing + math.pi) % (2 * math.pi) - math.pi
	if math.abs(yaw) > BEHIND then
		return 0, 0
	end
	return math.clamp(yaw, -HordeWire.MOST_YAW, HordeWire.MOST_YAW),
		math.clamp(math.atan2(offset.Y, flat), -HordeWire.MOST_PITCH, HordeWire.MOST_PITCH)
end

--- For whoever thinks for a troop: whether it can walk straight to a place, or nil when nobody can find out right now; asking for a way
--- there, and taking it; walking straight there while that may move; and a gesture for some seconds.
Mind.IsStraightTo, Mind.Ask, Mind.Take, Mind.Aim = isStraightTo, ask, take, aim
function Mind.Play(bot: Bot, name: string, seconds: number)
	bot.Gesture, bot.GestureUntil = name, os.clock() + seconds
end

--- Forgets all seats and goals, for when the last bot is gone.
function Mind.Clear()
	table.clear(taken)
	goals = Apart.new()
end

function Mind.NewNature(index: number): Nature
	return {
		Pace = between(7, 11),
		Calm = between(0.6, 1.3),
		Social = between(0.35, 1),
		Share = index * 0.618034 % 1,
	}
end

return Mind
