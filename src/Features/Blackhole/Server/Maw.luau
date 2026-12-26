--!strict
--[[
	What a black hole does to people, clones and loose things. The server looks at everyone ten times a second and moves
	them with constraints, which their own devices follow, because those simulate the characters.

	  "Tide"      Whoever is near it is pulled towards it. They can still walk, and get away unless they are close.
	  "Devour"    Whoever gets below it is held: up and around it in an ever closer spiral. At the edge they are gone for a
	              moment, which devices draw, see Client/Effects/Blackhole/Stretch, and then they are at a spawn.

	THESE ARE THE ONLY PLACES where a black hole moves anyone, apart from the push of its flash, which is Blast's. Both are
	effects, with the attributes Keystone_Tide and Keystone_Devour, and Keystone's anti-cheat is told their highest speeds.

	Only people who rank below whoever started it are pulled, and that one if they asked for it. When they leave, nobody is
	taken any more. Left alone are people whom god mode or a force field protects, who sit, are anchored, or are held or
	carried by something of Keystone's. Walls towards it and roofs give shelter. Nobody gets hurt: whoever is held has a force
	field that can't be seen until they stand again, since a game can have fall damage of its own.

	Clones are taken as well, never more than some of them at once, and end up where they stood. So does every loose thing:
	they don't collide while they fly, so that they hit nobody, and wait in the black until it is over. A pile goes from the
	top, and what something else lies on stays. At its place a thing is held, without colliding, until nobody is next to it
	and what it stood on is there.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Blast = require("@Server/Services/Blast")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Harm = require("@Server/Services/Harm")
local Landing = require("@Server/Services/Landing")
local Lift = require("@Server/Services/Lift")
local Loose = require("@Server/Services/Loose")
local Permissions = require("@Server/Permissions")
local Readings = require("@Server/Services/Readings")
local Timeline = require("@Features/Blackhole/Shared/BlackholeTimeline")
local Travel = require("@Server/Services/Travel")

type Parts = Characters.Parts

export type Options = {
	Owner: Player,
	--- Level that whoever started it had then. They may leave or be demoted.
	Level: number,
	--- Whether it takes them as well.
	TakesOwner: boolean,
	--- On the ground below it.
	Position: Vector3,
	Scale: number,
	Seconds: number,
	Seed: number,
	--- Called when somebody, or a clone, gets to the edge. Without a player it is a clone.
	OnEaten: (character: Model, player: Player?) -> (),
}

--- What it did to somebody.
type Person = {
	--- How often it took them, and when it may touch them again.
	Times: number,
	RestUntil: number,
	Held: Held?,
}
type Held = {
	Parts: Parts,
	Since: number,
	--- Where they were when it took them and at the last look, and how close they came and when.
	Start: CFrame,
	Last: Vector3,
	Closest: number,
	CloserAt: number,
	Shield: ForceField,
	--- When they got to the edge.
	EatenAt: number?,
}
type Clone = {
	Copy: Copies.Copy,
	--- The body that it has for as long as it is held.
	Parts: Parts,
	Start: CFrame,
	Since: number,
	EatenAt: number?,
	Pusher: LinearVelocity,
	LetGo: (eyes: Vector3?) -> (),
	IsGone: boolean,
}
type Flying = {
	Thing: Loose.Thing,
	--- When it lifts off.
	At: number,
	--- What it changed of its parts: whether they collide and touch.
	Parts: { [BasePart]: { Collides: boolean, Touches: boolean } }?,
	IsInside: boolean,
	--- It is at its place again, and fixed there until everything that it stands on is as well.
	IsHome: boolean,
}

local Maw = {
	--- Seconds between looks.
	TICK = 0.1,
	--- Studs from below its middle in which it pulls people.
	REACH = 100,
}
Maw.__index = Maw

local TIDE, DEVOUR = "Tide", "Devour"
--- What holds the constraints, in the root part. Client/Effects/Tide reads the attribute.
local TIDE_NAME, DEVOUR_NAME = Disguise.Get("KeystoneTide"), Disguise.Get("KeystoneDevour")
local PULL = "Pull"

--- Studs from below its middle in which it takes hold of somebody at full strength, and how far below its middle and above
--- it somebody can be.
local TAKES, BELOW, ABOVE = 40, 95, 60
--- Studs per second towards it: for somebody who can still walk, where the pull begins and where it takes hold. A usual
--- player walks at 16.
local WEAK, STRONG = 2, 12
--- What is left of someone's walking speed meanwhile.
local WALKING = 0.9
--- Studs per second of whoever is held: towards it from far and at the edge, and around it.
local INWARDS, PLUNGE, AROUND, SWIRL = 17, 40, 12, 26
--- Seconds in which it takes hold.
local GRIPS = 0.8
--- How far from its middle somebody gets to the edge, in radii of the black, and some studs more.
local EDGE, EDGE_MORE = 1.15, 3
--- Seconds after which somebody who doesn't get any closer is let go, seconds for which it holds anyone at most, and how
--- often it takes the same person and how long it leaves them alone after that.
local STUCK, LONGEST, MOST_TIMES, REST = 1.5, 10, 2, 7
--- Seconds after which somebody who should be back at a spawn is let go anyway.
local LOST = 6
--- Studs between people who come back to the same spawn.
local CROWDED = 3.5
--- With less gravity nobody is taken: those that it lets go of would never come down.
local LEAST_GRAVITY = 20
--- Studs from somebody towards it, and up, in which something shelters them, and how far apart two rays are. One of them
--- alone can hit a lamp post.
local WALL, ROOF, WIDE = 26, 14, 1.5
--- Ground has to be this many studs below somebody. Whoever falls into a gap falls.
local DROP = 20
--- Somebody who gets this far between two looks was taken elsewhere.
local TAKEN_AWAY = 40
--- Changes of the pull that nobody feels, in studs per second. Each one that is set goes to every device.
local PULL_STEP = 0.5
--- How hard people are pushed, in studs per second squared, and turned.
local FORCE, TORQUE, TURNS = 900, 4000, 1.6
--- How strong the flash pushes whoever is near, and in how many studs.
local PUSHES, PUSHES_REACH = 0.7, 110

--- Clones at once, looks between two times that more of them are taken, and how many then.
local MOST_CLONES, CLONE_LOOKS, CLONES_TAKEN = 10, 5, 3

--- Studs from below its middle in which loose things are looked for, less where there are too many parts, and how many of
--- them are looked at closely and taken at most.
local THINGS, MOST_LOOKS, MOST_THINGS = { 80, 45, 25 }, 300, 40
--- Radii of the black that something may be large, to be hidden in it.
local FITS = 0.62
--- Seconds from the first pull until the first of them lifts off and until the last one does.
local LIFTS, LIFTS_LAST = 1, 9
--- Seconds until something is looked at again that something else lies on.
local LATER = 0.5
--- Seconds between looks at things whose place is taken, and after which they collide again anyway.
local AGAIN, WAITS = 0.5, 60

export type Maw = typeof(setmetatable(
	{} :: {
		Options: Options,
		Middle: Vector3,
		People: { [Player]: Person },
		Clones: { Clone },
		--- Those that it has taken before.
		Taken: { [Copies.Copy]: true },
		Things: { Flying },
		--- The lowest level that whoever started it had so far, and none any more once they have left.
		Lowest: number,
		Looks: number,
		--- When Look was called last, on the time of the show and on os.clock.
		At: number,
		Clock: number,
		Spawns: { SpawnLocation }?,
		Random: Random,
		Moving: RBXScriptConnection?,
		HasFlashed: boolean,
		IsOver: boolean,
	},
	Maw
))

local LEVEL = Vector3.new(1, 0, 1)

--- What the anti-cheat leaves to somebody who is held, also until they have landed and stopped.
local function devourAllows(scale: number): Effects.Allows
	return {
		Limits = {
			Speed = PLUNGE + SWIRL + 12,
			FreeAir = true,
			Rise = (Timeline.HEIGHT + Timeline.OUTER * Timeline.RADIUS) * scale + 25,
		},
		Tail = 5,
	}
end

--- And to somebody who walks while it pulls.
local function tideAllows(walkSpeed: number): Effects.Allows
	return { Limits = { Speed = STRONG + WALKING * walkSpeed + 6 }, Tail = 2 }
end

local function findPusher(parts: Parts, name: string): LinearVelocity?
	local attachment = parts.Root:FindFirstChild(name)
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity")
end

--- Something that pushes a body, and what it is in. Its velocity comes later.
local function attach(root: BasePart, name: string): (Attachment, LinearVelocity)
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	local pusher = Instance.new("LinearVelocity")
	pusher.Enabled = false
	pusher.RelativeTo = Enum.ActuatorRelativeTo.World
	pusher.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	pusher.ForceLimitsEnabled = true
	pusher.Attachment0 = attachment
	pusher.Parent = attachment
	attachment.Parent = root
	return attachment, pusher
end

local function steer(pusher: LinearVelocity?, mass: number, velocity: Vector3)
	if pusher then
		pusher.MaxForce = mass * FORCE
		pusher.VectorVelocity = velocity
		pusher.Enabled = true
	end
end

function Maw.new(options: Options): Maw
	return setmetatable({
		Options = options,
		Middle = Timeline.middle(options.Position, options.Scale),
		People = {},
		Clones = {},
		Taken = {},
		Things = {},
		Lowest = options.Level,
		Looks = 0,
		At = 0,
		Clock = os.clock(),
		Spawns = nil,
		Random = Random.new(options.Seed + 3),
		Moving = nil,
		HasFlashed = false,
		IsOver = false,
	}, Maw)
end

------------------------------------------------------------------------------------- where it pulls to

--- The velocity on the way in: up and around it, closer and closer.
local function flow(self: Maw, place: Vector3): Vector3
	local scale = self.Options.Scale
	local toward = self.Middle - place
	local away = toward.Magnitude
	if away < 0.5 then
		return Vector3.zero
	end
	local near = 1 - math.clamp(away / ((Timeline.HEIGHT + TAKES) * scale), 0, 1)
	local out = place - self.Middle
	local across = Vector3.new(out.Z, 0, -out.X)
	-- Straight below it there is no way around.
	local swirl = if across.Magnitude > 0.1
		then across.Unit * (AROUND + (SWIRL - AROUND) * near) * math.min(across.Magnitude / 8, 1)
		else Vector3.zero
	local inwards = math.min(INWARDS + (PLUNGE - INWARDS) * near ^ 2, 6 * away)
	return toward.Unit * inwards + swirl
end

--- How far from its middle somebody is gone.
local function edge(self: Maw, t: number): number
	return EDGE * Timeline.RADIUS * self.Options.Scale * Timeline.size(t, self.Options.Seconds) + EDGE_MORE
end

--- Whether walls between somebody and the black hole, or a roof, keep them where they are.
local function isSheltered(self: Maw, place: Vector3, solid: RaycastParams?): boolean
	local params = solid or Readings.SolidParams()
	local toward = self.Middle - place
	local way = toward.Unit * math.min(WALL, toward.Magnitude)
	local level = toward * LEVEL
	local aside = if level.Magnitude > 0.1
		then Vector3.new(level.Z, 0, -level.X).Unit * WIDE
		else Vector3.xAxis * WIDE
	return Workspace:Raycast(place, Vector3.new(0, ROOF, 0), params) ~= nil
		or (
			Workspace:Raycast(place + aside, way, params) ~= nil
			and Workspace:Raycast(place - aside, way, params) ~= nil
		)
end

------------------------------------------------------------------------------------- people

--- Whether it may do anything to somebody at all.
local function mayTouch(self: Maw, player: Player, parts: Parts, except: ForceField?): boolean
	local options = self.Options
	local isBelow = if player == options.Owner
		then options.TakesOwner
		else Harm.MayDefeat(options.Owner, self.Lowest, player)
	return isBelow and self.Lowest > -math.huge and not Harm.IsProtected(player, parts, except)
end

--- Pulls somebody who can still walk. It starts the effect if they don't have it.
local function drag(player: Player, parts: Parts, pull: Vector3)
	local walkSpeed = parts.Humanoid.WalkSpeed
	if not Effects.Has(player, TIDE) then
		Effects.StartOnBoth(player, TIDE, function(body)
			local attachment, pusher = attach(body.Root, TIDE_NAME)
			pusher.ForceLimitMode = Enum.ForceLimitMode.PerAxis
			return function()
				attachment:Destroy()
			end
		end, {}, tideAllows(walkSpeed))
	end
	local pusher = findPusher(parts, TIDE_NAME)
	if not pusher then
		return
	end
	local attachment = pusher.Parent :: Attachment
	-- Coils and commands change how fast someone walks.
	if attachment:GetAttribute("WalkSpeed") ~= walkSpeed then
		attachment:SetAttribute("WalkSpeed", walkSpeed)
		Effects.SetAllows(player, TIDE, tideAllows(walkSpeed))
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

--- Lets go of somebody, who falls and is looked after until they stand. Start is where they are put if there is no ground.
local function release(self: Maw, player: Player, person: Person, start: CFrame?)
	local held = person.Held
	if not held then
		return
	end
	person.Held = nil
	person.RestUntil = self.At + REST
	Effects.Stop(player, DEVOUR)
	Landing.Watch(player, held.Parts.Character, start or held.Start, held.Shield)
end

local function grab(self: Maw, player: Player, person: Person, parts: Parts, t: number)
	local root = parts.Root
	person.Times += 1
	person.Held = {
		Parts = parts,
		Since = t,
		Start = Travel.Level(root.CFrame),
		Last = root.Position,
		Closest = math.huge,
		CloserAt = t,
		Shield = Landing.Shield(parts),
		EatenAt = nil,
	}
	Effects.Start(player, DEVOUR, function(body)
		local attachment, pusher = attach(body.Root, DEVOUR_NAME)
		pusher.ForceLimitMode = Enum.ForceLimitMode.Magnitude
		-- Upright, so that the camera stays calm.
		local turner = Instance.new("AngularVelocity")
		turner.RelativeTo = Enum.ActuatorRelativeTo.World
		turner.AngularVelocity = Vector3.new(0, -TURNS, 0)
		turner.MaxTorque = body.Root.AssemblyMass * TORQUE
		turner.Attachment0 = attachment
		turner.Parent = attachment
		return function()
			attachment:Destroy()
		end
	end, false, devourAllows(self.Options.Scale))
	-- After it, so that something is allowed all the time.
	Effects.Stop(player, TIDE)
end

--- A spawn for somebody, as far from the black hole as there is one, or nil without any.
local function findSpawn(self: Maw, player: Player): CFrame?
	local spawns = self.Spawns
	if not spawns then
		local found: { SpawnLocation } = {}
		for _, item in Workspace:GetDescendants() do
			if item:IsA("SpawnLocation") then
				table.insert(found, item)
			end
		end
		self.Spawns, spawns = found, found
	end
	local function away(spawn: SpawnLocation): number
		return ((spawn.Position - self.Middle) * LEVEL).Magnitude
	end
	local isOut: { SpawnLocation } = {}
	local farthest: SpawnLocation? = nil
	for _, spawn in spawns :: { SpawnLocation } do
		if
			spawn:IsDescendantOf(Workspace)
			and spawn.Enabled
			and (spawn.Neutral or (not player.Neutral and spawn.TeamColor == player.TeamColor))
		then
			if away(spawn) > Maw.REACH * self.Options.Scale then
				table.insert(isOut, spawn)
			end
			if not farthest or away(spawn) > away(farthest) then
				farthest = spawn
			end
		end
	end
	local own = player.RespawnLocation
	local spawn = if own
			and own:IsA("SpawnLocation")
			and own:IsDescendantOf(Workspace)
			and own.Enabled
		then own
		elseif #isOut > 0 then isOut[self.Random:NextInteger(1, #isOut)]
		else farthest
	return if spawn then Travel.Level(spawn.CFrame + Vector3.new(0, spawn.Size.Y / 2 + 3, 0)) else nil
end

--- Puts somebody who was in the black to a spawn, next to whoever stands there. Not with Travel.Send, or ;return would take
--- them back into the air where they were.
local function arrive(self: Maw, player: Player, person: Person, spawn: CFrame)
	local place = spawn
	for _, spot in Travel.FindSpots(spawn, Players.MaxPlayers, false) do
		local isFree = true
		for _, other in Players:GetPlayers() do
			local parts = if other ~= player then Characters.Get(other) else nil
			isFree = isFree and (parts == nil or (parts.Root.Position - spot.Position).Magnitude >= CROWDED)
		end
		if isFree then
			place = spot
			break
		end
	end
	Characters.Teleport(player, place)
	release(self, player, person, place)
end

--- Somebody got to the edge: they are held in the black, unseen, and are at a spawn a moment later.
local function eat(self: Maw, player: Player, person: Person, held: Held, t: number)
	held.EatenAt = t
	self.Options.OnEaten(held.Parts.Character, player)
	local spawn = findSpawn(self, player) or held.Start
	local since = os.clock()
	task.spawn(function()
		-- What is around the spawn can load meanwhile.
		Travel.Load({ [player] = spawn.Position })
		task.wait(math.max(Timeline.GONE - (os.clock() - since), 0))
		-- They may have left, died or been taken elsewhere, or it may be over.
		if person.Held ~= held or player.Parent ~= Players then
			return
		end
		arrive(self, player, person, spawn)
	end)
end

--- Carries somebody on who is held.
local function carry(self: Maw, player: Player, person: Person, held: Held, parts: Parts, t: number)
	local root = parts.Root
	local wasTaken = (root.Position - held.Last).Magnitude > TAKEN_AWAY
	held.Last = root.Position
	if
		wasTaken
		or parts.Character ~= held.Parts.Character
		or not Effects.Has(player, DEVOUR)
		or not Lift.IsFree(player)
		or root.Anchored
		or parts.Humanoid.SeatPart
	then
		release(self, player, person)
		return
	end
	local pusher = findPusher(parts, DEVOUR_NAME)
	local toward = self.Middle - root.Position
	if held.EatenAt then
		if t - held.EatenAt > LOST then
			release(self, player, person)
		else
			steer(pusher, root.AssemblyMass, 4 * toward)
		end
		return
	end
	local away = toward.Magnitude
	if away < held.Closest - 1 then
		held.Closest, held.CloserAt = away, t
	end
	local size = Timeline.size(t, self.Options.Seconds)
	if
		t - held.CloserAt > STUCK
		or t - held.Since > LONGEST
		or size < 0.35
		or not mayTouch(self, player, parts, held.Shield)
	then
		release(self, player, person)
	elseif away <= edge(self, t) then
		eat(self, player, person, held, t)
	else
		steer(
			pusher,
			root.AssemblyMass,
			flow(self, root.Position) * math.min((t - held.Since + Maw.TICK) / GRIPS, 1)
		)
	end
end

--- What it does to somebody who isn't held.
local function touch(self: Maw, player: Player, person: Person, parts: Parts, t: number, pull: number)
	local root, scale = parts.Root, self.Options.Scale
	local offset = (root.Position - self.Middle) * LEVEL
	local away = offset.Magnitude
	local above = root.Position.Y - self.Middle.Y
	local reach = Maw.REACH * scale
	if
		pull < 0.05
		or away >= reach
		or above > ABOVE * scale
		or above < -BELOW * scale
		or t < person.RestUntil
		or parts.Humanoid.SeatPart
		or root.Anchored
		or not Lift.IsFree(player)
		or Effects.Has(player, "Noclip")
		or Effects.Has(player, "Blast")
		or Effects.Has(player, "Whirl")
		or Lift.GravityOf(player) < LEAST_GRAVITY
		or not mayTouch(self, player, parts)
		or not Workspace:Raycast(root.Position, Vector3.new(0, -DROP, 0), Readings.SolidParams())
		or isSheltered(self, root.Position)
	then
		Effects.Stop(player, TIDE)
		return
	end
	local takes = TAKES * scale
	if away < takes * pull and person.Times < MOST_TIMES then
		grab(self, player, person, parts, t)
		return
	end
	local near = math.clamp((reach - away) / (reach - takes), 0, 1)
	-- Below the middle there is no way left to pull.
	local speed = (WEAK + (STRONG - WEAK) * near) * pull * math.min(away / 6, 1)
	drag(player, parts, if away > 0.1 then -offset / away * speed else Vector3.zero)
end

------------------------------------------------------------------------------------- clones

local function letGoOf(clone: Clone)
	if clone.IsGone then
		return
	end
	clone.IsGone = true
	local root = clone.Parts.Root
	if Copies.IsThere(clone.Copy) then
		root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		root.CFrame = clone.Start
	end
	(clone.Pusher.Parent :: Instance):Destroy()
	clone.LetGo()
end

--- Takes some of the clones that stand near enough, and carries those on that it has.
local function lookAtClones(self: Maw, t: number, pull: number)
	local scale = self.Options.Scale
	for index = #self.Clones, 1, -1 do
		local clone = self.Clones[index]
		local root = clone.Parts.Root
		if clone.IsGone then
			table.remove(self.Clones, index)
		elseif
			clone.EatenAt and t - clone.EatenAt > Timeline.GONE
			or t - clone.Since > LONGEST
			or pull < 0.05
		then
			table.remove(self.Clones, index)
			letGoOf(clone)
		elseif clone.EatenAt then
			steer(clone.Pusher, root.AssemblyMass, 4 * (self.Middle - root.Position))
		elseif (self.Middle - root.Position).Magnitude <= edge(self, t) then
			clone.EatenAt = t
			self.Options.OnEaten(clone.Parts.Character)
		else
			steer(clone.Pusher, root.AssemblyMass, flow(self, root.Position))
		end
	end
	if self.Looks % CLONE_LOOKS ~= 0 or pull < 0.5 or #self.Clones >= MOST_CLONES then
		return
	end
	local near: { Copies.Copy } = {}
	for _, copy in Copies.GetAll() do
		if self.Taken[copy] then
			continue
		end
		local offset = Copies.PlaceOf(copy) - self.Middle
		if
			(offset * LEVEL).Magnitude < TAKES * scale
			and offset.Y > -BELOW * scale
			and offset.Y < 0
			and self.Lowest >= copy.Level
			and Copies.Stands(copy)
		then
			table.insert(near, copy)
		end
	end
	for _ = 1, math.min(CLONES_TAKEN, MOST_CLONES - #self.Clones) do
		if #near == 0 then
			return
		end
		local copy = table.remove(near, self.Random:NextInteger(1, #near)) :: Copies.Copy
		self.Taken[copy] = true
		if isSheltered(self, (Copies.PlaceOf(copy))) then
			continue
		end
		local clone: Clone
		local letGo = Copies.Hold(copy, true, function()
			-- It fell apart, or its time is over.
			if not clone.IsGone then
				clone.IsGone = true
				(clone.Pusher.Parent :: Instance):Destroy()
			end
		end)
		-- A bot has one only from here on, and none while too many others do.
		local parts = Copies.PartsOf(copy)
		if not letGo or not parts then
			continue
		end
		local root = parts.Root
		local start = root.CFrame
		local _, pusher = attach(root, DEVOUR_NAME)
		pusher.ForceLimitMode = Enum.ForceLimitMode.Magnitude
		local new: Clone = {
			Copy = copy,
			Parts = parts,
			Start = start,
			Since = t,
			EatenAt = nil,
			Pusher = pusher,
			LetGo = letGo,
			IsGone = false,
		}
		clone = new
		table.insert(self.Clones, clone)
		steer(pusher, root.AssemblyMass, flow(self, root.Position))
	end
end

------------------------------------------------------------------------------------- loose things

--- Finds the loose things around it. That takes a moment, so call it before it begins to pull, in a thread that nobody cancels, or
--- some of them would never be let go of.
function Maw.Gather(self: Maw)
	local options = self.Options
	local distances: { number } = {}
	for index, distance in THINGS do
		distances[index] = distance * options.Scale
	end
	local found = Loose.Around(options.Position, distances, {}, MOST_LOOKS)
	table.sort(found, function(a: Loose.Thing, b: Loose.Thing)
		return (a.Home.Position - self.Middle).Magnitude < (b.Home.Position - self.Middle).Magnitude
	end)
	-- What lies in a pile shelters nothing below it, since it flies off first.
	local passed: { Instance } = {}
	for _, character in Readings.SolidParams().FilterDescendantsInstances do
		table.insert(passed, character)
	end
	local sizes: { [Loose.Thing]: number } = {}
	for _, thing in found do
		local root = thing.Root
		local size = root.Size.Magnitude / 2
		local pieces = root:GetConnectedParts(true) :: { BasePart }
		for _, piece in pieces do
			size = math.max(size, (piece.Position - root.Position).Magnitude + piece.Size.Magnitude / 2)
		end
		if size <= FITS * Timeline.RADIUS * options.Scale then
			sizes[thing] = size
			table.insert(passed, root)
			for _, piece in pieces do
				table.insert(passed, piece)
			end
		end
	end
	local solid = RaycastParams.new()
	solid.RespectCanCollide = true
	solid.FilterDescendantsInstances = passed
	for _, thing in found do
		local size = sizes[thing]
		if
			self.IsOver
			or #self.Things >= MOST_THINGS
			or not size
			or isSheltered(self, thing.Root.Position + Vector3.new(0, size, 0), solid)
		then
			Loose.LetGo(thing.Root)
			continue
		end
		-- The nearest ones first.
		local share = #self.Things / MOST_THINGS
		table.insert(self.Things, {
			Thing = thing,
			At = Timeline.PULLS + LIFTS + (LIFTS_LAST - LIFTS) * share + self.Random:NextNumber(0, 0.8),
			Parts = nil,
			IsInside = false,
			IsHome = false,
		})
	end
end

--- Lets it fly through everything, and touch nothing on the way.
local function lift(flying: Flying)
	local root = flying.Thing.Root
	local changed: { [BasePart]: { Collides: boolean, Touches: boolean } } = {}
	local pieces = root:GetConnectedParts(true) :: { BasePart }
	table.insert(pieces, root)
	for _, piece in pieces do
		-- The root can be in there twice.
		if not changed[piece] then
			changed[piece] = { Collides = piece.CanCollide, Touches = piece.CanTouch }
			piece.CanCollide, piece.CanTouch = false, false
		end
	end
	flying.Parts = changed
end

--- Its parts are as they were, apart from what a script has changed since.
local function settle(flying: Flying)
	for piece, was in flying.Parts or {} do
		if not piece.CanCollide then
			piece.CanCollide = was.Collides
		end
		if not piece.CanTouch then
			piece.CanTouch = was.Touches
		end
	end
	flying.Parts = nil
end

--- Puts something to where it stood, and holds it there without colliding. Returns false when it isn't ours any more.
local function bringHome(flying: Flying): boolean
	local thing = flying.Thing
	if flying.IsHome then
		return true
	elseif not flying.Parts or not Loose.IsOurs(thing) then
		settle(flying)
		Loose.LetGo(thing.Root)
		return false
	end
	Loose.PutHome(thing)
	thing.Root.Anchored = true
	flying.IsHome = true
	return true
end

--- Lets go of what is at its place, from below and all at once if it can be. Whatever somebody stands in or next to waits
--- until they are gone, and so does everything on top of it, or it would fall through it.
local function free(things: { Flying })
	table.sort(things, function(a: Flying, b: Flying)
		return a.Thing.Home.Position.Y < b.Thing.Home.Position.Y
	end)
	local since = os.clock()
	while true do
		local isLast = os.clock() - since >= WAITS
		local waiting: { Flying } = {}
		for _, flying in things do
			local thing = flying.Thing
			local root = thing.Root
			-- A script may have taken or destroyed it meanwhile.
			if root.Anchored and root:IsDescendantOf(Workspace) then
				local hasToWait = not isLast and not Loose.IsFree(root, thing.Home.Position)
				for _, other in waiting do
					hasToWait = hasToWait or Loose.StoodOn(thing, other.Thing)
				end
				if hasToWait then
					table.insert(waiting, flying)
					continue
				end
			end
			root.Anchored = false
			settle(flying)
			Loose.LetGo(root)
		end
		if #waiting == 0 then
			return
		end
		things = waiting
		task.wait(AGAIN)
	end
end

--- Lets things lift off that are due, and gives up those that somebody has taken over.
local function lookAtThings(self: Maw, t: number, seconds: number)
	local falls = Timeline.times(self.Options.Seconds)
	-- What is in the black would stick out of it while it falls in.
	local isEnding = t > falls + 0.5 * Timeline.COLLAPSE
	for index = #self.Things, 1, -1 do
		local flying = self.Things[index]
		local thing = flying.Thing
		if flying.IsHome then
			continue
		elseif not Loose.Follow(thing, seconds) or (flying.Parts and not Loose.IsOurs(thing)) then
			table.remove(self.Things, index)
			settle(flying)
			Loose.LetGo(thing.Root)
		elseif flying.IsInside and isEnding then
			if not bringHome(flying) then
				table.remove(self.Things, index)
			end
		elseif not flying.Parts and t >= flying.At and t < falls - 1 and Loose.IsOurs(thing) then
			-- What lies on it goes first, and if that stays so does this.
			if Loose.Carries(thing.Root) then
				flying.At = t + LATER
			else
				lift(flying)
			end
		end
	end
end

--- Moves those that fly, in every step, since gravity pulls at them as well.
local function moveThings(self: Maw)
	local near = edge(self, self.At + os.clock() - self.Clock)
	for _, flying in self.Things do
		if not flying.Parts or flying.IsHome then
			continue
		end
		local root = flying.Thing.Root
		local toward = self.Middle - root.Position
		if flying.IsInside or toward.Magnitude < 0.8 * near then
			flying.IsInside = true
			root.AssemblyLinearVelocity = 6 * toward
		else
			root.AssemblyLinearVelocity = flow(self, root.Position)
			root.AssemblyAngularVelocity += Vector3.new(0.02, 0.05, 0.03)
		end
	end
end

------------------------------------------------------------------------------------- all of it

--- The flash throws whoever is near away from it.
local function push(self: Maw)
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if parts and mayTouch(self, player, parts) and not isSheltered(self, parts.Root.Position) then
			local offset = parts.Root.Position - self.Middle
			local share = 1 - (offset * LEVEL).Magnitude / (PUSHES_REACH * self.Options.Scale)
			local out, up = Blast.At(offset, PUSHES * math.clamp(share, 0, 1))
			if out then
				Blast.Push(player, parts, out, up)
			end
		end
	end
end

--- Looks at everything. Call it every Maw.TICK seconds, with the seconds since it appeared.
function Maw.Look(self: Maw, t: number)
	local options = self.Options
	local owner = options.Owner
	self.Lowest = if owner.Parent == Players
		then math.min(self.Lowest, Permissions.GetRole(owner).Level)
		else -math.huge
	local seconds = math.max(t - self.At, 0)
	self.At, self.Clock = t, os.clock()
	self.Looks += 1
	local pull = Timeline.pull(t, options.Seconds)
	for _, player in Players:GetPlayers() do
		local person: Person = self.People[player] or { Times = 0, RestUntil = 0 }
		self.People[player] = person
		local parts, held = Characters.Get(player), person.Held
		if held and parts then
			carry(self, player, person, held, parts, t)
		elseif held then
			release(self, player, person)
		elseif parts then
			touch(self, player, person, parts, t, pull)
		end
	end
	lookAtClones(self, t, pull)
	lookAtThings(self, t, seconds)
	if not self.Moving and #self.Things > 0 then
		self.Moving = RunService.Heartbeat:Connect(function()
			moveThings(self)
		end)
	end
	local _, flash = Timeline.times(options.Seconds)
	if t >= flash and not self.HasFlashed then
		self.HasFlashed = true
		self:Return()
		push(self)
	end
end

--- Everything loose is where it was again.
function Maw.Return(self: Maw)
	if self.Moving then
		self.Moving:Disconnect()
		self.Moving = nil
	end
	local home: { Flying } = {}
	for _, flying in self.Things do
		if bringHome(flying) then
			table.insert(home, flying)
		end
	end
	self.Things = {}
	task.spawn(free, home)
end

--- Ends it: lets go of everyone, and puts everything back.
function Maw.Finish(self: Maw)
	if self.IsOver then
		return
	end
	self.IsOver = true
	for player, person in self.People do
		if player.Parent ~= Players then
			if person.Held then
				person.Held.Shield:Destroy()
			end
			continue
		end
		Effects.Stop(player, TIDE)
		local held = person.Held
		if held and held.EatenAt then
			-- Nobody stays in the air where it was.
			arrive(self, player, person, findSpawn(self, player) or held.Start)
		elseif held then
			release(self, player, person)
		end
	end
	table.clear(self.People)
	for _, clone in self.Clones do
		letGoOf(clone)
	end
	table.clear(self.Clones)
	self:Return()
end

return Maw
