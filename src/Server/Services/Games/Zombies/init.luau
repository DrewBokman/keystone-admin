--!strict
--[[
	Zombies. They come out of the ground around those who play and hunt them. Whoever is caught gets up as one of them and hunts the
	others. The last one alive wins, or everybody who is left when the time is over.

	The zombies are bots, see Bots.Muster: numbers here, drawn by each device. Next door are where they rise (Rise), what they do
	(Hunt), and how they climb on each other to get to somebody high up (Heap). In here is what counts: how many there are and how fast
	they are by now, who is caught, and what somebody becomes.

	There are more of them and they get faster the longer it takes, so that a round ends. Whoever stands where nobody gets to them
	finds that zombies do: they pile up below them, or rise on the same floor. When neither goes, they are told to move, and turn if
	they don't.

	Being caught hurts nobody and nobody loses anything by it, so god mode and force fields have nothing to protect from. Whoever dies
	for another reason comes back as a zombie, or dying would be a way to get away.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Blows = require(Server.Services.Blows)
local Bots = require(Server.Services.Bots)
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local GameTypes = require(Server.Parent.Shared.GameTypes)
local Heap = require(script.Heap)
local Hunt = require(script.Hunt)
local Mind = require(Server.Services.Bots.Mind)
local Permissions = require(Server.Permissions)
local Readings = require(Server.Services.Readings)
local Rise = require(script.Rise)
local Round = require(script.Parent.Round)
local Sounds = require(Server.Services.Sounds)
local Track = require(script.Parent.Track)
local Undead = require(Server.Services.Undead)

type Round = Round.Round
type Member = Round.Member
type Look = typeof(assert(Bots.MakeLook(nil, "", function() end)))

--- What a round of it knows, in Round.Notes.
type State = {
	Troop: Bots.Troop,
	Horde: Hunt.Horde,
	--- By whom they are.
	Preys: { [Member]: Hunt.Prey },
	--- The most that there are at once.
	Most: number,
	Looks: { Look },
	--- What shows how hurt they are.
	Feed: Blows.Feed,
	IsLooking: boolean,
	--- When each one was lost that hasn't been replaced.
	Lost: { number },
	--- How many have risen, and when the first one did.
	Risen: number,
	RiseAt: number,
	--- When different things are looked at again.
	ReachAt: number,
	WarnAt: number,
	GroanAt: number,
	--- How many of the living there were at most.
	Starters: number,
	IsDone: boolean,
}

--- Seconds to run before they are there, that rising takes, and that the first ones of them may take for all to come.
local READY, RISES, COMES = 10, 2.5, 3
--- The share of all zombies that begin, and the share of the time after which all are there.
local BEGINS, FULL_AFTER = 0.4, 0.6
--- How fast they are for somebody who walks at the usual speed, at first and in the end, in studs per second.
local SLOW, FAST = 9.5, 17.8
--- Studs from which they notice somebody, at first and in the end.
local SENSES, SENSES_ALL = 85, 500
--- Seconds after which one that was defeated is replaced.
local BACK_AFTER = 7
--- The most that rise in one look, and seconds of work for that.
local AT_ONCE, WORK = 14, 0.003
--- How many different avatars they are made from.
local MOST_LOOKS = 8
--- Studs between the middles of a zombie and somebody that it touches, to the side and up and down, and for how long it has to, on top
--- of the ping of that person up to so much of it: on their own screen they are ahead of where the server sees them.
local REACH, REACH_UP, TOUCHES, MOST_PING = 3.2, 4, 0.35, 0.3
--- How fast a touch is forgotten, as a share of the time without one. Whoever gets away for a blink is still nearly caught.
local FORGETS = 0.5
--- Studs above the ground, on top of their legs, in which somebody only jumps. Zombies get hold of their feet then.
local JUMPS = 8
--- Seconds in which somebody who was caught falls and gets up, and after which they can catch others.
local GETS_UP, WAITS = 2.6, 3.5
--- Studs below somebody's feet in which there still is the floor that they stand on.
local STANDS = 0.8
--- Seconds of play in which somebody new is still one of the living, and those that have to be left for joining.
local EARLY, LATEST = 20, 30
--- Seconds without a way to somebody after which something is done about it, with and without zombies that looked for one in vain.
local NO_WAY, NOBODY_CAME, IN_VAIN = 4, 13, 3
--- Studs in which somebody is still in the same place, and seconds there without being touched after which there can be no way.
local SAME, ALONE = 10, 22
--- Studs that somebody gets away from a heap until it falls apart, and up or down. After so many of them there won't be another one.
local LEAVES, LEAVES_UP, MOST_HEAPS = 6, 4, 3
--- How many rise on the floor of somebody whom no other way leads to, how many more come after so many seconds while that person stays
--- up there, and the most of them. Seconds to move for somebody whom nothing gets to.
local NEXT_TO, MORE_AFTER, MOST_NEXT_TO, MOVE_SECONDS = 4, 6, 24, 15
--- Studs to the nearest zombie at which a heart beats faster and faster.
local DANGERS = { 38, 24, 14, 7 }
--- Studs of ground below somebody that count as standing, on top of their legs.
local HIGH = 6.5
--- Studs up or down that are still the same floor.
local LEVEL = 5
--- Seconds between two groans.
local LEAST_GROAN, MOST_GROAN = 1.6, 3.8
--- How many fall apart at the end. The others are just gone.
local CRUMBLES = 60

local random = Random.new()
local near: { Mind.Bot } = {}

local function stateOf(round: Round): State
	return round.Notes.Zombies
end

--- How much of the time is over, from 0 to 1.
local function progressOf(round: Round, now: number): number
	return if round.View.Phase == "play" then math.clamp((now - round.View.At) / round.Seconds, 0, 1) else 0
end

--- The zombies of a troop that could touch somebody, into near. Returns how many.
local function zombiesNear(state: State, place: Vector3, reach: number): number
	return Bots.Around(state.Troop, place, reach, near)
end

---------------------------------------------------------------------------------------------- the end

local function byTime(members: { Member }): { Member }
	table.sort(members, function(a: Member, b: Member): boolean
		local first, second = a.Row.Time or 0, b.Row.Time or 0
		return if first == second then a.Notes.Order < b.Notes.Order else first > second
	end)
	return members
end

local function clockOf(seconds: number): string
	return string.format("%d:%02d", seconds // 60, seconds % 60 // 1)
end

--- Ends it with who won and the best of each kind.
local function finish(round: Round, title: string, detail: string)
	local alive, caught = Round.With(round, "alive"), Round.With(round, "zombie")
	for _, member in alive do
		Round.Count(round, member, false)
		member.Row.Time = member.Row.Score
	end
	byTime(alive)
	byTime(caught)
	local honors: { GameTypes.Honor } = {}
	local function honor(label: string, member: Member?, value: string)
		if member then
			table.insert(honors, { Label = label, Name = member.Row.Name, Value = value })
		end
	end
	local last, second = alive[1], caught[1]
	if last and alive[2] then
		table.insert(
			honors,
			{ Label = "Survived", Name = Round.Names(alive), Value = clockOf(last.Row.Time or 0) }
		)
	elseif last then
		honor("Last alive", last, clockOf(last.Row.Time or 0))
	end
	if second then
		-- Somebody who came later can be the last one with fewer seconds than others had.
		local isLonger = not last or (second.Row.Time or 0) > (last.Row.Time or 0)
		honor(if isLonger then "Longest alive" else "Caught last", second, clockOf(second.Row.Time or 0))
	end
	local best: Member? = nil
	for _, member in caught do
		if member.Row.Score > (if best then best.Row.Score else 0) then
			best = member
		end
	end
	if best then
		honor("Most caught", best, tostring(best.Row.Score))
	end
	local all = table.move(caught, 1, #caught, #alive + 1, alive)
	for place, member in all do
		member.Row.Place = place
		Round.Touch(round, member)
	end
	Round.Finish(round, title, detail, all, honors)
end

local function finishIfOver(round: Round, isTimeUp: boolean)
	local state = stateOf(round)
	local alive = Round.With(round, "alive")
	if #alive == 0 then
		local caught = byTime(Round.With(round, "zombie"))
		finish(
			round,
			if #caught == 1 then "The zombies got you" else "The zombies win",
			if #caught > 1
				then `{caught[1].Row.Name} held out the longest.`
				elseif caught[1] then `You held out for {clockOf(caught[1].Row.Time or 0)}.`
				else "Nobody is left."
		)
	elseif #alive == 1 and state.Starters > 1 then
		local areThere = #Round.With(round, "zombie") > 0
		finish(
			round,
			`{alive[1].Row.Name} survives`,
			`The last one alive. Everybody else {if areThere then "was caught" else "has left"}.`
		)
	elseif isTimeUp then
		finish(
			round,
			if #alive == 1 then `{alive[1].Row.Name} survives` else "The living win",
			`{Round.Names(alive)} got through it.`
		)
	end
end

------------------------------------------------------------------------------------- who is what

local function makeAlive(round: Round, member: Member)
	Round.SetRole(round, member, "alive")
	member.Notes.TouchedFor = 0
	if round.View.Phase == "play" then
		Round.Count(round, member, true)
	end
	local state = stateOf(round)
	state.Starters = math.max(state.Starters, #Round.With(round, "alive"))
end

--- Ends that somebody is hunted.
local function release(state: State, member: Member)
	local prey = state.Preys[member]
	if prey then
		prey.IsGone, prey.Heap = true, nil
		state.Preys[member] = nil
		local index = table.find(state.Horde.Preys, prey)
		if index then
			table.remove(state.Horde.Preys, index)
		end
	end
end

--- Makes somebody a zombie who hunts the others. Falls is whether they still have to get up.
local function makeZombie(round: Round, member: Member, falls: boolean)
	release(stateOf(round), member)
	member.Row.Score, member.Row.Since = 0, nil
	member.Blocked = Round.Now() + WAITS
	member.Notes.GetsUpAt = if falls then Round.Now() + GETS_UP else nil
	Round.SetRole(round, member, "zombie")
	Round.Warn(member, 0)
	Round.SetFast(member, true)
	Undead.Turn(member.Player, member.Player.UserId % 4)
end

--- What being caught does. Without By it was a bot, and Why is for whoever wasn't touched by anybody.
local function catch(round: Round, by: Member?, target: Member, why: string?)
	Round.Count(round, target, false)
	target.Row.Time = target.Row.Score
	if target.Parts then
		Sounds.At("ZombieGroan", target.Parts.Root.Position)
	end
	makeZombie(round, target, true)
	Round.Call(target, "bad", "You're a zombie!", why or "Get up and catch the others.")
	if by then
		by.Row.Score += 1
		Round.Touch(round, by)
		Round.Call(by, "good", `Caught {target.Row.Name}!`)
	end
	local left = #Round.With(round, "alive")
	Round.Note(
		round,
		if by
			then `{by.Row.Name} caught {target.Row.Name}. {left} left`
			elseif why then `{target.Row.Name} is a zombie now. {left} left`
			else `The zombies caught {target.Row.Name}. {left} left`
	)
	Round.Send(round, true)
	finishIfOver(round, false)
end

------------------------------------------------------------------------------------- the horde

--- Makes what they look like: those who play, in undead, and somebody in plain clothes when no avatar comes. Yields.
local function makeLooks(round: Round, state: State)
	local members = Round.All(round)
	for index = #members, 2, -1 do
		local other = random:NextInteger(1, index)
		members[index], members[other] = members[other], members[index]
	end
	local function add(player: Player?, seed: number)
		if state.IsDone or #state.Looks >= MOST_LOOKS then
			return
		elseif player and Effects.Has(player, "Invisible") then
			return
		end
		local look = Bots.MakeLook(player, "undead", function(parts)
			Undead.Dress(parts, seed)
		end)
		if look and state.IsDone then
			Bots.ReleaseLook(look)
		elseif look then
			table.insert(state.Looks, look)
			state.Feed.Add(look)
		end
	end
	for index, member in members do
		add(member.Player, index)
	end
	-- With few people each comes in more than one tone, and there is always somebody else.
	add(nil, 1)
	for index, member in members do
		if #state.Looks < 5 then
			add(member.Player, index + 1)
		end
	end
	state.IsLooking = false
end

local function newTroop(state: () -> State, host: Player?): Bots.Troop
	return {
		Name = "a zombie",
		Doing = "Hunting",
		MakerId = if host then host.UserId else 0,
		Maker = if host then host.DisplayName else "A game",
		Level = if host then Permissions.GetRole(host).Level else 0,
		IsOver = false,
		Count = 0,
		Think = function(bot, now)
			local horde = state().Horde
			if Hunt.IsLost(horde, bot, bot.Own) then
				Bots.Discharge(bot)
			else
				Hunt.Think(horde, bot, bot.Own, now)
			end
		end,
		Step = function(bot, now, delta)
			return Hunt.Step(state().Horde, bot, bot.Own, now, delta)
		end,
		Hurt = function(bot, damage, left)
			state().Feed.Note(bot, damage, left)
		end,
		Hear = function(bot, news)
			Hunt.Hear(bot, bot.Own, news)
			if news == "gone" then
				table.insert(state().Lost, os.clock())
			end
		end,
	}
end

--- Lets one rise. Returns false when there is no room for it.
local function enlist(state: State, spot: Vector3, toward: Vector3): boolean
	local look = state.Looks[random:NextInteger(1, #state.Looks)]
	local rises = RISES * random:NextNumber(0.95, 1.05)
	local bot = Bots.Enlist(state.Troop, look, spot, toward, "cheer", rises)
	if not bot then
		return false
	end
	bot.Own = Hunt.NewOwn(os.clock(), rises)
	state.Risen += 1
	return true
end

--- Lets as many rise as there should be by now.
local function grow(round: Round, state: State, now: number)
	local clock = os.clock()
	while state.Lost[1] and clock - state.Lost[1] > BACK_AFTER do
		table.remove(state.Lost, 1)
	end
	if #state.Looks == 0 or state.Troop.IsOver or now < state.RiseAt then
		return
	end
	local share = BEGINS + (1 - BEGINS) * math.min(progressOf(round, now) / FULL_AFTER, 1)
	-- The first ones don't all come in the same moment.
	local began = math.clamp((now - state.RiseAt) / COMES, 0.05, 1)
	local wanted = math.ceil(state.Most * share * began) - state.Troop.Count - #state.Lost
	if wanted <= 0 or Bots.Room() == 0 then
		return
	end
	local people: { Rise.Person } = {}
	for _, member in Round.With(round, "alive") do
		if member.Parts then
			table.insert(
				people,
				{ Place = member.Parts.Root.Position, Looks = member.Parts.Root.CFrame.LookVector }
			)
		end
	end
	for _ = 1, math.min(wanted, AT_ONCE) do
		if not Bots.LendRays() or os.clock() - clock > WORK then
			break
		end
		local spot, toward = Rise.Find(people, round.View.Middle, round.View.Radius)
		if spot and toward and not enlist(state, spot, toward) then
			break
		end
	end
end

--- Where the living are, for those who hunt them.
local function watch(round: Round, state: State, now: number)
	local horde = state.Horde
	local progress = progressOf(round, now)
	horde.Pace = SLOW + (FAST - SLOW) * progress
	horde.Senses = SENSES + (SENSES_ALL - SENSES) * progress
	horde.Count = state.Troop.Count
	for _, member in Round.With(round, "alive") do
		local parts = member.Parts
		if not parts then
			release(state, member)
			continue
		end
		local place, velocity = parts.Root.Position, parts.Root.AssemblyLinearVelocity
		local foot = 3 * parts.Character:GetScale()
		local below = Workspace:Raycast(place, Vector3.new(0, -60, 0), Readings.SolidParams())
		local prey: Hunt.Prey = state.Preys[member]
			or {
				Place = place,
				Feet = place,
				IsHigh = false,
				Moves = Vector3.zero,
				Quick = 1,
				Hunters = 0,
				Mark = place,
				MarkAt = os.clock(),
				WayAt = os.clock(),
				Misses = 0,
				FeelsAt = 0,
				Heap = nil,
				HeapsLeft = 0,
				IsGone = false,
			}
		if not state.Preys[member] then
			state.Preys[member] = prey
			table.insert(horde.Preys, prey)
		end
		prey.Place = place
		if round.View.Phase ~= "play" then
			-- Nobody had the time to come yet.
			prey.WayAt, prey.MarkAt = os.clock(), os.clock()
		end
		if (place - prey.Mark).Magnitude > SAME or (member.Notes.TouchedFor or 0) > 0 then
			prey.Mark, prey.MarkAt = place, os.clock()
		end
		prey.Feet = if below then below.Position else place - Vector3.new(0, foot, 0)
		prey.IsHigh = below == nil or below.Distance > foot + HIGH
		-- Whoever says that they are faster than anybody is doesn't lead zombies astray.
		local moves = Vector3.new(velocity.X, 0, velocity.Z)
		prey.Moves = if moves.Magnitude < 60 then moves else Vector3.zero
		prey.Quick = math.clamp(parts.Humanoid.WalkSpeed / 16, 0.6, 2)
	end
	for member in state.Preys do
		if member.Row.Role ~= "alive" or round.Members[member.Player] ~= member then
			release(state, member)
		end
	end
end

--- Lets a few rise on the same floor as somebody. Returns how many.
local function riseNextTo(state: State, prey: Hunt.Prey, feet: Vector3): number
	local count = 0
	for _ = 1, NEXT_TO do
		local spot = if #state.Looks > 0 then Rise.FindNextTo(feet) else nil
		if spot and enlist(state, spot, prey.Place) then
			count += 1
		end
	end
	return count
end

--- Sees to those whom no way leads to.
local function reachOut(round: Round, state: State, member: Member, prey: Hunt.Prey)
	local parts = member.Parts
	if not parts then
		return
	end
	local clock = os.clock()
	local feet = prey.Place - Vector3.new(0, 3 * parts.Character:GetScale(), 0)
	local heap = prey.Heap
	local notes = member.Notes
	if heap then
		local way = feet - heap.At
		if math.abs(way.Y) > LEAVES_UP or Vector3.new(way.X, 0, way.Z).Magnitude > LEAVES then
			-- That there is no way to them is as true as before.
			prey.Heap = nil
			prey.HeapsLeft += 1
			notes.ReachesAt = clock + 1
		end
		return
	end
	local floor = notes.Floor :: { Y: number, At: number, Count: number }?
	if floor and math.abs(feet.Y - floor.Y) > LEVEL then
		notes.Floor = nil
	elseif floor and clock - floor.At > MORE_AFTER and floor.Count < MOST_NEXT_TO and Bots.LendRays() then
		-- The few that are up there would have to do for all of the horde.
		floor.At = clock
		floor.Count += riseNextTo(state, prey, feet)
	end
	local since = clock - prey.WayAt
	-- Whatever Roblox and rays say about ways: when nobody has come all this time, there is none.
	local isAlone = clock - prey.MarkAt > ALONE
	local isCutOff = since >= NO_WAY and (prey.Misses >= IN_VAIN or since >= NOBODY_CAME)
	if state.Troop.Count == 0 or not (isAlone or isCutOff) then
		notes.WarnedAt = nil
		return
	elseif notes.WarnedAt and clock - notes.WarnedAt > MOVE_SECONDS then
		notes.WarnedAt = nil
		catch(round, nil, member, "You stood where no zombie could get to you.")
		return
	elseif not Bots.LendRays() or clock < (notes.ReachesAt or 0) then
		return
	end
	notes.ReachesAt = clock + 2
	-- Whoever runs away from one heap after the other has room to do that, and so have zombies.
	local isRestless = prey.HeapsLeft > 0
	local count = if isRestless then riseNextTo(state, prey, feet) else 0
	if count == 0 and prey.HeapsLeft < MOST_HEAPS then
		local found, isSure = Heap.Find(feet, state.Troop.Count)
		if found then
			prey.Heap, notes.WarnedAt = found, nil
			return
		elseif not isSure then
			notes.ReachesAt = clock
			return
		end
	end
	if count == 0 and not isRestless then
		count = riseNextTo(state, prey, feet)
	end
	if count > 0 then
		-- They need a moment to get up.
		prey.WayAt, prey.MarkAt, prey.Misses, prey.HeapsLeft = clock, clock, 0, 0
		notes.Floor, notes.WarnedAt = { Y = feet.Y, At = clock, Count = count }, nil
	elseif not notes.WarnedAt then
		notes.WarnedAt = clock
		Round.Call(
			member,
			"bad",
			"No zombie can get to you here",
			`Move within {MOVE_SECONDS} seconds, or you become one.`
		)
	end
end

--- Whether a zombie touches somebody right now, through no wall.
local function isTouched(state: State, parts: Characters.Parts, prey: Hunt.Prey?): boolean
	local clock = os.clock()
	local place = parts.Root.Position
	local stands = if prey then prey.Feet.Y + 3 * parts.Character:GetScale() else place.Y
	if place.Y > stands and place.Y - stands <= JUMPS then
		-- Jumping on the spot is no way to stay alive.
		place = Vector3.new(place.X, stands, place.Z)
	end
	for index = 1, zombiesNear(state, place, REACH) do
		local bot = near[index]
		local legs = bot.Legs
		if
			legs
			and bot.Own
			and clock >= bot.Own.UpAt
			and math.abs(legs.Place.Y - place.Y) <= REACH_UP
			and Bots.IsUp(bot)
			and not Track.IsBlocked(place, legs.Place)
		then
			return true
		end
	end
	return false
end

--- Tells the living how near the nearest zombie is, bot or not.
local function warnOf(round: Round, state: State, member: Member)
	local place = if member.Parts then member.Parts.Root.Position else nil
	if not place then
		Round.Warn(member, 0)
		return
	end
	local nearest: number, at: Vector3? = math.huge, nil
	for index = 1, zombiesNear(state, place, DANGERS[1]) do
		local legs = near[index].Legs
		local away = if legs then (legs.Place - place).Magnitude else math.huge
		if legs and away < nearest then
			nearest, at = away, legs.Place
		end
	end
	for _, other in Round.With(round, "zombie") do
		if other.Parts then
			local away = (other.Parts.Root.Position - place).Magnitude
			if away < nearest then
				nearest, at = away, other.Parts.Root.Position
			end
		end
	end
	local danger = 0
	for level, studs in DANGERS do
		if nearest <= studs then
			danger = level
		end
	end
	Round.Warn(member, danger)
	member.Notes.Nearest = at
end

--- Catches everybody whom somebody has had hold of for long enough.
local function catchAll(round: Round, state: State, now: number)
	local passed = math.clamp(now - (round.Notes.CaughtAt or now), 0, 0.2)
	round.Notes.CaughtAt = now
	local zombies = Round.With(round, "zombie")
	for _, member in Round.With(round, "alive") do
		local parts, notes = member.Parts, member.Notes
		if not parts or now < member.Immune then
			notes.TouchedFor = 0
			continue
		end
		local by: Member? = nil
		for _, zombie in zombies do
			if
				zombie.Parts
				and now >= zombie.Blocked
				and now - zombie.Track.LeaptAt >= WAITS
				and Track.Touches(zombie.Player, zombie.Track, member.Track, now)
			then
				by = zombie
				break
			end
		end
		if by then
			catch(round, by, member)
		elseif isTouched(state, parts, state.Preys[member]) then
			notes.TouchedFor = (notes.TouchedFor or 0) + passed
			if notes.TouchedFor >= TOUCHES + math.min(member.Player:GetNetworkPing(), MOST_PING) then
				catch(round, nil, member)
			end
		else
			notes.TouchedFor = math.max((notes.TouchedFor or 0) - passed * FORGETS, 0)
		end
		if round.View.Phase ~= "play" then
			return
		end
	end
end

--- Lets those lie there who were caught until they get up.
local function getUp(round: Round, now: number)
	for _, member in Round.With(round, "zombie") do
		local at, parts = member.Notes.GetsUpAt :: number?, member.Parts
		if not at then
			continue
		elseif now >= at then
			member.Notes.GetsUpAt = nil
			Round.Release(member)
		elseif parts and not Round.IsHeld(member) then
			-- Not in the air, or they would hang there. The server looks for itself: what a humanoid says of the floor is only known
			-- to the device that moves it.
			local reach = Readings.StandingHeight(parts) + STANDS
			if Workspace:Raycast(parts.Root.Position, Vector3.new(0, -reach, 0), Readings.SolidParams()) then
				Round.Hold(member)
			end
		end
	end
end

--- Whether there is nobody left who could catch anybody, and why.
local function whyNoZombies(round: Round, state: State, now: number): string?
	if #Round.With(round, "zombie") > 0 then
		return nil
	elseif state.Troop.IsOver then
		return "Somebody cleared them away."
	elseif state.Risen == 0 and now - round.View.At > 15 then
		return "There was no place for them to come out of the ground."
	end
	return nil
end

local Zombies: Round.Rules = {
	Title = "Zombies",
	About = "A horde comes for you. Whoever is caught joins it, and the last one alive wins.",
	Least = 1,
	ReadySeconds = READY,
	MayJoin = function(round)
		return round.View.Phase == "ready" or round.View.Ends - Round.Now() > LATEST
	end,
	-- As a zombie.
	MayReturn = function(round)
		return round.View.Phase == "play"
	end,

	Prepare = function(round, members)
		local state: State
		state = {
			Troop = newTroop(function()
				return state
			end, round.Host),
			Horde = { Preys = {}, Senses = SENSES, Pace = SLOW, Count = 0 },
			Preys = {},
			Most = round.Options.Count or 100,
			Looks = {},
			Feed = Blows.Open(),
			IsLooking = true,
			Lost = {},
			Risen = 0,
			RiseAt = round.View.Ends - RISES,
			ReachAt = 0,
			WarnAt = 0,
			GroanAt = 0,
			Starters = 0,
			IsDone = false,
		}
		round.Notes.Zombies = state
		Bots.Muster(state.Troop)
		for _, member in members do
			makeAlive(round, member)
			Round.Call(member, "bad", "Run!", `The dead come out of the ground in {READY} seconds.`)
		end
		task.spawn(makeLooks, round, state)
	end,

	Start = function(round)
		for _, member in Round.With(round, "alive") do
			member.Immune = 0
			Round.Count(round, member, true)
		end
		finishIfOver(round, false)
	end,

	Step = function(round, now)
		local state = stateOf(round)
		watch(round, state, now)
		grow(round, state, now)
		if round.View.Phase ~= "play" then
			return
		end
		getUp(round, now)
		catchAll(round, state, now)
		if round.View.Phase ~= "play" then
			return
		end
		if now >= state.WarnAt then
			state.WarnAt = now + 0.25
			for _, member in Round.With(round, "alive") do
				warnOf(round, state, member)
			end
		end
		if now >= state.ReachAt then
			state.ReachAt = now + 0.5
			for _, member in Round.With(round, "alive") do
				local prey = state.Preys[member]
				if prey and now >= member.Immune then
					reachOut(round, state, member, prey)
				end
				if round.View.Phase ~= "play" then
					return
				end
			end
			local why = whyNoZombies(round, state, now)
			if why then
				finish(round, "The zombies are gone", why)
				return
			end
		end
		if now >= state.GroanAt then
			state.GroanAt = now + random:NextNumber(LEAST_GROAN, MOST_GROAN)
			local member = Round.Pick(Round.With(round, "alive"))
			local place = if member then member.Notes.Nearest else nil
			if place then
				Sounds.At("ZombieGroan", place)
			end
		end
	end,

	Joined = function(round, member)
		local isEarly = round.View.Phase == "ready" or Round.Now() - round.View.At < EARLY
		if isEarly and not round.Notes.Quit[member.Player.UserId] then
			makeAlive(round, member)
			Round.Call(member, "bad", "Run!", "Don't let the zombies catch you.")
		else
			makeZombie(round, member, false)
			Round.Call(member, "bad", "You're a zombie!", "Catch the others.")
		end
	end,

	Left = function(round, member)
		release(stateOf(round), member)
		if round.View.Phase == "play" then
			finishIfOver(round, false)
		end
	end,

	Died = function(round, member)
		-- Also right after they were put somewhere, or whoever resets over and over is never caught.
		if round.View.Phase == "play" and member.Row.Role == "alive" then
			catch(round, nil, member, "The dead come back as one of them. Catch the others.")
		end
	end,

	Spawned = function(round, member)
		Round.PutInMiddle(round, member)
	end,

	TimeUp = function(round)
		finishIfOver(round, true)
	end,

	Over = function(round)
		local state = round.Notes.Zombies :: State?
		if not state then
			return
		end
		if not state.IsDone then
			state.IsDone = true
			for _, look in state.Looks do
				Bots.ReleaseLook(look)
			end
		end
		state.Feed.Close()
		if round.IsClosed then
			Bots.Disband(state.Troop)
			return
		end
		-- Those around the living crumble, and nobody comes after them.
		for _, member in Round.With(round, "alive") do
			release(state, member)
		end
		Bots.Crumble(state.Troop, CRUMBLES)
	end,

	LetGo = function(member)
		Undead.Return(member.Player)
	end,
}

return Zombies
