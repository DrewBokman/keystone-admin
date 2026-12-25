--!strict
--[[
	What a flood, a tsunami or an avalanche means for people, on the side of the server. Their own devices move them, see
	Client/Effects/Flood/Swim, and nothing that those say about it is believed:

	  Who gets hurt     is decided from where people are and get to, with rays of the server and the rules of Shared/FloodBody.
	                    The wave hits whoever is in its way. Whoever is thrown against a wall is hurt by how fast they were.
	                    Whoever stays where they are in the rush, by holding on or because their device doesn't let the water take
	                    them, is hit by the wreckage in it, so there is nothing to gain. And without air nobody lasts.
	  What is allowed   is told to the anti-cheat: as much speed as the water has right there, and being in the air only for whoever
	                    is in deep water or just jumped out of it. Hovering over the water is still found.
	  Where they end    is somewhere that they can walk away from. Whoever has nothing below them when the water goes, or was set
	                    down where walls are all around them, is put back to where they last stood.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local AntiCheatTypes = require(Server.AntiCheat.Types)
local Allowances = require(Server.AntiCheat.Movement.Allowances)
local Body = require(Server.Parent.Shared.FloodBody)
local Characters = require(Server.Characters)
local Course = require(Server.Parent.Shared.FloodCourse)
local Effects = require(Server.Effects)
local Harm = require(script.Parent.Harm)
local Holders = require(Server.Parent.Shared.FloodHolders)
local Landing = require(script.Parent.Landing)
local Lift = require(script.Parent.Lift)
local Readings = require(script.Parent.Readings)
local Surge = require(Server.Parent.Shared.Surge)

export type Options = {
	Surge: Surge.Surge,
	--- Whether it hurts people.
	Deadly: boolean,
	Owner: Player,
	--- Level of whoever started it. They may have left or been demoted since.
	Level: number,
}
export type People = {
	--- Looks after somebody who is alive, so many seconds after the beginning and after the last time.
	Look: (player: Player, parts: Characters.Parts, t: number, dt: number) -> (),
	--- The water is gone at once. Whoever is in it comes down unharmed.
	Drop: (player: Player, parts: Characters.Parts) -> (),
}

local WaterPeople = {}

local LEVEL = Vector3.new(1, 0, 1)
--- For the anti-cheat: studs per second on top of what the water and swimming give, steps in which that is told, so that it
--- isn't something else all the time, studs over the water that a jump out of it gets, and seconds for which it is said.
local MARGIN, STEPS, LEAP, ALLOWED = 6, 6, 12, 1.5
--- Seconds after the last allowance until the next one.
local RENEWS = 0.5
--- Seconds that somebody's device is ahead of what is known here.
local EARLY = 0.5
--- Studs of water at the feet from which on somebody can lose the ground, and studs that waves lift them, when it is calm.
local DEEP, WAVES = 2.5, 1.6
--- Seconds after the front of the wave in which it takes people along faster than the current.
local SWEEPS = 4
--- Seconds more than on the devices, which show what is left, until somebody has no air.
local GRACE = 1
--- Studs per second that nobody gets from the water. Whoever is faster was taken elsewhere, but nobody gets around the wave by
--- being so many studs away for a moment.
local ELSEWHERE, BLINKS = 90, 60
--- Seconds without news from which on it is a gap in the connection, and in which it is only that when somebody stays at exactly
--- the same place.
local GAP, SILENT = 0.15, 0.6
--- Farther than this from the middle, in studs, nobody can be.
local FARTHEST = 1e6
--- Studs in front of somebody in which there has to be a wall if one stopped them, and seconds until the next one hurts.
local WALL, AGAIN = 4, 0.8
--- How often per second wreckage hits somebody who stays where they are while the water runs that fast, and the studs of water
--- that it needs to drift in.
local OFTEN, FAST, DRIFTS = 0.5, 30, 1.8
--- Seconds for which something can hold somebody when the wave comes, before it counts as holding them.
local MOMENT = 0.45
--- Part of the height of the water below which it is nearly gone.
local LOW = 0.6
--- Studs up to which walls all around somebody lock them in, and that a jump gets them over.
local PIT, OVER = 30, 7
--- Rays around somebody, and seconds after they came out of the water at which that is looked for.
local SIDES, WAITS = 12, 6
--- How upright somebody has to be to stand.
local UPRIGHT = 0.7
--- Studs per second of snow from which on it doesn't hold anybody over nothing any more.
local STILL = 3
--- Studs over where somebody was before from which on they can't have got up there without the water.
local HIGHER = 9

--- What is known about somebody.
type Swimmer = {
	--- Whoever respawns begins anew, with a full breath.
	Character: Model,
	--- Where they last stood on dry ground, and did before the water had them.
	Safe: CFrame?,
	Home: CFrame?,
	Air: number,
	--- Where they were the last time, since when, how fast they were, and how long ago the wave had come through there.
	Place: Vector3?,
	SeenAt: number,
	Velocity: Vector3,
	Since: number,
	--- When the wave came while something held them, until it has hit them or is over.
	MetAt: number?,
	--- The last time that they were in deep water and in any, and that they were hurt by a wall.
	SwamAt: number,
	WetAt: number,
	SlammedAt: number,
	--- What a wall that seems to have stopped them costs, once they are seen there again: the way that they were thrown, and how
	--- fast they can still go that way.
	Slam: { Way: Vector3, Most: number, Share: number }?,
	--- Grows until something hits them.
	Exposed: number,
	--- What the anti-cheat was told last, and when.
	Told: string,
	ToldAt: number,
	--- When they came out of the water, until somebody has looked whether they can leave.
	OutAt: number?,
	--- Whether somebody already looks after them while they fall.
	IsFalling: boolean,
}

local function cast(from: Vector3, way: Vector3): RaycastResult?
	return Workspace:Raycast(from, way, Readings.SolidParams())
end

--- Whether nothing else holds or moves somebody, as their own device sees it.
local function isLoose(player: Player, parts: Characters.Parts): boolean
	for _, name in Holders.EFFECTS do
		if Effects.Has(player, name) then
			return false
		end
	end
	return Lift.IsFree(player) and not Holders.HasJoint(parts.Root)
end

--- Whether there is only sky above somebody and walls all around them that nobody can jump over. Only water gets them there.
local function isPit(place: Vector3): boolean
	if cast(place, Vector3.new(0, 200, 0)) then
		return false
	end
	for _, up in { 0, OVER } do
		for side = 1, SIDES do
			local angle = side / SIDES * 2 * math.pi
			local way = Vector3.new(math.cos(angle), 0, math.sin(angle)) * PIT
			if not cast(place + Vector3.new(0, up, 0), way) then
				return false
			end
		end
	end
	return true
end

--- Puts somebody back to where they were before the water had them, if they can't leave where it has let go of them.
local function letOut(player: Player, parts: Characters.Parts, home: CFrame)
	local place = parts.Root.Position
	if (home.Position - place).Magnitude > PIT and isLoose(player, parts) and isPit(place) then
		Characters.Teleport(player, home)
	end
end

function WaterPeople.new(options: Options): People
	local surge = options.Surge
	local frame, ebb = surge.Frame, surge.Ebb
	local along = frame.XVector
	local swimmers: { [Player]: Swimmer } = setmetatable({}, { __mode = "k" }) :: any

	--- Takes part of somebody's health, if it may.
	local function hurt(player: Player, parts: Characters.Parts, share: number)
		local humanoid = parts.Humanoid
		if
			share > 0
			and options.Deadly
			and Harm.MayDefeat(options.Owner, options.Level, player)
			and not Harm.IsProtected(player, parts)
		then
			Harm.Hurt(player, humanoid, share * humanoid.MaxHealth)
		end
	end

	--- Studs over the ground of its start at which what it runs on is.
	local function groundAt(place: Vector3): number
		return if surge.Ground then surge.Ground(place.X, place.Z) else 0
	end

	--- Tells the anti-cheat what the water does with somebody right now, or doesn't.
	local function allow(
		player: Player,
		parts: Characters.Parts,
		swimmer: Swimmer,
		place: Vector3,
		feet: number,
		t: number
	)
		-- The air that comes ahead of it pushes as well.
		local since = surge.Since(place.X, place.Z, t + EARLY + surge.Gust)
		if since < 0 then
			return
		end
		local surface = surge.Level(place.X, place.Z, since, t)
		local waves = WAVES * surge.Rough(place.X, place.Z, since, t)
		if surface - feet > DEEP - waves and surface > DEEP + groundAt(place) then
			swimmer.SwamAt = t
		end
		local isDeep = t - swimmer.SwamAt < 1
		if not isDeep and surface - feet < Body.SHOES - waves then
			return
		end
		local speed = if since < SWEEPS
			then Body.SWEPT
			else math.ceil(math.abs(surge.Stream(place.X, place.Z, since, t)) / STEPS) * STEPS
		local told = `{speed} {isDeep}`
		if told == swimmer.Told and t - swimmer.ToldAt < RENEWS then
			return
		end
		swimmer.Told, swimmer.ToldAt = told, t
		local limits: AntiCheatTypes.Limits = { Speed = speed + MARGIN }
		if isDeep then
			limits.Speed = speed + MARGIN + Body.STROKE * parts.Humanoid.WalkSpeed
			limits.FreeAir = true
			limits.Rise = math.ceil(math.max(surface - groundAt(place), 0) / STEPS) * STEPS + LEAP
		end
		Allowances.Allow(player, surge.Name, limits, surge.Doing, ALLOWED)
	end

	--- What the water and what is in it do to somebody whom nothing else holds.
	local function batter(
		player: Player,
		parts: Characters.Parts,
		swimmer: Swimmer,
		own: Vector3,
		feet: number,
		since: number,
		velocity: Vector3,
		t: number,
		dt: number
	)
		local place, surface = parts.Root.Position, surge.Level(own.X, own.Z, since, t)
		-- The wave itself, once.
		if swimmer.Place and swimmer.Since < 0 and since < 1.5 then
			local ground = cast(place, Vector3.new(0, -20, 0))
			local under = if ground then frame:PointToObjectSpace(ground.Position).Y else nil
			local front = surge.At(own.X, own.Z)
			local share = Body.reach(front, Body.feet(feet, under) - groundAt(own))
			local hit = share * Course.lee(cast, place, along)
			if hit > Body.SPRAY then
				hurt(player, parts, Body.blow(front, hit) * Body.luck(front, player.UserId))
			end
			return
		end
		local stream = along * surge.Stream(own.X, own.Z, since, t)
		if surface - feet < DRIFTS then
			return
		end
		local slam = swimmer.Slam
		if slam and swimmer.SeenAt == t then
			-- They are still there, so it wasn't only the last that was heard for a while.
			swimmer.Slam = nil
			if velocity:Dot(slam.Way) < slam.Most then
				swimmer.SlammedAt = t
				hurt(player, parts, slam.Share)
				return
			end
		end
		-- Thrown against something: fast before, stopped now, and there it is.
		local before = swimmer.Velocity * LEVEL
		local fast = math.min(before.Magnitude, math.max(stream.Magnitude, 10) + 14)
		local last = swimmer.Place
		if last and before.Magnitude > 10 and t - swimmer.SlammedAt > AGAIN then
			local way = before.Unit
			local lost = fast - math.max(velocity:Dot(way), 0)
			local wall = if lost > 10 then cast(last, way * (WALL + before.Magnitude * dt)) else nil
			if wall and wall.Normal.Y < 0.5 then
				swimmer.Slam = {
					Way = way,
					Most = fast - 10,
					Share = Body.slam(math.min(lost, -fast * way:Dot(wall.Normal))),
				}
				return
			end
		end
		-- What drifts in it hits whoever doesn't drift.
		if stream.Magnitude < 10 then
			swimmer.Exposed = 0
			return
		end
		local flow = stream * Course.lee(cast, place, stream)
		local against = flow.Magnitude - velocity:Dot(flow.Unit)
		-- In front of a wall the water stands, and nothing drifts there.
		if against < 10 or cast(place, flow.Unit * 6) then
			swimmer.Exposed = math.max(swimmer.Exposed - 0.3 * dt, 0)
			return
		end
		swimmer.Exposed += OFTEN * dt * (against / FAST) ^ 2
		local due = 0.8 + 0.5 * math.noise(0.7 * t, player.UserId % 100 + 0.3)
		if swimmer.Exposed > due then
			swimmer.Exposed = 0
			hurt(player, parts, Body.struck(against))
		end
	end

	--- Whoever the water has let go of has to be able to leave.
	local function release(player: Player, parts: Characters.Parts, swimmer: Swimmer, t: number)
		local home, since = swimmer.Home, swimmer.OutAt or t
		swimmer.OutAt = since
		if home and t - since > WAITS then
			swimmer.Home = nil
			letOut(player, parts, home)
		end
	end

	local function look(player: Player, parts: Characters.Parts, t: number, dt: number)
		local root = parts.Root
		local place = frame:PointToObjectSpace(root.Position)
		-- Written so that it is also true for what isn't a number.
		if not (place.Magnitude < FARTHEST) or dt <= 0 then
			return
		end
		local ground = Readings.HeightOverGround(parts, Readings.SolidParams())
		local known = swimmers[player]
		local swimmer: Swimmer = if known and known.Character == parts.Character
			then known
			else {
				Character = parts.Character,
				-- Whoever comes to life in the middle of it has never stood on dry ground.
				Safe = if ground then parts.Character:GetPivot() else nil,
				SeenAt = t,
				Air = Body.AIR + GRACE,
				Velocity = Vector3.zero,
				Since = 0,
				SwamAt = -math.huge,
				WetAt = -math.huge,
				SlammedAt = -math.huge,
				Exposed = 0,
				Told = "",
				ToldAt = -math.huge,
				IsFalling = false,
			}
		swimmers[player] = swimmer
		local feet = place.Y - Readings.StandingHeight(parts)
		local isCovered = Course.isCovered(cast, root.Position, Surge.over(surge, place))
		local since = if isCovered then -1 else surge.Since(place.X, place.Z, t)
		local surface = if since < 0 then -math.huge else surge.Level(place.X, place.Z, since, t)
		local last = swimmer.Place
		local velocity = Vector3.zero
		if last and last ~= root.Position then
			-- What a bad connection held back comes at once, and nobody can say what stopped them in between.
			local seconds = math.max(t - swimmer.SeenAt, dt)
			velocity = (root.Position - last) / seconds
			if seconds > math.max(GAP, 1.5 * dt) then
				swimmer.Velocity, swimmer.Slam = velocity, nil
			end
			swimmer.SeenAt = t
		elseif last and t - swimmer.SeenAt < SILENT then
			-- Nobody who drifts stays at exactly the same place. They go on, and nothing is heard of it.
			velocity = swimmer.Velocity
		else
			swimmer.Velocity = Vector3.zero
		end
		if last and velocity.Magnitude > ELSEWHERE then
			-- Somebody brought them here.
			local isBlink = swimmer.Since < 0 and since >= 0 and (root.Position - last).Magnitude < BLINKS
			velocity, swimmer.Velocity = Vector3.zero, Vector3.zero
			if not isBlink then
				swimmer.Place, swimmer.Since = nil, since
			end
			swimmer.Home, swimmer.OutAt = nil, nil
		end
		local isFree = isLoose(player, parts)
		if not isCovered then
			allow(player, parts, swimmer, place, feet, t)
		end

		-- Water holds somebody for as long as it is there, and snow only while it runs.
		local base = groundAt(place)
		local isLeft = if surge.IsSnow
			then t > surge.Warn and surge.Speed(t) < STILL
			else t > ebb and surface - base < LOW * (surge.Mark(place.X, place.Z) - base)
		if not ground and isFree and swimmer.Safe and swimmer.WetAt > -math.huge and isLeft then
			-- Where nothing is below them they would fall out of the map with the water.
			Characters.Teleport(player, swimmer.Safe)
			swimmer.Place = nil
			return
		end
		if surface > feet + 0.2 then
			swimmer.WetAt = t
			swimmer.Home = swimmer.Home or swimmer.Safe
			swimmer.OutAt = nil
			swimmer.IsFalling = false
			if isFree and not parts.Humanoid.Sit then
				batter(player, parts, swimmer, place, feet, since, velocity, t, dt)
			end
		else
			swimmer.Exposed = 0
			if ground and ground < 1 and root.CFrame.UpVector.Y > UPRIGHT then
				swimmer.Safe = parts.Character:GetPivot()
			end
			if swimmer.WetAt > -math.huge and since > 0 then
				local home = swimmer.Home
				-- Whoever only jumps out of the water comes down on it again.
				local drop = math.min(ground or 0, feet - surface)
				if drop > HIGHER and home and root.Position.Y > home.Y + HIGHER and isFree then
					-- The water got them up there, and they come down without it.
					if not swimmer.IsFalling then
						swimmer.IsFalling = true
						Landing.Watch(player, parts.Character, home, Landing.Shield(parts))
					end
				elseif ground and ground < 1 then
					swimmer.IsFalling = false
					release(player, parts, swimmer, t)
				end
			end
		end
		-- Whoever is held can't come up for air, so theirs lasts.
		if isFree then
			local health = parts.Humanoid.Health / math.max(parts.Humanoid.MaxHealth, 1)
			-- Snow buries nobody deeper than to the chest, so nobody chokes in it.
			local isUnder = not surge.IsSnow
				and surface - place.Y > Body.HEAD
				and not Course.isPocket(cast, root.Position)
			swimmer.Air = if isUnder
				then math.max(swimmer.Air - dt, 0)
				else math.min(
					Body.breathe(swimmer.Air, false, dt, health) + GRACE * dt,
					Body.AIR + GRACE
				)
			if isUnder and swimmer.Air <= 0 then
				hurt(player, parts, Body.CHOKES * dt)
			end
		end
		-- What only pushes somebody for a moment, such as a hop, doesn't save them from the wave: it is due until they are free.
		local isMissed = swimmer.Place ~= nil and swimmer.Since < 0 and since >= 0 and not isFree
		swimmer.MetAt = if isMissed then swimmer.MetAt or t else nil
		if not swimmer.MetAt or t - swimmer.MetAt > MOMENT then
			swimmer.Since = since
		end
		swimmer.Place = root.Position
		swimmer.Velocity = swimmer.Velocity:Lerp(velocity, 0.6)
	end

	return {
		Look = look,
		Drop = function(player, parts)
			local swimmer = swimmers[player]
			if
				not swimmer
				or swimmer.Character ~= parts.Character
				or swimmer.WetAt == -math.huge
				or not isLoose(player, parts)
			then
				return
			end
			local safe, home = swimmer.Safe, swimmer.Home
			local place = frame:PointToObjectSpace(parts.Root.Position)
			-- Also whoever has just jumped out of it.
			if place.Y > groundAt(place) and safe and not swimmer.OutAt then
				Landing.Watch(player, parts.Character, safe, Landing.Shield(parts))
			end
			if home then
				task.delay(WAITS, function()
					local now = Characters.Get(player)
					if now and now.Character == parts.Character then
						letOut(player, now, home)
					end
				end)
			end
		end,
	}
end

return WaterPeople
