--!strict
--[[
	What Keystone itself lets players do, so that it isn't taken for cheating.

	Everything that moves players says so here, before it does: Characters, Effects, flight. So this module may
	not use any of those, nor anything that does. The second half is for Movement only.
]]

local Players = game:GetService("Players")

local Types = require("../Types")

type Limits = Types.Limits

--- An allowance ends this many seconds after Revoke, or as many pings when that is longer. What allowed
--- everything needs more, since the speed that it gave takes a while to go.
local TAIL = 1
local TAIL_PINGS = 3
local TAIL_ANY = 3
--- Seconds that an announced destination is good for, and how many there can be.
local MOVE_SECONDS = 10
local MAX_MOVES = 5
--- Two destinations that are this close are the same one, announced twice.
local SAME = 1
--- How many steps somebody may take by themselves at most, and how much of the way between its ends has to be made at once.
local MAX_WAYS, STEP = 6, 0.6
--- What keys end with for an allowance that was replaced, which holds for a little longer.
local EARLIER = " before "
--- Seconds that staff are told as "about to end".
local ENDING = 5

type Allowance = { Limits: Limits, Reason: string, Until: number? }
type Move = { To: Vector3, Reason: string, Until: number }
--- Somewhere that a player can get to at once by themselves, such as through a portal, and where from.
type Way = { From: Vector3, To: Vector3, Until: number }

--- Everything that is allowed at the moment, put together. Speed is infinite when it has no limit.
export type Merged = {
	Speed: number,
	Rise: number,
	FreeAir: boolean,
	Walls: boolean,
	Any: boolean,
	Hover: number?,
	--- Nil when nothing says how fast they may go up.
	Climb: number?,
}

local Allowances = {}

local NONE: Merged = table.freeze({ Speed = 0, Rise = 0, FreeAir = false, Walls = false, Any = false }) :: any

local allowances: { [Player]: { [string]: Allowance } } = {}
local moves: { [Player]: { Move } } = {}
local ways: { [Player]: { Way } } = {}
local lastEarlier = 0

--- Seconds that an allowance holds after it was ended.
local function getTail(player: Player, limits: Limits): number
	return math.max(if limits.Any then TAIL_ANY else TAIL, TAIL_PINGS * player:GetNetworkPing())
end

local function isSame(first: Limits, second: Limits): boolean
	return first.Speed == second.Speed
		and first.Rise == second.Rise
		and first.FreeAir == second.FreeAir
		and first.Hover == second.Hover
		and first.Climb == second.Climb
		and first.Walls == second.Walls
		and first.Any == second.Any
end

--- Announces that a player is about to be put somewhere. Used up when they arrive, or after 10 seconds.
function Allowances.Moved(player: Player, to: Vector3, reason: string)
	-- Whoever has left won't arrive. And a destination that isn't a number would never be used up.
	if not player.Parent or to ~= to then
		return
	end
	local list = moves[player] or {}
	moves[player] = list
	for index = #list, 1, -1 do
		if (list[index].To - to).Magnitude <= SAME then
			table.remove(list, index)
		end
	end
	if #list >= MAX_MOVES then
		table.remove(list, 1)
	end
	table.insert(list, { To = to, Reason = reason, Until = os.clock() + MOVE_SECONDS })
end

--- Announces that a player who gets to one place may be at another at once, by what their own device does. Only a step from the
--- one to the other is excused by that, and nothing else that they do near either. Good for 10 seconds, and as often as they like.
function Allowances.MayGo(player: Player, from: Vector3, to: Vector3)
	if not player.Parent or from ~= from or to ~= to then
		return
	end
	local list = ways[player] or {}
	ways[player] = list
	local now = os.clock()
	for index = #list, 1, -1 do
		local way = list[index]
		if way.Until <= now or ((way.From - from).Magnitude <= SAME and (way.To - to).Magnitude <= SAME) then
			table.remove(list, index)
		end
	end
	if #list >= MAX_WAYS then
		table.remove(list, 1)
	end
	table.insert(list, { From = from, To = to, Until = now + MOVE_SECONDS })
end

--- Where a step leads that somebody may take at once, see MayGo, or nil. Both of its ends may be off by reach, and by drop more
--- up or down.
function Allowances.FindStep(
	player: Player,
	before: Vector3,
	position: Vector3,
	reach: number,
	now: number,
	drop: number
): Vector3?
	local function isAt(place: Vector3, at: Vector3): boolean
		local way = place - at
		return Vector3.new(way.X, math.max(0, math.abs(way.Y) - drop), way.Z).Magnitude <= reach
	end
	local step = (position - before).Magnitude
	for _, way in ways[player] or {} do
		if
			way.Until > now
			-- Most of it at once, or running along between the two would do as well.
			and step >= STEP * (way.To - way.From).Magnitude
			and (before - way.From).Magnitude < (before - way.To).Magnitude
			and (position - way.To).Magnitude < (position - way.From).Magnitude
			and isAt(before, way.From)
			and isAt(position, way.To)
		then
			return way.To
		end
	end
	return nil
end

--- Allows something until Revoke is called with the same key, or for so many seconds. Replaces an earlier one with
--- that key, which then ends as if it was revoked: someone whose flight gets slower is still seen at the old speed
--- for a moment. The reason is shown to staff in ;why, and is the key when left out.
function Allowances.Allow(player: Player, key: string, limits: Limits, reason: string?, seconds: number?)
	if not player.Parent then
		return
	end
	local now = os.clock()
	local list: { [string]: Allowance } = allowances[player] or {}
	allowances[player] = list
	for other, allowance in list do
		if allowance.Until and allowance.Until <= now then
			list[other] = nil
		end
	end
	local ends = if seconds then now + seconds + getTail(player, limits) else nil
	local earlier = list[key]
	if earlier and earlier.Until and ends and isSame(earlier.Limits, limits) then
		ends = math.max(ends, earlier.Until)
	elseif earlier then
		Allowances.Revoke(player, key)
		lastEarlier += 1
		list[`{key}{EARLIER}{lastEarlier}`] = earlier
	end
	list[key] = {
		Limits = table.clone(limits),
		Reason = reason or key,
		Until = ends,
	}
end

--- Ends an allowance. It holds a little longer, since what the player did meanwhile still has to arrive: for a
--- second or three pings, for three seconds when it allowed everything, or for as many seconds as are given when
--- that is more, for what goes on after it was stopped, such as sliding.
function Allowances.Revoke(player: Player, key: string, tail: number?)
	local allowance = allowances[player] and allowances[player][key]
	if not allowance or allowance.Until then
		return
	end
	allowance.Until = os.clock() + math.max(getTail(player, allowance.Limits), tail or 0)
end

------------------------------------------------------------------------------------ for Movement

--- Everything that a player may do now. Don't change it.
function Allowances.Get(player: Player, now: number): Merged
	local list = allowances[player]
	if not list then
		return NONE
	end
	local merged: Merged = table.clone(NONE)
	local climb, isUnlimited = 0, false
	for key, allowance in list do
		if allowance.Until and allowance.Until <= now then
			list[key] = nil
			continue
		end
		local limits = allowance.Limits
		local speed = limits.Speed or if limits.Any then math.huge else 0
		merged.Speed = math.max(merged.Speed, speed)
		merged.Rise = math.max(merged.Rise, limits.Rise or 0)
		merged.FreeAir = merged.FreeAir or limits.FreeAir == true or limits.Any == true
		merged.Walls = merged.Walls or limits.Walls == true or limits.Any == true
		merged.Any = merged.Any or limits.Any == true
		merged.Hover = math.max(merged.Hover or 0, limits.Hover or 0)
		if limits.Climb then
			climb = math.max(climb, limits.Climb)
		elseif limits.Rise or limits.FreeAir or limits.Any then
			-- Whoever flies as well can go up as fast as that takes them.
			isUnlimited = true
		end
	end
	merged.Climb = if climb > 0 and not isUnlimited then climb else nil
	if not next(list) then
		allowances[player] = nil
	end
	return merged
end

--- Studs per second that a player may go besides what is allowed for one reason, infinite when that has no limit. So whoever gives
--- an allowance by how fast somebody is doesn't take it for a reason to give more.
function Allowances.SpeedBesides(player: Player, now: number, reason: string): number
	local most = 0
	for _, allowance in allowances[player] or {} do
		if allowance.Reason ~= reason and not (allowance.Until and allowance.Until <= now) then
			most = math.max(most, allowance.Limits.Speed or if allowance.Limits.Any then math.huge else 0)
		end
	end
	return most
end

--- The announced destination that a player is within so many studs of, which uses it up. The newest one when there
--- are several. They may be further above or below it by drop, since whoever jumps or falls keeps doing so there. With where they
--- were before, the end of a step that they may take by themselves counts as well.
function Allowances.TakeMove(
	player: Player,
	position: Vector3,
	reach: number,
	now: number,
	drop: number?,
	before: Vector3?
): Vector3?
	local step = if before then Allowances.FindStep(player, before, position, reach, now, drop or 0) else nil
	local list = moves[player]
	if not list then
		return step
	end
	local reached: Vector3? = nil
	for index = #list, 1, -1 do
		local move = list[index]
		local way = position - move.To
		local above = math.max(0, math.abs(way.Y) - (drop or 0))
		local isReached = Vector3.new(way.X, above, way.Z).Magnitude <= reach
		if isReached and not reached then
			reached = move.To
		end
		if isReached or move.Until <= now then
			table.remove(list, index)
		end
	end
	if #list == 0 then
		moves[player] = nil
	end
	return reached or step
end

--- Whether a player is announced to be put somewhere and hasn't arrived.
function Allowances.IsMoving(player: Player, now: number): boolean
	local list = moves[player]
	if list then
		for _, move in list do
			if move.Until > now then
				return true
			end
		end
	end
	return false
end

--- A line for staff about each thing that a player may do now.
function Allowances.Describe(player: Player, now: number): { string }
	local lines = {}
	for _, allowance in allowances[player] or {} do
		if allowance.Until and allowance.Until <= now then
			continue
		end
		local limits = allowance.Limits
		local parts = {}
		if limits.Any then
			table.insert(parts, "move freely")
		end
		if limits.Speed then
			table.insert(parts, string.format("move at %.0f studs/s", limits.Speed))
		end
		if limits.Rise then
			table.insert(parts, string.format("go %.0f studs up", limits.Rise))
		end
		if limits.FreeAir then
			table.insert(parts, "stay in the air")
		elseif limits.Hover then
			table.insert(parts, string.format("stay in the air for %.0f seconds", limits.Hover))
		end
		if limits.Climb then
			table.insert(parts, string.format("go up at %.0f studs/s", limits.Climb))
		end
		if limits.Walls then
			table.insert(parts, "go through walls")
		end
		if #parts > 0 then
			local left = if allowance.Until then allowance.Until - now else math.huge
			local ending = if left == math.huge
				then ""
				elseif left <= ENDING then ", about to end"
				else string.format(", for another %.0f seconds", left)
			table.insert(lines, `{allowance.Reason}: may {table.concat(parts, ", ")}{ending}`)
		end
	end
	table.sort(lines)
	return lines
end

local function forget(player: Player)
	allowances[player] = nil
	moves[player] = nil
	ways[player] = nil
end

-- Here and not in Movement, which doesn't run while the anti-cheat is off.
Players.PlayerRemoving:Connect(function(player)
	forget(player)
	-- What still ends because they leave may announce something.
	task.defer(forget, player)
end)

return Allowances
