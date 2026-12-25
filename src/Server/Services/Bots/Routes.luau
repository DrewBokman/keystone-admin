--!strict
--[[
	Ways for bots, from PathfindingService. Everybody asks for a way of their own, from their feet to where they want to be.

		local take = Routes.Ask({ From = function() return feet end, Goal = goal, Scale = 1, Away = 20, ... })
		take()                           -- nobody waits for it any more

	In Studio Roblox answers some thousands of requests in a second, each after five to eight frames. Nobody knows how many a live
	server can do, and Roblox doesn't say either: what is too much only makes the answers come later. So this goes by those. It begins with some,
	asks for more as long as they come within FAST, and for fewer right away when they take longer than SLOW or errors come instead.
	What it may ask for in a second is spread over the frames. Whoever is near somebody comes first, but waiting counts as
	well, so everybody gets their turn.

	Bots never wait for any of this: they go on along the way that they have.
]]

local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")

local Joins = require(script.Parent.Joins)
local Places = require(script.Parent.Places)
local Rays = require(script.Parent.Rays)

export type Leg = Joins.Leg

export type Request = {
	--- Where the feet are, or will be when the answer is there. Asked when the request is sent.
	From: (seconds: number) -> Vector3,
	Goal: Vector3,
	Scale: number,
	--- Studs to the nearest person.
	Away: number,
	--- Whether a straight part of a way leads through something that it keeps away from.
	IsAvoided: (from: Vector3, to: Vector3) -> boolean,
	--- Gets the way without its beginning, and where that is. Nil when there is no way.
	Answer: (route: { Leg }?, start: Vector3) -> (),
}

type Waiting = {
	Request: Request,
	--- When it should be sent at the latest. The earliest one is next.
	Due: number,
	--- Its place in the queue, or nil once it was sent.
	Slot: number?,
	Start: Vector3,
	SentAt: number,
	IsOver: boolean,
	HasAnswer: boolean,
}

local Routes = {
	--- The most and the fewest requests in a second.
	MOST = 1000,
	LEAST = 20,
	--- How many there may be in a second now, and how long the last answers took, in seconds.
	Rate = 300,
	Latency = 0.1,
	--- Requests that have been sent since the server started, and those that got an error or nothing.
	Sent = 0,
	Failed = 0,
}

--- The most requests in a frame. No more can run at once than are sent in so many seconds, or than a few.
local IN_FRAME, RUNNING, FEW = 34, 0.25, 12
--- Seconds within which an answer is fast, after which it is slow, and after which nobody waits for it any more.
local FAST, SLOW, PATIENCE = 0.15, 0.25, 6
--- Seconds between two looks at how it goes, the share of errors that is too many, what is left of the rate then, and how much it gets
--- back each time that all is well: so many requests and such a share.
local LOOKS, TOO_MANY, LESS, MORE, MORE_SHARE = 0.5, 0.1, 0.5, 5, 0.1
--- Studs from people that count like a second of waiting.
local STUDS_A_SECOND = 120
--- What a normal body needs. Roblox makes a map of its own for every other size, so there are only a few.
local RADIUS, HEIGHT = 2, 5
local LARGEST = 4
--- Seconds after which the labels of the experience are read again, and what others than bad ones cost.
local LABELS_LAST, LABELED = 60, 5
--- Words in labels for places that aren't meant to be walked through.
local FORBIDDEN =
	{ "danger", "avoid", "block", "forbid", "lava", "kill", "death", "water", "trap", "void", "hazard" }
--- A way may be this many times as long as straight ahead, or so many studs. Everything else looks lost.
local DETOUR, DETOUR_STUDS = 3, 90
--- Studs between looks at the ground of a way, studs of it that are looked at, and rays that one answer needs about.
local STEPS, LOOKED_AT, COST = 4, 120, 6
--- The most of Roblox's objects that are kept to be used again.
local KEPT = 300

--- Those that haven't been sent, as a heap by Due.
local queue: { Waiting } = {}
--- Those that Roblox works on, and the answers that nobody has looked at yet, in order.
local running: { [Waiting]: boolean } = {}
local runningCount = 0
type Answered = { For: Waiting, Points: { PathWaypoint }? }
local answers: { Answered } = {}
local nextAnswer = 1
local tokens, steppedAt = 0, 0
--- Since the last look: answers, the seconds that they took, and how many of them were errors.
local lookedAt, count, seconds, errors = 0, 0, 0, 0
--- Paths to use again, by the size of the body. New costs need new ones, so there is a number for that.
local pool: { [number]: { Path } } = {}
local version = 0
local costs: { [string]: number } = {}
local readAt = -math.huge

------------------------------------------------------------------------------------- the queue

local function put(waiting: Waiting, slot: number)
	queue[slot] = waiting
	waiting.Slot = slot
end

local function sink(slot: number)
	local waiting, size = queue[slot], #queue
	while slot * 2 <= size do
		local child = slot * 2
		if child < size and queue[child + 1].Due < queue[child].Due then
			child += 1
		end
		if queue[child].Due >= waiting.Due then
			break
		end
		put(queue[child], slot)
		slot = child
	end
	put(waiting, slot)
end

local function rise(slot: number)
	local waiting = queue[slot]
	while slot > 1 and queue[slot // 2].Due > waiting.Due do
		put(queue[slot // 2], slot)
		slot //= 2
	end
	put(waiting, slot)
end

--- Takes one out of the queue, wherever it is.
local function pull(waiting: Waiting)
	local slot = waiting.Slot
	if not slot then
		return
	end
	waiting.Slot = nil
	local last = table.remove(queue) :: Waiting
	if last ~= waiting then
		put(last, slot)
		sink(slot)
		rise(last.Slot :: number)
	end
end

------------------------------------------------------------------------------------- what comes back

--- What Roblox should keep away from: bad ground, and what the experience has labeled.
local function readCosts(now: number)
	if now - readAt < LABELS_LAST then
		return
	end
	readAt = now
	version += 1
	table.clear(pool)
	costs = { Water = math.huge, CrackedLava = math.huge }
	for _, modifier in Workspace:QueryDescendants("PathfindingModifier") :: { any } do
		local label = string.lower(modifier.Label)
		if label ~= "" and not modifier.PassThrough then
			local cost = LABELED
			for _, word in FORBIDDEN do
				if string.find(label, word, 1, true) then
					cost = math.huge
				end
			end
			costs[modifier.Label] = cost
		end
	end
	-- A link stands for something that only the experience's own NPCs know how to do, such as taking a boat.
	for _, link in Workspace:QueryDescendants("PathfindingLink") :: { any } do
		if link.Label ~= "" then
			costs[link.Label] = math.huge
		end
	end
end

--- Turns what Roblox found into a way, or nil when it isn't one for bots.
local function read(waiting: Waiting, waypoints: { PathWaypoint }): { Leg }?
	local request = waiting.Request
	local route: { Leg } = {}
	local before: PathWaypoint? = nil
	local length = 0
	for index, waypoint in waypoints do
		if waypoint.Action == Enum.PathWaypointAction.Custom and waypoint.Label ~= "Climb" then
			return nil
		end
		local place = waypoint.Position
		if index > 1 then
			local last = before :: PathWaypoint
			if request.IsAvoided(last.Position, place) then
				return nil
			end
			length += (place - last.Position).Magnitude
			local isClimb = (waypoint.Label == "Climb" or last.Label == "Climb")
				and math.abs(place.Y - last.Position.Y) > Places.STEP * request.Scale
			table.insert(route, {
				Place = place,
				How = if isClimb
					then "climb"
					elseif waypoint.Action == Enum.PathWaypointAction.Jump then "jump"
					else "walk",
			})
		end
		before = waypoint
	end
	local straight = (request.Goal - waiting.Start).Magnitude
	if #route == 0 or length > math.max(straight * DETOUR, DETOUR_STUDS) then
		return nil
	end
	return route
end

--- Whether a way leads over something bad that Roblox doesn't know about, such as a part called "Lava". Bots stop in front of
--- that, so they better don't go there at all. What others have found out lately is good enough, and without rays it is left to
--- whoever walks there.
local function isBad(route: { Leg }, from: Vector3): boolean
	local last = from
	local isOut, looked = false, 0
	for _, leg in route do
		if leg.How == "walk" then
			local way = leg.Place - last
			local steps = math.max(math.ceil(way.Magnitude / STEPS), 1)
			for index = 1, steps do
				looked += STEPS
				if looked > LOOKED_AT or not Rays.Has(1) then
					return false
				end
				local spot = last + way * (index / steps)
				local isGood, height = Places.Ground(spot.X, spot.Y, spot.Z)
				if height and not isGood then
					if isOut then
						return true
					end
				elseif height then
					-- Whoever begins in it may leave it.
					isOut = true
				end
			end
		end
		last = leg.Place
	end
	return false
end

--- Gives those their ways whose answers have come, as long as there are rays and time for it.
local function answerOn(untilWhen: number)
	while nextAnswer <= #answers do
		if not Rays.Has(COST) or os.clock() >= untilWhen then
			return
		end
		local answered = answers[nextAnswer]
		nextAnswer += 1
		local waiting = answered.For
		if not waiting.IsOver then
			waiting.IsOver = true
			local route = if answered.Points then read(waiting, answered.Points) else nil
			if route and isBad(route, waiting.Start) then
				route = nil
			end
			waiting.Request.Answer(route, waiting.Start)
		end
	end
	table.clear(answers)
	nextAnswer = 1
end

------------------------------------------------------------------------------------- asking

--- Counts an answer, or that there won't be any.
local function note(waiting: Waiting, points: { PathWaypoint }?, isError: boolean)
	if waiting.HasAnswer then
		return
	end
	waiting.HasAnswer = true
	running[waiting] = nil
	runningCount -= 1
	count += 1
	seconds += os.clock() - waiting.SentAt
	if isError then
		errors += 1
		Routes.Failed += 1
	end
	table.insert(answers, { For = waiting, Points = points })
end

local function compute(waiting: Waiting)
	local request = waiting.Request
	local size = math.clamp(math.ceil(request.Scale - 0.2), 1, LARGEST)
	local mine = version
	local paths = pool[size] or {}
	pool[size] = paths
	local path = table.remove(paths)
	local ok, points = pcall(function(): { PathWaypoint }?
		local used = path
			or PathfindingService:CreatePath({
				AgentRadius = RADIUS * size,
				AgentHeight = HEIGHT * size,
				AgentCanJump = true,
				AgentCanClimb = true,
				-- Only corners.
				WaypointSpacing = math.huge,
				Costs = costs,
			})
		path = used
		used:ComputeAsync(waiting.Start, request.Goal)
		return if used.Status == Enum.PathStatus.Success then used:GetWaypoints() else nil
	end)
	if ok and path and mine == version and #paths < KEPT then
		table.insert(paths, path)
	end
	note(waiting, if ok then points else nil, not ok)
end

--- Asks for fewer or for more by how the last ones went.
local function adapt(now: number)
	if now - lookedAt < LOOKS then
		return
	end
	lookedAt = now
	-- Those that have been waiting for long count as well, or nothing would change while there are no answers at all.
	local slowest = 0
	for waiting in running do
		local age = now - waiting.SentAt
		if age > PATIENCE then
			note(waiting, nil, true)
		elseif age > SLOW then
			slowest = math.max(slowest, age)
		end
	end
	local took = if count > 0 then seconds / count else slowest
	if count > 0 or slowest > 0 then
		Routes.Latency = took
	end
	if took > SLOW or errors > count * TOO_MANY then
		Routes.Rate = math.max(Routes.Rate * LESS, Routes.LEAST)
	elseif count > 0 and took < FAST then
		Routes.Rate = math.min(Routes.Rate * (1 + MORE_SHARE) + MORE, Routes.MOST)
	end
	count, seconds, errors = 0, 0, 0
end

--- Asks for a way. The answer comes later, or never when it was taken back with what this returns.
function Routes.Ask(request: Request): () -> ()
	local waiting: Waiting = {
		Request = request,
		Due = os.clock() + math.min(request.Away, 1000) / STUDS_A_SECOND,
		Start = request.Goal,
		SentAt = 0,
		IsOver = false,
		HasAnswer = false,
	}
	table.insert(queue, waiting)
	put(waiting, #queue)
	rise(#queue)
	return function()
		waiting.IsOver = true
		pull(waiting)
	end
end

--- Hands out the answers that are there, and sends the next requests, as far as they may be sent. Call it in every frame.
function Routes.Step(now: number, untilWhen: number)
	answerOn(untilWhen)
	adapt(now)
	-- Not all of them at once, also when nobody has asked for a while.
	local more = math.min(now - steppedAt, 0.1) * Routes.Rate
	tokens = math.min(tokens + more, math.max(more * 1.5, 1), IN_FRAME)
	steppedAt = now
	while queue[1] and tokens >= 1 and runningCount < math.max(Routes.Rate * RUNNING, FEW) do
		tokens -= 1
		readCosts(now)
		local waiting = queue[1]
		pull(waiting)
		waiting.Start = waiting.Request.From(math.min(Routes.Latency, 1))
		waiting.SentAt = now
		running[waiting] = true
		runningCount += 1
		Routes.Sent += 1
		task.spawn(compute, waiting)
	end
end

--- Requests that wait to be sent, and those that Roblox works on.
function Routes.Count(): (number, number)
	return #queue, runningCount
end

--- Forgets everybody who waits, for when the last bot is gone. How fast Roblox is stays known.
function Routes.Clear()
	for _, waiting in queue do
		waiting.IsOver, waiting.Slot = true, nil
	end
	for waiting in running do
		waiting.IsOver, waiting.HasAnswer = true, true
	end
	table.clear(queue)
	table.clear(running)
	table.clear(answers)
	table.clear(pool)
	runningCount, nextAnswer, tokens = 0, 1, 0
	count, seconds, errors = 0, 0, 0
	readAt = -math.huge
end

return Routes
