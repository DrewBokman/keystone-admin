--!strict
--[[
	What a tornado does to people. The server looks at everyone ten times a second and moves them with constraints,
	which their own devices follow, because those simulate the characters.

	  "Wind"     Someone near it is pulled towards it and around it. They can still walk, and get away in time.
	  "Whirl"    Someone who gets too close is held: carried around and up, turning, and then thrown out.

	THESE ARE THE ONLY PLACES where a tornado moves anyone, and an anti-cheat has to know both: they are effects, with
	the attributes Keystone_Wind and Keystone_Whirl, and Keystone's own is told their highest speeds as Allows.

	Nobody gets hurt. Whoever is held gets a force field that can't be seen until they have landed, since a game can
	have fall damage of its own, and is only thrown to where there is ground. Only a deadly one defeats people, at the
	moment it would throw them, and only those who rank below whoever started it and aren't protected. When that one
	leaves, it defeats nobody any more.

	Left alone are people who sit, are anchored, or whom something of Keystone's holds or carries, such as a jail or a
	black hole. Walls give shelter, and walls with a roof all of it. Nothing that anyone is told says who is near it, since
	that could be staff whom nobody sees.

	The dancing copies of people aren't held. It throws them right away, see Copies, and they fall apart if it is deadly.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Dangers = require(script.Parent.Dangers)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Ground = require(script.Parent.Ground)
local Harm = require(script.Parent.Harm)
local Lift = require(script.Parent.Lift)
local Permissions = require(Server.Permissions)
local Readings = require(script.Parent.Readings)
local Timeline = require(Server.Parent.Shared.TornadoTimeline)

type Parts = Characters.Parts

--- Speeds in studs per second, distances in studs from the middle of the foot.
export type Force = {
	--- From here on it pulls, and from here on it holds.
	Reach: number,
	Hold: number,
	--- Towards it and around it, for someone who is pulled and just not held yet.
	Pull: number,
	Drift: number,
	--- For someone who is held: around it, up, and to what height.
	Around: number,
	Lift: number,
	Height: number,
	--- Seconds until it lets go.
	Seconds: number,
	--- How it throws them.
	Out: number,
	Up: number,
	--- How fast they turn, in radians per second.
	Turn: number,
}

export type Storm = {
	--- 1 to 5.
	Strength: number,
	--- Its way, for Timeline.foot.
	Points: { Vector3 },
	Deadly: boolean,
	Owner: Player,
	--- Level that whoever started it had then. They may leave or be demoted.
	Level: number,
}

--- What it did to somebody.
type Person = {
	--- How often it held them, and when it may touch them again.
	Times: number,
	RestUntil: number,
	Held: Held?,
	--- Since they were let go, until they have landed.
	Falling: Falling?,
	--- When there was no safe way out for them, how long not to look for one again.
	StuckUntil: number,
}
type Held = {
	Since: number,
	--- Where they were, how far from the middle they are kept, and where they were at the last look.
	Start: CFrame,
	Radius: number,
	Last: Vector3,
	--- A way out that was safe when it took them.
	Out: Vector3,
	Shield: ForceField?,
	--- Until when they are being thrown.
	ThrownUntil: number?,
}
type Falling = { Start: CFrame, Shield: ForceField?, Until: number, LandedAt: number? }
--- The tornado at one look: where its foot is, how fast that travels, and how strong the wind is, 0 to 1.
--- A young one isn't as wide yet, and reaches only that part of its distances.
type Wind = { Foot: Vector3, Travel: Vector3, Power: number, Grown: number }

export type Whirl = {
	--- Looks at everyone. Call it every Whirl.TICK seconds, with seconds since the beginning.
	Look: (t: number) -> (),
	--- Lets go of everyone, and goes on looking after whoever is in the air until they have landed.
	Finish: () -> (),
}

local Whirl = {}

--- By strength, 1 to 5.
Whirl.FORCES = {
	{
		Reach = 14,
		Hold = 5,
		Pull = 5,
		Drift = 3,
		Around = 8,
		Lift = 14,
		Height = 4,
		Seconds = 0.5,
		Out = 16,
		Up = 16,
		Turn = 1.5,
	},
	{
		Reach = 26,
		Hold = 8,
		Pull = 8,
		Drift = 5,
		Around = 14,
		Lift = 18,
		Height = 12,
		Seconds = 1.2,
		Out = 24,
		Up = 22,
		Turn = 2,
	},
	{
		Reach = 52,
		Hold = 23,
		Pull = 11,
		Drift = 8,
		Around = 22,
		Lift = 22,
		Height = 26,
		Seconds = 2.2,
		Out = 34,
		Up = 28,
		Turn = 2.4,
	},
	{
		Reach = 75,
		Hold = 34,
		Pull = 13,
		Drift = 10,
		Around = 28,
		Lift = 26,
		Height = 42,
		Seconds = 3.2,
		Out = 44,
		Up = 34,
		Turn = 2.7,
	},
	{
		Reach = 145,
		Hold = 86,
		Pull = 14,
		Drift = 12,
		Around = 34,
		Lift = 28,
		Height = 60,
		Seconds = 4.2,
		Out = 54,
		Up = 40,
		Turn = 3,
	},
} :: { Force }

--- Seconds between looks.
Whirl.TICK = 0.1

local WIND, WHIRL = "Wind", "Whirl"
--- What holds the constraints, in the root part. Client/Effects/Wind reads the attribute.
local WIND_NAME, WHIRL_NAME = Disguise.Get("KeystoneWind"), Disguise.Get("KeystoneWhirl")
local PULL = "Pull"

--- The wind on the ground moves people from this strength on.
local LEAST_POWER = 0.35
--- Someone who is pulled is let go this much further out, so that it doesn't start and stop all the time.
local SLACK = 1.1
--- With less gravity than this, nobody is held: they would fly too far, or never come down.
local LEAST_GRAVITY = 20
--- Seconds until a way out is looked for again when there was none, which takes many rays.
local STUCK = 1
--- Changes of the wind that nobody feels, in studs per second. Each one that is set goes to every device.
local PULL_STEP = 0.5
--- Nobody further up is touched, as a part of the height of the funnel, and nobody this many studs below its foot.
local TOO_HIGH, TOO_LOW = 0.4, 30
--- How hard people are pushed, and turned, in studs per second squared and per unit of mass.
local FORCE = 900
local TORQUE = 4000
--- What is left of someone's walking speed in the wind.
local WALKING = 0.9
--- Seconds in which it takes hold, and in which it throws.
local GRAB_SECONDS = 0.6
local THROW_SECONDS = 0.25
--- Someone who is held is at least this many studs from the middle.
local CLOSEST = 4
--- Seconds after being thrown in which it leaves someone alone, and how often it takes the same person.
local REST = 6
local MOST_TIMES = 3
--- Someone who gets this far between two looks was taken elsewhere.
local TAKEN_AWAY = 40
--- Studs above someone in which a roof keeps them from being lifted, and in which a ceiling ends a flight.
local ROOF = 12
local CEILING = 6
--- Studs towards the funnel in which walls are looked for at least, and how far apart two rays are. One of them alone
--- can hit a lamp post.
local WALL_REACH = 16
local WALL_WIDTH = 1.5
--- How much gets through a wall, by strength.
local THROUGH_WALL = { 0, 0, 0, 1 / 3, 1 / 3 }
--- Ground has to be this many studs below someone, or below the lowest place on their way.
local DROP = 20
--- Studs between places that are looked at on that way.
local LOOK_EVERY = 6
--- Ways to throw them, in degrees from straight out.
local TURNS = { 0, 45, -45, 90, -90, 180 }
--- Studs over the ground at which someone has landed, and below their start at which they are lost.
local LANDED = 1.5
local LOST = 10
--- Seconds that the force field lasts after landing, and at most after they were let go.
local PROTECTION = 1
local LONGEST_FALL = 6

--- What the anti-cheat leaves to someone who is held, also until they have landed and stopped.
local function whirlAllows(force: Force): Effects.Allows
	return {
		Limits = { Speed = force.Out + force.Up, FreeAir = true, Rise = force.Height + 30 },
		Tail = 5,
	}
end

--- And to someone who walks in the wind.
local function windAllows(force: Force, walkSpeed: number): Effects.Allows
	return { Limits = { Speed = force.Pull + force.Drift + WALKING * walkSpeed + 6 }, Tail = 2 }
end

local function level(vector: Vector3): Vector3
	return vector * Vector3.new(1, 0, 1)
end

--- The direction in which the funnel turns, for someone at a place that is this way from its middle.
local function around(out: Vector3): Vector3
	return Vector3.new(out.Z, 0, -out.X)
end

local function findPusher(parts: Parts, name: string): LinearVelocity?
	local attachment = parts.Root:FindFirstChild(name)
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity")
end

--- Pushes a character with a constraint until the cleanup that is returned is called. Its velocity comes later.
local function attach(parts: Parts, name: string): (Attachment, LinearVelocity, () -> ())
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	local pusher = Instance.new("LinearVelocity")
	pusher.Enabled = false
	pusher.RelativeTo = Enum.ActuatorRelativeTo.World
	pusher.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	pusher.ForceLimitsEnabled = true
	pusher.Attachment0 = attachment
	pusher.Parent = attachment
	attachment.Parent = parts.Root
	return attachment, pusher, function()
		attachment:Destroy()
	end
end

--- Sets the wind that someone feels. It starts the effect if they don't have it.
local function blow(player: Player, parts: Parts, force: Force, pull: Vector3)
	local walkSpeed = parts.Humanoid.WalkSpeed
	if not Effects.Has(player, WIND) then
		Effects.StartOnBoth(player, WIND, function(body)
			local _, pusher, cleanup = attach(body, WIND_NAME)
			pusher.ForceLimitMode = Enum.ForceLimitMode.PerAxis
			return cleanup
		end, {}, windAllows(force, walkSpeed))
	end
	local pusher = findPusher(parts, WIND_NAME)
	if not pusher then
		return
	end
	local attachment = pusher.Parent :: Attachment
	-- Coils and commands change how fast someone walks.
	if attachment:GetAttribute("WalkSpeed") ~= walkSpeed then
		attachment:SetAttribute("WalkSpeed", walkSpeed)
		Effects.SetAllows(player, WIND, windAllows(force, walkSpeed))
	end
	-- Only over the ground, so they can jump and fall.
	local most = parts.Root.AssemblyMass * FORCE
	pusher.MaxAxesForce = Vector3.new(most, 0, most)
	local last = attachment:GetAttribute(PULL)
	if typeof(last) ~= "Vector3" then
		pusher.VectorVelocity = pull
	elseif (last - pull).Magnitude < PULL_STEP then
		return
	end
	-- From here on their own device sets the velocity, and adds what they walk, which it knows at once.
	attachment:SetAttribute(PULL, pull)
	pusher.Enabled = true
end

--- How much of the wind gets to someone behind walls, and whether it can lift them.
local function shelter(root: Vector3, inwards: Vector3, distance: number, strength: number): (number, boolean)
	local params = Readings.SolidParams()
	local ray = inwards * math.max(distance, WALL_REACH)
	local aside = around(inwards) * WALL_WIDTH
	local hasWall = Workspace:Raycast(root + aside, ray, params) ~= nil
		and Workspace:Raycast(root - aside, ray, params) ~= nil
	local hasRoof = Workspace:Raycast(root, Vector3.new(0, ROOF, 0), params) ~= nil
	if hasWall and hasRoof then
		return 0, false
	elseif hasWall then
		return THROUGH_WALL[strength], false
	end
	return 1, not hasRoof
end

--- Studs down to the ground below a place, or nil without any near enough.
local function heightAt(place: Vector3, most: number): number?
	local hit = Workspace:Raycast(place, Vector3.new(0, -most, 0), Readings.SolidParams())
	return if hit then hit.Distance else nil
end

--- The way that someone is thrown, or nil when nowhere is safe. Height is that of their middle over the ground.
local function findWayOut(
	from: Vector3,
	out: Vector3,
	force: Force,
	height: number,
	gravity: number
): Vector3?
	gravity = math.max(gravity, LEAST_GRAVITY)
	local seconds = (force.Up + math.sqrt(force.Up ^ 2 + 2 * gravity * height)) / gravity
	local flight = force.Out * (seconds + THROW_SECONDS)
	for _, turn in TURNS do
		local way = CFrame.Angles(0, math.rad(turn), 0):VectorToWorldSpace(out)
		if Ground.IsSafe(from, way * flight, height + DROP, math.ceil(flight / LOOK_EVERY)) then
			return way
		end
	end
	return nil
end

function Whirl.new(storm: Storm): Whirl
	local strength = storm.Strength
	local kind, force = Timeline.KINDS[strength], Whirl.FORCES[strength]
	local people: { [Player]: Person } = {}
	--- The lowest level that whoever started it had so far, and none any more once they have left.
	local lowest = storm.Level
	local lastLook = 0

	local function mayDefeat(player: Player, parts: Parts): boolean
		return storm.Deadly
			and Harm.MayDefeat(storm.Owner, lowest, player)
			and not Harm.IsProtected(player, parts)
	end

	--- A force field that nobody sees.
	local function newShield(parts: Parts): ForceField
		local shield = Instance.new("ForceField")
		shield.Name = WHIRL_NAME
		shield.Visible = false
		shield.Parent = parts.Character
		return shield
	end

	--- It lets go of someone, who then falls or lands.
	local function release(player: Player, person: Person, t: number)
		local held = person.Held
		if held then
			person.Held = nil
			person.RestUntil = t + REST
			person.Falling = { Start = held.Start, Shield = held.Shield, Until = t + LONGEST_FALL }
		end
		Effects.Stop(player, WHIRL)
	end

	--- Watches someone come down. Whoever has nothing below them after all is put back.
	local function fall(player: Player, person: Person, falling: Falling, parts: Parts?, t: number)
		if parts and not falling.LandedAt then
			local height = Readings.HeightOverGround(parts, Readings.SolidParams())
			if height and height <= LANDED then
				falling.LandedAt = t
			elseif not height and parts.Root.Position.Y < falling.Start.Y - LOST and Lift.IsFree(player) then
				Characters.Teleport(player, falling.Start)
				falling.LandedAt = t
			end
		end
		if not parts or t > falling.Until or t > (falling.LandedAt or math.huge) + PROTECTION then
			person.Falling = nil
			if falling.Shield then
				falling.Shield:Destroy()
			end
		end
	end

	--- Takes hold of someone who is in its middle, if there is a safe way out for them.
	local function grab(
		player: Player,
		person: Person,
		parts: Parts,
		out: Vector3,
		distance: number,
		t: number
	)
		local root = parts.Root
		local gravity = Lift.GravityOf(player)
		local way = if gravity >= LEAST_GRAVITY
			then findWayOut(root.Position, out, force, 3, gravity)
			else nil
		if not way then
			person.StuckUntil = t + STUCK
			return false
		end
		local earlier = person.Falling
		person.Falling = nil
		person.Times += 1
		person.Held = {
			Since = t,
			Start = root.CFrame,
			Radius = math.clamp(
				distance,
				math.max(0.45 * force.Hold, CLOSEST),
				math.max(force.Hold, CLOSEST)
			),
			Last = root.Position,
			Out = way,
			Shield = (earlier and earlier.Shield)
				or if mayDefeat(player, parts) then nil else newShield(parts),
		}
		Effects.Start(player, WHIRL, function(body)
			local attachment, pusher, cleanup = attach(body, WHIRL_NAME)
			pusher.ForceLimitMode = Enum.ForceLimitMode.Magnitude
			-- Upright, so that nobody lands on their head and the camera stays calm.
			local turner = Instance.new("AngularVelocity")
			turner.RelativeTo = Enum.ActuatorRelativeTo.World
			turner.AngularVelocity = Vector3.new(0, force.Turn, 0)
			turner.MaxTorque = body.Root.AssemblyMass * TORQUE
			turner.Attachment0 = attachment
			turner.Parent = attachment
			return cleanup
		end, false, whirlAllows(force))
		-- After it, so that something is allowed all the time.
		Effects.Stop(player, WIND)
		return true
	end

	local function steer(parts: Parts, velocity: Vector3)
		local pusher = findPusher(parts, WHIRL_NAME)
		if pusher then
			pusher.MaxForce = parts.Root.AssemblyMass * FORCE
			pusher.VectorVelocity = velocity
			pusher.Enabled = true
		end
	end

	--- Ends the hold: with a push outwards, or with being defeated.
	local function throw(player: Player, held: Held, parts: Parts, out: Vector3, t: number)
		if not held.Shield then
			if mayDefeat(player, parts) then
				Effects.Stop(player, WHIRL)
				Harm.Hurt(player, parts.Humanoid, math.huge)
				return
			end
			-- They could have been defeated when it took them, but not any more.
			held.Shield = newShield(parts)
		end
		local height = heightAt(parts.Root.Position, force.Height + 2 * DROP)
		local way = if height
			then findWayOut(parts.Root.Position, out, force, height, Lift.GravityOf(player))
			else held.Out
		local push: Vector3 = way or Vector3.zero
		steer(parts, push * force.Out + Vector3.new(0, force.Up, 0))
		held.ThrownUntil = t + THROW_SECONDS
	end

	--- Carries someone on who is held.
	local function carry(player: Player, person: Person, held: Held, parts: Parts, t: number, wind: Wind)
		local position = parts.Root.Position
		local wasTaken = (position - held.Last).Magnitude > TAKEN_AWAY
		held.Last = position
		if
			wasTaken
			or not Effects.Has(player, WHIRL)
			or not Lift.IsFree(player)
			or parts.Root.Anchored
			or parts.Humanoid.SeatPart
			or t >= (held.ThrownUntil or math.huge)
		then
			release(player, person, t)
			return
		elseif held.ThrownUntil then
			return
		end
		local offset = level(position - wind.Foot)
		local distance = math.max(offset.Magnitude, 0.1)
		local out = if offset.Magnitude > 0.1 then offset / distance else held.Out
		local climb = math.min(force.Lift, 3 * (held.Start.Y + force.Height - position.Y))
		local params = Readings.SolidParams()
		if
			t - held.Since >= force.Seconds
			or wind.Power < LEAST_POWER
			or (climb > 0 and Workspace:Raycast(position, Vector3.new(0, CEILING, 0), params) ~= nil)
			or not heightAt(position, force.Height + 2 * DROP)
		then
			throw(player, held, parts, out, t)
			return
		end
		local grip = math.min((t - held.Since + Whirl.TICK) / GRAB_SECONDS, 1)
		steer(
			parts,
			wind.Travel
				+ around(out) * force.Around * grip
				- out * math.clamp(2 * (distance - held.Radius), -force.Out, force.Out)
				+ Vector3.new(0, climb * grip, 0)
		)
	end

	--- What the wind does to someone who isn't held.
	local function touch(player: Player, person: Person, parts: Parts, t: number, wind: Wind)
		local root = parts.Root
		local offset = level(root.Position - wind.Foot)
		local distance = offset.Magnitude
		local above = root.Position.Y - wind.Foot.Y
		local isWindy = Effects.Has(player, WIND)
		if
			wind.Power < LEAST_POWER
			or distance >= wind.Grown * force.Reach * (if isWindy then SLACK else 1)
			or above > TOO_HIGH * kind.Height
			or above < -TOO_LOW
			or t < person.RestUntil
			or parts.Humanoid.SeatPart
			or root.Anchored
			or not Lift.IsFree(player)
			or Effects.Has(player, "Noclip")
			or Effects.Has(player, "Blast")
			or Effects.Has(player, "Devour")
			-- Someone who jumps has ground below them, someone who falls into a gap doesn't.
			or not heightAt(root.Position, DROP)
		then
			Effects.Stop(player, WIND)
			return
		end
		local hold = wind.Grown * force.Hold
		local out = if distance > 0.1 then offset / distance else -root.CFrame.LookVector
		local share, canLift = shelter(root.Position, -out, distance - kind.Foot, strength)
		if share <= 0 then
			Effects.Stop(player, WIND)
			return
		end
		if canLift and distance < hold and person.Times < MOST_TIMES and t >= person.StuckUntil then
			if grab(player, person, parts, out, distance, t) then
				return
			end
		end
		-- It is strongest where it takes hold, and calmer in the very middle.
		local near = if distance > hold
			then math.max(1 - (distance - hold) / (wind.Grown * force.Reach - hold), 0)
			else distance / hold
		local amount = near * share * wind.Power
		blow(player, parts, force, (around(out) * force.Drift - out * force.Pull) * amount)
	end

	--- Throws a dancing copy that is as near as somebody would be held.
	local function throwCopy(copy: Copies.Copy, wind: Wind)
		if not Copies.Stands(copy) or wind.Power < LEAST_POWER then
			return
		end
		local position = Copies.PlaceOf(copy)
		local offset = level(position - wind.Foot)
		local distance, above = offset.Magnitude, position.Y - wind.Foot.Y
		if distance >= wind.Grown * force.Hold or above > TOO_HIGH * kind.Height or above < -TOO_LOW then
			return
		end
		local out = if distance > 0.1 then offset / distance else Vector3.xAxis
		local _, canLift = shelter(position, -out, distance - kind.Foot, strength)
		if canLift then
			local speed = (out + around(out)).Unit * force.Out + Vector3.new(0, 1.4 * force.Up, 0)
			Copies.Hurt(copy, if storm.Deadly and lowest >= copy.Level then math.huge else 0, speed)
		end
	end

	local function lookAtAll(t: number)
		local foot = Timeline.foot(storm.Points, kind, t)
		local wind: Wind = {
			Foot = foot,
			Travel = level(Timeline.foot(storm.Points, kind, t + 0.2) - foot) / 0.2,
			Power = Timeline.power(kind, t),
			Grown = Timeline.grown(kind, t),
		}
		lastLook = t
		Dangers.Note(storm, foot, wind.Grown * force.Reach, if wind.Power > 0 then 1 else 0)
		local owner = storm.Owner
		lowest = if owner.Parent == Players
			then math.min(lowest, Permissions.GetRole(owner).Level)
			else -math.huge
		for _, player in Players:GetPlayers() do
			local person: Person = people[player] or { Times = 0, RestUntil = 0, StuckUntil = 0 }
			people[player] = person
			local parts = Characters.Get(player)
			local held, falling = person.Held, person.Falling
			if held and parts then
				carry(player, person, held, parts, t, wind)
			elseif held then
				release(player, person, t)
			elseif parts then
				touch(player, person, parts, t, wind)
			end
			if falling and person.Falling == falling then
				fall(player, person, falling, parts, t)
			end
		end
		for _, copy in Copies.GetAll() do
			throwCopy(copy, wind)
		end
	end

	--- Looks after those who are still in the air. A tornado that comes after this one takes over whom it holds.
	local function lookAfterAll(t: number): boolean
		local isBusy = false
		for player, person in people do
			local falling = person.Falling
			if not falling then
				continue
			end
			if player.Parent ~= Players or Effects.Has(player, WHIRL) then
				person.Falling = nil
				if falling.Shield then
					falling.Shield:Destroy()
				end
			else
				fall(player, person, falling, Characters.Get(player), t)
				isBusy = isBusy or person.Falling ~= nil
			end
		end
		return isBusy
	end

	local function finish()
		for player, person in people do
			if player.Parent ~= Players then
				continue
			end
			Effects.Stop(player, WIND)
			local held = person.Held
			if held then
				-- Whoever wasn't defeated by a deadly one until now isn't hurt by the fall either.
				local parts = Characters.Get(player)
				held.Shield = held.Shield or if parts then newShield(parts) else nil
				release(player, person, lastLook)
			end
		end
		task.spawn(function()
			local t = lastLook
			while lookAfterAll(t) do
				t += task.wait(Whirl.TICK)
			end
			table.clear(people)
		end)
	end

	return { Look = lookAtAll, Finish = finish }
end

return Whirl
