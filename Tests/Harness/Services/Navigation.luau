--!nocheck
--[[
	PathfindingService: finds ways over the solid parts of the workspace, as they are at that moment.

	It isn't Roblox's: the ground is looked at every 2 studs, and ways are straightened and get a waypoint every few studs
	afterwards. What it keeps from the real one is what code has to deal with: agents have a size, so narrow gaps are closed for
	them and they keep a stud from edges; steps up to 2.2 studs are walked, higher ones and gaps need a jump, trusses are labeled
	"Climb"; Costs count for materials and the labels of modifiers; characters aren't in the way, doors are; the answer takes
	time; and there may be no way.

	world.failing["Path.ComputeAsync"] = true lets every request fail, and world.paths counts them. Path.Blocked never fires.
]]
local Api = require("../Api")
local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local World = require("../World")

local Enum, Vector3 = Datatypes.Enum, Datatypes.Vector3
local read = Instances.read
local Walk, Jump = Enum.PathWaypointAction.Walk, Enum.PathWaypointAction.Jump

--- Studs between places that are looked at, that can be stepped up, jumped up, dropped, and jumped over.
local CELL, STEP, HIGH, DROP, FAR = 2, 2.2, 7, 16, 10
local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
--- Places after which it gives up, as Roblox does.
local MOST_NODES = 20000
--- Parts are sorted into squares of this size.
local BUCKET = 16

------------------------------------------------------------------------------------- the map

local function boxOf(record)
	local cframe, half = read(record, "CFrame"), read(record, "Size") / 2
	local x, y, z = cframe.XVector, cframe.YVector, cframe.ZVector
	local center = cframe.Position
	return {
		cx = center.X,
		cy = center.Y,
		cz = center.Z,
		axes = { { x.X, x.Y, x.Z, half.X }, { y.X, y.Y, y.Z, half.Y }, { z.X, z.Y, z.Z, half.Z } },
		reachX = math.abs(x.X) * half.X + math.abs(y.X) * half.Y + math.abs(z.X) * half.Z,
		reachZ = math.abs(x.Z) * half.X + math.abs(y.Z) * half.Y + math.abs(z.Z) * half.Z,
		reachY = math.abs(x.Y) * half.X + math.abs(y.Y) * half.Y + math.abs(z.Y) * half.Z,
		material = read(record, "Material").Name,
		isTruss = record.class.name == "TrussPart",
	}
end

--- Where a vertical line goes through a box: bottom, top and how flat the top is there. Nothing when it misses.
local function pierce(box, x, z)
	local dx, dz = x - box.cx, z - box.cz
	if math.abs(dx) > box.reachX or math.abs(dz) > box.reachZ then
		return nil
	end
	local low, high, flat = -math.huge, math.huge, 1
	for _, axis in box.axes do
		local start, slope, half = dx * axis[1] + dz * axis[3], axis[2], axis[4]
		if math.abs(slope) < 1e-6 then
			if math.abs(start) > half then
				return nil
			end
		else
			local a, b = (-half - start) / slope, (half - start) / slope
			if a > b then
				a, b = b, a
			end
			low = math.max(low, a)
			if b < high then
				high, flat = b, math.abs(slope)
			end
		end
	end
	if low >= high then
		return nil
	end
	return box.cy + low, box.cy + high, flat
end

--- Whether a part belongs to a character, which are in nobody's way.
local function isBody(record)
	local parent = record.parent
	while parent do
		if Instances.childOfClass(parent, "Humanoid") then
			return true
		end
		parent = parent.parent
	end
	return false
end

--- The solid parts of now, or the same as before when nothing has changed.
local function survey(world)
	local solids, marks, areas = {}, {}, {}
	Instances.descend(world:serviceRecord("Workspace"), function(record)
		if Api.isA(record.class, "BasePart") and record.class.name ~= "Terrain" then
			local modifier = Instances.childOfClass(record, "PathfindingModifier")
			if modifier then
				table.insert(areas, { part = record, modifier = modifier })
			end
			if read(record, "CanCollide") and not isBody(record) then
				table.insert(solids, record)
			end
		end
	end, nil)
	for index, record in solids do
		marks[index * 2 - 1], marks[index * 2] = read(record, "CFrame"), read(record, "Size")
	end
	for _, area in areas do
		table.insert(marks, read(area.part, "CFrame"))
		table.insert(marks, `{read(area.modifier, "Label")}{read(area.modifier, "PassThrough")}`)
	end
	local old = world.navigation
	if old and #old.marks == #marks then
		local isSame = true
		for index, mark in marks do
			if old.marks[index] ~= mark then
				isSame = false
				break
			end
		end
		if isSame then
			return old
		end
	end

	local map = { marks = marks, buckets = {}, trusses = {}, areas = {}, columns = {}, nodes = {} }
	for _, area in areas do
		local box = boxOf(area.part)
		box.label = read(area.modifier, "Label")
		box.passes = read(area.modifier, "PassThrough")
		table.insert(map.areas, box)
	end
	for _, record in solids do
		local box = boxOf(record)
		local passes = false
		for _, area in map.areas do
			local low, high = pierce(area, box.cx, box.cz)
			passes = passes or (area.passes and low ~= nil and box.cy >= low and box.cy <= high)
		end
		if passes then
			continue
		elseif box.isTruss then
			table.insert(map.trusses, box)
		end
		for x = (box.cx - box.reachX) // BUCKET, (box.cx + box.reachX) // BUCKET do
			for z = (box.cz - box.reachZ) // BUCKET, (box.cz + box.reachZ) // BUCKET do
				local key = x * 65536 + z
				map.buckets[key] = map.buckets[key] or {}
				table.insert(map.buckets[key], box)
			end
		end
	end
	world.navigation = map
	return map
end

--- What is over and below a place: { bottom, top, flatness, box } for every solid part there.
local function columnAt(map, x, z)
	local key = x * 65536 + z
	local column = map.columns[key]
	if not column then
		column = {}
		for _, box in map.buckets[(x // BUCKET) * 65536 + z // BUCKET] or {} do
			local bottom, top, flat = pierce(box, x + 0.01, z + 0.01)
			if bottom then
				table.insert(column, { bottom, top, flat, box })
			end
		end
		map.columns[key] = column
	end
	return column
end

--- What it costs to stand somewhere, which is infinite where an agent mustn't.
local function costAt(map, agent, x, y, z, material)
	local cost = agent.Costs[material] or 1
	for _, area in map.areas do
		if area.label ~= "" and agent.Costs[area.label] then
			local low, high = pierce(area, x, z)
			if low and y + 1 >= low and y <= high then
				cost = math.max(cost, agent.Costs[area.label])
			end
		end
	end
	return cost
end

--- The heights at which an agent can stand at a place, with their costs.
local function levelsAt(map, agent, x, z)
	local nodes = map.nodes[agent.Key]
	if not nodes then
		nodes = {}
		map.nodes[agent.Key] = nodes
	end
	local key = x * 65536 + z
	local levels = nodes[key]
	if levels then
		return levels
	end
	levels = {}
	for _, ground in columnAt(map, x, z) do
		local y = ground[2]
		local isFree = ground[3] > 0.65
		for dx = -agent.Radius, agent.Radius do
			for dz = -agent.Radius, agent.Radius do
				if not isFree or dx * dx + dz * dz > agent.Radius * agent.Radius then
					continue
				end
				local steps = STEP + math.max(math.abs(dx), math.abs(dz)) * 0.8
				for _, other in columnAt(map, x + dx, z + dz) do
					local over = if dx == 0 and dz == 0 then 0.05 else steps
					if other ~= ground and other[2] > y + over and other[1] < y + agent.Height then
						isFree = false
						break
					end
				end
			end
		end
		-- Agents keep off edges that they could fall from. A crack between two parts is no edge.
		for _, side in SIDES do
			local holds = false
			for studs = 1, if isFree then 2 else 0 do
				for _, other in columnAt(map, x + side[1] * studs, z + side[2] * studs) do
					holds = holds or (other[2] >= y - STEP and other[1] < y + agent.Height)
				end
			end
			isFree = isFree and holds
		end
		if isFree then
			local cost = costAt(map, agent, x, y, z, ground[4].material)
			if cost < math.huge then
				table.insert(levels, { x = x, y = y, z = z, cost = cost, key = `{x},{y},{z}` })
			end
		end
	end
	nodes[key] = levels
	return levels
end

------------------------------------------------------------------------------------- finding a way

local AROUND = {}
for x = -1, 1 do
	for z = -1, 1 do
		if x ~= 0 or z ~= 0 then
			table.insert(AROUND, { x, z, math.sqrt(x * x + z * z) })
		end
	end
end

local function nearest(map, agent, point, most)
	local best, distance = nil, math.huge
	local x, z = math.round(point.X / CELL) * CELL, math.round(point.Z / CELL) * CELL
	for dx = -2, 2 do
		for dz = -2, 2 do
			for _, level in levelsAt(map, agent, x + dx * CELL, z + dz * CELL) do
				local up = level.y - point.Y
				local away = math.sqrt((level.x - point.X) ^ 2 + (level.z - point.Z) ^ 2) + math.abs(up) * 0.5
				if up < 1.5 and up > -most and away < distance and away < 4 + most * 0.5 then
					best, distance = level, away
				end
			end
		end
	end
	return best
end

--- Whether the head has room to get from one height to another over a place.
local function isOpen(map, x, z, low, high)
	for _, solid in columnAt(map, x, z) do
		if solid[2] > low and solid[1] < high then
			return false
		end
	end
	return true
end

--- Calls back with every place that can be reached from one, what that costs, and how.
local function eachNext(map, agent, node, visit)
	for _, way in AROUND do
		local x, z, length = node.x + way[1] * CELL, node.z + way[2] * CELL, way[3] * CELL
		local found = false
		for _, level in levelsAt(map, agent, x, z) do
			local rise = level.y - node.y
			if math.abs(rise) <= STEP then
				found = true
				visit(level, length * level.cost, "walk")
			elseif rise > 0 and rise <= HIGH and agent.CanJump then
				if isOpen(map, node.x, node.z, node.y + 0.1, level.y + agent.Height) then
					visit(level, length * level.cost + 12, "jump")
				end
			elseif rise < 0 and rise >= -DROP then
				if isOpen(map, x, z, level.y + 0.1, node.y + agent.Height) then
					visit(level, length * level.cost + 4, "walk")
				end
			end
		end
		if not found and agent.CanJump then
			-- Over a gap, straight ahead.
			for studs = 2, FAR / CELL do
				local isOver = false
				for _, level in
					levelsAt(map, agent, node.x + way[1] * CELL * studs, node.z + way[2] * CELL * studs)
				do
					if math.abs(level.y - node.y) <= 3 and length * studs <= FAR + 0.1 then
						local free = true
						local higher = math.max(node.y, level.y)
						-- At every stud, or walls would be missed. What an agent mustn't enter can't be jumped through either.
						for step = 1, studs * CELL - 1 do
							local x, z = node.x + way[1] * step, node.z + way[2] * step
							free = free
								and isOpen(map, x, z, higher + 0.1, higher + agent.Height)
								and costAt(map, agent, x, node.y, z, "") < math.huge
						end
						if free then
							visit(level, length * studs * level.cost + 12, "jump")
						end
						isOver = true
					end
				end
				if isOver then
					break
				end
			end
		end
	end
	if agent.CanClimb then
		for _, truss in map.trusses do
			local bottom, top = truss.cy - truss.reachY, truss.cy + truss.reachY
			local away = math.max(
				math.abs(node.x - truss.cx) - truss.reachX,
				math.abs(node.z - truss.cz) - truss.reachZ
			)
			local isBelow, isAbove = math.abs(node.y - bottom) < 3, math.abs(node.y - top) < 3
			if away > 3.1 or not (isBelow or isAbove) then
				continue
			end
			local to = if isBelow then top else bottom
			local reach = math.ceil((math.max(truss.reachX, truss.reachZ) + 3) / CELL) * CELL
			local x0, z0 = math.round(truss.cx / CELL) * CELL, math.round(truss.cz / CELL) * CELL
			for x = x0 - reach, x0 + reach, CELL do
				for z = z0 - reach, z0 + reach, CELL do
					for _, level in levelsAt(map, agent, x, z) do
						if math.abs(level.y - to) < 3 then
							visit(level, math.abs(top - bottom) + 4, "climb")
						end
					end
				end
			end
		end
	end
end

--- A list of { node, how } from the first to the last place, or nothing.
local function search(map, agent, from, to)
	local cost, came, how, closed = { [from.key] = 0 }, {}, {}, {}
	local heap, count = { { 0, from } }, 1
	local function push(value, node)
		count += 1
		local index = count
		while index > 1 and heap[index // 2][1] > value do
			heap[index] = heap[index // 2]
			index //= 2
		end
		heap[index] = { value, node }
	end
	local function pop()
		local first, last = heap[1], heap[count]
		heap[count] = nil
		count -= 1
		if count > 0 then
			local index = 1
			while index * 2 <= count do
				local child = index * 2
				if child < count and heap[child + 1][1] < heap[child][1] then
					child += 1
				end
				if heap[child][1] >= last[1] then
					break
				end
				heap[index] = heap[child]
				index = child
			end
			heap[index] = last
		end
		return first[2]
	end
	local seen = 0
	while count > 0 do
		local node = pop()
		if closed[node.key] then
			continue
		end
		closed[node.key] = true
		seen += 1
		if node == to then
			local list = {}
			local at = to
			while at do
				table.insert(list, 1, { node = at, how = how[at.key] or "walk" })
				at = came[at.key]
			end
			return list
		elseif seen > MOST_NODES then
			return nil
		end
		eachNext(map, agent, node, function(level, extra, kind)
			local total = cost[node.key] + extra
			if not closed[level.key] and total < (cost[level.key] or math.huge) then
				cost[level.key], came[level.key], how[level.key] = total, node, kind
				local left = math.sqrt((level.x - to.x) ^ 2 + (level.z - to.z) ^ 2)
				push(total + left, level)
			end
		end)
	end
	return nil
end

--- Whether one can walk straight from one place to another, everywhere at the usual cost.
local function isStraight(map, agent, a, b)
	local dx, dz = b.x - a.x, b.z - a.z
	local count = math.ceil(math.sqrt(dx * dx + dz * dz))
	local y = a.y
	for index = 1, count do
		local x, z = math.round(a.x + dx * index / count), math.round(a.z + dz * index / count)
		local on = nil
		for _, level in levelsAt(map, agent, x, z) do
			if math.abs(level.y - y) <= STEP * 0.75 and level.cost <= math.max(a.cost, b.cost) then
				on = level
			end
		end
		if not on then
			return false
		end
		y = on.y
	end
	return math.abs(y - b.y) < 0.5
end

local function waypointsOf(map, agent, list, goal)
	local result = {}
	local function add(position, action, label)
		table.insert(result, Datatypes.PathWaypoint.new(position, action, label))
	end
	local function place(node)
		return Vector3.new(node.x, node.y, node.z)
	end
	add(place(list[1].node), Walk)
	local index = 1
	while index < #list do
		local here = list[index].node
		local next = list[index + 1]
		if next.how == "jump" then
			add(place(next.node), Jump)
			index += 1
		elseif next.how == "climb" then
			local up = next.node.y
			local side = if up > here.y then here else next.node
			local foot = Vector3.new(side.x, here.y, side.z)
			add(foot, Walk, "Climb")
			add(Vector3.new(side.x, up, side.z), Walk, "Climb")
			add(place(next.node), Walk)
			index += 1
		else
			local far = index + 1
			while
				far < #list
				and far < index + 24
				and list[far + 1].how == "walk"
				and isStraight(map, agent, here, list[far + 1].node)
			do
				far += 1
			end
			local to = list[far].node
			local count = 1
			if agent.Spacing < math.huge then
				count = math.max(
					math.ceil(math.sqrt((to.x - here.x) ^ 2 + (to.z - here.z) ^ 2) / agent.Spacing),
					1
				)
			end
			for step = 1, count do
				local share = step / count
				local x, z = here.x + (to.x - here.x) * share, here.z + (to.z - here.z) * share
				local y = here.y + (to.y - here.y) * share
				-- On the ground, not on the line between both ends.
				for _, level in levelsAt(map, agent, math.round(x), math.round(z)) do
					if step < count and math.abs(level.y - y) < 6 then
						y = level.y
					end
				end
				add(Vector3.new(x, y, z), Walk)
			end
			index = far
		end
	end
	local last = result[#result]
	if
		(last.Position - goal).Magnitude < CELL * 1.5
		and #result > 1
		and math.abs(last.Position.Y - goal.Y) < 1
	then
		result[#result] = Datatypes.PathWaypoint.new(goal, last.Action, last.Label)
	end
	return result
end

------------------------------------------------------------------------------------- the service

local DEFAULTS = {
	AgentRadius = 2,
	AgentHeight = 5,
	AgentCanJump = true,
	AgentCanClimb = false,
	WaypointSpacing = 4,
	Costs = {},
}

Instances.define("methods", "PathfindingService", {
	CreatePath = function(_, world, parameters)
		local given = table.clone(DEFAULTS)
		for name, value in parameters or {} do
			if DEFAULTS[name] == nil then
				Context.throw(`Unknown agent parameter {name}`)
			elseif type(value) ~= type(DEFAULTS[name]) then
				Context.throw(`{name} has to be a {type(DEFAULTS[name])}`)
			end
			given[name] = value
		end
		local costs = {}
		for name, cost in given.Costs do
			assert(type(name) == "string" and type(cost) == "number", "Costs has numbers by name")
			table.insert(costs, `{name}={cost}`)
		end
		table.sort(costs)
		local record = Instances.create(world, "Path")
		record.agent = {
			Radius = math.max(math.round(given.AgentRadius), 1),
			Height = given.AgentHeight,
			CanJump = given.AgentCanJump,
			CanClimb = given.AgentCanClimb,
			Spacing = given.WaypointSpacing,
			Costs = given.Costs,
			Key = `{given.AgentRadius},{given.AgentHeight},{table.concat(costs, ",")}`,
		}
		record.props.Status = Enum.PathStatus.NoPath
		record.waypoints = {}
		return record.proxy
	end,
})
Instances.define("methods", "Path", {
	ComputeAsync = function(record, world, start, finish)
		world.paths += 1
		record.waypoints = {}
		record.props.Status = Enum.PathStatus.NoPath
		world:async("Path.ComputeAsync")
		if (finish - start).Magnitude > 3000 then
			return
		end
		local map = survey(world)
		local from = nearest(map, record.agent, start, 8)
		local to = nearest(map, record.agent, finish, 4)
		local list = if from and to then search(map, record.agent, from, to) else nil
		if list then
			record.waypoints = waypointsOf(map, record.agent, list, finish)
			record.props.Status = Enum.PathStatus.Success
		end
	end,
	GetWaypoints = function(record)
		return table.clone(record.waypoints)
	end,
})

World.extend({
	setup = function(world)
		world.paths = 0
	end,
})

return nil
