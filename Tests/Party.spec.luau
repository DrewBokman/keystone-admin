--[[
	Commands/Party and Commands/Weather, with their client effects and the poll window. The harness
	has no physics, so these check what the engine is told to do, and move characters themselves.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector2, Vector3 = Types.CFrame, Types.Enum, Types.Vector2, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, BOB, ANN = 1, 10, 30, 31
local MOON = 1 / 6

local function create(world, className, properties)
	local instance = Instances.new(world, className).proxy
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent
	return instance
end

--- A server with a floor whose top is at height 0, an owner, an admin, Bob and Ann, standing on it
--- 10 studs from each other.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		filteredWords = { "badword" },
		viewport = options.viewport,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				end
			end
			-- Tests send many commands in no time.
			config.Limits.CommandBurst = 1000
			for _, name in if options.cooldowns then {} else { "roll", "coinflip", "choose", "eightball" } do
				config.Commands[name] = { Cooldown = 0 }
			end
		end,
	})
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(1000, 2, 1000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	world:bootServer()
	world:run(0.5)
	local people = {
		owner = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		admin = world:addPlayer({ Name = "Adam", UserId = ADMIN }),
		bob = world:addPlayer({ Name = "Bob", UserId = BOB }),
		ann = world:addPlayer({ Name = "Ann", UserId = ANN }),
	}
	world:run(0.5)
	for index, player in { people.owner, people.admin, people.bob, people.ann } do
		-- The hip height is 2 and the root is 2 tall.
		player.Character:PivotTo(CFrame.new(index * 10, 3, 0))
	end
	return world, people
end

--- Sends a line as a player. Returns whether it worked, and the message.
local function run(world, player, text)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

local function succeed(world, player, text, expected)
	local ok, message = run(world, player, text)
	assert(ok, `"{text}" failed: {message}`)
	if expected then
		assert(message == expected, `"{text}" answered "{message}", not "{expected}"`)
	end
	return message
end

local function refuse(world, player, text, fragment)
	local ok, message = run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(
		string.find(message, fragment, 1, true),
		`"{text}" was refused with "{message}", which lacks "{fragment}"`
	)
end

--- What the server pushed to a player of one kind, oldest first.
local function pushed(world, player, kind)
	world:run(0.1)
	local payloads = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == kind then
			table.insert(payloads, entry.arguments[2])
		end
	end
	return payloads
end

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function near(actual, expected, what, tolerance)
	local difference = actual - expected
	local distance = if type(difference) == "number" then math.abs(difference) else difference.Magnitude
	if distance > (tolerance or 0.05) then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function root(player)
	return player.Character.HumanoidRootPart
end

local function put(player, x, y, z)
	player.Character:PivotTo(CFrame.new(x, y, z))
end

local function has(player, effect)
	return player:GetAttribute(`Keystone_{effect}`) == true
end

--- Whether it rains or snows for a player. That is nothing others can see.
local function hasWeather(world, player)
	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	assert(not has(player, "Weather"), "the weather is listed as something they have")
	return Effects.Has(player, "Weather")
end

local function respawn(world, player)
	world:await(function()
		player:LoadCharacterAsync()
	end)
	world:run(0.5)
end

--- Everything in the game whose name starts with Keystone, except what is always there.
local function leftovers(world)
	local names = {}
	for _, service in { world.game.Workspace, world.game.Lighting } do
		for _, instance in service:GetDescendants() do
			if string.sub(instance.Name, 1, 8) == "Keystone" then
				table.insert(names, instance.Name)
			end
		end
	end
	return table.concat(names, " ")
end

------------------------------------------------------------------------------------- launch and rocket

test("launch goes up to the height and gently down again, and leaves nothing", function()
	local world, people = start()
	local bob = people.bob
	succeed(world, people.admin, "launch bob 200", "Launched Bob.")
	assert(has(bob, "Launch"))
	local push = root(bob).KeystoneLaunch.LinearVelocity
	expect(push.Enabled, true, "whether it pushes")
	expect(push.LineDirection, Vector3.yAxis, "the direction")
	expect(push.LineVelocity, 150, "the speed")
	assert(push.MaxForce < math.huge, "an endless force could throw others around")
	local shield = bob.Character:FindFirstChild("KeystoneLaunch")
	assert(shield:IsA("ForceField") and not shield.Visible, "nothing protects them")

	put(bob, 30, 150, 0)
	world:run(0.3)
	expect(push.LineVelocity, 150, "the speed below the top")
	put(bob, 30, 204, 0)
	world:run(0.3)
	-- A usual jump lands at 50.
	expect(push.LineVelocity, -40, "the speed after the top")
	for height = 180, 20, -20 do
		put(bob, 30, height, 0)
		world:run(0.2)
		assert(has(bob, "Launch"), `they were let go at {height}`)
	end
	put(bob, 30, 3.5, 0)
	world:run(0.2)
	assert(not has(bob, "Launch"), "it didn't end on the ground")
	assert(shield.Parent, "the protection ended too early")
	world:run(1.2)
	expect(leftovers(world), "", "what is left")
	expect(bob.Character.Humanoid.Health, 100, "their health")
	world:assertNoErrors()
end)

test("launch stops at ceilings and refuses without room", function()
	local world, people = start()
	local roof = create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(30, 1, 30),
		Position = Vector3.new(30, 40.5, 0),
		Parent = world.game.Workspace,
	})
	succeed(world, people.admin, "launch bob 200")
	-- The roof is 37 studs above the root, of which 6 stay free.
	put(people.bob, 30, 34.5, 0)
	world:run(0.2)
	expect(root(people.bob).KeystoneLaunch.LinearVelocity.LineVelocity, -40, "the speed near the roof")
	put(people.bob, 30, 3, 0)
	world:run(0.3)

	roof.Position = Vector3.new(30, 8, 0)
	refuse(world, people.admin, "launch bob", "ceiling right above Bob")
	put(people.ann, 100, 3, 0)
	succeed(world, people.admin, "launch bob,ann", "Launched Ann.")
	world:assertNoErrors()
end)

test("someone who is launched over nothing comes back to where they were", function()
	local world, people = start()
	succeed(world, people.admin, "launch bob 100")
	put(people.bob, 30, 104, 0)
	world:run(0.2)
	put(people.bob, 600, 90, 0)
	world:run(0.2)
	assert(not has(people.bob, "Launch"), "being taken elsewhere ends it")
	put(people.bob, 30, 3, 0)

	succeed(world, people.admin, "launch bob 100")
	put(people.bob, 30, 104, 0)
	world:run(0.2)
	-- The ground goes away.
	world.game.Workspace.Floor.CanCollide = false
	for height = 100, -20, -20 do
		if has(people.bob, "Launch") then
			put(people.bob, 30, height, 0)
			world:run(0.1)
		end
	end
	near(root(people.bob).Position, Vector3.new(30, 3, 0), "where they are")
	assert(not has(people.bob, "Launch"))
	world:assertNoErrors()
end)

test("whoever is held or on their way already isn't launched", function()
	local world, people = start()
	succeed(world, people.admin, "launch bob")
	refuse(world, people.admin, "launch bob", "in the air already")
	succeed(world, people.owner, "freeze ann")
	refuse(world, people.owner, "rocket ann", "frozen")
	succeed(world, people.owner, "rocket ann,adam", "Started a rocket with Adam.")
	refuse(world, people.admin, "launch olga", "not below your role")
	refuse(world, people.admin, "launch bob 501", "can't be higher")
	refuse(world, people.bob, "launch me", "There is no command")
	world:assertNoErrors()
end)

test("a launch lets go of whoever is taken elsewhere on the way up", function()
	local world, people = start()
	succeed(world, people.owner, "launch bob 500")
	put(people.bob, 30, 20, 0)
	world:run(0.2)
	assert(has(people.bob, "Launch"), "it ended on the way up")
	succeed(world, people.owner, "bring bob")
	world:run(0.3)
	assert(not has(people.bob, "Launch"), "it goes on after a teleport")

	succeed(world, people.owner, "launch ann 500 && jail ann")
	world:run(0.3)
	assert(not has(people.ann, "Launch"), "it pushes against the ceiling of the cell")
	local cell = root(people.ann).Position
	world:run(8)
	assert((root(people.ann).Position - cell).Magnitude < 1, "they left the cell")
	succeed(world, people.owner, "unjail ann")
	world:run(0.2)
	expect(leftovers(world), "", "what is left")
	world:assertNoErrors()
end)

test("a change of size doesn't make a launch faster or weaker", function()
	local world, people = start()
	succeed(world, people.owner, "launch bob 500")
	local push = root(people.bob).KeystoneLaunch.LinearVelocity
	local force = push.MaxForce
	succeed(world, people.owner, "giant bob")
	-- As the engine does with constraints when it scales a character.
	push.LineVelocity *= 3
	world:run(0.2)
	expect(push.LineVelocity, 150, "the speed")
	assert(push.MaxForce > force * 20, "it is too weak for a giant")
	world:assertNoErrors()
end)

test("a launch ends with the character and with the player", function()
	local world, people = start()
	succeed(world, people.admin, "launch bob,ann")
	respawn(world, people.bob)
	assert(not has(people.bob, "Launch"), "it came back after a respawn")
	world:removePlayer(people.ann)
	world:run(3)
	expect(leftovers(world), "", "what is left")
	world:assertNoErrors()
end)

test("the rocket is only for show, stops at the top and disappears", function()
	local world, people = start()
	succeed(world, people.admin, "rocket bob", "Started a rocket with Bob.")
	local rocket = people.bob.Character.KeystoneRocket
	for _, part in rocket:GetChildren() do
		assert(part.Massless and not part.CanCollide and not part.CanTouch and not part.CanQuery, part.Name)
		assert(part.WeldConstraint.Part0 == root(people.bob))
	end
	local fire = rocket:FindFirstChildWhichIsA("Fire", true)
	expect(fire.Enabled, true, "the engine")
	put(people.bob, 30, 154, 0)
	world:run(0.2)
	expect(fire.Enabled, false, "the engine at the top")
	put(people.bob, 30, 3, 0)
	world:run(1.5)
	expect(leftovers(world), "", "what is left")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------- bounce and moongravity

test("bounce pushes only from the ground, and survives a respawn", function()
	local world, people = start()
	local bob = people.bob
	succeed(world, people.admin, "bounce bob", "Made Bob bounce.")
	local pushes = 0
	local function watch()
		local push = root(bob).KeystoneBounce.LinearVelocity
		push:GetPropertyChangedSignal("Enabled"):Connect(function()
			pushes += if push.Enabled then 1 else 0
		end)
		return push
	end
	local push = watch()
	world:run(0.15)
	expect(pushes, 1, "the pushes")
	-- Enough for 8 studs.
	near(push.LineVelocity, math.sqrt(2 * 196.2 * 8), "the speed")
	put(bob, 30, 9, 0)
	world:run(1)
	expect(pushes, 1, "the pushes in the air")
	expect(push.Enabled, false, "whether it pushes in the air")
	put(bob, 30, 3, 0)
	world:run(0.3)
	expect(pushes, 2, "the pushes after landing")

	-- Lower gravity needs less for the same height.
	succeed(world, people.admin, "moongravity bob")
	world:run(0.6)
	near(push.LineVelocity, math.sqrt(2 * 196.2 * MOON * 8), "the speed with moon gravity")

	respawn(world, bob)
	assert(has(bob, "Bounce") and root(bob):FindFirstChild("KeystoneBounce"), "it ended with the character")
	succeed(world, people.admin, "unbounce bob", "Removed bounce from Bob.")
	succeed(world, people.admin, "unmoongravity bob", "Removed moon gravity from Bob.")
	refuse(world, people.admin, "unbounce bob", "no bounce")
	world:run(0.5)
	expect(leftovers(world), "", "what is left")
	world:assertNoErrors()
end)

test("moongravity carries five sixths of the weight, whatever that is", function()
	local world, people = start()
	local bob = people.bob
	local workspace = world.game.Workspace
	local function weight()
		local mass = 0
		for _, part in bob.Character:GetDescendants() do
			if part:IsA("BasePart") and not part.Massless then
				mass += part:GetMass()
			end
		end
		return mass * workspace.Gravity
	end
	succeed(world, people.admin, "moongravity bob", "Gave Bob moon gravity.")
	local force = root(bob).KeystoneMoonGravity.VectorForce
	expect(force.RelativeTo, Enum.ActuatorRelativeTo.World, "the direction")
	near(force.Force, Vector3.new(0, weight() * (1 - MOON), 0), "the force", 0.5)

	succeed(world, people.admin, "gravity 100")
	near(force.Force, Vector3.new(0, weight() * (1 - MOON), 0), "the force with less gravity", 0.5)
	succeed(world, people.admin, "gravity")
	local before = force.Force.Y
	create(world, "Part", { Size = Vector3.new(4, 4, 4), Parent = bob.Character })
	world:run(0.6)
	assert(force.Force.Y > before, "it ignores what they carry")
	near(force.Force, Vector3.new(0, weight() * (1 - MOON), 0), "the force with a load", 0.5)

	-- Used twice, it doesn't add up.
	succeed(world, people.admin, "moongravity bob")
	local count = 0
	for _, child in root(bob):GetChildren() do
		count += if child.Name == "KeystoneMoonGravity" then 1 else 0
	end
	expect(count, 1, "the number of forces")
	respawn(world, bob)
	assert(root(bob):FindFirstChild("KeystoneMoonGravity"), "it ended with the character")
	succeed(world, people.admin, "unmoongravity bob")
	expect(leftovers(world), "", "what is left")
	world:removePlayer(bob)
	world:run(1)
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------- slippery, dizzy

test("slippery takes a while to start and to stop, and never goes faster", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local humanoid = people.bob.Character.Humanoid
	local function direction()
		return client:run(function()
			return humanoid.MoveDirection
		end)
	end
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = CFrame.new(30, 14, 12)
	end)
	succeed(world, people.admin, "slippery bob", "Made the ground slippery for Bob.")
	world:run(0.3)
	near(direction(), Vector3.zero, "the direction before walking")
	client:pressKey(Enum.KeyCode.W)
	world:run(0.2)
	local early = direction()
	assert(early.Z < -0.1 and early.Z > -0.6, `after a moment they go {early}`)
	near(early.X, 0, "the direction to the side")
	world:run(4)
	local full = direction()
	assert(full.Magnitude > 0.95 and full.Magnitude <= 1, `they end up going {full}`)
	client:releaseKey(Enum.KeyCode.W)
	world:run(0.3)
	assert(direction().Z < -0.4, "they stopped at once")
	world:run(4)
	near(direction(), Vector3.zero, "the direction long after")

	client:pressKey(Enum.KeyCode.W)
	world:run(1)
	respawn(world, people.bob)
	humanoid = people.bob.Character.Humanoid
	world:run(1)
	assert(direction().Z < -0.4, "it ended with the character")
	succeed(world, people.admin, "unslippery bob", "Removed slippery ground from Bob.")
	world:run(0.2)
	near(direction(), Vector3.zero, "the direction it leaves behind")
	world:assertNoErrors()
end)

test("dizzy tilts the camera a little and slowly, and ends by itself", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local function roll()
		return client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			local _, _, angle = camera.CFrame:ToOrientation()
			-- What Roblox's camera scripts do every frame.
			camera.CFrame = CFrame.new(0, 14, 12)
			return math.deg(angle)
		end)
	end
	client:run(function()
		world.game.Workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
	end)
	roll()
	succeed(world, people.admin, "dizzy bob 8", "Made Bob dizzy.")
	assert(people.bob.Character.Head:FindFirstChild("KeystoneDizzy"), "there are no stars")
	local largest, turns, last, falling = 0, 0, 0, false
	for _ = 1, 60 * 7 do
		world:step(1 / 60)
		local angle = roll()
		largest = math.max(largest, math.abs(angle))
		if (angle < last) ~= falling then
			falling = angle < last
			turns += 1
		end
		assert(math.abs(angle - last) < 1, `it jumped from {last} to {angle}`)
		last = angle
	end
	assert(largest > 3 and largest <= 5.01, `the largest tilt was {largest}`)
	assert(turns <= 6, `it changed direction {turns} times`)

	-- Again before it ends: the first one's end doesn't cut it short.
	succeed(world, people.admin, "dizzy bob 8")
	world:run(3)
	assert(has(people.bob, "Dizzy"), "the first one ended the second")
	world:run(6)
	assert(not has(people.bob, "Dizzy"), "it doesn't end")
	expect(leftovers(world), "", "what is left")

	client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
	succeed(world, people.admin, "dizzy bob 5")
	roll()
	for _ = 1, 60 do
		world:step(1 / 60)
		near(roll(), 0, "the tilt with reduced motion", 1e-4)
	end
	succeed(world, people.admin, "undizzy bob", "Removed dizziness from Bob.")
	refuse(world, people.admin, "dizzy bob 21", "can't be higher")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------ swap, conga

test("swap trades places, and return undoes it", function()
	local world, people = start()
	succeed(world, people.admin, "swap bob ann", "Bob and Ann traded places.")
	near(root(people.bob).Position, Vector3.new(40, 3, 0), "where Bob is")
	near(root(people.ann).Position, Vector3.new(30, 3, 0), "where Ann is")
	succeed(world, people.admin, "return bob,ann")
	near(root(people.bob).Position, Vector3.new(30, 3, 0), "where Bob is afterwards")
	succeed(world, people.admin, "swap bob")
	near(root(people.admin).Position, Vector3.new(30, 3, 0), "where the admin is")

	refuse(world, people.admin, "swap bob bob", "two different players")
	refuse(world, people.admin, "swap bob olga", "not below your role")
	succeed(world, people.owner, "jail ann")
	refuse(world, people.owner, "swap ann bob", "Ann is in jail")
	people.bob.Character.Humanoid.Health = 0
	local place = root(people.admin).Position
	refuse(world, people.admin, "swap bob", "Bob doesn't have a living character")
	near(root(people.admin).Position, place, "where the admin stayed")
	world:assertNoErrors()
end)

test("swap checks for jail again once the places have loaded", function()
	local world, people = start()
	world.game.Workspace.StreamingEnabled = true
	put(people.bob, 900, 3, 0)
	local place = root(people.ann).Position
	local answers = {}
	world.latency = 1
	world:startRemote(
		answers,
		people.owner,
		world.game.ReplicatedStorage.Keystone.Request,
		"run",
		"swap ann bob"
	)
	world:run(0.1)
	expect(#answers, 0, "answers while the places load")
	succeed(world, people.owner, "jail bob")
	world:run(3)
	local result = answers[1].Results[1]
	expect(result.Ok, false, "whether it worked")
	assert(string.find(result.Message, "Bob is in jail", 1, true), result.Message)
	near(root(people.ann).Position, place, "where Ann stayed")
	world:assertNoErrors()
end)

test("a conga line follows the leader's way, four studs apart", function()
	local world, people = start()
	succeed(world, people.owner, "conga adam bob,ann", "Bob and Ann now follow Adam.")
	local toasts = pushed(world, people.bob, "toast")
	assert(string.find(toasts[#toasts].Text, "Jump to leave", 1, true))
	-- East, then north: they have to go around the corner.
	for step = 1, 150 do
		local x, z = math.min(20 + step, 60), -math.max(0, step - 40)
		put(people.admin, x, 3, z)
		world:run(0.1)
	end
	world:run(3)
	near(root(people.bob).Position, Vector3.new(60, 3, -106), "where Bob is", 2.5)
	near(root(people.ann).Position, Vector3.new(60, 3, -102), "where Ann is", 2.5)

	succeed(world, people.owner, "unconga bob", "Released 1 player from the conga line.")
	assert(not has(people.bob, "Conga") and has(people.ann, "Conga"))
	succeed(world, people.owner, "unconga adam", "Released 1 player from the conga line.")
	assert(not has(people.ann, "Conga"))
	refuse(world, people.owner, "unconga adam", "no conga line")
	local spot = root(people.ann).Position
	put(people.admin, 30, 3, -110)
	world:run(2)
	near(root(people.ann).Position, spot, "where Ann stayed", 1)
	world:assertNoErrors()
end)

test("jumping, falling behind, dying and leaving end a place in a conga line", function()
	local world, people = start()
	local cal = world:addPlayer({ Name = "Cal", UserId = 32 })
	local dee = world:addPlayer({ Name = "Dee", UserId = 33 })
	put(cal, 50, 3, 0)
	put(dee, 45, 3, 10)
	world:run(0.5)
	succeed(world, people.owner, "conga adam bob,ann,cal,dee", "4 players now follow Adam.")
	world:run(0.5)
	people.bob.Character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	world:run(0.3)
	assert(not has(people.bob, "Conga"), "Bob can't leave")
	cal.Character.Humanoid.Health = 0
	put(people.ann, 200, 3, 0)
	world:run(0.3)
	assert(not has(cal, "Conga") and not has(people.ann, "Conga"))
	assert(has(dee, "Conga"))
	world:removePlayer(dee)
	world:run(0.5)
	refuse(world, people.owner, "unconga adam", "no conga line")

	-- The line ends when its leader leaves, and by itself after a while.
	succeed(world, people.owner, "conga adam bob")
	world:removePlayer(people.admin)
	world:run(0.5)
	assert(not has(people.bob, "Conga"), "nobody is left to follow")
	succeed(world, people.owner, "conga me bob")
	world:run(115)
	assert(has(people.bob, "Conga"))
	world:run(10)
	assert(not has(people.bob, "Conga"), "it goes on forever")
	world:assertNoErrors()
end)

test("a conga line fetches those far away and walks nobody off an edge", function()
	local world, people = start()
	put(people.bob, 300, 3, 0)
	succeed(world, people.owner, "conga adam bob")
	assert((root(people.bob).Position - root(people.admin).Position).Magnitude < 8, "Bob is still far away")
	succeed(world, people.owner, "unconga bob")
	succeed(world, people.owner, "return bob")
	near(root(people.bob).Position, Vector3.new(300, 3, 0), "where Bob went back to")

	-- The floor ends at 500.
	put(people.admin, 510, 3, 0)
	put(people.bob, 497, 3, 0)
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(4, 2, 4),
		Position = Vector3.new(510, -1, 0),
		Parent = world.game.Workspace,
	})
	succeed(world, people.owner, "conga adam bob")
	world:run(5)
	assert(root(people.bob).Position.X <= 500, `Bob is over the edge, at {root(people.bob).Position}`)
	refuse(world, people.owner, "conga adam adam", "someone else")
	succeed(world, people.owner, "jail bob")
	world:run(0.3)
	assert(not has(people.bob, "Conga"), "jail doesn't end it")
	refuse(world, people.owner, "conga adam bob", "jailed")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- dance, disco, party

local function playing(player)
	local ids = {}
	for _, track in player.Character.Humanoid.Animator:GetPlayingAnimationTracks() do
		table.insert(ids, (string.gsub(track.Animation.AnimationId, "%D", "")))
	end
	return table.concat(ids, " ")
end

test("dance goes through its moves until they walk, for both rigs", function()
	local world, people = start()
	local bob = people.bob
	succeed(world, people.admin, "dance bob 1", "Made Bob dance.")
	expect(playing(bob), "507771019", "the first move")
	world:run(8.5)
	expect(playing(bob), "507771955", "the second move")
	put(bob, 33, 3, 0)
	world:run(0.5)
	expect(playing(bob), "", "what plays after walking")
	assert(not has(bob, "Emote"))

	local humanoid = people.ann.Character.Humanoid
	Instances.record(humanoid).props.RigType = Enum.HumanoidRigType.R6
	succeed(world, people.admin, "dance ann 2")
	expect(playing(people.ann), "182436842", "the R6 move")

	-- It shares its place with emotes.
	succeed(world, people.admin, "emote bob dance3")
	succeed(world, people.admin, "dance bob 1")
	expect(playing(bob), "507771019", "what plays after an emote")
	succeed(world, people.admin, "undance bob", "Removed dance from Bob.")
	expect(playing(bob), "", "what plays after undance")
	succeed(world, people.admin, "dance bob")
	respawn(world, bob)
	expect(playing(bob), "", "what plays after a respawn")
	refuse(world, people.admin, "dance bob 4", "needs to be one of")
	world:assertNoErrors()
end)

--- The balls of a disco on someone's device.
local function balls(world, client)
	return client:run(function()
		local found = {}
		local disco = world.game.Workspace:FindFirstChild("KeystoneDisco")
		for _, child in if disco then disco:GetChildren() else {} do
			if child.Name == "Ball" then
				table.insert(found, child)
			end
		end
		return found
	end)
end

test("a disco has few lights that move slowly and never change", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	put(people.ann, 300, 3, 0)
	for index = 1, 12 do
		local guest = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
		put(guest, -400, 3, -400 + index * 60)
	end
	succeed(world, people.admin, "disco 30", "Started a disco of 30 seconds.")
	world:run(0.2)
	local found = balls(world, client)
	expect(#found, 6, "the number of sets")
	client:run(function()
		for _, instance in world.game.Workspace.KeystoneDisco:GetDescendants() do
			if instance:IsA("BasePart") then
				assert(instance.Anchored and not instance.CanCollide and not instance.CanTouch)
				assert(not instance.CanQuery, "it is in the way of clicks")
			elseif instance:IsA("ParticleEmitter") then
				assert(not string.find(instance.Texture, "Square"), "confetti is for parties")
			elseif instance:IsA("Light") then
				instance.Changed:Connect(function(property)
					if property ~= "Parent" and property ~= "Enabled" then
						error(`{instance.ClassName}.{property} changed`)
					end
				end)
			end
		end
	end)
	local function getAngle()
		return client:run(function()
			local look = found[1].CFrame.LookVector
			return math.atan2(look.X, look.Z)
		end)
	end
	local before = getAngle()
	world:run(1)
	local turns = math.abs(getAngle() - before) / (2 * math.pi)
	-- Five beams that are each met twice per turn, and make a place brighter and darker again.
	local changes = turns * 5 * 2 * 2
	assert(changes > 0.5 and changes <= 3.05, `there are {changes} changes a second`)
	expect(#world.game.Lighting:GetChildren(), 0, "what it adds to Lighting")

	local late = world:bootClient(world:addPlayer({ Name = "Cal", UserId = 32 }))
	world:run(1)
	expect(#balls(world, late), 6, "the number of sets for someone who came later")
	world:run(26.5)
	expect(#balls(world, client), 6, "the number of sets near the end")
	world:run(2)
	expect(#balls(world, client), 0, "the number of sets afterwards")

	succeed(world, people.admin, "disco 5")
	succeed(world, people.admin, "disco 60")
	world:run(10)
	assert(#balls(world, client) > 0, "the first one ended the second")
	succeed(world, people.admin, "undisco", "The party is over.")
	world:run(0.2)
	expect(#balls(world, client), 0, "the number of sets after undisco")
	refuse(world, people.admin, "unparty", "no party or disco")
	refuse(world, people.admin, "disco 121", "can't be higher")
	world:assertNoErrors()
end)

test("no beam of a disco covers the picture, wherever the camera is", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.admin, "disco 60")
	world:run(0.2)
	local ball = balls(world, client)[1]
	local random = Types.Random.new(5)
	local shown = 0
	for _ = 1, 150 do
		client:run(function()
			world.game.Workspace.CurrentCamera.CFrame = CFrame.new(ball.Position)
				* CFrame.new(
					random:NextNumber(-16, 16),
					random:NextNumber(-13, 4),
					random:NextNumber(-16, 16)
				)
		end)
		world:step(1 / 30)
		client:run(function()
			local eye = world.game.Workspace.CurrentCamera.CFrame.Position
			for _, beam in ball:GetDescendants() do
				if not beam:IsA("Beam") or not beam.Enabled then
					continue
				end
				local from, to = beam.Attachment0.WorldPosition, beam.Attachment1.WorldPosition
				local least = 1
				for _, point in beam.Transparency.Keypoints do
					least = math.min(least, point.Value)
				end
				for step = 0, 1, 0.05 do
					local distance = (from:Lerp(to, step) - eye).Magnitude
					local width = beam.Width0 + (beam.Width1 - beam.Width0) * step
					-- How much of the picture's height it is as wide as, times how much it hides.
					local cover = width / (2 * distance * math.tan(math.rad(35))) * (1 - least)
					assert(cover < 0.45, `a beam covers {cover} of the picture`)
				end
				shown += 1
			end
		end)
	end
	assert(shown > 500, `only {shown} beams were seen`)
	world:assertNoErrors()
end)

test("phones draw less of a party, and nothing turns with reduced motion", function()
	local world, people = start()
	local desktop = world:bootClient(people.bob)
	local phone = world:bootClient(people.ann, { platform = "touch", viewport = Vector2.new(844, 390) })
	phone:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
	world:run(1)
	succeed(world, people.admin, "party 60")
	world:run(0.2)
	--- Lights, and particles that can be alive.
	local function count(client)
		local lights, alive = 0, 0
		client:run(function()
			for _, instance in world.game.Workspace.KeystoneDisco:GetDescendants() do
				lights += if instance:IsA("Light") then 1 else 0
				if instance:IsA("ParticleEmitter") then
					alive += instance.Rate * instance.Lifetime.Max
				end
			end
		end)
		return lights, alive
	end
	local lights, alive = count(desktop)
	assert(alive > 100 and alive <= 350, `there can be {alive} particles`)
	local fewerLights, fewer = count(phone)
	assert(
		fewerLights < lights and fewer < alive * 0.6,
		`a phone has {fewerLights} lights and {fewer} particles`
	)
	local ball = balls(world, phone)[1]
	local function getFrame()
		return phone:run(function()
			return ball.CFrame
		end)
	end
	local before = getFrame()
	world:run(1)
	expect(getFrame(), before, "how the ball is turned")
	world:assertNoErrors()
end)

test("a disco doesn't show where invisible people are", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	put(people.ann, 300, 3, 0)
	succeed(world, people.owner, "invisible ann")
	succeed(world, people.admin, "disco 10")
	world:run(0.2)
	local found = balls(world, client)
	expect(#found, 1, "the number of sets")
	assert(found[1].Position.X < 100, "there are lights above someone invisible")
	world:assertNoErrors()
end)

test("a party dances with everyone it may, and stops only its own dances", function()
	local world, people = start()
	succeed(world, people.owner, "freeze ann")
	succeed(world, people.admin, "party 10", "Started a party of 10 seconds.")
	assert(playing(people.bob) ~= "" and playing(people.admin) ~= "")
	expect(playing(people.owner), "", "what someone above the admin does")
	expect(playing(people.ann), "", "what someone frozen does")
	local client = world:bootClient(people.owner)
	world:run(0.5)
	assert(#balls(world, client) > 0, "there are no lights")
	world:run(1)
	succeed(world, people.admin, "emote bob wave")
	succeed(world, people.owner, "dance adam 3")
	world:run(0.2)
	succeed(world, people.owner, "unparty")
	world:run(0.2)
	expect(#balls(world, client), 0, "the number of sets")
	expect(playing(people.bob), "507770239", "what Bob does instead")
	assert(has(people.admin, "Emote"), "it ended a later dance")

	succeed(world, people.admin, "party 5")
	world:removePlayer(people.bob)
	world:run(6)
	expect(playing(people.admin), "", "what plays after the party")
	expect(leftovers(world), "", "what is left")
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------------- weather

test("weather is drawn on every device, also for those who come later, and ends", function()
	local world, people = start()
	local game = world.game
	local client = world:bootClient(people.bob)
	world:run(1)
	local function look()
		return client:run(function()
			return game.Lighting:FindFirstChild("KeystoneWeather"),
				game.Workspace:FindFirstChild("KeystoneWeather")
		end)
	end
	--- How many cells of rain are on, and of all those with splashes.
	local function countOpen()
		return client:run(function()
			local air, ground = 0, 0
			for _, part in game.Workspace.KeystoneWeather:GetChildren() do
				local emitter = part:FindFirstChildOfClass("ParticleEmitter")
				local isOn = emitter and emitter.Enabled
				air += if part.Name == "Air" and isOn then 1 else 0
				ground += if part.Name == "Ground" and isOn then 1 else 0
			end
			return air, ground
		end)
	end
	refuse(world, people.admin, "clearweather", "no rain, snow or storm")
	succeed(world, people.admin, "rain", "It is raining.")
	refuse(world, people.admin, "rain", "rain already")
	client:run(function()
		game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 8, 0)
	end)
	world:run(3)
	local layer, sky = look()
	client:run(function()
		near(layer.Brightness, -0.04, "the brightness")
		for _, emitter in sky:GetDescendants() do
			assert(not emitter:IsA("ParticleEmitter") or emitter.Rate <= 400, "Roblox caps rates at 400")
		end
	end)
	local air, ground = countOpen()
	expect(air, 9, "the cells in which it rains")
	expect(ground, 9, "the cells with splashes")

	-- Under a roof it stays dry, but not in front of the house. A lamp outside is no roof.
	local roof = create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(20, 1, 20),
		Position = Vector3.new(0, 20, 0),
		Parent = game.Workspace,
	})
	world:run(1)
	air = countOpen()
	assert(air > 0 and air < 9, `it rains in {air} cells around a house`)
	client:run(function()
		for _, part in game.Workspace.KeystoneWeather:GetChildren() do
			local emitter = part:FindFirstChildOfClass("ParticleEmitter")
			if emitter and emitter.Enabled then
				local place = part.Position
				local edge = math.max(math.abs(place.X), math.abs(place.Z)) - part.Size.Z / 2
				-- The wind moves it by about a stud on the way down.
				assert(edge >= 9, `it rains into the house at {place}`)
			end
		end
	end)
	roof.Size = Vector3.new(100, 1, 100)
	world:run(1)
	expect(countOpen(), 0, "the cells in which it rains inside a hall")
	roof.Size = Vector3.new(1, 1, 1)
	roof.Position = Vector3.new(14, 20, 0)
	world:run(1)
	expect(countOpen(), 9, "the cells in which it rains around a lamp")
	roof:Destroy()

	local cal = world:addPlayer({ Name = "Cal", UserId = 32 })
	world:run(0.2)
	assert(hasWeather(world, cal), "it doesn't rain for someone who came later")
	respawn(world, people.bob)
	assert(hasWeather(world, people.bob), "it ended with the character")
	succeed(world, people.admin, "clearweather", "The weather has cleared up.")
	world:run(3)
	world:run(1)
	layer, sky = look()
	assert(not layer, "the picture is still changed")
	assert(not sky, "the rain is still there")
	assert(not hasWeather(world, cal))
	local dee = world:addPlayer({ Name = "Dee", UserId = 33 })
	assert(not hasWeather(world, dee))
	world:assertNoErrors()
end)

-- Roblox's guide to particles: with VelocityParallel, streaks along the way take a negative Squash.
test("rain, sparks and embers are stretched along their way, not across it", function()
	for _, line in { "rain", "storm", "fireworks me", "nuke" } do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		run(world, people.owner, line)
		local seen = {}
		for _ = 1, 60 do
			world:run(0.1)
			for _, instance in world.game.Workspace:GetDescendants() do
				if instance:IsA("ParticleEmitter") and not seen[instance] then
					seen[instance] = true
				end
			end
		end
		local streaks = 0
		client:run(function()
			for emitter in seen do
				if emitter.Orientation == Enum.ParticleOrientation.VelocityParallel then
					streaks += 1
					for _, point in emitter.Squash.Keypoints do
						assert(
							point.Value <= 0,
							`{line}: {emitter:GetFullName()} has a Squash of {point.Value}`
						)
					end
				end
			end
		end)
		assert(streaks > 0, `{line} has no streaks`)
	end
end)

test("rain stops at the wall of a house, seen from outside", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local WALL = -20
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(200, 1, 40),
		Position = Vector3.new(0, 30, WALL - 20),
		Parent = world.game.Workspace,
	})
	succeed(world, people.admin, "rain")
	local halved, density = 0, nil
	for step = 0, 18 do
		client:run(function()
			world.game.Workspace.CurrentCamera.CFrame = CFrame.new(step / 3, 8, -step)
		end)
		world:run(0.3)
		client:run(function()
			local open = 0
			for _, part in world.game.Workspace.KeystoneWeather:GetChildren() do
				local emitter = part:FindFirstChildOfClass("ParticleEmitter")
				if part.Name ~= "Air" or not emitter.Enabled then
					continue
				end
				open += 1
				local edge = part.Position.Z - part.Size.Z / 2
				assert(edge > WALL - 0.1, `it rains {WALL - edge} studs into the house from {step}`)
				-- As dense in a half as in a whole cell.
				near(emitter.Rate / part.Size.Z, density or emitter.Rate / part.Size.Z, "the density")
				density = emitter.Rate / part.Size.Z
				halved += if part.Size.Z < part.Size.X then 1 else 0
			end
			assert(open > 0, `it doesn't rain at all from {step}`)
		end)
	end
	assert(halved > 0, "no cell was halved")
	world:assertNoErrors()
end)

test("weather and the lighting commands leave each other alone", function()
	local world, people = start()
	local lighting = world.game.Lighting
	local client = world:bootClient(people.bob)
	world:run(1)
	local atmosphere = create(world, "Atmosphere", { Density = 0.4, Parent = lighting })
	local names = { "ClockTime", "Brightness", "Ambient", "OutdoorAmbient", "FogEnd", "FogStart" }
	local function read()
		local values = {}
		for _, name in names do
			table.insert(values, tostring(lighting[name]))
		end
		return table.concat(values, " | ")
	end
	local original = read()
	succeed(world, people.admin, "storm", "A storm has come up.")
	world:run(1)
	expect(read(), original, "the lighting in a storm")
	succeed(world, people.admin, "night && brightness 1 && fog 200 && ambient red")
	local changed = read()
	succeed(world, people.admin, "snow")
	succeed(world, people.admin, "clearweather")
	world:run(3)
	expect(read(), changed, "the lighting after the weather")
	succeed(world, people.admin, "rain && restorelighting")
	expect(read(), original, "the lighting after restorelighting")
	expect(atmosphere.Parent, lighting, "where the atmosphere is")
	assert(hasWeather(world, people.bob), "restorelighting ended the rain")
	assert(client)
	world:assertNoErrors()
end)

test("weather costs little, less on phones, and draws every kind", function()
	local world, people = start()
	local desktop = world:bootClient(people.bob)
	local phone = world:bootClient(people.ann, { platform = "touch", viewport = Vector2.new(844, 390) })
	world:run(1)
	--- Particles that can be alive at once, with the engine's own limits.
	local function count(client, limit)
		return client:run(function()
			local alive = 0
			for _, instance in world.game.Workspace.KeystoneWeather:GetDescendants() do
				if instance:IsA("ParticleEmitter") and instance.Enabled then
					alive += math.min(instance.Rate, limit) * instance.Lifetime.Max
				end
			end
			return alive
		end)
	end
	for _, kind in { "rain", "snow", "storm" } do
		succeed(world, people.admin, kind)
		world:run(4)
		local alive, fewer = count(desktop, 400), count(phone, 100)
		assert(alive > 400 and alive <= 1300, `{kind} has {alive} particles`)
		assert(fewer > 100 and fewer <= 420, `{kind} has {fewer} particles on a phone`)
		local left = desktop:run(function()
			local skies = 0
			for _, child in world.game.Workspace:GetChildren() do
				skies += if child.Name == "KeystoneWeather" then 1 else 0
			end
			return skies
		end)
		expect(left, 1, "how many kinds are drawn at once")
	end
	world:assertNoErrors()
end)

test("a storm glows slowly and rarely, and not with reduced motion", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.admin, "storm")
	world:run(3)
	local function watch(seconds)
		return client:run(function()
			return world.game.Lighting.KeystoneWeather
		end), seconds
	end
	local layer = watch(0)
	local function measure(seconds)
		local highest, glows, fastest = -1, 0, 0
		local isUp, last = false, layer.Brightness
		for _ = 1, seconds * 30 do
			world:step(1 / 30)
			local value = client:run(function()
				return layer.Brightness
			end)
			fastest = math.max(fastest, math.abs(value - last) * 30)
			last = value
			highest = math.max(highest, value)
			if value > -0.05 and not isUp then
				isUp = true
				glows += 1
			elseif value < -0.08 then
				isUp = false
			end
		end
		return highest, glows, fastest
	end
	client:run(function()
		return layer.Brightness
	end)
	local highest, glows, fastest = measure(60)
	assert(glows >= 2 and glows <= 7, `it glowed {glows} times in a minute`)
	assert(highest < 0, `it got as bright as {highest}`)
	assert(fastest < 0.3, `it changed by {fastest} a second`)
	client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
	world:run(4)
	highest = measure(40)
	near(highest, -0.09, "the brightness with reduced motion", 0.002)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------- games

local function words(player)
	local board = player.Character:FindFirstChild("KeystoneWords")
	return board and board.TextLabel.Text
end

test("roll, coinflip and choose show people nearby what came out", function()
	local world, people = start()
	local bob = people.bob
	local seen = {}
	for _ = 1, 60 do
		local message = succeed(world, bob, "roll")
		local number = tonumber(string.match(message, "^Rolled (%d) out of 6%.$"))
		assert(number and number >= 1 and number <= 6, message)
		seen[number] = true
		expect(words(bob), message, "what others see")
	end
	for number = 1, 6 do
		assert(seen[number], `{number} never came up`)
	end
	local boards = 0
	for _, child in bob.Character:GetChildren() do
		boards += if child.Name == "KeystoneWords" then 1 else 0
	end
	expect(boards, 1, "the number of texts above the head")
	assert(bob.Character.KeystoneWords.MaxDistance <= 100)
	world:run(6.5)
	expect(words(bob), nil, "what others see later")

	refuse(world, bob, "roll 1", "can't be lower")
	refuse(world, bob, "roll 2.5", "whole number")
	local message = succeed(world, bob, "coinflip")
	assert(message == "Flipped a coin: heads." or message == "Flipped a coin: tails.", message)
	message = succeed(world, bob, "choose pizza, pasta and cheese ,, salad")
	assert(
		message == "Picked: pizza" or message == "Picked: pasta and cheese" or message == "Picked: salad",
		message
	)
	local number = string.match(words(bob), "^Picked number (%d) of 3%.$")
	local options = { "pizza", "pasta and cheese", "salad" }
	expect(`Picked: {options[tonumber(number)]}`, message, "which number others see")
	refuse(world, bob, "choose pizza", "List 2 to 20")

	bob.Character.Humanoid.Health = 0
	succeed(world, bob, "roll 20")
	world:assertNoErrors()
end)

test("games never show others what a player wrote", function()
	local world, people = start()
	local bob = people.bob
	succeed(world, people.owner, "mute bob")
	-- Often, since nothing of it is a text for others.
	for _ = 1, 3 do
		succeed(world, bob, "choose hello, hello", "Picked: hello")
		assert(string.find(words(bob), "^Picked number [12] of 2%.$"), words(bob))
		local answer = succeed(world, bob, "eightball is anyone here?")
		assert(string.find(words(bob), "^Magic ball: %u[%a%s']+%.$"), words(bob))
		assert(not string.find(`{words(bob)} {answer}`, "anyone"), answer)
	end
	world:assertNoErrors()
end)

test("games can't be used all the time", function()
	local world, people = start({ cooldowns = true })
	succeed(world, people.bob, "roll")
	refuse(world, people.bob, "roll", "Wait 5s")
	succeed(world, people.ann, "roll")
	world:run(5)
	succeed(world, people.bob, "roll")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------- polls

local function lastPoll(world, player)
	local updates = pushed(world, player, "poll")
	return updates[#updates]
end

test("a poll counts one vote per person, and only staff see how it stands", function()
	local world, people = start()
	succeed(world, people.admin, "poll Which map? | Desert | Big forest | Sea")
	local seen = lastPoll(world, people.bob)
	expect(seen.Question, "Which map?", "the question")
	expect(table.concat(seen.Options, ","), "Desert,Big forest,Sea", "the options")
	expect(seen.From, "Adam", "who asks")
	assert(not seen.Counts and not seen.IsOver)
	refuse(world, people.owner, "poll Another?", "There is a poll already")

	succeed(world, people.bob, "vote 2", "You voted for Big forest.")
	succeed(world, people.bob, "vote 2")
	succeed(world, people.bob, "vote 3", "You voted for Sea.")
	succeed(world, people.ann, "vote 3")
	refuse(world, people.ann, "vote 4", "has 3 options")
	refuse(world, people.ann, "vote 0", "can't be lower")
	refuse(world, people.ann, "vote 1.5", "whole number")
	world:run(0.6)
	expect(table.concat(lastPoll(world, people.admin).Counts, ","), "0,0,2", "what staff see")
	seen = lastPoll(world, people.bob)
	expect(seen.Choice, 3, "Bob's vote")
	expect(seen.Counts, nil, "what Bob sees of the others")

	-- Leaving doesn't take the vote away, and coming back doesn't give another.
	world:removePlayer(people.bob)
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	world:run(0.5)
	expect(lastPoll(world, bob).Choice, 3, "Bob's vote when he is back")
	succeed(world, bob, "vote 1")
	succeed(world, people.admin, "endpoll", "The poll is over, with 2 votes.")
	seen = lastPoll(world, people.ann)
	assert(seen.IsOver)
	expect(table.concat(seen.Counts, ","), "1,0,1", "the result")
	refuse(world, people.ann, "vote 1", "no poll")
	refuse(world, people.admin, "endpoll", "no poll")
	refuse(world, people.ann, "endpoll", "There is no command")
	refuse(world, people.ann, "poll Me?", "There is no command")
	world:assertNoErrors()
end)

test("a poll ends after a minute, and an old one doesn't end the next", function()
	local world, people = start()
	succeed(world, people.admin, "poll Lunch?")
	expect(table.concat(lastPoll(world, people.bob).Options, ","), "Yes,No", "the usual options")
	world:run(30)
	succeed(world, people.admin, "endpoll")
	succeed(world, people.owner, "poll Dinner? | Now | Later")
	world:run(35)
	assert(not lastPoll(world, people.bob).IsOver, "the first poll ended the second")
	world:run(26)
	assert(lastPoll(world, people.bob).IsOver, "it doesn't end")
	world:assertNoErrors()
end)

test("polls are filtered and have limits", function()
	local world, people = start()
	succeed(world, people.admin, "poll A badword? | badword | fine")
	local seen = lastPoll(world, people.bob)
	expect(`{seen.Question} {seen.Options[1]}`, "A #######? #######", "what others see")
	succeed(world, people.admin, "endpoll")
	refuse(world, people.admin, "poll Again?", "one text for others a minute")
	world:run(61)
	refuse(world, people.admin, "poll What? | One", "2 to 6 options")
	refuse(world, people.admin, "poll What? | 1 | 2 | 3 | 4 | 5 | 6 | 7", "2 to 6 options")
	refuse(world, people.admin, `poll {string.rep("a", 121)}?`, "at most 120")
	refuse(world, people.admin, `poll What? | {string.rep("a", 41)} | b`, "at most 40")
	refuse(world, people.admin, "poll |", "Write a question")
	world.failing["TextService"] = true
	refuse(world, people.admin, "poll What?", "could not be checked")
	world:assertNoErrors({ allowWarnings = true })
end)

local function pollWindow(client)
	local layer = client:gui():FindFirstChild("KeystonePoll")
	local window = layer:FindFirstChild("Poll")
	return if window and window.Visible then window else nil
end

local function button(client, index)
	return pollWindow(client):FindFirstChild(`Option{index}`, true)
end

test("people vote with a button, see their mark, and the result at the end", function()
	local world, people = start()
	local bob, owner = world:bootClient(people.bob), world:bootClient(people.owner)
	world:run(1)
	assert(not pollWindow(bob), "something is open already")
	succeed(world, people.admin, "poll Which map? | Desert | Forest")
	world:run(1)
	bob:click(button(bob, 2))
	world:run(1)
	assert(button(bob, 2).Mark.Visible and not button(bob, 1).Mark.Visible, "there is no mark")
	expect(button(bob, 2).Count.Text, "", "the count Bob sees")
	expect(button(owner, 2).Count.Text, "1", "the count the owner sees")
	bob:click(button(bob, 1))
	world:run(1)
	assert(button(bob, 1).Mark.Visible and not button(bob, 2).Mark.Visible, "the mark didn't move")
	expect(button(owner, 2).Count.Text, "0", "the count after a change of mind")

	-- Someone who closes it isn't bothered again.
	owner:click(pollWindow(owner):FindFirstChild("Close", true))
	world:run(1)
	assert(not pollWindow(owner), "it can't be closed")
	succeed(world, people.admin, "endpoll")
	world:run(1)
	assert(not pollWindow(owner), "it came back")
	expect(button(bob, 1).Count.Text, "1", "the result")
	expect(button(bob, 1).Interactable, false, "whether it can still be pressed")
	world:run(11)
	assert(not pollWindow(bob), "the result stays forever")
	world:run(50)
	succeed(world, people.admin, "poll Again?")
	world:run(1)
	assert(pollWindow(owner), "the next poll doesn't show")
	world:assertNoErrors()
end)

test("a poll fits on phones and can be reached with a thumb", function()
	for name, viewport in { sideways = Vector2.new(740, 360), upright = Vector2.new(375, 667) } do
		local world, people = start()
		local client = world:bootClient(people.bob, { platform = "touch", viewport = viewport })
		world:run(1)
		succeed(
			world,
			people.admin,
			`poll {string.rep("Long question ", 8)} | {string.rep("A long word ", 3)} | 2 | 3 | 4 | 5 | 6`
		)
		world:run(1)
		local window = pollWindow(client)
		local from, size = window.AbsolutePosition, window.AbsoluteSize
		assert(from.X >= 0 and from.X + size.X <= viewport.X, `{name}: it is wider than the screen`)
		assert(from.Y >= 0 and from.Y + size.Y <= viewport.Y, `{name}: it is higher than the screen`)
		for index = 1, 6 do
			local option = button(client, index)
			assert(option.AbsoluteSize.Y >= 44, `{name}: option {index} is too small to press`)
			local text = option:FindFirstChild("Text")
			assert(
				text.AbsoluteSize.Y <= option.AbsoluteSize.Y,
				`{name}: option {index} doesn't hold its text`
			)
		end
		client:click(button(client, 1))
		world:run(1)
		assert(button(client, 1).Mark.Visible, `{name}: pressing it does nothing`)
		world:assertNoErrors()
	end
end)

Harness.finish()
