--!strict
--[[
	What every game has: who plays, the phase and its time, the scoreboard that their devices show, and what is done to
	people meanwhile. Games.luau runs it and the modules next to this one have the rules.

	Nothing here touches the experience's own teams, leaderstats, spawn points or tools. What is done to somebody is always
	an effect or a teleport, so it ends with the game, with their role, and when they leave.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local FreezeRay = require(Server.Services.FreezeRay)
local GameTypes = require(Server.Parent.Shared.GameTypes)
local Hold = require(Server.Hold)
local Network = require(Server.Network)
local Readings = require(Server.Services.Readings)
local Track = require(script.Parent.Track)

export type Member = {
	Player: Player,
	Row: GameTypes.Row,
	Track: Track.Track,
	--- Where they were before, to bring them back, and whether they stood on something there.
	Before: CFrame?,
	HadGround: boolean,
	--- Their living character, as of the last look.
	Parts: Characters.Parts?,
	--- When they came back to life, until they have been put where they belong.
	BackAt: number?,
	--- Server times until which nobody can tag them, and until which they can't tag anybody.
	Immune: number,
	Blocked: number,
	OutsideSince: number?,
	--- When the game last put them somewhere. Their own device takes a moment to follow.
	PutAt: number,
	--- What the rules remember about them.
	Notes: { [string]: any },
	--- Where they stood when they last walked away from it, and when that was.
	RestAt: Vector3?,
	MovedAt: number,
	--- Since when they have no living character.
	GoneSince: number?,
	--- When the game put them into ice, and the root of the body that it did that to.
	IcedAt: number,
	IcedRoot: BasePart?,
}

export type Round = {
	View: GameTypes.View,
	Rules: Rules,
	--- Whoever started it, if a person did.
	Host: Player?,
	Members: { [Player]: Member },
	--- What was asked for, such as what happens to those who are found.
	Options: { [string]: any },
	--- Seconds that it lasts once it counts.
	Seconds: number,
	--- What the rules remember about it.
	Notes: { [string]: any },
	--- What devices haven't been told yet.
	Changed: { [string]: boolean },
	ChangedRows: { [Member]: boolean },
	Gone: { number },
	SentAt: number,
	IsClosed: boolean,
}

--- The rules of a game. All of it runs on the server and may not yield.
export type Rules = {
	Title: string,
	--- One line for people who are asked to play.
	About: string,
	Least: number,
	--- Seconds before it counts.
	ReadySeconds: number,
	--- Places to start at, one for each. Without it everyone starts around the middle.
	GetPlaces: ((round: Round, count: number) -> { CFrame })?,
	--- Whether somebody can still come in.
	MayJoin: (round: Round) -> boolean,
	--- Whether that is so for somebody who was in it already and left. It must not get them out of anything.
	MayReturn: (round: Round) -> boolean,
	Prepare: (round: Round, members: { Member }) -> (),
	Start: (round: Round) -> (),
	--- Twenty times a second, before and while it counts.
	Step: (round: Round, now: number) -> (),
	Joined: (round: Round, member: Member) -> (),
	--- After somebody was taken out of it. Not when too few are left to go on.
	Left: (round: Round, member: Member) -> (),
	Died: (round: Round, member: Member) -> (),
	--- When somebody is alive again, to put them where they belong.
	Spawned: (round: Round, member: Member) -> (),
	--- When somebody moved further at once than anybody can.
	Leapt: ((round: Round, member: Member) -> ())?,
	TimeUp: (round: Round) -> (),
	--- When it no longer counts, and again when everybody is brought back, whatever ended it. For what belongs to nobody who plays.
	Over: ((round: Round) -> ())?,
	--- Whenever a game lets go of somebody, for what these rules alone have done to them.
	LetGo: ((member: Member) -> ())?,
}

local EFFECT, HOLD, FAST = "Game", "GameHold", "Speed"
--- Seconds between two updates to devices.
local SEND_INTERVAL = 0.2
--- Times the usual speed for whoever chases. Otherwise nobody who runs straight ahead could be caught.
local FASTER = 1.12
--- Seconds without being tagged after a respawn.
local SPAWN_GRACE = 3
--- Studs between somebody's middle and the ground from which on they are put down on it for the ice, from where to when they
--- stand, and that anybody looks for ground.
local HANGING, STANDING, DEEPEST = 9, 3.2, 500

--- Whose walking speed is from the game right now.
local fast: { [Player]: boolean } = {}

local Round = {}

--- The clock that everything in a game goes by.
function Round.Now(): number
	return Workspace:GetServerTimeNow()
end

--- Everyone who plays, in the order in which they joined.
function Round.All(round: Round): { Member }
	local list: { Member } = {}
	for _, member in round.Members do
		table.insert(list, member)
	end
	table.sort(list, function(a: Member, b: Member): boolean
		return a.Notes.Order < b.Notes.Order
	end)
	return list
end

--- Everyone with a role.
function Round.With(round: Round, role: string): { Member }
	local list: { Member } = {}
	for _, member in Round.All(round) do
		if member.Row.Role == role then
			table.insert(list, member)
		end
	end
	return list
end

--- "Ann", "Ann and Bob" or "Ann, Bob and 3 more".
function Round.Names(members: { Member }): string
	local first, second = members[1], members[2]
	if not first then
		return "Nobody"
	elseif not second then
		return first.Row.Name
	elseif #members == 2 then
		return `{first.Row.Name} and {second.Row.Name}`
	end
	return `{first.Row.Name}, {second.Row.Name} and {#members - 2} more`
end

------------------------------------------------------------------------------------- telling devices

--- Changes a field of what devices show.
function Round.Set(round: Round, field: string, value: any)
	(round.View :: any)[field] = value
	round.Changed[field] = true
end

--- Says that somebody's row changed.
function Round.Touch(round: Round, member: Member)
	round.ChangedRows[member] = true
end

local function push(player: Player, update: GameTypes.Update)
	Network.Push(player, "effectData", { Name = EFFECT, Data = update })
end

--- Tells devices what changed since the last time, not more often than they need. Now is for what can't wait.
function Round.Send(round: Round, isUrgent: boolean?)
	local now = os.clock()
	if not isUrgent and now - round.SentAt < SEND_INTERVAL then
		return
	end
	local update: GameTypes.Update = {}
	if next(round.Changed) then
		local set: { [string]: any } = {}
		for field in round.Changed do
			set[field] = (round.View :: any)[field]
		end
		update.Set = set
	end
	if next(round.ChangedRows) then
		local rows: { GameTypes.Row } = {}
		for member in round.ChangedRows do
			table.insert(rows, member.Row)
		end
		update.Rows = rows
	end
	if #round.Gone > 0 then
		update.Gone = round.Gone
	end
	if not (update.Set or update.Rows or update.Gone) then
		return
	end
	round.SentAt = now
	round.Changed, round.ChangedRows, round.Gone = {}, {}, {}
	for player in round.Members do
		push(player, update)
	end
end

--- Shows somebody large words.
function Round.Call(member: Member, tone: "good" | "bad" | "plain", text: string, detail: string?)
	push(member.Player, { Call = { Text = text, Detail = detail, Tone = tone } })
end

--- Tells somebody how near something bad is, from 0 for not at all to 4. Only when that is something else than before.
function Round.Warn(member: Member, danger: number)
	if (member.Notes.Danger or 0) ~= danger then
		member.Notes.Danger = danger
		push(member.Player, { Danger = danger })
	end
end

--- Shows everybody a short line.
function Round.Note(round: Round, text: string)
	for player in round.Members do
		push(player, { Note = text })
	end
end

function Round.Hint(member: Member, places: { Vector3 })
	push(member.Player, { Hints = places })
end

--- Begins a phase that lasts so many seconds.
function Round.Begin(round: Round, phase: GameTypes.Phase, seconds: number)
	local now = Round.Now()
	Round.Set(round, "Phase", phase)
	Round.Set(round, "At", now)
	Round.Set(round, "Ends", now + seconds)
	Round.Send(round, true)
end

--------------------------------------------------------------------------------------------- scores

--- Lets somebody's score count up, or stops it where it is.
function Round.Count(round: Round, member: Member, isOn: boolean)
	local row, now = member.Row, Round.Now()
	if row.Since then
		row.Score += math.max(now - row.Since, 0)
	end
	row.Since = if isOn then now else nil
	Round.Touch(round, member)
end

function Round.SetRole(round: Round, member: Member, role: string)
	member.Row.Role = role
	-- Nobody has had time to walk away in a new one yet.
	member.MovedAt = Round.Now()
	Round.Touch(round, member)
end

--- Ends what counts, with who won. Everybody can look at that for a moment before they are brought back. Honors are what else is
--- worth a line, such as who held out the longest.
function Round.Finish(
	round: Round,
	title: string,
	detail: string,
	winners: { Member },
	honors: { GameTypes.Honor }?
)
	if round.View.Phase == "over" or round.IsClosed then
		return
	end
	for _, member in round.Members do
		if member.Row.Since then
			Round.Count(round, member, false)
		end
	end
	local ids: { number } = {}
	for index = 1, math.min(#winners, 3) do
		ids[index] = winners[index].Player.UserId
	end
	Round.Set(
		round,
		"Result",
		{ Title = title, Detail = detail, Winners = ids, Honors = honors } :: GameTypes.Result
	)
	Round.Begin(round, "over", 0)
end

------------------------------------------------------------------------------- what is done to people

--- Whether somebody is held for the game.
function Round.IsHeld(member: Member): boolean
	return Effects.Has(member.Player, HOLD)
end

--- Holds somebody where they are until Release, also after a respawn.
function Round.Hold(member: Member)
	Effects.Start(member.Player, HOLD, function(parts, player)
		return Hold.Start(player, parts)
	end)
end

function Round.Release(member: Member)
	Effects.Stop(member.Player, HOLD)
end

--- Makes somebody a little faster, unless staff have set their speed. It is the same effect as that of the speed command,
--- so that neither ever takes the other's speed for the usual one.
function Round.SetFast(member: Member, isFast: boolean)
	local player = member.Player
	if isFast and not Effects.Has(player, FAST) then
		fast[player] = Effects.Start(player, FAST, function(parts)
			local humanoid = parts.Humanoid
			local before = humanoid.WalkSpeed
			local faster = before * FASTER
			humanoid.WalkSpeed = faster
			return function()
				-- The experience may have changed it since, and then it knows better.
				if math.abs(humanoid.WalkSpeed - faster) < 0.01 then
					humanoid.WalkSpeed = before
				end
			end
		end)
		-- It ends with the game.
		Effects.MarkPassing(player, FAST)
	elseif not isFast and fast[player] then
		fast[player] = nil
		Effects.Stop(player, FAST)
	end
end

-- Whoever ends that effect or replaces it with one of their own, such as staff, has the say from then on.
Effects.Changed:Connect(function(player, name, isOn)
	if name == FAST and not isOn then
		fast[player] = nil
	end
end)

--- Puts somebody into a block of ice, for the rest of the game unless Thaw comes first.
function Round.Encase(round: Round, member: Member)
	local parts = member.Parts
	if parts then
		local now = Round.Now()
		member.IcedAt, member.IcedRoot = now, parts.Root
		-- Nobody could get to somebody who hangs high in the air to free them.
		local place = parts.Root.Position
		local floor = Workspace:Raycast(place, Vector3.new(0, -DEEPEST, 0), Readings.SolidParams())
		local scale = parts.Character:GetScale()
		if floor and floor.Distance > HANGING * scale then
			Characters.Teleport(
				member.Player,
				parts.Root.CFrame - Vector3.new(0, floor.Distance - STANDING * scale, 0),
				"kept"
			)
		end
		FreezeRay.Encase(member.Player, parts, math.max(round.View.Ends - now, 1))
	end
end

--- Whether somebody is still in the ice that they were put into. Staff can let them out as well.
function Round.IsIced(member: Member): boolean
	return FreezeRay.IsFrozen(member.Player)
end

function Round.Thaw(member: Member)
	if member.IcedRoot then
		member.IcedRoot = nil
		FreezeRay.Thaw(member.Player)
	end
end

--- Puts somebody somewhere, and gives them a moment there.
function Round.Put(member: Member, place: CFrame)
	if Characters.Teleport(member.Player, place, "kept") then
		Track.Clear(member.Track)
		member.OutsideSince = nil
		member.PutAt = Round.Now()
	end
	member.Immune = math.max(member.Immune, Round.Now() + SPAWN_GRACE)
end

--- Back to the middle, for those who left the field or were gone. Not all to the same spot.
function Round.PutInMiddle(round: Round, member: Member)
	local angle = math.random() * 2 * math.pi
	local aside = Vector3.new(math.cos(angle), 0, math.sin(angle)) * 4
	local middle = round.View.Middle
	if Track.IsBlocked(middle, middle + aside * 1.5) then
		aside = Vector3.zero
	end
	Round.Put(member, CFrame.new(middle + aside))
end

--- Ends everything that a game does to somebody.
function Round.LetGo(member: Member)
	Round.Release(member)
	Round.SetFast(member, false)
	Round.Thaw(member)
end

--- Whether somebody has hardly moved for so many seconds, such as when they are away from their device.
function Round.IsIdle(round: Round, member: Member, seconds: number): boolean
	return Round.Now() - math.max(member.MovedAt, round.View.At) >= seconds
end

--- Somebody at random from a list, or nil.
function Round.Pick(list: { Member }): Member?
	return if #list > 0 then list[math.random(#list)] else nil
end

return Round
