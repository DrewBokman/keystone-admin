--!nocheck
--[[
	A piece of a town for floods, and as much physics as it takes to see where the water takes somebody. The harness has none, so
	`live` moves people as Roblox would: by the constraints on their body, by gravity, by walking and jumping, and not through
	walls. It isn't Roblox: bodies are boxes that don't bounce, and nothing is said about how it feels.

		local map = FloodMap.new()
		local bob = map.join(map.people.bob, -60, 0)     -- boots his device
		map.flood("flood")
		map.live(30, function(t) ... end)

	`map.show("tsunami 3 east", "Tsunami")` does the same with whatever else rolls over a map, and gives its Shared/Surge.

	The wave runs to +X, from far out in -X. There are, along its way (x) and to its right (z):

		a house 26 studs wide and 22 high                               (0, 0)
		a wall across the way with a corner at both ends, open to -X    x = 120, z = 140
		a yard with walls all around that nobody can jump over          (0, 260)
		a row of posts                                                  (60, 60..100)
		a floor that ends at x = 500
]]

local BotMap = require("./BotMap")
local Harness = require("./Harness")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local State = Enum.HumanoidStateType

local FloodMap = {}

--- Seconds of a step.
FloodMap.STEP = 1 / 30
--- Half of how wide a body is, and studs from its middle to the ground when it lies there.
local WIDE, LYING = 1, 0.6

--- What devices draw here.
local SMALL = {
	Near = 4,
	Far = 4,
	Foam = 1,
	Glints = 1,
	Lumps = 3,
	Spray = 1,
	Walls = 1,
	Debris = 1,
	Stains = 1,
	Murk = 1,
	Shafts = 0,
}

local function town(world)
	local function part(name, position, size)
		BotMap.part(world, name, position, size)
	end
	part("House", Vector3.new(0, 11, 0), Vector3.new(26, 22, 26))
	part("Trap", Vector3.new(120, 20, 140), Vector3.new(2, 40, 40))
	part("Trap", Vector3.new(105, 20, 121), Vector3.new(30, 40, 2))
	part("Trap", Vector3.new(105, 20, 159), Vector3.new(30, 40, 2))
	for _, side in { -1, 1 } do
		part("Yard", Vector3.new(15 * side, 6, 260), Vector3.new(2, 12, 32))
		part("Yard", Vector3.new(0, 6, 260 + 15 * side), Vector3.new(32, 12, 2))
	end
	for z = 60, 100, 8 do
		part("Post", Vector3.new(60, 6, z), Vector3.new(1, 12, 1))
	end
end

--- What `simulate` needs to know about somebody. It has Velocity, and can be told to Walk.
function FloodMap.body(world, player, client)
	local body = {
		Player = player,
		Client = client,
		Velocity = Vector3.zero,
		--- How often the humanoid jumped by itself while it swam.
		Jumps = 0,
		Lowest = math.huge,
		Highest = -math.huge,
	}
	--- The way they walk or swim, over the ground, or nil.
	function body.Walk(way)
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CFrame = CFrame.lookAt(
				player.Character.HumanoidRootPart.Position,
				player.Character.HumanoidRootPart.Position + (way or Vector3.xAxis)
			)
			player.Character.Humanoid:Move(way or Vector3.zero)
		end)
	end
	function body.Root()
		return player.Character.HumanoidRootPart
	end
	function body.Health()
		return player.Character.Humanoid.Health
	end
	--- What the water moves them with.
	function body.Movers()
		return client:run(function()
			local at = body.Root():FindFirstChild("KeystoneSwim")
			if at then
				return at:FindFirstChildOfClass("LinearVelocity"),
					at:FindFirstChildOfClass("AlignOrientation")
			end
			return nil, nil
		end)
	end
	return body
end

--- One step of somebody's body.
function FloodMap.simulate(world, body, dt)
	local player = body.Player
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 or root.Anchored or humanoid.SeatPart then
		return
	end
	body.Client:run(function()
		local params = world:env().RaycastParams.new()
		params.FilterDescendantsInstances = { character }
		params.RespectCanCollide = true
		local workspace = world.game.Workspace
		local function cast(from, way)
			return workspace:Raycast(from, way, params)
		end
		local place, velocity = root.Position, root.AssemblyLinearVelocity
		local mover, turner = body.Movers()
		local state = humanoid:GetState()
		local isLimp = state == State.Physics
		local isSwimming = state == State.Swimming
		local standing = root.Size.Y / 2 + humanoid.HipHeight
		if character:FindFirstChild("Left Leg") then
			standing += 2
		end
		local foot = if isLimp
			then LYING + (standing - LYING) * math.abs(root.CFrame.UpVector.Y)
			else standing
		local ground = cast(place, Vector3.new(0, -(foot + 0.3), 0))
		local isGrounded = ground ~= nil and velocity.Y < 1
		-- Walking, which the constraint wins against.
		if not isLimp and not isSwimming and isGrounded then
			local goal = humanoid.MoveDirection * humanoid.WalkSpeed
			velocity = Vector3.new(goal.X, velocity.Y, goal.Z)
			if humanoid.Jump and humanoid:GetStateEnabled(State.Jumping) then
				humanoid:ChangeState(State.Jumping)
				velocity = Vector3.new(velocity.X, 50, velocity.Z)
				isGrounded = false
			elseif state == State.Freefall or state == State.Jumping or state == State.GettingUp then
				humanoid:ChangeState(State.Running)
			end
		end
		if not isLimp and not isSwimming and not isGrounded and humanoid.MoveDirection.Magnitude > 0 then
			-- Whoever falls can still steer.
			local way = humanoid.MoveDirection * humanoid.WalkSpeed - velocity * Vector3.new(1, 0, 1)
			velocity += if way.Magnitude > 60 * dt then way.Unit * 60 * dt else way
		end
		if isSwimming and humanoid.Jump and humanoid:GetStateEnabled(State.Jumping) then
			-- At the surface Roblox may let a swimmer jump by itself.
			body.Jumps += 1
			humanoid:ChangeState(State.Jumping)
			velocity = Vector3.new(velocity.X, 50, velocity.Z)
		end
		if not isSwimming or not (mover and mover.Enabled) then
			velocity -= Vector3.new(0, workspace.Gravity * dt, 0)
		end
		if mover and mover.Enabled then
			local most = mover.MaxAxesForce / root.AssemblyMass * dt
			local way = mover.VectorVelocity - velocity
			velocity += Vector3.new(
				math.clamp(way.X, -most.X, most.X),
				math.clamp(way.Y, -most.Y, most.Y),
				math.clamp(way.Z, -most.Z, most.Z)
			)
		end
		-- Walls, at three heights.
		for _ = 1, 2 do
			local flat = velocity * Vector3.new(1, 0, 1)
			if flat.Magnitude < 0.01 then
				break
			end
			for _, up in { -0.8 * math.min(foot, 2.5), 0, 1.5 } do
				local hit = cast(place + Vector3.new(0, up, 0), flat * dt + flat.Unit * WIDE)
				if hit and hit.Normal.Y < 0.5 then
					local into = velocity:Dot(hit.Normal)
					if into < 0 then
						velocity -= hit.Normal * into
					end
					break
				end
			end
		end
		local rise = velocity.Y * dt
		if rise > 0 then
			local above = cast(place, Vector3.new(0, rise + 2, 0))
			if above then
				rise, velocity = 0, Vector3.new(velocity.X, 0, velocity.Z)
			end
		else
			local below =
				cast(place + Vector3.new(velocity.X, 0, velocity.Z) * dt, Vector3.new(0, rise - foot, 0))
			if below then
				rise = below.Position.Y + foot - place.Y
				velocity = Vector3.new(velocity.X, 0, velocity.Z)
			end
		end
		local rotation = root.CFrame.Rotation
		if turner and turner.Enabled then
			rotation = turner.CFrame.Rotation
		elseif not isLimp then
			local look = humanoid.MoveDirection
			if look.Magnitude < 0.1 then
				look = rotation.LookVector * Vector3.new(1, 0, 1)
			end
			if look.Magnitude < 0.1 then
				look = Vector3.new(1, 0, 0)
			end
			rotation = CFrame.lookAlong(Vector3.zero, look)
		end
		character:PivotTo(rotation + place + Vector3.new(velocity.X * dt, rise, velocity.Z * dt))
		root.AssemblyLinearVelocity = velocity
		body.Velocity = velocity
		body.Lowest = math.min(body.Lowest, root.Position.Y)
		body.Highest = math.max(body.Highest, root.Position.Y)
	end)
end

--- Options are those of ShowWorld.start, and town, which is false for an empty map.
function FloodMap.new(options)
	options = options or {}
	options.cooldowns = { "flood", "tsunami", "avalanche" }
	options.floor = options.floor or 1000
	local build = options.build
	options.build = function(world)
		if options.town ~= false then
			town(world)
		end
		if build then
			build(world)
		end
	end
	local world, people = ShowWorld.start(options)
	local map = { world = world, people = people, bodies = {} }
	-- They look at where it comes from.
	people.owner.Character:PivotTo(CFrame.lookAlong(Vector3.new(0, 25, 0), Vector3.new(-1, 0, 0)))
	for index, name in { "admin", "other", "mod", "bob" } do
		ShowWorld.put(people[name], -40, 200 + 12 * index)
	end
	map.Timeline = world:require(world.root.proxy.Shared.Surge.FloodTimeline)

	--- Boots somebody's device and puts them somewhere. Returns their body.
	function map.join(player, x, z, y)
		player.Character:PivotTo(CFrame.new(x, 3 + (y or 0), z))
		local client = world:bootClient(player)
		world:run(0.5)
		local body = FloodMap.body(world, player, client)
		table.insert(map.bodies, body)
		return body
	end

	--- Starts one whose wave runs to +X.
	function map.flood(line, by)
		map.show(line or "flood", "Flood", by)
		return map.params
	end

	--- The same for anything that rolls over the map, named like its effect.
	function map.show(line, effect, by)
		ShowWorld.succeed(world, by or people.owner, line)
		local updates = ShowWorld.told(world, people.owner, effect)
		map.params = updates[#updates].Params
		map.surge =
			world:require(Harness.find(world.root.proxy, "Shared", `{effect}Timeline`)).surge(map.params)
		-- What it looks like takes long and is tested elsewhere.
		for _, body in map.bodies do
			body.Client:run(function()
				local tiers =
					body.Client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Surge.Tiers)
				for _, tier in tiers.All do
					for name, most in SMALL do
						tier[name] = most
					end
				end
			end)
		end
		return map.surge
	end

	function map.now()
		return world.game.Workspace:GetServerTimeNow() - map.params.At
	end

	--- Seconds at which the wave is somewhere.
	function map.arrival(place)
		local at = map.surge.Frame:PointToObjectSpace(place)
		for t = 0, 60, 0.02 do
			if map.surge.Since(at.X, at.Z, t) > 0 then
				return t
			end
		end
		error("the wave never gets there")
	end

	--- Lets time pass. After is called after every step with the seconds since the beginning of the flood.
	function map.live(seconds, after)
		for _ = 1, math.ceil(seconds / FloodMap.STEP - 1e-6) do
			world:step(FloodMap.STEP)
			for _, body in map.bodies do
				FloodMap.simulate(world, body, FloodMap.STEP)
			end
			for _, copy in world.game.Workspace:GetChildren() do
				if copy.Name == Harness.nameOf(world, "KeystoneCopy") then
					FloodMap.pull(copy, FloodMap.STEP)
				end
			end
			if after then
				after(map.params and map.now() or 0)
			end
		end
	end
	--- The same until so many seconds after the beginning.
	function map.liveTo(t, after)
		map.live(math.max(t - map.now(), 0), after)
	end

	return map
end

--- One step of a clone or a bot, which has no walls and goes where it is pulled.
function FloodMap.pull(copy, dt)
	local root = copy:FindFirstChild("HumanoidRootPart")
	local pull = root and root:FindFirstChildWhichIsA("AlignPosition", true)
	local turn = root and root:FindFirstChildWhichIsA("AlignOrientation", true)
	if not pull or not turn or root.Anchored then
		return
	end
	local way = pull.Position - root.Position
	if not pull.RigidityEnabled then
		-- As far as it responds in that time.
		way *= 1 - math.exp(-pull.Responsiveness * dt)
		local most = pull.MaxVelocity * dt
		way = if way.Magnitude > most then way.Unit * most else way
	end
	local share = if turn.RigidityEnabled then 1 else 1 - math.exp(-turn.Responsiveness * dt)
	root.CFrame = root.CFrame.Rotation:Lerp(turn.CFrame.Rotation, share) + (root.Position + way)
end

return FloodMap
