--!strict
--[[
	Hide and seek. The seekers stand in the middle and see nothing while the others hide. Then they search, and find
	somebody by touching them or by clicking them from close by. Those who are found search as well, or only watch.

	Toward the end the seekers get hints: every few seconds a place near each one who still hides, never the exact one.

	While others hide, a seeker's screen is covered by their own device. Roblox sends everybody's position to every device, so
	somebody who changes theirs could still look. The server can't prevent that, only hold them.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Aim = require(Server.Services.Aim)
local GameTypes = require(Server.Parent.Shared.GameTypes)
local Network = require(Server.Network)
local Round = require(script.Parent.Round)
local Sounds = require(Server.Services.Sounds)
local Track = require(script.Parent.Track)

type Round = Round.Round
type Member = Round.Member

--- People for each seeker.
local FOR_EACH = 6
--- Seconds of the end in which there are hints, at most and as a share of the time, and between two of them.
local HINT_SECONDS, HINT_SHARE, HINT_EVERY = 60, 0.35, 12
--- Studs by which a hint is off, at most.
local HINT_OFF = 20
--- Studs next to where a seeker clicks in which somebody still counts, and more than FIND_REACH that the server allows for
--- what moved meanwhile.
local ASSIST, SLACK = 2.5, 3
--- Seconds without a step after which nobody waits for the seekers any more.
local IDLE = 40
--- Seconds between two clicks of a seeker, so that nobody finds people by clicking everywhere.
local CLICK_EVERY = 0.4

--- The round that is on, if it is one of these.
local current: Round? = nil

local HideAndSeek = {}

local function makeSeeker(round: Round, member: Member)
	member.Row.Score, member.Row.Since = 0, nil
	Round.SetRole(round, member, "seeker")
	member.Immune = 0
end

local function finishIfOver(round: Round)
	if #Round.With(round, "hider") > 0 then
		return
	end
	local seekers = Round.With(round, "seeker")
	table.sort(seekers, function(a: Member, b: Member): boolean
		return if a.Row.Score == b.Row.Score then a.Notes.Order < b.Notes.Order else a.Row.Score > b.Row.Score
	end)
	local last = round.Notes.Last :: Member?
	Round.Finish(
		round,
		"The seekers win",
		if last then `{last.Row.Name} stayed hidden the longest.` else "Nobody is left to find.",
		seekers
	)
end

--- Somebody was found, or gave themselves away without anybody finding them.
local function find(round: Round, by: Member?, target: Member)
	round.Notes.Last = target
	Round.Count(round, target, false)
	target.Row.Time = target.Row.Score
	if target.Parts then
		Sounds.At("GravityGrab", target.Parts.Root.Position)
	end
	local isWatching = round.Options.Found == "watch"
	if isWatching then
		Round.SetRole(round, target, "found")
	else
		makeSeeker(round, target)
		target.Blocked = Round.Now() + 2
	end
	Round.Call(
		target,
		"bad",
		"Found!",
		if isWatching then "You can watch the others." else "Now help to find the others."
	)
	if by then
		by.Row.Score += 1
		Round.Touch(round, by)
		Round.Call(by, "good", `Found {target.Row.Name}!`)
		Round.Note(round, `{by.Row.Name} found {target.Row.Name}`)
	else
		Round.Note(round, `{target.Row.Name} is out of hiding`)
	end
	Round.Send(round, true)
	finishIfOver(round)
end

--- Whether a seeker can find people right now.
local function canFind(member: Member, now: number): boolean
	return member.Row.Role == "seeker" and member.Parts ~= nil and now >= member.Blocked
end

--- Sends every seeker a place near each one who hides.
local function giveHints(round: Round)
	local places: { Vector3 } = {}
	for _, hider in Round.With(round, "hider") do
		if hider.Parts then
			local angle, away = math.random() * 2 * math.pi, math.sqrt(math.random()) * HINT_OFF
			local off = Vector3.new(math.cos(angle) * away, 0, math.sin(angle) * away)
			table.insert(places, hider.Parts.Root.Position + off)
			Round.Call(hider, "plain", "Careful", "The seekers know roughly where you are.")
		end
	end
	if #places > 0 then
		for _, seeker in Round.With(round, "seeker") do
			Round.Hint(seeker, places)
		end
	end
end

--- Lets somebody else search: whoever was found and watches, or else somebody who hides.
local function addSeeker(round: Round, why: string)
	local member = Round.Pick(Round.With(round, "found")) or Round.Pick(Round.With(round, "hider"))
	if not member then
		return
	end
	if member.Row.Since then
		Round.Count(round, member, false)
	end
	makeSeeker(round, member)
	if round.View.Phase == "ready" then
		Round.PutInMiddle(round, member)
		Round.Hold(member)
	else
		-- A moment for those who hid next to them.
		member.Blocked = Round.Now() + 10
	end
	Round.Call(member, "plain", "You search now", why)
end

local rules: Round.Rules = {
	Title = "Hide and seek",
	About = "Hide while nobody looks. Then don't get found.",
	Least = 2,
	ReadySeconds = 30,
	-- Somebody who comes after the others have hidden can only search.
	MayJoin = function(round)
		return round.View.Phase == "ready"
			or (round.Options.Found == "seek" and round.View.Ends - Round.Now() > 30)
	end,
	-- As a seeker. Before that they could get out of being one.
	MayReturn = function(round)
		return round.View.Phase == "play"
	end,

	Prepare = function(round, members)
		current = round
		local pool = table.clone(members)
		for _ = 1, math.max(math.ceil(#pool / FOR_EACH), 1) do
			local member = table.remove(pool, math.random(#pool)) :: Member
			makeSeeker(round, member)
			Round.Hold(member)
		end
		for _, member in pool do
			Round.SetRole(round, member, "hider")
			Round.Call(member, "good", "Hide!", "The seekers can't see yet.")
		end
	end,

	Start = function(round)
		local seconds = round.View.Ends - round.View.At
		round.Notes.HintAt = round.View.Ends - math.min(HINT_SECONDS, seconds * HINT_SHARE)
		for _, member in Round.All(round) do
			Round.Release(member)
			member.Immune = 0
			if member.Row.Role == "hider" then
				Round.Count(round, member, true)
				Round.Call(member, "plain", "They're coming", "Stay hidden.")
			else
				Round.Call(member, "plain", "Ready or not!", "Touch or click those you find.")
			end
		end
		-- Everybody who hid may have left by now.
		finishIfOver(round)
	end,

	Step = function(round, now)
		if round.View.Phase ~= "play" then
			return
		end
		local hiders = Round.With(round, "hider")
		for _, seeker in Round.With(round, "seeker") do
			if not canFind(seeker, now) or now - seeker.Track.LeaptAt < 2 then
				continue
			end
			for _, hider in hiders do
				if
					hider.Parts
					and hider.Row.Role == "hider"
					and now >= hider.Immune
					and Track.Touches(seeker.Player, seeker.Track, hider.Track, now)
				then
					find(round, seeker, hider)
					if round.View.Phase ~= "play" then
						return
					end
				end
			end
		end
		if #hiders > 1 or #Round.With(round, "found") > 0 then
			local isAnyoneSearching = false
			for _, seeker in Round.With(round, "seeker") do
				isAnyoneSearching = isAnyoneSearching or not Round.IsIdle(round, seeker, IDLE)
			end
			if not isAnyoneSearching then
				addSeeker(round, "The seeker doesn't move.")
			end
		end
		if now >= round.Notes.HintAt then
			round.Notes.HintAt = now + HINT_EVERY
			giveHints(round)
		end
	end,

	Joined = function(round, member)
		if round.View.Phase == "ready" then
			Round.SetRole(round, member, "hider")
			Round.Call(member, "good", "Hide!", "The seekers can't see yet.")
		else
			makeSeeker(round, member)
			Round.Call(member, "plain", "You search", "Touch or click those you find.")
		end
	end,

	Left = function(round)
		if #Round.With(round, "seeker") == 0 then
			addSeeker(round, "The seeker has left.")
		end
		if round.View.Phase == "play" then
			finishIfOver(round)
		end
	end,

	Died = function(round, member)
		if round.View.Phase == "play" and member.Row.Role == "hider" then
			find(round, nil, member)
		end
	end,

	Spawned = function(round, member)
		Round.PutInMiddle(round, member)
	end,

	TimeUp = function(round)
		local hiders = Round.With(round, "hider")
		for _, member in hiders do
			Round.Count(round, member, false)
			member.Row.Time = member.Row.Score
			Round.Touch(round, member)
		end
		Round.Finish(
			round,
			if #hiders == 1 then `{hiders[1].Row.Name} wins` else "The hiders win",
			`{Round.Names(hiders)} {if #hiders == 1 then "was" else "were"} never found.`,
			hiders
		)
	end,
}
HideAndSeek.Rules = rules

--- The one who asks, if they are a seeker who can find somebody now.
local function seekerOf(player: Player): Member?
	local round = current
	local member = if round
			and not round.IsClosed
			and round.View.Phase == "play"
		then round.Members[player]
		else nil
	return if member and member.Row.Role == "seeker" then member else nil
end

--- A click of a seeker. Their device only says where they aim. Whom they find by it is decided here, and they aren't told
--- why somebody wasn't, since that would tell them that somebody is there.
Network.Handle("find", function(player, payload)
	local round, seeker, aim = current, seekerOf(player), Aim.Read(payload)
	local now = Round.Now()
	local parts = seeker and seeker.Parts
	if
		not round
		or not seeker
		or not parts
		or not aim
		or not canFind(seeker, now)
		or now < (seeker.Notes.ClickAt or 0)
	then
		return Network.REFUSAL
	end
	seeker.Notes.ClickAt = now + CLICK_EVERY
	local start = Aim.StartOf(aim, parts.Root)
	local reach = GameTypes.FIND_REACH + SLACK
	-- Nobody looks around a corner from far next to themselves.
	if (start - parts.Root.Position).Magnitude > reach then
		return { Ok = true }
	end
	local hit = Workspace:Raycast(start, aim.Direction * reach, Aim.ParamsWithout(parts.Character))
	local who = if hit then Aim.PlayerOf(hit.Instance) else nil
	if not who then
		local length = if hit then (hit.Position - start).Magnitude + 1 else reach
		who = (Aim.FindPerson(player, start, aim.Direction, length, ASSIST))
	end
	local target = if who then round.Members[who] else nil
	if target and target.Parts and target.Row.Role == "hider" and now >= target.Immune then
		local place = target.Parts.Root.Position
		if
			(place - parts.Root.Position).Magnitude <= reach
			and Track.IsInSight(parts.Root.Position, place)
		then
			find(round, seeker, target)
		end
	end
	return { Ok = true }
end, function(player)
	return seekerOf(player) ~= nil
end)

return HideAndSeek
