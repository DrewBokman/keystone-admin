--!strict
--[[
	The fight against a giant that looks like somebody, for ;boss. There is one at a time.

		local problem = Boss.Start({ Owner = player, Name = "Bob", UserId = 1, Player = bob, Difficulty = 3, ... })
		Boss.Stop()

	The giant only exists as numbers and as boxes that nobody sees, see Body. Devices draw it from its avatar by the shared clock, see
	Client/Effects/Boss, and get to know what it does as acts, see Shared/BossTimeline. What it does next is up to Mind, where it
	can go to Field, whom it hits to Blows, and what that does to people to Fighters. In here is what holds it together: the time, its
	health, its weak spots and its phases, and how it ends.

	Everybody can hurt it about equally: with the blaster of the fight, or with whatever tools the experience has, as far as those hurt
	bodies with a Humanoid. Its health is a share of one that grows with how many people really fight, so that nobody has to
	choose it.

	Nothing here hurts a character of the experience, moves a thing of the map, or is still there after the fight.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Blaster = require("@self/Blaster")
local Blows = require("@self/Blows")
local Body = require("@self/Body")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Dangers = require("@Server/Services/Dangers")
local Effects = require("@Server/Effects")
local Field = require("@self/Field")
local Fighters = require("@self/Fighters")
local Games = require("@Features/Games/Server/Games")
local Harm = require("@Server/Services/Harm")
local Mind = require("@self/Mind")
local Minions = require("@self/Minions")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Timeline = require("@Features/Boss/Shared/BossTimeline")
local Undead = require("@Features/Games/Server/Undead")

type Fighter = Fighters.Fighter

export type Options = {
	--- Whoever starts it, whose role says who is taken along.
	Owner: Player,
	--- Whom it looks like: a user, and their player when they are here.
	UserId: number,
	Name: string,
	Player: Player?,
	Difficulty: number,
	--- Who is in it, and whether that is everybody, so that whoever joins the server is as well.
	Players: { Player },
	IsForAll: boolean,
	--- In front of whom it comes.
	Root: CFrame,
}

type Fight = {
	Options: Options,
	--- Role level of the owner when it began.
	Level: number,
	--- What devices know of it, always up to date. Client/Effects/Boss describes it.
	Params: { [string]: any },
	Body: Body.Body,
	Mind: Mind.Mind,
	Minions: Minions.Minions,
	Home: Vector3,
	All: { [Player]: Fighter },
	--- By user, those who have left the server. They come back as they were.
	Gone: { [number]: Fighter },
	--- Those who may join it by themselves.
	Named: { [Player]: boolean },
	--- What is left of its health, from 1 to 0, and how much one point of damage is of that.
	Health: number,
	Most: number,
	Phase: number,
	--- What is left of the weak spot that shows, from 1 to 0, and when the next one does.
	WeakIndex: number,
	WeakLeft: number,
	WeakAt: number,
	--- What it has to do as soon as it can.
	Next: Timeline.Kind?,
	Act: Timeline.Act,
	--- What it did before that.
	Before: Timeline.Act?,
	Judged: { Blows.Judged },
	--- Studs per second that people go here.
	Walk: number,
	--- What its beam goes for, and where it hits something on the way there.
	Goal: Vector3?,
	Spot: Vector3?,
	--- When somebody was last near enough to fight.
	SeenAt: number,
	--- What wasn't sent yet, and when something was.
	News: { [string]: any },
	SentAt: number,
	Shots: { any },
	--- How it ended, once it has.
	IsOver: boolean,
	Thread: thread?,
}

local EFFECT = "Boss"
--- Seconds between two looks at everything, between moving its boxes, and between two messages to devices.
local TICK, MOVES, SENDS = 0.05, 0.1, 0.1
--- Seconds that a fight takes at most, and without anybody near.
local LONGEST, ALONE = 9 * 60, 40
--- Studs around its start in which it stays, and around itself in which it goes for people.
local REACH, SEES = 150, 330
--- By difficulty, damage that it takes from one person who fights well.
local TOUGH = { 2600, 3600, 4800, 6200, 8000 }
--- How its health grows with the number of people, and seconds in which somebody counts who has done something.
local GROWS, ACTIVE = 0.88, 40
--- Damage of a shot, how much more a weak spot takes and everything while it is down, and the part of its health that a weak spot has.
local SHOT, WEAK, DOWN, SPOT = 10, 2.2, 1.6, 0.07
--- Studs next to it, for the usual size, at which a shot still counts, since devices draw it a moment off.
local NEAR = 1
--- Seconds after a weak spot is gone until the next one shows.
local HEALS = 7
--- The most that one blow of a tool of the experience does, seconds in which it counts for whoever used one, and studs away.
local FOREIGN, USED, FAR = 45, 2, 400
--- Studs per second of the end of its beam, by difficulty. People run 16.
local BEAMS = { 7, 9, 10.5, 12, 13.5 }
--- Small bots that it calls at once, by difficulty, and the most of them in the fight.
local CALLS, MOST_BOTS = { 3, 4, 6, 8, 10 }, 14
--- Shots that others get to see in one message.
local MOST_SHOTS = 24
--- How many are named in the end.
local BEST = 5
--- Acts that nothing interrupts: it is in the air, runs or is just coming.
local WHOLE: { [string]: boolean } = {
	drop = true,
	climb = true,
	leap = true,
	charge = true,
	roar = true,
	stagger = true,
	fall = true,
	leave = true,
}

--- Studs per second that people usually walk, and below which somebody rather stands.
local WALKS, SLOWEST = 16, 6
--- How high somebody has to jump to get over a ring, in studs and as the power of a jump.
local LEAST_JUMP, LEAST_POWER = 4, 42

local LEVEL = Vector3.new(1, 0, 1)

local Boss = {}

local current: Fight? = nil
--- Whether an avatar is on its way for a fight, and whether somebody has stopped that.
local loading: { IsStopped: boolean }? = nil
local lastId = 0
local random = Random.new()

------------------------------------------------------------------------------------- telling devices

--- What one device needs to know at the start.
local function describe(fight: Fight, player: Player): { [string]: any }
	local params = table.clone(fight.Params)
	params.Rows = Fighters.Rows(fight.All)
	local own = fight.All[player]
	params.Own = { MayJoin = own ~= nil, IsIn = own ~= nil and own.IsIn }
	return params
end

local function show(fight: Fight, player: Player)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, describe(fight, player), true)
end

local function tell(data: { [string]: any }, only: Player?)
	for _, player in if only then { only } else Players:GetPlayers() do
		if Effects.Has(player, EFFECT) then
			Network.Push(player, "effectData", { Name = EFFECT, Data = data })
		end
	end
end

--- Notes that something is new for everybody. It is sent with the next message.
local function note(fight: Fight, field: string, value: any)
	fight.Params[field] = value
	fight.News[field] = value
end

local function send(fight: Fight, now: number)
	if now - fight.SentAt < SENDS then
		return
	end
	local rows = Fighters.News(fight.All)
	if #rows > 0 then
		fight.News.Rows = rows
	end
	if #fight.Shots > 0 then
		fight.News.Shots = fight.Shots
		fight.Shots = {}
	end
	if next(fight.News) then
		fight.SentAt = now
		local news = fight.News
		fight.News = {}
		tell(news)
	end
end

------------------------------------------------------------------------------------- what it does

--- Whether somebody can get over a ring, as far as the experience lets people jump.
local function canJump(humanoid: Humanoid): boolean
	return if humanoid.UseJumpPower
		then humanoid.JumpPower >= LEAST_POWER
		else humanoid.JumpHeight >= LEAST_JUMP
end

--- What it sees, for its next idea.
local function view(fight: Fight, now: number): Mind.View
	local act = fight.Act
	local stand = Timeline.Frame(act, now - act.At, fight.Body.Size)
	local look = stand.LookVector
	local targets: { Mind.Target } = {}
	local speeds: { number }, jumpers = {}, 0
	for _, fighter in Fighters.With(fight.All, "up") do
		local parts = fighter.Parts
		if parts then
			-- Whoever can't walk at all right now says nothing about the others.
			if parts.Humanoid.WalkSpeed >= SLOWEST then
				table.insert(speeds, parts.Humanoid.WalkSpeed)
			end
			jumpers += if canJump(parts.Humanoid) then 1 else 0
		end
		if parts and ((parts.Root.Position - stand.Position) * LEVEL).Magnitude < SEES then
			table.insert(targets, { Place = parts.Root.Position, Feet = fighter.Feet })
		end
	end
	table.sort(speeds)
	return {
		Place = stand.Position,
		Yaw = math.atan2(-look.X, -look.Z),
		Size = fight.Body.Size,
		Leg = fight.Body.Skeleton.Leg,
		Home = fight.Home,
		Reach = REACH,
		Targets = targets,
		Difficulty = fight.Options.Difficulty,
		Phase = fight.Phase,
		Walk = math.min(speeds[math.ceil(#speeds / 2)] or WALKS, WALKS),
		CanJump = jumpers * 2 >= #targets,
		Calls = math.clamp(MOST_BOTS - fight.Minions:Count(), 0, CALLS[fight.Options.Difficulty]),
		Now = now,
	}
end

--- Lets it begin something.
local function begin(fight: Fight, act: Timeline.Act, now: number)
	lastId += 1
	act.Id, act.At = lastId, now
	fight.Before, fight.Act, fight.Goal, fight.Spot = fight.Act, act, nil, nil
	fight.Params.Spot = nil
	for index = #fight.Judged, 1, -1 do
		local before = fight.Judged[index].Act
		if not Timeline.GoesOn(before, now - before.At) then
			table.remove(fight.Judged, index)
		end
	end
	note(fight, "Act", act)
	-- Every moment that they learn later is one less to get away.
	fight.SentAt = -math.huge
	local judged = Blows.Judge(act, fight.Body.Size)
	if judged then
		table.insert(fight.Judged, judged)
		-- Bots of others keep away from it.
		Dangers.Note(EFFECT, act.Place, 40 * fight.Body.Size, judged.Ends - now)
	end
end

--- People as those whom the small bots hunt.
local function preyOf(fight: Fight): { Minions.Target }
	local list: { Minions.Target } = {}
	for _, fighter in Fighters.With(fight.All, "up") do
		if fighter.Parts then
			table.insert(list, { Key = fighter.Player, Parts = fighter.Parts :: Characters.Parts })
		end
	end
	return list
end

--- Moves the end of its beam after whoever is nearest to that.
local function aimBeam(fight: Fight, now: number, delta: number)
	local act, body = fight.Act, fight.Body
	local t = now - act.At
	local hits = Timeline.HitAt(act)
	if act.Kind ~= "beam" or t < hits - 0.3 or t > hits + Timeline.BEAM then
		return
	end
	local goal = fight.Goal or act.Place + Timeline.Look(act.Yaw) * 24 * body.Size
	local nearest: Vector3?, least = nil, math.huge
	for _, fighter in Fighters.With(fight.All, "up") do
		local away = ((fighter.Feet - goal) * LEVEL).Magnitude
		if fighter.Parts and away < least then
			nearest, least = fighter.Feet, away
		end
	end
	if nearest and fight.Goal then
		local way = (nearest - goal) * LEVEL
		local speed = BEAMS[fight.Options.Difficulty]
			* (if fight.Phase >= Timeline.PHASES then 1.15 else 1)
			* (fight.Walk / WALKS)
		goal += if way.Magnitude > 0.1
			then way.Unit * math.min(speed * delta, way.Magnitude)
			else Vector3.zero
		goal = Vector3.new(goal.X, nearest.Y, goal.Z)
	end
	-- Its head only turns so far. Whoever gets behind it is out of the beam.
	local yaw = Timeline.Between(act.Yaw, Timeline.Toward(act.Place, goal))
	if math.abs(yaw) > Timeline.BEAM_TURNS then
		local flat = math.max(((goal - act.Place) * LEVEL).Magnitude, 1)
		local look = Timeline.Look(act.Yaw + math.clamp(yaw, -Timeline.BEAM_TURNS, Timeline.BEAM_TURNS))
		goal = Vector3.new(act.Place.X, goal.Y, act.Place.Z) + look * flat
	end
	fight.Goal = goal
	local eyes = body:Eyes()
	local way = goal + Vector3.new(0, 0.2, 0) - eyes
	local wall = Field.Cast(eyes, way * 1.02)
	local spot = wall or Field.Ground(goal, body.Size) or goal
	fight.Spot = spot
	fight.Params.Spot, fight.News.Spot = spot, spot
	if t >= hits then
		Blows.Burn(fight.All, spot, now, body.Size, fight.Options.Difficulty)
	end
end

--- What happens in the middle of an act, once.
local function during(fight: Fight, now: number)
	local act = fight.Act
	local t = now - act.At
	if act.Kind == "call" and not act.Seconds and t * act.Pace > 0.9 then
		-- Noted on the act, which devices have already.
		act.Seconds = 0
		local difficulty = fight.Options.Difficulty
		local room = MOST_BOTS - fight.Minions:Count()
		fight.Minions:Call(math.min(CALLS[difficulty], room))
	elseif act.Kind == "roar" and not act.Seconds and t * act.Pace > 0.95 then
		act.Seconds = 0
		Blows.Shove(fight.All, act.Place, 34 * fight.Body.Size, now)
	end
end

------------------------------------------------------------------------------------- hurting it

--- How much damage all of its health is right now.
local function toughness(fight: Fight, now: number): number
	local count = 0
	for _, fighter in fight.All do
		if now - fighter.ActedAt < ACTIVE then
			count += 1
		end
	end
	return TOUGH[fight.Options.Difficulty] * math.max(count, 1) ^ GROWS
end

--- Whether it can be hurt now.
local function isOpen(fight: Fight, now: number): boolean
	local kind = fight.Act.Kind
	if fight.IsOver or kind == "roar" or fight.Next == "roar" then
		return false
	end
	return kind ~= "drop" and kind ~= "climb" or now - fight.Act.At > Timeline.ROARS
end

--- Whether its weak spot shows.
local function isWeakOpen(fight: Fight, now: number): boolean
	return now >= fight.WeakAt and fight.WeakLeft > 0 and isOpen(fight, now)
end

--- Takes some of its health. Returns how much of the damage counted.
local function hurt(fight: Fight, fighter: Fighter, damage: number, isWeak: boolean, now: number): number
	fighter.ActedAt = now
	damage = Fighters.Spend(fighter, damage, now)
	if damage <= 0 or not isOpen(fight, now) then
		return 0
	end
	-- Slowly, or it would jump when somebody begins to fight.
	fight.Most += (toughness(fight, now) - fight.Most) * 0.08
	if isWeak then
		damage *= WEAK
	elseif fight.Act.Kind == "stagger" then
		damage *= DOWN
	end
	local floor = Timeline.TURNS[fight.Phase] or 0
	local before = fight.Health
	fight.Health = math.max(before - damage / fight.Most, floor)
	local lost = before - fight.Health
	fighter.Damage += lost
	note(fight, "Health", fight.Health)
	if fight.Health <= floor then
		if floor > 0 then
			fight.Next = "roar"
		else
			Boss.Finish(true)
			return damage
		end
	elseif isWeak then
		fight.WeakLeft = math.max(fight.WeakLeft - damage / fight.Most / SPOT, 0)
		if fight.WeakLeft == 0 then
			fighter.Broken += 1
			fight.Next = "stagger"
		end
		note(fight, "Weak", { Index = fight.WeakIndex, Left = fight.WeakLeft, At = fight.WeakAt })
	end
	return damage
end

--- How the giant stood when what somebody sees was sent to them, since that is what they aim at.
local function seenBy(fight: Fight, player: Player): Body.Past
	local at = Workspace:GetServerTimeNow() - Fighters.PingOf(player)
	local before = fight.Before
	local act = if before and at < fight.Act.At then before else fight.Act
	return fight.Body:Past(act, at - act.At, fight.Spot)
end

--- What a ray hits of the fight before something solid that is so many studs away: the giant or one of its bots.
local function hitBy(
	fight: Fight,
	seen: Body.Past,
	from: Vector3,
	way: Vector3,
	ends: number
): (string?, number, Copies.Copy?)
	local kind: string?, at = nil, ends
	local part, along = fight.Body:Cast(seen, from, way, NEAR * fight.Body.Size)
	if part and along < at and not fight.IsOver then
		kind, at = "boss", along
	end
	if fight.Minions:Count() > 0 then
		local copy, nearer = Copies.Find(from, way, at, Copies.BODY + 0.7)
		if copy and fight.Minions:Has(copy) then
			return "bot", nearer, copy
		end
	end
	return kind, at, nil
end

Blaster.See = function(player, from, way, ends)
	local fight = current
	if not fight then
		return ends
	end
	local _, at = hitBy(fight, seenBy(fight, player), from, way, ends)
	return at
end

Blaster.Shoot = function(player, from, way, ends)
	local fight = current
	local fighter = if fight then fight.All[player] else nil
	if not fight or not fighter or fight.IsOver then
		return { Ok = false, Message = "The fight is over." } :: any
	elseif fighter.State ~= "up" then
		return { Ok = false, Message = "You can't shoot right now." } :: any
	end
	local now = Workspace:GetServerTimeNow()
	local seen = seenBy(fight, player)
	local kind, at, copy = hitBy(fight, seen, from, way, ends)
	local place = from + way * at
	local damage: number? = nil
	if copy then
		fighter.ActedAt = now
		local spent = Fighters.Spend(fighter, SHOT, now)
		if spent > 0 then
			Copies.Hurt(
				copy,
				spent,
				if Copies.HealthOf(copy) <= spent then way * 34 + Vector3.new(0, 20, 0) else nil
			)
		end
		damage = spent
	elseif kind then
		-- How near its way comes to the spot.
		local spot = fight.Body:WeakPlace(seen, fight.WeakIndex)
		local along = math.min((spot - from):Dot(way), at + 3 * fight.Body.Size)
		local isWeak = isWeakOpen(fight, now)
			and (from + way * along - spot).Magnitude <= Timeline.WEAK_REACH * fight.Body.Size
		damage = hurt(fight, fighter, SHOT, isWeak, now)
		kind = if isWeak then "weak" else kind
	end
	if #fight.Shots < MOST_SHOTS and not Effects.Has(player, "Invisible") then
		table.insert(fight.Shots, { UserId = player.UserId, At = place, Kind = kind })
	end
	return { Ok = true, At = place, Kind = kind, Damage = damage }
end

--- Counts what tools of the experience did to it.
local function takeHits(fight: Fight, now: number)
	local lost, owner = fight.Body:TakeHits()
	if lost <= 0 then
		return
	end
	local fighter = if owner then fight.All[owner] else nil
	if not owner then
		-- Whoever used something of the experience last, right before.
		local latest = now - USED
		for _, other in fight.All do
			local parts, usedAt = other.Parts, other.UsedAt
			if
				other.State == "up"
				and parts
				and usedAt > latest
				and (parts.Root.Position - fight.Body.Stand.Position).Magnitude < FAR
			then
				fighter, latest = other, usedAt
			end
		end
	end
	if fighter and fighter.State == "up" then
		local damage = hurt(fight, fighter, math.min(lost, FOREIGN), false, now)
		if damage > 0 then
			tell({ Hit = { Damage = damage } }, fighter.Player)
		end
	end
end

------------------------------------------------------------------------------------- the people

--- Whether whoever began it may take somebody along without asking them.
local function takes(fight: Fight, player: Player): boolean
	return player == fight.Options.Owner or Harm.MayDefeat(fight.Options.Owner, fight.Level, player)
end

local function add(fight: Fight, player: Player)
	local before = fight.Gone[player.UserId]
	if not fight.All[player] and (fight.Options.IsForAll or fight.Named[player] or before) then
		local isIn = takes(fight, player)
		if before then
			fight.Gone[player.UserId] = nil
			Fighters.Return(before, player)
			isIn = before.IsIn
		end
		fight.All[player] = before or Fighters.New(player, isIn, Workspace:GetServerTimeNow())
		-- Whoever sees it already was told that they can't join.
		tell({ Own = { MayJoin = true, IsIn = isIn } }, player)
	end
end

--- Gives blasters to who fights, and takes them from who doesn't.
local function equip(fight: Fight)
	for player, fighter in fight.All do
		local has = Blaster.IsArmed(player)
		if fighter.State == "up" and not has and fighter.Parts then
			if Blaster.Tools.Give(player, player, SHOT) then
				Blaster.TakeOut(player, fighter.Parts)
			end
		elseif has and (fighter.State == "away" or fighter.State == "out") then
			Blaster.Tools.Take(player)
		end
	end
end

--- Notes who uses tools of the experience, since those seldom say whose blow it was.
local function watchTools(fight: Fight, now: number)
	for _, fighter in fight.All do
		local character = if fighter.Parts then fighter.Parts.Character else nil
		local tool = character and character:FindFirstChildOfClass("Tool")
		if tool and not Blaster.IsOurs(tool) then
			-- Holding one is enough, since a sword also hits while nobody clicks.
			fighter.UsedAt = now
		end
	end
end

------------------------------------------------------------------------------------- its end

--- The best helpers, for everybody to see.
local function rank(fight: Fight): { any }
	local list: { Fighter } = {}
	local all = 0
	for player, fighter in fight.All do
		all += fighter.Damage
		if not Effects.Has(player, "Invisible") and (fighter.Damage > 0 or fighter.Helps > 0) then
			table.insert(list, fighter)
		end
	end
	local function worth(fighter: Fighter): number
		return fighter.Damage / math.max(all, 1e-6) + fighter.Helps * 0.03 + fighter.Broken * 0.02
	end
	table.sort(list, function(a, b)
		local first, second = worth(a), worth(b)
		return if first == second then a.Player.UserId < b.Player.UserId else first > second
	end)
	local rows = {}
	for index = 1, math.min(#list, BEST) do
		local fighter = list[index]
		table.insert(rows, {
			UserId = fighter.Player.UserId,
			Name = fighter.Player.DisplayName,
			Share = math.floor(fighter.Damage / math.max(all, 1e-6) * 100 + 0.5),
			Broken = fighter.Broken,
			Helps = fighter.Helps,
		})
	end
	return rows
end

--- Takes everything from everybody that the fight gave them.
local function release(fight: Fight)
	for player, fighter in fight.All do
		Fighters.LetGo(fighter)
		Blaster.Tools.Take(player)
	end
	fight.Minions:End()
	Dangers.Forget(EFFECT)
end

--- Nothing is left of it, at once.
local function finish()
	if loading then
		loading.IsStopped = true
	end
	local fight = current
	if not fight then
		return
	end
	current = nil
	release(fight)
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
	fight.Body:Destroy()
	if fight.Thread and fight.Thread ~= coroutine.running() then
		task.cancel(fight.Thread)
	end
end

--- Ends the fight where everybody sees it: the giant falls, or it is gone with a jump. Why is what people read when they didn't win.
function Boss.Finish(isWon: boolean, why: string?)
	local fight = current
	if not fight or fight.IsOver then
		return
	end
	fight.IsOver = true
	local now = Workspace:GetServerTimeNow()
	local seen = view(fight, now)
	local act = fight.Mind:Make(seen, if isWon then "fall" else "leave")
	act.Pace = 1
	-- In the middle of a leap, or before it has come, it is in the air or in the ground.
	local before = fight.Act
	local ground = if before.Kind == "leap" and before.Spots then before.Spots[1] else before.Place
	if before.Kind == "leap" or before.Kind == "drop" or before.Kind == "climb" then
		act.Place, act.Off = ground, act.Place - ground
	end
	table.clear(fight.Judged)
	local best = rank(fight)
	begin(fight, act, now)
	note(fight, "Health", if isWon then 0 else fight.Health)
	note(fight, "Over", {
		IsWon = isWon,
		At = now,
		Text = why or "Everybody did their part.",
		Best = best,
	})
	fight.SentAt = -math.huge
	fight.Body:Fade()
	release(fight)
	send(fight, now)
end

--- Whether it is lost by now, and why.
local function whyLost(fight: Fight, now: number, targets: number): string?
	if targets > 0 then
		fight.SeenAt = now
	end
	if now > fight.Params.Ends then
		return "Time ran out."
	elseif
		next(fight.All)
		and Fighters.CountHope(fight.All) == 0
		and #Fighters.With(fight.All, "out") > 0
	then
		return "Nobody was left standing."
	elseif
		next(fight.All)
		and Fighters.CountHope(fight.All) == 0
		and #Fighters.With(fight.All, "down") > 0
	then
		return "Everybody was down."
	elseif now - fight.SeenAt > ALONE then
		return "Nobody was there to fight."
	end
	return nil
end

------------------------------------------------------------------------------------- the clock

--- One look at everything.
local function step(fight: Fight, now: number, delta: number, isMoving: boolean, isSlow: boolean)
	local body, act = fight.Body, fight.Act
	body:Update(act, now - act.At, fight.Spot)
	if fight.IsOver then
		send(fight, now)
		return
	end
	if isMoving then
		body:Move()
	end
	Fighters.Step(fight.All, now, delta)
	aimBeam(fight, now, delta)
	for index = #fight.Judged, 1, -1 do
		local judged = fight.Judged[index]
		Blows.Step(judged, fight.All, now, body.Size, fight.Options.Difficulty)
		if now > judged.Ends then
			table.remove(fight.Judged, index)
		end
	end
	during(fight, now)
	watchTools(fight, now)
	takeHits(fight, now)
	if fight.IsOver then
		return
	end
	if isSlow then
		for _, player in Players:GetPlayers() do
			if Permissions.IsKnown(player) then
				add(fight, player)
			end
		end
		equip(fight)
	end
	if isMoving and fight.Minions:IsBusy() then
		fight.Minions:Watch(preyOf(fight), now)
		for _, fighter in Fighters.With(fight.All, "up") do
			local place = if fighter.Parts then fighter.Parts.Root.Position else nil
			local from = if place and Fighters.CanBeHit(fighter, now)
				then fight.Minions:Touches(place)
				else nil
			if from then
				Blows.Touch(fighter, from, now, fight.Options.Difficulty)
			end
		end
	end

	-- What it does next.
	local isDone = now - act.At >= Timeline.Length(act)
	if isDone or fight.Next and not WHOLE[act.Kind] then
		local seen = view(fight, now)
		fight.Walk = seen.Walk
		local why = whyLost(fight, now, #seen.Targets)
		if why then
			Boss.Finish(false, why)
			return
		end
		if act.Kind == "stagger" then
			fight.WeakIndex = fight.WeakIndex % #Timeline.WEAK + 1
			fight.WeakLeft, fight.WeakAt = 1, now + HEALS
			note(fight, "Weak", { Index = fight.WeakIndex, Left = 1, At = fight.WeakAt })
		end
		local wanted = fight.Next
		-- A phase can end right when a weak spot breaks. Then it goes down after it has roared.
		fight.Next = if wanted == "roar" and fight.WeakLeft == 0 then "stagger" else nil
		if wanted == "roar" then
			fight.Phase += 1
			note(fight, "Phase", fight.Phase)
		end
		begin(fight, if wanted then fight.Mind:Make(seen, wanted) else fight.Mind:Next(seen), now)
	end
	send(fight, now)
end

local function play(fight: Fight)
	local last = Workspace:GetServerTimeNow()
	local movesAt, looksAt = 0, 0
	local problems = 0
	while current == fight do
		local now = Workspace:GetServerTimeNow()
		local isMoving, isSlow = now >= movesAt, now >= looksAt
		movesAt = if isMoving then now + MOVES else movesAt
		looksAt = if isSlow then now + 0.5 else looksAt
		-- Whatever goes wrong, people have to be let go of in the end.
		local delta = math.min(now - last, 0.25)
		local worked, problem = pcall(step, fight, now, delta, isMoving, isSlow)
		if not worked then
			problems += 1
			if problems == 1 then
				warn(`[Keystone] Something went wrong in a boss fight: {problem}`)
			elseif problems > 20 then
				break
			end
		end
		last = now
		if fight.IsOver and now > fight.Act.At + Timeline.Length(fight.Act) + Timeline.AFTER then
			break
		end
		task.wait(TICK)
	end
	if current == fight then
		finish()
	end
end

------------------------------------------------------------------------------------- for commands

--- What is on, as something that stands for it, or nil.
function Boss.Get(): any
	return if current and not current.IsOver then current else loading
end

--- Starts one. Yields while the avatar loads. Returns why it can't be, or nil and how tall it is.
function Boss.Start(options: Options): (string?, number)
	if loading or current and not current.IsOver then
		return "There is a boss already. Wait until the fight is over, or use stopboss.", 0
	elseif Games.IsOn() then
		return `A game is on. Wait until it is over, or use stopgame.`, 0
	end
	-- They may be gone when the avatar is here.
	local level = Permissions.GetRole(options.Owner).Level
	local place, tall = Field.Choose(options.Root)
	if not place then
		return "There is no room for a giant here. Go to a wide, flat place under the open sky and try again.",
			0
	end
	local mine = { IsStopped = false }
	loading = mine
	local avatar = Body.Load(options.Player, options.UserId)
	loading = nil
	if not avatar then
		return `The avatar of {options.Name} could not be loaded. Try again in a moment.`, 0
	elseif mine.IsStopped then
		avatar.Parts.Character:Destroy()
		return "Somebody stopped it before it began.", 0
	end
	-- One that is over may still be falling to pieces.
	finish()

	local body = Body.Raise(avatar, tall)
	local now = Workspace:GetServerTimeNow()
	local seed = random:NextInteger(1, 1000000)
	local yaw = Timeline.Toward(place, options.Root.Position)
	lastId += 1
	-- Under a roof nothing can fall from the sky.
	local isInside = Field.IsInside(place)
	local act: Timeline.Act = {
		Id = lastId,
		Kind = if isInside or random:NextNumber() < 0.35 then "climb" else "drop",
		At = now + 0.4,
		Place = place,
		From = yaw,
		Yaw = yaw,
		Pace = 1,
	}
	local named: { [Player]: boolean } = {}
	for _, player in options.Players do
		named[player] = true
	end
	local fight: Fight = {
		Options = options,
		Level = level,
		Params = {
			Title = `Giant {options.Name}`,
			Difficulty = options.Difficulty,
			Size = body.Size,
			Seed = seed,
			Folder = body.Folder,
			Look = body.Look,
			Count = body.Count,
			At = now,
			Ends = now + LONGEST,
			Health = 1,
			Phase = 1,
			Act = act,
			Weak = { Index = 1, Left = 1, At = act.At + Timeline.Length(act) },
		},
		Body = body,
		Mind = Mind.New(seed),
		Minions = Minions.New(options.Owner, options.Player, function(parts)
			Undead.Dress(parts, seed % 4)
		end),
		Home = place,
		All = {},
		Gone = {},
		Named = named,
		Health = 1,
		Most = TOUGH[options.Difficulty],
		Phase = 1,
		WeakIndex = 1,
		WeakLeft = 1,
		WeakAt = act.At + Timeline.Length(act),
		Next = nil,
		Act = act,
		Before = nil,
		Judged = {},
		Walk = WALKS,
		Goal = nil,
		Spot = nil,
		SeenAt = now + 10,
		News = {},
		SentAt = 0,
		Shots = {},
		IsOver = false,
		Thread = nil,
	}
	current = fight
	table.insert(fight.Judged, Blows.Judge(act, body.Size) :: Blows.Judged)
	for _, player in Players:GetPlayers() do
		if Permissions.IsKnown(player) then
			add(fight, player)
		end
		show(fight, player)
	end
	fight.Thread = task.spawn(play, fight)
	return nil, tall
end

--- Ends what is on, with a jump out of the map. Returns false when nothing is.
function Boss.Stop(): boolean
	if loading then
		loading.IsStopped = true
		return true
	elseif not current or current.IsOver then
		return false
	end
	Boss.Finish(false, "The fight was stopped.")
	return true
end

--- Ends it at once, without anything to see.
Boss.Clear = finish

--- How many are in it by now.
function Boss.CountFighters(): number
	local fight = current
	local count = 0
	for _, fighter in if fight then fight.All else {} do
		if fighter.IsIn then
			count += 1
		end
	end
	return count
end

Network.Handle("boss", function(player, payload): any
	local fight = current
	local fighter = if fight then fight.All[player] else nil
	local wants = if type(payload) == "table" then payload.Do else nil
	if not fight or not fighter or fight.IsOver or wants ~= "join" and wants ~= "leave" then
		return Network.REFUSAL
	end
	local isIn = wants == "join"
	if isIn and fighter.IsOut then
		return { Ok = false, Message = "You have no tries left in this fight." }
	elseif isIn and Fighters.KeptBy(player) then
		return {
			Ok = false,
			Message = "You can't fight the way you are right now. End your other effects first.",
		}
	end
	fighter.IsIn = isIn
	return { Ok = true, IsIn = isIn }
end, function(player)
	return current ~= nil and current.All[player] ~= nil
end)

Games.Elsewhere = function(): string?
	return if Boss.Get() then "There is a boss fight. Wait until it is over, or use stopboss." else nil
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(current, player)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local fight = current
	local fighter = if fight then fight.All[player] else nil
	if fight and fighter then
		Fighters.LetGo(fighter)
		fight.All[player] = nil
		fight.Gone[player.UserId] = fighter
	end
end)

return Boss
