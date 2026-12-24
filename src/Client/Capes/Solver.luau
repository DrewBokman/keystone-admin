--!strict
--!native
--[[
	How a cape moves: points on strings, pulled by gravity and pushed by the air, that may not enter the body.
	Knows nothing about instances, and makes no tables after Solver.New.

	Everything is in the space of the cape: the middle of its top edge is the origin, x is to the right, y up and
	z away from the back. A cape that is skipped for a while therefore moves along with the body as it is.

	Three columns of four points hang on fixed points at the shoulders. In each step every point falls, is
	carried along by the air, and is then put back, from the top down, at a place that keeps these exactly:
	  * its distance to the point above it,
	  * a cone: no string points up further than LIFT, sideways further than ASIDE, or into the back,
	  * the legs, when they are given: it stays behind them.
	Only the middle column needs to be simulated. The other two are then carried along by it.
]]

local Shape = require(script.Parent.Parent.Parent.Shared.CapeShape)

local create, dot, cross = vector.create, vector.dot, vector.cross
local magnitude, normalize = vector.magnitude, vector.normalize
local sqrt, min, max, clamp, sin, exp = math.sqrt, math.min, math.max, math.clamp, math.sin, math.exp

local COLUMNS, ROWS, MIDDLE = Shape.Columns, Shape.Rows, Shape.Middle
local COUNT = COLUMNS * ROWS

--- Studs per second squared, less than Roblox's, because cloth is light.
local GRAVITY = 45
--- Share of its speed through the air that a point loses in a second. It also decides how far a cape lifts.
local DRAG = 2.5
--- Share of its speed compared to the body that a point loses in a second. Ends swinging, lifts nothing.
local FRICTION = 4
--- Push off the back in studs per second squared: always, as the cloth's own stiffness would, and for each
--- stud per second of wind, which gets under it.
local FULLNESS, BILLOW = 3, 0.45
--- Speed of the body that the cape feels approaches this and never exceeds it. Turning counts by half. This
--- keeps flying and spinning calm.
local FELT, SPIN = 24, 0.5
--- Share of a sudden change of the body's speed that takes the cape along, so that starting to walk doesn't
--- throw it up.
local CARRY = 0.6
--- Flutter: how strong it is compared to the wind of moving, and how quickly it runs down the cape.
local FLUTTER, FLUTTER_SPEED, FLUTTER_LAG = 0.16, 9, 1.4
--- How much a string keeps the direction of the one above it, for each step of a sixtieth of a second.
local STIFFNESS = 0.05
local LIFT, ASIDE = 0.17, 0.45
--- Least distance of a point from the back of a leg.
local GAP = 0.05
--- Fastest that any point moves, in studs per second.
local FASTEST = 60

--- Longest single step, and the longest time that is made up for. The rest of a long frame is dropped.
local LONGEST_STEP = 1 / 14
local LONGEST = 0.1
--- A cape sleeps when nothing on it has moved faster than this for a while, in studs per second.
local ASLEEP, SLEEP_AFTER = 0.12, 0.5
--- Seconds for passing from one number of columns to the other, and for coming to a stop.
local BLEND = 0.35
--- How quickly a cape sinks down, and seconds until it does so in full.
local SINK, SINK_EASE = 7, 0.4
--- How far one that has stopped leans away from the legs, in radians.
local LEAN = math.rad(10)

export type Cloth = {
	--- 1 for a body of normal size, how wide the cape is compared to Shape, and its string's length.
	Scale: number,
	Widen: number,
	Length: number,
	--- Where each point is and how fast it moves through the air, row by row from left to right.
	Points: { vector },
	Speeds: { vector },
	--- How far to the side each point hangs from the middle of its row.
	Aside: { number },
	--- The same for the outer ends of the fixed top edge.
	Top: number,
	--- Six numbers for each part of a leg: height and depth of its upper end, the way to its lower end, its
	--- radius, and the column it belongs to. The first LegCount numbers are in use.
	Legs: { number },
	LegCount: number,
	--- How much of the legs' radius counts. Grows when they start to, so that they don't kick the cape.
	LegShare: number,
	--- Whether all columns are simulated.
	Wide: boolean,
	--- While passing from one number of columns to the other: where the outer points were shown, in the frame of
	--- their row, in the place of the middle one which way the row faced, and how much of all that is left.
	Offsets: { vector },
	OffsetShare: number,
	--- How fast the world last moved past the body, as far as the cape felt it.
	Passing: vector,
	--- Whether the next step is the first in a while. The cape then starts at rest beside the body, however fast
	--- that moves.
	Starts: boolean,
	--- Seconds without movement, and time for flutter.
	Quiet: number,
	Time: number,
	--- Seconds that it has been sinking down.
	Sinking: number,
	--- The frame of each row's middle point, written by Solver.Pose: position, right and up.
	Middles: { vector },
	Rights: { vector },
	Ups: { vector },
}

local Solver = {}

local function indexOf(row: number, column: number): number
	return (row - 1) * COLUMNS + column
end

--- A cape of which only the middle column is simulated. Widen is its width compared to that of Shape at the same
--- scale. It starts out along a line, given by the ends of equally long pieces from the top down, or hangs
--- straight down.
function Solver.New(scale: number, widen: number, phase: number, line: { vector }?): Cloth
	local ends = line or { create(0, -Shape.Height * scale, 0) }
	local cloth: Cloth = {
		Scale = scale,
		Widen = widen,
		Length = Shape.Height / ROWS * scale,
		Points = table.create(COUNT, vector.zero),
		Speeds = table.create(COUNT, vector.zero),
		Aside = table.create(COUNT, 0),
		Top = Shape.Rest(0, COLUMNS).x * scale * widen,
		Legs = {},
		LegCount = 0,
		LegShare = 1,
		Wide = false,
		Offsets = table.create(COUNT, vector.zero),
		OffsetShare = 0,
		Passing = vector.zero,
		Starts = true,
		Quiet = 0,
		Time = phase,
		Sinking = 0,
		Middles = table.create(ROWS, vector.zero),
		Rights = table.create(ROWS, create(1, 0, 0)),
		Ups = table.create(ROWS, create(0, 1, 0)),
	}
	for row = 1, ROWS do
		local along = row * #ends / ROWS
		local piece = min(math.floor(along), #ends - 1)
		local from = if piece > 0 then ends[piece] else vector.zero
		local middle = from + (ends[piece + 1] - from) * (along - piece)
		for column = 1, COLUMNS do
			local index = indexOf(row, column)
			local rest = Shape.Rest(row, column)
			cloth.Aside[index] = rest.x * scale * widen
			cloth.Points[index] = middle + create(rest.x * scale * widen, 0, 0)
		end
	end
	return cloth
end

--- Where an outer point is compared to the middle of its row, in the frame of that row. Pose comes first.
function Solver.Outer(cloth: Cloth, row: number, column: number): vector
	local index = indexOf(row, column)
	local outer = create(cloth.Aside[index], 0, 0)
	if cloth.Wide then
		local away = cloth.Points[index] - cloth.Middles[row]
		local right, up = cloth.Rights[row], cloth.Ups[row]
		outer = create(dot(away, right), dot(away, up), dot(away, cross(right, up)))
	end
	return if cloth.OffsetShare > 0 then outer + (cloth.Offsets[index] - outer) * cloth.OffsetShare else outer
end

--- Changes how many columns are simulated without anything moving. Solver.Pose has to have run before.
function Solver.SetWide(cloth: Cloth, isWide: boolean)
	if cloth.Wide == isWide then
		return
	end
	for row = 1, ROWS do
		local right, up = cloth.Rights[row], cloth.Ups[row]
		for column = 1, COLUMNS do
			local index = indexOf(row, column)
			if column == MIDDLE then
				-- The way the row faces has to turn slowly as well.
				cloth.Offsets[index] = right
				continue
			end
			local outer = Solver.Outer(cloth, row, column)
			if isWide then
				cloth.Points[index] = cloth.Middles[row]
					+ right * outer.x
					+ up * outer.y
					+ cross(right, up) * outer.z
				cloth.Speeds[index] = cloth.Speeds[indexOf(row, MIDDLE)]
			end
			-- A cape that swings aside is slanted with one column and not with three.
			cloth.Offsets[index] = outer
		end
	end
	cloth.Wide = isWide
	cloth.OffsetShare = 1
end

--- Whether it is still passing from one number of columns to the other.
function Solver.IsBlending(cloth: Cloth): boolean
	return cloth.OffsetShare > 0
end

--- How far back the legs reach at a height, for a column. Legs are as wide as the column's part of the cape,
--- so that the cloth between two points can't be cut by them either.
local function behindLegs(cloth: Cloth, column: number, y: number): number
	local legs, share = cloth.Legs, cloth.LegShare
	local result = 0
	for at = 1, cloth.LegCount, 6 do
		local side = legs[at + 5]
		if side == column or column == MIDDLE then
			local topY, topZ, downY, downZ = legs[at], legs[at + 1], legs[at + 2], legs[at + 3]
			local radius = legs[at + 4]
			local length = sqrt(downY * downY + downZ * downZ)
			local z = -math.huge
			local along = -1
			if downY < -0.05 * length then
				-- The straight back of the leg.
				local outY, outZ = downZ / length * radius, -downY / length * radius
				along = (y - topY - outY) / downY
				z = topZ + downZ * along + outZ
			elseif downZ > 0 then
				along = 2
			end
			if along < 0 or along > 1 then
				-- One of its round ends, or nothing at this height.
				local endY = if along > 1 then topY + downY else topY
				local endZ = if along > 1 then topZ + downZ else topZ
				local above = y - endY
				local square = radius * radius - above * above
				z = if square > 0 then endZ + sqrt(square) else -math.huge
			end
			result = max(result, z)
		end
	end
	-- A leg that starts to count comes out of the back slowly.
	return if result > 0 then result * share + GAP * cloth.Scale else 0
end

--- Puts a point back to where its string allows it, the closest to where it wants to be.
local function place(cloth: Cloth, column: number, parent: vector, wish: vector): vector
	local length = cloth.Length
	local way = wish - parent
	local far = magnitude(way)
	way = if far > 1e-4 then way / far else create(0, -1, 0)
	local x, y, z = clamp(way.x, -ASIDE, ASIDE), way.y, way.z
	local least = -parent.z / length
	if y > LIFT then
		y = LIFT
		z = sqrt(1 - x * x - y * y)
	elseif x ~= way.x or z < least then
		z = clamp(z, least, sqrt(1 - x * x))
		y = -sqrt(max(1 - x * x - z * z, 0))
	end
	if cloth.LegCount > 0 then
		for _ = 1, 4 do
			local need = (behindLegs(cloth, column, parent.y + y * length) - parent.z) / length
			if z >= need - 1e-3 then
				break
			end
			z = min(need, sqrt(1 - x * x))
			y = -sqrt(max(1 - x * x - z * z, 0))
		end
	end
	return parent + create(x, y, z) * length
end

--- Keeps an outer point beside the middle one of its row, on its own side.
local function beside(wish: vector, middle: vector, want: number, side: number): vector
	local away = wish - middle
	local far = magnitude(away)
	if far > 1e-4 then
		wish -= away * ((far - want) / far * 0.8)
	end
	return if (wish.x - middle.x) * side < want * 0.6
		then create(middle.x + side * want * 0.6, wish.y, wish.z)
		else wish
end

--- One step. A place in the world at p is at shift + p turned by the axes x, y and z afterwards.
local function step(
	cloth: Cloth,
	seconds: number,
	shift: vector,
	x: vector,
	y: vector,
	z: vector,
	wind: vector,
	up: vector
)
	local points, speeds, aside = cloth.Points, cloth.Speeds, cloth.Aside
	local isWide = cloth.Wide
	local loss = DRAG * seconds
	local blow = magnitude(wind + shift / seconds)
	-- Standing still beside the body is a speed of -shift / seconds through the air.
	local rub = FRICTION * seconds
	local keep = 1 - loss - rub
	local fall = up * (-GRAVITY * seconds)
		+ wind * loss
		+ create(0, 0, (FULLNESS + BILLOW * blow) * seconds)
		- shift * FRICTION
	local flutter = blow * FLUTTER * loss
	local wave = cloth.Time * FLUTTER_SPEED
	local stiffness = STIFFNESS * seconds * 60
	local top = cloth.Top

	local above, before = vector.zero, vector.zero
	for middle = MIDDLE, COUNT, COLUMNS do
		-- Where each point is after the body has moved on, and where it goes if nothing holds it.
		local p, v = points[middle], speeds[middle]
		local start = shift + x * p.x + y * p.y + z * p.z
		local push = fall
		if flutter > 0.001 then
			push += create(sin(wave * 0.37 + 2) * 0.4, 0, sin(wave)) * flutter
		end
		wave -= FLUTTER_LAG
		v = (x * v.x + y * v.y + z * v.z) * keep + push
		local wish = start + v * seconds
		if middle > COLUMNS then
			-- Bends a little less than a chain would.
			wish += (above + (above - before) - wish) * stiffness
		end
		local now = place(cloth, MIDDLE, above, wish)
		points[middle] = now
		v = (now - start) / seconds
		local fast = magnitude(v)
		speeds[middle] = if fast > FASTEST then v * (FASTEST / fast) else v

		if isWide then
			for side = -1, 1, 2 do
				local index = middle + side
				p, v = points[index], speeds[index]
				start = shift + x * p.x + y * p.y + z * p.z
				local own = fall
				if flutter > 0.001 then
					local late = wave + FLUTTER_LAG - side * 0.8
					own += create(sin(late * 0.37 + 2) * 0.4, 0, sin(late)) * flutter
				end
				v = (x * v.x + y * v.y + z * v.z) * keep + own
				wish = beside(start + v * seconds, now, aside[middle + 1], side)
				local parent = if middle > COLUMNS then points[index - COLUMNS] else create(side * top, 0, 0)
				p = place(cloth, MIDDLE + side, parent, wish)
				points[index] = p
				v = (p - start) / seconds
				fast = magnitude(v)
				speeds[index] = if fast > FASTEST then v * (FASTEST / fast) else v
			end
		end
		before, above = above, now
	end
	cloth.Time += seconds
end

--- Moves a cape on by some time. Shift and turn say how the body moved: something that stands still in the
--- world was at p in the space of the cape and is now at shift + p turned around the axis turn by as many
--- radians as it is long. Wind and up are directions in that space, wind in studs per second.
function Solver.Advance(cloth: Cloth, seconds: number, shift: vector, turn: vector, wind: vector, up: vector)
	local used = min(seconds, LONGEST)
	local steps = max(math.ceil(used / LONGEST_STEP - 0.01), 1)
	local each = used / steps
	local far, angle = magnitude(shift), magnitude(turn)
	local move = vector.zero
	if far > 1e-6 then
		move = shift * (FELT * (1 - exp(-far / seconds / FELT)) * each / far)
	end
	local x, y, z = create(1, 0, 0), create(0, 1, 0), create(0, 0, 1)
	if angle > 1e-6 then
		local axis = turn / angle
		angle *= SPIN * each / seconds
		local cosine, sine = math.cos(angle), sin(angle)
		x = x * cosine + cross(axis, x) * sine + axis * (axis.x * (1 - cosine))
		y = y * cosine + cross(axis, y) * sine + axis * (axis.y * (1 - cosine))
		z = z * cosine + cross(axis, z) * sine + axis * (axis.z * (1 - cosine))
	end
	local passing = move / each
	if cloth.Starts then
		cloth.Starts = false
		cloth.Passing = passing
		for index, p in cloth.Points do
			cloth.Speeds[index] = (p - move - x * p.x - y * p.y - z * p.z) / each
		end
	end
	local last = cloth.Passing
	local carried = (x * last.x + y * last.y + z * last.z - passing) * CARRY
	cloth.Passing = passing
	if magnitude(carried) > 1e-3 then
		local speeds = cloth.Speeds
		for index = 1, COUNT do
			speeds[index] += carried
		end
	end
	for _ = 1, steps do
		step(cloth, each, move, x, y, z, wind, up)
	end
	cloth.Sinking = 0
	cloth.LegShare = min(cloth.LegShare + used / BLEND, 1)
	cloth.OffsetShare = max(cloth.OffsetShare - used / BLEND, 0)

	-- How fast the cape still moves compared to the body.
	local fastest = magnitude(turn) / seconds * cloth.Length
	for middle = MIDDLE, COUNT, COLUMNS do
		fastest = max(fastest, magnitude(cloth.Speeds[middle] + passing))
	end
	if cloth.Wide then
		fastest = max(
			fastest,
			magnitude(cloth.Speeds[COUNT] + passing),
			magnitude(cloth.Speeds[COUNT - 2] + passing)
		)
	end
	cloth.Quiet = if fastest < ASLEEP * cloth.Scale then cloth.Quiet + seconds else 0
end

--- Whether nothing has moved for a while, so that the cape can be left alone until the body moves.
function Solver.IsAsleep(cloth: Cloth): boolean
	return cloth.Quiet > SLEEP_AFTER and cloth.OffsetShare == 0
end

--- Lets the cape sink down instead of simulating it, for one that is about to stop. Only the middle column
--- does, and carries the others. Legs don't count then. Returns whether it hangs. Solver.Pose has to have run
--- before.
function Solver.Settle(cloth: Cloth, seconds: number): boolean
	Solver.SetWide(cloth, false)
	-- Many capes may stop at once when there is less detail, so none of them may drop.
	cloth.Sinking += seconds
	local share = 1 - exp(-seconds * SINK * min(cloth.Sinking / SINK_EASE, 1))
	local down = create(0, -math.cos(LEAN), sin(LEAN)) * cloth.Length
	local above = vector.zero
	local furthest = 0
	cloth.LegCount = 0
	for row = 1, ROWS do
		local index = indexOf(row, MIDDLE)
		local rest = down * row
		local now = place(cloth, MIDDLE, above, cloth.Points[index] + (rest - cloth.Points[index]) * share)
		furthest = max(furthest, magnitude(now - rest))
		cloth.Points[index] = now
		cloth.Speeds[index] = vector.zero
		above = now
	end
	cloth.OffsetShare = max(cloth.OffsetShare - seconds / BLEND, 0)
	return cloth.OffsetShare == 0 and furthest < 0.05 * cloth.Scale
end

--- Works out the frame of the middle of every row.
function Solver.Pose(cloth: Cloth)
	local points = cloth.Points
	local above = vector.zero
	for row = 1, ROWS do
		local index = indexOf(row, MIDDLE)
		local point = points[index]
		local below = if row < ROWS then points[index + COLUMNS] else point + (point - above)
		local up = normalize(above - below)
		local side = create(1, 0, 0)
		if cloth.Wide then
			side = normalize(points[index + 1] - points[index - 1])
		end
		if cloth.OffsetShare > 0 then
			side += (cloth.Offsets[index] - side) * cloth.OffsetShare
		end
		cloth.Middles[row], cloth.Ups[row] = point, up
		cloth.Rights[row] = normalize(side - up * dot(side, up))
		above = point
	end
end

return Solver
