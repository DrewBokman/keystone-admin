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
	Solid: { Part: BasePart, At: number, Kind: Support? }?,
}

--- What keeps something loose where it is: "held" by something that scripts on the server made for that, or "lying" on
--- something else. The second still leaves it to its owner's device to move it.
type Support = "held" | "lying"

export type Reading = {
	--- Where the root would be when standing on what is below, or nil with nothing there.
	Floor: number?,
	--- How far the floor has carried them since the last sample, and its speed over ground.
	Carried: Vector3,
	Speed: number,
	--- Whether it is loose and moves, and only their own device says why.
	IsLoose: boolean,
}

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

--- Whether something among these parts holds them all up or moves them: a seat, since that is what vehicles have, or
--- a constraint or force, which only scripts on the server can make.
local function isHeld(parts: { BasePart }): boolean
	for index, part in parts do
		if index > MAX_CONNECTED then
			break
		elseif part:IsA("Seat") or part:IsA("VehicleSeat") then
			return true
		end
		for _, joint in part:GetJoints() do
			if not RIGID[joint.ClassName] and joint:IsA("Constraint") and joint.Enabled then
				return true
			end
		end
		if part:FindFirstChildWhichIsA("BodyMover") then
			return true
		end
	end
	return false
end

--- What keeps a loose part that the player simulates where it is, or nil. Without anything it would be a way to fly.
local function findSupport(feet: Feet, part: BasePart, from: Vector3): Support?
	local ignored: { Instance } = { feet.Character }
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.RespectCanCollide = true
	rays.CollisionGroup = feet.Rays.CollisionGroup
	local current = part
	for _ = 1, MAX_LOOSE do
		local connected = current:GetConnectedParts(true) :: { any }
		if isHeld(connected) then
			return "held"
		end
		table.insert(ignored, current)
		table.move(connected, 1, #connected, #ignored + 1, ignored)
		rays.FilterDescendantsInstances = ignored
		local bottom = current.Position.Y - current.Size.Magnitude / 2
		local depth = from.Y - bottom + LOOSE_GAP
		local hit = Workspace:Raycast(from, Vector3.new(0, -depth, 0), rays)
		if not hit then
			return nil
		end
		local below = hit.Instance :: BasePart
		if whoseIs(below, feet.Player) ~= "own" then
			return "lying"
		end
		current = below
	end
	return "lying"
end

--- The same for what they stand on, which is asked for with every sample.
local function getSupport(feet: Feet, part: BasePart, from: Vector3, now: number): Support?
	local solid = feet.Solid
	if not solid or solid.Part ~= part or now - solid.At > SOLID_SECONDS then
		solid = { Part = part, At = now, Kind = findSupport(feet, part, from) }
		feet.Solid = solid
	end
	return (solid :: any).Kind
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

--- Looks at what is below a character. Once per sample, since it remembers what it found.
function Floors.Read(feet: Feet, humanoid: Humanoid, root: BasePart, now: number): Reading
	local position = root.Position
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
	local support: Support? = if old and whose == "own" then getSupport(feet, old, position, now) else nil
	if old and whose == "own" and support ~= "held" then
		isLoose = support == "lying" and (old.CFrame.Position - feet.Place.Position).Magnitude > 0.05 * dt
	elseif old and dt > 0 then
		local place = old.CFrame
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
	local hit = Workspace:Raycast(position, Vector3.new(0, -standing - DEPTH, 0), feet.Rays)
	if hit then
		part = hit.Instance :: BasePart
		floor = hit.Position.Y + standing
		if
			whoseIs(part :: BasePart, feet.Player) == "own"
			and not getSupport(feet, part :: BasePart, position, now)
		then
			part, floor = nil, nil
		end
	end
	if part ~= old and #feet.Trail > 0 and (not floor or position.Y - floor > GROUND) then
		local height = findOnTrail(feet, position, standing)
		if height then
			part, floor = old, height
		end
	end

	local isOn = part ~= nil and floor ~= nil and position.Y - floor <= GROUND
	if not isOn then
		part = nil
	end
	-- One that they jump off from is forgotten only when they stand on another.
	if part and part ~= old then
		feet.Part = part
		table.clear(feet.Trail)
		table.insert(feet.Trail, { At = now, Place = part.CFrame })
	end
	if feet.Part then
		feet.Place = feet.Part.CFrame
	end
	feet.Root, feet.At = position, now
	return {
		Floor = floor,
		Carried = if isOn then carried else Vector3.zero,
		Speed = speed,
		IsLoose = isLoose,
	}
end

--- What they stand on right now, with where that is, or nil in the air.
function Floors.GetPart(feet: Feet): BasePart?
	return feet.Part
end

--- Whether there is water anywhere from the soles to a little over the root, since somebody who floats is half out of
--- it. Only asked now and then, because it reads the terrain.
local function isInWater(position: Vector3, standing: number): boolean
	local low = Vector3.new(position.X // VOXEL, (position.Y - standing) // VOXEL, position.Z // VOXEL)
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

--- Whether the top of a part is at the height of somebody's soles, right beside them. Being beside a wall isn't enough.
local function isLedge(part: BasePart, soles: Vector3, reach: number): boolean
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Include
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

--- What holds someone up who isn't over a floor: "held" by the edge of one, by a truss, a ladder or water. "wall"
--- when there only is something that they could jump off from. Takes longer than Read.
function Floors.GetHold(feet: Feet, humanoid: Humanoid, root: BasePart): string?
	local position = root.Position
	local standing = Floors.GetStanding(feet.Character, humanoid, root)
	local width = math.max(root.Size.X, root.Size.Z)

	--- What they carry around with them is nothing to hold on to.
	local function isFirm(part: BasePart): boolean
		if whoseIs(part, feet.Player) == "own" then
			return findSupport(feet, part, position) ~= nil
		end
		return isStanding(feet, part)
	end

	local soles = position - Vector3.new(0, standing, 0)
	local ledge = Vector3.new(width + EDGE * 2, GROUND * 2, width + EDGE * 2)
	-- In the middle of a side of the root it is as far to the edge of the box as this, and to its corners further.
	local reach = width / 2 + EDGE
	for _, part in Workspace:GetPartBoundsInBox(CFrame.new(soles), ledge, feet.Boxes) do
		if isLedge(part, soles, reach) and isFirm(part) then
			return "held"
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
			return "held"
		elseif climbing == "rung" and (rungs == 0 or math.abs(part.Position.Y - lastRung) > 0.5) then
			rungs += 1
			lastRung = part.Position.Y
		end
	end
	if rungs >= 2 or isInWater(position, standing) then
		return "held"
	end
	return if hasWall then "wall" else nil
end

return Floors
