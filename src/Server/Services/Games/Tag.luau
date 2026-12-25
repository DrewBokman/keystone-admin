--!strict
--[[
	Tag. Whoever is "it" tags others by touching them, which the server decides from where it saw both of them.

	  classic    A tag makes the other one it. Whoever was free the longest wins.
	  freeze     Whoever is tagged stands in a block of ice until somebody free touches them. Those who are it win when
	             nobody is left, the others when the time is over.
	  infection  Whoever is tagged joins those who are infected. The last ones win.

	A tag is followed by a moment in which nothing can happen to the same people again. A tag hurts nobody, so god mode and
	force fields have nothing to protect from.
]]

local Server = script.Parent.Parent.Parent
local Round = require(script.Parent.Round)
local Sounds = require(Server.Services.Sounds)
local Track = require(script.Parent.Track)

type Round = Round.Round
type Member = Round.Member

--- People for each one who is it.
local FOR_EACH: { [string]: number } = { classic = 8, freeze = 5, infection = 10 }
--- Seconds that somebody new waits before they can tag, and in which nobody can tag whoever just was it or got free.
local WAITS, SAFE = 2.5, 4
--- Seconds in the ice before a touch frees somebody, so that a tag next to a friend counts.
local FROZEN_AT_LEAST = 2
--- Seconds without any tag after which somebody else gets a turn. In the other modes only when whoever tags doesn't move,
--- because there it decides who wins.
local IDLE = 45
--- Studs from whoever is it within which dying counts as being tagged.
local ESCAPE = 25

local HUNTER: { [string]: string } = { classic = "it", freeze = "it", infection = "infected" }

local function hunters(round: Round): { Member }
	return Round.With(round, HUNTER[round.View.Mode])
end

local function nameOf(member: Member): string
	return member.Row.Name
end

--- Makes somebody one of those who tag.
local function makeHunter(round: Round, member: Member, wait: number)
	member.Blocked = Round.Now() + wait
	Round.SetRole(round, member, HUNTER[round.View.Mode])
	if member.Row.Since then
		Round.Count(round, member, false)
	end
	Round.SetFast(member, true)
end

--- Makes somebody free, or free again.
local function makeFree(round: Round, member: Member)
	member.Immune = math.max(member.Immune, Round.Now() + SAFE)
	Round.SetRole(round, member, "free")
	Round.SetFast(member, false)
	if round.View.Mode ~= "freeze" and round.View.Phase == "play" then
		Round.Count(round, member, true)
	end
end

--- The best of those who are left, for the end.
local function byScore(members: { Member }): { Member }
	table.sort(members, function(a: Member, b: Member): boolean
		return if a.Row.Score == b.Row.Score then a.Notes.Order < b.Notes.Order else a.Row.Score > b.Row.Score
	end)
	return members
end

--- Ends it, if only one side is left or the time is over.
local function finishIfOver(round: Round, isTimeUp: boolean)
	local mode = round.View.Mode
	local free = Round.With(round, "free")
	if mode == "classic" then
		if not isTimeUp then
			return
		end
		for _, member in free do
			Round.Count(round, member, false)
		end
		local all = byScore(Round.All(round))
		for place, member in all do
			member.Row.Place = place
			Round.Touch(round, member)
		end
		Round.Finish(round, `{nameOf(all[1])} wins`, "Free for the longest time.", all)
	elseif mode == "freeze" then
		if #free == 0 and #Round.With(round, "frozen") == 0 then
			Round.Finish(round, "The game is over", "Everybody who could be caught has left.", {})
		elseif #free == 0 then
			Round.Finish(round, "Everyone is frozen", "Those who were it win.", byScore(hunters(round)))
		elseif isTimeUp then
			Round.Finish(round, "The free ones win", `{Round.Names(free)} got away.`, byScore(free))
		end
	elseif isTimeUp and #free > 0 then
		Round.Finish(
			round,
			if #free == 1 then `{nameOf(free[1])} survives` else "The survivors win",
			`{Round.Names(free)} got away.`,
			byScore(free)
		)
	elseif #free == 0 then
		local last: Member? = round.Notes.Last
		Round.Finish(
			round,
			"Everyone is infected",
			if last then `{nameOf(last)} held out the longest.` else "Nobody else is left.",
			if last then { last } else {}
		)
	end
end

--- What a tag does. Without By somebody gave up, for example by dying next to whoever is it.
local function tag(round: Round, by: Member?, target: Member)
	local mode, now = round.View.Mode, Round.Now()
	round.Notes.TaggedAt = now
	if target.Parts then
		Sounds.At("GravityGrab", target.Parts.Root.Position)
	end
	if mode == "classic" then
		if by then
			makeFree(round, by)
			Round.Call(by, "good", "Tagged!", `{nameOf(target)} is it now. Run!`)
		end
		makeHunter(round, target, WAITS)
		Round.Call(target, "bad", "You're it!", "Touch somebody to pass it on.")
	elseif mode == "freeze" then
		Round.SetRole(round, target, "frozen")
		Round.Encase(round, target)
		Round.Call(target, "bad", "Frozen!", "Somebody free can touch you to get you out.")
		if by then
			by.Row.Score += 1
			Round.Touch(round, by)
		end
	else
		round.Notes.Last = target
		makeHunter(round, target, WAITS)
		Round.Call(target, "bad", "Infected!", "Now get the others.")
	end
	local verb = if mode == "freeze" then "froze" elseif mode == "infection" then "infected" else "tagged"
	Round.Note(
		round,
		if by
			then `{nameOf(by)} {verb} {nameOf(target)}`
			else `{nameOf(target)} got away the wrong way and is caught`
	)
	Round.Send(round, true)
	finishIfOver(round, false)
end

--- Makes sure that somebody tags, for after whoever did left or fell asleep. When only one is still free, it is somebody
--- who was frozen, so that nobody loses by it.
local function addHunter(round: Round, why: string)
	local free, frozen = Round.With(round, "free"), Round.With(round, "frozen")
	local member = Round.Pick(if #free <= 1 and #frozen > 0 then frozen else free)
	if member then
		Round.Thaw(member)
		round.Notes.TaggedAt = Round.Now()
		makeHunter(round, member, WAITS)
		Round.Call(member, "bad", if round.View.Mode == "infection" then "Infected!" else "You're it!", why)
		Round.Note(
			round,
			`{nameOf(member)} is {if round.View.Mode == "infection" then "infected" else "it"} now`
		)
		finishIfOver(round, false)
	end
end

local Tag: Round.Rules = {
	Title = "Tag",
	About = "One of you is it and tags the others.",
	Least = 2,
	ReadySeconds = 6,
	MayJoin = function(round)
		return round.View.Phase == "ready" or round.View.Ends - Round.Now() > 30
	end,
	-- Otherwise whoever is it or frozen would be free again by leaving for a moment. The infected stay infected.
	MayReturn = function(round)
		return round.View.Mode == "infection" and round.View.Phase == "play"
	end,

	Prepare = function(round, members)
		local pool = table.clone(members)
		local count = math.max(math.ceil(#pool / FOR_EACH[round.View.Mode]), 1)
		for _ = 1, count do
			local member = table.remove(pool, math.random(#pool)) :: Member
			makeHunter(round, member, 0)
			Round.Hold(member)
			Round.Call(
				member,
				"bad",
				if round.View.Mode == "infection" then "You're infected!" else "You're it!",
				"The others get a head start."
			)
		end
		for _, member in pool do
			Round.SetRole(round, member, "free")
			Round.Call(member, "good", "Run!", "Don't get caught.")
		end
	end,

	Start = function(round)
		round.Notes.TaggedAt = Round.Now()
		for _, member in Round.All(round) do
			Round.Release(member)
			member.Immune = 0
			if member.Row.Role == "free" and round.View.Mode ~= "freeze" then
				Round.Count(round, member, true)
			end
		end
		-- Everybody who ran away may have left by now.
		finishIfOver(round, false)
	end,

	Step = function(round, now)
		if round.View.Phase ~= "play" then
			return
		end
		local mode = round.View.Mode
		local free, frozen = Round.With(round, "free"), Round.With(round, "frozen")
		for _, hunter in hunters(round) do
			if not hunter.Parts or now < hunter.Blocked or now - hunter.Track.LeaptAt < WAITS then
				continue
			end
			for _, target in free do
				if
					target.Parts
					and target.Row.Role == "free"
					and now >= target.Immune
					and Track.Touches(hunter.Player, hunter.Track, target.Track, now)
				then
					tag(round, hunter, target)
					if round.View.Phase ~= "play" then
						return
					elseif mode == "classic" then
						break
					end
				end
			end
		end
		for _, member in frozen do
			local parts = member.Parts
			if not parts then
				continue
			elseif parts.Root ~= member.IcedRoot then
				-- A new body, which the ice didn't come along with.
				Round.Encase(round, member)
				continue
			end
			local helper: Member? = nil
			if now - member.IcedAt >= FROZEN_AT_LEAST then
				for _, other in free do
					if
						other.Parts
						and other.Row.Role == "free"
						and now - other.Track.LeaptAt >= WAITS
						and Track.Touches(other.Player, other.Track, member.Track, now)
					then
						helper = other
						break
					end
				end
			end
			-- Staff can thaw somebody as well.
			if helper or not Round.IsIced(member) then
				Round.Thaw(member)
				makeFree(round, member)
				Round.Call(member, "good", "Free!", if helper then `{nameOf(helper)} got you out.` else nil)
				if helper then
					helper.Row.Score += 1
					Round.Touch(round, helper)
					Round.Note(round, `{nameOf(helper)} freed {nameOf(member)}`)
				end
			end
		end
		if now - round.Notes.TaggedAt > IDLE then
			if mode ~= "classic" then
				for _, hunter in hunters(round) do
					if not Round.IsIdle(round, hunter, IDLE) then
						return
					end
				end
			end
			if mode == "infection" then
				-- The last one has won if nobody comes for them.
				if #free > 1 then
					addHunter(round, "Whoever is infected doesn't move, so you help.")
				end
			else
				-- Whoever has been it for the longest takes a break.
				local oldest: Member? = nil
				for _, hunter in hunters(round) do
					if not oldest or hunter.Blocked < oldest.Blocked then
						oldest = hunter
					end
				end
				addHunter(round, "Nobody was tagged for a while, so it's your turn.")
				if oldest and #Round.With(round, "free") > 0 then
					makeFree(round, oldest)
					Round.Call(oldest, "good", "You're free", "Somebody else has a turn.")
				end
			end
		end
	end,

	Joined = function(round, member)
		if round.View.Mode == "infection" and round.View.Phase == "play" then
			makeHunter(round, member, WAITS)
			Round.Call(member, "bad", "You're infected!", "Get the others.")
		else
			makeFree(round, member)
			Round.Call(member, "good", "Run!", "Don't get caught.")
		end
	end,

	Left = function(round)
		if #hunters(round) == 0 then
			addHunter(round, "Whoever was it has left.")
		end
		if round.View.Phase == "play" then
			finishIfOver(round, false)
		end
	end,

	Died = function(round, member)
		if round.View.Phase ~= "play" or member.Row.Role ~= "free" or Round.Now() < member.Immune then
			return
		end
		local last = member.Notes.LastPlace :: Vector3?
		for _, hunter in hunters(round) do
			if last and hunter.Parts and (hunter.Parts.Root.Position - last).Magnitude <= ESCAPE then
				-- In classic tag whoever is it has earned to be free, as with any other tag.
				tag(round, if round.View.Mode == "classic" then hunter else nil, member)
				return
			end
		end
	end,

	Spawned = function(round, member)
		Round.PutInMiddle(round, member)
	end,

	TimeUp = function(round)
		finishIfOver(round, true)
	end,
}

return Tag
