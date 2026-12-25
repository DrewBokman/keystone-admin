--!strict
--[[
	Ways for bots, from PathfindingService. Requests go out evenly, about one in each frame, and wait in
	line for that.

		Routes.Ask(middle, goal, scale, isAvoided, function(route) ... end)

	Something that can be reached straight ahead needs none, see Places.IsStraight.
]]

local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Places = require(script.Parent.Places)
local Readings = require(Server.Services.Readings)

--- Something to walk to, on the ground, and how: "walk", "jump" or "climb". IsAside is for places that legs have put into
--- their way themselves.
export type Leg = { Place: Vector3, How: string, IsAside: boolean? }

type Request = {
	From: Vector3,
	Goal: Vector3,
	Scale: number,
	IsAvoided: (place: Vector3) -> boolean,
	Answer: (route: { Leg }?) -> (),
	IsOver: boolean,
}

--- Requests per second, how many can be made at once after a while without any, and how many can run.
local RATE, BURST, RUNNING = 60, 6, 20
--- Seconds after which nobody waits for Roblox any more.
local PATIENCE = 6
--- Studs between two places on a way.
local SPACING = 4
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

--- Studs between looks at the ground of a way, and that its places are moved to the side at most.
local LOOKS, WIDEST = 2, 1.7

local random = Random.new()

local Routes = {}

local waiting: { Request } = {}
local running = 0
local tokens, countedAt = BURST, 0
local costs: { [string]: number } = {}
local readAt = -math.huge

--- What Roblox should keep away from: bad ground, and what the experience has labeled.
local function readCosts(now: number)
	if now - readAt < LABELS_LAST then
		return
	end
	readAt = now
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
local function read(request: Request, waypoints: { PathWaypoint }): { Leg }?
	local route: { Leg } = {}
	local before: PathWaypoint? = nil
	local length = 0
	for index, waypoint in waypoints do
		if waypoint.Action == Enum.PathWaypointAction.Custom and waypoint.Label ~= "Climb" then
			return nil
		end
		local place = waypoint.Position
		if index > 1 then
			-- Whoever already is somewhere bad has to get out of it.
			if index > 2 and (request.IsAvoided(place) or Places.IsDeadly(place)) then
				return nil
			end
			local last = before :: PathWaypoint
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
	local straight = (request.Goal - request.From).Magnitude
	if #route == 0 or length > math.max(straight * DETOUR, DETOUR_STUDS) then
		return nil
	end
	return route
end

--- Whether a way leads over something bad that Roblox doesn't know about, such as a part called "Lava". Bots stop in front of
--- that, so they better don't go there at all.
local function isBad(route: { Leg }, from: Vector3, scale: number): boolean
	local over = Vector3.new(0, 2.5 * scale, 0)
	local last = from
	local isOut = false
	for _, leg in route do
		if leg.How == "walk" then
			local way = leg.Place - last
			local count = math.max(math.ceil(way.Magnitude / LOOKS), 1)
			for index = 1, count do
				local ground = Places.Below(last + way * (index / count) + over, 8 * scale)
				if ground and Places.IsBad(ground) then
					if isOut then
						return true
					end
				elseif ground then
					-- Whoever begins in it may leave it.
					isOut = true
				end
			end
		end
		last = leg.Place
	end
	return false
end

--- Moves the places on a way a little to the side where there is room, so that not everybody treads the same line.
local function spread(route: { Leg }, from: Vector3, scale: number, studs: number)
	local params = Readings.SolidParams()
	local over = Vector3.new(0, 3 * scale, 0)
	local last = from
	for index = 1, #route - 1 do
		local leg, next = route[index], route[index + 1]
		local place = leg.Place
		local way = (next.Place - last) * Vector3.new(1, 0, 1)
		last = place
		if leg.How ~= "walk" or next.How ~= "walk" or way.Magnitude < 2 then
			continue
		end
		local side = Vector3.new(-way.Unit.Z, 0, way.Unit.X) * studs * scale
		-- With as much room behind it as before.
		if Workspace:Raycast(place + over, side + side.Unit * RADIUS * scale, params) then
			continue
		end
		local ground = Places.Below(place + side + over, 4.5 * scale)
		if ground and math.abs(ground.Position.Y - place.Y) < 0.5 and not Places.IsBad(ground) then
			leg.Place = ground.Position
		end
	end
end

local function answer(request: Request, route: { Leg }?)
	if not request.IsOver then
		request.IsOver = true
		request.Answer(route)
	end
end

local function compute(request: Request)
	running += 1
	local hasEnded = false
	local function finish(route: { Leg }?)
		if not hasEnded then
			hasEnded = true
			running -= 1
			answer(request, route)
		end
	end
	task.delay(PATIENCE, finish, nil)
	local size = math.clamp(math.ceil(request.Scale - 0.2), 1, LARGEST)
	local ok, route = pcall(function(): { Leg }?
		local path = PathfindingService:CreatePath({
			AgentRadius = RADIUS * size,
			AgentHeight = HEIGHT * size,
			AgentCanJump = true,
			AgentCanClimb = true,
			WaypointSpacing = SPACING,
			Costs = costs,
		})
		path:ComputeAsync(request.From, request.Goal)
		local found = if path.Status == Enum.PathStatus.Success
			then read(request, path:GetWaypoints())
			else nil
		if not found or isBad(found, request.From, request.Scale) then
			return nil
		end
		local studs = random:NextNumber(0.3, WIDEST) * (if random:NextNumber() < 0.5 then -1 else 1)
		spread(found, request.From, request.Scale, studs)
		return found
	end)
	finish(if ok then route else nil)
end

--- Asks for a way from the middle of a body to a place on the ground. The answer comes later, or never when it was taken back
--- with what this returns. It is nil when there is no way.
function Routes.Ask(
	from: Vector3,
	goal: Vector3,
	scale: number,
	isAvoided: (place: Vector3) -> boolean,
	whenKnown: (route: { Leg }?) -> ()
): () -> ()
	local request: Request =
		{ From = from, Goal = goal, Scale = scale, IsAvoided = isAvoided, Answer = whenKnown, IsOver = false }
	table.insert(waiting, request)
	return function()
		request.IsOver = true
	end
end

--- Sends the next requests, as far as they may be sent. Call it all the time.
function Routes.Step(now: number)
	tokens = math.min(tokens + (now - countedAt) * RATE, BURST)
	countedAt = now
	while waiting[1] and waiting[1].IsOver do
		table.remove(waiting, 1)
	end
	while waiting[1] and running < RUNNING and tokens >= 1 do
		tokens -= 1
		readCosts(now)
		local request = table.remove(waiting, 1) :: Request
		if not request.IsOver then
			task.spawn(compute, request)
		end
	end
end

return Routes
