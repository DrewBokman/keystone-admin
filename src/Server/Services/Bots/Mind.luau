--!strict
--[[
	What a bot does next. It thinks a few times a second and has one plan at a time:

		"stands"   looks around for a while, and then thinks of something
		"goes"     is on its way somewhere, or waits for one to be found. What it does there comes with it
		"escorts"  keeps next to somebody
		"greets"   turns to somebody and waves
		"talks"    stands together with another bot
		"sits", "leaves" (its seat), "dances", "flees"

	Every bot has a nature of its own, drawn once, so that they don't all do the same. Whoever can't be seen doesn't exist for
	them: nobody may find out from a bot where somebody invisible is.
]]

local Server = script.Parent.Parent.Parent
local Dangers = require(Server.Services.Dangers)
local Legs = require(script.Parent.Legs)
local Places = require(script.Parent.Places)
local Poses = require(script.Parent.Poses)
local Routes = require(script.Parent.Routes)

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
	--- For "escorts": until when it goes on although it is near enough, because another bot stands there.
	ShiftsUntil: number?,
	--- And to which side of them it goes then, as an angle.
	ShiftsTo: number?,
	--- For "escorts": since when whom it is about has been standing.
	StandsSince: number?,
}

export type Nature = {
	--- Studs per second at which it likes to walk.
	Pace: number,
	--- How long it stands around, as a factor.
	Calm: number,
	--- How much it cares about others, from 0 to 1.
	Social: number,
	--- The angle at which it walks next to somebody.
	Side: number,
}

--- A bot, as far as thinking needs it. The rest is in Bots.
export type Bot = {
	Behavior: Behavior,
	--- Whom it follows, if that is what it does.
	Leader: Player?,
	--- Where it stays, if that is what it does, and which way it faces there.
	Home: Vector3,
	HomeFacing: number,
	Nature: Nature,
	Legs: Legs.Legs?,
	Poses: Poses.Poses?,
	Plan: Plan,
	--- From when on it may look for a seat again. Whoever gets up has sat enough for a while.
	SitsAgainAt: number?,
	--- Takes back the request for a way.
	Unask: (() -> ())?,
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
	--- Whom its head follows.
	Watches: Player?,
	--- Since when somebody has been too close to it.
	CrowdedSince: number?,
	--- When it looks for a shorter way again, while it walks.
	CutsAt: number?,
}

--- What a thought can see: everybody who stands in the world, and the bots.
export type Sight = { People: { Person }, Bots: { Bot } }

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
--- Studs between those who talk, and between somebody and a bot that walks with them.
local TALK_ROOM, WALK_ROOM = 4.5, 6
--- How far to each side those who walk with somebody spread out behind them, in radians.
local FAN = 1.1
--- Studs that it looks ahead for a straight way, places on a way that it may leave out at once, and seconds between tries.
local STRAIGHT, CUTS, CUT_SECONDS = 70, 10, 0.5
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
local TALK_GESTURES = { "point", "laugh", "point", "cheer" }
local DANCES = { "dance", "dance2", "dance3" }

local random = Random.new()

--- Seats that a bot sits on or goes to.
local taken: { [Seat]: Bot } = {}

local function away(a: Vector3, b: Vector3): number
	return ((a - b) * FLAT).Magnitude
end

local function between(least: number, most: number): number
	return random:NextNumber(least, most)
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
	if bot.Poses then
		Poses.EndGesture(bot.Poses)
	end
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

--- Whether it can walk straight to a place on the ground, and nothing that it keeps away from is on the way.
local function isStraightTo(bot: Bot, place: Vector3): boolean
	local legs = bot.Legs :: Legs.Legs
	return away(place, legs.Place) < STRAIGHT
		and Places.IsStraight(legs.Place, place, legs.Foot, legs.Scale)
		and not isAvoided(bot, legs.Place:Lerp(place, 0.5))
end

--- Leaves out what it doesn't have to walk to, from one place of a way on. A way begins where the bot was when it asked for
--- it, so without this it would turn around first, and Roblox's ways have corners where there is nothing to go around.
local function cut(bot: Bot, route: { Routes.Leg }, first: number): { Routes.Leg }?
	for index = math.min(#route, first + CUTS), first, -1 do
		if route[index].How == "walk" and isStraightTo(bot, route[index].Place) then
			return table.move(route, index, #route, 1, {})
		end
	end
	return nil
end

--- Sends it to a place on the ground. What comes there is done when it has arrived.
local function go(bot: Bot, goal: Vector3, pace: number, afterwards: (() -> ())?, base: Plan?): boolean
	local legs = bot.Legs :: Legs.Legs
	local plan = base
		or begin(bot, { Kind = "goes", Until = os.clock() + 60, Goal = goal, Pace = pace, Then = afterwards })
	plan.Goal, plan.Pace = goal, pace
	local ahead = goal - legs.Place
	if (ahead * FLAT).Magnitude > 3 then
		bot.Heading = Legs.AngleOf(ahead)
	end
	if isStraightTo(bot, goal) then
		if bot.Unask then
			bot.Unask()
			bot.Unask = nil
		end
		plan.Asked = false
		Legs.Go(legs, { { Place = goal, How = "walk" } }, pace)
		return true
	end
	if bot.Unask then
		bot.Unask()
	end
	plan.Asked = true
	bot.Unask = Routes.Ask(legs.Place, goal, legs.Scale, function(place)
		return isAvoided(bot, place)
	end, function(route)
		bot.Unask = nil
		if bot.Plan ~= plan or bot.Legs ~= legs then
			return
		end
		plan.Asked = false
		-- In the middle of a jump or a climb a way from somewhere else is of no use. It asks again.
		if route and Legs.IsFree(legs) then
			Legs.Go(legs, cut(bot, route, 1) or route, plan.Pace or pace)
		elseif plan.Kind == "goes" then
			fail(bot)
		elseif route then
			plan.Next = os.clock() + 0.3
		else
			countFail(bot)
			plan.Next = os.clock() + between(1, 2)
		end
	end)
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
		for _, other in sight.Bots do
			local where = if other ~= bot and other.Legs then other.Plan.Goal or other.Legs.Place else nil
			if where and away(where, spot) < 5 then
				return false
			end
		end
		return true
	end
	if bot.Fails >= 2 then
		-- Nothing is known about ways, so it takes what it sees.
		for _ = 1, 4 do
			local spot, tight = Places.Around(legs.Place, 6, 22, legs.Scale, function(place)
				return accept(place) and Places.IsStraight(legs.Place, place, legs.Foot, legs.Scale)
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
	begin(bot, { Kind = "escorts", Until = os.clock() + seconds, Person = player })
end

--- How many greet anybody right now around a place. A whole crowd that waves at once isn't what people do.
local function countGreeters(sight: Sight, place: Vector3): number
	local count = 0
	for _, other in sight.Bots do
		if other.Plan.Kind == "greets" and other.Legs and away(other.Legs.Place, place) < NOTICES * 2 then
			count += 1
		end
	end
	return count
end

local function greet(bot: Bot, person: Person)
	local legs, poses = bot.Legs :: Legs.Legs, bot.Poses :: Poses.Poses
	bot.Greeted[person.Player.UserId] = os.clock()
	begin(bot, { Kind = "greets", Until = os.clock() + between(2.2, 3.2), Person = person.Player })
	Legs.Stop(legs)
	Legs.Face(legs, person.Place)
	Poses.LookAt(poses, person.Head)
	bot.Watches = person.Player
	Poses.Play(
		poses,
		if random:NextNumber() < 0.8 then "wave" else GESTURES[random:NextInteger(1, #GESTURES)]
	)
end

--- Goes to another bot that stands around too, to stand together for a while.
local function meet(bot: Bot, sight: Sight): boolean
	local legs = bot.Legs :: Legs.Legs
	for _, other in sight.Bots do
		local others = other.Legs
		if
			other == bot
			or not others
			or other.Plan.Kind ~= "stands"
			or other.Behavior == "follow"
			or away(others.Place, legs.Place) > TALKS
			or Places.IsNarrow(others.Place, others.Scale)
		then
			continue
		end
		local toward = Legs.AngleOf(legs.Place - others.Place)
		local spot =
			Places.Around(others.Place, TALK_ROOM, TALK_ROOM + 0.5, legs.Scale, nil, toward, math.pi / 2)
		if not spot then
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
	local legs, poses = bot.Legs :: Legs.Legs, bot.Poses :: Poses.Poses
	local ends, name = os.clock() + between(6, 12), DANCES[random:NextInteger(1, #DANCES)]
	begin(bot, { Kind = "dances", Until = ends })
	Poses.LookAt(poses)
	Poses.Play(poses, name)
	-- It is catching.
	for _, other in sight.Bots do
		if
			other ~= bot
			and other.Legs
			and other.Poses
			and other.Plan.Kind == "stands"
			and away(other.Legs.Place, legs.Place) < 14
			and random:NextNumber() < 0.5
		then
			begin(other, { Kind = "dances", Until = ends + between(-1.5, 1.5) })
			Legs.Face(other.Legs, legs.Place)
			Poses.LookAt(other.Poses)
			Poses.Play(other.Poses, name)
		end
	end
end

--- Runs away from something that goes off.
local function flee(bot: Bot, danger: Dangers.Danger)
	local legs = bot.Legs :: Legs.Legs
	local out = (legs.Place - danger.Place) * FLAT
	local heading = if out.Magnitude > 0.5 then Legs.AngleOf(out) else between(0, 2 * math.pi)
	local plan = begin(bot, { Kind = "flees", Until = os.clock() + between(2.5, 4) })
	if bot.Poses then
		Poses.LookAt(bot.Poses)
	end
	-- What is straight ahead is good enough, and quicker.
	for _, studs in { 45, 30, 18, 9 } do
		local good, tight = Places.Around(legs.Place, studs * 0.8, studs, legs.Scale, function(place)
			return (place - danger.Place).Magnitude > (legs.Place - danger.Place).Magnitude + 3
				and Places.IsStraight(legs.Place, place, legs.Foot, legs.Scale)
		end, heading, math.pi * 0.45)
		local spot = good or tight
		if spot then
			plan.Goal = spot
			Legs.Go(legs, { { Place = spot, How = "walk" } }, HURRY + between(-1, 2))
			return
		end
	end
	local good, tight = Places.Around(legs.Place, 15, 45, legs.Scale, nil, heading, math.pi * 0.6)
	local spot = good or tight
	if spot then
		go(bot, spot, HURRY, nil, plan)
	end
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
	local legs, poses, plan = bot.Legs :: Legs.Legs, bot.Poses :: Poses.Poses, bot.Plan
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
			Poses.LookAt(poses, nearest.Head)
			bot.Watches = nearest.Player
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
		Poses.LookAt(poses, nil, between(-0.9, 0.9))
	else
		Poses.LookAt(poses)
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
	for _, other in sight.Bots do
		if other == bot then
			return false
		end
		local others = other.Legs
		if
			others
			and others.Mode == "stands"
			and (others.Place - legs.Place).Magnitude < TWINS * legs.Scale
		then
			return true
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
		return Places.IsStraight(legs.Place, place, legs.Foot, legs.Scale)
	end, if out.Magnitude > 0.1 then Legs.AngleOf(out) else nil, math.pi * 0.7)
	local spot = good or tight
	if spot then
		go(bot, spot, bot.Nature.Pace, function()
			rest(bot, between(1, 4))
			Legs.Face(legs, from)
		end)
	end
end

--- Whether it is on the same floor as somebody, or right below them while they jump or fly.
local function isLevel(legs: Legs.Legs, person: Person): boolean
	if math.abs(person.Place.Y - legs.Place.Y) < FLOOR * legs.Scale then
		return true
	end
	local ground = Places.Below(person.Place, 100)
	return not ground or math.abs(ground.Position.Y + legs.Foot - legs.Place.Y) < FLOOR * legs.Scale
end

--- Keeps next to somebody.
local function keepUp(bot: Bot, sight: Sight, now: number)
	local legs, plan = bot.Legs :: Legs.Legs, bot.Plan
	local person = findPerson(sight, plan.Person)
	if not person then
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
	local speed = person.Speed.Magnitude
	plan.StandsSince = if speed < 2 then plan.StandsSince or now else nil
	if bot.Behavior ~= "follow" and plan.StandsSince and now - plan.StandsSince > WAITS then
		rest(bot, between(0.5, 2))
		return
	end
	local far = away(person.Place, legs.Place)
	-- Each on its own side: behind somebody who walks, and otherwise where it comes from, so that it never has to go past them.
	local back = if speed > 2 then -person.Speed else (legs.Place - person.Place) * FLAT
	local side = (bot.Nature.Side % (2 * math.pi)) / math.pi - 1
	local angle = Legs.AngleOf(back) + side * (if speed > 2 then FAN else FAN / 3)
	if legs.Mode == "stands" and speed < 2 and hasTwin(bot, sight) then
		plan.ShiftsTo = Legs.AngleOf(back) + between(0.7, 1.4) * (if side < 0 then -1 else 1)
		plan.ShiftsUntil = now + 1.2
	end
	local shifts = speed < 2 and now < (plan.ShiftsUntil or 0)
	if shifts and plan.ShiftsTo then
		angle = plan.ShiftsTo
	end
	local spot = person.Place + Legs.WayOf(angle) * WALK_ROOM * legs.Scale + person.Speed * 0.35
	local isNear = far < WALK_ROOM * legs.Scale + 8 and isLevel(legs, person)
	if isNear then
		-- Whatever went wrong on the way here doesn't count any more.
		bot.Fails = 0
	end
	local isThere = isNear and far < WALK_ROOM * legs.Scale + 3.5 and far > 3
	if isThere and speed < 2 and not shifts then
		if legs.Mode == "walks" then
			Legs.Stop(legs)
		end
		if legs.Mode == "stands" then
			Legs.Face(legs, person.Place)
			look(bot, sight, now)
		end
		return
	end
	if speed > 2 and far < 16 and (spot - legs.Place):Dot(person.Speed) < 0 then
		-- They come past it in a moment, so it waits instead of going back.
		if legs.Mode == "walks" then
			Legs.Stop(legs)
		end
		if legs.Mode == "stands" then
			look(bot, sight, now)
		end
		return
	end
	local pace = if far > 16
		then math.max(HURRY, math.min(speed + 5, FASTEST))
		else math.clamp(speed + (far - WALK_ROOM) * 0.8, 6, FASTEST)
	legs.Pace, plan.Pace = pace, pace
	if plan.Asked or now < (plan.Next or 0) then
		return
	end
	if legs.Mode == "walks" and plan.Goal and away(plan.Goal, spot) < 3 + far * 0.15 then
		return
	end
	plan.Next = now + (if far > 30 then 0.8 else 0.4)
	local ground = Places.Below(spot + Vector3.new(0, 3, 0), 40)
	if ground and not isStraightTo(bot, ground.Position) then
		-- There may be something at its side only.
		local toward = (person.Place - legs.Place) * FLAT
		local near = if toward.Magnitude > WALK_ROOM
			then Places.Below(
				person.Place - toward.Unit * WALK_ROOM * 0.7 * legs.Scale + Vector3.new(0, 1, 0),
				40
			)
			else nil
		if near and isStraightTo(bot, near.Position) then
			ground = near
		end
	end
	if not ground or Places.IsBad(ground) or isAvoided(bot, ground.Position) then
		ground = Places.Below(person.Place + Vector3.new(0, 1, 0), 60)
	end
	if ground then
		go(bot, ground.Position, pace, nil, plan)
	end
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
		plan.Goal = nil
		plan.Next = os.clock() + 0.5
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
	local legs, poses, plan = bot.Legs :: Legs.Legs, bot.Poses :: Poses.Poses, bot.Plan
	if bot.Watches and not findPerson(sight, bot.Watches) then
		-- They can't be seen any more, and its eyes would tell where they are.
		bot.Watches = nil
		Poses.LookAt(poses)
	end
	if legs.Mode ~= "stands" and legs.Mode ~= "walks" then
		return
	end

	local danger = Dangers.Find(legs.Place, SAFETY)
	if danger and plan.Kind ~= "sits" and plan.Kind ~= "leaves" then
		if plan.Kind ~= "flees" or (legs.Mode == "stands" and now > (plan.Next or 0)) then
			flee(bot, danger)
			bot.Plan.Next = now + 1
		end
		return
	end

	if legs.Mode == "walks" and #legs.Route > legs.Index and now > (bot.CutsAt or 0) then
		bot.CutsAt = now + CUT_SECONDS
		local shorter = cut(bot, legs.Route, legs.Index + 1)
		if shorter then
			Legs.Go(legs, shorter, legs.Pace)
		end
	end

	local kind = plan.Kind
	if kind == "sits" then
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
		if now > plan.Until or (legs.Mode == "stands" and not plan.Asked) then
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
		local head = others.Copy.Parts.Character:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			Poses.LookAt(poses, head)
		end
		if now > (plan.Next or 0) then
			plan.Next = now + between(3, 6)
			Poses.Play(poses, TALK_GESTURES[random:NextInteger(1, #TALK_GESTURES)])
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
				and not Places.IsNarrow(legs.Place, legs.Scale)
			then
				if random:NextNumber() > NOTICES_AT_ONCE then
					break
				elseif
					countGreeters(sight, person.Place) < GREETERS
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
			if Places.IsNarrow(legs.Place, legs.Scale) then
				-- Nobody has to squeeze past it in a door.
				plan.Until = math.min(plan.Until, now + 0.5)
			end
		end
	end
end

--- What everybody who stands around gets to know: whom to go around.
function Mind.SeeOthers(bot: Bot, sight: Sight)
	local legs = bot.Legs :: Legs.Legs
	local others: { Vector3 } = {}
	for _, person in sight.People do
		if (person.Place - legs.Place).Magnitude < 12 then
			table.insert(others, person.Place)
		end
	end
	for _, other in sight.Bots do
		if other ~= bot and other.Legs and (other.Legs.Place - legs.Place).Magnitude < 12 then
			table.insert(others, other.Legs.Place)
		end
	end
	legs.Others = others
end

function Mind.NewNature(index: number): Nature
	return {
		Pace = between(7, 11),
		Calm = between(0.6, 1.3),
		Social = between(0.35, 1),
		-- The golden angle, so that any number of them spreads evenly.
		Side = index * 2.39996,
	}
end

return Mind
