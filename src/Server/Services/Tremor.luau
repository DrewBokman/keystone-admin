--!strict
--[[
	What an earthquake does to people, clones and loose things. Devices only draw it.

	It goes by the same plan as they do, see Shared/QuakeTimeline: each jolt runs over the map from the middle, and does
	something to somebody when it gets to them.

	  People    From strength 6 on whoever stands on the ground staggers with each strong jolt, and may fall over, the more
	            likely the stronger it is. They get a pause after that, and nobody falls more than MOST_FALLS times. Whoever
	            sits, flies, is held by something of Keystone's, or is protected by god mode or a force field stands firm.
	            Nobody is pushed towards an edge: they go another way then, or not at all.
	  Clones    They fall over as well, never more than some of them at once.
	  Things    What is loose hops up and mostly comes down where it was. Nothing anchored is ever moved. What belongs to a
	            character, hangs on something by a constraint, is a vehicle, is carried or moves already is left alone. When
	            it is over, what ended up elsewhere is put back to where it stood, so that the map is the way it was. That
	            goes for more things than hop, since those that hop can knock over others. What somebody picks up or a script
	            puts elsewhere meanwhile is theirs from then on.

	Nobody gets hurt by any of it.

	The server simulates those things meanwhile, or each would only hop when the device of whoever is next to it did that.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Aim = require(script.Parent.Aim)
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Effects = require(Server.Effects)
local GravityGun = require(script.Parent.GravityGun)
local Ground = require(script.Parent.Ground)
local Guard = require(Server.Dex.Guard)
local Harm = require(script.Parent.Harm)
local Lift = require(script.Parent.Lift)
local Readings = require(script.Parent.Readings)
local Stumble = require(script.Parent.Stumble)
local Timeline = require(Server.Parent.Shared.QuakeTimeline)

export type Options = { Position: Vector3, Strength: number, Seed: number }

type Thing = {
	Root: BasePart,
	--- Where it stood before anything shook.
	Home: CFrame,
	Mass: number,
	--- How many parts hang together with it. More of them mean that somebody carries it, or that it was fixed to something.
	Pieces: number,
	--- Whether jolts let it hop. The others are only put back when something knocked them over.
	Hops: boolean,
	--- Where it was when somebody last looked, and how fast.
	Last: Vector3,
	Speed: number,
}
type Person = { Falls: number, RestUntil: number }
type Due = { At: number, Run: () -> () }

local Tremor = {
	--- Seconds between steps.
	TICK = 0.1,
}
Tremor.__index = Tremor

--- The weakest that makes people stumble, and the weakest jolt that does, once it is there.
local STUMBLES, LEAST = 6, 0.38
--- Studs per second to the side of a stagger and of a fall, for a full jolt.
local STAGGER, FALL = 13, 17
--- Seconds for which somebody slides after each, the studs that a body needs besides that, and how far below them there has
--- to be ground on that way.
local STAGGERS, SLIDES, ROOMY, DROP = 0.25, 0.45, 1.5, 9
--- Degrees by which somebody is pushed another way when there is an edge.
local WAYS = { 0, 180, 90, -90 }
--- How often somebody falls at most, and seconds after a fall in which nothing happens to them.
local MOST_FALLS, REST = 3, 6
--- Effects with which somebody isn't on their feet, next to those that Lift knows.
local CARRIES = { "Whirl", "Blast", "Noclip", "Float" }
--- Studs over the ground from which on somebody doesn't stand on it.
local STANDS = 1.2
--- Clones that fall over with one jolt at most, and how fast they are pushed to the side and up.
local MOST_CLONES, CLONE_OUT, CLONE_UP = 40, 14, 14

--- The weakest that lets things hop. Players around whom they are looked for, parts that are looked at for each, and
--- things that hop at most.
local HOPS, MOST_PLACES, MOST_PARTS, MOST_THINGS = 3, 10, 1500, 90
--- Studs around each in which that is done, less where there are too many parts. Things hop in this part of it, so that what
--- they could knock over is known as well.
local AROUND, INNER = { 70, 35, 18 }, 0.8
--- Loose things that are looked at closely at most, on a map where nearly nothing is anchored, and after how many there is a
--- pause for everything else.
local MOST_LOOKS, PAUSES = 500, 100
--- Studs that something can be further than its speed takes it between two looks. Beyond that a script has moved it.
local JUMPS = 4
--- Players closer together than this share one place.
local SHARED = 40
--- Studs per second that a thing hops up at a full jolt, how much of that it goes to the side, and how it turns.
local HOP, DRIFT, TURN = 21, 0.2, 2.2
--- Mass from which on things hop less, and the least that is left of it.
local LIGHT, LEAST_HOP = 60, 0.3
--- Studs per second at which something moves by itself.
local MOVES = 1
--- Studs below its place at which something is lost that has no ground below it.
local LOST = 15
--- Studs and degrees that something may have moved without being put back, and studs around its place that have to be free of
--- people.
local MOVED, TURNED, ROOM = 0.3, 6, 6
--- Seconds between tries to put something back that somebody is in the way of, and how many there are.
local AGAIN, TRIES = 3, 20

export type Tremor = typeof(setmetatable(
	{} :: {
		Origin: Vector3,
		Kind: Timeline.Kind,
		Strength: number,
		Jolts: { Timeline.Jolt },
		Next: number,
		Random: Random,
		Things: { Thing },
		Known: { [BasePart]: true },
		--- When Step was called last.
		At: number,
		People: { [Player]: Person },
		Queue: { Due },
		IsOver: boolean,
	},
	Tremor
))

--- How many parts something consists of if it can be shaken: it lies there on its own and is part of nothing that works. Nil
--- otherwise.
local function countLoose(root: BasePart): number?
	if
		root:IsGrounded()
		or not root:CanSetNetworkOwnership()
		or not root:GetNetworkOwnershipAuto()
		or root.AssemblyLinearVelocity.Magnitude > MOVES
		or GravityGun.HasTaken(root)
	then
		return nil
	end
	local pieces = root:GetConnectedParts(true) :: { BasePart }
	local count = #pieces
	table.insert(pieces, root)
	for _, piece in pieces do
		if Aim.IsBody(piece) or Guard.IsOwn(piece) or piece:IsA("Seat") or piece:IsA("VehicleSeat") then
			return nil
		end
		for _, child in piece:GetChildren() do
			if child:IsA("Attachment") and #child:GetConstraints() > 0 then
				return nil
			end
		end
	end
	return count
end

--- Whether something is still there, and nobody has taken it over.
local function isOurs(thing: Thing): boolean
	local root = thing.Root
	return root:IsDescendantOf(Workspace)
		and not root:IsGrounded()
		and not GravityGun.HasTaken(root)
		and root:CanSetNetworkOwnership()
		and root:GetNetworkOwner() == nil
		and #root:GetConnectedParts(true) <= thing.Pieces
end

--- Leaves something alone from now on. Whoever is next to it simulates it again, unless a script has decided about that.
local function letGo(root: BasePart)
	if
		root:IsDescendantOf(Workspace)
		and root:CanSetNetworkOwnership()
		and not root:GetNetworkOwnershipAuto()
		and root:GetNetworkOwner() == nil
	then
		root:SetNetworkOwnershipAuto()
	end
end

function Tremor.new(options: Options): Tremor
	return setmetatable({
		Origin = options.Position,
		Kind = Timeline.KINDS[options.Strength],
		Strength = options.Strength,
		Jolts = Timeline.jolts(Timeline.shocks(options.Strength, options.Seed)),
		Next = 1,
		Random = Random.new(options.Seed + 7),
		Things = {},
		Known = {},
		At = 0,
		People = {},
		Queue = {},
		IsOver = false,
	}, Tremor)
end

--- Finds what lies around people and could hop. That takes a moment, so call it before it begins.
function Tremor.Gather(self: Tremor)
	if self.Strength < HOPS then
		return
	end
	local places: { Vector3 } = {}
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if not parts or #places >= MOST_PLACES then
			continue
		end
		local place, isNew = parts.Root.Position, true
		for _, other in places do
			isNew = isNew and (other - place).Magnitude > SHARED
		end
		if isNew then
			table.insert(places, place)
		end
	end
	local params = OverlapParams.new()
	params.MaxParts = MOST_PARTS
	params.RespectCanCollide = true
	-- Nobody gets all of them.
	local most, mostLooks = math.ceil(MOST_THINGS / #places), math.ceil(MOST_LOOKS / #places)
	local all = 0
	for _, place in places do
		local parts: { BasePart }, reach = {}, 0
		for _, radius in AROUND do
			parts, reach = Workspace:GetPartBoundsInRadius(place, radius, params), radius
			if #parts < MOST_PARTS then
				break
			end
		end
		local found: { Thing } = {}
		local looks = 0
		for _, part in parts do
			-- Some of them may be gone after a pause.
			if part.Anchored or not part:IsDescendantOf(Workspace) then
				continue
			end
			local root = part.AssemblyRootPart or part
			if self.Known[root] then
				continue
			elseif looks >= mostLooks then
				looks = math.huge
				break
			end
			self.Known[root] = true
			looks += 1
			all += 1
			if all % PAUSES == 0 then
				task.wait()
				if not root:IsDescendantOf(Workspace) then
					continue
				end
			end
			local pieces = countLoose(root)
			if pieces then
				local thing: Thing = {
					Root = root,
					Home = root.CFrame,
					Mass = root.AssemblyMass,
					Pieces = pieces,
					Hops = false,
					Last = root.Position,
					Speed = 0,
				}
				table.insert(self.Things, thing)
				table.insert(found, thing)
				root:SetNetworkOwner(nil)
			end
		end
		-- With more of them than can be put back, or still too many parts to know all, none hops.
		if looks < math.huge and #parts < MOST_PARTS then
			local count = 0
			for _, thing in found do
				if count < most and (thing.Home.Position - place).Magnitude <= INNER * reach then
					thing.Hops = true
					count += 1
				end
			end
		end
	end
end

--- Does something later, when a jolt has got to a place.
local function wait(self: Tremor, jolt: Timeline.Jolt, place: Vector3, run: (power: number, t: number) -> ())
	local away = ((place - self.Origin) * Vector3.new(1, 0, 1)).Magnitude
	local power = jolt.Power * Timeline.felt(self.Kind, away)
	local at = jolt.At + Timeline.delay(away)
	table.insert(self.Queue, {
		At = at,
		Run = function()
			run(power, at)
		end,
	})
end

local function isCarried(player: Player): boolean
	for _, effect in CARRIES do
		if Effects.Has(player, effect) then
			return true
		end
	end
	return false
end

--- Whether nothing keeps somebody from losing their balance.
local function isStanding(player: Player, parts: Characters.Parts): boolean
	if
		parts.Humanoid.SeatPart
		or parts.Root.Anchored
		or not Lift.IsFree(player)
		or isCarried(player)
		or Harm.IsProtected(player, parts)
	then
		return false
	end
	local height = Readings.HeightOverGround(parts, Readings.SolidParams())
	return height ~= nil and height <= STANDS
end

--- Which way somebody can be pushed without going over an edge, starting with the way they are asked to. Nil when there is
--- none. Seconds are how long they slide.
local function findWay(parts: Characters.Parts, push: Vector3, seconds: number): Vector3?
	local moving = parts.Root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
	for _, degrees in WAYS do
		local way = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(push)
		-- They go on running as well.
		local slide = (way + moving) * seconds + way.Unit * ROOMY
		if Ground.IsSafe(parts.Root.Position, slide, DROP) then
			return way
		end
	end
	return nil
end

local function shakePerson(self: Tremor, player: Player, jolt: Timeline.Jolt, power: number, t: number)
	local parts = if player.Parent == Players then Characters.Get(player) else nil
	if not parts or power < LEAST or not isStanding(player, parts) then
		return
	end
	local person = self.People[player] or { Falls = 0, RestUntil = 0 }
	self.People[player] = person
	if t < person.RestUntil then
		return
	end
	local push = jolt.Way * power
	if person.Falls < MOST_FALLS and self.Random:NextNumber() < self.Kind.Falls * power / self.Kind.Power then
		local way = findWay(parts, push * FALL, SLIDES)
		if way then
			person.Falls += 1
			person.RestUntil = t + REST
			Stumble.Fall(player, way, parts.Humanoid.WalkSpeed)
			return
		end
	end
	local way = findWay(parts, push * STAGGER, STAGGERS)
	if way then
		Stumble.Stagger(player, way, parts.Humanoid.WalkSpeed)
	end
end

local function shakeThing(self: Tremor, thing: Thing, jolt: Timeline.Jolt, power: number)
	local root = thing.Root
	-- It may be destroyed, fixed to something, carried or on its way by now.
	if not isOurs(thing) or math.abs(root.AssemblyLinearVelocity.Y) > MOVES + 2 then
		return
	end
	local random = self.Random
	local up = HOP
		* power
		* random:NextNumber(0.45, 1)
		* math.clamp((LIGHT / math.max(thing.Mass, 0.01)) ^ 0.22, LEAST_HOP, 1)
	root.AssemblyLinearVelocity += Vector3.new(0, up, 0) + jolt.Way * DRIFT * up
	root.AssemblyAngularVelocity += random:NextUnitVector() * TURN * power
end

--- One jolt leaves the middle.
local function send(self: Tremor, jolt: Timeline.Jolt)
	if self.Strength >= STUMBLES then
		for _, player in Players:GetPlayers() do
			local parts = Characters.Get(player)
			if parts then
				wait(self, jolt, parts.Root.Position, function(power, t)
					shakePerson(self, player, jolt, power, t)
				end)
			end
		end
		-- Some of them, wherever they are in the list. Only looked at once for each jolt.
		local copies = Copies.GetAll()
		local chance = math.min(self.Kind.Falls * jolt.Power, MOST_CLONES / math.max(#copies, 1))
		if jolt.Power >= LEAST then
			for _, copy in copies do
				if self.Random:NextNumber() < chance and Copies.Stands(copy) then
					wait(self, jolt, copy.Parts.Root.Position, function(power)
						if Copies.IsThere(copy) and Copies.Stands(copy) then
							Copies.Push(
								copy,
								jolt.Way * CLONE_OUT * (0.6 + power) + Vector3.new(0, CLONE_UP, 0)
							)
						end
					end)
				end
			end
		end
	end
	for _, thing in self.Things do
		if thing.Hops then
			wait(self, jolt, thing.Home.Position, function(power)
				shakeThing(self, thing, jolt, power)
			end)
		end
	end
end

--- Looks after things on their way: gives up what a script has put elsewhere, and brings back what fell off the map before
--- Roblox destroys it.
local function follow(self: Tremor, seconds: number)
	local things = self.Things
	for index = #things, 1, -1 do
		local thing = things[index]
		local root = thing.Root
		local place, speed = root.Position, root.AssemblyLinearVelocity.Magnitude
		local went = (place - thing.Last).Magnitude
		if went > JUMPS + 1.5 * math.max(speed, thing.Speed) * seconds or not root.Parent then
			table.remove(things, index)
			letGo(root)
			continue
		end
		thing.Last, thing.Speed = place, speed
		if
			place.Y < thing.Home.Position.Y - LOST
			and root.AssemblyLinearVelocity.Y < -MOVES
			and isOurs(thing)
			and not Workspace:Raycast(place, Vector3.new(0, -400, 0), Readings.SolidParams())
		then
			root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
			root.CFrame = thing.Home
			thing.Last, thing.Speed = thing.Home.Position, 0
		end
	end
end

--- Does what is due. Call it every Tremor.TICK seconds, with the seconds since it began.
function Tremor.Step(self: Tremor, t: number)
	-- Before anything hops, so that a script that puts something elsewhere is noticed first.
	follow(self, math.max(t - self.At, 0))
	self.At = t
	while self.Jolts[self.Next] and t >= self.Jolts[self.Next].At do
		send(self, self.Jolts[self.Next])
		self.Next += 1
	end
	local queue = self.Queue
	for index = #queue, 1, -1 do
		local due = queue[index]
		if t >= due.At then
			queue[index] = queue[#queue]
			queue[#queue] = nil
			due.Run()
		end
	end
end

--- Whether nobody is so close to something that they would feel it.
local function isFree(root: BasePart, place: Vector3): boolean
	local room = ROOM + root.Size.Magnitude / 2
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if parts and (parts.Root.Position - place).Magnitude < room then
			return false
		end
	end
	return true
end

--- Puts something back to where it stood, if it isn't there. Returns false when somebody is in the way.
local function putBack(thing: Thing): boolean
	local root = thing.Root
	local change = thing.Home:ToObjectSpace(root.CFrame)
	local _, angle = change:ToAxisAngle()
	if change.Position.Magnitude > MOVED or math.abs(math.deg(angle)) > TURNED then
		if not isFree(root, thing.Home.Position) or not isFree(root, root.Position) then
			return false
		end
		root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		root.CFrame = thing.Home
	end
	return true
end

--- Whether something stood on or above another.
local function stoodOn(thing: Thing, other: Thing): boolean
	local offset = thing.Home.Position - other.Home.Position
	local reach = (thing.Root.Size.Magnitude + other.Root.Size.Magnitude) / 2
	return offset.Y > 0 and (offset * Vector3.new(1, 0, 1)).Magnitude < reach and offset.Y < reach
end

--- Puts everything back, and later on what somebody was in the way of, with what stood on that. Returns when nothing is left
--- to do.
local function tidy(things: { Thing })
	-- From below, or there would be nothing yet for the upper ones to stand on.
	table.sort(things, function(a: Thing, b: Thing)
		return a.Home.Position.Y < b.Home.Position.Y
	end)
	for try = 1, TRIES do
		local waiting: { Thing } = {}
		for _, thing in things do
			if isOurs(thing) then
				local hasToWait = false
				for _, other in waiting do
					hasToWait = hasToWait or stoodOn(thing, other)
				end
				if try < TRIES and (hasToWait or not putBack(thing)) then
					table.insert(waiting, thing)
					continue
				end
			end
			letGo(thing.Root)
		end
		if #waiting == 0 then
			return
		end
		things = waiting
		task.wait(AGAIN)
	end
end

--- Ends it: nobody stumbles any more, and things go back to where they stood, unless somebody has taken
--- them.
function Tremor.Finish(self: Tremor)
	if self.IsOver then
		return
	end
	self.IsOver = true
	table.clear(self.Queue)
	for player in self.People do
		if player.Parent == Players then
			Stumble.Stop(player)
		end
	end
	local things = self.Things
	self.Things = {}
	task.spawn(tidy, things)
end

return Tremor
