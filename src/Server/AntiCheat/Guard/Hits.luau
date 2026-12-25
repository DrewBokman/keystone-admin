--!strict
--[[
	How near somebody was to something, and whether something was in between.

	All of it is measured here on the server, and compared with where they were in the last moments: what a player
	sees and reaches is already in the past when the server hears of it.
]]

local Workspace = game:GetService("Workspace")

local AntiCheat = script.Parent.Parent
local Characters = require(AntiCheat.Parent.Characters)
local Movement = require(AntiCheat.Movement)

local Hits = {}

--- A box in the world, and how fast it moves.
type Box = { Frame: CFrame, Size: Vector3, Speed: number }

--- Seconds of the past that count, besides the player's ping. That is capped, since anyone can make it longer.
local SPAN = 0.4
local MAX_PING = 0.4
--- Seconds between the positions that are looked at.
local STEP = 0.1
--- Studs that are always allowed on top, and more for each stud per second.
local SLACK = 2
local SLACK_PER_SPEED = 0.15
--- Whoever is faster than this gets no more slack for it.
local MAX_SPEED = 100

--- How near something has to be when it has no prompt or detector that says so.
local USUAL_REACH = 20
--- Instances inside of something that are looked at one by one. A request can name anything, also the whole map. Of
--- what has more, the engine is asked for the parts nearby.
local MAX_LOOKED_AT = 300
--- Parts nearby that are measured then, for how far away somebody was.
local MAX_NEARBY = 100
--- Studs from the root to the end of a hand or a long tool, at the usual size.
local MAX_BODY = 15

--- Walls in a row that a line may go through because they can be seen through.
local MAX_CLEAR_PARTS = 4
local CLEAR = 0.5
--- What belongs to the target and is this near to it isn't in the way.
local OWN_RADIUS = 5
--- Where a camera can be that sees more than the character does, from the head.
local CAMERAS = {
	Vector3.new(0, 5, 0),
	Vector3.new(0, 12, 0),
	Vector3.new(10, 4, 0),
	Vector3.new(-10, 4, 0),
	Vector3.new(0, 4, 10),
	Vector3.new(0, 4, -10),
}
local HEAD = Vector3.new(0, 1.5, 0)

--- A player's ping in seconds, as far as it is allowed to matter.
function Hits.GetPing(player: Player): number
	return math.clamp(player:GetNetworkPing(), 0, MAX_PING)
end

--- Where a player's root was, the newest first and STEP apart, as far back as matters to somebody with a ping.
--- Empty without a living character.
local function getTrail(player: Player, ping: number): { Vector3 }
	local parts = Characters.Get(player)
	if not parts then
		return {}
	end
	local trail = { parts.Root.Position }
	for index = 1, math.ceil((ping + SPAN) / STEP) do
		local position = Movement.PositionAt(player, index * STEP)
		if not position then
			break
		end
		table.insert(trail, position)
	end
	return trail
end

--- How somebody moved along a trail, in studs per second. Not from the velocity of their parts, which their device
--- can set to anything.
local function getVelocity(trail: { Vector3 }): Vector3
	return if #trail > 1 then (trail[1] - trail[#trail]) / ((#trail - 1) * STEP) else Vector3.zero
end

local function limitSpeed(speed: number): number
	-- The comparison is false for NaN.
	return if speed < MAX_SPEED then speed else MAX_SPEED
end

--- The boxes that something takes up in the world, and how far away its prompts and detectors work, when it has
--- any. No boxes for what isn't in the world. When there may be more than was looked at, also what all of it is in.
local function measure(instance: Instance): ({ Box }, number?, Instance?)
	local boxes: { Box } = {}
	local reach: number? = nil
	if not instance:IsDescendantOf(Workspace) then
		return boxes, reach, nil
	end
	local whole = instance
	if instance:IsA("ProximityPrompt") or instance:IsA("ClickDetector") then
		reach = instance.MaxActivationDistance
		whole = instance.Parent :: Instance
	end
	local waiting = { whole }

	local index = 1
	while index <= #waiting and index <= MAX_LOOKED_AT do
		local current = waiting[index]
		index += 1
		if current:IsA("BasePart") then
			local speed = limitSpeed(current.AssemblyLinearVelocity.Magnitude)
			table.insert(boxes, { Frame = current.CFrame, Size = current.Size, Speed = speed })
		elseif current:IsA("Attachment") and #boxes == 0 then
			-- The one that was asked for. Others are inside of a part that is a box already.
			table.insert(boxes, { Frame = current.WorldCFrame, Size = Vector3.zero, Speed = 0 })
		elseif current:IsA("ProximityPrompt") or current:IsA("ClickDetector") then
			reach = math.max(reach or 0, current.MaxActivationDistance)
		end
		for _, child in current:GetChildren() do
			if #waiting >= MAX_LOOKED_AT then
				break
			end
			table.insert(waiting, child)
		end
	end
	return boxes, reach, if #waiting >= MAX_LOOKED_AT then whole else nil
end

--- From a point to the nearest one of a box.
local function getDistance(point: Vector3, box: Box): number
	local offset = box.Frame:PointToObjectSpace(point)
	local half = box.Size / 2
	return (offset - offset:Max(-half):Min(half)).Magnitude
end

--- How far the nearest part of something large was from any of these points, when that is less than twice of what is
--- allowed. Parts that queries leave out aren't found.
local function findNearby(whole: Instance, trail: { Vector3 }, allowed: number): number?
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { whole }
	params.MaxParts = 1
	for _, position in trail do
		-- One that isn't a number equals nothing, not even itself.
		if position == position and #Workspace:GetPartBoundsInRadius(position, allowed, params) > 0 then
			return 0
		end
	end
	params.MaxParts = MAX_NEARBY
	local nearest: number? = nil
	for _, position in trail do
		if position ~= position then
			continue
		end
		for _, part in Workspace:GetPartBoundsInRadius(position, 2 * allowed, params) do
			local distance = getDistance(position, { Frame = part.CFrame, Size = part.Size, Speed = 0 })
			nearest = math.min(nearest or math.huge, distance)
		end
	end
	return nearest
end

--- Whether a player was near enough to something in the last moments to use it, and if not, how far away they were
--- and what would have been allowed. The numbers are missing when there was nothing to measure, which is no
--- sign of anything, and when they were somewhere else at once a moment ago: that is up to the checks for movement.
function Hits.IsNear(player: Player, instance: Instance): (boolean, number?, number?)
	local ping = Hits.GetPing(player)
	local trail = getTrail(player, ping)
	local boxes, reach, whole = measure(instance)
	if #trail == 0 or (#boxes == 0 and not whole) then
		return false, nil, nil
	end
	if Movement.HasBlinked(player) then
		return false, nil, nil
	end
	local nearest, speed = math.huge, 0
	for _, box in boxes do
		speed = math.max(speed, box.Speed)
		for _, position in trail do
			nearest = math.min(nearest, getDistance(position, box))
		end
	end

	-- Nobody kept where the thing itself was, so its speed counts for all of that time.
	local allowed = (reach or USUAL_REACH)
		+ SLACK
		+ SLACK_PER_SPEED * limitSpeed(getVelocity(trail).Magnitude)
		+ (ping + SPAN) * speed
	if whole and not (nearest <= allowed) then
		nearest = math.min(nearest, findNearby(whole, trail, allowed) or math.huge)
	end
	-- This way round, NaN is too far.
	if nearest <= allowed then
		return true, nil, nil
	elseif #boxes == 0 and nearest == math.huge then
		-- Far away, but nobody knows how far, or that there is any part of it at all.
		return false, nil, nil
	end
	return false, nearest, allowed
end

--- Whether a player's body could have touched a part in the last moments, with the limb or tool that did.
function Hits.CouldTouch(player: Player, part: BasePart, limb: BasePart): (boolean, number?, number?)
	local ping = Hits.GetPing(player)
	local parts, trail = Characters.Get(player), getTrail(player, ping)
	if not parts then
		return false, nil, nil
	end
	-- A limb that came off can be anywhere, so it only counts as far as a body or tool reaches.
	local body = math.min(
		(limb.Position - parts.Root.Position).Magnitude + limb.Size.Magnitude / 2,
		MAX_BODY * math.max(1, parts.Character:GetScale())
	)
	local box = { Frame = part.CFrame, Size = part.Size, Speed = 0 }
	local nearest = math.huge
	for _, position in trail do
		nearest = math.min(nearest, getDistance(position, box))
	end
	local allowed = body
		+ SLACK
		+ SLACK_PER_SPEED * limitSpeed(getVelocity(trail).Magnitude)
		+ (ping + SPAN) * limitSpeed(part.AssemblyLinearVelocity.Magnitude)
	if nearest <= allowed then
		return true, nil, nil
	end
	return false, nearest, allowed
end

--- How clear a case of being too far away is, from 0.25 to 1.
function Hits.GetStrength(distance: number, allowed: number): number
	return math.clamp(0.25 + 0.75 * (distance - allowed) / math.max(allowed, 1), 0.25, 1)
end

--- Whether nothing solid is between two points. People and what can be seen through don't count, nor does what
--- isOwn says belongs to the target.
local function isClear(from: Vector3, to: Vector3, isOwn: ((RaycastResult) -> boolean)?): boolean
	local ignored: { Instance } = {}
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	for _ = 1, MAX_CLEAR_PARTS + 1 do
		params.FilterDescendantsInstances = ignored
		local hit = Workspace:Raycast(from, to - from, params)
		if not hit then
			return true
		end
		local model = hit.Instance:FindFirstAncestorWhichIsA("Model")
		if model and model:FindFirstChildOfClass("Humanoid") then
			table.insert(ignored, model)
		elseif hit.Instance.Transparency >= CLEAR or (isOwn and isOwn(hit)) then
			table.insert(ignored, hit.Instance)
		else
			return false
		end
	end
	return true
end

--- Whether a player could see something, from their character or from where their camera may have been. Only false
--- when there is no such place.
function Hits.CanSee(player: Player, instance: Instance): boolean
	local parts, boxes = Characters.Get(player), measure(instance)
	if not parts or #boxes == 0 then
		return false
	end
	local target = boxes[1].Frame.Position
	local part, holder = instance:FindFirstAncestorWhichIsA("BasePart"), instance.Parent
	local model = instance:FindFirstAncestorWhichIsA("Model")
	local function isOwn(hit: RaycastResult): boolean
		return hit.Instance == part
			or (holder ~= nil and holder ~= Workspace and hit.Instance:IsDescendantOf(holder))
			or (
				model ~= nil
				and model ~= Workspace
				and hit.Instance:IsDescendantOf(model)
				and (hit.Position - target).Magnitude <= OWN_RADIUS
			)
	end

	local root = parts.Root.Position
	local head = root + HEAD
	if isClear(root, target, isOwn) or isClear(head, target, isOwn) then
		return true
	end
	for _, offset in CAMERAS do
		-- A camera doesn't go through walls either.
		if isClear(head, head + offset) and isClear(head + offset, target, isOwn) then
			return true
		end
	end
	return false
end

--- Whether an attacker was within range of a victim in the last moments, and could reach them in a straight line if
--- that is needed. Otherwise why not, with the distance and what was allowed when that is the reason.
function Hits.Check(
	attacker: Player,
	victim: Player,
	range: number,
	needsSight: boolean?
): (boolean, string?, number?, number?)
	-- The attacker's ping for both: it decides how old the victim was that they saw.
	local ping = Hits.GetPing(attacker)
	local from, to = getTrail(attacker, ping), getTrail(victim, ping)
	if #from == 0 or #to == 0 then
		return false, "One of them isn't alive.", nil, nil
	elseif Movement.HasBlinked(attacker) then
		return false, "They were somewhere else a moment ago.", nil, nil
	end

	-- What somebody sees of others is older than where they are themselves, never newer.
	local nearest, origin, target = math.huge, from[1], to[1]
	for index, position in from do
		for other = index, #to do
			local distance = (position - to[other]).Magnitude
			if distance < nearest then
				nearest, origin, target = distance, position, to[other]
			end
		end
	end
	local speed = limitSpeed((getVelocity(from) - getVelocity(to)).Magnitude)
	local allowed = range + SLACK + SLACK_PER_SPEED * speed
	if not (nearest <= allowed) then
		return false, "They were too far apart.", nearest, allowed
	end

	if
		needsSight
		and not isClear(origin, target)
		and not isClear(origin + HEAD, target + HEAD)
		and not isClear(from[1], to[1])
		and not isClear(from[1] + HEAD, to[1] + HEAD)
	then
		return false, "Something was in between.", nil, nil
	end
	return true, nil, nil, nil
end

return Hits
