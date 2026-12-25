--!strict
--[[
	Where zombies climb on each other to get to somebody who stands where no way leads. The heap leans against whatever that is:
	broad at the bottom, and as high as it takes for the next ones to get over the edge.

		local heap = Heap.Find(feet, 60)       -- for somebody whose feet are there, with 60 zombies around
		local index = Heap.Claim(heap, bot)    -- a place in it, from the bottom up, or nil when it is full
		Heap.Release(heap, bot)

	Knows nothing about what zombies want. Places are those of the middle of a body.
]]

local Server = script.Parent.Parent.Parent.Parent
local Places = require(Server.Services.Bots.Places)
local Rays = require(Server.Services.Bots.Rays)

export type Heap = {
	--- Whom it is for stood there when it was found.
	At: Vector3,
	--- On the ground right below the edge, and next to the edge up there, both for feet.
	Base: Vector3,
	Top: Vector3,
	--- Away from the wall, and along it.
	Out: Vector3,
	Side: Vector3,
	Height: number,
	--- Where they begin to climb, on the ground.
	Foot: Vector3,
	--- From the feet of the heap: how far out from the wall, how far along it and how high each one lies.
	Slots: { Vector3 },
	--- Who has each of them, and how many do.
	Taken: { [number]: any },
	Count: number,
	--- When it was found.
	Since: number,
}

--- Studs that one lies over the one below, that rows are apart, and those next to each other.
local LAYER, ROW, WIDE = 2.1, 1.7, 2.3
--- Studs that one on top gets up by itself.
local REACH = 4
--- Studs from an edge down that can be climbed like that, and those that one simply jumps.
local HIGHEST, LEAST = 30, 2.4
--- Ways and studs in which the edge is looked for around somebody.
local WAYS, OUTS = 12, { 2.5, 4.5, 7, 10.5, 15 }
--- The share of all zombies that may be in it, and the most.
local SHARE, MOST = 0.6, 110
--- Studs from the wall to the middle of the lowest row.
local FIRST = 1.1

local Heap = {}

--- Which places a heap has that is so many layers high, for so many zombies: as broad and as deep as there are enough for.
local function plan(layers: number, count: number): { Vector3 }
	local best: { Vector3 } = {}
	for width = 1, 5 do
		for _, deep in { 0.1, 0.34, 0.6, 1 } do
			local slots: { Vector3 } = {}
			for layer = 0, layers - 1 do
				local left = layers - layer
				local rows = math.max(math.ceil(left * deep), 1)
				local across = math.max(width - layer // 2, 1)
				for row = 0, rows - 1 do
					for index = 1, across do
						-- Nobody lies in a straight line, and each layer lies in the gaps of the one below.
						local side = (index - (across + 1) / 2) * WIDE + ((layer + row) % 2 - 0.5) * 0.8
						table.insert(slots, Vector3.new(row * ROW, layer * LAYER, side))
					end
				end
			end
			if #slots <= math.max(count, layers) and #slots > #best then
				best = slots
			end
		end
	end
	return best
end

--- Looks for the nearest edge around somebody that zombies could climb up to, or nil. It takes a hundred rays or so. The second result
--- is whether there were enough of them to find out.
function Heap.Find(feet: Vector3, count: number): (Heap?, boolean)
	local best: { Score: number, Way: Vector3, Out: number, Ground: Vector3 }? = nil
	local chest = feet + Vector3.new(0, 2.6, 0)
	for index = 1, WAYS do
		if not Rays.HasAny(#OUTS + 1) then
			return nil, false
		end
		local angle = index / WAYS * 2 * math.pi
		local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local wall = Rays.Cast(chest, way * OUTS[#OUTS])
		for _, out in OUTS do
			if wall and out > wall.Distance then
				break
			end
			local ground = Places.Below(chest + way * out, 2.6 + HIGHEST)
			local drop = if ground then feet.Y - ground.Position.Y else 0
			if ground and drop > LEAST then
				-- Near is better than low: it is where they can be reached.
				local score = out + drop * 0.4
				if not Places.IsBad(ground) and (not best or score < best.Score) then
					best = { Score = score, Way = way, Out = out, Ground = ground.Position }
				end
				break
			end
		end
	end
	if not best then
		return nil, true
	end
	local way, base = best.Way, best.Ground
	-- The edge is somewhere before that. From below, what hangs over or the wall says where.
	local middle = base + Vector3.new(0, 1.2, 0)
	local wall = Rays.Cast(middle, -way * (best.Out + 1))
	if wall then
		base = Vector3.new(wall.Position.X, base.Y, wall.Position.Z) + way * FIRST
	end
	local out = ((base - feet) * Vector3.new(1, 0, 1)):Dot(way)
	local top = feet + way * math.max(out - FIRST - 1.6, 0)
	local height = top.Y - base.Y
	local layers = math.max(math.ceil((height - REACH) / LAYER), 1)
	local slots = plan(layers, math.min(count * SHARE, MOST) // 1)
	local deepest = 0
	for _, slot in slots do
		deepest = math.max(deepest, slot.X)
	end
	-- Something can be in the way behind it.
	local blocked = Rays.Cast(middle, way * (deepest + 5))
	if blocked then
		deepest = math.max(blocked.Distance - 2, 0)
		for index = #slots, 1, -1 do
			if slots[index].X > deepest then
				table.remove(slots, index)
			end
		end
	end
	return {
		At = feet,
		Base = base,
		Top = top,
		Out = way,
		Side = Vector3.new(-way.Z, 0, way.X),
		Height = height,
		Foot = base + way * (deepest + 2),
		Slots = slots,
		Taken = {},
		Count = 0,
		Since = os.clock(),
	},
		true
end

--- Where the middle of a body is that lies in one of the places.
function Heap.PlaceOf(heap: Heap, index: number, foot: number): Vector3
	local slot = heap.Slots[index]
	return heap.Base + heap.Out * slot.X + heap.Side * slot.Z + Vector3.new(0, slot.Y + foot * 0.8, 0)
end

--- Over the edge, where the middle of a body goes up to first and then stands.
function Heap.EdgeOf(heap: Heap, foot: number): (Vector3, Vector3)
	return Vector3.new(heap.Base.X, heap.Top.Y + foot, heap.Base.Z), heap.Top + Vector3.new(0, foot, 0)
end

--- Whether a place in it is as high as any that is taken, so that whoever has it is the next to get over the edge.
function Heap.IsOnTop(heap: Heap, index: number): boolean
	for other in heap.Taken do
		if heap.Slots[other].Y > heap.Slots[index].Y + 0.1 then
			return false
		end
	end
	return true
end

--- Takes the lowest place that is free for somebody. Nil when there is none.
function Heap.Claim(heap: Heap, who: any): number?
	for index = 1, #heap.Slots do
		if not heap.Taken[index] then
			heap.Taken[index] = who
			heap.Count += 1
			return index
		end
	end
	return nil
end

--- Gives back whatever place somebody has. Those above don't fall for that, since the next one fills it.
function Heap.Release(heap: Heap, who: any)
	for index, other in heap.Taken do
		if other == who then
			heap.Taken[index] = nil
			heap.Count -= 1
		end
	end
end

return Heap
