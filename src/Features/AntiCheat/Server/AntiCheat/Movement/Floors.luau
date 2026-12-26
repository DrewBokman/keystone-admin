--!strict
--[[
	What holds a character up, found by the server itself. What the humanoid says about it is its player's word.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

--- Studs below the feet that are looked at.
local DEPTH = 10
--- Studs over the floor that still are on it, as in Model.
local GROUND = 1.5
--- Seconds that a moving floor is remembered where it was. A device sees it there, and is seen later still.
local TRAIL = 0.8
--- Studs that someone can stand over the edge.
local EDGE = 1.5
--- Studs per second that a floor can move, and studs between two samples that it always can. More is one that was
--- put elsewhere.
local MAX_SPEED = 300
local MAX_STEP = 30
--- Studs around a character in which something can be climbed.
local REACH = 3
--- Rungs, and the thin parts that ladders are made of.
local RUNG = 1.6
local LADDER_WIDTH = 10
local LADDER_DEPTH = 3
--- Loose parts that are looked through, one below the other, and the gap between them.
local MAX_LOOSE = 4
local LOOSE_GAP = 4
--- Seconds after which somebody who hasn't moved gets a new ray to the floor, and somebody who walks on over the same
--- one. How many studs are no movement, and how far their soles can get up or down on what is still that floor.
local STILL_SECONDS = 1
local SAME_SECONDS = 0.5
local STILL_STUDS = 0.05
local SAME_HEIGHT = 0.05
--- How much faster than they walk somebody may seem to, because of how unevenly their position arrives.
local WALK_MARGIN = 1.3
--- Seconds between two rays for somebody who may stay in the air.
local AIR_SECONDS = 0.5
--- Seconds for which it is remembered that something holds somebody up who doesn't move, or that there is water.
local HOLD_SECONDS = 0.5
--- Seconds for which it is remembered whether something loose can carry somebody, and parts of it that are looked at.
local SOLID_SECONDS = 0.5
local MAX_CONNECTED = 100
--- Directions and distances around the soles in which the edge of a floor is looked for.
local DIRECTIONS = 8
local RINGS = { 0.5, 1 }
--- Studs of the cells that terrain is made of, and how far over the water somebody floats.
local VOXEL = 4
local FLOATING = 1

--- What is known about the feet of one character.
export type Feet = {
	Player: Player,
	Character: Model,
	Rays: RaycastParams,
	Boxes: OverlapParams,
	--- What they stood on at the last sample, and where that was.
	Part: BasePart?,
	Place: CFrame,
	--- Where it was before, when it moves.
	Trail: { { At: number, Place: CFrame } },
	Root: Vector3,
	At: number,
	--- Whether something loose of their own could carry them when that was looked at last.
	Solid: Solid?,
	--- The last ray that found them standing on Part.
	Seen: Seen?,
	--- When a ray last found nothing that they stand on. Nil once they do.
	AirborneAt: number?,
	--- What held them up when that was looked at last.
	Grip: Grip?,
}

type Solid = { Part: BasePart, At: number, Kind: Support?, Witness: Witness? }

--- What was found to hold something loose, a seat, constraint or force, and the part that it is on.
type Witness = { Holder: Instance, On: BasePart }

--- What a ray found below somebody who stands: how high the top is, how far over it their soles were, and half of the
--- size when it is a box that lies flat, so that its top is as high everywhere.
type Seen = { At: number, From: Vector3, Place: CFrame, Top: number, Over: number, Half: Vector3? }

--- What held somebody up when that was looked at last. Part is something anchored to climb, and Water the lowest cell
--- of terrain that was looked at.
type Grip = { At: number, From: Vector3, Part: BasePart?, Place: CFrame, Water: Vector3? }

--- What keeps something loose where it is: "held" by something that scripts on the server made for that, or "lying" on
--- something else. The second still leaves it to its owner's device to move it.
type Support = "held" | "lying"

local Floors = {}

--- What only keeps parts together, and doesn't hold any of them up.
local RIGID: { [string]: boolean } = {
	Weld = true,
	WeldConstraint = true,
	ManualWeld = true,
	Motor6D = true,
	Motor = true,
	Snap = true,
	Glue = true,
	RigidConstraint = true,
	NoCollisionConstraint = true,
}

--- What also only keeps a body together when it is between two parts of the same one: the joints of avatars in new
--- experiences, and what limits how far they bend.
local BODILY: { [string]: boolean } = {
	AnimationConstraint = true,
	BallSocketConstraint = true,
}

--- Studs from the root to the soles of someone who stands.
function Floors.GetStanding(character: Model, humanoid: Humanoid, root: BasePart): number
	local standing = root.Size.Y / 2 + humanoid.HipHeight
	-- R6 characters stand on their legs, on top of the hip height.
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		local leg = character:FindFirstChild("Left Leg")
		standing += if leg and leg:IsA("BasePart") then leg.Size.Y else 2
	end
	return standing
end

function Floors.new(player: Player, character: Model, root: BasePart, at: number): Feet
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = { character }
	rays.RespectCanCollide = true
	rays.IgnoreWater = true
	rays.CollisionGroup = root.CollisionGroup
	local boxes = OverlapParams.new()
	boxes.FilterType = Enum.RaycastFilterType.Exclude
	boxes.FilterDescendantsInstances = { character }
	boxes.RespectCanCollide = true
	boxes.CollisionGroup = root.CollisionGroup
	return {
		Player = player,
		Character = character,
		Rays = rays,
		Boxes = boxes,
		Place = CFrame.identity,
		Trail = {},
		Root = root.Position,
		At = at,
	}
end

--- Takes note of the collision group that a character is in now, since other floors can hold it then. Scripts for teams
--- and passes change it while somebody lives.
function Floors.SetGroup(feet: Feet, group: string)
	if feet.Rays.CollisionGroup == group then
		return
	end
	feet.Rays.CollisionGroup, feet.Boxes.CollisionGroup = group, group
	-- What was found before says nothing any more.
	feet.Seen, feet.AirborneAt, feet.Grip, feet.Solid = nil, nil, nil, nil
end

--- Who simulates a part: "server", also for what is anchored, "own" for the player and "other" for someone else.
local function whoseIs(part: BasePart, player: Player): string
	if part.Anchored then
		return "server"
	end
	-- Raises for what is welded to something anchored.
	local ok, owner = pcall(part.GetNetworkOwner, part)
	if not ok or not owner then
		return "server"
	end
	return if owner == player then "own" else "other"
end

--- Whether a constraint is a joint inside a body, which can fly as a whole like any other loose thing.
local function isInBody(joint: Constraint): boolean
	local first, second = joint.Attachment0, joint.Attachment1
	if not BODILY[joint.ClassName] or not first or not second then
		return false
	end
	local model = first:FindFirstAncestorWhichIsA("Model")
	return model ~= nil and model:FindFirstChildWhichIsA("Humanoid") ~= nil and second:IsDescendantOf(model)
end

--- What among these parts holds them all up or moves them: a seat, since that is what vehicles have, or a constraint or
--- force, which only scripts on the server can make. Nil when nothing does.
local function findHolder(parts: { BasePart }): Witness?
	for index, part in parts do
		if index > MAX_CONNECTED then
			break
		elseif part:IsA("Seat") or part:IsA("VehicleSeat") then
			return { Holder = part, On = part }
		end
		for _, joint in part:GetJoints() do
			if
				not RIGID[joint.ClassName]
				and joint:IsA("Constraint")
				and joint.Enabled
				and not isInBody(joint)
			then
				return { Holder = joint, On = part }
			end
		end
		local mover = part:FindFirstChildWhichIsA("BodyMover")
		if mover then
			return { Holder = mover, On = part }
		end
	end
	return nil
end

--- Whether anything but joints that keep it together is on a part or on what it is connected to, such as the wheels and
--- motors of a vehicle. Those of somebody who sits on it don't count.
function Floors.HasMovers(part: BasePart): boolean
	for index, connected in part:GetConnectedParts(true) :: { any } do
		if index > MAX_CONNECTED then
			-- Nobody builds a chair out of so many.
			return true
		elseif connected:FindFirstChildWhichIsA("BodyMover") then
			return true
		end
		for _, joint in connected:GetJoints() do
			if not RIGID[joint.ClassName] and not (joint:IsA("Constraint") and isInBody(joint)) then
				return true
			end
		end
	end
	return false
end

--- Whether what held a part before still does. Looking for it again goes through everything that is connected, which are
--- hundreds of joints for a car.
local function isStillHeld(part: BasePart, witness: Witness): boolean
	local holder, on = witness.Holder, witness.On
	if not on:IsDescendantOf(Workspace) or on.AssemblyRootPart ~= part.AssemblyRootPart then
		return false
	elseif holder:IsA("Constraint") then
		local first, second = holder.Attachment0, holder.Attachment1
		return holder.Enabled
			and holder:IsDescendantOf(Workspace)
			and ((first ~= nil and first.Parent == on) or (second ~= nil and second.Parent == on))
	end
	return holder == on or holder.Parent == on
end

--- What keeps a loose part that the player simulates where it is, or nil. Without anything it would be a way to fly. And
--- what holds it, when that is on the part itself or what it is joined to.
local function findSupport(feet: Feet, part: BasePart, from: Vector3): (Support?, Witness?)
	local ignored: { Instance } = { feet.Character }
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.RespectCanCollide = true
	rays.CollisionGroup = feet.Rays.CollisionGroup
	local current = part
	for _ = 1, MAX_LOOSE do
		local connected = current:GetConnectedParts(true) :: { any }
		local holder = findHolder(connected)
		if holder then
			return "held", if current == part then holder else nil
		end
		table.insert(ignored, current)
		table.move(connected, 1, #connected, #ignored + 1, ignored)
		rays.FilterDescendantsInstances = ignored
		local bottom = current.Position.Y - current.Size.Magnitude / 2
		local depth = from.Y - bottom + LOOSE_GAP
		local hit = Workspace:Raycast(from, Vector3.new(0, -depth, 0), rays)
		if not hit then
			return nil, nil
		end
		local below = hit.Instance :: BasePart
		if whoseIs(below, feet.Player) ~= "own" then
			return "lying", nil
		end
		current = below
	end
	return "lying", nil
end

--- The same for what they stand on, which is asked for with every sample.
local function getSupport(feet: Feet, part: BasePart, from: Vector3, now: number): Support?
	local solid = feet.Solid
	if not solid or solid.Part ~= part or now - solid.At > SOLID_SECONDS then
		local witness = if solid and solid.Part == part then solid.Witness else nil
		if solid and witness and isStillHeld(part, witness) then
			solid.At = now
			return solid.Kind
		end
		local kind, holder = findSupport(feet, part, from)
		feet.Solid = { Part = part, At = now, Kind = kind, Witness = holder }
		return kind
	end
	return solid.Kind
end

--- Whether somebody else's body can be stood on or held on to: when they aren't in the air themselves. Otherwise two
--- who fly together would hold each other up.
local function isStanding(feet: Feet, part: BasePart): boolean
	local model: Model? = part:FindFirstAncestorWhichIsA("Model")
	while model and not Players:GetPlayerFromCharacter(model) do
		model = (model :: Model):FindFirstAncestorWhichIsA("Model")
	end
	if not model then
		return true
	end
	local character: Model = model
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = { feet.Character, character }
	rays.RespectCanCollide = true
	rays.CollisionGroup = part.CollisionGroup
	return Workspace:Raycast(character:GetPivot().Position, Vector3.new(0, -DEPTH, 0), rays) ~= nil
end

--- Whether someone stands on a floor where it was a moment ago, and how high that is for their root.
local function findOnTrail(feet: Feet, position: Vector3, standing: number): number?
	local part = feet.Part
	if not part then
		return nil
	end
	local half = part.Size / 2
	for index = #feet.Trail, 1, -1 do
		local offset = feet.Trail[index].Place:PointToObjectSpace(position)
		local over = offset.Y - half.Y - standing
		if
			math.abs(offset.X) <= half.X + EDGE
			and math.abs(offset.Z) <= half.Z + EDGE
			and math.abs(over) <= GROUND
		then
			return position.Y - over
		end
	end
	return nil
end

--- Whether the ray from last time says what a new one would, for somebody who stands on a part that is still where it
--- was. Then they haven't moved, or they walk on over a box that lies flat, at the same height over it. Anything that they
--- could step onto is higher or lower, except for a conveyor that lies flush with the floor, which makes them faster than
--- they walk. What isn't seen from here, such as a hole that a script opens below somebody who
--- doesn't fall into it, is found when the time for this is over.
local function isAsSeen(
	seen: Seen,
	place: CFrame,
	position: Vector3,
	standing: number,
	now: number,
	isWalking: boolean
): boolean
	local age = now - seen.At
	if age > STILL_SECONDS or place ~= seen.Place then
		return false
	elseif (position - seen.From).Magnitude <= STILL_STUDS then
		return true
	end
	local half = seen.Half
	if not half or not isWalking or age > SAME_SECONDS then
		return false
	end
	local offset = place:PointToObjectSpace(position)
	return math.abs(position.Y - standing - seen.Top - seen.Over) <= SAME_HEIGHT
		and math.abs(offset.X) <= half.X
		and math.abs(offset.Z) <= half.Z
end

--- Half the size of a part whose top is as high everywhere, or nil.
local function getFlatHalf(part: BasePart, place: CFrame): Vector3?
	if
		place.UpVector.Y > 0.9999
		and part.ClassName == "Part"
		and (part :: Part).Shape == Enum.PartType.Block
	then
		return part.Size / 2
	end
	return nil
end

--- Looks at what is below a character, whose root is at a position now. Once per sample, since it remembers what it found.
--- Returns where the root would be when standing on what is below, or nil with nothing there, how far the floor has carried
--- them since the last sample, its speed over ground, and whether it is loose and moves, so that only their own device
--- says why. The speed that they walk at tells whether something else moves them. With mayFloat, those in the air are only told from those with nothing below them now and then.
function Floors.Read(
	feet: Feet,
	humanoid: Humanoid,
	root: BasePart,
	position: Vector3,
	now: number,
	walkSpeed: number,
	mayFloat: boolean
): (number?, Vector3, number, boolean)
	local standing = Floors.GetStanding(feet.Character, humanoid, root)
	local dt = now - feet.At
	local carried, speed = Vector3.zero, 0
	local isLoose = false

	-- What the floor did. Those moved by a tween have no velocity, so it comes from where it is.
	local old = feet.Part
	if old and not old:IsDescendantOf(Workspace) then
		feet.Part = nil
		old = nil
	end
	local whose = if old then whoseIs(old, feet.Player) else "own"
	local place = if old then old.CFrame else CFrame.identity
	local support: Support? = if old and whose == "own" then getSupport(feet, old, position, now) else nil
	if old and whose == "own" and support ~= "held" then
		isLoose = support == "lying" and (place.Position - feet.Place.Position).Magnitude > 0.05 * dt
	elseif old and dt > 0 then
		if place ~= feet.Place then
			local moved = place * feet.Place:PointToObjectSpace(feet.Root) - feet.Root
			if moved.Magnitude <= math.max(MAX_STEP, MAX_SPEED * dt) then
				carried = moved
				speed = Vector3.new(moved.X, 0, moved.Z).Magnitude / dt
			end
			table.insert(feet.Trail, { At = now, Place = place })
		end
		-- Conveyors stand still and have a velocity. A device can claim any for what it simulates.
		if whose == "server" then
			local velocity = old.AssemblyLinearVelocity
			speed = math.max(speed, Vector3.new(velocity.X, 0, velocity.Z).Magnitude)
		end
	end
	while feet.Trail[1] and now - feet.Trail[1].At > TRAIL do
		table.remove(feet.Trail, 1)
	end

	local floor: number? = nil
	local part: BasePart? = nil
	local seen = feet.Seen
	local isWalking = (position - feet.Root).Magnitude <= walkSpeed * dt * WALK_MARGIN + STILL_STUDS
	if old and seen and whose == "server" and isAsSeen(seen, place, position, standing, now, isWalking) then
		part, floor = old, seen.Top + standing
	elseif mayFloat and feet.AirborneAt and now - feet.AirborneAt <= AIR_SECONDS then
		seen = nil
	else
		seen, feet.AirborneAt = nil, now
		local hit = Workspace:Raycast(position, Vector3.new(0, -standing - DEPTH, 0), feet.Rays)
		if hit then
			local below = hit.Instance :: BasePart
			local top = hit.Position.Y
			local owner = if below == old then whose else whoseIs(below, feet.Player)
			if owner ~= "own" or getSupport(feet, below, position, now) then
				part, floor = below, top + standing
			end
			if owner == "server" and below == old then
				seen = {
					At = now,
					From = position,
					Place = place,
					Top = top,
					Over = position.Y - standing - top,
					Half = getFlatHalf(below, place),
				}
			end
		end
	end
	if part ~= old and #feet.Trail > 0 and (not floor or position.Y - floor > GROUND) then
		local height = findOnTrail(feet, position, standing)
		if height then
			part, floor = old, height
		end
	end

	local isOn = part ~= nil and floor ~= nil and position.Y - floor <= GROUND
	-- Whoever is in the air gets a new ray each time.
	feet.Seen = if isOn then seen else nil
	if isOn then
		feet.AirborneAt = nil
	end
	-- One that they jump off from is forgotten only when they stand on another.
	if isOn and part and part ~= old then
		feet.Part = part
		place = part.CFrame
		table.clear(feet.Trail)
		table.insert(feet.Trail, { At = now, Place = place })
	end
	if feet.Part then
		feet.Place = place
	end
	feet.Root, feet.At = position, now
	return floor, if isOn then carried else Vector3.zero, speed, isLoose
end

--- For somebody who sits in something, instead of Read. What is below them says nothing then, and they get up from there
--- as if they had just arrived.
function Floors.Leave(feet: Feet, position: Vector3, now: number)
	feet.Part, feet.Seen, feet.AirborneAt = nil, nil, nil
	table.clear(feet.Trail)
	feet.Root, feet.At = position, now
end

--- What they stand on right now, with where that is, or nil in the air.
function Floors.GetPart(feet: Feet): BasePart?
	return feet.Part
end

--- The lowest cell of terrain that somebody's soles are in.
local function getCell(position: Vector3, standing: number): Vector3
	return Vector3.new(position.X // VOXEL, (position.Y - standing) // VOXEL, position.Z // VOXEL)
end

--- Whether there is water anywhere from the soles to a little over the root, since somebody who floats is half out of
--- it. Only asked now and then, because it reads the terrain.
local function isInWater(position: Vector3, standing: number): boolean
	local low = getCell(position, standing)
	local high = Vector3.new(low.X, (position.Y + FLOATING) // VOXEL, low.Z) + Vector3.one
	local region = Region3.new(low * VOXEL, high * VOXEL)
	local liquid = Workspace.Terrain:ReadVoxelChannels(region, VOXEL, { "LiquidOccupancy" }).LiquidOccupancy
	-- Counted through, because the outer list also has a Size.
	for x = 1, #liquid do
		for y = 1, #liquid[x] do
			for z = 1, #liquid[x][y] do
				if liquid[x][y][z] > 0 then
					return true
				end
			end
		end
	end
	return false
end

--- Whether a part looks like something to climb: thin, and higher than wide or one of several.
local function getClimbing(part: BasePart): string?
	if part:IsA("TrussPart") then
		return "held"
	end
	local extents = part.CFrame:VectorToWorldSpace(part.Size):Abs()
	local thin, wide = math.min(extents.X, extents.Z), math.max(extents.X, extents.Z)
	if (part:IsA("MeshPart") or part:IsA("UnionOperation")) and extents.Y >= REACH then
		-- Nothing tells whether it has rungs.
		return if thin <= LADDER_DEPTH and wide <= LADDER_WIDTH then "held" else nil
	end
	return if extents.Y <= RUNG and thin <= RUNG and wide <= LADDER_WIDTH then "rung" else nil
end

local LEDGE_RAYS = RaycastParams.new()
LEDGE_RAYS.FilterType = Enum.RaycastFilterType.Include

--- Whether the top of a part is at the height of somebody's soles, right beside them. Being beside a wall isn't enough.
--- With the collision group that they are in.
local function isLedge(part: BasePart, soles: Vector3, reach: number, group: string): boolean
	local rays = LEDGE_RAYS
	rays.CollisionGroup = group
	rays.FilterDescendantsInstances = { part }
	for index = 1, DIRECTIONS do
		local angle = 2 * math.pi * index / DIRECTIONS
		for _, ring in RINGS do
			local aside = Vector3.new(math.cos(angle), 0, math.sin(angle)) * reach * ring
			-- A ray that starts inside of something doesn't hit it.
			if
				Workspace:Raycast(
					soles + aside + Vector3.new(0, GROUND, 0),
					Vector3.new(0, -2 * GROUND, 0),
					rays
				)
			then
				return true
			end
		end
	end
	return false
end

--- Whether what held somebody up a moment ago still does: they haven't moved, are in the same water, or still are beside
--- the same ladder. Whoever climbs or swims is asked about with every sample, and looking around for that takes long.
local function isStillGripped(
	grip: Grip,
	position: Vector3,
	standing: number,
	reach: number,
	now: number
): boolean
	if now - grip.At > HOLD_SECONDS then
		return false
	elseif (position - grip.From).Magnitude <= STILL_STUDS or grip.Water == getCell(position, standing) then
		return true
	end
	local part = grip.Part
	if not part or not part:IsDescendantOf(Workspace) or part.CFrame ~= grip.Place then
		return false
	end
	local offset, half = grip.Place:PointToObjectSpace(position), part.Size / 2
	return (offset - offset:Max(-half):Min(half)).Magnitude <= reach
end

--- What holds someone up who isn't over a floor: "held" by the edge of one, by a truss, a ladder or water. "wall"
--- when there only is something that they could jump off from. Takes longer than Read.
function Floors.GetHold(feet: Feet, humanoid: Humanoid, root: BasePart, now: number): string?
	local position, size = root.Position, root.Size
	local standing = Floors.GetStanding(feet.Character, humanoid, root)
	local width = math.max(size.X, size.Z)
	local grip = feet.Grip
	-- What is this close is in the box that is searched for things to climb.
	if
		grip
		and isStillGripped(grip, position, standing, math.min(width / 2 + REACH, standing + REACH / 2), now)
	then
		return "held"
	end
	feet.Grip = nil

	--- What they carry around with them is nothing to hold on to.
	local function isFirm(part: BasePart): boolean
		if whoseIs(part, feet.Player) == "own" then
			return findSupport(feet, part, position) ~= nil
		end
		return isStanding(feet, part)
	end
	--- They are held. What they climb is only remembered when it stays where it is.
	local function hold(part: BasePart?, water: Vector3?): string
		local ladder = if part and part.Anchored then part else nil
		feet.Grip = {
			At = now,
			From = position,
			Part = ladder,
			Place = if ladder then ladder.CFrame else CFrame.identity,
			Water = water,
		}
		return "held"
	end

	local soles = position - Vector3.new(0, standing, 0)
	local ledge = Vector3.new(width + EDGE * 2, GROUND * 2, width + EDGE * 2)
	-- In the middle of a side of the root it is as far to the edge of the box as this, and to its corners further.
	local reach = width / 2 + EDGE
	for _, part in Workspace:GetPartBoundsInBox(CFrame.new(soles), ledge, feet.Boxes) do
		if isLedge(part, soles, reach, feet.Rays.CollisionGroup) and isFirm(part) then
			return hold()
		end
	end

	local rungs = 0
	local lastRung = 0
	local hasWall = false
	local body = Vector3.new(width + REACH * 2, standing * 2 + REACH, width + REACH * 2)
	for _, part in Workspace:GetPartBoundsInBox(CFrame.new(position), body, feet.Boxes) do
		if not isFirm(part) then
			continue
		end
		hasWall = true
		local climbing = getClimbing(part)
		if climbing == "held" then
			return hold(part)
		elseif climbing == "rung" then
			local height = part.Position.Y
			if rungs == 0 or math.abs(height - lastRung) > 0.5 then
				rungs += 1
				lastRung = height
			end
			if rungs >= 2 then
				return hold(part)
			end
		end
	end
	if isInWater(position, standing) then
		return hold(nil, getCell(position, standing))
	end
	return if hasWall then "wall" else nil
end

return Floors
