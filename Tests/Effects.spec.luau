--[[
	What effects do on a player's own device: Client/Effects with a real client. The harness has
	no physics, so these check what the effects tell the engine to do. Flight is in Fly.spec.luau,
	and what shows players to staff in Watch.spec.luau.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Vector2, Vector3 = Datatypes.CFrame, Datatypes.Vector2, Datatypes.Vector3
local Enum = Datatypes.Enum
local Key, State = Enum.KeyCode, Enum.HumanoidStateType
local test = Harness.test

--- An owner with a running client, plus Bob, who is standing 30 studs in front of her.
local function start(platform: string?)
	local world = Harness.new({
		configure = function(config)
			config.Limits.CommandBurst = 1000
		end,
	})
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local client = world:bootClient(owner, { platform = platform })
	world:run(1)
	owner.Character:PivotTo(CFrame.new(0, 10, 0))
	bob.Character:PivotTo(CFrame.new(0, 10, -30))
	client:run(function()
		-- Level, looking towards -Z.
		world.game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 14, 12)
	end)
	return world, owner, client, bob
end

--- Runs a command and lets the client hear about its effects.
local function command(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	world:run(0.1)
end

local function respawn(world, player)
	world:await(function()
		player:LoadCharacterAsync()
	end)
	world:run(0.5)
end

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function near(actual, expected, what: string, tolerance: number?)
	local difference = actual - expected
	local distance = if type(difference) == "number" then math.abs(difference) else difference.Magnitude
	assert(distance <= (tolerance or 0.05), `{what} is {actual}, not {expected}`)
end

--- The client's own humanoid and root part.
local function partsOf(player)
	return player.Character:FindFirstChildOfClass("Humanoid"), player.Character.HumanoidRootPart
end

test("noclip keeps collisions off and restores only what collided", function()
	local world, owner, client = start()
	local function colliding()
		return client:run(function()
			local names = {}
			for _, part in owner.Character:GetDescendants() do
				if part:IsA("BasePart") and part.CanCollide then
					table.insert(names, part.Name)
				end
			end
			table.sort(names)
			return table.concat(names, " ")
		end)
	end
	local before = colliding()
	assert(before ~= "", "something should collide")
	command(world, owner, "noclip")
	expect(colliding(), "", "what collides")
	client:run(function()
		-- What a humanoid does by itself.
		owner.Character.Head.CanCollide = true
	end)
	world:step()
	expect(colliding(), "", "what collides after the humanoid interferes")
	command(world, owner, "clip")
	expect(colliding(), before, "what collides afterwards")
	world:assertNoErrors()
end)

test("infinite jump only acts in the air and not on every request", function()
	local world, owner, client = start()
	command(world, owner, "infinitejump")
	local jumps = 0
	client:run(function()
		partsOf(owner).StateChanged:Connect(function(_, state)
			jumps += if state == State.Jumping then 1 else 0
		end)
	end)
	local function fall()
		client:run(function()
			partsOf(owner):ChangeState(State.Freefall)
		end)
	end
	client:tapKey(Key.Space)
	expect(jumps, 0, "the jumps on the ground")
	world:run(0.5)
	fall()
	client:tapKey(Key.Space)
	expect(jumps, 1, "the jumps in the air")
	fall()
	client:tapKey(Key.Space)
	expect(jumps, 1, "the jumps right after another")
	world:run(0.5)
	command(world, owner, "uninfinitejump")
	client:tapKey(Key.Space)
	expect(jumps, 1, "the jumps after it ended")
	world:assertNoErrors()
end)

test("float puts ground under the feet, moves along and lifts", function()
	local world, owner, client = start()
	command(world, owner, "float")
	local function top()
		return client:run(function()
			local platform = world.game.Workspace:FindFirstChild("KeystoneFloat")
			return platform and platform.Position + Vector3.new(0, platform.Size.Y / 2, 0), platform
		end)
	end
	-- The root is at 10, the hip height is 2 and the root is 2 tall.
	near(top(), Vector3.new(0, 7, 0), "the ground")
	client:run(function()
		local _, root = partsOf(owner)
		root.CFrame = CFrame.new(50, 14, 5)
	end)
	world:step()
	near(top(), Vector3.new(50, 7, 5), "the ground after moving and jumping")
	client:pressKey(Key.E)
	world:run(0.5)
	client:releaseKey(Key.E)
	near(top(), Vector3.new(50, 17, 5), "the ground after lifting", 0.5)
	command(world, owner, "unfloat")
	expect(top(), nil, "the ground afterwards")
	world:assertNoErrors()
end)

test("tripping falls over and gets up", function()
	local world, owner, client = start()
	command(world, owner, "trip me")
	client:run(function()
		local humanoid, root = partsOf(owner)
		expect(humanoid:GetState(), State.FallingDown, "the state")
		assert(root.AssemblyAngularVelocity.Magnitude > 1, "the character should tumble")
	end)
	world:run(3)
	client:run(function()
		expect(partsOf(owner):GetState(), State.GettingUp, "the state afterwards")
	end)
	world:assertNoErrors()
end)

test("viewing follows the target through respawns and returns", function()
	local world, owner, client, bob = start()
	local function subject()
		return client:run(function()
			return world.game.Workspace.CurrentCamera.CameraSubject
		end)
	end
	command(world, owner, "view bob")
	expect(subject(), (partsOf(bob)), "the camera subject")
	respawn(world, bob)
	expect(subject(), (partsOf(bob)), "the camera subject after Bob respawned")
	respawn(world, owner)
	expect(subject(), (partsOf(bob)), "the camera subject after the viewer respawned")
	world:removePlayer(bob)
	world:run(0.2)
	expect(subject(), (partsOf(owner)), "the camera subject after Bob left")
	world:assertNoErrors()
end)

test("freecam moves the camera and not the character", function()
	local world, owner, client = start()
	local function camera()
		return client:run(function()
			local current = world.game.Workspace.CurrentCamera
			return current.CFrame, current.CameraType
		end)
	end
	local function moveDirection()
		return client:run(function()
			return partsOf(owner).MoveDirection
		end)
	end
	local before, kind = camera()
	command(world, owner, "freecam")
	local cframe, during = camera()
	expect(during, Enum.CameraType.Scriptable, "the camera type")
	near(cframe.Position, before.Position, "the position at the start")

	client:run(function()
		-- Roblox's controls would do this.
		owner:Move(Vector3.new(0, 0, -1))
	end)
	client:pressKey(Key.W)
	world:run(1)
	client:releaseKey(Key.W)
	world:run(1)
	local moved = camera().Position - before.Position
	assert(moved.Z < -30 and math.abs(moved.X) < 0.1, `the camera moved {moved}`)
	near(moveDirection(), Vector3.zero, "where the character is going")

	-- Shift goes further than Control in the same time.
	local function travel(modifier)
		local from = camera().Position
		client:pressKey(modifier):pressKey(Key.E)
		world:run(1)
		client:releaseKey(Key.E):releaseKey(modifier)
		world:run(1)
		return camera().Position.Y - from.Y
	end
	local fast, slow = travel(Key.LeftShift), travel(Key.LeftControl)
	assert(fast > slow * 5 and slow > 5, `faster went {fast} and slower {slow}`)

	-- The right button turns: moving the mouse right looks right, up looks up.
	client:hover(Vector2.new(600, 300))
	world:step()
	world:inputPress(client.side, "Right")
	world:step()
	world:step()
	world:inputMove(client.side, Vector2.new(700, 250))
	world:step()
	world:step()
	local look = camera().LookVector
	assert(look.X > 0.1 and look.Y > 0.05, `the camera looks {look}`)
	world:inputRelease(client.side, "Right")
	world:step()
	client:hover(Vector2.new(100, 100))
	world:step()
	near(camera().LookVector, look, "the direction after letting go")

	respawn(world, owner)
	expect(select(2, camera()), Enum.CameraType.Scriptable, "the camera type after a respawn")
	command(world, owner, "unfreecam")
	expect(select(2, camera()), kind, "the camera type afterwards")
	world:assertNoErrors()
end)

test("freecam looks around by dragging, but not from the thumbstick", function()
	local world, owner, client = start("touch")
	command(world, owner, "freecam")
	local function drag(from, to)
		-- A finger appears where it lands instead of moving there.
		world:inputOf(client.side).mouse = from
		world:inputPress(client.side, "Touch")
		world:inputMove(client.side, to)
		world:step()
		world:inputRelease(client.side, "Touch")
		world:step()
		return client:run(function()
			return world.game.Workspace.CurrentCamera.CFrame.LookVector
		end)
	end
	near(
		drag(Vector2.new(200, 600), Vector2.new(260, 600)),
		-Vector3.zAxis,
		"the direction after the thumbstick"
	)
	assert(drag(Vector2.new(900, 300), Vector2.new(960, 300)).X > 0.1, "dragging right should look right")
	world:assertNoErrors()
end)

test("field of view changes and goes back", function()
	local world, owner, client = start()
	local function fov()
		return client:run(function()
			return world.game.Workspace.CurrentCamera.FieldOfView
		end)
	end
	local before = fov()
	command(world, owner, "fov 100")
	expect(fov(), 100, "the field of view")
	command(world, owner, "fov 40")
	command(world, owner, "resetfov")
	expect(fov(), before, "the field of view afterwards")
	world:assertNoErrors()
end)

test("a client that connects late gets its effects", function()
	local world, owner, _, bob = start()
	command(world, owner, "float bob && noclip bob")
	local client = world:bootClient(bob)
	world:run(1)
	client:run(function()
		assert(world.game.Workspace:FindFirstChild("KeystoneFloat"), "Bob should be floating")
		assert(not bob.Character.Head.CanCollide, "Bob should pass through things")
	end)
	world:assertNoErrors()
end)

Harness.finish()
