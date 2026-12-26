--!strict
--[[
	The people in a fight against the giant of ;boss.

	Nobody loses anything of the experience by it. Everybody has health that only this fight knows. Without any left they are down: they
	kneel where they are until somebody helps them up by standing next to them, or they get up by themselves, which works a few times.
	After that they are out, free to walk around and watch.

		up     fights
		down   kneels, held in place
		out    has no more tries, and only watches
		away   isn't in it: they sit it out, or something that staff did to them keeps them from it

	What the state is follows from here, and what others get to know from Rows. Whoever is invisible is always away and never named.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent.Parent
local Blast = require(Server.Services.Blast)
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Harm = require(Server.Services.Harm)
local Hold = require(Server.Hold)
local Landing = require(Server.Services.Landing)
local Readings = require(Server.Services.Readings)
local Sounds = require(Server.Services.Sounds)

export type State = "up" | "down" | "out" | "away"

export type Fighter = {
	Player: Player,
	State: State,
	--- Whether they want to be in it.
	IsIn: boolean,
	Health: number,
	--- How often they can still get up by themselves, and whether they are out for good.
	Tries: number,
	IsOut: boolean,
	--- What they did: health of the giant, weak spots that they broke, and people whom they helped up.
	Damage: number,
	Broken: number,
	Helps: number,
	--- Damage that they can still do right now, see Spend.
	Spare: number,
	SpareAt: number,
	--- Times of the server clock: when they were last hit, until when nothing hits them, when they went down, last shot or hit
	--- something, and were last in the air.
	HitAt: number,
	SafeUntil: number,
	DownAt: number,
	ActedAt: number,
	AirAt: number,
	--- When they last had a tool of the experience in their hands, and when getting into it last kept them from being hit.
	UsedAt: number,
	SparedAt: number,
	--- How far somebody is with helping them up, from 0 to 1.
	Helped: number,
	--- Their living character, and the ground that they stand on or are above.
	Parts: Characters.Parts?,
	Feet: Vector3,
	--- Lets go of them while they are down.
	Release: (() -> ())?,
	--- Whether they have died and aren't back yet.
	IsDead: boolean,
	--- What was last sent about them.
	Sent: string,
}

--- What others get to know about somebody.
export type Row = {
	UserId: number,
	State: State,
	Health: number,
	Tries: number,
	Helped: number,
}

local Fighters = {
	HEALTH = 100,
	TRIES = 3,
	--- Studs from somebody who is down in which others help them up.
	REACH = 9,
}

--- Seconds after a hit in which nothing else hits somebody, after getting up, and after coming back to life.
local AFTER_HIT, AFTER_DOWN, AFTER_DEATH = 0.7, 2.5, 3
--- Seconds until somebody who gets into it again is left alone for a moment once more, or that would keep them from every blow.
local SPARES = 25
--- The most seconds of a connection that are made up for.
local MOST_PING = 0.3
--- Seconds without a hit after which health comes back, and how much per second.
local CALM, HEALS = 6, 5
--- Seconds until somebody gets up by themselves, that helping takes, and until somebody without tries is out.
local LIES, HELPING, LONGEST = 8, 2.2, 16
--- Health after getting up alone, with help, and after dying.
local ALONE, WITH_HELP, REBORN = 50, 70, 70
--- Studs over the ground at which somebody stands, and seconds after which they are held in the air as well.
local STANDS, FALLS = 1.2, 1.5
--- Studs over the ground that count as a jump.
local JUMPS = 1.6
--- The most damage per second from one person, however many tools they use, and how much can add up.
local PER_SECOND, MOST = 62, 130

--- Effects with which nobody can fight. They are in it again as soon as those end.
local KEEPS_AWAY = {
	"Invisible",
	"Jail",
	"Freeze",
	"Photo",
	"FilmShow",
	"Film",
	"Freecam",
	"Refuge",
	"Fly",
	"Noclip",
	"Game",
}

--- What keeps somebody from fighting, or nil.
function Fighters.KeptBy(player: Player): string?
	for _, effect in KEEPS_AWAY do
		if Effects.Has(player, effect) then
			return effect
		end
	end
	return nil
end

function Fighters.New(player: Player, isIn: boolean, now: number): Fighter
	return {
		Player = player,
		State = "away",
		IsIn = isIn,
		Health = Fighters.HEALTH,
		Tries = Fighters.TRIES,
		IsOut = false,
		Damage = 0,
		Broken = 0,
		Helps = 0,
		Spare = MOST,
		SpareAt = now,
		HitAt = -math.huge,
		SafeUntil = now + AFTER_DOWN,
		DownAt = 0,
		ActedAt = -math.huge,
		AirAt = -math.huge,
		UsedAt = -math.huge,
		SparedAt = now,
		Helped = 0,
		Parts = nil,
		Feet = Vector3.zero,
		Release = nil,
		IsDead = false,
		Sent = "",
	}
end

--- Takes somebody up again who has left the server and is back, as they were. They come to life as after dying in it.
function Fighters.Return(fighter: Fighter, player: Player)
	Fighters.LetGo(fighter)
	fighter.Player, fighter.Parts, fighter.State = player, nil, "away"
	fighter.IsDead, fighter.Sent = false, ""
end

--- Seconds that something takes from somebody's device to here.
function Fighters.PingOf(player: Player): number
	local ping = player:GetNetworkPing()
	return if ping == ping then math.clamp(ping, 0, MOST_PING) else 0
end

function Fighters.LetGo(fighter: Fighter)
	local release = fighter.Release
	fighter.Release = nil
	if release then
		release()
	end
end

local function getUp(fighter: Fighter, health: number, now: number)
	Fighters.LetGo(fighter)
	fighter.State, fighter.Health, fighter.Helped = "up", health, 0
	fighter.HitAt, fighter.SafeUntil = now, now + AFTER_DOWN
end

--- Whether something could hit them now. In the air only counts where it says so.
function Fighters.CanBeHit(fighter: Fighter, now: number): boolean
	return fighter.State == "up"
		and now >= fighter.SafeUntil
		and fighter.Parts ~= nil
		and not Harm.IsProtected(fighter.Player, fighter.Parts :: Characters.Parts)
end

--- Takes health of the fight from somebody and pushes them. Returns whether it did.
function Fighters.Hit(fighter: Fighter, damage: number, push: Vector3?, now: number): boolean
	local parts = fighter.Parts
	if not parts or not Fighters.CanBeHit(fighter, now) then
		return false
	end
	fighter.Health = math.max(fighter.Health - damage, 0)
	fighter.HitAt, fighter.SafeUntil = now, now + AFTER_HIT
	if push and Blast.Push(fighter.Player, parts, push * Vector3.new(1, 0, 1), push.Y) then
		-- The experience may have fall damage of its own, and the ground may end where they fly to.
		Landing.Watch(fighter.Player, parts.Character, parts.Root.CFrame, Landing.Shield(parts))
	end
	if fighter.Health <= 0 then
		fighter.State, fighter.DownAt, fighter.Helped = "down", now, 0
		Sounds.At("QuakeThud", parts.Root.Position)
	end
	return true
end

--- Takes from what somebody can still do right now, so that no tool and no number of them does more than others. Returns what counts.
function Fighters.Spend(fighter: Fighter, damage: number, now: number): number
	fighter.Spare = math.min(fighter.Spare + math.max(now - fighter.SpareAt, 0) * PER_SECOND, MOST)
	fighter.SpareAt = now
	local spent = math.clamp(damage, 0, fighter.Spare)
	fighter.Spare -= spent
	return spent
end

--- Looks where somebody is and whether they can be in it.
local function look(fighter: Fighter, now: number)
	local player = fighter.Player
	local parts = Characters.Get(player)
	local before = fighter.Parts
	fighter.Parts = parts
	if before and (not parts or parts.Root ~= before.Root) then
		-- What held them was for the body that they had.
		Fighters.LetGo(fighter)
	end
	local canBeIn = fighter.IsIn and Fighters.KeptBy(player) == nil
	if not canBeIn then
		Fighters.LetGo(fighter)
		fighter.State, fighter.IsDead = "away", false
		return
	elseif not parts then
		-- An experience that gives them a new body, for a round for example, is no reason to lose anything.
		if before and before.Humanoid.Health <= 0 and (fighter.State == "up" or fighter.State == "down") then
			fighter.IsDead = true
		end
		return
	end
	if fighter.IsDead then
		-- Dying is no way to get up for nothing.
		fighter.IsDead = false
		if fighter.Tries > 0 then
			fighter.Tries -= 1
			getUp(fighter, REBORN, now)
			fighter.SafeUntil = now + AFTER_DEATH
		else
			fighter.IsOut = true
		end
	elseif fighter.State == "away" and not fighter.IsOut then
		-- What they had when they went stays, but nobody gets away from being down for nothing.
		if fighter.Health <= 0 then
			fighter.Tries -= 1
			fighter.IsOut = fighter.Tries < 0
		end
		local safeUntil = fighter.SafeUntil
		getUp(fighter, if fighter.Health > 0 then fighter.Health else ALONE, now)
		if now - fighter.SparedAt < SPARES then
			fighter.SafeUntil = safeUntil
		else
			fighter.SparedAt = now
		end
	end
	if fighter.IsOut then
		fighter.State = "out"
	end
	local height = Readings.HeightOverGround(parts, Readings.SolidParams())
	local foot = Readings.StandingHeight(parts)
	if height and height > JUMPS or not height then
		fighter.AirAt = now
	end
	fighter.Feet = parts.Root.Position - Vector3.new(0, foot + math.max(height or 0, 0), 0)
end

--- Whoever stands next to somebody who is down and could help them.
local function findHelper(all: { [Player]: Fighter }, fighter: Fighter): Fighter?
	local parts = fighter.Parts
	local nearest: Fighter?, least = nil, Fighters.REACH
	for _, other in all do
		if other.State == "up" and other.Parts and parts then
			local away = (other.Parts.Root.Position - parts.Root.Position).Magnitude
			if away <= least then
				nearest, least = other, away
			end
		end
	end
	return nearest
end

local function kneel(all: { [Player]: Fighter }, fighter: Fighter, now: number, delta: number)
	local parts = fighter.Parts
	if not parts then
		return
	end
	local since = now - fighter.DownAt
	if not fighter.Release then
		local height = Readings.HeightOverGround(parts, Readings.SolidParams())
		-- They are thrown first, and held where they land.
		if since > 0.4 and height and height < STANDS or since > FALLS then
			fighter.Release = Hold.Start(fighter.Player, parts)
		end
	end
	local helper = findHelper(all, fighter)
	if helper then
		fighter.Helped += delta / HELPING
		if fighter.Helped >= 1 then
			helper.Helps += 1
			getUp(fighter, WITH_HELP, now)
			return
		end
	else
		fighter.Helped = math.max(fighter.Helped - delta / HELPING / 2, 0)
	end
	if since > LIES and fighter.Tries > 0 and not helper then
		fighter.Tries -= 1
		getUp(fighter, ALONE, now)
	elseif since > LONGEST and not helper then
		Fighters.LetGo(fighter)
		fighter.State, fighter.IsOut = "out", true
	end
end

--- Looks after everybody.
function Fighters.Step(all: { [Player]: Fighter }, now: number, delta: number)
	for player, fighter in all do
		if player.Parent ~= Players then
			Fighters.LetGo(fighter)
			all[player] = nil
			continue
		end
		look(fighter, now)
		if fighter.State == "down" then
			kneel(all, fighter, now, delta)
		elseif fighter.State == "up" and now - fighter.HitAt > CALM then
			fighter.Health = math.min(fighter.Health + HEALS * delta, Fighters.HEALTH)
		end
	end
end

--- How many can still do something, or will again: whoever stands, or gets up by themselves.
function Fighters.CountHope(all: { [Player]: Fighter }): number
	local count = 0
	for _, fighter in all do
		if fighter.State == "up" or fighter.State == "down" and fighter.Tries > 0 then
			count += 1
		end
	end
	return count
end

--- Everybody in one state.
function Fighters.With(all: { [Player]: Fighter }, state: State): { Fighter }
	local list: { Fighter } = {}
	for _, fighter in all do
		if fighter.State == state then
			table.insert(list, fighter)
		end
	end
	-- The same order every time.
	table.sort(list, function(a: Fighter, b: Fighter): boolean
		return a.Player.UserId < b.Player.UserId
	end)
	return list
end

local function rowOf(fighter: Fighter): Row
	return {
		UserId = fighter.Player.UserId,
		State = fighter.State,
		Health = math.ceil(fighter.Health),
		Tries = math.max(fighter.Tries, 0),
		Helped = math.floor(fighter.Helped * 20) / 20,
	}
end

--- Everybody, for a device that starts. Nobody learns of whoever is away but they themselves.
function Fighters.Rows(all: { [Player]: Fighter }): { Row }
	local rows: { Row } = {}
	for _, fighter in all do
		if fighter.State ~= "away" then
			table.insert(rows, rowOf(fighter))
		end
	end
	return rows
end

--- Those about whom something is new since the last call, and who isn't in it any more.
function Fighters.News(all: { [Player]: Fighter }): { Row }
	local rows: { Row } = {}
	for _, fighter in all do
		local row = rowOf(fighter)
		local text = if fighter.State == "away"
			then "away"
			else `{row.State} {row.Health} {row.Tries} {row.Helped}`
		-- Whoever never was in it is none of anybody's business.
		if text ~= fighter.Sent and (text ~= "away" or fighter.Sent ~= "") then
			fighter.Sent = text
			table.insert(rows, row)
		end
	end
	return rows
end

return Fighters
