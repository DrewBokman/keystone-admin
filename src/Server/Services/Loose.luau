--!strict
--[[
	Things of a map that lie around loose, for shows that move them for a while: which ones those are, and whether they are
	still where their own way took them.

	Nothing anchored is one. Neither is what belongs to a character, hangs on something by a constraint, is a vehicle, is
	carried or moves already. What somebody picks up or a script puts elsewhere meanwhile is theirs from then on.

	The server simulates those that are known here, or each would only move when the device of whoever is next to it did that. So
	each has to end up in LetGo.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Aim = require("./Aim")
local Characters = require("../Characters")
local GravityGun = require("@Features/Gadgets/Server/GravityGun")
local Guard = require("@Server/Dex/Guard")
local Readings = require("./Readings")

export type Thing = {
	Root: BasePart,
	--- Where it stood before anything happened.
	Home: CFrame,
	Mass: number,
	--- How many parts hang together with it. More of them mean that somebody carries it, or that it was fixed to something.
	Pieces: number,
	--- Where it was when somebody last looked, and how fast.
	Last: Vector3,
	Speed: number,
}

local Loose = {
	--- Parts that are looked at around one place.
	MOST_PARTS = 1500,
}

--- After how many things that were looked at closely there is a pause for everything else.
local PAUSES = 100
--- Studs per second at which something moves by itself.
local MOVES = 1
--- Studs that something can be further than its speed takes it between two looks. Beyond that a script has moved it.
local JUMPS = 4
--- Studs below its place at which something is lost that has no ground below it.
local LOST = 15
--- Studs around a place that have to be free of people before something is put there.
local ROOM = 6
--- Studs that the layer is high in which something lies on another, and how much smaller than that it is, so that what only
--- stands beside it isn't in there.
local LAYER, INSET = 0.6, 0.3

--- How many parts something consists of if it can be moved: it lies there on its own and is part of nothing that works. Nil
--- otherwise.
local function countLoose(root: BasePart, isAnySpeed: boolean?): number?
	if
		root:IsGrounded()
		or not root:CanSetNetworkOwnership()
		or not (root:GetNetworkOwnershipAuto() or (isAnySpeed and root:GetNetworkOwner() == nil))
		or (not isAnySpeed and root.AssemblyLinearVelocity.Magnitude > MOVES)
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

local function take(root: BasePart, pieces: number): Thing
	root:SetNetworkOwner(nil)
	return {
		Root = root,
		Home = root.CFrame,
		Mass = root.AssemblyMass,
		Pieces = pieces,
		Last = root.Position,
		Speed = 0,
	}
end

--- Whether something lies there on its own and is part of nothing that works, so that it can be moved.
function Loose.IsLoose(root: BasePart): boolean
	return countLoose(root) ~= nil
end

--- Whether something can go through a portal: it isn't part of anything, however fast it is, and nobody carries it.
function Loose.MayPass(root: BasePart): boolean
	return countLoose(root, true) ~= nil
end

--- Takes one thing over that is loose, and returns it. Nil when it isn't, or not any more.
function Loose.Take(root: BasePart): Thing?
	local pieces = if root:IsDescendantOf(Workspace) then countLoose(root) else nil
	if not pieces then
		return nil
	end
	return take(root, pieces)
end

--- Finds what lies around a place, within the largest of these distances where there aren't too many parts. Looks closely at
--- some of them at most, and never at one that is already in known. Also returns the distance, and whether that is all there
--- is. May yield.
function Loose.Around(
	place: Vector3,
	distances: { number },
	known: { [BasePart]: true },
	mostLooks: number
): ({ Thing }, number, boolean)
	local params = OverlapParams.new()
	params.MaxParts = Loose.MOST_PARTS
	params.RespectCanCollide = true
	local parts: { BasePart }, reach = {}, 0
	for _, distance in distances do
		parts, reach = Workspace:GetPartBoundsInRadius(place, distance, params), distance
		if #parts < Loose.MOST_PARTS then
			break
		end
	end
	local found: { Thing } = {}
	local looks, isAll = 0, #parts < Loose.MOST_PARTS
	for _, part in parts do
		-- Some of them may be gone after a pause.
		if part.Anchored or not part:IsDescendantOf(Workspace) then
			continue
		end
		local root = part.AssemblyRootPart or part
		if known[root] then
			continue
		elseif looks >= mostLooks then
			isAll = false
			break
		end
		known[root] = true
		looks += 1
		if looks % PAUSES == 0 then
			task.wait()
			if not root:IsDescendantOf(Workspace) then
				continue
			end
		end
		local pieces = countLoose(root)
		if pieces then
			table.insert(found, take(root, pieces))
		end
	end
	return found, reach, isAll
end

--- Whether something is still there, and nobody has taken it over.
function Loose.IsOurs(thing: Thing): boolean
	local root = thing.Root
	return root:IsDescendantOf(Workspace)
		and not root:IsGrounded()
		and not GravityGun.HasTaken(root)
		and root:CanSetNetworkOwnership()
		and root:GetNetworkOwner() == nil
		and #root:GetConnectedParts(true) <= thing.Pieces
end

--- Leaves something alone from now on. Whoever is next to it simulates it again, unless a script has decided about that.
function Loose.LetGo(root: BasePart)
	if
		root:IsDescendantOf(Workspace)
		and root:CanSetNetworkOwnership()
		and not root:GetNetworkOwnershipAuto()
		and root:GetNetworkOwner() == nil
	then
		root:SetNetworkOwnershipAuto()
	end
end

--- Whether something is where its own way can have taken it in the seconds since the last look. If not, a script has put it
--- elsewhere, or it is gone.
function Loose.Follow(thing: Thing, seconds: number): boolean
	local root = thing.Root
	local place, speed = root.Position, root.AssemblyLinearVelocity.Magnitude
	local went = (place - thing.Last).Magnitude
	if went > JUMPS + 1.5 * math.max(speed, thing.Speed) * seconds or not root.Parent then
		return false
	end
	thing.Last, thing.Speed = place, speed
	return true
end

--- Puts something to where it stood, at rest.
function Loose.PutHome(thing: Thing)
	local root = thing.Root
	root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
	root.CFrame = thing.Home
	thing.Last, thing.Speed = thing.Home.Position, 0
end

--- Brings something back that fell off the map, before Roblox destroys it.
function Loose.Catch(thing: Thing)
	local root = thing.Root
	if
		root.Position.Y < thing.Home.Position.Y - LOST
		and root.AssemblyLinearVelocity.Y < -MOVES
		and Loose.IsOurs(thing)
		and not Workspace:Raycast(root.Position, Vector3.new(0, -400, 0), Readings.SolidParams())
	then
		Loose.PutHome(thing)
	end
end

--- Whether something loose lies on another thing and would fall without it. What doesn't collide doesn't count, nor do people.
function Loose.Carries(root: BasePart): boolean
	local params = OverlapParams.new()
	params.RespectCanCollide = true
	local pieces: { Instance } = { root }
	for _, piece in root:GetConnectedParts(true) do
		table.insert(pieces, piece)
	end
	params.FilterDescendantsInstances = pieces
	for _, instance in pieces do
		local piece = instance :: BasePart
		-- How much room it takes, however it is turned, and a thin layer on top of that.
		local frame, half = piece.CFrame, piece.Size / 2
		local x, y, z = frame.XVector * half.X, frame.YVector * half.Y, frame.ZVector * half.Z
		local room = x:Abs() + y:Abs() + z:Abs()
		local top = CFrame.new(frame.Position + Vector3.new(0, room.Y, 0))
		local layer =
			Vector3.new(math.max(2 * room.X - INSET, INSET), LAYER, math.max(2 * room.Z - INSET, INSET))
		for _, other in Workspace:GetPartBoundsInBox(top, layer, params) do
			if not other.Anchored and other.Position.Y > frame.Position.Y and not Aim.IsBody(other) then
				return true
			end
		end
	end
	return false
end

--- Whether something stood on or above another.
function Loose.StoodOn(thing: Thing, other: Thing): boolean
	local offset = thing.Home.Position - other.Home.Position
	local reach = (thing.Root.Size.Magnitude + other.Root.Size.Magnitude) / 2
	return offset.Y > 0 and (offset * Vector3.new(1, 0, 1)).Magnitude < reach and offset.Y < reach
end

--- Whether nobody is so close to a place that they would feel something appear or vanish there.
function Loose.IsFree(root: BasePart, place: Vector3): boolean
	local room = ROOM + root.Size.Magnitude / 2
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if parts and (parts.Root.Position - place).Magnitude < room then
			return false
		end
	end
	return true
end

return Loose
