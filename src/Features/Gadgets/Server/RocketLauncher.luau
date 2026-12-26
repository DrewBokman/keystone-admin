--!strict
--[[
	The rocket launcher: a tool whose rockets fly for everyone to see, and go off where they hit something. The request is
	"rocket".

	There is no rocket in the world. The server flies it along a line, looks a moment ahead for what it will hit, and tells
	every device when and where that is. So everybody sees the same, and the fire, the smoke and the pieces are only drawn,
	see Client/Effects/Rockets. Nothing of the map is damaged or moved.

	People around it are hurt like by the lightning staff, less farther away, and pushed, see Blast. Only those who rank below
	whoever gave the launcher and whom god mode, a force field or a wall doesn't protect. Its holder is never hurt, but pushed
	harder, so they can jump with it. The dancing copies of people are hurt and thrown as well, and fall apart in the end.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Aim = require("@Server/Services/Aim")
local Audience = require("@Server/Services/Audience")
local Blast = require("@Server/Services/Blast")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Dangers = require("@Server/Services/Dangers")
local Disguise = require("@Shared/Disguise")
local Portals = require("./Portals")
local PowerTools = require("@Server/Services/PowerTools")
local Readings = require("@Server/Services/Readings")
local ToolModel = require("@Server/Services/ToolModel")
local ToolShows = require("@Features/Gadgets/Shared/ToolShows")

type Flying = {
	Rocket: ToolShows.Rocket,
	Grant: PowerTools.Grant,
	Rays: RaycastParams,
	--- Studs of its way that have been looked at.
	Seen: number,
	--- The part of it that it is on: since how many studs, from where and which way.
	Leg: ToolShows.Leg,
}

local RocketLauncher = {
	COMMAND = "rocketlauncher",
	--- Seconds until the next rocket is loaded.
	COOLDOWN = 2.4,
}

--- Studs that one flies until it goes off by itself.
local REACH = 600
--- Seconds that the server looks ahead. By then every device has heard where it goes off.
local AHEAD = 0.25
--- Portals that it flies through at most, and studs that one can be behind what it is on.
local MOST_LEGS, FLUSH = 12, 0.3
--- Studs from somebody's middle in which one hits them.
local TOUCH = 2.6
--- In the whole server: rockets in the air, and launches at once and per second.
local MOST, MOST_LAUNCHES, LAUNCHES_PER_SECOND = 16, 8, 4
--- Where the end of the tube is, from the holder's middle.
local MUZZLE = Vector3.new(1.3, 1.6, -3.4)
--- Studs per second that people are pushed with next to it, to the side and up. The second are for its holder.
local OUT, UP = 48, 42
local OWN_OUT, OWN_UP = 34, 78
--- The least of it that is worth a push.
local LEAST_PUSH = 0.3
--- Seconds after one that bots keep running from it.
local SCARES = 1.5

local OLIVE, DARK, TRIM, RED, BRASS, INSIDE =
	Color3.fromRGB(86, 98, 66),
	Color3.fromRGB(44, 48, 42),
	Color3.fromRGB(232, 196, 84),
	Color3.fromRGB(206, 58, 44),
	Color3.fromRGB(206, 168, 92),
	Color3.fromRGB(16, 17, 16)

local rockets: { ToolShows.Rocket } = {}
local flying: { [number]: Flying } = {}
local audience = Audience.new("Rockets", { Rockets = rockets })
local mayLaunch = PowerTools.NewBudget(MOST_LAUNCHES, LAUNCHES_PER_SECOND)
local lastId = 0
local random = Random.new()
local stepping: RBXScriptConnection? = nil

--- A tube over the shoulder with a flared back, and a rocket whose tip looks out of it. Devices slide a new one in.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Rocket Launcher",
		ToolTip = "Click to fire a rocket",
		Grip = CFrame.new(0, -0.3, 0),
	})
	local metal, plastic = Enum.Material.Metal, Enum.Material.SmoothPlastic
	model.Add("Handle", { Size = Vector3.new(0.28, 0.9, 0.36), Color = DARK, Material = plastic })
	local detail = Disguise.Get("KeystoneGun")
	local cylinder = Enum.PartType.Cylinder
	local along = CFrame.Angles(0, math.pi / 2, 0)
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	)
		return model.Add(
			detail,
			{ Size = size, CFrame = at, Color = color, Material = material, Shape = shape }
		)
	end
	add(Vector3.new(4.4, 0.8, 0.8), CFrame.new(0, 0.86, 0.2) * along, OLIVE, plastic, cylinder)
	add(Vector3.new(0.3, 0.96, 0.96), CFrame.new(0, 0.86, -1.95) * along, DARK, metal, cylinder)
	add(Vector3.new(0.14, 0.86, 0.86), CFrame.new(0, 0.86, -1.5) * along, TRIM, plastic, cylinder)
	add(Vector3.new(0.14, 0.86, 0.86), CFrame.new(0, 0.86, 1.6) * along, TRIM, plastic, cylinder)
	add(Vector3.new(0.35, 1, 1), CFrame.new(0, 0.86, 2.4) * along, DARK, metal, cylinder)
	add(Vector3.new(0.3, 1.2, 1.2), CFrame.new(0, 0.86, 2.68) * along, DARK, metal, cylinder)
	-- What looks like the inside of it, at the back.
	add(Vector3.new(0.04, 0.84, 0.84), CFrame.new(0, 0.86, 2.83) * along, INSIDE, plastic, cylinder)
	add(Vector3.new(0.5, 0.2, 1.1), CFrame.new(0, 0.4, 0.9), DARK, plastic)
	add(Vector3.new(0.24, 0.62, 0.3), CFrame.new(0, 0.2, -1.05), DARK, plastic)
	add(Vector3.new(0.14, 0.1, 0.5), CFrame.new(0, 0.2, -0.36) * CFrame.Angles(0.25, 0, 0), DARK, plastic)
	-- The sight, on the side that the holder looks from.
	add(Vector3.new(0.12, 0.2, 0.3), CFrame.new(-0.44, 1.16, -0.5), DARK, metal)
	add(Vector3.new(0.7, 0.3, 0.3), CFrame.new(-0.5, 1.36, -0.5) * along, DARK, metal, cylinder)
	local red =
		add(Vector3.new(0.06, 0.24, 0.24), CFrame.new(-0.5, 1.36, -0.86) * along, RED, Enum.Material.Neon)
	red.Shape = cylinder

	local rocket = Disguise.Get("KeystoneRocket")
	model.Add(rocket, {
		Size = Vector3.new(0.9, 0.56, 0.56),
		CFrame = CFrame.new(0, 0.86, -2) * along,
		Color = BRASS,
		Material = metal,
		Shape = cylinder,
		Moves = true,
	})
	for index, size in { 0.6, 0.52, 0.4, 0.22 } do
		model.Add(rocket, {
			Size = Vector3.new(0.2, size, size),
			CFrame = CFrame.new(0, 0.86, -2.37 - index * 0.17) * along,
			Color = RED,
			Material = plastic,
			Shape = cylinder,
			Moves = true,
		})
	end
	return model.Tool
end

--- What it does to everyone near when it goes off.
local function explode(flight: Flying, burst: ToolShows.Burst)
	local grant, place = flight.Grant, burst.Place
	--- Which way somebody is thrown.
	local function wayTo(middle: Vector3): Vector3
		local away = (middle - place) * Vector3.new(1, 0, 1)
		return if away.Magnitude > 0.5 then away.Unit else Vector3.zero
	end
	local function push(player: Player, parts: Characters.Parts, share: number, out: number, up: number)
		if share >= LEAST_PUSH then
			Blast.Push(player, parts, wayTo(parts.Root.Position) * out * share, up * share)
		end
	end
	for _, reached in PowerTools.Reach(grant, place, burst.Normal, ToolShows.BLAST_RADIUS) do
		if grant.Power > 0 then
			reached.Parts.Humanoid:TakeDamage(grant.Power * reached.Share)
		end
		if reached.Parts.Humanoid.Health > 0 then
			push(reached.Player, reached.Parts, reached.Share, OUT, UP)
		end
	end
	for _, reached in PowerTools.ReachCopies(grant, place, burst.Normal, ToolShows.BLAST_RADIUS) do
		local share = reached.Share
		local speed = wayTo((Copies.PlaceOf(reached.Copy))) * OUT * share + Vector3.new(0, UP * share, 0)
		Copies.Hurt(reached.Copy, grant.Power * share, if share >= LEAST_PUSH then speed else nil)
	end
	local holder = grant.Player
	local own = if PowerTools.IsActive(grant) then Characters.Get(holder) else nil
	if own then
		local share = PowerTools.GetShare(own, place, ToolShows.BLAST_RADIUS)
		if PowerTools.IsFree(place + (burst.Normal or Vector3.zero), own) then
			push(holder, own, share, OWN_OUT, OWN_UP)
		end
	end
end

--- Notes where one goes off, and tells everyone unless they get to know the rocket only now.
local function setBurst(flight: Flying, burst: ToolShows.Burst, isNew: boolean)
	local rocket = flight.Rocket
	rocket.Burst = burst
	flying[rocket.Id] = nil
	if not isNew then
		audience.Send({ Id = rocket.Id, Burst = burst })
	end
	local left = math.max(burst.At - Workspace:GetServerTimeNow(), 0)
	task.delay(left, explode, flight, burst)
	Dangers.Note(rocket, burst.Place, ToolShows.BLAST_RADIUS, left + SCARES)
	task.delay(left + ToolShows.BLAST_OVER, function()
		Audience.Forget(rockets, rocket)
	end)
end

--- Looks at the way of a rocket up to a moment from now.
local function look(flight: Flying, isNew: boolean)
	local rocket = flight.Rocket
	local now = Workspace:GetServerTimeNow()
	local to = math.min((now + AHEAD - rocket.At) * ToolShows.ROCKET_SPEED, REACH)
	while flight.Seen < to do
		local from, leg = flight.Seen, flight.Leg
		local start = leg.From + leg.Way * (from - leg.Since)
		local hit = Aim.Cast(start, leg.Way * (to - from), flight.Rays, function(part)
			-- A wall stops it even if nobody sees that. Whom nobody can see isn't given away by it.
			return if Aim.IsBody(part) then Aim.IsSeen(part) else part.CanCollide
		end)
		local length = if hit then (hit.Position - start).Magnitude else to - from
		local who, copy, along = Aim.FindBody(rocket.Holder, start, leg.Way, length, TOUCH)
		-- A portal lies on what the rocket would hit otherwise.
		local mayBend = #rocket.Legs < MOST_LEGS
		local reach = if who or copy then along else length + FLUSH
		local at, newFrom, newWay = nil :: number?, start, leg.Way
		if mayBend then
			at, newFrom, newWay = Portals.Cross(start, leg.Way, reach)
		end
		if at then
			local new: ToolShows.Leg = { Since = from + at, From = newFrom, Way = newWay }
			table.insert(rocket.Legs, new)
			flight.Leg, flight.Seen = new, from + at + 0.01
			if not isNew then
				audience.Send({ Id = rocket.Id, Leg = new })
			end
			continue
		end
		flight.Seen = to
		local ends: number? = nil
		local normal: Vector3? = nil
		if who or copy then
			ends = from + math.max(along - 1, 0)
		elseif hit then
			ends, normal = from + length, hit.Normal
		elseif to >= REACH then
			ends = REACH
		end
		if ends then
			local burst: ToolShows.Burst = {
				Place = leg.From + leg.Way * (ends - leg.Since),
				Normal = normal,
				At = rocket.At + ends / ToolShows.ROCKET_SPEED,
			}
			setBurst(flight, burst, isNew)
		end
		return
	end
end

local function step()
	for _, flight in table.clone(flying) do
		look(flight, false)
	end
	if stepping and next(flying) == nil then
		stepping:Disconnect()
		stepping = nil
	end
end

local function launch(grant: PowerTools.Grant, parts: Characters.Parts, aim: Aim.Aim): any
	local count = 0
	for _ in flying do
		count += 1
	end
	if count >= MOST or not mayLaunch() then
		return PowerTools.Refuse("There are a lot of rockets in the air already. Try again in a moment.")
	end
	-- It flies from the tube to what the camera points at.
	local params = Aim.ParamsWithout(parts.Character)
	local start = Aim.StartOf(aim, parts.Root)
	local hit = Aim.Cast(start, aim.Direction * REACH, params)
	local copy, along = Copies.Find(
		start,
		aim.Direction,
		if hit then (hit.Position - start).Magnitude else REACH,
		Copies.BODY
	)
	local goal = if hit and not copy then hit.Position else start + aim.Direction * along
	local level = aim.Direction * Vector3.new(1, 0, 1)
	local facing = if level.Magnitude > 0.01
		then CFrame.lookAt(Vector3.zero, level)
		else parts.Root.CFrame.Rotation
	local from = parts.Root.Position + facing * (MUZZLE * parts.Character:GetScale())
	-- Not from inside of a wall that they stand at.
	local wall = Workspace:Raycast(parts.Root.Position, from - parts.Root.Position, Readings.SolidParams())
	local way = goal - from
	if wall or way.Magnitude < 1 or way:Dot(aim.Direction) <= 0 then
		from, way = parts.Root.Position + Vector3.yAxis, aim.Direction
	end

	lastId += 1
	local now = Workspace:GetServerTimeNow()
	grant.Ready = now + RocketLauncher.COOLDOWN
	local rocket: ToolShows.Rocket = {
		Id = lastId,
		Holder = grant.Player,
		From = from,
		Way = way.Unit,
		At = now,
		Ready = grant.Ready,
		Seed = random:NextInteger(1, 1e6),
		Legs = {},
	}
	local flight: Flying = {
		Rocket = rocket,
		Grant = grant,
		Rays = params,
		Seen = 0,
		Leg = { Since = 0, From = from, Way = rocket.Way },
	}
	table.insert(rockets, rocket)
	flying[rocket.Id] = flight
	audience.Wake()
	look(flight, true)
	audience.Send({ Rocket = rocket })
	stepping = stepping or RunService.Heartbeat:Connect(step)
	return { Ok = true }
end

local tools = PowerTools.Define({
	Effect = "RocketLauncher",
	Params = { Cooldown = RocketLauncher.COOLDOWN },
	Command = RocketLauncher.COMMAND,
	Request = "rocket",
	Noun = "rocket launcher",
	Build = build,
	Given = function(grant)
		audience.Hold(grant.Player)
	end,
	Taken = function(grant)
		audience.Release(grant.Player)
	end,
	Use = launch,
})
RocketLauncher.Give = tools.Give
RocketLauncher.Take = tools.Take

return RocketLauncher
