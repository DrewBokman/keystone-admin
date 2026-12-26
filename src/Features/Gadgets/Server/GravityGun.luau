--!strict
--[[
	The gravity gun: a tool that carries loose parts, and people whom its giver may act on, in front of its holder, and throws
	them. The request is "grab", with Do as "grab", "move", "throw" or "drop", where the holder aims, and how far away they
	want what they carry.

	Everything about it is decided here. A part belongs to the server while it is carried, so no device can move it another
	way. A constraint pulls it to its place, like a spring. People have the same constraint, which their own device follows,
	because that simulates their character. For them it is the effect "Carry", with the attribute Keystone_Carry.

	THIS MOVES PLAYERS, and an anti-cheat has to know it. Keystone's own is told their speed and height as Allows.

	What can't be carried: what is fixed to the map, too heavy, held by a constraint of something fixed; what somebody sits in,
	holds or wears, and what somebody stands on whom the gun may not carry; what belongs to Keystone; NPCs; and people whom
	god mode or a force field protects, or something else of Keystone's holds. Nobody is carried for long, or gets hurt by it,
	see Landing. Nobody can lift themselves, since nothing gets below its holder and they can't stand on it.

	The dancing copies of people are carried and thrown like people, but by the server, see Copies. They touch nobody.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Aim = require("@Server/Services/Aim")
local Audience = require("@Server/Services/Audience")
local Blast = require("@Server/Services/Blast")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Guard = require("@Server/Dex/Guard")
local Harm = require("@Server/Services/Harm")
local Landing = require("@Server/Services/Landing")
local Lift = require("@Server/Services/Lift")
local Network = require("@Server/Network")
local PowerTools = require("@Server/Services/PowerTools")
local Readings = require("@Server/Services/Readings")
local ToolModel = require("@Server/Services/ToolModel")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

--- Everything that moves along with a part.
type Thing = {
	Pieces: { BasePart },
	IsPiece: { [BasePart]: boolean },
	--- One part of each assembly. Those that constraints connect are several, such as a car and its wheels.
	Roots: { BasePart },
	Mass: number,
	Seats: { Seat | VehicleSeat },
}

--- Something that is carried.
type Carry = {
	--- What everyone knows of it.
	Hold: ToolShows.Hold,
	Grant: PowerTools.Grant,
	--- What moves: the root of a character, or the part that the others of its assembly hang on.
	Part: BasePart,
	--- All of it, unless it is somebody or a copy of somebody.
	Thing: Thing?,
	Who: Player?,
	Copy: Copies.Copy?,
	Character: Model?,
	Shield: ForceField?,
	--- Where somebody was, to be put back to, and where they were at the last look.
	Start: CFrame,
	Last: Vector3,
	--- The constraints, and what they pull it to.
	Pull: AlignPosition,
	Turn: AlignOrientation,
	Rays: RaycastParams,
	--- Half of how large it is, as the room that it needs in front of a wall, and the studs that it needs around it whichever
	--- way it is turned.
	Half: number,
	Radius: number,
	--- How it is turned, from its holder.
	Facing: CFrame,
	--- Where the camera is from the holder, where that looks, and how far away it is to be.
	Offset: Vector3,
	Direction: Vector3,
	Distance: number,
	--- Where the holder's own eyes were at the last look.
	Eyes: Vector3,
	Since: number,
	AimedAt: number,
	--- How far it is from its place at best, and when it last got closer.
	Gap: number,
	GainedAt: number,
	Cleanup: () -> (),
	IsOver: boolean,
}

local GravityGun = {
	COMMAND = "gravitygun",
	--- Studs within which something can be grabbed, and at which it is carried at least and most.
	REACH = 100,
	NEAREST = 6,
	FARTHEST = 50,
	--- The heaviest that it carries. A block of plastic of 15 studs is about as heavy.
	MOST_MASS = 2500,
	--- Seconds that somebody is carried at most.
	PERSON_SECONDS = 20,
}

local EFFECT, HOLDER_EFFECT = "Carry", "GravityGun"
--- Seconds after letting go until something can be grabbed, and after nothing was. Looking for it isn't cheap.
local COOLDOWN, AGAIN = 0.4, 0.25
--- How many can be carried at a time in the whole server.
local MOST = 12
--- Studs next to the way of a ray in which somebody is grabbed.
local ASSIST = 2.5
--- Pieces that hang together at most.
local MOST_PIECES = 300
--- Seconds between looks at everything that is carried, and after which one ends that nobody has aimed.
local TICK, SILENCE = 1 / 20, 4
--- How hard it pulls, in studs per second squared, how soft that is, and how fast something light and something heavy gets.
local FORCE, SOFTNESS = 1100, 16
local FAST, SLOW = 60, 24
--- The same for people, and how high they can get, for the anti-cheat.
local PERSON_SPEED, PERSON_RISE = 45, 90
--- Radians per second at most that it is turned.
local TURN = 7
--- Studs from its place in which something is where it should be, and seconds without getting closer until it is let go.
local NEAR, STUCK = 14, 1.5
--- How fast something light and something heavy is thrown, and how fast something may be that is let go of.
local THROW, THROW_HEAVY = 105, 45
local LOOSE = 40
--- How fast people are thrown, to the side and up at least.
local PERSON_THROW, PERSON_UP = 62, 26
--- Studs from the holder's middle to where they look from.
local EYES = Vector3.new(0, 1.5, 0)
--- Studs around something that its holder keeps, and the largest radius that counts for that. What is longer, such as a
--- plank, can touch them.
local ROOM, LARGEST = 2, 20
--- Studs below somebody in which they stand on something, and next to their middle, where their feet can be.
local BELOW, FEET = 6, 1
--- Studs between two looks that nobody gets by being carried, so somebody else has put them there.
local TAKEN_AWAY = 30
--- Seconds that the server keeps a part after it was let go of. Its flight would jerk otherwise.
local KEEP = 5

local BODY, DARK, TRIM, GLOW =
	Color3.fromRGB(104, 110, 126),
	Color3.fromRGB(34, 36, 43),
	Color3.fromRGB(196, 202, 212),
	Color3.fromRGB(255, 158, 58)

--- Everything that is carried, by its holder.
local carries: { [Player]: Carry } = {}
--- Parts that the server simulates only because they are or were just carried, with what has to give them back.
local borrowed: { [BasePart]: {} } = setmetatable({}, { __mode = "k" }) :: any
local shown: { ToolShows.Hold } = {}
local audience = Audience.new("Tether", { Holds = shown })
local lastId = 0
local stepping: RBXScriptConnection? = nil

--- A heavy emitter with three claws around a glowing core, over a grip. Devices turn the claws and open them.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Gravity Gun",
		ToolTip = "Hold to carry loose things and people",
		Grip = CFrame.new(0, -0.2, -0.1),
	})
	local metal, plastic, neon = Enum.Material.Metal, Enum.Material.SmoothPlastic, Enum.Material.Neon
	model.Add("Handle", { Size = Vector3.new(0.3, 0.95, 0.42), Color = DARK, Material = plastic })
	local detail = Disguise.Get("KeystoneGun")
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	)
		return model.Add(
			detail,
			{ Size = size, CFrame = at, Color = color, Material = material, Shape = shape }
		)
	end
	-- Cylinders lie along X.
	local along = CFrame.Angles(0, math.pi / 2, 0)
	add(Vector3.new(0.62, 0.66, 1.5), CFrame.new(0, 0.62, -0.15), BODY, plastic)
	add(Vector3.new(0.5, 0.16, 1.7), CFrame.new(0, 1, -0.2), DARK, plastic)
	add(Vector3.new(0.72, 0.42, 0.55), CFrame.new(0, 0.62, 0.72), DARK, plastic)
	add(Vector3.new(0.3, 0.92, 0.92), CFrame.new(0, 0.62, -0.95) * along, TRIM, metal, Enum.PartType.Cylinder)
	add(Vector3.new(0.9, 0.7, 0.7), CFrame.new(0, 0.62, -1.4) * along, DARK, plastic, Enum.PartType.Cylinder)
	for _, side in { -1, 1 } do
		-- Coils that glow at the sides.
		add(Vector3.new(0.06, 0.2, 0.9), CFrame.new(side * 0.33, 0.68, -0.2), GLOW, neon)
		add(Vector3.new(0.1, 0.08, 1.1), CFrame.new(side * 0.33, 0.45, -0.2), TRIM, metal)
	end
	add(Vector3.new(0.2, 0.12, 0.62), CFrame.new(0, 0.12, -0.42) * CFrame.Angles(0.25, 0, 0), DARK, plastic)
	local claw = Disguise.Get("KeystoneClaw")
	for index = 0, 2 do
		local turn = CFrame.new(0, 0.62, -1.75) * CFrame.Angles(0, 0, index * 2 * math.pi / 3)
		model.Add(claw, {
			Size = Vector3.new(0.17, 0.22, 0.85),
			CFrame = turn * CFrame.new(0, 0.42, -0.2) * CFrame.Angles(0.2, 0, 0),
			Color = TRIM,
			Material = metal,
			Moves = true,
		})
		model.Add(claw, {
			Size = Vector3.new(0.1, 0.12, 0.34),
			CFrame = turn * CFrame.new(0, 0.42, -0.72) * CFrame.Angles(-0.35, 0, 0),
			Color = GLOW,
			Material = neon,
			Moves = true,
		})
	end
	local core = model.Add(Disguise.Get("KeystoneCore"), {
		Size = Vector3.one * 0.46,
		CFrame = CFrame.new(0, 0.62, -1.95),
		Color = GLOW,
		Material = neon,
		Shape = Enum.PartType.Ball,
		Moves = true,
	})
	local light = Instance.new("PointLight")
	light.Name = Disguise.Get("KeystoneLight")
	light.Color, light.Brightness, light.Range = GLOW, 0.9, 8
	light.Parent = core
	return model.Tool
end

------------------------------------------------------------------------------------- what can be carried

--- Everything that hangs on a part, by welds or by constraints, and why it can't be carried if that is so.
local function explore(part: BasePart): (string?, Thing)
	local thing: Thing = { Pieces = {}, IsPiece = {}, Roots = {}, Mass = 0, Seats = {} }
	if part.Anchored or part:IsGrounded() then
		return "That is fixed to the map. Point at something loose.", thing
	elseif Aim.IsBody(part) then
		return "Only players, their clones and loose things can be carried, no NPCs.", thing
	end
	local waiting = { part }
	while #waiting > 0 do
		local assembly = table.remove(waiting) :: BasePart
		if thing.IsPiece[assembly] then
			continue
		elseif assembly:IsGrounded() then
			return "Something fixed holds that, like a hinge or a rope. Point at something loose.", thing
		end
		table.insert(thing.Roots, assembly.AssemblyRootPart or assembly)
		thing.Mass += assembly.AssemblyMass
		if thing.Mass > GravityGun.MOST_MASS then
			return "That is too heavy. Try something smaller.", thing
		end
		local pieces = assembly:GetConnectedParts(true) :: { BasePart }
		table.insert(pieces, assembly)
		for _, piece in pieces do
			if thing.IsPiece[piece] then
				continue
			end
			thing.IsPiece[piece] = true
			table.insert(thing.Pieces, piece)
			if #thing.Pieces > MOST_PIECES then
				return "That has too many parts. Try something smaller.", thing
			elseif Aim.IsBody(piece) then
				return "Somebody holds or wears that. Point at something loose.", thing
			elseif Guard.IsOwn(piece) then
				return "That belongs to the admin tools, so it stays where it is.", thing
			elseif piece:IsA("Seat") or piece:IsA("VehicleSeat") then
				table.insert(thing.Seats, piece :: any)
				if (piece :: Seat).Occupant then
					return "Somebody is sitting in that. Wait until they get out.", thing
				end
			end
			for _, child in piece:GetChildren() do
				if not child:IsA("Attachment") then
					continue
				end
				for _, constraint in child:GetConstraints() :: { any } do
					local other = if constraint.Attachment0 == child
						then constraint.Attachment1
						else constraint.Attachment0
					local holder = other and other.Parent
					if holder and holder:IsA("BasePart") then
						table.insert(waiting, holder)
					end
				end
			end
		end
	end
	return nil, thing
end

--- How many studs around the middle of its mass something reaches.
local function getRadius(root: BasePart, pieces: { BasePart }): number
	local middle, radius = root.AssemblyCenterOfMass, 1
	for _, piece in pieces do
		radius = math.max(radius, (piece.Position - middle).Magnitude + piece.Size.Magnitude / 2)
	end
	return radius
end

--- Whether somebody stands on something.
local function standsOn(parts: Characters.Parts, thing: Thing, middle: Vector3, radius: number): boolean
	local from = parts.Root.Position
	if (from - middle).Magnitude > radius + BELOW then
		return false
	end
	local params = Aim.ParamsWithout(parts.Character)
	for _, foot in { Vector3.zero, Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local below = Workspace:Raycast(from + foot * FEET, Vector3.new(0, -BELOW, 0), params)
		if below and thing.IsPiece[below.Instance :: BasePart] then
			return true
		end
	end
	return false
end

--- Somebody who would be moved along with something, and may not be: the gun can't carry them, or they carry something
--- themselves. Two holders could lift each other otherwise.
local function findRider(grant: PowerTools.Grant, thing: Thing, middle: Vector3, radius: number): Player?
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if
			parts
			and standsOn(parts, thing, middle, radius)
			and (carries[player] or not PowerTools.MayTouch(grant, player))
		then
			return player
		end
	end
	return nil
end

--- What its holder is told about somebody who stands on something.
local function describeRider(grant: PowerTools.Grant, rider: Player): string
	if rider == grant.Player then
		return "You stand on that. Get off first."
	end
	return `{rider.DisplayName} stands on that. Wait until they get off.`
end

--- Why somebody can't be carried, or nil.
local function checkPerson(grant: PowerTools.Grant, who: Player, parts: Characters.Parts): string?
	local name = who.DisplayName
	if not PowerTools.MayTouch(grant, who) then
		return `{name} can't be carried. This only works on people who rank below whoever gave you the gun.`
	elseif Harm.IsProtected(who, parts) then
		return `{name} is protected by god mode or a force field.`
	elseif
		not Lift.IsFree(who)
		or Effects.Has(who, "Whirl")
		or Effects.Has(who, "Devour")
		or parts.Root.Anchored
	then
		return `Something else holds {name} right now. Try again when they are free.`
	elseif PowerTools.IsResting(who) then
		return `{name} has just got free. Give them a few seconds.`
	elseif not Readings.HeightOverGround(parts, Readings.SolidParams()) then
		return `There is no ground below {name}.`
	end
	return nil
end

------------------------------------------------------------------------------------- carrying it

--- Makes what pulls something. The attachment is in the middle of what hangs together.
local function attach(part: BasePart, half: number, mass: number): (AlignPosition, AlignOrientation, () -> ())
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneCarry")
	attachment.Position = part.CFrame:PointToObjectSpace(part.AssemblyCenterOfMass)
	local weight = math.clamp(mass / GravityGun.MOST_MASS, 0, 1)
	local pull = Instance.new("AlignPosition")
	pull.Mode = Enum.PositionAlignmentMode.OneAttachment
	pull.Attachment0 = attachment
	pull.Position = part.AssemblyCenterOfMass
	pull.ForceLimitMode = Enum.ForceLimitMode.Magnitude
	pull.MaxForce = mass * FORCE
	pull.MaxVelocity = FAST + (SLOW - FAST) * math.sqrt(weight)
	pull.Responsiveness = SOFTNESS
	pull.Parent = attachment
	local turn = Instance.new("AlignOrientation")
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = attachment
	turn.CFrame = part.CFrame.Rotation
	turn.MaxTorque = mass * FORCE * math.max(half, 1)
	turn.MaxAngularVelocity = TURN
	turn.Responsiveness = SOFTNESS
	turn.Parent = attachment
	attachment.Parent = part
	return pull, turn, function()
		attachment:Destroy()
	end
end

--- Whether somebody carries something right now, or did a moment ago. Part is its root.
function GravityGun.HasTaken(part: BasePart): boolean
	if borrowed[part] then
		return true
	end
	for _, carry in carries do
		if carry.Thing and table.find(carry.Thing.Roots, part) then
			return true
		end
	end
	return false
end

--- Which way somebody faces, without looking up or down.
local function facingOf(root: BasePart): CFrame
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	return if look.Magnitude > 0.01 then CFrame.lookAt(Vector3.zero, look) else CFrame.identity
end

--- Lets the server simulate something, and notes whether Roblox chose before who does. Something that was carried a moment
--- ago is still the server's because of that.
local function borrow(roots: { BasePart })
	for _, root in roots do
		if borrowed[root] or root:GetNetworkOwnershipAuto() then
			borrowed[root] = {}
		end
		root:SetNetworkOwner(nil)
	end
end

--- Lets Roblox choose again in some seconds, unless something is carried again by then, or the experience chose somebody.
local function giveBack(roots: { BasePart })
	for _, root in roots do
		local loan = borrowed[root]
		if not loan then
			continue
		end
		task.delay(KEEP, function()
			if borrowed[root] ~= loan then
				return
			end
			borrowed[root] = nil
			-- It may be fixed to something by now.
			if
				root:IsDescendantOf(Workspace)
				and root:CanSetNetworkOwnership()
				and root:GetNetworkOwner() == nil
			then
				root:SetNetworkOwnershipAuto()
			end
		end)
	end
end

--- Lets go of what somebody carries. Message is for them, when it wasn't their wish.
local function letGo(carry: Carry, isThrown: boolean, message: string?)
	if carry.IsOver then
		return
	end
	carry.IsOver = true
	local grant = carry.Grant
	local holder = grant.Player
	carries[holder] = nil
	Audience.Forget(shown, carry.Hold)
	carry.Cleanup()
	grant.Ready = Workspace:GetServerTimeNow() + COOLDOWN
	audience.Send({ Over = carry.Hold.Id, IsThrown = isThrown })
	if holder.Parent == Players and not isThrown then
		Network.Push(
			holder,
			"effectData",
			{ Name = HOLDER_EFFECT, Data = { Id = carry.Hold.Id, Message = message } }
		)
	end
	if carry.Who then
		PowerTools.NoteFreed(carry.Who, os.clock() - carry.Since)
	elseif carry.Thing then
		for _, root in carry.Thing.Roots do
			local velocity = root.AssemblyLinearVelocity
			if not isThrown and velocity.Magnitude > LOOSE then
				root.AssemblyLinearVelocity = velocity.Unit * LOOSE
			end
		end
		giveBack(carry.Thing.Roots)
	end
	if stepping and next(carries) == nil then
		stepping:Disconnect()
		stepping = nil
	end
end

--- Why something can't be carried any longer, for its holder: false when there is nothing to say about it, and nil when it
--- can.
local function getEnd(carry: Carry, now: number): (string | false)?
	local grant, part, who, copy, thing = carry.Grant, carry.Part, carry.Who, carry.Copy, carry.Thing
	local holder = grant.Player
	local parts = Characters.Get(holder)
	if
		not parts
		or not PowerTools.IsHeld(grant)
		or Effects.Has(holder, "Ice")
		or Effects.Has(holder, EFFECT)
	then
		return false
	elseif now - carry.AimedAt > SILENCE or not part:IsDescendantOf(Workspace) then
		return false
	elseif (part.Position - parts.Root.Position).Magnitude > GravityGun.REACH + 2 * carry.Half then
		return "That is too far away now."
	end
	if who then
		local body = Characters.Get(who)
		if not body or body.Character ~= carry.Character then
			return false
		elseif not PowerTools.MayTouch(grant, who) then
			return `You can't carry {who.DisplayName} any more.`
		elseif
			not Lift.IsFree(who, EFFECT)
			or part.Anchored
			or body.Humanoid.SeatPart
			or Harm.IsProtected(who, body, carry.Shield)
		then
			return `Something else holds or protects {who.DisplayName} now.`
		elseif now - carry.Since > GravityGun.PERSON_SECONDS then
			return `People can be carried for {GravityGun.PERSON_SECONDS} seconds at a time.`
		elseif (part.Position - carry.Last).Magnitude > TAKEN_AWAY then
			-- That is where they belong now, unless they would fall from there.
			if Readings.HeightOverGround(body, Readings.SolidParams()) then
				carry.Start = part.CFrame
			end
			return `{who.DisplayName} was taken somewhere else.`
		end
		carry.Last = part.Position
	elseif copy then
		if not PowerTools.MayTouchCopy(grant, copy) then
			return `You can't carry {copy.Name} any more.`
		end
	elseif part:IsGrounded() then
		return "That is fixed to the map now."
	elseif thing then
		-- Somebody can pick it up, or a script can put it on them. They would be pulled along.
		if Aim.IsBody(part) or Aim.IsBody(part.AssemblyRootPart or part) then
			return "Somebody holds that now."
		end
		for _, seat in thing.Seats do
			if seat.Occupant then
				return "Somebody sat down in that."
			end
		end
		local rider = findRider(grant, thing, part.AssemblyCenterOfMass, carry.Radius)
		if rider then
			return describeRider(grant, rider)
		end
	end
	if now - carry.GainedAt > STUCK then
		return "It got stuck."
	end
	return nil
end

--- Moves the place of something along with its holder.
local function move(carry: Carry, now: number)
	local root = (Characters.Get(carry.Grant.Player) :: Characters.Parts).Root
	local eyes = root.Position + EYES
	carry.Eyes = eyes
	local start = Aim.StartOf({ Origin = root.Position + carry.Offset, Direction = carry.Direction }, root)
	local room = math.min(carry.Radius, LARGEST) + ROOM
	local distance = math.max(carry.Distance, room)
	local way = start + carry.Direction * distance - eyes
	-- Wherever their camera is, it stays around the holder.
	way = way.Unit * math.min(way.Magnitude, distance + 3)
	-- And in front of walls.
	local wall = Workspace:Raycast(eyes, way.Unit * (way.Magnitude + carry.Half), carry.Rays)
	if wall then
		way = way.Unit * math.clamp(wall.Distance - carry.Half, 2, way.Magnitude)
	end
	-- Whoever looks down has it in front of them, not below their feet, where it would lift them.
	local level = way * Vector3.new(1, 0, 1)
	if way.Y <= 0 and level.Magnitude < room then
		local ahead = if level.Magnitude > 0.5 then level.Unit else facingOf(root).LookVector
		way = ahead * room + Vector3.new(0, way.Y, 0)
		local front = Workspace:Raycast(eyes, way, carry.Rays)
		if front then
			way = way.Unit * math.max(front.Distance - carry.Half, 2)
		end
	end
	local place = eyes + way
	if carry.Copy then
		-- The ground doesn't stop it by itself.
		place = Copies.OverGround(carry.Copy, place)
	end
	if (carry.Pull.Position - place).Magnitude > 0.05 then
		carry.Pull.Position = place
	end
	local facing = facingOf(root) * carry.Facing
	if (carry.Turn.CFrame.LookVector - facing.LookVector).Magnitude > 0.01 then
		carry.Turn.CFrame = facing
	end
	local gap = (carry.Part.AssemblyCenterOfMass - place).Magnitude
	if gap < NEAR or gap < carry.Gap - 1 then
		carry.Gap, carry.GainedAt = gap, now
	end
end

local lastStep = 0
local function step()
	local now = os.clock()
	if now - lastStep < TICK then
		return
	end
	lastStep = now
	for _, carry in table.clone(carries) do
		local reason = getEnd(carry, now)
		if reason ~= nil then
			letGo(carry, false, if reason then reason else nil)
		else
			move(carry, now)
		end
	end
end

--- What their request says about where they aim.
local function steer(carry: Carry, parts: Characters.Parts, aim: Aim.Aim, payload: { [string]: any })
	carry.Offset, carry.Direction = aim.Origin - parts.Root.Position, aim.Direction
	carry.AimedAt = os.clock()
	local distance = payload.Distance
	-- Which isn't true for what isn't a number either.
	if type(distance) == "number" and distance == distance then
		carry.Distance = math.clamp(distance, GravityGun.NEAREST, GravityGun.FARTHEST)
	end
end

------------------------------------------------------------------------------------- what a request does

--- What somebody aims at: a person, a part, or a copy of a person. Nil with nothing in reach.
local function find(parts: Characters.Parts, holder: Player, aim: Aim.Aim): (Player?, BasePart?, Copies.Copy?)
	local start = Aim.StartOf(aim, parts.Root)
	local hit = Aim.Cast(start, aim.Direction * GravityGun.REACH, Aim.ParamsWithout(parts.Character))
	local length = if hit then (hit.Position - start).Magnitude else GravityGun.REACH
	local copy = Copies.Find(start, aim.Direction, length, Copies.BODY)
	if copy then
		return nil, nil, copy
	end
	local body = if hit then Aim.PlayerOf(hit.Instance) else nil
	if body and not Effects.Has(body, "Invisible") then
		return body, nil, nil
	end
	-- Something loose that is hit counts more than somebody next to the way.
	if
		hit
		and not body
		and not hit.Instance:IsA("Terrain")
		and not (hit.Instance :: BasePart):IsGrounded()
	then
		return nil, hit.Instance :: BasePart, nil
	end
	local near, nearCopy = Aim.FindBody(holder, start, aim.Direction, length, ASSIST)
	if near or nearCopy then
		return near, nil, nearCopy
	end
	local isPart = hit and not body and not hit.Instance:IsA("Terrain")
	return nil, if hit and isPart then hit.Instance :: BasePart else nil, nil
end

--- Whether nothing solid is between the holder and what they grab.
local function canReach(parts: Characters.Parts, place: Vector3, pieces: { [BasePart]: boolean }): boolean
	local way = place - parts.Root.Position
	local hit = Workspace:Raycast(parts.Root.Position, way, Readings.SolidParams())
	return hit == nil or pieces[hit.Instance :: any] ~= nil or (hit.Position - place).Magnitude < 1
end

local function count(): number
	local number = 0
	for _ in carries do
		number += 1
	end
	return number
end

local function grab(
	grant: PowerTools.Grant,
	parts: Characters.Parts,
	aim: Aim.Aim,
	payload: { [string]: any }
): any
	local holder = grant.Player
	if carries[holder] then
		return PowerTools.Refuse("You carry something already. Let go of it first.")
	elseif Effects.Has(holder, EFFECT) then
		return PowerTools.Refuse("Somebody is carrying you.")
	elseif count() >= MOST then
		return PowerTools.Refuse("A lot is being carried already. Try again in a moment.")
	end
	local who, part, copy = find(parts, holder, aim)
	local body = if copy then Copies.PartsOf(copy) elseif who then Characters.Get(who) else nil
	if body then
		part = body.Root
	end
	local place = if copy then Copies.PlaceOf(copy) elseif part then part.Position else nil
	if not place then
		return PowerTools.Refuse("Nothing to grab there. Point at something loose.")
	elseif (place - parts.Root.Position).Magnitude > GravityGun.REACH + 20 then
		return PowerTools.Refuse("That is too far away.")
	end
	local problem: string?, thing: Thing? = nil, nil
	if copy then
		problem = PowerTools.CheckCopy(grant, copy)
	elseif who and body then
		problem = checkPerson(grant, who, body)
	elseif part then
		problem, thing = explore(part)
	end
	if problem then
		return PowerTools.Refuse(problem)
	elseif not canReach(parts, place, if thing then thing.IsPiece else {}) then
		return PowerTools.Refuse("Something is in the way.")
	end
	local carry: Carry? = nil
	local release: ((eyes: Vector3?) -> ())? = nil
	if copy then
		release = Copies.Hold(copy, true, function()
			-- It fell apart or its time is over, unless its holder let go of it.
			if carry then
				letGo(carry, false, `{copy.Name} is gone.`)
			end
		end)
		-- Those of ;bot only have a body from now on.
		body = Copies.PartsOf(copy)
		if not release or not body then
			return PowerTools.Refuse(`{copy.Name} can't be grabbed right now. Try again in a moment.`)
		end
		part = body.Root
	end
	if not part then
		return PowerTools.Refuse("Nothing to grab there. Point at something loose.")
	end

	local rootPart = if body then part else (part.AssemblyRootPart or part)
	-- Arms and legs reach that far from the middle of somebody.
	local radius = if thing then getRadius(rootPart, thing.Pieces) else 3
	local rider = thing and findRider(grant, thing, rootPart.AssemblyCenterOfMass, radius)
	if rider then
		return PowerTools.Refuse(describeRider(grant, rider))
	end
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.RespectCanCollide = true
	local through: { Instance } = { parts.Character }
	if body then
		table.insert(through, body.Character)
	elseif thing then
		table.move(thing.Pieces :: { Instance }, 1, #thing.Pieces, #through + 1, through)
	end
	rays.FilterDescendantsInstances = through
	local half = math.clamp(if body then 2 else rootPart.Size.Magnitude / 2, 1, 10)
	local start = rootPart.CFrame
	local pull: AlignPosition, turn: AlignOrientation, cleanup: () -> ()
	local shield: ForceField? = nil

	if who and body then
		Characters.LeaveSeat(body)
		shield = Landing.Shield(body)
		Effects.Start(
			who,
			EFFECT,
			function(now)
				local detach: () -> ()
				pull, turn, detach = attach(now.Root, half, now.Root.AssemblyMass)
				pull.MaxVelocity = PERSON_SPEED
				return function()
					detach()
					-- They died or left, or something else ended it.
					if carry then
						letGo(carry, false, nil)
					end
				end
			end,
			false,
			{
				Limits = { Speed = PERSON_SPEED + 15, FreeAir = true, Rise = PERSON_RISE },
				Tail = 5,
			}
		)
		local character, protection = body.Character, shield :: ForceField
		cleanup = function()
			Effects.Stop(who, EFFECT)
			Landing.Watch(who, character, if carry then carry.Start else start, protection)
		end
	elseif copy then
		local detach: () -> ()
		pull, turn, detach = attach(rootPart, half, rootPart.AssemblyMass)
		pull.MaxVelocity = PERSON_SPEED
		cleanup = function()
			detach()
			if release then
				release(if carry then carry.Eyes else nil)
			end
		end
	elseif thing then
		borrow(thing.Roots)
		pull, turn, cleanup = attach(rootPart, half, thing.Mass)
	end

	-- Nearer it would push its holder.
	local nearest = math.clamp(math.min(radius, LARGEST) + ROOM, GravityGun.NEAREST, GravityGun.FARTHEST)
	lastId += 1
	local now = os.clock()
	local hold: ToolShows.Hold = {
		Id = lastId,
		Holder = holder,
		Thing = rootPart,
		Who = who,
		Mark = if copy then Copies.MarkOf(copy) else nil,
		At = Workspace:GetServerTimeNow(),
	}
	local new: Carry = {
		Hold = hold,
		Grant = grant,
		Part = rootPart,
		Thing = thing,
		Who = who,
		Copy = copy,
		Character = if body then body.Character else nil,
		Shield = shield,
		Start = start,
		Last = start.Position,
		Pull = pull,
		Turn = turn,
		Rays = rays,
		Half = half,
		Radius = radius,
		-- People face whoever carries them. Things stay turned as they are.
		Facing = if body
			then CFrame.Angles(0, math.pi, 0)
			else facingOf(parts.Root):Inverse() * start.Rotation,
		Offset = Vector3.zero,
		Eyes = parts.Root.Position + EYES,
		Direction = aim.Direction,
		Distance = math.clamp(
			(rootPart.Position - parts.Root.Position).Magnitude,
			math.max(nearest, GravityGun.NEAREST + half),
			math.max(18, nearest, GravityGun.NEAREST + half)
		),
		Since = now,
		AimedAt = now,
		Gap = math.huge,
		GainedAt = now,
		Cleanup = cleanup,
		IsOver = false,
	}
	carry = new
	steer(new, parts, aim, payload)
	carries[holder] = new
	table.insert(shown, hold)
	audience.Wake()
	audience.Send({ Hold = hold })
	stepping = stepping or RunService.Heartbeat:Connect(step)
	return {
		Ok = true,
		Id = hold.Id,
		Distance = new.Distance,
		Nearest = nearest,
		Name = if copy then copy.Name elseif who then who.DisplayName else nil,
	}
end

local function throw(carry: Carry, aim: Aim.Aim)
	local who, copy, thing = carry.Who, carry.Copy, carry.Thing
	letGo(carry, true)
	local out = aim.Direction * PERSON_THROW
	local aside, up = out * Vector3.new(1, 0, 1), math.max(out.Y, PERSON_UP)
	if who then
		local body = Characters.Get(who)
		if body then
			local height = Readings.HeightOverGround(body, Readings.SolidParams()) or 0
			Blast.Push(who, body, aside, up, height + 25)
		end
	elseif copy then
		Copies.Push(copy, aside + Vector3.new(0, up, 0))
	elseif thing then
		local weight = math.clamp(thing.Mass / GravityGun.MOST_MASS, 0, 1)
		for _, root in thing.Roots do
			root.AssemblyLinearVelocity = aim.Direction * (THROW + (THROW_HEAVY - THROW) * math.sqrt(weight))
		end
	end
end

local guns = PowerTools.Define({
	Effect = HOLDER_EFFECT,
	Params = { Farthest = GravityGun.FARTHEST },
	Command = GravityGun.COMMAND,
	Request = "grab",
	Noun = "gravity gun",
	Build = build,
	Given = function(grant)
		audience.Hold(grant.Player)
	end,
	Taken = function(grant)
		local carry = carries[grant.Player]
		if carry then
			letGo(carry, false)
		end
		audience.Release(grant.Player)
	end,
	NeedsCharge = function(payload)
		return payload.Do == "grab"
	end,
	Use = function(grant, parts, aim, payload)
		if payload.Do == "grab" then
			local answer = grab(grant, parts, aim, payload)
			if not answer.Ok then
				grant.Ready = Workspace:GetServerTimeNow() + AGAIN
			end
			return answer
		end
		local carry = carries[grant.Player]
		if not carry then
			return PowerTools.Refuse("You carry nothing. Point at something loose and hold.")
		elseif payload.Do == "move" then
			steer(carry, parts, aim, payload)
		elseif payload.Do == "throw" then
			throw(carry, aim)
		elseif payload.Do == "drop" then
			letGo(carry, false)
		else
			return Network.REFUSAL
		end
		return { Ok = true }
	end,
})
GravityGun.Give = guns.Give
GravityGun.Take = guns.Take

return GravityGun
