--!strict
--[[
	Two armies of bots that fight each other, for ;army.

		local problem, each = Army.Start({ Sides = { red, blue }, Count = 100, Target = player, MakerId = 1, Maker = "Ann", Level = 100 })
		local gone, isKept = Army.Stop(executor)

	They stand in ranks at both ends of a free place, a horn sounds, they charge and fight, and one side wins and cheers. Then all are gone.
	There is one battle at a time.

		Field    where that is, and what its ground is like
		Soldier  what they wear
		Herald   tells everybody near how it is going

	Each has 100 health, and swords take some of it, now and then a lot at once. Whatever else hurts bots does so here as well. Devices
	show that with bars and numbers, see Services/Blows.

	Everything about it is numbers. Soldiers are bots, see Bots.Muster, so devices know them already and whatever works on bots works on
	them. They walk on what Field knows, without rays, see others with the grid that all bots have, and think only every now and then
	about whom to fight. While two of them fight nothing is sent about where they are: devices let them swing their swords until they do
	something else. Only who was hit goes to those who are near.

	No player is touched or hurt by any of it, and nothing of the map changes.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Server = script.Parent.Parent
local Apart = require(Server.Services.Bots.Apart)
local Blows = require(Server.Services.Blows)
local Bots = require(Server.Services.Bots)
local Characters = require(Server.Characters)
local Crowd = require(Server.Services.Crowd)
local Effects = require(Server.Effects)
local Field = require(script.Field)
local Herald = require(script.Herald)
local HordeWire = require(Server.Parent.Shared.HordeWire)
local Legs = require(Server.Services.Bots.Legs)
local Mind = require(Server.Services.Bots.Mind)
local Network = require(Server.Network)
local Places = require(Server.Services.Bots.Places)
local Soldier = require(script.Soldier)
local Sounds = require(Server.Services.Sounds)
local States = require(Server.Services.Undo.States)

type Look = typeof(assert(Bots.MakeLook(nil, "", function() end)))

--- What an army is called and its color.
export type Side = { Name: string, Color: Color3 }

export type Options = {
	Sides: { Side },
	--- How many each army has.
	Count: number,
	--- Next to whom it is.
	Target: Player,
	MakerId: number,
	Maker: string,
	Level: number,
}

type Phase = "gathers" | "stands" | "fights" | "cheers" | "leaves"

--- What one of them knows, in bot.Own.
type Own = {
	Side: number,
	--- Whom it fights, and where it goes while that is nobody.
	Foe: Mind.Bot?,
	--- How many fight it.
	Foes: number,
	Goal: Vector3?,
	--- When it hits again.
	StrikesAt: number,
	--- Studs per second, which way it goes around others, and which way it swings its sword.
	Pace: number,
	Bias: number,
	Swing: number,
	--- When it sets off after the horn.
	GoesAt: number,
	IsBeaten: boolean,
}

type Battle = {
	Options: Options,
	Troop: Bots.Troop,
	Field: Field.Field?,
	Phase: Phase,
	--- When that began.
	Since: number,
	--- Those still on their feet, by side, and how many there were.
	Up: { { Mind.Bot } },
	Started: { number },
	Winner: number?,
	Looks: { Look },
	--- What tells devices about blows, whether the present one is a critical one, and what tells them how it is going.
	Feed: Blows.Feed,
	IsCritical: boolean,
	Herald: Herald.Herald?,
	--- Those who fell apart in this second, and when that began.
	Broken: number,
	BrokenAt: number,
	ClashAt: number,
	IsBlown: boolean,
	Loop: RBXScriptConnection?,
	IsOver: boolean,
}

local Army = {
	--- Seconds that a fight takes at most. Then those with fewer left give up.
	LONGEST = 75,
}

--- What a blow takes from somebody who has 100 health, at least and at most, for the usual ones and for critical ones, and the share of
--- those. Two or three fell somebody.
local USUAL, CRITICAL, CRITICAL_SHARE = { 24, 64 }, { 70, 95 }, 0.08

local Pose = HordeWire.Pose
local FLAT = Vector3.new(1, 0, 1)

--- Studs between two in a rank, between two ranks, and between the armies: at least, and with a hundred or more on each side.
local ABREAST, BEHIND, APART, APART_MANY = 4, 4.6, 48, 72
--- The most in a rank, and how many there are for one that has a banner.
local WIDEST, PER_BANNER = 48, 25
--- How many times more stand next to each other than behind each other, and that again for places without so much width. With few
--- ranks most of them have somebody to fight. With it the share of the place that has to be open.
local SHAPES = { { Wider = 4.5, Least = 0.8 }, { Wider = 2.2, Least = 0.55 } }
--- How much more place is looked for than they need, because of trees and the like.
local SPARE = 1.2
--- Seconds that they stand there, and when the horn sounds in that.
local STANDS, HORN = 4.2, 2.2
--- Different looks for each side, on top of the one with a banner.
local LOOKS = 3
--- How many appear in a frame.
local AT_ONCE = 30
--- Studs per second, at least and at most.
local SLOWEST, FASTEST = 15, 19
--- Studs in which a sword hits, from which one goes on, and in which others are seen.
local REACH, LETS_GO, SEES = 3.5, 4.6, 14
--- Seconds between two strikes, and the share of them that hits.
local LEAST_PAUSE, MOST_PAUSE, HITS = 0.7, 1.2, 0.85
--- The share of the beaten who sit down instead of falling apart, and how many fall apart in a second at most.
local SITS, BREAKS = 0.25, 16
--- How many others somebody without a foe compares to find the nearest.
local SAMPLES = 24
--- Studs that everybody counts who fights a foe already, those that count on top when that is enough of them, how many are, and
--- those that a stud to the side counts for whoever only looks where to go. With that a front stays as wide as it was, and doesn't end
--- up in one heap.
local TAKEN, FULL, ENOUGH, SIDEWAYS = 4, 10, 2, 2.5
--- Studs that they keep from each other, so that everybody has room for a sword and single fights can be seen, and those at which
--- somebody stops behind another one. That has to be nearer than a sword reaches.
local ROOM, STOPS = 3.4, 3
--- Studs per second that somebody makes room with when another one is as near as can be, and the least that is worth a step.
local GIVES_WAY, LEAST_STEP = 7, 1.6
--- How much of its speed whoever is behind others goes around them with.
local GOES_AROUND = 0.5
--- Studs to a foe from which on somebody only goes straight at them.
local FACES = 7
--- How fast others who push against somebody stop them. With 3 a third of a full push is enough.
local HOLDS_UP = 3
--- Seconds between two sounds of swords.
local LEAST_CLASH, MOST_CLASH = 0.12, 0.4
--- Seconds that the winners cheer, and in which all of them go then.
local CHEERS, LEAVES = 6, 1.2
--- Seconds after the last blow in which their health is still shown.
local SHOWS = 1.2
--- Studs around the field in which people are told who won.
local HEARS = 300
--- Studs below somebody in which there is ground to fight on.
local GROUND = 300
--- Studs that somebody may be over the ground of the field and still walks on it.
local OVER = 3

local random = Random.new()
local near: { Mind.Bot } = {}
local current: Battle? = nil

------------------------------------------------------------------------------------------ who is left

--- Chooses whom one fights, or nobody.
local function choose(own: Own, foe: Mind.Bot?)
	if own.Foe == foe then
		return
	elseif own.Foe then
		(own.Foe.Own :: Own).Foes -= 1
	end
	if foe then
		(foe.Own :: Own).Foes += 1
	end
	own.Foe = foe
end

--- Takes one out of those who are on their feet.
local function strike(battle: Battle, bot: Mind.Bot)
	local own: Own = bot.Own
	if own.IsBeaten then
		return
	end
	choose(own, nil)
	own.IsBeaten = true
	local list = battle.Up[own.Side]
	local index = table.find(list, bot)
	if index then
		list[index] = list[#list]
		list[#list] = nil
	end
end

local function defeat(battle: Battle, bot: Mind.Bot, now: number)
	strike(battle, bot)
	if now - battle.BrokenAt >= 1 then
		battle.Broken, battle.BrokenAt = 0, now
	end
	if battle.Broken < BREAKS and random:NextNumber() > SITS then
		battle.Broken += 1
		Bots.Defeat(bot)
	end
end

local function setPhase(battle: Battle, phase: Phase, now: number)
	battle.Phase, battle.Since = phase, now
end

--- Ends it in whatever state it is.
local function close(battle: Battle)
	if battle.IsOver then
		return
	end
	battle.IsOver = true
	if battle.Loop then
		battle.Loop:Disconnect()
		battle.Loop = nil
	end
	battle.Feed.Close()
	if battle.Herald then
		battle.Herald.Close()
	end
	Bots.Disband(battle.Troop)
	for _, look in battle.Looks do
		Bots.ReleaseLook(look)
	end
	table.clear(battle.Looks)
	battle.Up = { {}, {} }
	if current == battle then
		current = nil
	end
end

--- Tells whoever made it and everybody around, unless they see it on the banner.
local function tellWinner(battle: Battle)
	local field = battle.Field
	if not field then
		return
	end
	local winner = battle.Winner
	local text = if winner
		then `{#battle.Up[winner]} of {battle.Started[winner]} are still standing.`
		else "Nobody is left standing."
	local title = if winner then `{battle.Options.Sides[winner].Name} wins` else "It's a draw"
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if battle.Herald and battle.Herald.Reaches(player) then
			continue
		end
		local isNear = parts and (parts.Root.Position - field.Middle).Magnitude <= HEARS + field.Deep / 2
		if isNear or player.UserId == battle.Options.MakerId then
			Network.Toast(player, text, "info", title)
		end
	end
end

local function finish(battle: Battle, now: number)
	local first, second = #battle.Up[1], #battle.Up[2]
	battle.Winner = if first == second then nil elseif first > second then 1 else 2
	if battle.Winner then
		-- Whoever is left of the others gives up.
		for _, bot in table.clone(battle.Up[3 - battle.Winner]) do
			strike(battle, bot)
		end
		local place = battle.Up[battle.Winner][1].Legs
		if place then
			Sounds.At("BattleCry", place.Place)
		end
	end
	setPhase(battle, "cheers", now)
	if battle.Herald then
		battle.Herald.Count(#battle.Up[1], #battle.Up[2])
		battle.Herald.Finish(battle.Winner)
	end
	tellWinner(battle)
end

--------------------------------------------------------------------------------------- one of them

--- The nearest foe that it can see, or else about where one is.
local function lookAround(battle: Battle, bot: Mind.Bot, own: Own)
	local legs, field = bot.Legs, battle.Field
	if not legs or not field then
		return
	end
	local place = legs.Place
	local best: Mind.Bot?, least = nil, math.huge
	for index = 1, Bots.Around(battle.Troop, place, SEES, near) do
		local other = near[index]
		local theirs: Own = other.Own
		if theirs.Side ~= own.Side and not theirs.IsBeaten and other.Legs then
			local away = ((other.Legs.Place - place) * FLAT).Magnitude
			-- Nobody runs past one whose sword reaches them.
			if other ~= own.Foe and away > LETS_GO then
				away += theirs.Foes * TAKEN + (if theirs.Foes >= ENOUGH then FULL else 0)
			end
			if away < least then
				best, least = other, away
			end
		end
	end
	choose(own, best)
	if best then
		return
	end
	-- Some of the others will do. With few left that is all of them.
	local others = battle.Up[3 - own.Side]
	local goal: Vector3? = nil
	for _ = 1, math.min(SAMPLES, #others * 3) do
		local legsOf = others[random:NextInteger(1, #others)].Legs
		if legsOf then
			local offset = legsOf.Place - place
			local away = math.abs(offset:Dot(field.Along)) + SIDEWAYS * math.abs(offset:Dot(field.Across))
			if away < least then
				goal, least = legsOf.Place, away
			end
		end
	end
	own.Goal = goal
end

--- Whether it can go on fighting somebody.
local function isWorthy(foe: Mind.Bot?): boolean
	return foe ~= nil and foe.Legs ~= nil and not (foe.Own :: Own).IsBeaten and Bots.IsUp(foe)
end

local function hit(battle: Battle, bot: Mind.Bot, foe: Mind.Bot, now: number)
	local own: Own = bot.Own
	own.StrikesAt = now + random:NextNumber(LEAST_PAUSE, MOST_PAUSE)
	if now >= battle.ClashAt and bot.Legs then
		battle.ClashAt = now + random:NextNumber(LEAST_CLASH, MOST_CLASH)
		Sounds.At("SwordClash", bot.Legs.Place)
	end
	if random:NextNumber() >= HITS then
		return
	end
	local damage, isCritical = Army.Blow()
	if Bots.HealthOf(foe) <= damage then
		-- Some of them only sit down, so nothing else would tell.
		battle.Feed.Note(foe, damage, 0, isCritical)
		defeat(battle, foe, now)
	else
		battle.IsCritical = isCritical
		Bots.Hurt(foe, damage)
		battle.IsCritical = false
	end
end

--- Something has hurt one: a sword, or a tool of somebody who watches.
local function noteHurt(battle: Battle, bot: Mind.Bot, damage: number, left: number)
	local own: Own? = bot.Own
	if own and not own.IsBeaten then
		battle.Feed.Note(bot, damage, left, battle.IsCritical)
		if left <= 0 then
			strike(battle, bot)
		end
	end
end

--- Goes some studs, around what is in the way, and not off the field. Returns where it is then.
local function go(battle: Battle, bot: Mind.Bot, way: Vector3, studs: number): Vector3?
	local field, legs = battle.Field, bot.Legs
	if not field or not legs then
		return nil
	end
	local own: Own = bot.Own
	for turn = 0, 4 do
		local angle = (turn + 1) // 2 * 0.8 * (if turn % 2 == 0 then own.Bias else -own.Bias)
		local turned = if turn == 0 then way else CFrame.Angles(0, angle, 0) * way
		local x, z = legs.Place.X + turned.X * studs, legs.Place.Z + turned.Z * studs
		local height = Field.HeightAt(field, x, z)
		if height and math.abs(height + legs.Foot - legs.Place.Y) < OVER then
			return Vector3.new(x, height + legs.Foot, z)
		end
	end
	return nil
end

--- Which way somebody has to go to make room for others, and how fast, and how fast they can go without running into whoever is in
--- front of them. Way is where they want to go.
local function roomFor(bot: Mind.Bot, way: Vector3, delta: number): (Vector3, number)
	local pushX, pushZ, most = Apart.Feel(Legs.Grid, bot.Id, ROOM, STOPS, way.X, way.Z, Legs.Tick, delta)
	return Vector3.new(pushX, 0, pushZ) * GIVES_WAY, most
end

--- How free a way is for somebody whom others push like that, from 0 to 1.
local function freeIn(gives: Vector3, way: Vector3): number
	return math.clamp(1 + gives:Dot(way) / GIVES_WAY * HOLDS_UP, 0, 1)
end

--- Tells others which way somebody goes, and how fast. Whoever stands there goes no way, and is in the way of everybody.
local function noteWay(bot: Mind.Bot, way: Vector3, speed: number)
	Apart.SetWay(Legs.Grid, bot.Id, way.X, way.Z, speed, Legs.Tick)
end

local function step(battle: Battle, bot: Mind.Bot, now: number, delta: number): (Vector3?, number?, number?)
	local own: Own, legs, field = bot.Own, bot.Legs, battle.Field
	if not legs or not field then
		return nil, nil, nil
	end
	local place, facing = legs.Place, legs.Facing
	local height = Field.HeightAt(field, place.X, place.Z)
	if not height or math.abs(place.Y - height - legs.Foot) > OVER then
		-- Something has thrown it off the field. It has to walk back like any other bot.
		return nil, nil, nil
	elseif legs.Mode ~= "stands" then
		Legs.Stop(legs)
	end
	if own.IsBeaten then
		return place, facing, Pose.Sits
	elseif battle.Phase == "cheers" or battle.Phase == "leaves" then
		return place, facing, Pose.cheer
	elseif battle.Phase ~= "fights" or now < own.GoesAt then
		return place, facing, Pose.Stands
	end

	local foe = own.Foe
	if not isWorthy(foe) then
		choose(own, nil)
		foe = nil
	end
	local goal = if foe and foe.Legs then foe.Legs.Place else own.Goal
	if not goal then
		return place, facing, Pose.Stands
	end
	local offset = (goal - place) * FLAT
	local away = offset.Magnitude
	local way = if away > 0.05 then offset / away else Legs.WayOf(facing)
	facing = Legs.AngleOf(way)
	if foe then
		local isFighting = own.StrikesAt > 0
		if away <= (if isFighting then LETS_GO else REACH) then
			if not isFighting then
				own.StrikesAt = now + random:NextNumber(0.2, LEAST_PAUSE)
			elseif now >= own.StrikesAt then
				hit(battle, bot, foe, now)
			end
			-- Aside where many are in one place.
			local gives = roomFor(bot, way, delta)
			noteWay(bot, Vector3.zero, 0)
			if gives.Magnitude > LEAST_STEP then
				place = go(battle, bot, gives.Unit, gives.Magnitude * delta) or place
			end
			-- Small turns aren't worth telling anybody.
			local turned = math.abs((facing - legs.Facing + math.pi) % (2 * math.pi) - math.pi)
			return place, if turned > 0.25 then facing else legs.Facing, own.Swing
		end
	elseif away < REACH then
		own.Goal = nil
	end
	own.StrikesAt = 0

	-- Not through those who are in front of it, but around them or behind them.
	local gives, most = roomFor(bot, way, delta)
	local pace: number = math.min(own.Pace, math.max(away - 1, 0.5) / delta)
	if foe and away < FACES then
		-- Two who go for each other don't step around each other.
		local closes = (away - STOPS) * 5
		most, pace = math.max(most, closes), math.min(pace, closes)
	end
	-- Whoever comes the other way doesn't count for that, but nobody can run through them either.
	local ahead = math.min(most, pace) * freeIn(gives, way)
	local aside = Vector3.new(way.Z, 0, -way.X) * own.Bias
	local isAsideFree = freeIn(gives, aside)
	if isAsideFree == 0 then
		-- Then rather past them on the other side.
		own.Bias = -own.Bias
	end
	local moved = way * ahead + aside * (pace - ahead) * GOES_AROUND * isAsideFree + gives
	local speed = moved.Magnitude
	if speed < LEAST_STEP then
		noteWay(bot, Vector3.zero, 0)
		return place, facing, Pose.Stands
	end
	local heading = moved / speed
	speed = math.min(speed, own.Pace)
	noteWay(bot, heading, speed)
	local to = go(battle, bot, heading, speed * delta)
	if not to then
		own.Bias = -own.Bias
		return place, facing, Pose.Stands
	end
	-- Whoever only makes room goes on looking at the others.
	return to, if heading:Dot(way) > 0.5 then Legs.AngleOf(heading) else facing, Pose.Walks
end

local function think(battle: Battle, bot: Mind.Bot)
	local own: Own, legs, field = bot.Own, bot.Legs, battle.Field
	if not legs or not field or battle.Phase == "gathers" then
		return
	elseif not Field.HeightAt(field, legs.Place.X, legs.Place.Z) then
		Mind.Aim(bot, Field.PlaceAt(field, 0, random:NextNumber(-0.3, 0.3) * field.Wide), own.Pace)
		return
	end
	if battle.Phase == "fights" and not own.IsBeaten and (not own.Foe or own.StrikesAt == 0) then
		lookAround(battle, bot, own)
	end
end

------------------------------------------------------------------------------------- the ranks

type Spot = { Place: Vector3, Along: number, Across: number }

--- Where those of one side stand: from the front to the back, and in each rank from the middle to both ends.
local function ranksOf(field: Field.Field, side: number, columns: number, apart: number): { Spot }
	local spots: { Spot } = {}
	local toward = if side == 1 then -1 else 1
	local row = 0
	while true do
		local along = toward * (apart / 2 + row * BEHIND)
		if math.abs(along) > field.Deep / 2 - 1 then
			return spots
		end
		for index = 1, columns do
			local aside = index // 2 * (if index % 2 == 0 then 1 else -1)
			local across = (aside + (if columns % 2 == 0 then -0.5 else 0)) * ABREAST
			local place = Field.PlaceAt(field, along, across)
			local height = Field.HeightAt(field, place.X, place.Z)
			if height then
				table.insert(
					spots,
					{ Place = Vector3.new(place.X, height, place.Z), Along = along, Across = across }
				)
			end
		end
		row += 1
	end
end

--- Whose looks they have: people who are here, in no particular order. Nobody who is invisible.
local function pickFaces(): { Player }
	local list: { Player } = {}
	for _, player in Players:GetPlayers() do
		if Characters.Get(player) and not Effects.Has(player, "Invisible") then
			table.insert(list, random:NextInteger(1, #list + 1), player)
		end
	end
	return list
end

--- Makes what one side looks like. The first one has a banner. Yields.
local function makeLooks(battle: Battle, side: Side, faces: { Player }, from: number): { Look }
	local looks: { Look } = {}
	for index = 1, LOOKS + 1 do
		-- The last one is nobody in particular.
		local face = if index <= LOOKS and #faces > 0 then faces[(from + index) % #faces + 1] else nil
		if battle.IsOver then
			break
		elseif face and (face.Parent ~= Players or Effects.Has(face, "Invisible")) then
			face = nil
		end
		local function dress(parts: Characters.Parts)
			Soldier.Dress(parts, side.Color, index == 1)
		end
		local look = Bots.MakeLook(face, "soldier", dress)
			or face and Bots.MakeLook(nil, "soldier", dress)
			or nil
		if look then
			table.insert(battle.Looks, look)
			battle.Feed.Add(look, side.Color)
			table.insert(looks, look)
		end
	end
	return looks
end

local function newOwn(side: number): Own
	return {
		Side = side,
		Foe = nil,
		Foes = 0,
		Goal = nil,
		StrikesAt = 0,
		Pace = random:NextNumber(SLOWEST, FASTEST),
		Bias = if random:NextNumber() < 0.5 then 1 else -1,
		Swing = if random:NextNumber() < 0.5 then Pose.wave else Pose.point,
		GoesAt = math.huge,
		IsBeaten = false,
	}
end

--- Puts both armies onto the field, rank by rank. Yields. Returns how many each has, or nil when it was stopped.
local function lineUp(
	battle: Battle,
	field: Field.Field,
	apart: number,
	columns: number,
	looks: { { Look } }
): number?
	local ranks = { ranksOf(field, 1, columns, apart), ranksOf(field, 2, columns, apart) }
	local each = math.min(battle.Options.Count, #ranks[1], #ranks[2], Bots.Room() // 2)
	for index = 1, each do
		for side = 1, 2 do
			if battle.IsOver or battle.Troop.IsOver then
				return nil
			end
			local spot, own = ranks[side][index], looks[side]
			-- Banners are in the first rank at first, with some room in between.
			local isBanner = (index - 1) % PER_BANNER == 0
			local look = if isBanner or #own == 1 then own[1] else own[random:NextInteger(2, #own)]
			local bot = Bots.Enlist(
				battle.Troop,
				look,
				spot.Place,
				spot.Place + field.Along * (if side == 1 then 100 else -100)
			)
			if bot then
				bot.Own = newOwn(side)
				table.insert(battle.Up[side], bot)
			end
		end
		if index % (AT_ONCE // 2) == 0 then
			RunService.Heartbeat:Wait()
		end
	end
	battle.Started = { #battle.Up[1], #battle.Up[2] }
	return each
end

------------------------------------------------------------------------------------------ all of it

local function run(battle: Battle, delta: number)
	local now = os.clock()
	local field = battle.Field
	if battle.Troop.IsOver and battle.Phase ~= "leaves" then
		-- Somebody has cleared the bots.
		close(battle)
		return
	elseif not field then
		return
	end
	if battle.Herald and battle.Phase ~= "leaves" then
		battle.Herald.Count(#battle.Up[1], #battle.Up[2])
	end
	local passed = now - battle.Since
	if battle.Phase == "stands" then
		if not battle.IsBlown and passed >= HORN then
			battle.IsBlown = true
			Sounds.At("WarHorn", Field.PlaceAt(field, 0, 0))
		end
		if passed >= STANDS then
			setPhase(battle, "fights", now)
			for side, list in battle.Up do
				for _, bot in list do
					local own: Own = bot.Own
					own.GoesAt = now + random:NextNumber(0, 0.5)
					-- Straight ahead at first, whatever happens to their ranks.
					if bot.Legs then
						own.Goal = bot.Legs.Place
							+ field.Along * (if side == 1 then 1 else -1) * field.Deep / 2
					end
				end
				local first = if list[1] then list[1].Legs else nil
				if first then
					Sounds.At("BattleCry", first.Place)
				end
			end
		end
	elseif battle.Phase == "fights" then
		if #battle.Up[1] == 0 or #battle.Up[2] == 0 or passed >= Army.LONGEST then
			finish(battle, now)
		end
	elseif battle.Phase == "cheers" then
		if passed >= SHOWS then
			battle.Feed.Close()
		end
		if passed >= CHEERS then
			setPhase(battle, "leaves", now)
		end
	elseif battle.Phase == "leaves" then
		-- A few in every frame, so that they don't all blink out at once.
		local list = Bots.Of(battle.Troop)
		local wanted = math.ceil(#list * math.min(delta / math.max(LEAVES - passed, 0.01), 1))
		for _ = 1, wanted do
			local index = random:NextInteger(1, #list)
			Bots.Discharge(list[index])
			list[index] = list[#list]
			list[#list] = nil
		end
		if #list == 0 then
			close(battle)
		end
	end
end

local function newBattle(options: Options): Battle
	local battle: Battle = nil :: any
	local troop: Bots.Troop = {
		Name = "a soldier",
		Doing = "Fighting",
		MakerId = options.MakerId,
		Maker = options.Maker,
		Level = options.Level,
		IsOver = false,
		Count = 0,
		Think = function(bot: Mind.Bot, _: number)
			think(battle, bot)
		end,
		Step = function(bot: Mind.Bot, now: number, delta: number): (Vector3?, number?, number?)
			return step(battle, bot, now, delta)
		end,
		Hurt = function(bot: Mind.Bot, damage: number, left: number)
			noteHurt(battle, bot, damage, left)
		end,
		StaysHurt = true,
		Hear = function(bot: Mind.Bot, news: string)
			if news == "gone" and bot.Own then
				strike(battle, bot)
			end
		end,
	}
	local new: Battle = {
		Options = options,
		Troop = troop,
		Field = nil,
		Phase = "gathers",
		Since = os.clock(),
		Up = { {}, {} },
		Started = { 0, 0 },
		Winner = nil,
		Looks = {},
		Feed = Blows.Open(),
		IsCritical = false,
		Herald = nil,
		Broken = 0,
		BrokenAt = 0,
		ClashAt = 0,
		IsBlown = false,
		Loop = nil,
		IsOver = false,
	}
	battle = new
	return new
end

--- Starts a battle. Yields until the armies stand there. Returns why there is none, or nil and how many each army has.
function Army.Start(options: Options): (string?, number?)
	if current then
		return "Two armies are fighting already. Stop them with stoparmy, or wait until one of them has won.",
			nil
	end
	local battle = newBattle(options)
	current = battle
	Bots.Muster(battle.Troop)
	local function isOver(): boolean
		return battle.IsOver or battle.Troop.IsOver
	end
	local function fail(problem: string): (string, nil)
		close(battle)
		return problem, nil
	end
	local target = options.Target
	local parts = Characters.Get(target)
	if not parts then
		return fail(`{target.DisplayName} has no living character right now. Try again in a moment.`)
	end
	local ground = Places.Below(parts.Root.Position, GROUND)
	if not ground then
		return fail(`There is no ground below {target.DisplayName} to fight on.`)
	end
	local apart = if options.Count >= 100
		then APART_MANY
		else APART + (APART_MANY - APART) * options.Count / 100
	local columns = 0
	local found: Field.Field? = nil
	for _, shape in SHAPES do
		columns = math.clamp(math.ceil(math.sqrt(options.Count * shape.Wider)), 2, WIDEST)
		local ranks = math.ceil(math.ceil(options.Count / columns) * SPARE)
		local wide, deep = (columns + 2) * ABREAST, apart + 2 * (ranks + 1) * BEHIND
		found = Field.Find(ground.Position, parts.Root.CFrame.LookVector, wide, deep, shape.Least, isOver)
		if found or isOver() then
			break
		end
	end
	local field = found
	if isOver() then
		return fail("The armies were stopped before they stood there.")
	elseif not field then
		return fail(
			`There is no open place for that next to {target.DisplayName}. Go to a field or a large square, or take smaller armies.`
		)
	end
	battle.Field = field
	local faces = pickFaces()
	local looks: { { Look } } = {}
	for index, side in options.Sides do
		looks[index] = makeLooks(battle, side, faces, index)
	end
	if isOver() then
		return fail("The armies were stopped before they stood there.")
	elseif #looks[1] == 0 or #looks[2] == 0 then
		return fail("Roblox doesn't answer when asked for avatars. Try again in a moment.")
	end
	local each = lineUp(battle, field, apart, columns, looks)
	if not each or isOver() then
		return fail("The armies were stopped before they stood there.")
	elseif each == 0 then
		return fail("There is no room for soldiers next to the bots that are here. Make some with clearbots.")
	end
	setPhase(battle, "stands", os.clock())
	battle.Herald = Herald.Begin(field, options.Sides, battle.Started)
	battle.Loop = RunService.Heartbeat:Connect(function(delta)
		run(battle, delta)
	end)
	return nil, each
end

--- What one blow of a sword takes, and whether it is a critical one.
function Army.Blow(): (number, boolean)
	local isCritical = random:NextNumber() < CRITICAL_SHARE
	local range = if isCritical then CRITICAL else USUAL
	return random:NextInteger(range[1], range[2]), isCritical
end

--- Whether there is a battle, also while it is being prepared.
function Army.IsOn(): boolean
	return current ~= nil
end

--- The battle that there is, for undoing and for tests.
function Army.Look(): Battle?
	return current
end

States.DefineShow("Army", Army.Look, function()
	if current then
		close(current)
	end
	return nil
end)

--- Takes both armies away. Returns how many soldiers that were, or nil when there is no battle, and whether it stays because whoever
--- made it ranks above whoever asks.
function Army.Stop(executor: Player): (number?, boolean)
	local battle = current
	if not battle then
		return nil, false
	elseif not Crowd.MayClear(executor, battle.Options.MakerId, battle.Options.Level) then
		return 0, true
	end
	local count = battle.Troop.Count
	close(battle)
	return count, false
end

return Army
