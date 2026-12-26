--!strict
--[[
	Games that people in the server play together: hide and seek, tag, races and zombies. There is one at a time.

		local answer, problem = Games.Invite({ Kind = "tag", Mode = "freeze", Players = players, ... })
		Games.Join(player)
		Games.Stop("Bob")

	Everyone is asked first with a small invitation, and only whoever accepts is taken along. Then they are brought together,
	have a moment to get ready, and play until the rules or the time end it. In the end everybody is back where they were.

	This has the invitation, the time, and what is the same for every game: who can be in it, who left, died or came back to
	life, and the field that nobody can leave. Round has what is done to people, and the other modules have the rules.
	Whoever plays has the effect "Game", and whoever is asked "GameInvite". Nobody else is sent anything.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Characters = require("@Server/Characters")
local Confetti = require("@Server/Services/Confetti")
local Course = require("@self/Course")
local Effects = require("@Server/Effects")
local Fireworks = require("@Features/Fireworks/Server/Fireworks")
local Format = require("@Server/Format")
local GameTypes = require("@Features/Games/Shared/GameTypes")
local HideAndSeek = require("@self/HideAndSeek")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Race = require("@self/Race")
local Readings = require("@Server/Services/Readings")
local Registry = require("@Server/Registry")
local Round = require("@self/Round")
local Settings = require("@Server/Settings")
local Tag = require("@self/Tag")
local Track = require("@self/Track")
local Travel = require("@Server/Services/Travel")
local Zombies = require("@self/Zombies")

type Round = Round.Round
type Member = Round.Member

export type Options = {
	--- "hideandseek", "tag", "race" or "zombies".
	Kind: string,
	Mode: string?,
	--- Whoever starts it, or nil when no person did.
	Host: Player?,
	--- Who is asked.
	Players: { Player },
	--- Whether that is everyone, so that people who join the server are asked as well.
	IsForAll: boolean,
	--- Takes those along at once whom the host outranks.
	IsNow: boolean,
	--- Seconds that it lasts once it counts.
	Seconds: number,
	Laps: number?,
	--- What happens to people who are found: "seek" or "watch".
	Found: string?,
	--- The most zombies that there are at once.
	Count: number?,
}

type Invitation = {
	Options: Options,
	Rules: Round.Rules,
	Title: string,
	--- What each one's device shows. Answered are those who said yes or no.
	Cards: { [Player]: GameTypes.Invitation },
	Joined: { [Player]: number },
	Answered: { [Player]: boolean },
	Ends: number,
	Timer: thread?,
	--- When people are brought together, which takes a moment.
	IsStarting: boolean,
}

local RULES: { [string]: Round.Rules } =
	{ hideandseek = HideAndSeek.Rules, tag = Tag, race = Race, zombies = Zombies }
local MODES: { [string]: { Title: string, About: string, Least: number } } = {
	freeze = {
		Title = "Freeze tag",
		About = "Whoever is tagged freezes until a friend touches them.",
		Least = 3,
	},
	infection = {
		Title = "Infection",
		About = "Whoever is caught joins the infected. Be the last one.",
		Least = 2,
	},
}

local EFFECT, INVITE = "Game", "GameInvite"
--- Seconds between two looks at everybody, and between two that only matter now and then.
local TICK, SLOW_TICK = 0.05, 0.5
--- Seconds that the result stays before everybody is brought back.
local RESULT_SECONDS = 8
--- Players for whom there are fireworks at the end.
local FIREWORKS_FOR = 3
--- Seconds after somebody joined the server until they are asked, and that a late invitation lasts.
local SETTLE, LATE_SECONDS = 6, 20
--- Seconds after coming back to life until the experience has put somebody where it wants them.
local SPAWN_SECONDS = 0.4
--- The smallest radius of a field, in studs.
local SMALLEST = 40
--- Studs below somebody within which there is ground to go back to.
local GROUND = 40
--- Studs that somebody has to get away from where they stood to count as having moved.
local STEP_AWAY = 8
--- Studs from where somebody was within which a new body is one that staff only refreshed.
local SAME_PLACE = 10
--- Seconds without a living character, on top of what the experience takes, after which nobody waits for somebody.
local MOST_GONE = 15

--- Effects that nobody can play with, and how to say so.
local UNFAIR: { [string]: string } = {
	Fly = "fly",
	Noclip = "walk through walls",
	Float = "float",
	InfiniteJump = "can jump in the air",
	Invisible = "are invisible",
	MoonGravity = "have the moon's gravity",
	Jetpack = "wear a jetpack",
	Grapple = "have a grapple hook",
	Hoverboard = "have a hoverboard",
	PortalGun = "have a portal gun",
	Jail = "are in jail",
	Freeze = "are frozen",
	Photo = "are in photo mode",
	FilmShow = "are watching a film",
}
--- And those that would show where people hide.
local SEES: { [string]: boolean } = {
	Esp = true,
	Xray = true,
	Track = true,
	Trace = true,
	View = true,
	Freecam = true,
	Film = true,
	Hitboxes = true,
	Inspect = true,
}
--- Those who have been put somewhere by staff stay there.
local HELD_BY_STAFF = { "Jail", "Freeze" }

local Games = {
	--- Says what else is on that people can't be taken out of, such as "A boss fight is on", or nil. Whoever has something like that
	--- sets it.
	Elsewhere = nil :: (() -> string?)?,
}

local invitation: Invitation? = nil
local round: Round? = nil
local loop: RBXScriptConnection? = nil
local lastId, lastOrder = 0, 0
--- Whoever was asked to join the game that is on, and until when.
local late: { [Player]: number } = {}
--- Where those belong who are being brought back right now.
local returning: { [Player]: CFrame } = {}

--- Why somebody can't play the way they are, as the end of a sentence, or nil.
local function whyUnfair(player: Player, kind: string): string?
	for effect, words in UNFAIR do
		if Effects.Has(player, effect) then
			return words
		end
	end
	if kind == "hideandseek" then
		for effect in SEES do
			if Effects.Has(player, effect) then
				return "have something on that shows where people are"
			end
		end
	end
	return nil
end

--- What is going on, for whoever wants to start something else. Nil when nothing is.
local function describe(): string?
	if invitation then
		return `People are being asked to play {string.lower(invitation.Title)}`
	elseif round then
		return `A game of {string.lower(round.View.Title)} is on`
	end
	return nil
end

function Games.IsOn(): boolean
	return invitation ~= nil or round ~= nil
end

--- Whether somebody plays right now.
function Games.IsPlaying(player: Player): boolean
	return round ~= nil and round.Members[player] ~= nil
end

--------------------------------------------------------------------------------- taking people along

--- Whether there is ground to stand on somewhere.
local function isOverGround(place: CFrame): boolean
	return Workspace:Raycast(place.Position, Vector3.new(0, -GROUND, 0), Readings.SolidParams()) ~= nil
end

local function newMember(player: Player): Member
	lastOrder += 1
	local parts = Characters.Get(player)
	local before = returning[player] or (if parts then Travel.Level(parts.Root.CFrame) else nil)
	return {
		Player = player,
		Row = { UserId = player.UserId, Name = player.DisplayName, Role = "free", Score = 0 },
		Track = Track.new(),
		Before = before,
		HadGround = before ~= nil and isOverGround(before),
		Parts = parts,
		BackAt = nil,
		Immune = 0,
		Blocked = 0,
		OutsideSince = nil,
		PutAt = -math.huge,
		Notes = { Order = lastOrder },
		RestAt = nil,
		MovedAt = 0,
		GoneSince = nil,
		IcedAt = 0,
		IcedRoot = nil,
	}
end

--- Whether somebody can be put where they were before the game.
local function mayBringBack(player: Player, before: CFrame, hadGround: boolean): boolean
	for _, effect in HELD_BY_STAFF do
		if Effects.Has(player, effect) then
			return false
		end
	end
	return player.Parent == Players
		and not Games.IsPlaying(player)
		and (isOverGround(before) or not hadGround)
end

--- Brings somebody back who died at the end, once they are alive again.
local function bringBackLater(player: Player, before: CFrame, hadGround: boolean)
	local deadline = os.clock() + Players.RespawnTime + MOST_GONE
	repeat
		task.wait(SLOW_TICK)
	until Characters.Get(player) or os.clock() > deadline or returning[player] ~= before
	-- The experience puts them somewhere first.
	task.wait(SPAWN_SECONDS)
	if returning[player] ~= before then
		return
	end
	returning[player] = nil
	if mayBringBack(player, before, hadGround) then
		Characters.Teleport(player, before, "kept")
	end
end

--- Brings people back to where they were before the game, if there still is ground. Yields while places load.
local function bringBack(members: { Member })
	local destinations: { [Player]: Vector3 } = {}
	for _, member in members do
		if member.Before then
			returning[member.Player] = member.Before
			destinations[member.Player] = member.Before.Position
		end
	end
	Travel.Load(destinations)
	for _, member in members do
		local before, player = member.Before, member.Player
		-- Meanwhile they may have been taken into the next game, or staff did something with them.
		if not before or returning[player] ~= before then
			continue
		end
		if not Characters.Get(player) then
			task.spawn(bringBackLater, player, before, member.HadGround)
			continue
		end
		returning[player] = nil
		if mayBringBack(player, before, member.HadGround) then
			Characters.Teleport(player, before, "kept")
		end
	end
end

--- Takes back what somebody was asked about the game that is on.
local function endLate(player: Player)
	if late[player] then
		late[player] = nil
		Effects.Stop(player, INVITE)
	end
end

local function endAllLate()
	for player in table.clone(late) do
		endLate(player)
	end
end

--- Ends everything that a game does to somebody.
local function letGo(current: Round, member: Member)
	Round.LetGo(member)
	if current.Rules.LetGo then
		current.Rules.LetGo(member)
	end
end

--- Ends what the rules have put into the world.
local function finishRules(current: Round)
	if current.Rules.Over then
		current.Rules.Over(current)
	end
end

--- Takes somebody out. With staysThere they aren't brought back.
local function remove(player: Player, staysThere: boolean?)
	local current = round
	local member = if current then current.Members[player] else nil
	if not current or not member then
		return
	end
	current.Members[player] = nil
	current.ChangedRows[member] = nil
	table.insert(current.Gone, player.UserId)
	local index = table.find(current.View.Rows, member.Row)
	if index then
		table.remove(current.View.Rows, index)
	end
	letGo(current, member)
	Effects.Stop(player, EFFECT)
	current.Notes.Quit[player.UserId] = true
	-- With fewer the next step ends it.
	if #current.View.Rows >= math.min(current.Rules.Least, 2) then
		current.Rules.Left(current, member)
	end
	if not staysThere and player.Parent == Players then
		task.spawn(bringBack, { member })
	end
end

--- Ends the game and brings everybody back.
local function close()
	local current = round
	if not current then
		return
	end
	current.IsClosed = true
	round = nil
	if loop then
		loop:Disconnect()
		loop = nil
	end
	endAllLate()
	finishRules(current)
	local members = Round.All(current)
	for _, member in members do
		letGo(current, member)
		Effects.Stop(member.Player, EFFECT)
	end
	task.spawn(bringBack, members)
end

--------------------------------------------------------------------------------------------- playing

--- The moment for those who won.
local function celebrate(current: Round)
	local result = current.View.Result
	local first: Characters.Parts? = nil
	for _, userId in if result then result.Winners else {} do
		for player in current.Members do
			local parts = if player.UserId == userId then Characters.Get(player) else nil
			if parts then
				Confetti.Throw(parts)
				first = first or parts
			end
		end
	end
	local isParty = #current.View.Rows >= FIREWORKS_FOR
	if first and isParty and Settings.Games.Fireworks and not Fireworks.IsOn() then
		Fireworks.Start(first, "short", "classic")
	end
	local host = current.Host
	if host and result and host.Parent == Players and not current.Members[host] then
		Network.Toast(host, `{current.View.Title} is over. {result.Title}. {result.Detail}`, "info")
	end
end

--- Looks where somebody is, and whether they died, came back to life or left the field.
local function look(current: Round, member: Member, now: number)
	local player = member.Player
	local parts = Characters.Get(player)
	local before = member.Parts
	member.Notes.From = nil
	if not parts then
		member.GoneSince = member.GoneSince or now
		if before then
			member.Parts, member.OutsideSince = nil, nil
			Track.Clear(member.Track)
			-- Somebody whose living body was replaced, such as with the refresh command, hasn't died.
			member.Notes.IsReplaced = before.Humanoid.Health > 0 and player.Character ~= before.Character
			if not member.Notes.IsReplaced then
				current.Rules.Died(current, member)
			end
		end
		return
	elseif not before then
		member.BackAt = member.BackAt or now + SPAWN_SECONDS
		if now >= member.BackAt :: number then
			member.Parts, member.BackAt, member.GoneSince = parts, nil, nil
			if not member.Before then
				-- Their first life in the game, so this is where they belong after it.
				local place = Travel.Level(parts.Root.CFrame)
				member.Before, member.HadGround = place, isOverGround(place)
			end
			local last = member.Notes.LastPlace :: Vector3?
			local isSame = member.Notes.IsReplaced
				and last
				and (parts.Root.Position - last).Magnitude <= SAME_PLACE
			member.Notes.IsReplaced = nil
			if not isSame then
				current.Rules.Spawned(current, member)
			end
		end
		return
	elseif before.Root ~= parts.Root then
		-- A new body, such as after the refresh command.
		Track.Clear(member.Track)
	end
	member.Parts = parts

	local place = parts.Root.Position
	local from, at, isLeap = Track.Note(member.Track, place, now)
	member.Notes.LastPlace = place
	if not member.RestAt or (place - member.RestAt).Magnitude > STEP_AWAY then
		member.RestAt, member.MovedAt = place, now
	end
	if isLeap then
		if now - member.PutAt < 1 then
			member.Track.LeaptAt = -math.huge
		elseif current.Rules.Leapt then
			current.Rules.Leapt(current, member)
		end
	else
		member.Notes.From, member.Notes.FromAt = from, at
	end

	local radius, away = current.View.Radius, (place - current.View.Middle) * Vector3.new(1, 0, 1)
	if radius <= 0 or away.Magnitude <= radius then
		member.OutsideSince = nil
	elseif not member.OutsideSince then
		member.OutsideSince = now
	elseif now - member.OutsideSince > GameTypes.OUTSIDE_SECONDS then
		-- Nobody gets away from being tagged or found by going where nobody else may.
		member.Immune = 0
		current.Rules.Died(current, member)
		if not current.IsClosed and current.Members[player] and current.View.Phase ~= "over" then
			Round.PutInMiddle(current, member)
		end
	end
end

--- Takes those out who got something since that nobody can play with.
local function checkFair(current: Round)
	for _, member in Round.All(current) do
		local player = member.Player
		local why = whyUnfair(player, current.View.Kind)
		if why then
			Network.Toast(player, `You are out of the game, because you {why}.`, "warning")
			remove(player, true)
		elseif
			member.GoneSince
			and Round.Now() - member.GoneSince > math.max(Players.RespawnTime, SPAWN_SECONDS) + MOST_GONE
		then
			Network.Toast(player, "You are out of the game, because you have no character.", "warning")
			remove(player, true)
		end
	end
end

local function step(current: Round, now: number)
	local view = current.View
	if current.Notes.IsCelebrated then
		if now >= view.Ends then
			close()
		end
		return
	end
	if view.Phase == "over" then
		current.Notes.IsCelebrated = true
		endAllLate()
		for _, member in Round.All(current) do
			letGo(current, member)
		end
		finishRules(current)
		Round.Begin(current, "over", RESULT_SECONDS)
		celebrate(current)
		return
	end
	if now >= (current.Notes.CheckAt or 0) then
		current.Notes.CheckAt = now + SLOW_TICK
		checkFair(current)
		if next(late) and not current.Rules.MayJoin(current) then
			endAllLate()
		end
	end
	for _, member in Round.All(current) do
		if current.Members[member.Player] then
			look(current, member, now)
		end
	end
	if view.Phase ~= "over" then
		if next(current.Members) == nil then
			close()
			return
		elseif #Round.All(current) < math.min(current.Rules.Least, 2) then
			Round.Finish(current, "The game is over", "Everybody else has left.", {})
		elseif now < view.Ends then
			current.Rules.Step(current, now)
		elseif view.Phase == "ready" then
			Round.Begin(current, "play", current.Seconds)
			current.Rules.Start(current)
		else
			current.Rules.TimeUp(current)
		end
	end
	Round.Send(current)
end

--- Where a game that isn't a race takes place: on the ground where the host is, or else where somebody is who plays.
local function findMiddle(host: Player?, members: { Member }): CFrame?
	local candidates: { Player } = {}
	-- Nobody is led to somebody who doesn't want to be seen.
	if host and not Effects.Has(host, "Invisible") then
		table.insert(candidates, host)
	end
	for _, member in members do
		table.insert(candidates, member.Player)
	end
	local inTheAir: CFrame? = nil
	for _, player in candidates do
		local parts = Characters.Get(player)
		if parts then
			local place = Travel.Level(parts.Root.CFrame)
			local hit = Workspace:Raycast(place.Position, Vector3.new(0, -500, 0), Readings.SolidParams())
			if hit then
				return place + Vector3.new(0, hit.Position.Y + 3.2 - place.Position.Y, 0)
			end
			inTheAir = inTheAir or place
		end
	end
	return inTheAir
end

--- Brings those together who joined, and begins. Yields.
local function begin(card: Invitation)
	if card.IsStarting or invitation ~= card then
		return
	end
	card.IsStarting = true
	if card.Timer and card.Timer ~= coroutine.running() then
		task.cancel(card.Timer)
	end
	local options = card.Options
	local host = options.Host
	for player in card.Cards do
		Effects.Stop(player, INVITE)
	end
	local order: { Player } = {}
	for player in card.Joined do
		local why = whyUnfair(player, options.Kind)
		if player.Parent == Players and not why then
			table.insert(order, player)
		elseif why then
			Network.Toast(player, `The game started without you, because you {why}.`, "warning")
		end
	end
	table.sort(order, function(a: Player, b: Player): boolean
		return card.Joined[a] < card.Joined[b]
	end)
	local members: { Member } = {}
	for _, player in order do
		table.insert(members, newMember(player))
	end
	local least = if options.Mode and MODES[options.Mode] then MODES[options.Mode].Least else card.Rules.Least
	local middle = findMiddle(host, members)
	local points = if options.Kind == "race" then Course.Get() else nil
	local problem = if #members < least
		then `{card.Title} needs {Format.Count(least, "player")}, and {if #members == 0
			then "nobody"
			else #members} joined.`
		elseif not middle then "Nobody who joined has a living character right now."
		elseif points and #points < Course.LEAST then "The course is gone."
		else nil
	if problem or not middle then
		invitation = nil
		for _, member in members do
			if member.Player ~= host then
				Network.Toast(member.Player, `The game didn't start. {problem}`, "info")
			end
		end
		if host and host.Parent == Players then
			Network.Toast(host, problem :: string, "warning")
		end
		return
	end

	lastId += 1
	local current: Round = {
		View = {
			Id = lastId,
			Kind = options.Kind,
			Title = card.Title,
			Mode = options.Mode or "",
			Phase = "ready" :: GameTypes.Phase,
			At = 0,
			Ends = 0,
			Middle = if points then points[1] else middle.Position,
			Radius = if points or Settings.Games.Area <= 0
				then 0
				else math.max(Settings.Games.Area, SMALLEST),
			Rows = {},
			Points = points,
			Laps = options.Laps or 1,
			Result = nil,
		},
		Rules = card.Rules,
		Host = host,
		Members = {},
		Options = {
			Found = options.Found,
			Count = options.Count,
			IsForAll = options.IsForAll,
			Asked = card.Cards,
		},
		Seconds = options.Seconds,
		Notes = { Quit = {} },
		Changed = {},
		ChangedRows = {},
		Gone = {},
		SentAt = 0,
		IsClosed = false,
	}
	-- Nobody starts in front of the others for having answered first.
	for index = #members, 2, -1 do
		local other = math.random(index)
		members[index], members[other] = members[other], members[index]
	end
	local destinations: { [Player]: Vector3 } = {}
	for _, member in members do
		destinations[member.Player] = current.View.Middle
	end
	Travel.Load(destinations)
	if invitation ~= card then
		-- Stopped meanwhile.
		return
	end
	invitation = nil
	round = current
	local places = if card.Rules.GetPlaces
		then card.Rules.GetPlaces(current, #members)
		else Travel.FindSpots(middle, #members, false)
	for index, member in members do
		if member.Player.Parent == Players then
			current.Members[member.Player] = member
			table.insert(current.View.Rows, member.Row)
			member.Parts = Characters.Get(member.Player)
			Round.Put(member, places[index])
		end
	end
	if next(current.Members) == nil then
		close()
		if host and host.Parent == Players then
			Network.Toast(host, "The game didn't start. Everybody who joined has left.", "warning")
		end
		return
	end
	local now = Round.Now()
	current.View.At, current.View.Ends = now, now + card.Rules.ReadySeconds
	for player in current.Members do
		Effects.StartOnClient(player, EFFECT, current.View :: any)
	end
	-- A mistake in it must not leave a game that nobody can play.
	local isReady, fault = xpcall(current.Rules.Prepare :: any, debug.traceback, current, Round.All(current))
	if not isReady then
		warn(`[Keystone] A game was stopped by a mistake: {fault}`)
		close()
		return
	end
	Round.Send(current, true)

	local due = 0
	loop = RunService.Heartbeat:Connect(function()
		local at = Round.Now()
		if at < due then
			return
		end
		due = at + TICK
		-- A mistake in it must not leave people in a game that never ends.
		local ok, mistake = xpcall(step :: any, debug.traceback, current, at)
		if not ok then
			warn(`[Keystone] A game was stopped by a mistake: {mistake}`)
			close()
		end
	end)
end

-------------------------------------------------------------------------------------- the invitation

local function countOf(list: { [Player]: any }): number
	local count = 0
	for _ in list do
		count += 1
	end
	return count
end

--- Shows everybody who was asked how many joined, and starts once nobody has to answer any more.
local function updateCards(card: Invitation)
	local joined = countOf(card.Joined)
	for player, shown in card.Cards do
		shown.Joined = joined
		shown.HasJoined = card.Joined[player] ~= nil
		if Effects.Has(player, INVITE) then
			Network.Push(player, "effectData", { Name = INVITE, Data = shown })
		end
	end
	for player in card.Cards do
		if not card.Answered[player] then
			return
		end
	end
	task.defer(begin, card)
end

--- Whether somebody may use the command that starts a game without waiting.
local function mayStart(player: Player): boolean
	local command = Registry.Find("startgame")
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Asks somebody. A late one is for a game that is on already.
local function ask(
	player: Player,
	card: { Title: string, About: string, From: string, Least: number },
	ends: number,
	isLate: boolean
): GameTypes.Invitation
	local shown: GameTypes.Invitation = {
		Id = lastId + 1,
		Title = card.Title,
		About = card.About,
		From = card.From,
		Ends = ends,
		Joined = 0,
		Least = card.Least,
		HasJoined = false,
		CanStart = not isLate and mayStart(player),
		IsLate = isLate,
	}
	Effects.StartOnClient(player, INVITE, shown :: any, true)
	return shown
end

--- Asks people to play, or takes them along. Returns how many were asked and how many are in already, or why it can't be.
function Games.Invite(options: Options): (number, number, string?)
	local rules = RULES[options.Kind]
	local elsewhere = if Games.Elsewhere then Games.Elsewhere() else nil
	local other = describe()
	if elsewhere then
		return 0, 0, elsewhere
	elseif other then
		return 0, 0, `{other}. Only one game can be on at a time. "stopgame" ends it.`
	elseif options.Kind == "race" and #Course.Get() < Course.LEAST then
		return 0,
			0,
			`There is no course for a race yet. Walk along it and use "racepoint" at the start, at each checkpoint and at the finish.`
	end
	local mode = if options.Mode then MODES[options.Mode] else nil
	local least = if mode then mode.Least else rules.Least
	if #options.Players < least then
		return 0,
			0,
			`{if mode then mode.Title else rules.Title} needs {Format.Count(least, "player")} at least. {if #options.Players
					== 1
				then "That is only one."
				else ""}`
	end
	local host = options.Host
	local card: Invitation = {
		Options = options,
		Rules = rules,
		Title = if mode then mode.Title else rules.Title,
		Cards = {},
		Joined = {},
		Answered = {},
		Ends = Round.Now() + Settings.Games.InviteSeconds,
		Timer = nil,
		IsStarting = false,
	}
	invitation = card
	local text = {
		Title = card.Title,
		About = if mode then mode.About else rules.About,
		From = if host then Format.Sender(host) else "Staff",
		Least = least,
	}
	local asked, taken = 0, 0
	for index, player in options.Players do
		local isOwn = player == host
		local canTake = isOwn or (options.IsNow and host ~= nil and Permissions.CanManage(host, player))
		if canTake and not whyUnfair(player, options.Kind) then
			card.Joined[player], card.Answered[player] = index, true
			taken += 1
		else
			asked += 1
		end
	end
	if asked > 0 then
		for _, player in options.Players do
			card.Cards[player] = ask(player, text, card.Ends, false)
		end
		card.Timer = task.delay(Settings.Games.InviteSeconds, begin, card)
	end
	updateCards(card)
	return asked, taken, nil
end

--- Starts the game that people are being asked for, without the others. Returns why it can't, or nil.
function Games.StartNow(): string?
	local card = invitation
	if not card or card.IsStarting then
		return if round or card
			then "The game has started already."
			else "Nobody is being asked to play right now."
	end
	local mode = if card.Options.Mode then MODES[card.Options.Mode] else nil
	local least = if mode then mode.Least else card.Rules.Least
	local joined = countOf(card.Joined)
	if joined < least then
		return `{card.Title} needs {Format.Count(least, "player")}, and only {joined} joined so far.`
	end
	task.defer(begin, card)
	return nil
end

--- Lets somebody join. Returns why they can't, or nil.
function Games.Join(player: Player): string?
	local card, current = invitation, round
	local kind = if card then card.Options.Kind elseif current then current.View.Kind else ""
	if not card and not current then
		return "There is no game to join right now."
	elseif Games.IsPlaying(player) or (card and card.Joined[player]) then
		return "You are in the game already."
	end
	local why = whyUnfair(player, kind)
	if why then
		return `You can't play while you {why}. End that first, then join again.`
	elseif card then
		if card.IsStarting then
			return "The game is just starting."
		elseif not card.Cards[player] and not card.Options.IsForAll then
			return "This game is only for those who were asked."
		end
		lastOrder += 1
		card.Joined[player], card.Answered[player] = lastOrder + 1000, true
		updateCards(card)
		return nil
	elseif current then
		if not current.Options.IsForAll and not current.Options.Asked[player] then
			return "This game is only for those who were asked."
		elseif current.View.Phase == "over" or not current.Rules.MayJoin(current) then
			return `It's too late to join this game of {string.lower(current.View.Title)}. You can play the next one.`
		elseif current.Notes.Quit[player.UserId] and not current.Rules.MayReturn(current) then
			return "You were in this game already and left it. You can play the next one."
		elseif not Characters.Get(player) then
			return "You need a living character to join. Try again in a moment."
		end
		endLate(player)
		local member = newMember(player)
		current.Members[player] = member
		table.insert(current.View.Rows, member.Row)
		Round.PutInMiddle(current, member)
		Effects.StartOnClient(player, EFFECT, current.View :: any)
		current.Rules.Joined(current, member)
		Round.Touch(current, member)
		Round.Note(current, `{member.Row.Name} joined`)
	end
	return nil
end

--- Lets somebody leave, or say no to an invitation. Returns what happened, or nil when there was nothing.
function Games.Leave(player: Player): string?
	local card = invitation
	if Games.IsPlaying(player) then
		remove(player)
		return "You left the game."
	elseif card and not card.IsStarting and card.Cards[player] then
		card.Joined[player], card.Answered[player] = nil, true
		Effects.Stop(player, INVITE)
		updateCards(card)
		return "You don't play this time."
	elseif late[player] then
		endLate(player)
		return "You don't play this time."
	end
	return nil
end

--- Ends the invitation or the game at once. Returns what was stopped, or nil when there was nothing.
function Games.Stop(by: string): string?
	local card, current = invitation, round
	if card then
		invitation = nil
		if card.Timer and not card.IsStarting then
			task.cancel(card.Timer)
		end
		for player in card.Cards do
			Effects.Stop(player, INVITE)
		end
		for player in card.Joined do
			if player.Parent == Players then
				Network.Toast(player, `{by} called off the game.`, "info")
			end
		end
		return card.Title
	elseif current then
		for player in current.Members do
			Network.Toast(player, `{by} stopped the game.`, "info")
		end
		close()
		return current.View.Title
	end
	return nil
end

--- Whether people race right now, or are about to. The course can't change then.
function Games.IsRacing(): boolean
	return (round ~= nil and round.View.Kind == "race")
		or (invitation ~= nil and invitation.Options.Kind == "race")
end

--------------------------------------------------------------------------------- who comes and goes

--- When staff take somebody elsewhere with a command, they mean it, so nothing brings that person back into the game. On the
--- field it goes on, but a race would only be unfair after that.
Travel.Sent:Connect(function(player)
	local current = round
	local member = if current then current.Members[player] else nil
	returning[player] = nil
	if not current or not member then
		return
	end
	local parts = Characters.Get(player)
	local away = if parts
		then (parts.Root.Position - current.View.Middle) * Vector3.new(1, 0, 1)
		else Vector3.zero
	local isOnField = current.View.Radius <= 0 or away.Magnitude <= current.View.Radius
	if current.View.Phase == "over" then
		member.Before = nil
	elseif current.View.Kind == "race" or not isOnField then
		Network.Toast(player, "You are out of the game, because you were taken elsewhere.", "info")
		remove(player, true)
	end
end)

Players.PlayerAdded:Connect(function(player)
	task.delay(SETTLE, function()
		local card, current = invitation, round
		if player.Parent ~= Players then
			return
		elseif card and card.Options.IsForAll and not card.IsStarting then
			local first = next(card.Cards)
			local shown = if first then card.Cards[first] else nil
			if shown and not card.Cards[player] then
				card.Cards[player] = ask(player, shown, card.Ends, false)
				updateCards(card)
			end
		elseif
			current
			and current.Options.IsForAll
			and current.View.Phase ~= "over"
			-- They may have been here already when it began.
			and not Games.IsPlaying(player)
			and not current.Options.Asked[player]
			and current.Rules.MayJoin(current)
			and (not current.Notes.Quit[player.UserId] or current.Rules.MayReturn(current))
		then
			local host = current.Host
			local text = {
				Title = current.View.Title,
				About = (MODES[current.View.Mode or ""] or current.Rules).About,
				From = if host then Format.Sender(host) else "Staff",
				Least = 0,
			}
			local ends = Round.Now() + LATE_SECONDS
			late[player] = ends
			ask(player, text, ends, true)
			task.delay(LATE_SECONDS, function()
				if late[player] == ends then
					endLate(player)
				end
			end)
		end
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	late[player], returning[player] = nil, nil
	local card = invitation
	if card then
		card.Cards[player], card.Joined[player], card.Answered[player] = nil, nil, nil
		if next(card.Cards) and not card.IsStarting then
			updateCards(card)
		end
	end
	if round and round.Members[player] then
		remove(player, true)
	end
end)

return Games
