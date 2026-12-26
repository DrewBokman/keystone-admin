--[[
	Flight: the commands, the server's half, the client's half and the maths, both where clients simulate
	their own character and with server authority.

	The harness has no physics. World-level tests carry characters towards the target the way an AlignPosition
	would, and the ones on a bench move the character themselves and look at every step.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Vector2, Vector3 = Datatypes.CFrame, Datatypes.Vector2, Datatypes.Vector3
local Enum, UDim2 = Datatypes.Enum, Datatypes.UDim2
local Key, State = Enum.KeyCode, Enum.HumanoidStateType
local test = Harness.test

local FRAME = 1 / 60
local OWNER, MOD, BOB = 1, 3, 30
local STATE_PREFIX = "Keystone_Flight"

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function near(actual, expected, what: string, tolerance: number?)
	local difference = actual - expected
	local distance = if type(difference) == "number" then math.abs(difference) else difference.Magnitude
	assert(distance <= (tolerance or 0.05), `{what} is {actual}, not {expected}`)
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end
local function humanoidOf(player)
	return player.Character:FindFirstChildOfClass("Humanoid")
end

local function rigOf(player)
	for _, child in rootOf(player):GetChildren() do
		if child:IsA("Attachment") and string.match(child.Name, "^KeystoneFlight%d+$") then
			return child
		end
	end
	return nil
end

--- Attributes that flight keeps on the root part while it runs.
local function stateOf(player)
	local state = {}
	for name, value in rootOf(player):GetAttributes() do
		if string.sub(name, 1, #STATE_PREFIX) == STATE_PREFIX then
			state[string.sub(name, #STATE_PREFIX + 1)] = value
		end
	end
	return state
end

local Game = {}
Game.__index = Game

--- An owner with a running client and Bob, high above the ground. Mode is an AuthorityMode. Options:
--- configure, the platform of the owner, and withBob to give Bob a client too.
local function start(mode: string, options)
	options = options or {}
	local world = Harness.new({
		authorityMode = mode,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	local self = setmetatable({ world = world, mode = mode, clients = {} }, Game)
	self.owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	self.bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	self.clients[self.owner] = world:bootClient(self.owner, { platform = options.platform })
	if options.withBob then
		self.clients[self.bob] = world:bootClient(self.bob)
	end
	world:run(1)
	self:place(self.owner, Vector3.new(0, 100, 0))
	self:place(self.bob, Vector3.new(0, 100, -300))
	for player in self.clients do
		self:look(player, -Vector3.zAxis)
	end
	return self, self.owner, self.clients[self.owner], self.bob, self.clients[self.bob]
end

--- Reads something the way the side that moves the character sees it.
function Game:see(player, read)
	local client = self.clients[player]
	if self.mode == "Server" or not client then
		local result
		self.world:await(function()
			result = read()
		end)
		return result
	end
	return client:run(read)
end

function Game:place(player, position)
	self.world:await(function()
		player.Character:PivotTo(CFrame.new(position))
	end)
end

function Game:look(player, direction)
	self.clients[player]:run(function()
		self.world.game.Workspace.CurrentCamera.CFrame = CFrame.lookAt(Vector3.zero, direction)
	end)
end

--- Holds a key for a frame. Flight looks at keys once per frame, so it can miss shorter taps.
function Game:tap(player, key)
	self.clients[player]:pressKey(key)
	self.world:step()
	self.clients[player]:releaseKey(key)
	self.world:step()
end

--- Runs a line of commands. Returns the answer to the last one.
function Game:command(text: string, player)
	local request = self.world.game.ReplicatedStorage.Keystone.Request
	local response = self.world:invokeRemote(player or self.owner, request, "run", text)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	self.world:run(0.1)
	return last.Message
end

function Game:refuse(text: string, expected: string)
	local request = self.world.game.ReplicatedStorage.Keystone.Request
	local response = self.world:invokeRemote(self.owner, request, "run", text)
	local last = response.Results[#response.Results]
	assert(not last.Ok, `"{text}" should have been refused`)
	assert(string.find(last.Message, expected, 1, true), `"{text}" was refused with: {last.Message}`)
end

--- What the flight asks of the engine, or nil without one.
function Game:flight(player)
	return self:see(player, function()
		local rig = rigOf(player)
		if not rig then
			return nil
		end
		local root, humanoid = rootOf(player), humanoidOf(player)
		return {
			Rig = rig,
			Target = rig.AlignPosition.Position,
			Force = rig.AlignPosition.MaxForce,
			Torque = rig.AlignOrientation.MaxTorque,
			Rigid = rig.AlignOrientation.RigidityEnabled,
			Facing = rig.AlignOrientation.CFrame,
			Position = root.Position,
			Mass = root.AssemblyMass,
			PlatformStand = humanoid.PlatformStand,
			CanSit = humanoid:GetStateEnabled(State.Seated),
			State = stateOf(player),
		}
	end)
end

--- Lets time pass while an imitation of the constraints moves a character.
function Game:fly(player, seconds: number)
	for _ = 1, math.max(1, math.round(seconds / FRAME)) do
		self.world:step()
		self:see(player, function()
			local rig, root = rigOf(player), rootOf(player)
			if rig and rig.AlignPosition.MaxForce > 0 and not root.Anchored then
				local position = root.Position:Lerp(rig.AlignPosition.Position, 0.5)
				root.CFrame = CFrame.new(position) * rig.AlignOrientation.CFrame.Rotation
			end
		end)
	end
end

--- Checks that nothing of a flight is left on any side.
function Game:expectNothingLeft(player)
	self.world:run(2.5)
	local function check()
		expect(rigOf(player), nil, "the rig")
		expect(next(stateOf(player)), nil, "the flight attributes")
		expect(player:FindFirstChild("KeystoneFlightInput"), nil, "the input")
		for _, part in player.Character:GetDescendants() do
			if part:IsA("BasePart") then
				expect(part:GetAttribute("Keystone_FlightNoclipped"), nil, "the collision mark")
			end
		end
	end
	self:see(player, check)
	self.world:await(check)
end

--- The names of the body parts that collide.
function Game:colliding(player): string
	return self:see(player, function()
		local names = {}
		for _, part in player.Character:GetDescendants() do
			if part:IsA("BasePart") and part.CanCollide then
				table.insert(names, part.Name)
			end
		end
		table.sort(names)
		return table.concat(names, " ")
	end)
end

--- Gives a client a text box and puts the cursor in it.
function Game:startTyping(player)
	local client = self.clients[player]
	local box = client:run(function()
		local Instance = client:env().Instance
		local gui = Instance.new("ScreenGui")
		local textBox = Instance.new("TextBox")
		textBox.Size = UDim2.fromOffset(200, 40)
		textBox.Position = UDim2.fromOffset(600, 400)
		textBox.Parent = gui
		gui.Parent = player.PlayerGui
		return textBox
	end)
	client:focus(box)
	return function()
		client:run(function()
			box:ReleaseFocus()
		end)
	end
end

--- Runs a test in both authority modes.
local function both(name: string, body)
	test(name, function()
		body("Automatic")
	end)
	test(`{name}, with server authority`, function()
		body("Server")
	end)
end

------------------------------------------------------------------------------------------- taking off

both("taking off with the defaults", function(mode)
	local game, owner = start(mode)
	expect(game:command("fly"), "Gave Olga flight at 120 studs per second.", "the answer")
	local flight = game:flight(owner)
	near(flight.Target, Vector3.new(0, 100, 0), "the target at rest")
	near(flight.Force, flight.Mass * 196.2 * 30, "the force", 1)
	expect(flight.Rigid, true, "whether the turning is rigid")
	expect(flight.PlatformStand, true, "PlatformStand")
	expect(flight.CanSit, false, "whether seats catch the player")
	expect(flight.Rig:GetAttribute("Speed"), 120, "the default speed")
	expect(flight.Rig:GetAttribute("Noclip"), true, "the default for noclip")
	expect(owner:GetAttribute("Keystone_Fly"), true, "the attribute for the experience")
	expect(rootOf(owner).Anchored, false, "whether the root is anchored")
	game.world:assertNoErrors()
end)

both("speeding up, cruising, leaning and stopping", function(mode)
	local game, owner, client = start(mode)
	game:command("fly")
	client:pressKey(Key.W)
	game:fly(owner, 0.2)
	local slow = game:flight(owner).State.Pace
	assert(slow > 1 and slow < 2, `the pace after 0.2 seconds is {slow}`)
	game:fly(owner, 1)
	local flight = game:flight(owner)
	near(flight.State.Pace, 2, "the pace at full speed")
	near(flight.Facing.LookVector.Y, -math.sin(math.rad(15)), "the lean at 2 studs per frame")
	local before = flight.Position
	game:fly(owner, 1)
	near(game:flight(owner).Position - before, Vector3.new(0, 0, -120), "the way in a second", 1)

	client:releaseKey(Key.W)
	game:fly(owner, 0.5)
	local stopped = game:flight(owner)
	game:fly(owner, 0.5)
	near(game:flight(owner).Position, stopped.Position, "the position after stopping")
	near(stopped.Facing.LookVector, -Vector3.zAxis, "the facing at rest")
	expect(stopped.State.Pace, 1, "the pace at rest")
	game.world:assertNoErrors()
end)

both("steering with keys, following the camera", function(mode)
	local game, owner, client = start(mode)
	game:command("fly")
	local function way(direction, seconds)
		local before = game:flight(owner).Position
		game:fly(owner, seconds or 0.5)
		near((game:flight(owner).Position - before).Unit, direction.Unit, "the direction", 0.02)
	end
	for key, direction in
		{
			[Key.W] = -Vector3.zAxis,
			[Key.S] = Vector3.zAxis,
			[Key.A] = -Vector3.xAxis,
			[Key.D] = Vector3.xAxis,
			[Key.Space] = Vector3.yAxis,
			[Key.Q] = -Vector3.yAxis,
		}
	do
		client:pressKey(key)
		way(direction)
		client:releaseKey(key)
		game:fly(owner, 0.5)
	end
	client:pressKey(Key.W)
	game:look(owner, Vector3.new(1, 1, 0))
	game.world:step()
	way(Vector3.new(1, 1, 0))
	client:pressKey(Key.D)
	game:look(owner, Vector3.xAxis)
	game:fly(owner, 0.5)
	local before = game:flight(owner).Position
	game:fly(owner, 0.5)
	near((game:flight(owner).Position - before).Magnitude, 60, "the diagonal way", 1)
	game.world:assertNoErrors()
end)

both("gamepads", function(mode)
	local game, owner, client = start(mode, { platform = "gamepad" })
	game:command("fly")
	client:moveStick(Key.Thumbstick1, Vector2.new(0, 1))
	game:fly(owner, 0.5)
	assert(game:flight(owner).Position.Z < -20, "the stick should move the character")
	client:moveStick(Key.Thumbstick1, Vector2.zero)
	game:fly(owner, 0.5)
	for key, sign in { [Key.ButtonA] = 1, [Key.ButtonB] = -1, [Key.DPadUp] = 1, [Key.DPadDown] = -1 } do
		local before = game:flight(owner).Position.Y
		client:pressKey(key)
		game:fly(owner, 0.5)
		client:releaseKey(key)
		game:fly(owner, 0.5)
		assert((game:flight(owner).Position.Y - before) * sign > 20, `{key.Name} should climb or sink`)
	end
	game:tap(owner, Key.ButtonL3)
	game:fly(owner, 0.1)
	expect(game:flight(owner).Force, 0, "the force after L3")
	game.world:assertNoErrors()
end)

test("what steers comes in the order of the rework: actions, the humanoid, control scripts, keys", function()
	local game, owner, client = start("Automatic")
	game:command("fly")
	local function direction()
		game:fly(owner, 0.5)
		local before = game:flight(owner).Position
		game:fly(owner, 0.2)
		local way = game:flight(owner).Position - before
		return if way.Magnitude > 1 then way.Unit else Vector3.zero
	end
	client:pressKey(Key.S)
	near(direction(), Vector3.zAxis, "the direction with keys", 0.02)
	-- A stand-in for Roblox's control scripts, which know about thumbsticks on the screen
	client:run(function()
		local module = client:env().Instance.new("ModuleScript")
		module.Name = "PlayerModule"
		Instances.record(module).source = {
			path = "PlayerModule",
			text = [[
				local controls = {}
				function controls:GetMoveVector() return Vector3.new(-0.5, 0, 0) end
				return { GetControls = function() return controls end }
			]],
		}
		module.Parent = owner.PlayerScripts
	end)
	near(direction(), -Vector3.xAxis, "the direction of the control scripts", 0.02)
	client:run(function()
		owner:Move(Vector3.xAxis)
	end)
	near(direction(), Vector3.xAxis, "the direction the humanoid goes in", 0.02)

	local action = client:run(function()
		local Instance = client:env().Instance
		local folder = Instance.new("Folder")
		folder.Name = "InputContexts"
		local context = Instance.new("InputContext")
		context.Name = "CharacterContext"
		context.Parent = folder
		local move = Instance.new("InputAction")
		move.Name = "MoveAction"
		move.Type = Enum.InputActionType.Direction2D
		local binding = Instance.new("InputBinding")
		binding.Type = Enum.InputBindingType.Scriptable
		binding.Parent = move
		move.Parent = context
		folder.Parent = owner
		binding:Fire(Vector2.new(0, 1))
		return move
	end)
	near(direction(), -Vector3.zAxis, "the direction of the action", 0.02)
	client:run(function()
		action.Enabled = false
	end)
	near(direction(), Vector3.xAxis, "the direction when the action is off", 0.02)
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- toggling

both("the toggle lets go, puts the character upright and takes off where it is", function(mode)
	local game, owner, client = start(mode)
	game:command("fly")
	client:pressKey(Key.W)
	game:fly(owner, 0.5)
	game:tap(owner, Key.E)
	client:releaseKey(Key.W)
	game.world:step()
	-- Tipped over by whatever it landed on
	game:see(owner, function()
		local root = rootOf(owner)
		root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, 0, math.rad(80))
	end)
	game.world:run(0.05)
	local landing = game:flight(owner)
	expect(landing.Force, 0, "the force after landing")
	expect(landing.Rigid, false, "whether the turning is rigid")
	assert(landing.Torque > 1e9, "a tipping character should be put upright")
	near(landing.Facing.UpVector, Vector3.yAxis, "up while landing")
	expect(landing.PlatformStand, false, "PlatformStand")
	expect(landing.CanSit, true, "whether seats work")
	assert(game:colliding(owner) ~= "", "the character should collide again")
	expect(owner:GetAttribute("Keystone_Fly"), true, "the effect, which goes on")

	game.world:run(0.6)
	expect(game:flight(owner).Torque, 0, "the torque after landing")
	game:place(owner, Vector3.new(50, 20, 0))
	client:pressKey(Key.E)
	game.world:run(0.5)
	local again = game:flight(owner)
	assert(again.Force > 0 and again.PlatformStand, "it should fly again")
	near(again.Target, Vector3.new(50, 20, 0), "the target")
	expect(game:colliding(owner), "", "what collides")
	client:releaseKey(Key.E)
	game.world:run(0.2)
	assert(game:flight(owner).Force > 0, "holding or letting go shouldn't toggle again")
	game.world:assertNoErrors()
end)

both("a toggle key that is already held doesn't end the flight as it begins", function(mode)
	local game, owner, client = start(mode)
	game:command("fly")
	client:pressKey(Key.E)
	game.world:run(0.1)
	game:command("fly")
	assert(game:flight(owner).Force > 0, "it should be flying")
	client:releaseKey(Key.E)
	game.world:step()
	game:tap(owner, Key.E)
	game.world:step()
	expect(game:flight(owner).Force, 0, "the force after toggling")
	game.world:assertNoErrors()
end)

--- Whether a player has been told something.
local function hasRead(player, text: string): boolean
	for _, instance in player.PlayerGui:GetDescendants() do
		if instance:IsA("TextLabel") and string.find(instance.Text, text, 1, true) then
			return true
		end
	end
	return false
end

test("the toggle key can be changed, and the player hears which one it is", function()
	local game, owner, client = start("Automatic", {
		configure = function(config)
			config.Interface.FlightKey = "G"
		end,
	})
	game:command("fly")
	assert(hasRead(owner, "You can fly. Press G to stop and start."), "the player should hear about G")
	game:tap(owner, Key.E)
	game.world:step()
	assert(game:flight(owner).Force > 0, "E shouldn't do anything")
	game:tap(owner, Key.G)
	game.world:step()
	expect(game:flight(owner).Force, 0, "the force after G")
	game.world:assertNoErrors()
end)

test("players hear about the controls they have, once per flight", function()
	for platform, text in
		{
			touch = "Tap Flight to stop and start. The jump button goes up.",
			gamepad = "Press the left stick to stop and start.",
		}
	do
		local game, owner = start("Automatic", { platform = platform })
		game:command("fly")
		assert(hasRead(owner, text), `someone on {platform} should hear: {text}`)
		game.world:run(20)
		game.world:await(function()
			owner:LoadCharacterAsync()
		end)
		game.world:run(0.5)
		assert(game:flight(owner).Force > 0, "it should fly again")
		assert(not hasRead(owner, text), "a respawn shouldn't explain it again")
		game.world:assertNoErrors()
	end
end)

test("toggle keys that can't work are reported and replaced by E", function()
	for name, problem in
		{
			Flap = 'no key called "Flap"',
			Unknown = "no key called",
			Space = "Space already does something else in flight. Using E.",
			Q = "Q already does something else in flight",
			W = "W already does something else in flight",
			ButtonA = "ButtonA already does something else in flight",
			ButtonL3 = "ButtonL3 already does something else in flight",
			Semicolon = "Semicolon already opens the command bar",
			F4 = "F4 already opens the panel",
			[5] = "expected string, got number",
		}
	do
		local world = Harness.new({
			configure = function(config)
				config.Interface.FlightKey = name
			end,
		})
		world:bootServer()
		expect(#world.errors, 1, `the number of problems with {name}`)
		assert(string.find(world.errors[1].message, problem, 1, true), world.errors[1].message)
		local settings = world:require(world.game.ServerScriptService.Keystone.Server.Settings)
		expect(settings.Interface.FlightKey, Key.E, "the key")
	end

	-- E itself can be taken too.
	local world = Harness.new({
		configure = function(config)
			config.Interface.PanelKey = "E"
		end,
	})
	world:bootServer()
	expect(
		world.errors[1].message,
		"[Keystone] Config.Interface.FlightKey: E already opens the panel. Using F.",
		""
	)
	local settings = world:require(world.game.ServerScriptService.Keystone.Server.Settings)
	expect(settings.Interface.FlightKey, Key.F, "the key when E is taken")
end)

test("touch screens get a button for toggling and climb with the jump button", function()
	local game, owner, client = start("Automatic", { platform = "touch" })
	game:command("fly")
	local action = client:holdAction("KeystoneFlightToggle", true)
	expect(action.position, UDim2.fromScale(0.64, 0.1), "where the button is")
	game.world:step()
	client:holdAction("KeystoneFlightToggle", false)
	game.world:step()
	expect(game:flight(owner).Force, 0, "the force after the button")
	client:holdAction("KeystoneFlightToggle", true)
	game.world:step()
	client:holdAction("KeystoneFlightToggle", false)
	game.world:step()

	client:holdJump(true)
	game:fly(owner, 0.5)
	assert(game:flight(owner).Position.Y > 120, "jump should climb")
	client:holdJump(false)
	game:command("unfly")
	assert(not pcall(client.holdAction, client, "KeystoneFlightToggle", true), "the button should be gone")
	game.world:assertNoErrors()
end)

both("keys and gamepads work on devices that also have touch", function(mode)
	local game, owner, client = start(mode, { platform = "touch" })
	game:command("fly")
	for key, sign in { [Key.Space] = 1, [Key.Q] = -1, [Key.ButtonA] = 1, [Key.ButtonB] = -1 } do
		local before = game:flight(owner).Position.Y
		client:pressKey(key)
		game:fly(owner, 0.5)
		client:releaseKey(key)
		game:fly(owner, 0.5)
		assert((game:flight(owner).Position.Y - before) * sign > 20, `{key.Name} should climb or sink`)
	end
	-- The button and a key at once
	client:holdJump(true)
	client:pressKey(Key.Q)
	local before = game:flight(owner).Position.Y
	game:fly(owner, 0.5)
	near(game:flight(owner).Position.Y, before, "the height with both held", 4)
	client:holdJump(false)
	game:fly(owner, 0.5)
	assert(game:flight(owner).Position.Y < before - 20, "Q should go on")
	client:releaseKey(Key.Q)
	game:tap(owner, Key.E)
	expect(game:flight(owner).Force, 0, "the force after E")
	game.world:assertNoErrors()
end)

both("the button works right after typing, also with a key that got stuck", function(mode)
	local game, owner, client = start(mode, { platform = "touch" })
	game:command("fly")
	local function tapButton()
		client:holdAction("KeystoneFlightToggle", true)
		game.world:step()
		client:holdAction("KeystoneFlightToggle", false)
		game.world:step()
	end
	client:pressKey(Key.E)
	game.world:step()
	expect(game:flight(owner).Force, 0, "the force after E")
	local stopTyping = game:startTyping(owner)
	client:releaseKey(Key.E)
	game.world:run(0.2)
	-- The touch that presses the button also takes the focus away.
	stopTyping()
	tapButton()
	assert(game:flight(owner).Force > 0, "the first tap should start flight")
	tapButton()
	expect(game:flight(owner).Force, 0, "the force after the second tap")
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- commands

both("flyspeed changes the speed without interrupting the flight", function(mode)
	local game, owner, client = start(mode)
	game:command("fly me 300")
	local rig = game:flight(owner).Rig
	client:pressKey(Key.W)
	game:fly(owner, 1)
	near(game:flight(owner).State.Pace, 5, "the pace")
	expect(
		game:command("flyspeed me 60"),
		"Set the flying speed of Olga to 60 studs per second.",
		"the answer"
	)
	local slower = game:flight(owner)
	expect(slower.Rig, rig, "the rig")
	near(slower.State.Pace, 1, "the pace after slowing down")
	assert((slower.Target - slower.Position).Magnitude < 35, "the target should have come closer")
	local before = slower.Position
	game:fly(owner, 1)
	assert(game:flight(owner).Position.Z < before.Z - 50, "it should go on")
	game:command("flightspeed me 600")
	game:fly(owner, 1)
	near(game:flight(owner).State.Pace, 10, "the pace after speeding up")
	near(game:flight(owner).Facing.LookVector.Y, -math.sin(math.rad(45)), "the lean, which has a limit")

	client:releaseKey(Key.W)
	game.world:await(function()
		owner:LoadCharacterAsync()
	end)
	game.world:run(0.5)
	expect(game:flight(owner).Rig:GetAttribute("Speed"), 600, "the speed after a respawn")
	game.world:assertNoErrors()
end)

test("arguments, limits and other names", function()
	local game, _, _, bob = start("Automatic", { withBob = true })
	game:refuse("fly bob 3001", "can't be higher than 3000")
	game:refuse("fly bob 4", "can't be lower than 5")
	game:refuse("fly bob 100 maybe", "noclip needs to be on or off")
	game:refuse("flyspeed bob 100", "Flight isn't on for Bob")
	expect(game:command("flight bob 3000 off"), "Gave Bob flight at 3000 studs per second.", "the answer")
	expect(game:flight(bob).Rig:GetAttribute("Speed"), 3000, "the speed")
	expect(game:flight(bob).Rig:GetAttribute("Noclip"), false, "noclip")
	game:refuse("flyspeed bob 5000", "can't be higher than 3000")
	expect(game:command("ground bob"), "Removed flight from Bob.", "the answer")
	-- The order of the arguments is the one of Adonis, and of Keystone's other commands for speeds.
	game:refuse("flyspeed bob", "Usage: flyspeed <players> <speed>")
	game:command("flynoclip bob && float bob")
	expect(bob:GetAttribute("Keystone_Fly"), nil, "flight while floating")
	game:command("fly bob")
	expect(bob:GetAttribute("Keystone_Float"), nil, "float while flying")
	game.world:assertNoErrors()
end)

both("flight ends a launch, which would take the player back to where it began", function(mode)
	local game, _, _, bob, bobClient = start(mode, { withBob = true })
	game:command("launch bob")
	expect(bob:GetAttribute("Keystone_Launch"), true, "the launch")
	game:command("fly bob")
	expect(bob:GetAttribute("Keystone_Launch"), nil, "the launch during flight")
	bobClient:pressKey(Key.Q)
	local last = game:flight(bob).Position.Y
	for _ = 1, 40 do
		game:fly(bob, 0.1)
		local height = game:flight(bob).Position.Y
		assert(height <= last + 0.1, `Bob went up from {last} to {height}`)
		last = height
	end
	assert(last < -200, `Bob only got down to {last}`)
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- noclip

both("flight's noclip and the command's don't end each other", function(mode)
	-- Features/Movement/Client/Effects/Noclip needs the client to simulate the character.
	local game, owner = start(mode)
	local before = game:colliding(owner)
	assert(before ~= "", "something should collide")

	game:command("fly")
	expect(game:colliding(owner), "", "what collides in flight")
	game:command("unfly")
	expect(game:colliding(owner), before, "what collides after flight")
	if mode == "Server" then
		game.world:assertNoErrors()
		return
	end

	for _, order in
		{
			{ "noclip", "fly", "unfly", "clip" },
			{ "fly", "noclip", "unfly", "clip" },
			{ "noclip", "fly", "clip", "unfly" },
			{ "fly", "noclip", "clip", "unfly" },
		}
	do
		for index, name in order do
			game:command(name)
			local wanted = if index == 4 then before else ""
			expect(
				game:colliding(owner),
				wanted,
				`what collides after {name}, step {index} of {order[1]} first`
			)
		end
	end
	game:command("fly me 120 off")
	expect(game:colliding(owner), before, "what collides in flight without noclip")
	game:command("noclip")
	expect(game:colliding(owner), "", "what collides with the command's noclip")
	game:command("clip")
	expect(game:colliding(owner), before, "what collides after the command's noclip")
	game.world:assertNoErrors()
end)

both("walls stop flight without noclip, at any speed", function(mode)
	local game, owner, client = start(mode)
	game.world:await(function()
		local wall = game.world:env().Instance.new("Part")
		wall.Size = Vector3.new(400, 400, 1)
		wall.CFrame = CFrame.new(0, 100, -200)
		wall.Anchored = true
		wall.Parent = game.world.game.Workspace
	end)
	for _, speed in { 120, 3000 } do
		game:command(`goto bob && fly me {speed} off`)
		game:place(owner, Vector3.new(0, 100, 0))
		game.world:run(0.6)
		client:pressKey(Key.W)
		game:fly(owner, 3)
		client:releaseKey(Key.W)
		local z = game:flight(owner).Position.Z
		-- The wall's face is at -199.5, and the torso is 2 wide with a gap of half a stud.
		near(z, -198, `how far it got at {speed}`, 0.2)
	end
	game:command("fly me 3000")
	client:pressKey(Key.W)
	game:fly(owner, 1)
	assert(game:flight(owner).Position.Z < -300, "noclip should pass through")
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the bench

--- One flight whose steps are taken by hand, on a server with authority and a client that has the input.
local function bench(options)
	options = options or {}
	local world = Harness.new({ authorityMode = "Server" })
	world:bootServer()
	local player = world:addPlayer({ Name = "Olga", UserId = OWNER })
	local client = world:bootClient(player)
	world:run(0.5)
	local Flight = world:require(world.game.ServerScriptService.Keystone.Shared.Flight)
	local self = { world = world, player = player, client = client, root = rootOf(player), Flight = Flight }
	world:await(function()
		if options.prepare then
			options.prepare(player)
		end
		player.Character:PivotTo(CFrame.new(options.at or Vector3.new(0, 100, 0)))
		self.rig = Flight.CreateRig(self.root, 1, options.speed or 120, options.noclip ~= false)
		self.context = Flight.SetupContext(player, Key.E)
		self.flight =
			Flight.new(player, player.Character, humanoidOf(player), self.root, self.rig, self.context)
	end)

	function self.fire(action: string, value)
		client:run(function()
			self.context[action].Client:Fire(value)
		end)
	end
	--- Takes steps, and moves the character to its target after each if it should follow.
	function self.step(count: number?, follow: boolean?, delta: number?)
		for _ = 1, count or 1 do
			world:await(function()
				self.flight:Step(delta or FRAME)
				if follow then
					self.root.CFrame = CFrame.new(self.rig.AlignPosition.Position)
				end
			end)
		end
		return self.rig.AlignPosition.Position
	end
	function self.part(size, position, loose: boolean?)
		local part
		world:await(function()
			part = world:env().Instance.new("Part")
			part.Size = size
			part.CFrame = CFrame.new(position)
			part.Anchored = not loose
			part.Parent = world.game.Workspace
		end)
		return part
	end
	self.fire("Look", -Vector3.zAxis)
	return self
end

test("the first steps are the ones of the rework", function()
	local on = bench()
	on.step()
	on.fire("Move", Vector2.new(0, 1))
	-- 2 studs per frame, reached in steps of a 25th from 1.
	local target = Vector3.new(0, 100, 0)
	for frame = 1, 30 do
		target -= Vector3.zAxis * math.min(1 + frame * 2 / 25, 2)
		near(on.step(), target, `the target after {frame} frames`, 1e-3)
	end
	near(on.rig.AlignOrientation.CFrame.LookVector.Y, -math.sin(math.rad(15)), "the lean", 1e-3)
	on.world:assertNoErrors()
end)

test("a slow device takes bigger steps, but not without limit", function()
	local on = bench()
	on.step()
	on.fire("Move", Vector2.new(1, 0))
	on.step(30, true)
	local before = on.root.Position
	near(on.step(1, true, 1 / 20) - before, Vector3.new(6, 0, 0), "a step at 20 frames per second", 1e-3)
	before = on.root.Position
	near(on.step(1, true, 5) - before, Vector3.new(12, 0, 0), "a step after hanging for 5 seconds", 1e-3)
	on.world:assertNoErrors()
end)

test("the target never runs far ahead of a character that is held back", function()
	local on = bench({ speed = 300 })
	on.step()
	on.fire("Move", Vector2.new(0, 1))
	local target = on.step(600)
	near((target - on.root.Position).Magnitude, 5 * 30 + 4 + 5, "the lead", 1e-2)
	-- Slowing down brings the target closer instead of dropping it.
	on.fire("Move", Vector2.zero)
	on.world:await(function()
		on.Flight.Configure(on.rig, 60, true)
	end)
	near((on.step() - on.root.Position).Magnitude, 30 + 4, "the lead after slowing down", 1e-2)
	on.world:assertNoErrors()
end)

test("hostile input can't do more than a stick", function()
	local on = bench()
	local huge, nan = math.huge, 0 / 0
	on.step()
	for _, move in
		{
			Vector2.new(1e30, 0),
			Vector2.new(huge, 0),
			Vector2.new(nan, nan),
			Vector2.new(-huge, huge),
			Vector2.new(3e38, 3e38),
		}
	do
		for _, look in
			{
				Vector3.new(nan, 0, 0),
				Vector3.new(huge, -huge, 0),
				Vector3.new(3e38, 3e38, 3e38),
				Vector3.zero,
				Vector3.yAxis,
			}
		do
			for _, vertical in { nan, huge, -huge, 1e300 } do
				on.fire("Move", move)
				on.fire("Look", look)
				on.fire("TouchVertical", vertical)
				local before = on.root.Position
				local target = on.step(1, true)
				local way = (target - before).Magnitude
				assert(way <= 2 + 1e-3, `{move} {look} {vertical} went {way} studs`)
				local facing = on.rig.AlignOrientation.CFrame
				assert(facing.LookVector.Magnitude < 1.01, `{look} turned to {facing}`)
			end
		end
	end
	on.world:assertNoErrors()
end)

test("values on the rig that make no sense don't move anything", function()
	local on = bench()
	on.step()
	on.fire("Move", Vector2.new(0, 1))
	for _, speed in { 0 / 0, -100, "fast", -math.huge } do
		on.world:await(function()
			on.rig:SetAttribute("Speed", speed)
		end)
		local before = on.root.Position
		near(on.step(5, true), before, `the target with a speed of {speed}`, 1e-3)
	end
	on.world:await(function()
		on.rig:SetAttribute("Speed", 1e9)
	end)
	on.step(60, true)
	local before = on.root.Position
	near((on.step(1, true) - before).Magnitude, 50, "the fastest step", 1e-2)
	on.world:assertNoErrors()
end)

test("looking straight up or down keeps a facing", function()
	local on = bench()
	on.step()
	for _, look in { Vector3.yAxis, -Vector3.yAxis } do
		on.fire("Look", look)
		on.step()
		near(on.rig.AlignOrientation.CFrame.LookVector, look, "the facing", 1e-3)
	end
	on.world:assertNoErrors()
end)

test("a step taken again from the same state ends the same way", function()
	local on = bench({ noclip = false })
	on.part(Vector3.new(100, 100, 1), Vector3.new(0, 100, -30))
	on.step()
	on.fire("Move", Vector2.new(0.6, 0.8))
	on.step(40, true)
	-- What a rollback restores: attributes and the character
	local saved, cframe = on.root:GetAttributes(), on.root.CFrame
	local function replay(flight)
		local targets = {}
		on.world:await(function()
			for name in on.root:GetAttributes() do
				on.root:SetAttribute(name, saved[name])
			end
			on.root.CFrame = cframe
		end)
		on.flight = flight
		for _ = 1, 20 do
			table.insert(targets, on.step(1, true))
		end
		return targets
	end
	local first = replay(on.flight)
	local other
	on.world:await(function()
		local character = on.player.Character
		other = on.Flight.new(on.player, character, humanoidOf(on.player), on.root, on.rig, on.context)
	end)
	local second = replay(other)
	for index, target in first do
		expect(second[index], target, `target {index}`)
	end
	on.world:assertNoErrors()
end)

test("a wall is slid along and corners aren't cut", function()
	local on = bench({ noclip = false })
	on.part(Vector3.new(200, 200, 2), Vector3.new(0, 100, -10))
	on.step()
	on.fire("Move", Vector2.new(0.6, 0.8))
	on.step(60, true)
	-- The face is at -9 and the torso needs 1.5 studs.
	near(on.root.Position.Z, -7.5, "the distance to the wall", 0.1)
	assert(on.root.Position.X > 40, "it should slide to the right")

	-- A target that is around the corner isn't reached through it.
	local held = bench({ noclip = false })
	held.part(Vector3.new(10, 100, 10), Vector3.new(0, 100, -10))
	held.step()
	held.fire("Move", Vector2.new(0, 1))
	local target = held.step(60)
	near(target.Z, -3.5, "the target in front of the corner", 0.1)
	held.fire("Move", Vector2.new(1, 0))
	held.step(15)
	held.fire("Move", Vector2.new(0, 1))
	target = held.step(60)
	-- The torso has to fit between the way there and the corner at 5, -5.
	local way = target * Vector3.new(1, 0, 1)
	local gap = Vector3.new(5, 0, -5):Cross(way.Unit).Y
	assert(gap < -1.4, `the way to {target} passes the corner at {-gap} studs`)
	on.world:assertNoErrors()
	held.world:assertNoErrors()
end)

test("loose things are pushed, but the target stays close to them", function()
	local on = bench({ noclip = false })
	local crate = on.part(Vector3.new(6, 6, 6), Vector3.new(0, 100, -10), true)
	on.step()
	on.fire("Move", Vector2.new(0, 1))
	local target = on.step(60)
	-- The face is at -7. The thinner sphere for pushing is 0.9 wide and may go 2 studs further.
	near(target.Z, -7 + 0.9 - 2, "the target in front of the crate", 0.1)
	on.world:await(function()
		crate.Anchored = true
	end)
	near(on.step().Z, -5.5, "the target when the crate is fixed", 0.1)
	on.world:await(function()
		crate.CanCollide = false
	end)
	assert(on.step(30).Z < -20, "things that don't collide shouldn't stop it")
	on.world:assertNoErrors()
end)

test("there is room for the legs, unless the ceiling is too low", function()
	local on = bench({ noclip = false, at = Vector3.new(0, 10, 0) })
	on.part(Vector3.new(100, 2, 100), Vector3.new(0, 0, 0))
	on.step()
	on.fire("TouchVertical", -1)
	on.step(60, true)
	-- The floor is at 1. The hip height is 2, half the root part 1 and the gap half a stud.
	near(on.root.Position.Y, 4.5, "the height above the floor", 0.05)
	on.part(Vector3.new(100, 2, 100), Vector3.new(0, 6, 0))
	on.world:await(function()
		on.root.CFrame = CFrame.new(0, 3, 0)
	end)
	on.fire("TouchVertical", 0)
	on.step(10, true)
	near(on.root.Position.Y, 3.5, "the height below a ceiling at 5", 0.1)
	on.world:assertNoErrors()
end)

test("R6 stands on its legs", function()
	local on = bench({
		noclip = false,
		at = Vector3.new(0, 10, 0),
		prepare = function(player)
			local humanoid = humanoidOf(player)
			humanoid.RigType = Enum.HumanoidRigType.R6
			humanoid.HipHeight = 0
			local leg = player.Character:FindFirstChild("LeftUpperLeg")
			leg.Name = "Left Leg"
			leg.Size = Vector3.new(1, 2, 1)
		end,
	})
	on.part(Vector3.new(100, 2, 100), Vector3.new(0, 0, 0))
	on.step()
	on.fire("TouchVertical", -1)
	on.step(60, true)
	near(on.root.Position.Y, 4.5, "the height above the floor", 0.05)
	on.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the server moves you

both("teleports by the server stick", function(mode)
	local game, owner, client, bob = start(mode, { withBob = true })
	-- What the server decides arrives a moment later where the client moves the character.
	local function settle(position, what)
		game:fly(owner, 1.5)
		near(game:flight(owner).Position, position, what, 2)
	end
	for _, noclip in { "on", "off" } do
		game:place(owner, Vector3.new(0, 100, 0))
		game:command(`fly me 1000 {noclip}`)
		client:pressKey(Key.W)
		game:fly(owner, 1)
		client:releaseKey(Key.W)
		game:fly(owner, 0.5)

		-- 5 studs are too few to notice without being told.
		local before = game:flight(owner).Position
		game:command("offset 5 0 0")
		settle(before + Vector3.new(5, 0, 0), "a short offset")
		game:command("position 500 80 500")
		settle(Vector3.new(500, 80, 500), "the position")
		game:command("return")
		settle(before + Vector3.new(5, 0, 0), "the way back")
		game:command("goto bob")
		game:fly(owner, 1)
		assert(
			(game:flight(owner).Position - rootOf(bob).Position).Magnitude < 15,
			"goto should stick while flying"
		)
		game:command("fly bob && position 0 300 0 && bring bob")
		game:fly(bob, 1)
		assert((game:flight(bob).Position - rootOf(owner).Position).Magnitude < 15, "bring should stick")
		game:command("unfly bob")
		game:place(bob, Vector3.new(0, 100, -300))

		before = game:flight(owner).Position
		game:command("refresh me")
		game.world:run(0.5)
		settle(before, "the place after a refresh")
		assert(game:flight(owner).Force > 0, "flight should go on after a refresh")
	end
	game.world:assertNoErrors()
end)

test("the notice of a teleport may arrive before the character does", function()
	local game, owner = start("Automatic")
	game:command("fly")
	game.world:await(function()
		rootOf(owner):SetAttribute("Keystone_Moved", 100)
	end)
	game:fly(owner, 0.2)
	game:place(owner, Vector3.new(20, 100, 0))
	game:fly(owner, 1)
	near(game:flight(owner).Position, Vector3.new(20, 100, 0), "the position")
	game.world:assertNoErrors()
end)

test("a teleport that arrives just after flight begins sticks", function()
	for _, delay in { 0.1, 0.3 } do
		for _, isToggled in { false, true } do
			local game, owner = start("Automatic")
			if isToggled then
				game:command("fly")
				game:tap(owner, Key.E)
			end
			-- The notice first, then the flight, then the character
			game.world:await(function()
				rootOf(owner):SetAttribute("Keystone_Moved", 100)
			end)
			if isToggled then
				game:tap(owner, Key.E)
			else
				game:command("fly")
			end
			game:fly(owner, delay)
			game:place(owner, Vector3.new(40, 100, 0))
			game:fly(owner, 1)
			local what = `the position when it came {delay} s after {if isToggled then "E" else "take-off"}`
			near(game:flight(owner).Position, Vector3.new(40, 100, 0), what)
			game.world:assertNoErrors()
		end
	end
end)

both("scripts of the experience can teleport people in flight over any distance", function(mode)
	local game, owner = start(mode)
	local API = game.world:require(game.world.game.ServerScriptService.Keystone.API)
	game:command("fly me 3000")
	for _, distance in { 10, 500, 1500 } do
		game:place(owner, Vector3.new(0, 100, 0))
		game:fly(owner, 1)
		local destination = CFrame.new(distance, 100, 0)
		expect(game.world:await(API.Teleport, owner, destination), true, "the answer")
		game:fly(owner, 1)
		near(game:flight(owner).Position, destination.Position, `the position after {distance} studs`)
	end
	game.world:await(function()
		humanoidOf(owner).Health = 0
	end)
	expect(game.world:await(API.Teleport, owner, CFrame.new(0, 100, 0)), false, "the answer when dead")
	game.world:assertNoErrors()
end)

test("scripts of the experience can move a flying character far away", function()
	local game, owner = start("Automatic")
	game:command("fly")
	game:place(owner, Vector3.new(0, 5000, 0))
	game:fly(owner, 1)
	near(game:flight(owner).Position, Vector3.new(0, 5000, 0), "the position")
	game.world:assertNoErrors()
end)

both("jail ends flight and holds, also against a new flight", function(mode)
	local game, _, _, bob, bobClient = start(mode, { withBob = true })
	game:command("noclip bob && fly bob && jail bob")
	expect(bob:GetAttribute("Keystone_Fly"), nil, "flight in jail")
	expect(bob:GetAttribute("Keystone_Noclip"), nil, "noclip in jail")
	local cell = rootOf(bob).Position
	game:command("fly bob 3000")
	expect(game:flight(bob).Rig:GetAttribute("Noclip"), false, "noclip in jail")
	bobClient:pressKey(Key.W):pressKey(Key.Space)
	game:fly(bob, 3)
	assert((game:flight(bob).Position - cell).Magnitude < 20, "the cell should hold")
	bobClient:releaseKey(Key.W):releaseKey(Key.Space)
	game:command("unjail bob")
	game:fly(bob, 1)
	assert((game:flight(bob).Position - cell).Magnitude > 100, "release should stick")
	game.world:assertNoErrors()
end)

both("frozen players stay where they are and don't shoot off afterwards", function(mode)
	local game, owner, client = start(mode)
	game:command("fly me 600")
	client:pressKey(Key.W)
	game:fly(owner, 1)
	game:command("freeze me")
	local before = game:flight(owner).Position
	game:fly(owner, 2)
	near(game:flight(owner).Target, before, "the target while frozen")
	client:releaseKey(Key.W)
	game:command("thaw me")
	game:fly(owner, 0.5)
	near(game:flight(owner).Position, before, "the position afterwards")
	game.world:assertNoErrors()
end)

both("size changes keep the flight and the ground clearance", function(mode)
	local game, owner, client = start(mode)
	game.world:await(function()
		local floor = game.world:env().Instance.new("Part")
		floor.Size = Vector3.new(500, 2, 500)
		floor.CFrame = CFrame.new(0, 90, 0)
		floor.Anchored = true
		floor.Parent = game.world.game.Workspace
	end)
	game:command("fly me 120 off")
	for _, scale in { 3, 1, 0.5 } do
		game:command(`size me {scale}`)
		client:pressKey(Key.Q)
		game:fly(owner, 1)
		client:releaseKey(Key.Q)
		near(game:flight(owner).Position.Y, 91 + 3 * scale + 0.5, `the height at size {scale}`, 0.1)
	end
	game.world:assertNoErrors()
end)

both("sitting ends flight, and seats don't catch people who fly", function(mode)
	local game, _, _, bob = start(mode, { withBob = true })
	game:command("fly bob")
	expect(game:command("sit bob"), "Made Bob sit down.", "the answer")
	expect(bob:GetAttribute("Keystone_Fly"), nil, "flight while sitting")
	expect(game:flight(bob), nil, "the rig")
	game.world:run(0.5)
	expect(humanoidOf(bob):GetState(), State.Seated, "the state")
	game.world:assertNoErrors()
end)

both("flying right after sitting down doesn't leave the player sitting", function(mode)
	local game, _, _, bob = start(mode, { withBob = true })
	game:command("fly bob")
	game:command("sit bob && fly bob")
	game.world:run(0.6)
	local function isSitting()
		return game:see(bob, function()
			return humanoidOf(bob).Sit
		end)
	end
	expect(isSitting(), false, "Sit in flight")
	game:command("unfly bob")
	expect(isSitting(), false, "Sit after flight")
	game.world:assertNoErrors()
end)

test("tripping interrupts flight", function()
	local game, owner, client = start("Automatic")
	game:command("fly")
	client:pressKey(Key.W)
	game:fly(owner, 0.5)
	client:releaseKey(Key.W)
	game:command("trip me")
	local fallen = game:flight(owner)
	expect(fallen.Force, 0, "the force while falling")
	expect(fallen.Torque, 0, "the torque while falling")
	expect(fallen.PlatformStand, false, "PlatformStand while falling")
	client:run(function()
		expect(humanoidOf(owner):GetState(), State.FallingDown, "the state")
	end)
	game.world:run(3)
	local again = game:flight(owner)
	assert(again.Force > 0 and again.PlatformStand, "it should fly again")
	game.world:assertNoErrors()
end)

both("stun ends flight, and outlasts one that comes after it", function(mode)
	local game, _, _, bob = start(mode, { withBob = true })
	local function stands()
		return game:see(bob, function()
			return humanoidOf(bob).PlatformStand
		end)
	end
	game:command("fly bob && stun bob")
	expect(bob:GetAttribute("Keystone_Fly"), nil, "flight while stunned")
	expect(stands(), true, "PlatformStand while stunned")
	game:command("fly bob")
	game:tap(bob, Key.E)
	game.world:run(0.1)
	expect(stands(), true, "PlatformStand after toggling while stunned")
	game:tap(bob, Key.E)
	game:command("unfly bob")
	expect(stands(), true, "PlatformStand after flight while stunned")
	game:command("fly bob && unstun bob")
	expect(stands(), true, "PlatformStand in flight after the stun")
	game:command("unfly bob")
	expect(stands(), false, "PlatformStand afterwards")
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- typing and freecam

both("typing neither moves nor toggles, and doesn't leave keys stuck", function(mode)
	local game, owner, client = start(mode)
	game:command("fly")
	client:pressKey(Key.Space)
	game:fly(owner, 0.5)
	local stopTyping = game:startTyping(owner)
	game:fly(owner, 0.5)
	local before = game:flight(owner).Position
	client:releaseKey(Key.Space)
	for _, key in { Key.W, Key.E, Key.Q, Key.Space } do
		client:pressKey(key)
		game:fly(owner, 0.2)
		client:releaseKey(key)
	end
	near(game:flight(owner).Position, before, "the position while typing")
	assert(game:flight(owner).Force > 0, "typing E shouldn't toggle")

	-- The action still believes that Space is held.
	stopTyping()
	game:fly(owner, 0.5)
	near(game:flight(owner).Position, before, "the position after typing")
	client:pressKey(Key.Space)
	game:fly(owner, 0.5)
	assert(game:flight(owner).Position.Y > before.Y + 20, "Space should climb again")
	client:releaseKey(Key.Space)
	game:tap(owner, Key.E)
	game.world:run(0.1)
	expect(game:flight(owner).Force, 0, "the force after E")
	game.world:assertNoErrors()
end)

test("the command bar and the chat count as typing", function()
	local game, owner, client = start("Automatic")
	game:command("fly")
	client:tapKey(Key.Semicolon)
	game.world:run(0.5)
	assert(client:focused(), "the command bar should have the cursor")
	client:pressKey(Key.W):pressKey(Key.E)
	game:fly(owner, 0.5)
	assert(game:flight(owner).Force > 0, "typing E shouldn't toggle")
	near(game:flight(owner).Position, Vector3.new(0, 100, 0), "the position while typing")
	client:releaseKey(Key.W):releaseKey(Key.E)
	client:tapKey(Key.Escape)
	game.world:run(0.5)
	expect(client:focused(), nil, "the text box with the cursor")

	-- Roblox's chat box only says so itself.
	local chat = game.world:service("TextChatService"):FindFirstChildOfClass("ChatInputBarConfiguration")
	Instances.record(chat).props.IsFocused = true
	game.world:step()
	client:pressKey(Key.W):pressKey(Key.E)
	game:fly(owner, 0.5)
	assert(game:flight(owner).Force > 0, "E in the chat shouldn't toggle")
	near(game:flight(owner).Position, Vector3.new(0, 100, 0), "the position while chatting")
	client:releaseKey(Key.E)
	Instances.record(chat).props.IsFocused = false
	game:fly(owner, 0.5)
	assert(game:flight(owner).Position.Z < -20, "W should fly after chatting")
	game.world:assertNoErrors()
end)

both("freecam takes the controls", function(mode)
	local game, owner, client = start(mode)
	game:command("fly")
	game:fly(owner, 0.2)
	game:command("freecam")
	local before = game:flight(owner)
	client:pressKey(Key.W):pressKey(Key.E)
	game:fly(owner, 1)
	local during = game:flight(owner)
	near(during.Position, before.Position, "the position during freecam")
	assert(during.Force > 0, "E shouldn't toggle during freecam")
	near(during.Facing.LookVector, before.Facing.LookVector, "the facing during freecam")
	client:releaseKey(Key.E)
	game:command("unfreecam")
	game:fly(owner, 0.5)
	assert((game:flight(owner).Position - before.Position).Magnitude > 20, "W should fly again")
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- every way out

both("unfly leaves nothing behind", function(mode)
	local game, owner, client = start(mode)
	local before = game:colliding(owner)
	game:command("fly")
	client:pressKey(Key.W):pressKey(Key.Space)
	game:fly(owner, 0.5)
	expect(game:command("unfly"), "Removed flight from Olga.", "the answer")
	game:see(owner, function()
		expect(humanoidOf(owner).PlatformStand, false, "PlatformStand")
		expect(humanoidOf(owner):GetStateEnabled(State.Seated), true, "whether seats work")
	end)
	expect(game:colliding(owner), before, "what collides")
	-- The keys are still down while the input goes away.
	game:expectNothingLeft(owner)
	game.world:assertNoErrors()
end)

both("flying again uses the same input", function(mode)
	local game, owner = start(mode)
	game:command("fly")
	local context = owner:FindFirstChild("KeystoneFlightInput")
	for _ = 1, 3 do
		game:command("unfly && fly && fly")
	end
	game.world:run(3)
	expect(owner:FindFirstChild("KeystoneFlightInput"), context, "the input")
	expect(context.Enabled, true, "whether the input works")
	local count = 0
	for _, child in rootOf(owner):GetChildren() do
		count += if string.find(child.Name, "KeystoneFlight", 1, true) then 1 else 0
	end
	expect(count, 1, "the number of rigs")
	assert(game:flight(owner).Force > 0, "it should fly")

	-- While the input is already off but not gone
	game:command("unfly")
	game.world:run(1.3)
	game:command("fly")
	game.world:run(3)
	expect(owner:FindFirstChild("KeystoneFlightInput"), context, "the input after a break")
	assert(context.Enabled and game:flight(owner).Force > 0, "it should fly after a break")
	game.world:assertNoErrors()
end)

both("death ends flight and a respawn brings it back", function(mode)
	local game, owner, client = start(mode)
	game:command("fly me 200 off")
	client:pressKey(Key.W)
	game:fly(owner, 0.3)
	game:command("kill me")
	expect(game:flight(owner).Force, 0, "the force when dead")
	client:releaseKey(Key.W)
	game.world:run(6)
	local flight = game:flight(owner)
	assert(flight and flight.Force > 0, "flight should be back")
	expect(flight.Rig:GetAttribute("Speed"), 200, "the speed")
	expect(flight.Rig:GetAttribute("Noclip"), false, "noclip")
	game:command("unfly")
	game:expectNothingLeft(owner)
	game.world:await(function()
		owner:LoadCharacterAsync()
	end)
	game.world:run(1)
	expect(game:flight(owner), nil, "flight after unfly and a respawn")
	game.world:assertNoErrors()
end)

both("flight that was switched off stays off on the next character", function(mode)
	local game, owner = start(mode)
	game:command("fly")
	game:tap(owner, Key.E)
	local function expectOnFoot(when: string)
		local flight = game:flight(owner)
		assert(flight, `the flight should still be there after {when}`)
		expect(flight.Force, 0, `the force after {when}`)
		expect(flight.Torque, 0, `the torque after {when}`)
		expect(flight.PlatformStand, false, `PlatformStand after {when}`)
		expect(flight.CanSit, true, `whether seats work after {when}`)
		assert(game:colliding(owner) ~= "", `the character should collide after {when}`)
	end
	game.world:await(function()
		owner:LoadCharacterAsync()
	end)
	game.world:run(0.5)
	expectOnFoot("a respawn")
	game:command("refresh me")
	game.world:run(0.5)
	expectOnFoot("a refresh")
	game:command("kill me")
	game.world:run(6)
	expectOnFoot("dying")

	game:tap(owner, Key.E)
	assert(game:flight(owner).Force > 0, "E should start it again")
	game:command("refresh me")
	game.world:run(0.5)
	assert(game:flight(owner).Force > 0, "flight that is on should stay on")
	game:tap(owner, Key.E)
	game:command("fly")
	assert(game:flight(owner).Force > 0, "the command should start in the air")
	game.world:assertNoErrors()
end)

both("ending a flight that is switched off leaves PlatformStand to the experience", function(mode)
	local game, owner = start(mode)
	game:command("fly")
	game:tap(owner, Key.E)
	game:see(owner, function()
		humanoidOf(owner).PlatformStand = true
	end)
	game.world:run(0.2)
	game:command("unfly")
	expect(
		game:see(owner, function()
			return humanoidOf(owner).PlatformStand
		end),
		true,
		"PlatformStand"
	)
	game.world:assertNoErrors()
end)

both("leaving in flight is quiet", function(mode)
	local game, _, _, bob, bobClient = start(mode, { withBob = true })
	game:command("fly bob")
	bobClient:pressKey(Key.W):pressKey(Key.Space)
	game.world:run(0.3)
	game.world:removePlayer(bob)
	game.world:run(3)
	game.world:assertNoErrors()
end)

both("losing the role ends the flight it allowed, but not one that was given", function(mode)
	local game, _, _, bob = start(mode, { withBob = true })
	local mia = game.world:addPlayer({ Name = "Mia", UserId = MOD })
	game.clients[mia] = game.world:bootClient(mia)
	game.world:run(1)
	game:command("setrole mia moderator")
	game:command("fly", mia)
	game:command("fly bob", mia)
	game:command("setrole mia helper")
	game.world:run(0.5)
	expect(mia:GetAttribute("Keystone_Fly"), nil, "the moderator's flight")
	expect(bob:GetAttribute("Keystone_Fly"), true, "Bob's flight")
	game:expectNothingLeft(mia)
	game:command("setrole bob helper")
	expect(bob:GetAttribute("Keystone_Fly"), true, "Bob's flight after his role changed")
	-- Even if he could have given it to himself
	game:command("setrole bob moderator && fly bob && setrole bob helper")
	game.world:run(0.5)
	expect(bob:GetAttribute("Keystone_Fly"), true, "Bob's flight after he couldn't start one any more")
	game.world:assertNoErrors()
end)

test("flight ends when the experience removes what it needs", function()
	local game, owner = start("Automatic")
	local before = game:colliding(owner)
	game:command("fly")
	game.world:await(function()
		rigOf(owner):Destroy()
	end)
	game.world:run(0.2)
	game:see(owner, function()
		expect(humanoidOf(owner).PlatformStand, false, "PlatformStand")
	end)
	expect(game:colliding(owner), before, "what collides")
	game:command("fly")
	assert(game:flight(owner).Force > 0, "a new flight should work")
	game.world:await(function()
		owner.KeystoneFlightInput.Toggle:Destroy()
	end)
	game.world:run(0.2)
	game:command("fly")
	assert(game:flight(owner).Force > 0, "a flight with new input should work")
	game.world:assertNoErrors()
end)

both("flight ends quietly when all of its input is destroyed", function(mode)
	local game, owner = start(mode)
	local before = game:colliding(owner)
	game:command("fly")
	game.world:await(function()
		owner.KeystoneFlightInput:Destroy()
	end)
	game.world:run(0.2)
	game:see(owner, function()
		expect(humanoidOf(owner).PlatformStand, false, "PlatformStand")
	end)
	expect(game:colliding(owner), before, "what collides")
	-- Roblox warns about input that disappears while it is in use, which is right.
	game.world:assertNoErrors({ allowWarnings = true })
end)

test("a flight that ends before it has arrived never begins", function()
	local game, owner = start("Automatic")
	local request = game.world.game.ReplicatedStorage.Keystone.Request
	game.world:invokeRemote(owner, request, "run", "fly && unfly && fly && unfly")
	game:expectNothingLeft(owner)
	expect(humanoidOf(owner).PlatformStand, false, "PlatformStand")
	game.world:assertNoErrors()
end)

both("a client that connects late flies", function(mode)
	local game = start(mode)
	local ann = game.world:addPlayer({ Name = "Ann", UserId = 40 })
	game.world:run(0.5)
	game:command("fly ann 70")
	local client = game.world:bootClient(ann)
	game.clients[ann] = client
	game.world:run(1)
	client:pressKey(Key.Space)
	local before = game:flight(ann).Position
	game:fly(ann, 1)
	assert(game:flight(ann).Position.Y > before.Y + 30, "Ann should climb")
	game.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- who decides

both("clients can't start flight, speed it up or give themselves noclip", function(mode)
	local game, owner, _, bob, bobClient = start(mode, { withBob = true })
	bobClient:run(function()
		bob:SetAttribute("Keystone_Fly", true)
	end)
	game.world:run(0.2)
	game.world:await(function()
		expect(bob:GetAttribute("Keystone_Fly"), nil, "flight on the server")
		local server = game.world.game.ServerScriptService.Keystone
		expect(game.world:require(server.API).HasEffect(bob, "Fly"), false, "HasEffect")
	end)

	game:command("fly bob 60 off")
	bobClient:run(function()
		local rig = rigOf(bob)
		rig:SetAttribute("Speed", 3000)
		rig:SetAttribute("Noclip", true)
		bob.KeystoneFlightInput.Move:SetAttribute("x", 1)
		bob:SetAttribute("Keystone_Noclip", true)
		rootOf(bob):SetAttribute("Keystone_FlightPace", 50)
	end)
	bobClient:pressKey(Key.W)
	game:fly(bob, 1)
	game.world:await(function()
		local rig = rigOf(bob)
		expect(rig:GetAttribute("Speed"), 60, "the speed on the server")
		expect(rig:GetAttribute("Noclip"), false, "noclip on the server")
		if mode == "Server" then
			near(rootOf(bob):GetAttribute("Keystone_FlightPace"), 1, "the pace on the server")
			assert(rootOf(bob).CanCollide or bob.Character.Head.CanCollide, "Bob should still collide")
		end
	end)
	if mode == "Server" then
		near(game:flight(bob).Position.Z, -360, "how far Bob got in a second", 3)
	end
	assert(owner)
	game.world:assertNoErrors()
end)

test("with server authority a client that removes its half doesn't break the server's", function()
	local game, _, _, bob, bobClient = start("Server", { withBob = true })
	game:command("fly bob")
	bobClient:run(function()
		rigOf(bob):Destroy()
		bob.KeystoneFlightInput:Destroy()
	end)
	game:fly(bob, 1)
	assert(game:flight(bob).Force > 0, "the server should still hold Bob in the air")
	game:command("unfly bob")
	game:expectNothingLeft(bob)
	game.world:assertNoErrors()
end)

Harness.finish()
