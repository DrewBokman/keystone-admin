--!strict
--[[
	Puts players back to where they last were for certain, and holds them there when that doesn't help.

	Kept rare on purpose, because a teleport by the server can look broken to others, and because of those who are
	put back by mistake. It never does anything to someone whom Keystone or a script holds in place already.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Allowances = require(script.Parent.Allowances)
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Hold = require(Server.Hold)

--- How many good places are kept, the seconds between them, and for how long they are good. A clear case may use
--- an older one, since those who fly don't get any new ones.
local SPOTS = 8
local SPOT_INTERVAL = 0.5
local SPOT_SECONDS = 10
local OLD_SPOT_SECONDS = 60
--- How often someone is put back and how often they are held, in so many seconds.
local MAX_BACKS = 5
local MAX_HOLDS = 5
local MEMORY = 300
--- Seconds of the first hold, the second and all others.
local HOLDS = { 3, 5, 10 }
--- Studs that someone who is held can be from the spot before somebody else must have moved them.
local MOVED = 12
--- Effects that already keep a player where they are.
local HOLDING = { "Jail", "Freeze", "Ice", "Stun", "Refuge" }

--- A good place, relative to what they stood on when that can move.
type Spot = { At: number, Floor: BasePart?, Pivot: CFrame, Root: Vector3 }
type Held = {
	Root: BasePart,
	At: Vector3,
	Connections: { RBXScriptConnection },
	Until: number,
	LetGo: () -> (),
}

export type Record = {
	Player: Player,
	Spots: { Spot },
	Backs: { number },
	Holds: { number },
	Hold: Held?,
}

local Setback = {}

function Setback.new(player: Player): Record
	return { Player = player, Spots = {}, Backs = {}, Holds = {} }
end

--- Forgets the good places, for a new character.
function Setback.Reset(record: Record)
	table.clear(record.Spots)
end

--- Takes note of a good place. Call it only when there is no doubt about how they got there. Loose floors are left
--- out, since nobody knows where those will be.
function Setback.Note(record: Record, parts: Characters.Parts, floor: BasePart?, now: number)
	local spots = record.Spots
	local newest = spots[#spots]
	if (newest and now - newest.At < SPOT_INTERVAL) or (floor and not floor.Anchored) then
		return
	end
	if #spots >= SPOTS then
		table.remove(spots, 1)
	end
	local pivot, root = parts.Character:GetPivot(), parts.Root.Position
	if floor then
		local place = floor.CFrame
		table.insert(spots, {
			At = now,
			Floor = floor,
			Pivot = place:ToObjectSpace(pivot),
			Root = place:PointToObjectSpace(root),
		})
	else
		table.insert(spots, { At = now, Pivot = pivot, Root = root })
	end
end

--- Where a spot is now, for the pivot and the root, or nil when there is no room or no floor any more.
local function find(spot: Spot, parts: Characters.Parts): (CFrame?, Vector3)
	local pivot, root = spot.Pivot, spot.Root
	if spot.Floor then
		if not spot.Floor:IsDescendantOf(Workspace) or not spot.Floor.CanCollide then
			return nil, root
		end
		local place = spot.Floor.CFrame
		pivot, root = place * pivot, place:PointToWorldSpace(root)
	end
	-- Upright, also when the floor has turned over since.
	local look = Vector3.new(pivot.LookVector.X, 0, pivot.LookVector.Z)
	pivot = if look.Magnitude > 0.01
		then CFrame.lookAlong(pivot.Position, look)
		else CFrame.new(pivot.Position)

	local room = OverlapParams.new()
	room.FilterType = Enum.RaycastFilterType.Exclude
	room.FilterDescendantsInstances = { parts.Character }
	room.RespectCanCollide = true
	room.CollisionGroup = parts.Root.CollisionGroup
	for _, part in Workspace:GetPartBoundsInBox(CFrame.new(root), parts.Root.Size * 0.8, room) do
		if part.Anchored then
			return nil, root
		end
	end
	return pivot, root
end

--- The newest good place from before a time that is still there.
local function choose(
	record: Record,
	parts: Characters.Parts,
	before: number,
	maxAge: number,
	now: number
): (CFrame?, Vector3)
	for index = #record.Spots, 1, -1 do
		local spot = record.Spots[index]
		if now - spot.At > maxAge then
			break
		elseif spot.At <= before then
			local pivot, root = find(spot, parts)
			if pivot then
				return pivot, root
			end
		end
	end
	return nil, Vector3.zero
end

local function isHeldElsewhere(player: Player): boolean
	for _, effect in HOLDING do
		if Effects.Has(player, effect) then
			return true
		end
	end
	return false
end

--- Lets go of someone who is held. Returns whether they were.
function Setback.Release(record: Record): boolean
	local hold = record.Hold
	if not hold then
		return false
	end
	record.Hold = nil
	for _, connection in hold.Connections do
		connection:Disconnect()
	end
	hold.LetGo()
	return true
end

--- Whether someone is held. Lets go of them when Keystone or an announced move has taken them elsewhere. That they
--- got away themselves is no reason, since Hold brings them back.
function Setback.IsHeld(record: Record): boolean
	local hold = record.Hold
	if not hold then
		return false
	end
	local place = Hold.GetPlace(hold.Root)
	if isHeldElsewhere(record.Player) or not place or (place - hold.At).Magnitude > MOVED then
		Setback.Release(record)
		return false
	end
	return true
end

local function keep(record: Record, parts: Characters.Parts, place: Vector3, seconds: number)
	local hold: Held = {
		Root = parts.Root,
		At = place,
		Connections = {},
		Until = os.clock() + seconds,
		LetGo = Hold.Start(record.Player, parts),
	}
	record.Hold = hold
	local function release()
		if record.Hold == hold then
			Setback.Release(record)
		end
	end
	table.insert(hold.Connections, parts.Humanoid.Died:Connect(release))
	table.insert(hold.Connections, parts.Character.AncestryChanged:Connect(release))
	-- Whatever else goes wrong, nobody stays held.
	task.delay(seconds, release)
end

local function forgetOld(times: { number }, now: number)
	while times[1] and now - times[1] > MEMORY do
		table.remove(times, 1)
	end
end

--- Whether someone was put back and held as often as anyone is, so that only staff can do something about them.
function Setback.IsSpent(record: Record, now: number): boolean
	local _, holds = Setback.Count(record, now)
	return holds >= MAX_HOLDS and record.Hold == nil
end

--- How often someone was put back and held lately.
function Setback.Count(record: Record, now: number): (number, number)
	forgetOld(record.Backs, now)
	forgetOld(record.Holds, now)
	return #record.Backs, #record.Holds
end

--- Puts someone back to a good place from before a time. Those who were put back already and go on with something
--- gross are held there as well, longer each time. Returns "back" or "hold" and where they are now, or nil when
--- nothing was done. The caller has to see to it that their way there isn't judged. With mustEnd it doesn't matter how
--- often that was done already.
function Setback.Apply(record: Record, gross: boolean, before: number, mustEnd: boolean?): (string?, Vector3)
	local player = record.Player
	local now = os.clock()
	local parts = Characters.Get(player)
	if
		not parts
		or record.Hold
		-- Frozen, or in a scene of the experience.
		or parts.Root.Anchored
		or isHeldElsewhere(player)
		or Allowances.IsMoving(player, now)
	then
		return nil, Vector3.zero
	end

	local backs, holds = Setback.Count(record, now)
	local shouldHold = gross and backs > 0 and (holds < MAX_HOLDS or mustEnd == true)
	if not shouldHold and backs >= MAX_BACKS then
		return nil, Vector3.zero
	end
	local isLost = parts.Root.Position ~= parts.Root.Position
	local maxAge = if gross then OLD_SPOT_SECONDS else SPOT_SECONDS
	local pivot, root = choose(record, parts, before, maxAge, now)
	if pivot and isLost then
		-- Nothing can be moved relative to a position that isn't a number.
		parts.Root.CFrame = CFrame.new(root)
	end
	if not pivot or not Characters.Teleport(player, pivot, "kept") then
		return nil, Vector3.zero
	end
	-- That they were put here is known, whoever announced it.
	Allowances.TakeMove(player, root, MOVED, now)

	if shouldHold then
		table.insert(record.Holds, now)
		keep(record, parts, root, HOLDS[math.min(holds + 1, #HOLDS)])
	else
		table.insert(record.Backs, now)
	end
	return if shouldHold then "hold" else "back", root
end

return Setback
