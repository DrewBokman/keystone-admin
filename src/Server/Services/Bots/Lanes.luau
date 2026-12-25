--!strict
--[[
	Lets many who go the same way walk next to each other. Ways from Roblox only have corners, close to what is in the way, so
	everybody would run along one line. Instead each has a lane, from -1 at the left edge of the group to 1 at its right one, and
	passes a corner beside it: the lanes are laid over as much room as there is, so nobody has to cross over, whoever is
	outside goes around wide, and in a door all of them are one.

	This looks for the place beside one corner, once somebody goes there. It costs about eight rays.
]]

local Places = require(script.Parent.Places)
local Rays = require(script.Parent.Rays)

local Lanes = {
	--- Whether anybody has one. For measuring what they do.
	IsOn = true,
}

local FLAT = Vector3.new(1, 0, 1)
--- Studs over the ground at which walls are looked for, and that somebody needs from there to a wall.
local KNEE, ROOM = 2.45, 1.6
--- Rays that this takes about, and studs before and behind a corner that have to be free on the way to the place beside it.
local COST, CLOSELY = 14, 18
--- A lane that is this near to the corner isn't worth looking for.
local LEAST = 0.7
--- How far the ground beside a corner may be up or down, in studs, and how much more for each stud away from it.
local STEP, SLOPE = 1.2, 0.5
--- How much farther apart the lanes are across a sharp corner at most, as one divided by that.
local NARROWS = 0.6
--- With less of a turn than this the way goes straight on.
local STRAIGHT = 0.15

--- Studs that are free from a place to one side, up to most.
local function roomAt(place: Vector3, way: Vector3, most: number, scale: number): number
	local hit = Rays.Cast(place, way * (most + ROOM * scale))
	return if hit then math.clamp(hit.Distance - ROOM * scale, 0, most) else most
end

--- Where somebody with a lane passes a corner on the way from one place to the next, all of them on the ground. Width is how many studs
--- the group is wide to each side of its middle. Nil when there are no rays left for that now. The other results are the way
--- that everybody comes there, and the one that they go when they pass it.
function Lanes.Find(
	from: Vector3,
	corner: Vector3,
	next: Vector3,
	lane: number,
	width: number,
	scale: number
): (Vector3?, Vector3?, Vector3?)
	local before, after = (corner - from) * FLAT, (next - corner) * FLAT
	local come, go = before.Magnitude, after.Magnitude
	if come < 1 or go < 1 or not Lanes.IsOn then
		return corner, nil, nil
	elseif not Rays.Has(COST) then
		return nil, nil, nil
	end
	before, after = before.Unit, after.Unit
	-- Out is away from the inside of the turn, where the wall usually is.
	local turn = before.X * after.Z - before.Z * after.X
	local out: Vector3, share: number
	local knee, inside = corner + Vector3.new(0, KNEE * scale, 0), 0
	if math.abs(turn) < STRAIGHT and before:Dot(after) > 0 then
		out, share = Vector3.new(-before.Z, 0, before.X), lane
		inside = roomAt(knee, -out, width, scale)
	else
		out, share = (before - after).Unit, if turn > 0 then -lane else lane
		-- That is across the corner, where as many side by side take up more than on the way there.
		width /= math.max(math.abs(out.X * before.Z - out.Z * before.X), NARROWS)
	end
	-- Roblox leaves no more room inside of a turn than one needs.
	local outside = roomAt(knee, out, 2 * width - inside, scale)
	-- No farther to the side than it still has to go, or it would run off to there first.
	local aside =
		math.clamp(-inside + (share + 1) / 2 * (inside + outside), -math.min(come, go), math.min(come, go))
	for _ = 1, 2 do
		if math.abs(aside) < LEAST then
			break
		end
		local spot = corner + out * aside
		local isGood, height = Places.Ground(spot.X, spot.Y, spot.Z)
		if isGood and height and math.abs(height - corner.Y) < STEP * scale + SLOPE * math.abs(aside) then
			spot = Vector3.new(spot.X, height, spot.Z)
			local toward, beyond = from, next
			if come > CLOSELY then
				toward = spot + (from - spot).Unit * CLOSELY
			end
			if go > CLOSELY then
				beyond = spot + (next - spot).Unit * CLOSELY
			end
			local isFree = Places.IsFree(toward, spot, scale) and Places.IsFree(spot, beyond, scale)
			if isFree == nil then
				return nil, nil, nil
			elseif isFree then
				return spot, before, (before + after).Unit
			end
		end
		aside /= 2
	end
	return corner, nil, nil
end

return Lanes
