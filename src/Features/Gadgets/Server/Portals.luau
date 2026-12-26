--!strict
--[[
	The portals that are open, each pair of somebody with a portal gun, and everything that goes through them.
	Server/PortalGun shoots them, Shared/Portals has how something comes out, and Client/Effects/Portals draws them.

	Where one can be. It has to fit on something firm and flat, with room to stand in front of it and ground below that. Nothing may be
	between that place and whoever shoots that a body wouldn't get past, and no door that a script watches, such as that of a VIP
	room. That isn't enough on its own, since whoever may go through such a door could open one portal before it and one behind it. So
	both close when their owner goes through a door or a wall, or is put somewhere else. What has the attribute NoPortals set to true
	gets none, nor does anything in it.

	Who goes through. A device moves its own player, since it simulates them. The server announces that to the anti-cheat for those who
	may, while they are at a portal, and only as fast as they came there. Copies and loose things are moved here, and rockets ask Cross.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Aim = require("@Server/Services/Aim")
local Allowances = require("@Features/AntiCheat/Server/AntiCheat/Movement/Allowances")
local Audience = require("@Server/Services/Audience")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Effects = require("@Server/Effects")
local Footing = require("./Footing")
local Games = require("@Features/Games/Server/Games")
local Guard = require("@Server/Dex/Guard")
local Holes = require("@Features/Gadgets/Shared/Portals")
local Lift = require("@Server/Services/Lift")
local Loose = require("@Server/Services/Loose")
local Readings = require("@Server/Services/Readings")
local Settings = require("@Server/Settings")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

--- One that is there, and what it is on.
type Open = { Portal: ToolShows.Portal, Part: BasePart, At: CFrame }
--- The two of somebody, and where they were a moment ago.
type Pair = { First: Open?, Second: Open?, Last: Vector3? }
--- Somebody while portals are open, whom one could take somewhere else.
type Passer = {
	Place: Vector3,
	--- The height that they would come up to with all of the speed that they can have, and what of it a portal turned to the side
	--- since they last stood. Whatever their device says on top of that isn't believed.
	Top: number,
	Carried: number,
	--- Seconds that they have been in the same place.
	Still: number,
	--- The fastest that they were lately, and how long ago that is.
	Speed: number,
	Since: number,
	--- What was announced: into which, and where that was.
	From: Open?,
	To: Open?,
	Told: Vector3?,
	ToldAt: number,
	--- What the anti-cheat lets them do, whether that is upwards too, and since when they stand again.
	Allowed: number,
	IsUp: boolean,
	Stands: number,
	AllowedAt: number,
	--- When they were last on their way into one.
	HeadsAt: number,
	--- Where they are put back to, from when they came out of one until they stand again.
	Home: CFrame?,
}
--- One of a pair, and where it leads to.
type Way = { From: Open, To: Open }

local Portals = {
	--- How many there can be in the server.
	MOST = 24,
}

local EFFECT = Holes.EFFECT
local WIDE, TALL = Holes.WIDE, Holes.TALL
--- Seconds between looks at who and what is at a portal, and between those at people and walls.
local OFTEN, LOOKS, CHECKS = 0.05, 0.1, 0.5
--- Studs to each side that a portal is moved to fit, and of one step.
local SHIFTS, STEP = 5, 1
--- Studs that something can be uneven, how much of that faces elsewhere, and how many places on the edge are looked at.
local UNEVEN, SAME_WAY, EDGE = 0.32, 0.985, 12
--- How wide somebody is who has to get past everything on the way, and studs of ground that has to be below.
local BODY, DEEP = 1.1, 1500
--- Studs of a step off an edge.
local OFF = 3
--- Studs between the edges of two portals next to each other.
local APART = 0.6
--- How a door looks that a script watches: how thick it is at most, and from how wide to how large.
local THICK, SMALLEST, LARGEST = 3, 3, 60
--- Studs that somebody can go between two looks without having been put there, on top of what they are fast.
local JUMPS = 24
--- Studs from a portal in which somebody can be about to go in, and seconds of their speed on top of that.
local NEAR, SOON = 9, 0.45
--- Studs that something loose can be large, and studs in front of a portal in which it goes in.
local SMALL, TOUCHES = 4.6, 1.6
--- Seconds in which a thing or a copy that came out doesn't go in again, and seconds that somebody has to stand.
local RESTS, STANDS = 0.7, 0.3
--- Seconds that somebody can fly at most.
local LONGEST = 10

--- The bodies of all players, for looks at places that they are in.
local function bodies(): { Instance }
	local found: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(found, player.Character)
		end
	end
	return found
end

local LEVEL = Vector3.new(1, 0, 1)
--- Studs per second of a jump, and gravity at least that a fall is worked out with.
local JUMP, LEAST_GRAVITY = 50, 20
--- How much faster than somebody walks they can be, and studs over the ground that count as standing, also on a hoverboard.
local FASTER, STANDING = 1.15, 2.2
--- Studs around a portal in which somebody has to arrive who is on their way into it, and seconds after which they aren't any more.
local AIMS, GIVES_UP = 8, 1.5
--- Seconds of a pause in the connection in which somebody may still be falling.
local UNKNOWN = 1
--- Studs below where they stood at which somebody is lost who has nothing below them.
local LOST = 10
--- Studs per second at which somebody falls rather than flies down with something.
local FALLS = 40
--- Studs per second that no copy walks.
local RUNS = 60
--- How much longer something waits each time that it goes through again, seconds of that at most, and after which it is new.
local SLOWER, SLOWEST, NEW = 1.5, 30, 60

local list: { ToolShows.Portal } = {}
local params: { [string]: any } = { Portals = list, ForEveryone = true }
local audience = Audience.new("Portals", params)
local pairsOf: { [Player]: Pair } = {}
local passers: { [Player]: Passer } = {}
--- Until when a copy or a thing doesn't go in again, and how often it has gone through lately.
local rested: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any
local rounds: { [any]: { Count: number, At: number } } = setmetatable({}, { __mode = "k" }) :: any
local copiesAt: { [Copies.Copy]: Vector3 } = setmetatable({}, { __mode = "k" }) :: any
local lastId = 0
local stepping: RBXScriptConnection? = nil
local steppedAt, lookedAt, checkedAt = 0, 0, 0

------------------------------------------------------------------------------------- where one can be

--- Whether a part looks like a door that a script watches: it hears who touches it, and it is upright, thin, and as large as a door.
local function isWatchedDoor(part: BasePart): boolean
	if not part:FindFirstChildOfClass("TouchTransmitter") or Aim.IsBody(part) or Guard.IsOwn(part) then
		return false
	end
	local size, frame = part.Size, part.CFrame
	local thin, normal = size.X, frame.XVector
	if size.Y < thin then
		thin, normal = size.Y, frame.YVector
	end
	if size.Z < thin then
		thin, normal = size.Z, frame.ZVector
	end
	local most = math.max(size.X, size.Y, size.Z)
	local middle = size.X + size.Y + size.Z - most - thin
	return thin <= THICK and middle >= SMALLEST and most <= LARGEST and math.abs(normal.Y) < 0.6
end

--- Whether there is such a door between two places.
local function hasDoor(from: Vector3, to: Vector3): boolean
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	local passed: { Instance } = {}
	for _ = 1, 12 do
		rays.FilterDescendantsInstances = passed
		local hit = Workspace:Raycast(from, to - from, rays)
		if not hit or hit.Instance:IsA("Terrain") then
			return false
		elseif isWatchedDoor(hit.Instance :: BasePart) then
			return true
		end
		table.insert(passed, hit.Instance)
	end
	-- So much is in between that nobody can tell.
	return true
end

--- Whether something or what it is in says that it gets no portals.
local function isForbidden(part: Instance): boolean
	local instance: Instance? = part
	while instance and instance ~= Workspace do
		if instance:GetAttribute("NoPortals") == true then
			return true
		end
		instance = instance.Parent
	end
	return Workspace:GetAttribute("NoPortals") == true
end

local function isFirm(part: Instance): boolean
	return part:IsA("Terrain")
		or (
			part:IsA("BasePart")
			and part.Anchored
			and part.CanCollide
			and not Aim.IsBody(part)
			and not Guard.IsOwn(part)
		)
end

--- Whether a portal lies flat on something firm there, with nothing in front of it: how many studs it has to come out so that
--- nothing uneven, such as the lines on a road, sticks through it. Nil when it doesn't fit.
local function fits(frame: CFrame): number?
	local rays = Readings.SolidParams()
	local out = frame.LookVector
	local middle = frame.Position + out
	local highest = 0
	for index = 0, EDGE do
		local angle = index / EDGE * 2 * math.pi
		local at = if index == 0
			then Vector3.zero
			else frame.RightVector * math.cos(angle) * WIDE / 2 + frame.UpVector * math.sin(angle) * TALL / 2
		local over = middle + at
		if index > 0 and Workspace:Raycast(middle, at, rays) then
			return nil
		end
		local hit = Workspace:Raycast(over, -out * (1 + UNEVEN), rays)
		if
			not hit
			or hit.Distance < 1 - UNEVEN
			or hit.Normal:Dot(out) < SAME_WAY
			or not isFirm(hit.Instance)
			or isForbidden(hit.Instance)
		then
			return nil
		end
		highest = math.max(highest, 1 - hit.Distance)
	end
	return highest
end

--- Whether nothing that stays where it is is in the place of a body that is so many studs from its middle to its feet.
local function isFree(place: Vector3, standing: number): boolean
	local overlap = OverlapParams.new()
	overlap.RespectCanCollide = true
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = bodies()
	local frame, size = Holes.Room(place, standing)
	for _, part in Workspace:GetPartBoundsInBox(frame, size, overlap) do
		if part.Anchored then
			return false
		end
	end
	return true
end

--- Whether somebody has room there, and ground below them.
local function hasRoom(place: Vector3, standing: number): boolean
	return isFree(place, standing)
		and place.Y > Workspace.FallenPartsDestroyHeight + 20
		and Workspace:Raycast(place, Vector3.new(0, -DEEP, 0), Readings.SolidParams()) ~= nil
end

--- Whether another one is there, apart from that which this one takes the place of.
local function isTaken(frame: CFrame, holder: Player, which: number): boolean
	for _, portal in list do
		if
			not (portal.Holder == holder and portal.Which == which)
			and Holes.Overlap(portal.Frame, frame, APART)
		then
			return true
		end
	end
	return false
end

--- The nearest places to one, to which a portal can be moved so that it fits.
local shifts: { Vector2 } = {}
for x = -SHIFTS, SHIFTS, STEP do
	for y = -SHIFTS, SHIFTS, STEP do
		if x * x + y * y <= SHIFTS * SHIFTS then
			table.insert(shifts, Vector2.new(x, y))
		end
	end
end
table.sort(shifts, function(first: Vector2, second: Vector2)
	return first.Magnitude < second.Magnitude
end)

--- The places after each other over which somebody gets from one to another: in a straight line, or after a step off the edge that
--- they stand on. Nil when something is in the way.
local function pathTo(from: Vector3, to: Vector3): { Vector3 }?
	local rays = Readings.SolidParams()
	local way = to - from
	if not Workspace:Spherecast(from, BODY, way, rays) then
		return { from, to }
	end
	local level = way * Vector3.new(1, 0, 1)
	if way.Y > -4 or level.Magnitude < OFF then
		return nil
	end
	local step = level.Unit * OFF
	if
		Workspace:Spherecast(from, BODY, step, rays)
		or Workspace:Spherecast(from + step, BODY, way - step, rays)
	then
		return nil
	end
	return { from, from + step, to }
end

--- Whether there is a door that a script watches on a way.
local function hasDoorOn(path: { Vector3 }): boolean
	for index = 2, #path do
		if hasDoor(path[index - 1], path[index]) then
			return true
		end
	end
	return false
end

--- Finds where a portal fits near a place on a surface, for somebody who shoots there. Returns why it doesn't otherwise.
function Portals.Place(
	parts: Characters.Parts,
	holder: Player,
	which: number,
	hit: RaycastResult,
	direction: Vector3
): (CFrame?, string?)
	local out = hit.Normal
	if not isFirm(hit.Instance) then
		return nil, "A portal needs a wall, a floor or a ceiling that stays where it is."
	elseif isForbidden(hit.Instance) then
		return nil, "Portals are turned off there. Aim somewhere else."
	end
	-- Upright on a wall. On a floor its long side points away from whoever shoots.
	local up = if math.abs(out.Y) > 0.9 then direction * Vector3.new(1, 0, 1) else Vector3.yAxis
	up -= out * up:Dot(out)
	up = if up.Magnitude > 0.05 then up.Unit else parts.Root.CFrame.LookVector
	local first = CFrame.lookAt(hit.Position, hit.Position + out, up)

	local eyes = parts.Root.Position + Vector3.new(0, 1.2, 0)
	local why = "There isn't enough room for a portal there. Aim at a larger and flat place."
	local tries = 0
	for _, shift in shifts do
		local frame = first * CFrame.new(shift.X, shift.Y, 0)
		local lift = fits(frame)
		if not lift then
			continue
		end
		frame += frame.LookVector * lift
		if isTaken(frame, holder, which) then
			why = "Another portal is too close. Aim a little further away from it."
			continue
		end
		-- For somebody of a usual size, however large whoever shoots is.
		local spot = Holes.Spot(frame, Holes.STANDING)
		if not hasRoom(spot, Holes.STANDING) then
			why = "Nobody could stand in front of a portal there. Aim somewhere with more room."
			continue
		end
		local path = pathTo(eyes, spot)
		if not path then
			why = "Something is in the way. A portal only opens where you can get to in a straight line."
			tries += 1
		elseif hasDoorOn(path) then
			return nil, "There is a door in between. A portal can't lead past one."
		else
			return frame, nil
		end
		if tries > 8 then
			break
		end
	end
	return nil, why
end

------------------------------------------------------------------------------------- opening and closing

--- Every one that leads somewhere by now, and where to.
local function eachOpen(): { Way }
	local now = Workspace:GetServerTimeNow()
	local all = {}
	for _, pair in pairsOf do
		local first, second = pair.First, pair.Second
		if first and second and first.Portal.At <= now and second.Portal.At <= now then
			table.insert(all, { From = first, To = second })
			table.insert(all, { From = second, To = first })
		end
	end
	return all
end

local function close(open: Open)
	if table.find(list, open.Portal) then
		Audience.Forget(list, open.Portal)
		audience.Send({ Closed = open.Portal.Id })
	end
end

--- Below.
local step: () -> ()

--- Opens one of the two of somebody, in place of the one before.
function Portals.Open(
	holder: Player,
	which: number,
	frame: CFrame,
	part: BasePart,
	from: Vector3
): ToolShows.Portal?
	local pair: Pair = pairsOf[holder] or {}
	local before = if which == 1 then pair.First else pair.Second
	if not before and #list >= Portals.MOST then
		return nil
	end
	if before then
		Audience.Forget(list, before.Portal)
	end
	lastId += 1
	local now = Workspace:GetServerTimeNow()
	local portal: ToolShows.Portal = {
		Id = lastId,
		Holder = holder,
		Which = which,
		Frame = frame,
		From = from,
		Shot = now,
		At = now + (frame.Position - from).Magnitude / ToolShows.PORTAL_SPEED,
	}
	local open: Open = { Portal = portal, Part = part, At = part.CFrame }
	if which == 1 then
		pair.First = open
	else
		pair.Second = open
	end
	pairsOf[holder] = pair
	table.insert(list, portal)
	audience.Wake()
	audience.Send({ Portal = portal })
	stepping = stepping or RunService.Heartbeat:Connect(step)
	return portal
end

--- Closes both of somebody. Returns false when they have none.
function Portals.Close(holder: Player): boolean
	local pair = pairsOf[holder]
	pairsOf[holder] = nil
	if not pair then
		return false
	end
	if pair.First then
		close(pair.First)
	end
	if pair.Second then
		close(pair.Second)
	end
	return true
end

Portals.Hold, Portals.Release = audience.Hold, audience.Release
--- Tells somebody why theirs have closed. The portal gun sets it.
Portals.OnClosed = nil :: ((holder: Player, message: string) -> ())?

local function notePass(from: Open, to: Open, who: Player?)
	audience.Send({ Passed = { From = from.Portal.Id, To = to.Portal.Id, Who = who } })
end

------------------------------------------------------------------------------------- people

--- Whether somebody may go through a portal.
local function mayPass(player: Player, open: Open): boolean
	return (params.ForEveryone or open.Portal.Holder == player)
		and Lift.IsFree(player, EFFECT)
		and not Games.IsPlaying(player)
end

--- The one that somebody may use and gets to first who goes on like this, or is at, and which one is near otherwise, so that where
--- that leads to can be told in time.
local function findWay(
	player: Player,
	place: Vector3,
	velocity: Vector3,
	speed: number,
	standing: number,
	all: { Way }
): (Way?, boolean)
	local ahead: Way?, soonest = nil :: Way?, math.huge
	local near: Way?, least = nil :: Way?, NEAR + speed * SOON
	for _, way in all do
		local frame = way.From.Portal.Frame
		local offset = place - frame.Position
		local distance = offset.Magnitude
		if
			distance >= NEAR + speed * SOON or not (params.ForEveryone or way.From.Portal.Holder == player)
		then
			continue
		end
		if distance < least then
			near, least = way, distance
		end
		local out = frame.LookVector
		local into = -velocity:Dot(out)
		local seconds = if Holes.IsAt(frame, place, standing)
			then 0
			elseif into > 0.5 then math.max(offset:Dot(out), 0) / into
			else math.huge
		if seconds < soonest and (seconds == 0 or (offset + velocity * seconds).Magnitude < AIMS) then
			ahead, soonest = way, seconds
		end
	end
	return ahead or near, ahead ~= nil
end

--- How fast somebody really is: as fast as the server sees them, but not faster than they can walk, fall from where they were, or are
--- allowed to be by something else. Of whoever falls their device knows it more exactly.
local function measure(
	player: Player,
	passer: Passer,
	parts: Characters.Parts,
	went: Vector3,
	dt: number,
	now: number
): Vector3
	local said = parts.Root.AssemblyLinearVelocity
	local seen = went / dt
	local isFalling = went.Y < -0.05
	local isAlike = (said - seen).Magnitude < 22 + 0.35 * seen.Magnitude
	local velocity = if isFalling and isAlike then said else seen
	local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
	local own = math.max(parts.Humanoid.WalkSpeed * FASTER, Allowances.SpeedBesides(player, now, EFFECT))
	local least = parts.Root.Position.Y + math.max(JUMP, own) ^ 2 / (2 * gravity)
	-- What they gain by a fall comes from having been up there. Somebody who isn't falling has lost it.
	-- While nothing of them arrives it isn't known.
	passer.Still = if went.Magnitude < 0.01 then passer.Still + dt else 0
	local isUnknown = passer.Still > 0 and passer.Still < UNKNOWN
	passer.Top = if isFalling or isUnknown or passer.Home then math.max(passer.Top, least) else least
	local flat = velocity * LEVEL
	local wide = math.max(own, passer.Carried)
	if flat.Magnitude > wide then
		flat = flat.Unit * wide
	end
	local whole = flat + Vector3.new(0, velocity.Y, 0)
	local most = math.sqrt(2 * gravity * math.max(passer.Top - parts.Root.Position.Y, 0))
	return if whole.Magnitude > most then whole.Unit * most else whole
end

--- How fast somebody is when they get to a portal, who falls the rest of the way to it.
local function speedAt(speed: number, place: Vector3, open: Open): number
	local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)
	return math.sqrt(speed * speed + 2 * gravity * math.max(place.Y - open.Portal.Frame.Position.Y, 0))
end

local function stopAllowing(player: Player, passer: Passer)
	passer.Allowed, passer.IsUp, passer.Stands = 0, false, 0
	Effects.Stop(player, EFFECT)
end

local function forget(player: Player)
	local passer = passers[player]
	if passer then
		passers[player] = nil
		Footing.Forget(player, EFFECT)
		if passer.Allowed > 0 then
			stopAllowing(player, passer)
		end
	end
end

--- Tells the anti-cheat about somebody who can go through a moment from now, notices when they have, and looks after them until they
--- stand again.
local function lookAtPerson(player: Player, all: { Way }, now: number, dt: number)
	local parts = Characters.Get(player)
	if not parts or parts.Root.Anchored or parts.Humanoid.SeatPart then
		forget(player)
		return
	end
	local place = parts.Root.Position
	if place ~= place then
		return
	end
	local known = passers[player]
	if not known then
		if #all == 0 then
			return
		end
		Footing.Watch(player, EFFECT)
	end
	local passer: Passer = known
		or {
			Place = place,
			Top = place.Y,
			Carried = 0,
			Still = 0,
			Speed = 0,
			Since = now,
			ToldAt = 0,
			Allowed = 0,
			IsUp = false,
			Stands = 0,
			AllowedAt = 0,
			HeadsAt = 0,
		}
	passers[player] = passer
	local went = place - passer.Place
	local before = passer.Place
	passer.Place = place
	local gravity = math.max(Workspace.Gravity, LEAST_GRAVITY)

	-- Whether they have come out of the one that they were told about.
	local from, to = passer.From, passer.To
	if from and to and went.Magnitude > 6 then
		local out = to.Portal.Frame.Position
		if
			(place - out).Magnitude < (before - out).Magnitude * 0.6
			and (place - out).Magnitude < NEAR + passer.Speed * SOON + 6
		then
			notePass(from, to, player)
			passer.From, passer.To, passer.Told = nil, nil, nil
			local own = pairsOf[player]
			if own then
				own.Last = place
			end
			went = Vector3.zero
			-- Their speed is another way now, and still theirs.
			local speed = math.max(
				speedAt(passer.Speed, before, from),
				if to.Portal.Frame.LookVector.Y > 0.5 then Holes.LEAVES else 0
			)
			passer.Carried = speed
			passer.Top = place.Y + speed * speed / (2 * gravity)
			passer.Home = Footing.Last(player) or CFrame.new(Holes.Spot(to.Portal.Frame, Holes.STANDING))
			passer.Stands = 0
		end
	end

	local velocity = measure(player, passer, parts, went, dt, now)
	if velocity.Magnitude >= passer.Speed or now - passer.Since > 0.7 then
		passer.Speed, passer.Since = velocity.Magnitude, now
	end
	local standing = Readings.StandingHeight(parts)
	local way, isAhead = findWay(player, place, velocity, passer.Speed, standing, all)
	if way and mayPass(player, way.From) then
		local frame = way.From.Portal.Frame
		local walker = {
			Place = place,
			Velocity = velocity,
			Look = parts.Root.CFrame.LookVector,
			Standing = standing,
		}
		local exit = Holes.Exit(frame, way.To.Portal.Frame, walker).Place
		local told = passer.Told
		if way.From ~= passer.From or not told or (told - exit).Magnitude > 3 or now - passer.ToldAt > 4 then
			passer.From, passer.To, passer.Told, passer.ToldAt = way.From, way.To, exit, now
			Allowances.MayGo(player, frame.Position, exit)
		end
		if isAhead then
			passer.HeadsAt = now
			-- By then they have fallen the rest of the way as well.
			local fast = math.min(speedAt(passer.Speed, place, way.From) * 1.08 + 4, Holes.FASTEST)
			local isUp = way.To.Portal.Frame.LookVector.Y > 0.5
			if (isUp or fast > 24) and (fast > passer.Allowed + 0.5 or (isUp and not passer.IsUp)) then
				passer.Allowed, passer.AllowedAt = math.max(fast, passer.Allowed), now
				passer.IsUp = passer.IsUp or isUp
				local allows: Effects.Allows = {
					Limits = Holes.Limits(passer.Allowed, passer.IsUp, Workspace.Gravity) :: any,
				}
				if not Effects.SetAllows(player, EFFECT, allows) then
					Effects.Start(player, EFFECT, function(): () -> ()
						return function() end
					end, false, allows)
				end
			end
		end
	end

	if passer.Allowed == 0 and not passer.Home then
		if #all == 0 then
			forget(player)
		end
		return
	end
	local height = Readings.HeightOverGround(parts, Readings.SolidParams())
	local isOver = passer.Allowed > 0 and now - passer.AllowedAt > LONGEST
	passer.Stands = if height and height < STANDING then passer.Stands + dt else 0
	local home = passer.Home
	local isLost = home ~= nil and not height and place.Y < home.Y - LOST and velocity.Y < -FALLS
	if home and isLost and Lift.IsFree(player, EFFECT) then
		-- They were thrown off the map.
		Characters.Teleport(player, home, "kept")
		isOver = true
	elseif passer.Stands >= STANDS or (not home and now - passer.HeadsAt > GIVES_UP) then
		-- The latter when they never went in.
		isOver = true
	end
	if isOver or not Lift.IsFree(player, EFFECT) then
		passer.Home, passer.Carried = nil, 0
		if passer.Allowed > 0 and (now - passer.HeadsAt > STANDS or not Lift.IsFree(player, EFFECT)) then
			stopAllowing(player, passer)
		end
	end
end

--- Closes the portals of somebody who went where others can't follow, see the top.
local function followHolder(holder: Player, pair: Pair, dt: number)
	local parts = Characters.Get(holder)
	if not parts then
		return
	end
	local place, last = parts.Root.Position, pair.Last
	pair.Last = place
	if not last then
		return
	end
	local went = (place - last).Magnitude
	if went < 0.05 then
		return
	end
	local isMoved = went > JUMPS + Holes.FASTEST * dt
	local isThrough = not isMoved
		and (Workspace:Raycast(last, place - last, Readings.SolidParams()) ~= nil or hasDoor(last, place))
	if isMoved or isThrough then
		Portals.Close(holder)
		if Portals.OnClosed then
			Portals.OnClosed(
				holder,
				if isMoved
					then "Your portals closed because you were moved somewhere else."
					else "Your portals closed because you went through a door or a wall."
			)
		end
	end
end

------------------------------------------------------------------------------------- copies and things

--- Notes that a copy or a thing has gone through. The more often it does, the longer it waits until the next time, or something
--- that falls from one into the other would do so for ever.
local function rest(what: any, now: number)
	local round = rounds[what]
	if not round or now - round.At > NEW then
		round = { Count = 0, At = now }
		rounds[what] = round
	end
	rested[what] = now + math.min(RESTS * SLOWER ^ round.Count, SLOWEST)
	round.Count, round.At = round.Count + 1, now
end

local function passCopies(all: { Way }, now: number, dt: number)
	for _, copy in Copies.GetAll() do
		if Copies.IsHeld(copy) then
			copiesAt[copy] = nil
			continue
		end
		local place, facing = Copies.PlaceOf(copy)
		local before = copiesAt[copy] or place
		copiesAt[copy] = place
		if (rested[copy] or 0) > now then
			continue
		end
		local thrown = if Copies.Stands(copy) then Vector3.zero else copy.Speed
		local speed = (place - before) / dt
		if thrown.Magnitude > speed.Magnitude or speed.Magnitude > math.max(RUNS, thrown.Magnitude * 1.5) then
			-- The latter when something has put it here.
			speed = thrown
		end
		for _, way in all do
			local frame = way.From.Portal.Frame
			if (frame.Position - place).Magnitude > NEAR + speed.Magnitude * 2 * dt then
				continue
			end
			local walker = {
				Place = place,
				Velocity = speed,
				Look = CFrame.Angles(0, facing, 0).LookVector,
				Standing = copy.Foot,
			}
			if Holes.Enters(frame, walker, dt * 1.5) then
				local exit = Holes.Exit(frame, way.To.Portal.Frame, walker)
				local look = exit.Look
				if not isFree(exit.Place, copy.Foot) then
					rested[copy] = now + RESTS
				elseif Copies.Emerge(copy, exit.Place, math.atan2(-look.X, -look.Z), exit.Velocity) then
					rest(copy, now)
					copiesAt[copy] = exit.Place
					notePass(way.From, way.To)
				end
				break
			end
		end
	end
end

local function passThings(all: { Way }, now: number)
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = bodies()
	overlap.MaxParts = 40
	for _, way in all do
		local frame, other = way.From.Portal.Frame, way.To.Portal.Frame
		local out = frame.LookVector
		local box = CFrame.new(out * TOUCHES) * frame
		for _, part in Workspace:GetPartBoundsInBox(box, Vector3.new(WIDE, TALL, 2 * TOUCHES), overlap) do
			local root = part.AssemblyRootPart
			if part.Anchored or not root or (rested[root] or 0) > now then
				continue
			end
			rested[root] = now + 0.05
			local size = root.Size
			local velocity = root.AssemblyLinearVelocity
			local spot = frame:PointToObjectSpace(root.Position)
			local half = math.max(size.X, size.Y, size.Z) / 2
			if
				2 * half > SMALL
				or not Holes.IsWithin(spot.X, spot.Y, 0)
				or -spot.Z > half + 0.5 + math.max(-velocity:Dot(out), 0) * OFTEN * 1.5
				or (out.Y < 0.6 and velocity:Dot(out) > -1)
				or not Loose.MayPass(root)
			then
				continue
			end
			local through = Holes.Through(frame, other)
			local ahead = other.LookVector
			local new = through:VectorToWorldSpace(velocity)
			local along = new:Dot(ahead)
			new += ahead * (math.max(along, if ahead.Y > 0.6 then Holes.LEAVES else 8) - along)
			new = Holes.Aside(other, new)
			local place = other.Position
				+ ahead * (half + 0.4)
				- other.RightVector * spot.X * 0.6
				+ other.UpVector * spot.Y * 0.6
			local spin = through:VectorToWorldSpace(root.AssemblyAngularVelocity)
			root:SetNetworkOwner(nil)
			root.CFrame = CFrame.new(place) * (through * root.CFrame).Rotation
			root.AssemblyLinearVelocity = if new.Magnitude > Holes.FASTEST
				then new.Unit * Holes.FASTEST
				else new
			root.AssemblyAngularVelocity = spin
			rest(root, now)
			notePass(way.From, way.To)
			task.delay(RESTS, Loose.LetGo, root)
		end
	end
end

--- Where a straight way of something small goes through a portal: after how many studs, and from where and which way it goes on. Nil
--- when it doesn't within so many.
function Portals.Cross(from: Vector3, way: Vector3, length: number): (number?, Vector3, Vector3)
	local found, least = nil, length
	for _, one in eachOpen() do
		local at = Holes.Crosses(one.From.Portal.Frame, from, way, least)
		if at then
			found, least = one, at
		end
	end
	if not found then
		return nil, from, way
	end
	notePass(found.From, found.To)
	local through = Holes.Through(found.From.Portal.Frame, found.To.Portal.Frame)
	local new = through:VectorToWorldSpace(way)
	return least, through * (from + way * least) + new * 0.1, new
end

------------------------------------------------------------------------------------- at all times

--- Closes those whose wall has moved, or is gone.
local function checkWalls()
	for _, pair in pairsOf do
		for _, open in { pair.First, pair.Second } :: { Open } do
			local part = open.Part
			if
				part:IsA("Terrain")
				or (
					part:IsDescendantOf(Workspace)
					and part.CanCollide
					and part.Anchored
					and part.CFrame == open.At
				)
			then
				continue
			end
			if pair.First == open then
				pair.First = nil
			else
				pair.Second = nil
			end
			close(open)
		end
	end
end

function step()
	local now = os.clock()
	if now - steppedAt < OFTEN then
		return
	end
	local dt = math.min(now - steppedAt, 0.25)
	steppedAt = now
	if now - checkedAt >= CHECKS then
		checkedAt = now
		checkWalls()
		local isForEveryone = Settings.Gadgets.PortalsForEveryone
		if params.ForEveryone ~= isForEveryone then
			params.ForEveryone = isForEveryone
			audience.Send({ ForEveryone = isForEveryone })
		end
	end
	local all = eachOpen()
	if #all > 0 then
		passCopies(all, now, dt)
		passThings(all, now)
	end
	if now - lookedAt >= LOOKS then
		local since = math.min(now - lookedAt, 0.5)
		lookedAt = now
		for _, player in Players:GetPlayers() do
			lookAtPerson(player, all, now, since)
		end
		for holder, pair in table.clone(pairsOf) do
			followHolder(holder, pair, since)
		end
	end
	if not next(pairsOf) and not next(passers) and stepping then
		stepping:Disconnect()
		stepping = nil
		table.clear(copiesAt)
		table.clear(rounds)
	end
end

Players.PlayerRemoving:Connect(function(player)
	forget(player)
	Portals.Close(player)
end)

return Portals
