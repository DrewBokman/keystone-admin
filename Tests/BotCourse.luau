--!nocheck
--[[
	A course for many bots that follow somebody, with ways as Roblox gives them: from corner to corner, two studs off whatever is in
	the way. They come from a graph of those corners here and cost next to nothing, so a thousand bots can ask all the time.

		local course = BotCourse.new({
			walls = { { -30, -30, 30, 30 } },          -- solid from x, z to x, z, and high
			closed = { { 5, 0, 9, 60 } },              -- nothing is there, but ways don't lead over it, as at an edge
			gates = { corner = { 30, 30, 60, 60 } },   -- lines where the width of the group is measured
		})
		course.answer = function(request) return 0.1 end -- seconds that an answer takes, or "fail" or "none"
		course.start(60)
		course.lead({ { 0, 40 }, { 40, 40 } }, 16)
		course.result()

	Numbers from here say what bots do and nothing about what Roblox needs for it.
]]
local BotMap = require("./BotMap")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3

local BotCourse = {}

--- Studs that ways keep from walls, and that two bots shouldn't be nearer than.
local AGENT, NEAR = 2, 2
--- Studs that somebody has to go another way until that counts as turning around.
local TURNS = 1.5
local FLAT = Vector3.new(1, 0, 1)

local counted = 0
for _, name in { "Raycast", "Spherecast" } do
	local cast = Instances.methods.WorldRoot[name]
	Instances.methods.WorldRoot[name] = function(...)
		counted += 1
		return cast(...)
	end
end

------------------------------------------------------------------------------------- ways

--- Whether a line crosses a box, in x and z.
local function crosses(box, ax, az, bx, bz)
	local low, high = 0, 1
	for axis = 1, 2 do
		local from, to = if axis == 1 then ax else az, if axis == 1 then bx else bz
		local least, most = box[axis], box[axis + 2]
		local way = to - from
		if math.abs(way) < 1e-9 then
			if from <= least or from >= most then
				return false
			end
		else
			local first, last = (least - from) / way, (most - from) / way
			if first > last then
				first, last = last, first
			end
			low, high = math.max(low, first), math.min(high, last)
		end
	end
	return high - low > 1e-6
end

local function isFree(boxes, ax, az, bx, bz)
	for _, box in boxes do
		if crosses(box, ax, az, bx, bz) then
			return false
		end
	end
	return true
end

--- The nearest place that isn't in a box.
local function outOf(boxes, x, z)
	for _ = 1, 4 do
		for _, box in boxes do
			if x > box[1] and x < box[3] and z > box[2] and z < box[4] then
				local best, out = math.huge, nil
				for side, off in { x - box[1], z - box[2], box[3] - x, box[4] - z } do
					if off < best then
						best, out = off, side
					end
				end
				if out == 1 then
					x = box[1]
				elseif out == 2 then
					z = box[2]
				elseif out == 3 then
					x = box[3]
				else
					z = box[4]
				end
			end
		end
	end
	return x, z
end

local function makeGraph(boxes)
	local nodes = {}
	for _, box in boxes do
		for _, corner in { { 1, 2 }, { 1, 4 }, { 3, 2 }, { 3, 4 } } do
			local x, z = box[corner[1]], box[corner[2]]
			local ox, oz = outOf(boxes, x, z)
			if ox == x and oz == z then
				table.insert(nodes, { x, z, Next = {} })
			end
		end
	end
	for index, node in nodes do
		for other = 1, index - 1 do
			local to = nodes[other]
			if isFree(boxes, node[1], node[2], to[1], to[2]) then
				local length = math.sqrt((node[1] - to[1]) ^ 2 + (node[2] - to[2]) ^ 2)
				node.Next[other], to.Next[index] = length, length
			end
		end
	end
	return nodes
end

--- The corners of the shortest way, both ends included, or nil.
local function search(boxes, nodes, ax, az, bx, bz)
	ax, az = outOf(boxes, ax, az)
	bx, bz = outOf(boxes, bx, bz)
	if isFree(boxes, ax, az, bx, bz) then
		return { { ax, az }, { bx, bz } }
	end
	local far, from, done = {}, {}, {}
	for index, node in nodes do
		if isFree(boxes, ax, az, node[1], node[2]) then
			far[index] = math.sqrt((ax - node[1]) ^ 2 + (az - node[2]) ^ 2)
		end
	end
	local best, last = math.huge, nil
	while true do
		local here, least = nil, best
		for index, length in far do
			if not done[index] and length < least then
				here, least = index, length
			end
		end
		if not here then
			break
		end
		done[here] = true
		local node = nodes[here]
		if isFree(boxes, node[1], node[2], bx, bz) then
			local length = least + math.sqrt((bx - node[1]) ^ 2 + (bz - node[2]) ^ 2)
			if length < best then
				best, last = length, here
			end
		end
		for other, length in node.Next do
			if least + length < (far[other] or math.huge) then
				far[other], from[other] = least + length, here
			end
		end
	end
	if not last then
		return nil
	end
	local list = { { bx, bz } }
	while last do
		table.insert(list, 1, nodes[last])
		last = from[last]
	end
	table.insert(list, 1, { ax, az })
	return list
end

local methods = Instances.methods.Path
local compute = methods.ComputeAsync
methods.ComputeAsync = function(record, world, start, finish)
	local course = world.course
	if not course then
		return compute(record, world, start, finish)
	end
	world.paths += 1
	course.requests += 1
	course.running += 1
	course.mostRunning = math.max(course.mostRunning, course.running)
	record.props.Status = Enum.PathStatus.NoPath
	local seconds = course.answer(start, finish)
	if course.leave then
		start = course.leave(start) or start
	end
	if type(seconds) == "number" then
		if seconds > 0 then
			world.latency = seconds
			world:async("Path.ComputeAsync")
		end
		local list = search(course.boxes, course.graph, start.X, start.Z, finish.X, finish.Z)
		record.waypoints = {}
		for _, place in list or {} do
			table.insert(
				record.waypoints,
				Types.PathWaypoint.new(
					Vector3.new(place[1], course.heightAt(place[1], place[2]), place[2]),
					Enum.PathWaypointAction.Walk,
					""
				)
			)
		end
		course.running -= 1
		if list then
			record.props.Status = Enum.PathStatus.Success
		end
		return
	end
	world.latency = 0.05
	world:async("Path.ComputeAsync")
	course.running -= 1
	if seconds == "fail" then
		error("Failed to compute path", 0)
	end
end

------------------------------------------------------------------------------------- the course

function BotCourse.new(options)
	local map = BotMap.new({
		furniture = false,
		floor = options.floor or Vector3.new(800, 4, 800),
		configure = function(config)
			config.Limits.Bots = 3000
		end,
	})
	local world = map.world
	local course = {
		map = map,
		world = world,
		boxes = {},
		requests = 0,
		running = 0,
		mostRunning = 0,
		heightAt = options.heightAt or function()
			return 0
		end,
		-- Where a way begins for whoever is below something that ways lead over, as a function of where they are.
		leave = options.leave,
		answer = function()
			return 0.08
		end,
		-- Set it to hear of everybody who turns around, and which way they went before and go now.
		turned = nil,
	}
	for _, wall in options.walls or {} do
		local x, z = (wall[1] + wall[3]) / 2, (wall[2] + wall[4]) / 2
		BotMap.part(
			world,
			"Wall",
			Vector3.new(x, 10, z),
			Vector3.new(wall[3] - wall[1], 20, wall[4] - wall[2])
		)
		table.insert(course.boxes, { wall[1] - AGENT, wall[2] - AGENT, wall[3] + AGENT, wall[4] + AGENT })
	end
	for _, box in options.closed or {} do
		table.insert(course.boxes, box)
	end
	course.graph = makeGraph(course.boxes)
	world.course = course

	local services = world.root.proxy.Server.Services
	course.Bots = map.service()
	course.Routes = world:require(world.root.proxy.Features.Bots.Server.Bots.Routes)
	course.Rays = world:require(world.root.proxy.Features.Bots.Server.Bots.Rays)
	course.Lanes = world:require(world.root.proxy.Features.Bots.Server.Bots.Lanes)
	course.Legs = world:require(world.root.proxy.Features.Bots.Server.Bots.Legs)
	local copies = world:require(services.Copies)
	course.Copies = copies

	local gates = {}
	for name, line in options.gates or {} do
		gates[name] = { Line = line, At = {}, Has = {} }
	end
	local walls = options.walls or {}
	local last, heading, from = {}, {}, {}
	local stats

	--- Forgets what was measured so far.
	function course.clear()
		stats = {
			Frames = 0,
			Looks = 0,
			Walking = 0,
			Near = 0,
			MostNear = 0,
			Back = {},
			InWalls = 0,
			WorstRays = 0,
			Rays = 0,
			WorstRequests = 0,
			Requests = 0,
			Lowest = math.huge,
		}
		for _, gate in gates do
			gate.At, gate.Has = {}, {}
		end
		last, heading, from = {}, {}, {}
		course.mostRunning = 0
	end
	course.clear()

	--- Looks at everybody, ten times a second.
	local function look()
		local count, near = 0, 0
		local cells = {}
		stats.Looks += 1
		for _, copy in copies.GetAll() do
			local place = copy.Place
			stats.Lowest = math.min(stats.Lowest, place.Y)
			local before = last[copy]
			last[copy] = place
			for _, wall in walls do
				if
					place.X > wall[1] - 0.4
					and place.X < wall[3] + 0.4
					and place.Z > wall[2] - 0.4
					and place.Z < wall[4] + 0.4
				then
					stats.InWalls += 1
				end
			end
			if not before then
				continue
			end
			local step = (place - before) * FLAT
			local studs = step.Magnitude
			for name, gate in gates do
				local line = gate.Line
				if not gate.Has[copy] then
					-- Where the way between two looks crosses it, as the share of the line.
					local rx, rz, sx, sz = step.X, step.Z, line[3] - line[1], line[4] - line[2]
					local cross = rx * sz - rz * sx
					if math.abs(cross) > 1e-6 then
						local ox, oz = line[1] - before.X, line[2] - before.Z
						local t, u = (ox * sz - oz * sx) / cross, (ox * rz - oz * rx) / cross
						if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
							gate.Has[copy] = true
							table.insert(gate.At, u * math.sqrt(sx * sx + sz * sz))
						end
					end
				end
			end
			if studs < 0.25 then
				continue
			end
			-- Whoever only makes room for others doesn't turn around.
			local since = (place - (from[copy] or before)) * FLAT
			from[copy] = from[copy] or before
			if since.Magnitude > TURNS then
				local way, old = since.Unit, heading[copy]
				if old and way:Dot(old) < -0.3 then
					stats.Back[copy] = (stats.Back[copy] or 0) + 1
					if course.turned then
						course.turned(copy, old, way)
					end
				end
				from[copy], heading[copy] = place, way
			end
			-- Everybody who walks, and how many of those are too near to another one who does.
			count += 1
			local cellX, cellZ = place.X // NEAR, place.Z // NEAR
			for x = cellX - 1, cellX + 1 do
				for z = cellZ - 1, cellZ + 1 do
					for _, other in cells[x * 65536 + z] or {} do
						if ((other - place) * FLAT).Magnitude < NEAR and math.abs(other.Y - place.Y) < 4 then
							near += 1
						end
					end
				end
			end
			local key = cellX * 65536 + cellZ
			cells[key] = cells[key] or {}
			table.insert(cells[key], place)
		end
		stats.Walking += count
		stats.Near += near
		stats.MostNear = math.max(stats.MostNear, near)
	end

	local at = 0
	local step = 1 / 60
	--- Lets time pass, and measures it.
	function course.live(seconds, after)
		for _ = 1, math.ceil(seconds / step - 1e-6) do
			local rays, requests = counted, course.requests
			world:step(step)
			rays, requests = counted - rays, course.requests - requests
			stats.Frames += 1
			stats.Rays += rays
			stats.WorstRays = math.max(stats.WorstRays, rays)
			stats.Requests += requests
			stats.WorstRequests = math.max(stats.WorstRequests, requests)
			at += step
			if at >= 0.1 - 1e-6 then
				at = 0
				look()
			end
			if after then
				after(step)
			end
		end
	end

	local root = map.owner.Character.HumanoidRootPart
	--- Puts the owner somewhere.
	function course.put(x, z)
		map.owner.Character:PivotTo(CFrame.new(x, course.heightAt(x, z) + 3, z))
	end

	--- Makes so many that follow the owner.
	function course.start(count, behavior)
		local ok, message = map.run(map.owner, `bot me {count} {behavior or "follow"}`)
		assert(ok, message)
		course.live(2)
	end

	--- Lets the owner walk along places at a speed. High is how many studs they are over the ground, as a function of time.
	function course.lead(places, speed, high)
		local t = 0
		for _, spot in places do
			local from = root.Position * FLAT
			local way = Vector3.new(spot[1], 0, spot[2]) - from
			local count = math.max(math.ceil(way.Magnitude / speed / step), 1)
			for index = 1, count do
				local place = from + way * (index / count)
				t += step
				local y = course.heightAt(place.X, place.Z) + 3 + (if high then high(t) else 0)
				map.owner.Character:PivotTo(CFrame.new(place.X, y, place.Z))
				root.AssemblyLinearVelocity = way.Unit * speed
				course.live(step)
			end
		end
		root.AssemblyLinearVelocity = Vector3.zero
	end

	--- How far each is from the owner, the farthest last.
	function course.away()
		local list = {}
		for _, copy in copies.GetAll() do
			table.insert(list, ((copy.Place - root.Position) * FLAT).Magnitude)
		end
		table.sort(list)
		return list
	end

	--- What was measured since the last clear.
	function course.result()
		local result = {
			-- Pairs that are too near, for each hundred that walk.
			Near = 100 * stats.Near / math.max(stats.Walking, 1),
			MostNear = stats.MostNear,
			InWalls = stats.InWalls,
			Rays = stats.Rays / stats.Frames,
			WorstRays = stats.WorstRays,
			Requests = stats.Requests / stats.Frames * 60,
			WorstRequests = stats.WorstRequests,
			MostRunning = course.mostRunning,
			Lowest = stats.Lowest,
			Back = 0,
			MostBack = 0,
			Widths = {},
		}
		for _, times in stats.Back do
			result.Back += times
			result.MostBack = math.max(result.MostBack, times)
		end
		for name, gate in gates do
			table.sort(gate.At)
			local count = #gate.At
			result.Widths[name] = if count < 2
				then 0
				else gate.At[math.max(math.floor(count * 0.95), 1)] - gate.At[math.floor(count * 0.05) + 1]
			result[`{name}Count`] = count
		end
		return result
	end

	return course
end

return BotCourse
