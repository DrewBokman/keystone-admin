--[[
	The gravity gun, the freeze ray and the rocket launcher, with Services/PowerTools that they share with the lightning staff.
	The harness has no physics: a constraint moves nothing here, so these check what the server decides, what it sets, whom it
	spares, that everybody sees the same, how often it can flash, and that nothing is left over. How it feels and looks has to
	be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector2, Vector3 = Types.CFrame, Types.Enum, Types.Vector2, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, BOB, EVE, MOD = 1, 20, 30, 31, 32
local NAMES = { "owner", "admin", "bob", "eve", "mod" }
--- What a request is answered that doesn't exist for somebody.
local UNKNOWN = "Not available."
local TOOLS = { gravitygun = "Gravity Gun", freezeray = "Freeze Ray", rocketlauncher = "Rocket Launcher" }
local KINDS = { gravitygun = "grab", freezeray = "freeze", rocketlauncher = "rocket" }

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function near(actual, expected, most, what)
	local away = if type(actual) == "number"
		then math.abs(actual - expected)
		else (actual - expected).Magnitude
	if not (away <= most) then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function says(answer, words, what)
	expect(answer.Ok, false, `{what}: whether it worked`)
	assert(string.find(answer.Message, words, 1, true), `{what}: it says "{answer.Message}", not "{words}"`)
end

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

--- A server with a wide floor whose top is at height 0, and people on it who are 40 studs apart.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		hidden = options.hidden,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				elseif role.Id == "moderator" then
					role.Members.Users = { MOD }
				end
			end
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(2000, 2, 2000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	world:bootServer()
	world:run(0.5)
	local people = {}
	for index, name in NAMES do
		people[name] = world:addPlayer({
			Name = `{string.upper(string.sub(name, 1, 1))}{string.sub(name, 2)}`,
			UserId = ({ OWNER, ADMIN, BOB, EVE, MOD })[index],
		})
	end
	world:run(1)
	for index, name in NAMES do
		people[name].Character:PivotTo(CFrame.new(index * 40 - 80, 3, ({ 0, 60, 0, -60, 60 })[index]))
	end
	return world, people
end

local function server(world, path)
	local module = world.game.ServerScriptService.Keystone.Server
	for name in string.gmatch(path, "[^.]+") do
		module = module[name]
	end
	return world:require(module)
end

local function folderOf(world)
	return world.game.ReplicatedStorage:FindFirstChild("Keystone") or server(world, "Network").GetFolder()
end

local function request(world, player, ...)
	return world:invokeRemote(player, folderOf(world):FindFirstChild(Harness.nameOf(world, "Request")), ...)
end

--- Runs a line and returns the answer of its last command.
local function try(world, player, text)
	local response = request(world, player, "run", text)
	return response.Results[#response.Results]
end

local function run(world, player, text)
	local last = try(world, player, text)
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	return last.Message
end

local function humanoid(player)
	return player.Character.Humanoid
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

local function has(world, player, effect)
	return server(world, "Effects").Has(player, effect)
end

local function toolOf(player, command)
	for _, container in { player:FindFirstChild("Backpack"), player.Character } do
		local tool = container and container:FindFirstChild(TOOLS[command])
		if tool then
			return tool
		end
	end
	return nil
end

--- Gives somebody a tool and puts it into their hand.
local function arm(world, giver, player, command, words)
	run(world, giver, `{command} {player.Name}{if words then ` {words}` else ""}`)
	local tool = toolOf(player, command)
	assert(tool, "there is no tool")
	humanoid(player):EquipTool(tool)
	world:run(0.1)
	return tool
end

--- What the effect of a tool sends for somebody who aims at a place from above and behind themselves.
local function use(world, player, command, place, extra)
	local from = rootOf(player).Position + Vector3.new(0, 4, 0)
	local payload = { Origin = from, Direction = (place - from).Unit }
	for name, value in extra or {} do
		payload[name] = value
	end
	return request(world, player, KINDS[command], payload)
end

local function grab(world, player, place, what, distance)
	return use(world, player, "gravitygun", place, { Do = what or "grab", Distance = distance })
end

--- A loose block next to the owner.
local function newBlock(world, position, properties)
	local block = create(world, "Part", {
		Name = "Block",
		Size = Vector3.new(4, 4, 4),
		Position = position or Vector3.new(-40, 2, -20),
		Parent = world.game.Workspace,
	})
	for name, value in properties or {} do
		block[name] = value
	end
	return block
end

--- What pulls a part or somebody.
local function pullOf(world, part)
	local attachment = part:FindFirstChild(Harness.nameOf(world, "KeystoneCarry"))
	return attachment and attachment:FindFirstChildOfClass("AlignPosition"), attachment
end

--- Lets time pass in which everything that is pulled moves to where it should be as fast as it may, which no physics does
--- here, and in which the holder goes on aiming.
local function carry(world, seconds, aim)
	for _ = 1, math.ceil(seconds / 0.1) do
		if aim then
			aim()
		end
		world:run(0.1)
		for _, instance in world.game.Workspace:GetDescendants() do
			if instance:IsA("AlignPosition") then
				local part = instance.Attachment0.Parent
				local model = part.Parent
				local way = instance.Position - part.Position
				if way.Magnitude > 0.1 * instance.MaxVelocity then
					way = way.Unit * 0.1 * instance.MaxVelocity
				end
				if model:FindFirstChildOfClass("Humanoid") then
					model:PivotTo(CFrame.new(part.Position + way))
				else
					part.CFrame = CFrame.new(part.Position + way)
				end
			end
		end
	end
end

local function lookAt(world, client, from, at)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(from, at)
	end)
end

--- Collects everything that the server sends to an effect on a device.
local function listen(world, client, effect)
	local news = {}
	client:run(function()
		folderOf(world)
			:FindFirstChild(Harness.nameOf(world, "Push")).OnClientEvent
			:Connect(function(kind, payload)
				if kind == "effectData" and payload.Name == effect then
					table.insert(news, payload.Data)
				end
			end)
	end)
	return news
end

--- What a device draws of a show: its parts by name, beams that can be seen, and lamps.
local function read(world, client, name)
	name = Harness.nameOf(world, name)
	return client:run(function()
		local seen = { Ends = {}, Bases = 0, Parts = {}, Beams = 0, Lights = 0, Bright = 0 }
		for _, base in world.game.Workspace:GetChildren() do
			if base.Name ~= name then
				continue
			end
			seen.Bases += 1
			for _, instance in base:GetDescendants() do
				if instance:IsA("BasePart") then
					for _, property in { "CanCollide", "CanTouch", "CanQuery" } do
						expect(instance[property], false, `{instance.Name}.{property}`)
					end
					if instance.Transparency < 1 then
						seen.Parts[instance.Name] = (seen.Parts[instance.Name] or 0) + 1
					end
				elseif instance:IsA("Beam") and instance.Transparency.Keypoints[1].Value < 0.98 then
					seen.Beams += 1
					table.insert(
						seen.Ends,
						{ instance.Attachment0.WorldPosition, instance.Attachment1.WorldPosition }
					)
				elseif instance:IsA("PointLight") and instance.Enabled then
					seen.Lights += 1
					seen.Bright = math.max(seen.Bright, instance.Brightness)
				end
			end
		end
		return seen
	end)
end

------------------------------------------------------------------------------------------- all of them

test("only those who may can give the tools and take them, and never upwards", function()
	local world, people = start()
	for command, name in TOOLS do
		for _, who in { "bob", "mod" } do
			for _, line in { command, `un{command}` } do
				expect(try(world, people[who], line).Ok, false, `{line} by {who}`)
			end
		end
		expect(try(world, people.admin, `{command} owner`).Ok, false, "a tool for somebody above")
		expect(try(world, people.owner, `un{command} bob`).Ok, false, "taking one that isn't there")
		run(world, people.owner, `{command} bob,eve`)
		run(world, people.owner, `{command} bob`)
		local count = 0
		for _, tool in people.bob.Backpack:GetChildren() do
			count += if tool.Name == name then 1 else 0
		end
		expect(count, 1, `the tools after giving it twice ({command})`)
		run(world, people.owner, `un{command} bob,eve`)
		expect(toolOf(people.bob, command), nil, "the tool after taking it")
	end
	world:assertNoErrors()
end)

test("without the tool a request doesn't exist, whatever is in it, and forged ones do nothing", function()
	local world, people = start()
	local up = Vector3.yAxis
	for command, kind in KINDS do
		for _, player in { people.bob, people.owner } do
			expect(
				use(world, player, command, Vector3.zero, { Do = "grab" }).Message,
				UNKNOWN,
				`{kind} without one`
			)
			expect(request(world, player, kind).Message, UNKNOWN, `an empty {kind} without one`)
		end
		arm(world, people.owner, people.bob, command)
		local here = rootOf(people.bob).Position
		local nan, inf = 0 / 0, math.huge
		for index, payload in
			{
				false,
				"text",
				{},
				{ Origin = here },
				{ Origin = here, Direction = "up" },
				{ Origin = here, Direction = Vector3.zero },
				{ Origin = here, Direction = Vector3.new(nan, 0, 0) },
				{ Origin = here, Direction = Vector3.new(inf, 0, 0) },
				{ Origin = Vector3.new(nan, nan, nan), Direction = up },
				{ Origin = Vector3.new(0, 1e30, 0), Direction = up },
			}
		do
			if type(payload) == "table" then
				payload.Do = "grab"
			end
			expect(
				request(world, people.bob, kind, payload).Message,
				UNKNOWN,
				`{kind} with forged payload {index}`
			)
			world:run(0.3)
		end
		local far = { Do = "grab", Origin = here + Vector3.new(0, 5000, 0), Direction = -up }
		says(request(world, people.bob, kind, far), "too far away", `{kind} from a camera far away`)
		humanoid(people.bob):UnequipTools()
		says(
			use(world, people.bob, command, Vector3.zero, { Do = "grab" }),
			"Hold the",
			`{kind} from the backpack`
		)
		run(world, people.owner, `un{command} bob`)
		expect(use(world, people.bob, command, Vector3.zero).Message, UNKNOWN, `{kind} after it was taken`)
	end
	world:assertNoErrors()
end)

test(
	"tools go with the role of whoever gave them, do nothing to people without them, and outlast a refresh",
	function()
		local world, people = start()
		for command in TOOLS do
			run(world, people.admin, `{command} bob`)
		end
		run(world, people.owner, "refresh bob")
		world:run(3)
		for command in TOOLS do
			assert(toolOf(people.bob, command), `refresh lost the {command}`)
		end
		people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
		people.eve.Character:PivotTo(CFrame.new(0, 3, -20))
		world:removePlayer(people.admin)
		world:run(1)
		local eve = rootOf(people.eve).Position
		humanoid(people.bob):EquipTool(toolOf(people.bob, "gravitygun"))
		says(grab(world, people.bob, eve), "can't be carried", "grabbing somebody without the giver")
		humanoid(people.bob):EquipTool(toolOf(people.bob, "freezeray"))
		use(world, people.bob, "freezeray", eve)
		humanoid(people.bob):EquipTool(toolOf(people.bob, "rocketlauncher"))
		expect(use(world, people.bob, "rocketlauncher", eve).Ok, true, "a rocket without the giver")
		world:run(2)
		expect(has(world, people.eve, "Ice"), false, "whether somebody is frozen")
		expect(humanoid(people.eve).Health, 100, "the health")

		-- And with the role.
		run(world, people.owner, "setrole mod admin")
		world:run(1)
		for command in TOOLS do
			run(world, people.mod, `{command} eve`)
		end
		run(world, people.owner, "setrole mod moderator")
		world:run(1)
		for command in TOOLS do
			expect(toolOf(people.eve, command), nil, `the {command} of somebody who lost their role`)
		end
		world:assertNoErrors()
	end
)

test("a tool that got to somebody else, or a copy of it, does nothing", function()
	local world, people = start()
	for command in TOOLS do
		local tool = arm(world, people.owner, people.bob, command)
		expect(tool.Archivable, false, "whether it can be copied")
		for _, instance in tool:GetDescendants() do
			assert(
				not instance:IsA("LuaSourceContainer") and not instance:IsA("RemoteEvent"),
				`there is a {instance.ClassName} in it`
			)
		end
		tool.Parent = people.eve.Character
		world:run(0.2)
		expect(
			use(world, people.eve, command, Vector3.zero).Message,
			UNKNOWN,
			"with the tool of somebody else"
		)
		expect(use(world, people.bob, command, Vector3.zero).Message, UNKNOWN, "after it was given away")
	end
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the gravity gun

test("a gravity gun carries a loose part where its holder aims, and gives it back", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	local block = newBlock(world)
	expect(block:GetNetworkOwnershipAuto(), true, "who simulates it before")
	local answer = grab(world, people.owner, block.Position)
	assert(answer.Ok, answer.Message)
	near(answer.Distance, 18, 3, "how far away it is at first")
	expect(block:GetNetworkOwnershipAuto(), false, "whether the server keeps it")
	expect(block:GetNetworkOwner(), nil, "who simulates it")
	local pull = pullOf(world, block)
	assert(
		pull and pull.MaxForce < math.huge and pull.MaxVelocity <= 60,
		"nothing holds it, or without limits"
	)
	local ahead = rootOf(people.owner).Position + Vector3.new(0, 30, -30)
	carry(world, 1, function()
		grab(world, people.owner, ahead, "move", 25)
	end)
	near((block.Position - rootOf(people.owner).Position).Magnitude, 25, 6, "how far away it is held")
	assert(block.Position.Y > 10, `it is held at {block.Position}`)
	for _, distance in { 1e9, 0 / 0, -5, "far", 50 } do
		expect(grab(world, people.owner, ahead, "move", distance).Ok, true, `a distance of {distance}`)
		world:run(0.1)
		local away = (pull.Position - rootOf(people.owner).Position).Magnitude
		assert(away > 3 and away < 60, `with a distance of {distance} it is {away} studs away`)
	end
	expect(grab(world, people.owner, ahead, "drop").Ok, true, "letting go")
	expect(pullOf(world, block), nil, "what holds it")
	expect(block:GetNetworkOwnershipAuto(), false, "whether the server keeps it for a moment")
	world:run(6)
	expect(block:GetNetworkOwnershipAuto(), true, "who simulates it after that")
	says(grab(world, people.owner, ahead, "drop"), "carry nothing", "letting go twice")
	expect(grab(world, people.owner, ahead, "explode").Ok, false, "something that there isn't")
	world:assertNoErrors()
end)

test("throwing is as fast as something is light, and dropping gives it no speed", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	local speeds = {}
	for index, density in { 0.1, 30 } do
		local block = newBlock(world)
		block.CustomPhysicalProperties = Types.PhysicalProperties.new(density, 0.5, 0.5)
		block.Size = if index == 1 then Vector3.one * 2 else Vector3.one * 13
		block.Position = Vector3.new(-40, 7, -25)
		local answer = grab(world, people.owner, block.Position)
		assert(answer.Ok, answer.Message)
		world:run(0.5)
		local up = rootOf(people.owner).Position + Vector3.new(0, 14, -10)
		expect(grab(world, people.owner, up, "throw").Ok, true, "the throw")
		speeds[index] = block.AssemblyLinearVelocity.Magnitude
		assert(block.AssemblyLinearVelocity.Y > 0, "it isn't thrown where they aim")
		assert(speeds[index] <= 106 and speeds[index] >= 40, `it is thrown with {speeds[index]}`)
		block:Destroy()
		world:run(1)
	end
	assert(speeds[1] > speeds[2] + 20, `a light one flies with {speeds[1]}, a heavy one with {speeds[2]}`)
	local block = newBlock(world)
	assert(grab(world, people.owner, block.Position).Ok)
	block.AssemblyLinearVelocity = Vector3.new(0, 500, 0)
	grab(world, people.owner, block.Position, "drop")
	assert(block.AssemblyLinearVelocity.Magnitude <= 40.1, "whoever swings it throws it faster than a throw")
	world:assertNoErrors()
end)

test(
	"what is fixed, heavy, held, sat in, alive or behind a wall can't be grabbed, and the answer says why",
	function()
		local world, people = start()
		arm(world, people.owner, people.owner, "gravitygun")
		local at = Vector3.new(-40, 2, -20)
		local cases = {
			{
				"fixed to the map",
				function(block)
					block.Anchored = true
				end,
			},
			{
				"too heavy",
				function(block)
					block.Size = Vector3.one * 40
					block.Position = Vector3.new(-40, 20, -40)
				end,
			},
			{
				"Something fixed holds that",
				function(block)
					local post =
						newBlock(world, at + Vector3.new(6, 0, 0), { Anchored = true, Name = "Post" })
					local hinge = create(world, "HingeConstraint", {
						Attachment0 = create(world, "Attachment", { Parent = post }),
						Attachment1 = create(world, "Attachment", { Parent = block }),
						Parent = post,
					})
					return function()
						hinge:Destroy()
						post:Destroy()
					end
				end,
			},
			{
				"no NPCs",
				function(block)
					local model = create(world, "Model", { Name = "Zombie", Parent = world.game.Workspace })
					create(world, "Humanoid", { Parent = model })
					block.Parent = model
					return function()
						model:Destroy()
					end
				end,
			},
			{
				"in the way",
				function(block)
					-- One that the camera looks over.
					local wall = newBlock(
						world,
						at + Vector3.new(0, -0.5, 10),
						{ Anchored = true, Size = Vector3.new(20, 3, 1) }
					)
					block.Position = at + Vector3.new(0, -1, 0)
					return function()
						wall:Destroy()
					end
				end,
			},
			{
				"Nothing to grab",
				function(block)
					block:Destroy()
				end,
				Vector3.new(-40, 60, -20),
			},
		}
		for _, case in cases do
			local block = newBlock(world, at)
			local undo = case[2](block)
			says(grab(world, people.owner, case[3] or block.Position), case[1], case[1])
			if undo then
				undo()
			end
			block:Destroy()
			world:run(0.5)
		end
		local seat = create(
			world,
			"Seat",
			{ Size = Vector3.new(4, 1, 4), Position = at, Parent = world.game.Workspace }
		)
		seat:Sit(humanoid(people.bob))
		world:run(0.1)
		if seat.Occupant then
			says(
				grab(world, people.owner, seat.Position + Vector3.new(1.9, 0, 0)),
				"",
				"a seat that somebody is in"
			)
		end
		world:assertNoErrors()
	end
)

test(
	"it carries only people below whoever gave it who are free and unprotected, and sets them down safely",
	function()
		local world, people = start()
		arm(world, people.admin, people.bob, "gravitygun")
		local spot = CFrame.new(0, 3, -20)
		local function try_(who, words)
			people[who].Character:PivotTo(spot)
			world:run(0.1)
			local answer = grab(world, people.bob, spot.Position)
			if words then
				says(answer, words, who)
			else
				assert(answer.Ok, answer.Message)
			end
			people[who].Character:PivotTo(CFrame.new(300, 3, 300))
			world:run(0.1)
		end
		people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
		try_("owner", "rank below")
		try_("admin", "rank below")
		run(world, people.owner, "god eve")
		try_("eve", "protected")
		run(world, people.owner, "ungod eve")
		run(world, people.owner, "freeze eve")
		people.eve.Character:PivotTo(spot)
		server(world, "Hold").NoteMoved(rootOf(people.eve))
		says(grab(world, people.bob, spot.Position), "Something else holds Eve", "somebody frozen")
		run(world, people.owner, "thaw eve")
		run(world, people.owner, "invisible eve")
		-- As if only the floor were there.
		try_("eve", "fixed to the map")
		run(world, people.owner, "visible eve")
		world:run(1)

		people.eve.Character:PivotTo(spot)
		local answer = grab(world, people.bob, spot.Position)
		assert(answer.Ok, answer.Message)
		expect(answer.Name, "Eve", "who is carried")
		expect(has(world, people.eve, "Carry"), true, "whether the anti-cheat knows it")
		local shield = people.eve.Character:FindFirstChildOfClass("ForceField")
		assert(shield and not shield.Visible, "nothing protects them")
		says(grab(world, people.bob, spot.Position), "carry something already", "a second one")
		carry(world, 1, function()
			grab(world, people.bob, Vector3.new(0, 30, -30), "move", 30)
		end)
		assert(rootOf(people.eve).Position.Y > 10, "they weren't lifted")
		grab(world, people.bob, Vector3.new(0, 30, -30), "throw")
		expect(has(world, people.eve, "Carry"), false, "whether they are carried after the throw")
		expect(has(world, people.eve, "Blast"), true, "whether they are pushed")
		world:run(0.5)
		expect(has(world, people.eve, "Blast"), false, "whether that ends")
		assert(shield.Parent, "they are unprotected on the way down")
		people.eve.Character:PivotTo(CFrame.new(0, 3, -60))
		world:run(2)
		expect(shield.Parent, nil, "the protection after landing")
		expect(humanoid(people.eve).Health, 100, "the health")
		world:assertNoErrors()
	end
)

test("whoever is let go of over nothing is put back", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	people.owner.Character:PivotTo(CFrame.new(990, 3, 0))
	people.bob.Character:PivotTo(CFrame.new(980, 3, 0))
	assert(grab(world, people.owner, Vector3.new(980, 3, 0)).Ok)
	carry(world, 1, function()
		grab(world, people.owner, Vector3.new(1100, 7, 0), "move", 40)
	end)
	assert(rootOf(people.bob).Position.X > 1005, `they are at {rootOf(people.bob).Position}`)
	grab(world, people.owner, Vector3.new(1100, 7, 0), "drop")
	people.bob.Character:PivotTo(CFrame.new(1030, -40, 0))
	world:run(0.5)
	near(rootOf(people.bob).Position, Vector3.new(980, 3, 0), 1, "where they are")
	world:assertNoErrors()
end)

test("it lets go by itself, whatever happens to either of them", function()
	local ends = {
		unequip = function(_, people)
			humanoid(people.owner):UnequipTools()
		end,
		["the holder dies"] = function(_, people)
			humanoid(people.owner).Health = 0
		end,
		["the holder leaves"] = function(world, people)
			world:removePlayer(people.owner)
		end,
		["it is taken away"] = function(world, people)
			run(world, people.owner, "ungravitygun")
		end,
		["they die"] = function(_, people)
			humanoid(people.bob).Health = 0
		end,
		["they leave"] = function(world, people)
			world:removePlayer(people.bob)
		end,
		["they respawn"] = function(world, people)
			run(world, people.owner, "respawn bob")
		end,
		["they are jailed"] = function(world, people)
			run(world, people.owner, "jail bob")
		end,
		["they get god mode"] = function(world, people)
			run(world, people.owner, "god bob")
		end,
		["nobody aims"] = function(world)
			world:run(4)
		end,
	}
	for what, finish in ends do
		local world, people = start()
		arm(world, people.owner, people.owner, "gravitygun")
		people.bob.Character:PivotTo(CFrame.new(-40, 3, -20))
		local answer = grab(world, people.owner, Vector3.new(-40, 3, -20))
		assert(answer.Ok, answer.Message)
		world:run(0.2)
		expect(has(world, people.bob, "Carry"), true, "whether they are carried")
		finish(world, people)
		world:run(0.5)
		expect(has(world, people.bob, "Carry"), false, `whether they still are when {what}`)
		world:run(8)
		for _, instance in world.game.Workspace:GetDescendants() do
			assert(not instance:IsA("AlignPosition"), `something still pulls when {what}`)
			assert(instance.Name ~= "KeystoneLanding", `a force field is left when {what}`)
		end
		world:assertNoErrors()
	end
end)

test("nobody is carried for longer than 20 seconds, or again at once", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	local client = world:bootClient(people.owner)
	world:run(1)
	local news = listen(world, client, "GravityGun")
	local place = Vector3.new(-40, 3, -20)
	people.bob.Character:PivotTo(CFrame.new(place))
	assert(grab(world, people.owner, place).Ok)
	-- Requests take a moment too, so this looks at the clock.
	local began = world.game.Workspace:GetServerTimeNow()
	local function carryUntil(seconds)
		while world.game.Workspace:GetServerTimeNow() - began < seconds do
			carry(world, 0.1, function()
				grab(world, people.owner, place, "move", 20)
			end)
		end
	end
	carryUntil(19)
	expect(has(world, people.bob, "Carry"), true, "whether they are carried after 19 seconds")
	carryUntil(20.5)
	expect(has(world, people.bob, "Carry"), false, "whether they are after 20")
	assert(string.find(news[#news].Message, "20 seconds"), "the holder isn't told why")
	people.bob.Character:PivotTo(CFrame.new(place))
	expect(grab(world, people.owner, place).Ok, false, "carrying them again at once")
	world:run(11)
	people.bob.Character:PivotTo(CFrame.new(place))
	expect(grab(world, people.owner, place).Ok, true, "carrying them again later")
	world:assertNoErrors()
end)

test("nobody flies on what they carry, two of them neither, and stuck things are let go of", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	local block = newBlock(world, Vector3.new(-40, 0.5, -8), { Size = Vector3.new(8, 1, 8) })
	assert(grab(world, people.owner, block.Position).Ok)
	world:run(0.2)
	assert(pullOf(world, block), "it isn't carried")
	people.owner.Character:PivotTo(CFrame.new(block.Position + Vector3.new(0, 3.5, 0)))
	world:run(0.2)
	expect(pullOf(world, block), nil, "what pulls it while its holder stands on it")

	arm(world, people.owner, people.eve, "gravitygun")
	people.eve.Character:PivotTo(CFrame.new(-40, 3, -30))
	people.owner.Character:PivotTo(CFrame.new(-40, 3, 10))
	world:run(1)
	assert(grab(world, people.eve, block.Position).Ok)
	world:run(0.2)
	local other = newBlock(world, Vector3.new(-50, 2, 5))
	assert(grab(world, people.owner, other.Position).Ok)
	people.owner.Character:PivotTo(CFrame.new(block.Position + Vector3.new(0, 3.5, 0)))
	world:run(0.2)
	expect(pullOf(world, block), nil, "what pulls it while somebody else who carries stands on it")

	-- Nothing moves here by itself, so something far from its place is stuck.
	people.owner.Character:PivotTo(CFrame.new(-40, 3, 0))
	world:run(4.5)
	local far = newBlock(world, Vector3.new(-40, 2, -80))
	assert(grab(world, people.owner, far.Position).Ok)
	for _ = 1, 20 do
		grab(world, people.owner, far.Position, "move", 10)
		world:run(0.1)
	end
	expect(pullOf(world, far), nil, "what pulls something that is stuck")
	world:assertNoErrors()
end)

test("carried things stay in front of walls, and twelve at a time are enough", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	newBlock(world, Vector3.new(-40, 20, -30), { Anchored = true, Size = Vector3.new(100, 60, 1) })
	local block = newBlock(world, Vector3.new(-40, 2, -12))
	assert(grab(world, people.owner, block.Position).Ok)
	carry(world, 1, function()
		grab(world, people.owner, Vector3.new(-40, 7, -60), "move", 50)
	end)
	assert(block.Position.Z > -28, `it is behind the wall, at {block.Position}`)
	grab(world, people.owner, block.Position, "drop")

	local holders = {}
	for index = 1, 13 do
		local player = world:addPlayer({ Name = `Guest{index}`, UserId = 1000 + index })
		world:run(0.05)
		table.insert(holders, player)
	end
	world:run(1)
	local count = 0
	for index, player in holders do
		player.Character:PivotTo(CFrame.new(index * 30, 3, 300))
		arm(world, people.owner, player, "gravitygun")
		local own = newBlock(world, Vector3.new(index * 30, 2, 285))
		local answer = grab(world, player, own.Position)
		if answer.Ok then
			count += 1
		else
			says(answer, "A lot is being carried", "one too many")
		end
	end
	expect(count, 12, "how many are carried")
	world:assertNoErrors()
end)

test("the mouse is held, the wheel moves it, F throws, and the camera doesn't zoom meanwhile", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local tool = arm(world, people.owner, people.owner, "gravitygun")
	local least, most = people.owner.CameraMinZoomDistance, people.owner.CameraMaxZoomDistance
	local block = newBlock(world)
	lookAt(world, client, Vector3.new(-40, 8, 12), block.Position)
	local point = client:run(function()
		local screen = world.game.Workspace.CurrentCamera:WorldToScreenPoint(block.Position)
		return Vector2.new(screen.X, screen.Y)
	end)
	client:hover(point)
	local function press()
		client:run(function()
			tool:Activate()
		end)
		world:run(0.3)
	end
	press()
	local pull = pullOf(world, block)
	assert(pull, "it isn't carried")
	local bar = client:gui():FindFirstChild("KeystoneCarry")
	assert(bar, "nothing says what to do")
	local function zoom()
		return client:run(function()
			return { people.owner.CameraMinZoomDistance, people.owner.CameraMaxZoomDistance }
		end)
	end
	expect(zoom()[1], zoom()[2], "how far the camera can zoom")
	world:run(0.2)
	local before = (pull.Position - rootOf(people.owner).Position).Magnitude
	client:scroll(point, 4)
	world:run(0.4)
	local after = (pull.Position - rootOf(people.owner).Position).Magnitude
	near(after - before, 12, 3, "how much further four notches bring it")
	client:tapKey(Enum.KeyCode.F)
	world:run(0.3)
	expect(pullOf(world, block), nil, "what pulls it after F")
	assert(block.AssemblyLinearVelocity.Magnitude > 40, "it wasn't thrown")
	expect(client:gui():FindFirstChild("KeystoneCarry"), nil, "the hints after it")
	expect(zoom()[1], least, "the least zoom after it")
	expect(zoom()[2], most, "the most zoom after it")

	world:run(1)
	block.AssemblyLinearVelocity = Vector3.zero
	press()
	assert(pullOf(world, block), "it isn't carried again")
	client:run(function()
		tool:Deactivate()
	end)
	world:run(0.3)
	expect(pullOf(world, block), nil, "what pulls it after letting go")
	world:assertNoErrors()
end)

test("on a phone a tap grabs, buttons throw and drop, and they are large enough", function()
	local world, people = start()
	local client = world:bootClient(people.owner, { platform = "touch", viewport = Vector2.new(844, 390) })
	world:run(1)
	local tool = arm(world, people.owner, people.owner, "gravitygun")
	local block = newBlock(world)
	lookAt(world, client, Vector3.new(-40, 8, 12), block.Position)
	for _, name in { "Throw", "Drop" } do
		local point = client:run(function()
			local screen = world.game.Workspace.CurrentCamera:WorldToScreenPoint(block.Position)
			return Vector2.new(screen.X, screen.Y)
		end)
		client:click(point)
		client:run(function()
			tool:Activate()
			tool:Deactivate()
		end)
		world:run(1)
		assert(pullOf(world, block), "it isn't carried after the tap")
		local bar = client:gui():FindFirstChild("KeystoneCarry")
		local button = bar and bar:FindFirstChild(name, true)
		assert(button and client:isVisible(button), `there is no button to {name}`)
		assert(
			button.AbsoluteSize.X >= 44 and button.AbsoluteSize.Y >= 44,
			`{name} is only {button.AbsoluteSize}`
		)
		client:click(button)
		world:run(0.3)
		expect(pullOf(world, block), nil, `what pulls it after {name}`)
		expect(block.AssemblyLinearVelocity.Magnitude > 41, name == "Throw", `whether {name} throws`)
		block.AssemblyLinearVelocity = Vector3.zero
		world:run(1)
	end
	world:assertNoErrors()
end)

test("whoever holds, wears, sits in or stands on something isn't carried along with it", function()
	local world, people = start()
	arm(world, people.admin, people.bob, "gravitygun")
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	local at = Vector3.new(0, 2, -20)
	local owner = rootOf(people.owner)

	-- Something that a game puts on somebody's back, next to their character.
	people.owner.Character:PivotTo(CFrame.new(0, 3, -24))
	local crate = newBlock(world, at)
	local weld = create(world, "WeldConstraint", { Part0 = owner, Part1 = crate, Parent = crate })
	says(grab(world, people.bob, at), "Somebody", "something that somebody above wears")
	weld:Destroy()
	people.owner.Character:PivotTo(CFrame.new(300, 3, 300))
	world:run(0.5)

	-- The wheel of a car is another assembly than the one with the seat.
	local seat = create(world, "VehicleSeat", {
		Size = Vector3.new(4, 1, 4),
		Position = at + Vector3.new(0, 1, -10),
		Parent = world.game.Workspace,
	})
	local axle = create(world, "HingeConstraint", {
		Attachment0 = create(world, "Attachment", { Parent = seat }),
		Attachment1 = create(world, "Attachment", { Parent = crate }),
		Parent = seat,
	})
	seat:Sit(humanoid(people.owner))
	world:run(0.1)
	expect(seat.Occupant, humanoid(people.owner), "who sits in the car")
	says(grab(world, people.bob, at), "sitting", "the wheel of a car that somebody is in")
	humanoid(people.owner).Sit = false
	for _, child in seat:GetChildren() do
		if child.Name == "SeatWeld" then
			child:Destroy()
		end
	end
	world:run(1)
	people.owner.Character:PivotTo(CFrame.new(300, 3, 300))
	expect(seat.Occupant, nil, "who sits in the car after that")
	local answer = grab(world, people.bob, at)
	assert(answer.Ok, answer.Message)
	world:run(0.2)
	assert(pullOf(world, crate), "an empty car isn't carried")
	-- They may get in later.
	seat:Sit(humanoid(people.owner))
	world:run(0.2)
	expect(pullOf(world, crate), nil, "what pulls it once somebody sits in it")
	axle:Destroy()
	seat:Destroy()
	world:run(1)
	people.owner.Character:PivotTo(CFrame.new(300, 3, 300))

	-- A tool that lies around, until somebody walks into it.
	crate.CFrame = CFrame.new(at)
	assert(grab(world, people.bob, at).Ok)
	world:run(0.2)
	assert(pullOf(world, crate), "it isn't carried")
	crate.Parent = people.owner.Character
	world:run(0.2)
	expect(pullOf(world, crate), nil, "what pulls it once somebody has it")
	crate.Parent = world.game.Workspace
	world:run(1)

	-- And who stands on it.
	crate.Size, crate.CFrame = Vector3.new(10, 1, 10), CFrame.new(0, 0.5, -20)
	people.eve.Character:PivotTo(CFrame.new(0, 4, -20))
	answer = grab(world, people.bob, Vector3.new(4, 0.6, -16))
	assert(answer.Ok, answer.Message)
	world:run(0.2)
	assert(pullOf(world, crate), "it isn't carried with somebody on it who may be")
	people.owner.Character:PivotTo(CFrame.new(-4.4, 4, -20))
	world:run(0.2)
	expect(pullOf(world, crate), nil, "what pulls it with somebody above on it")
	world:run(1)
	says(
		grab(world, people.bob, Vector3.new(4, 0.6, -16)),
		"stands on that",
		"something that somebody above is on"
	)
	world:assertNoErrors()
end)

test("something that is grabbed again and again belongs to whoever is near it in the end", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	local block = newBlock(world)
	for _, seconds in { 1, 7, 1 } do
		assert(grab(world, people.owner, block.Position).Ok)
		for _ = 1, seconds * 10 do
			world:run(0.1)
			grab(world, people.owner, block.Position, "move", 18)
		end
		expect(block:GetNetworkOwnershipAuto(), false, "whether the server keeps it while it is carried")
		grab(world, people.owner, block.Position, "drop")
		block.CFrame = CFrame.new(-40, 2, -20)
		world:run(1)
	end
	world:run(6)
	expect(block:GetNetworkOwnershipAuto(), true, "whether Roblox chooses again who simulates it")
	-- Unless the game did meanwhile.
	assert(grab(world, people.owner, block.Position).Ok)
	grab(world, people.owner, block.Position, "drop")
	block:SetNetworkOwner(people.bob)
	world:run(6)
	expect(block:GetNetworkOwner(), people.bob, "whom the game gave it to")
	world:assertNoErrors()
end)

test("what is carried never gets below or into its holder, wherever they aim", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	for _, size in { 2, 6, 10 } do
		local block = newBlock(world, Vector3.new(-40, size / 2, -20), { Size = Vector3.one * size })
		local answer = grab(world, people.owner, block.Position)
		assert(answer.Ok, answer.Message)
		local root = rootOf(people.owner).Position
		for _, at in { { 0, -30, 0 }, { 0, -4, -3 }, { 2, -8, 1 }, { -5, -3, 0 }, { 0, 0, -20 } } do
			for _, distance in { 0, 6, 20 } do
				grab(world, people.owner, root + Vector3.new(at[1], at[2], at[3]), "move", distance)
				world:run(0.1)
				local pull = pullOf(world, block)
				assert(pull, "it isn't carried")
				block.CFrame = CFrame.new(pull.Position)
				local way = pull.Position - root
				local level = (way * Vector3.new(1, 0, 1)).Magnitude
				assert(
					way.Y > 0 or level >= size / 2 + 1,
					`a block of {size} studs is held at {way} from its holder`
				)
			end
		end
		grab(world, people.owner, root, "drop")
		block:Destroy()
		world:run(1)
	end
	world:assertNoErrors()
end)

test("somebody who is taken elsewhere stays there", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "gravitygun")
	people.owner.Character:PivotTo(CFrame.new(-40, 3, 0))
	people.bob.Character:PivotTo(CFrame.new(-40, 3, -20))
	people.admin.Character:PivotTo(CFrame.new(20, 3, 0))
	assert(grab(world, people.owner, Vector3.new(-40, 3, -20)).Ok)
	world:run(0.2)
	run(world, people.admin, "bring bob")
	world:run(0.3)
	expect(has(world, people.bob, "Carry"), false, "whether they are still carried")
	near(rootOf(people.bob).Position, Vector3.new(20, 3, 0), 12, "where they are")
	world:run(4)
	near(rootOf(people.bob).Position, Vector3.new(20, 3, 0), 12, "where they are later")
	world:assertNoErrors()
end)

test("nobody is held all the time, whatever tools take turns", function()
	local world, people = start()
	arm(world, people.owner, people.admin, "gravitygun")
	arm(world, people.owner, people.eve, "freezeray", "10")
	local spot = Vector3.new(0, 3, 0)
	people.admin.Character:PivotTo(CFrame.new(0, 3, 20))
	people.eve.Character:PivotTo(CFrame.new(20, 3, 0))
	people.bob.Character:PivotTo(CFrame.new(spot))
	local free, longest, held, looks = 0, 0, 0, 0
	local function isHeld()
		return has(world, people.bob, "Carry") or has(world, people.bob, "Ice")
	end
	local clock = world.game.Workspace
	local began = clock:GetServerTimeNow()
	while clock:GetServerTimeNow() - began < 90 do
		local before = clock:GetServerTimeNow()
		people.bob.Character:PivotTo(CFrame.new(spot))
		if has(world, people.bob, "Carry") then
			grab(world, people.admin, spot, "move", 20)
		else
			grab(world, people.admin, spot)
			use(world, people.eve, "freezeray", spot)
		end
		world:run(0.25)
		local passed = clock:GetServerTimeNow() - before
		looks += passed
		if isHeld() then
			held += passed
			free = 0
		else
			free += passed
			longest = math.max(longest, free)
		end
	end
	Harness.note(
		`held for {math.round(held / looks * 100)}% of the time, {math.round(longest)} s free at a time`
	)
	assert(held > 20, "they were hardly held at all")
	assert(held / looks < 0.8, `they were held for {held / looks * 100}% of the time`)
	assert(longest > 4, `they never had more than {longest} seconds to themselves`)
	world:assertNoErrors()
end)

test("whoever tries to grab all the time has to wait a moment", function()
	local world, people = start()
	arm(world, people.owner, people.bob, "gravitygun")
	local tried = 0
	for _ = 1, 30 do
		local answer = grab(world, people.bob, Vector3.new(0, 0, 0))
		if string.find(answer.Message, "fixed to the map") then
			tried += 1
		end
		world:step(1 / 60)
	end
	assert(tried >= 1 and tried <= 10, `it was looked for {tried} times at once`)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the freeze ray

test("a freeze ray holds somebody for some seconds, and they can't get free", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "freezeray")
	local root = rootOf(people.bob)
	local place = root.Position
	expect(use(world, people.owner, "freezeray", place).Ok, true, "the shot")
	says(use(world, people.owner, "freezeray", place), "charging", "a second one at once")
	world:run(0.3)
	expect(root.Anchored, true, "whether they are held")
	root.Anchored = false
	people.bob.Character:PivotTo(CFrame.new(place + Vector3.new(30, 0, 0)))
	world:run(0.2)
	expect(root.Anchored, true, "whether they are held after freeing themselves")
	near(root.Position, place, 0.1, "where they are after moving away")
	world:run(4.5)
	expect(root.Anchored, true, "whether they are held after 5 seconds")
	world:run(1.5)
	expect(root.Anchored, false, "whether they are held after 6")
	-- Nobody can be kept like that.
	local answer = use(world, people.owner, "freezeray", root.Position)
	expect(answer.Ok, true, "the next shot")
	assert(string.find(answer.Message, "just got free"), `it says "{answer.Message}"`)
	world:run(0.5)
	expect(root.Anchored, false, "whether they are held again at once")
	world:run(4)
	use(world, people.owner, "freezeray", root.Position)
	world:run(0.3)
	expect(root.Anchored, true, "whether they can be frozen again later")
	run(world, people.owner, "thaw bob")
	expect(root.Anchored, false, "whether thaw ends it")
	world:assertNoErrors()
end)

test("seconds can be chosen, and an admin's freeze stays when the ice is gone", function()
	local world, people = start()
	for _, seconds in { "0", "-1", "61", "nan", "inf" } do
		expect(try(world, people.owner, `freezeray me {seconds}`).Ok, false, `{seconds} seconds`)
	end
	arm(world, people.owner, people.owner, "freezeray", "2")
	use(world, people.owner, "freezeray", rootOf(people.bob).Position)
	world:run(0.5)
	run(world, people.owner, "freeze bob")
	world:run(3)
	expect(has(world, people.bob, "Ice"), false, "the ice")
	expect(rootOf(people.bob).Anchored, true, "whether they are still held")
	run(world, people.owner, "thaw bob")
	expect(rootOf(people.bob).Anchored, false, "whether thaw ends it")
	world:assertNoErrors()
end)

test("it spares those above whoever gave it, the protected, the held, and those behind a wall", function()
	local world, people = start()
	arm(world, people.admin, people.bob, "freezeray")
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	run(world, people.owner, "god eve")
	run(world, people.owner, "jail mod")
	for _, name in { "owner", "admin", "eve", "mod" } do
		local answer = use(world, people.bob, "freezeray", rootOf(people[name]).Position)
		expect(answer.Ok, true, `the shot at {name}`)
		world:run(2)
		expect(has(world, people[name], "Ice"), false, `whether {name} is frozen`)
	end
	run(world, people.owner, "ungod eve")
	newBlock(world, Vector3.new(20, 10, 0), { Anchored = true, Size = Vector3.new(1, 60, 60) })
	use(world, people.bob, "freezeray", rootOf(people.eve).Position)
	world:run(2)
	expect(has(world, people.eve, "Ice"), false, "whether somebody behind a wall is frozen")
	world:assertNoErrors()
end)

test("somebody in a jump is frozen on the ground, and nobody can shoot while frozen", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "freezeray")
	arm(world, people.owner, people.bob, "rocketlauncher")
	people.bob.Character:PivotTo(CFrame.new(10, 8, 30))
	use(world, people.owner, "freezeray", Vector3.new(10, 8, 30))
	world:run(0.5)
	near(rootOf(people.bob).Position, Vector3.new(10, 3, 30), 0.6, "where they are held")
	says(use(world, people.bob, "rocketlauncher", Vector3.zero), "You are frozen", "a rocket out of the ice")
	world:assertNoErrors()
end)

test("nobody is frozen from farther away than the ray reaches, wherever the camera is said to be", function()
	local world, people = start()
	arm(world, people.owner, people.bob, "freezeray")
	people.bob.Character:PivotTo(CFrame.new(-400, 3, 0))
	people.eve.Character:PivotTo(CFrame.new(400, 3, 0))
	local from = Vector3.new(390, 5, 0)
	local answer = request(world, people.bob, "freeze", {
		Origin = from,
		Direction = (rootOf(people.eve).Position - from).Unit,
	})
	world:run(1)
	expect(
		has(world, people.eve, "Ice"),
		false,
		`whether somebody 800 studs away is frozen ({answer.Message})`
	)
	-- As far as it does reach.
	people.eve.Character:PivotTo(CFrame.new(-170, 3, 0))
	world:run(2)
	use(world, people.bob, "freezeray", rootOf(people.eve).Position)
	world:run(1)
	expect(has(world, people.eve, "Ice"), true, "whether somebody 230 studs away is")
	world:assertNoErrors()
end)

test("everybody sees the ice, who joins too, and it is gone with its end, however that comes", function()
	local ends = {
		time = function(world)
			world:run(6)
		end,
		thaw = function(world, people)
			run(world, people.owner, "thaw bob")
		end,
		death = function(_, people)
			humanoid(people.bob).Health = 0
		end,
		respawn = function(world, people)
			run(world, people.owner, "respawn bob")
		end,
		leaving = function(world, people)
			world:removePlayer(people.bob)
		end,
	}
	for what, finish in ends do
		local world, people = start()
		local clients =
			{ world:bootClient(people.eve), world:bootClient(people.owner, { platform = "touch" }) }
		world:run(1)
		for _, client in clients do
			lookAt(world, client, Vector3.new(0, 10, 40), Vector3.new(0, 3, 0))
		end
		arm(world, people.owner, people.owner, "freezeray")
		world:run(1)
		use(world, people.owner, "freezeray", rootOf(people.bob).Position)
		world:run(0.2)
		for index, client in clients do
			local seen = read(world, client, "KeystoneFrost")
			assert(seen.Beams > 0, `device {index} sees no beam`)
			for _, ends in seen.Ends do
				near(
					ends[1],
					toolOf(people.owner, "freezeray").KeystoneCore.Position,
					0.5,
					`where device {index} sees it begin`
				)
				near(ends[2], rootOf(people.bob).Position, 0.5, `where device {index} sees it end`)
			end
		end
		world:run(1)
		local late = world:addPlayer({ Name = "Late", UserId = 77 })
		table.insert(clients, world:bootClient(late))
		world:run(1)
		for index, client in clients do
			local seen = read(world, client, "KeystoneFrost")
			assert((seen.Parts.Ice or 0) >= 6, `device {index} sees no ice`)
			expect(seen.Beams, 0, `the beams on device {index} later`)
		end
		finish(world, people)
		world:run(1)
		for index, client in clients do
			expect(
				read(world, client, "KeystoneFrost").Parts.Ice,
				nil,
				`the ice on device {index} after {what}`
			)
		end
		world:run(4)
		for index, client in clients do
			expect(
				next(read(world, client, "KeystoneFrost").Parts),
				nil,
				`the pieces on device {index} after {what}`
			)
		end
		run(world, people.owner, "unfreezeray")
		world:run(40)
		for index, client in clients do
			expect(
				read(world, client, "KeystoneFrost").Bases,
				0,
				`what is left on device {index} after {what}`
			)
		end
		world:assertNoErrors()
	end
end)

------------------------------------------------------------------------------------------- the rocket launcher

test("a rocket flies the same for everyone, and hurts and pushes when it gets there", function()
	local world, people = start()
	local clients = { world:bootClient(people.eve), world:bootClient(people.owner, { platform = "touch" }) }
	world:run(1)
	arm(world, people.owner, people.owner, "rocketlauncher")
	world:run(1)
	local news = { listen(world, clients[1], "Rockets"), listen(world, clients[2], "Rockets") }
	people.owner.Character:PivotTo(CFrame.new(-100, 3, 0))
	people.bob.Character:PivotTo(CFrame.new(100, 3, 0))
	people.eve.Character:PivotTo(CFrame.new(300, 3, 300))
	people.mod.Character:PivotTo(CFrame.new(100, 3, 14))
	people.admin.Character:PivotTo(CFrame.new(300, 3, 0))
	expect(use(world, people.owner, "rocketlauncher", Vector3.new(97, 0, 0)).Ok, true, "the shot")
	says(use(world, people.owner, "rocketlauncher", Vector3.zero), "charging", "a second one at once")
	world:run(1.2)
	expect(humanoid(people.bob).Health, 100, "the health while it flies")
	for index, client in clients do
		assert(
			(read(world, client, "KeystoneRockets").Parts.Missile or 0) > 5,
			`device {index} sees no rocket`
		)
	end
	world:run(0.8)
	assert(
		humanoid(people.bob).Health < 60 and humanoid(people.bob).Health >= 50,
		`the health is {humanoid(people.bob).Health}`
	)
	assert(
		humanoid(people.mod).Health < 100 and humanoid(people.mod).Health > humanoid(people.bob).Health,
		"it isn't less farther away"
	)
	expect(humanoid(people.admin).Health, 100, "the health far away")
	expect(#news[1], 2, "what a device is told")
	expect(news[1][2].Burst.At, news[2][2].Burst.At, "when it goes off")
	expect(news[1][2].Burst.Place, news[2][2].Burst.Place, "where it goes off")
	near(news[1][2].Burst.Place, Vector3.new(97, 0, 0), 4, "where it goes off")
	for index, client in clients do
		local seen = read(world, client, "KeystoneRockets")
		expect(seen.Parts.Missile, nil, `the rocket on device {index} after it`)
		assert((seen.Parts.Shard or 0) > 0, `device {index} sees no pieces`)
	end
	run(world, people.owner, "unrocketlauncher")
	world:run(45)
	for index, client in clients do
		expect(read(world, client, "KeystoneRockets").Bases, 0, `what is left on device {index}`)
	end
	world:assertNoErrors()
end)

test("people are pushed away for a moment that the anti-cheat knows, and the map stays as it is", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "rocketlauncher", "0")
	local loose = newBlock(world, Vector3.new(4, 2, 8))
	local fixed = newBlock(world, Vector3.new(-4, 2, 8), { Anchored = true })
	local before = { loose.CFrame, fixed.CFrame, #world.game.Workspace:GetChildren() }
	people.bob.Character:PivotTo(CFrame.new(5, 3, 0))
	use(world, people.owner, "rocketlauncher", Vector3.new(0, 0, 0))
	local pushed = nil
	for _ = 1, 60 do
		world:step(1 / 60)
		local attachment = rootOf(people.bob):FindFirstChild("KeystoneBlast")
		if attachment then
			pushed = attachment:FindFirstChildOfClass("LinearVelocity").VectorVelocity
			expect(has(world, people.bob, "Blast"), true, "whether it is an effect")
		end
	end
	assert(pushed and pushed.X > 5 and pushed.Y > 15, `they are pushed with {pushed}`)
	expect(rootOf(people.bob):FindFirstChild("KeystoneBlast"), nil, "what pushes them after it")
	expect(humanoid(people.bob).Health, 100, "the health with 0")
	expect(loose.CFrame, before[1], "a loose part")
	expect(loose.AssemblyLinearVelocity.Magnitude, 0, "its speed")
	expect(fixed.CFrame, before[2], "a fixed part")
	expect(#world.game.Workspace:GetChildren(), before[3], "what is in the map")
	world:assertNoErrors()
end)

test("rockets spare those above, the protected, those behind a wall, and never hurt their holder", function()
	local world, people = start()
	arm(world, people.admin, people.bob, "rocketlauncher", "1000")
	run(world, people.owner, "god eve")
	create(world, "ForceField", { Parent = people.mod.Character })
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	people.owner.Character:PivotTo(CFrame.new(4, 3, -20))
	people.admin.Character:PivotTo(CFrame.new(-4, 3, -20))
	people.eve.Character:PivotTo(CFrame.new(0, 3, -24))
	people.mod.Character:PivotTo(CFrame.new(0, 3, -16))
	use(world, people.bob, "rocketlauncher", Vector3.new(0, 0, -20))
	world:run(1)
	for _, name in { "owner", "admin", "eve", "mod" } do
		assert(
			humanoid(people[name]).Health >= 100,
			`the health of {name} is {humanoid(people[name]).Health}`
		)
		expect(has(world, people[name], "Blast"), false, `whether {name} is pushed`)
	end
	-- Right below themselves.
	world:run(2)
	use(world, people.bob, "rocketlauncher", Vector3.new(0.5, 0, 0))
	local isPushed = false
	for _ = 1, 30 do
		world:step(1 / 60)
		isPushed = isPushed or has(world, people.bob, "Blast")
	end
	expect(humanoid(people.bob).Health, 100, "the holder's own health")
	expect(isPushed, true, "whether a rocket lifts its holder")
	-- Behind a wall.
	world:run(3)
	run(world, people.owner, "ungod eve")
	newBlock(world, Vector3.new(0, 10, -40), { Anchored = true, Size = Vector3.new(60, 20, 1) })
	people.eve.Character:PivotTo(CFrame.new(0, 3, -44))
	use(world, people.bob, "rocketlauncher", Vector3.new(0, 4, -39.5))
	world:run(1.5)
	expect(humanoid(people.eve).Health, 100, "the health behind a wall")
	world:assertNoErrors()
end)

test("whoever gets in the way of a rocket is hit, and one that hits nothing goes off in the air", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "rocketlauncher")
	local client = world:bootClient(people.owner)
	world:run(1)
	local news = listen(world, client, "Rockets")
	people.owner.Character:PivotTo(CFrame.new(-100, 3, 300))
	use(world, people.owner, "rocketlauncher", Vector3.new(500, 7, 300))
	world:run(0.8)
	people.bob.Character:PivotTo(CFrame.new(60, 5, 300))
	world:run(1.5)
	assert(humanoid(people.bob).Health <= 55, `the health is {humanoid(people.bob).Health}`)
	near(news[2].Burst.Place.X, 60, 5, "where it went off")
	world:run(1)
	use(world, people.owner, "rocketlauncher", Vector3.new(-100, 500, 299))
	world:run(6)
	expect(#news, 4, "what was told")
	near((news[4].Burst.Place - rootOf(people.owner).Position).Magnitude, 600, 8, "how far it went")
	expect(news[4].Burst.Normal, nil, "what it hit")
	-- Invisible people don't give themselves away.
	run(world, people.owner, "invisible bob")
	run(world, people.owner, "heal bob")
	people.bob.Character:PivotTo(CFrame.new(-60, 5, 300))
	use(world, people.owner, "rocketlauncher", Vector3.new(500, 7, 300))
	world:run(6)
	assert(news[6].Burst.Place.X > 0, "it went off at somebody whom nobody sees")
	world:assertNoErrors()
end)

test("a rocket doesn't fly through walls that can't be seen", function()
	local world, people = start()
	arm(world, people.owner, people.bob, "rocketlauncher")
	people.bob.Character:PivotTo(CFrame.new(0, 3, 0))
	people.eve.Character:PivotTo(CFrame.new(0, 3, -60))
	local barrier = newBlock(world, Vector3.new(0, 20, -30), {
		Anchored = true,
		Transparency = 1,
		Size = Vector3.new(100, 40, 1),
	})
	use(world, people.bob, "rocketlauncher", Vector3.new(0, 3, -60))
	world:run(1.5)
	expect(humanoid(people.eve).Health, 100, "the health behind a wall that can't be seen")
	-- Unlike what only marks a place.
	barrier.CanCollide = false
	world:run(1.5)
	use(world, people.bob, "rocketlauncher", Vector3.new(0, 3, -60))
	world:run(1.5)
	assert(humanoid(people.eve).Health < 60, "it doesn't get through what anybody can walk through")
	world:assertNoErrors()
end)

test("there is a limit for the whole server", function()
	local world, people = start()
	local refused, count = 0, 0
	local holders = {}
	for index = 1, 14 do
		local player = world:addPlayer({ Name = `Guest{index}`, UserId = 1000 + index })
		world:run(0.05)
		table.insert(holders, player)
	end
	world:run(1)
	for _, command in { "rocketlauncher", "freezeray" } do
		refused, count = 0, 0
		for _, player in holders do
			arm(world, people.owner, player, command)
		end
		world:run(3)
		for _, player in holders do
			local answer = use(world, player, command, Vector3.new(0, 300, 0))
			if answer.Ok then
				count += 1
			else
				refused += 1
				says(answer, "Try again in a moment", "one too many")
			end
		end
		assert(count >= 8 and refused >= 3, `{count} were allowed and {refused} refused`)
	end
	world:assertNoErrors()
end)

test("the next rocket slides in, the tank fills up, and the claws open", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	lookAt(world, client, Vector3.new(0, 10, 40), Vector3.zero)
	local tool = arm(world, people.owner, people.owner, "rocketlauncher")
	world:run(0.5)
	local tip = tool:FindFirstChild("KeystoneRocket")
	local function hidden()
		return client:run(function()
			return tip.LocalTransparencyModifier
		end)
	end
	expect(hidden(), 0, "whether a rocket is in the tube")
	use(world, people.owner, "rocketlauncher", Vector3.new(-40, 0, 200))
	world:run(0.3)
	expect(hidden(), 1, "whether it is gone after the shot")
	world:run(2.5)
	expect(hidden(), 0, "whether there is another one")

	local ray = arm(world, people.owner, people.owner, "freezeray")
	world:run(0.5)
	local tank = ray:FindFirstChild("KeystoneTank")
	local function length()
		return client:run(function()
			return tank.Size.X
		end)
	end
	local full = length()
	use(world, people.owner, "freezeray", Vector3.new(-40, 0, 200))
	world:run(0.2)
	assert(length() < full * 0.4, `the tank is still {length()} long`)
	world:run(2)
	near(length(), full, 0.01, "the tank after it")

	local gun = arm(world, people.owner, people.owner, "gravitygun")
	world:run(0.5)
	local core = gun:FindFirstChild("KeystoneCore")
	local block = newBlock(world)
	assert(grab(world, people.owner, block.Position).Ok)
	carry(world, 1, function()
		grab(world, people.owner, block.Position, "move", 18)
	end)
	client:run(function()
		assert(core.Size.X > 0.55, `the core is {core.Size.X} studs large`)
	end)
	expect(math.round(core.Size.X * 100), 46, "its size on the server")
	local seen = read(world, client, "KeystoneTether")
	assert(seen.Beams >= 2, `{seen.Beams} beams of the tether can be seen`)
	for _, ends in seen.Ends do
		near(ends[1], core.Position, 0.5, "where the tether begins")
		near(ends[2], block.Position, 4, "where the tether ends")
	end
	grab(world, people.owner, block.Position, "drop")
	world:run(1)
	expect(read(world, client, "KeystoneTether").Beams, 0, "the beams after it")
	world:assertNoErrors()
end)

test("only what is carried is outlined, not the map that it is in", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	lookAt(world, client, Vector3.new(-40, 10, 30), Vector3.new(-40, 2, -20))
	arm(world, people.owner, people.owner, "gravitygun")
	local map = create(world, "Model", { Name = "Map", Parent = world.game.Workspace })
	newBlock(
		world,
		Vector3.new(-80, 10, -60),
		{ Anchored = true, Size = Vector3.new(20, 20, 20), Parent = map }
	)
	local crate = create(world, "Model", { Name = "Crate", Parent = map })
	local loose = newBlock(world, Vector3.new(-40, 2, -20), { Parent = map })
	local function outlined()
		return client:run(function()
			for _, instance in world.game.Workspace:GetDescendants() do
				if instance:IsA("Highlight") then
					return instance.Adornee
				end
			end
			return nil
		end)
	end
	for _, model in { false, crate } do
		if model then
			-- Something that is built of two parts.
			loose.Parent = model
			local lid =
				newBlock(world, Vector3.new(-40, 4.2, -20), { Size = Vector3.new(4, 0.4, 4), Parent = model })
			create(world, "WeldConstraint", { Part0 = loose, Part1 = lid, Parent = lid })
		end
		assert(grab(world, people.owner, Vector3.new(-40, 2, -20)).Ok)
		world:run(0.3)
		expect(outlined(), model or loose, "what is outlined")
		grab(world, people.owner, Vector3.new(-40, 2, -20), "drop")
		world:run(1)
	end
	world:assertNoErrors()
end)

test("what stands still or is far away costs a device next to nothing", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	-- Nobody with a tool is near enough to be seen in detail.
	lookAt(world, client, Vector3.new(600, 10, 0), Vector3.new(700, 2, 0))
	arm(world, people.owner, people.owner, "gravitygun")
	arm(world, people.owner, people.admin, "freezeray", "20")
	assert(grab(world, people.owner, newBlock(world).Position).Ok)
	use(world, people.admin, "freezeray", rootOf(people.bob).Position)
	world:run(1.5)
	expect(has(world, people.bob, "Ice"), true, "whether somebody is frozen")
	local moved = 0
	client:run(function()
		for _, base in world.game.Workspace:GetChildren() do
			if base.Name == "KeystoneFrost" then
				for _, part in base:GetChildren() do
					if part.Name == "Ice" then
						part.Changed:Connect(function(property)
							moved += if property == "CFrame" then 1 else 0
						end)
					end
				end
			end
		end
	end)
	world:run(1)
	assert(moved < 100, `the ice was moved {moved} times in a second, though it stands still`)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- everything together

test("never more than three flashes in a second, with rockets, rays, a staff and a storm", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	lookAt(world, client, Vector3.new(0, 20, 120), Vector3.new(0, 10, 0))
	run(world, people.owner, "storm")
	arm(world, people.owner, people.owner, "rocketlauncher", "0")
	arm(world, people.owner, people.admin, "rocketlauncher", "0")
	arm(world, people.owner, people.bob, "freezeray")
	arm(world, people.owner, people.mod, "freezeray")
	run(world, people.owner, "lightningtool eve 0")
	humanoid(people.eve):EquipTool(people.eve.Backpack:FindFirstChild("Lightning Staff"))
	local names = {}
	for _, name in { "KeystoneRockets", "KeystoneFrost", "KeystoneStrike", "KeystoneLightning" } do
		names[Harness.nameOf(world, name)] = true
	end
	--- When any lamp or picture got brighter: the beginning of each rise.
	local rises, last, isRising, shots = {}, {}, {}, 0
	for frame = 1, 60 * 30 do
		if frame % 9 == 0 then
			shots += if use(world, people.owner, "rocketlauncher", Vector3.new(0, 0, 10)).Ok then 1 else 0
			shots += if use(world, people.admin, "rocketlauncher", Vector3.new(10, 0, 0)).Ok then 1 else 0
			use(world, people.bob, "freezeray", Vector3.new(0, 0, 20))
			use(world, people.mod, "freezeray", Vector3.new(0, 0, 20))
			request(world, people.eve, "strike", {
				Origin = rootOf(people.eve).Position + Vector3.new(0, 20, 0),
				Direction = Vector3.new(0, -1, -1),
			})
		end
		world:step(1 / 60)
		-- Requests take a moment too.
		local now = world.game.Workspace:GetServerTimeNow()
		client:run(function()
			local light = { Lamp = 0, Picture = 0 }
			for _, instance in world.game.Workspace.CurrentCamera:GetChildren() do
				if names[instance.Name] then
					light.Picture += instance.Brightness * 100
				end
			end
			for _, base in world.game.Workspace:GetChildren() do
				if names[base.Name] then
					for _, lamp in base:GetDescendants() do
						-- The fire of a rocket on its way is small and stays the same.
						if lamp:IsA("PointLight") and lamp.Parent.Name ~= "Missile" then
							light.Lamp += lamp.Brightness
						end
					end
				end
			end
			for kind, value in light do
				local before = last[kind] or 0
				if value > before + 0.8 and not isRising[kind] then
					table.insert(rises, { Kind = kind, At = now })
					isRising[kind] = true
				elseif value <= before then
					isRising[kind] = false
				end
				last[kind] = value
			end
		end)
	end
	-- A lamp and the picture that rise together are one flash.
	table.sort(rises, function(a, b)
		return a.At < b.At
	end)
	local flashes = {}
	for _, rise in rises do
		if not flashes[1] or rise.At - flashes[#flashes] > 0.06 then
			table.insert(flashes, rise.At)
		end
	end
	local most = 0
	for index = 1, #flashes do
		local count = 0
		while flashes[index + count] and flashes[index + count] - flashes[index] < 0.98 do
			count += 1
		end
		most = math.max(most, count)
	end
	Harness.note(`{shots} rockets, {#flashes} flashes, at most {most} in a second`)
	assert(shots > 8 and #flashes > 15, "nothing was measured")
	assert(most <= 3, `there were {most} flashes in a second`)
	world:assertNoErrors()
end)

test("with reduced motion nothing flashes, flies off or shakes", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
	lookAt(world, client, Vector3.new(0, 20, 60), Vector3.zero)
	arm(world, people.owner, people.owner, "rocketlauncher", "0")
	arm(world, people.owner, people.admin, "freezeray", "2")
	world:run(1)
	use(world, people.owner, "rocketlauncher", Vector3.new(0, 0, 20))
	use(world, people.admin, "freezeray", rootOf(people.bob).Position)
	for _ = 1, 60 * 4 do
		world:step(1 / 60)
		for _, name in { "KeystoneRockets", "KeystoneFrost" } do
			local seen = read(world, client, name)
			expect(seen.Parts.Shard, nil, `the pieces of {name}`)
			assert(seen.Bright < 1.5, `there is a light of {seen.Bright} in {name}`)
		end
	end
	expect(has(world, people.bob, "Ice"), false, "the ice in the end")
	world:assertNoErrors()
end)

test("with hidden names all of it works, and nothing says what it is", function()
	local world, people = start({ hidden = true })
	local client = world:bootClient(people.owner)
	world:run(3)
	lookAt(world, client, Vector3.new(-40, 8, 12), Vector3.new(-40, 2, -20))
	for command in TOOLS do
		local tool = arm(world, people.owner, people.owner, command)
		world:run(1)
		for _, instance in tool:GetDescendants() do
			assert(not string.find(instance.Name, "Keystone"), `something is called {instance.Name}`)
		end
	end
	local gun = toolOf(people.owner, "gravitygun")
	humanoid(people.owner):EquipTool(gun)
	world:run(1)
	local block = newBlock(world)
	client:run(function()
		local screen = world.game.Workspace.CurrentCamera:WorldToScreenPoint(block.Position)
		return Vector2.new(screen.X, screen.Y)
	end)
	local answer = grab(world, people.owner, block.Position)
	assert(answer.Ok, answer.Message)
	world:run(0.6)
	assert(read(world, client, "KeystoneTether").Beams >= 2, "no tether can be seen")
	for _, side in { "server", "client" } do
		local function look()
			for _, instance in world.game.Workspace:GetDescendants() do
				assert(
					not string.find(instance.Name, "Keystone"),
					`on the {side} something is called {instance.Name}`
				)
			end
		end
		if side == "client" then
			client:run(look)
		else
			look()
		end
	end
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the dancing copies of people

--- Makes a copy of Bob, who then goes somewhere else, and puts it at a place. The options are the words after his name.
local function newCopy(world, people, position, maker, options)
	local before = {}
	for _, child in world.game.Workspace:GetChildren() do
		before[child] = true
	end
	run(world, maker or people.owner, `clone bob{if options then ` {options}` else ""}`)
	people.bob.Character:PivotTo(CFrame.new(600, 3, 600))
	for _, child in world.game.Workspace:GetChildren() do
		if not before[child] and child.Name == Harness.nameOf(world, "KeystoneCopy") then
			child:PivotTo(CFrame.new(position or Vector3.new(-40, 3, -30)))
			return child
		end
	end
	error("there is no copy", 2)
end

local function danceOf(copy)
	return copy.Humanoid.Animator:GetPlayingAnimationTracks()[1]
end

--- Lets time pass in which a copy goes where its constraints pull it, and calls something after every step. It must never
--- touch anybody.
local function flow(world, copy, seconds, after)
	local root = copy.HumanoidRootPart
	for _ = 1, math.ceil(seconds * 60) do
		world:step(1 / 60)
		if copy.Parent and not root.Anchored then
			local pull, turn
			for _, instance in root:GetDescendants() do
				if instance:IsA("AlignPosition") then
					pull = instance
				elseif instance:IsA("AlignOrientation") then
					turn = instance
				end
			end
			if pull then
				local way = pull.Position - root.Position
				local most = pull.MaxVelocity / 60
				if not pull.RigidityEnabled and way.Magnitude > most then
					way = way.Unit * most
				end
				copy:PivotTo(CFrame.new(root.Position + way) * turn.CFrame.Rotation)
			end
			for _, part in copy:GetDescendants() do
				if part:IsA("BasePart") and part.CanCollide then
					error(`{part.Name} of a copy could touch somebody`, 2)
				end
			end
		end
		if after then
			after()
		end
	end
end

--- Checks that a copy stands on the floor and dances.
local function dances(copy, what)
	local root = copy.HumanoidRootPart
	expect(root.Anchored, true, `{what}: whether it stands still`)
	near(root.Position.Y, 3, 0.05, `{what}: how high it stands`)
	near(root.CFrame.UpVector, Vector3.yAxis, 0.01, `{what}: what is up`)
	expect(danceOf(copy).Speed, 1, `{what}: how fast it dances`)
	for _, instance in root:GetDescendants() do
		assert(not instance:IsA("Constraint"), `{what}: a {instance.ClassName} is left`)
	end
end

test("a rocket hits a clone that is in its way, hurts and throws it, and it dances on", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "rocketlauncher")
	local client = world:bootClient(people.owner)
	world:run(1)
	local news = listen(world, client, "Rockets")
	local copy = newCopy(world, people)
	local far = rootOf(people.eve)
	people.eve.Character:PivotTo(CFrame.new(-36, 3, -30))
	local place = copy.HumanoidRootPart.Position
	-- There is nothing behind it that the rocket could hit instead.
	expect(use(world, people.owner, "rocketlauncher", place + Vector3.new(0, 0.5, 0)).Ok, true, "the shot")
	local highest, leaned = 0, 1
	flow(world, copy, 3.5, function()
		highest = math.max(highest, copy.HumanoidRootPart.Position.Y)
		leaned = math.min(leaned, copy.HumanoidRootPart.CFrame.UpVector.Y)
	end)
	-- It is so near that devices hear of all of it at once.
	near(news[1].Rocket.Burst.Place, place, 4, "where it went off")
	assert(copy.Humanoid.Health > 45 and copy.Humanoid.Health < 60, `its health is {copy.Humanoid.Health}`)
	assert(highest > 8 and highest < 40, `it flew up to {highest}`)
	assert(leaned < 0, `it only leaned to {leaned}`)
	assert(copy.HumanoidRootPart.Position.Z < place.Z - 10, `it lies at {copy.HumanoidRootPart.Position}`)
	dances(copy, "after it landed")
	expect(humanoid(people.bob).Health, 100, "the health of the one who was copied")
	expect(has(world, people.bob, "Clone"), true, "whether he still has it")
	expect(far.AssemblyLinearVelocity.Magnitude, 0, "the speed of somebody next to it")

	-- Less farther away, not at all behind a wall, and with 0 it is only thrown.
	copy.Humanoid.Health = 100
	copy:PivotTo(CFrame.new(-40, 3, -30))
	use(world, people.owner, "rocketlauncher", Vector3.new(-40, 0, -21))
	flow(world, copy, 3.5)
	assert(
		copy.Humanoid.Health > 60 and copy.Humanoid.Health < 95,
		`farther away it is {copy.Humanoid.Health}`
	)
	copy.Humanoid.Health = 100
	copy:PivotTo(CFrame.new(-40, 3, -30))
	local wall =
		newBlock(world, Vector3.new(-40, 10, -27), { Anchored = true, Size = Vector3.new(60, 20, 1) })
	use(world, people.owner, "rocketlauncher", Vector3.new(-40, 3, -27))
	flow(world, copy, 3.5)
	expect(copy.Humanoid.Health, 100, "its health behind a wall")
	near(copy.HumanoidRootPart.Position, Vector3.new(-40, 3, -30), 0.01, "where it is behind a wall")
	wall:Destroy()
	arm(world, people.owner, people.owner, "rocketlauncher", "0")
	use(world, people.owner, "rocketlauncher", copy.HumanoidRootPart.Position)
	flow(world, copy, 3.5)
	expect(copy.Humanoid.Health, 100, "its health with 0")
	assert(copy.HumanoidRootPart.Position.Z < -40, "it isn't thrown with 0")
	dances(copy, "with 0")
	world:assertNoErrors()
end)

test(
	"a clone without health falls into its parts, which fade and are gone, and there can be a new one",
	function()
		local world, people = start()
		arm(world, people.owner, people.owner, "rocketlauncher", "500")
		local copy = newCopy(world, people)
		use(world, people.owner, "rocketlauncher", copy.HumanoidRootPart.Position)
		world:run(1)
		local loose, joints = 0, 0
		for _, instance in copy:GetDescendants() do
			joints += if instance:IsA("Motor6D") then 1 else 0
			if instance:IsA("BasePart") and instance ~= copy.HumanoidRootPart then
				loose += if instance.CanCollide and not instance.Anchored then 1 else 0
			end
		end
		expect(joints, 0, "the joints that hold it together")
		assert(loose >= 6, `{loose} parts lie around`)
		expect(copy.Head.Transparency, 0, "whether its parts can be seen")
		world:run(2.2)
		assert(
			copy.Head.Transparency > 0.1 and copy.Head.Transparency < 1,
			`its head is at {copy.Head.Transparency}`
		)
		world:run(1)
		expect(copy.Parent, nil, "what is left of it")
		expect(has(world, people.bob, "Clone"), false, "whether he still has it")
		expect(humanoid(people.bob).Health, 100, "the health of the one who was copied")
		dances(newCopy(world, people), "the next one")
		world:assertNoErrors()
	end
)

test("a freeze ray freezes a clone in the same ice, and it goes on with its dance", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	lookAt(world, client, Vector3.new(-40, 10, 10), Vector3.new(-40, 3, -30))
	arm(world, people.owner, people.owner, "freezeray")
	local copy = newCopy(world, people)
	world:run(0.5)
	local answer = use(world, people.owner, "freezeray", copy.HumanoidRootPart.Position)
	expect(answer.Message, nil, "what the holder is told")
	world:run(0.2)
	near(
		read(world, client, "KeystoneFrost").Ends[1][2],
		copy.HumanoidRootPart.Position,
		0.5,
		"where the beam ends"
	)
	world:run(1)
	expect(danceOf(copy).Speed, 0, "how fast it dances in the ice")
	assert((read(world, client, "KeystoneFrost").Parts.Ice or 0) >= 6, "there is no ice")
	-- Who comes later sees it as well.
	local late = world:bootClient(world:addPlayer({ Name = "Late", UserId = 77 }))
	world:run(1)
	assert((read(world, late, "KeystoneFrost").Parts.Ice or 0) >= 6, "there is no ice for somebody who joins")
	answer = use(world, people.owner, "freezeray", copy.HumanoidRootPart.Position)
	assert(
		string.find(answer.Message, "Something else holds Bob's clone", 1, true),
		`it says "{answer.Message}"`
	)
	expect(has(world, people.bob, "Ice"), false, "whether Bob is frozen")
	world:run(5)
	expect(read(world, client, "KeystoneFrost").Parts.Ice, nil, "the ice after it")
	dances(copy, "after the ice")

	-- A rocket breaks the ice of one that it destroys.
	arm(world, people.owner, people.owner, "freezeray")
	use(world, people.owner, "freezeray", copy.HumanoidRootPart.Position)
	world:run(0.5)
	arm(world, people.owner, people.owner, "rocketlauncher", "40")
	use(world, people.owner, "rocketlauncher", copy.HumanoidRootPart.Position)
	world:run(1)
	near(
		copy.HumanoidRootPart.Position,
		Vector3.new(-40, 3, -30),
		0.05,
		"where it is in the ice after a rocket"
	)
	assert(copy.Humanoid.Health < 65, "the ice protects it")
	copy.Humanoid.Health = 1
	world:run(2)
	use(world, people.owner, "rocketlauncher", copy.HumanoidRootPart.Position)
	world:run(1)
	expect(read(world, client, "KeystoneFrost").Parts.Ice, nil, "the ice of one that fell apart")
	world:assertNoErrors()
end)

test("a gravity gun carries a clone by its name, and it lands and gets up after a throw", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	arm(world, people.owner, people.owner, "gravitygun")
	world:run(0.5)
	local copy = newCopy(world, people)
	local root = copy.HumanoidRootPart
	local news = listen(world, client, "Tether")
	local answer = grab(world, people.owner, root.Position)
	expect(answer.Name, "Bob's clone", "what the holder reads")
	world:run(0.1)
	expect(news[1].Hold.Thing, root, "what the tether goes to")
	expect(root.Anchored, false, "whether it is fixed while it is carried")
	expect(root:GetNetworkOwner(), nil, "who simulates it")
	local ahead = rootOf(people.owner).Position + Vector3.new(0, 12, -30)
	local lastAt = 0
	local function aim(place)
		return function()
			if os.clock() - lastAt > 0.1 or os.clock() < lastAt then
				lastAt = os.clock()
				grab(world, people.owner, place, "move", 20)
			end
		end
	end
	flow(world, copy, 1.5, aim(ahead))
	near((root.Position - rootOf(people.owner).Position).Magnitude, 20, 5, "how far away it is carried")
	assert(root.Position.Y > 6, `it is carried at {root.Position}`)
	-- Its feet stay out of the floor.
	flow(world, copy, 1.5, aim(rootOf(people.owner).Position + Vector3.new(0, -3, -14)))
	near(root.Position.Y, 3, 0.1, "how high it is just over the floor")
	flow(world, copy, 1, aim(ahead))
	expect(grab(world, people.owner, ahead, "throw").Ok, true, "the throw")
	local before = root.Position
	local lay = false
	flow(world, copy, 4, function()
		assert(root.Position.Y > 0.4, `it is in the floor at {root.Position}`)
		lay = lay or (root.Position.Y < 1 and math.abs(root.CFrame.UpVector.Y) < 0.1)
	end)
	assert((root.Position - before).Magnitude > 20, "it isn't thrown")
	expect(lay, true, "whether it lay on the floor")
	dances(copy, "after the throw")

	-- Dropped from low down it just stands there.
	arm(world, people.owner, people.owner, "gravitygun")
	copy:PivotTo(CFrame.new(-40, 3, -20))
	assert(grab(world, people.owner, root.Position).Ok, "it can't be grabbed again")
	flow(world, copy, 1, aim(rootOf(people.owner).Position + Vector3.new(0, 1, -20)))
	grab(world, people.owner, ahead, "drop")
	flow(world, copy, 1)
	dances(copy, "after it was dropped")
	world:assertNoErrors()
end)

test(
	"a thrown clone stays in front of walls and touches nobody, and one that falls off the map is gone",
	function()
		local world, people = start()
		arm(world, people.owner, people.owner, "gravitygun")
		local copy = newCopy(world, people, Vector3.new(-40, 3, -15))
		local root = copy.HumanoidRootPart
		newBlock(world, Vector3.new(-40, 20, -40), { Anchored = true, Size = Vector3.new(80, 40, 1) })
		-- Somebody right in its way.
		people.eve.Character:PivotTo(CFrame.new(-40, 3, -30))
		assert(grab(world, people.owner, root.Position).Ok, "it can't be grabbed")
		world:run(0.1)
		grab(world, people.owner, Vector3.new(-40, 8, -40), "throw")
		flow(world, copy, 4, function()
			assert(root.Position.Z > -39.5, `it is in the wall at {root.Position}`)
		end)
		dances(copy, "in front of the wall")
		near(rootOf(people.eve).Position, Vector3.new(-40, 3, -30), 0.01, "where somebody in its way is")

		-- Rays of the experience and people pass through it.
		local params = Types.RaycastParams.new()
		params.FilterDescendantsInstances = { people.eve.Character }
		local hit =
			world.game.Workspace:Raycast(root.Position + Vector3.new(0, 0, 3), Vector3.new(0, 0, -5), params)
		assert(not hit or not hit.Instance:IsDescendantOf(copy), "a ray hits it")

		-- Off the edge of the floor.
		arm(world, people.owner, people.owner, "gravitygun")
		people.owner.Character:PivotTo(CFrame.new(-40, 3, 985))
		copy:PivotTo(CFrame.new(-40, 3, 995))
		local answer = grab(world, people.owner, root.Position)
		assert(answer.Ok, answer.Message)
		world:run(0.1)
		grab(world, people.owner, Vector3.new(-40, 8, 1100), "throw")
		flow(world, copy, 1)
		assert(copy.Parent and root.Position.Z > 1005, `it is at {root.Position}`)
		flow(world, copy, 6)
		expect(copy.Parent, nil, "what fell off the map")
		expect(has(world, people.bob, "Clone"), false, "whether he still has it")
		world:assertNoErrors()
	end
)

test(
	"a clone slides up slopes and never gets into them, and lands on the ground that it was carried into",
	function()
		for _, degrees in { 25, 40, 55 } do
			local world, people = start()
			local copy = newCopy(world, people, Vector3.new(-40, 3, -20))
			local root = copy.HumanoidRootPart
			local angle = math.rad(degrees)
			create(world, "Part", {
				Name = "Hill",
				Anchored = true,
				Size = Vector3.new(80, 30, 80),
				CFrame = CFrame.new(-40, 0, -30) * CFrame.Angles(angle, 0, 0) * CFrame.new(0, -15, -40),
				Parent = world.game.Workspace,
			})
			local Copies = server(world, "Services.Copies")
			world:await(Copies.Push, Copies.GetAll()[1], Vector3.new(0, 20, -60))
			flow(world, copy, 5, function()
				local over = root.Position.Y - math.max(-30 - root.Position.Z, 0) * math.tan(angle)
				assert(over > 0.4, `it is {over} studs over a slope of {degrees} degrees`)
			end)
			assert(root.Position.Z < -32, `it isn't on the slope of {degrees} degrees`)
			expect(root.Anchored, true, `whether it stands on the slope of {degrees} degrees`)
			world:assertNoErrors()
		end

		-- What carries it pulls it straight there, also through a hill.
		for _, what in { "drop", "throw", "leave" } do
			local world, people = start()
			arm(world, people.owner, people.eve, "gravitygun")
			people.eve.Character:PivotTo(CFrame.new(-40, 3, 0))
			local copy = newCopy(world, people, Vector3.new(-40, 3, -15))
			assert(grab(world, people.eve, copy.HumanoidRootPart.Position).Ok, "it can't be grabbed")
			world:run(0.1)
			copy:PivotTo(CFrame.new(-40, -1.5, -18))
			if what == "leave" then
				world:removePlayer(people.eve)
			else
				grab(world, people.eve, Vector3.new(-40, 8, -40), what)
			end
			flow(world, copy, 4)
			assert(copy.Parent, `it fell through the map after "{what}"`)
			dances(copy, what)
			world:assertNoErrors()
		end
	end
)

test("the parts of a clone are too light to push anybody", function()
	local world, people = start()
	arm(world, people.owner, people.owner, "rocketlauncher", "500")
	local copy = newCopy(world, people)
	use(world, people.owner, "rocketlauncher", copy.HumanoidRootPart.Position)
	world:run(1)
	local loose = 0
	for _, part in copy:GetDescendants() do
		if part:IsA("BasePart") and part.CanCollide then
			loose += 1
			near(part.CustomPhysicalProperties.Density, 0.01, 0.001, `how dense its {part.Name} is`)
		end
	end
	assert(loose >= 6, `{loose} parts lie around`)
	world:assertNoErrors()
end)

test("all of a carried clone is outlined", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	arm(world, people.owner, people.owner, "gravitygun")
	local copy = newCopy(world, people)
	assert(grab(world, people.owner, copy.HumanoidRootPart.Position).Ok, "it can't be grabbed")
	world:run(0.5)
	local outlined = client:run(function()
		for _, instance in world.game.Workspace:GetDescendants() do
			if instance:IsA("Highlight") then
				return instance.Adornee
			end
		end
		return nil
	end)
	expect(outlined, copy, "what is outlined")
	world:assertNoErrors()
end)

test("while whoever gave a tool is away, it says so and spares clones", function()
	local world, people = start()
	arm(world, people.admin, people.eve, "gravitygun")
	people.eve.Character:PivotTo(CFrame.new(-40, 3, 0))
	people.owner.Character:PivotTo(CFrame.new(300, 3, 0))
	local copy = newCopy(world, people, nil, people.admin)
	world:removePlayer(people.admin)
	world:run(1)
	says(grab(world, people.eve, copy.HumanoidRootPart.Position), "isn't here", "a gun of somebody who left")
	dances(copy, "with nobody who vouches for the gun")
	world:assertNoErrors()
end)

test("a clone goes in whatever state it is, and leaves nothing behind", function()
	local function shoot(command, words, seconds)
		return function(world, people, copy)
			arm(world, people.owner, people.owner, command, words)
			assert(
				use(world, people.owner, command, copy.HumanoidRootPart.Position, { Do = "grab" }).Ok,
				command
			)
			flow(world, copy, seconds)
		end
	end
	local states = {
		{ "standing", function() end },
		{ "carried", shoot("gravitygun", nil, 0.3) },
		{ "frozen", shoot("freezeray", nil, 0.5) },
		{ "flying", shoot("rocketlauncher", "0", 0.6) },
		{ "lying", shoot("rocketlauncher", "0", 2.2) },
		{ "broken", shoot("rocketlauncher", "500", 1) },
	}
	local ends = {
		unclone = function(world, people)
			run(world, people.owner, "unclone bob")
		end,
		respawn = function(world, people)
			run(world, people.owner, "respawn bob")
		end,
		refresh = function(world, people)
			run(world, people.owner, "refresh bob")
		end,
		leaving = function(world, people)
			world:removePlayer(people.bob)
		end,
		another = function(world, people)
			run(world, people.owner, "clone bob")
		end,
		time = function(world)
			world:run(9)
		end,
	}
	for what, finish in ends do
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		local own = Harness.nameOf(world, "KeystoneCopy")
		for _, state in states do
			local copy = newCopy(world, people, nil, nil, if what == "time" then "8" else nil)
			state[2](world, people, copy)
			finish(world, people)
			world:run(0.5)
			local label = `{state[1]}, {what}`
			expect(copy.Parent, nil, `{label}: the clone`)
			local left = 0
			for _, child in world.game.Workspace:GetChildren() do
				left += if child.Name == own then 1 else 0
			end
			expect(left, if what == "another" then 1 else 0, `{label}: clones in the world`)
			if state[1] == "carried" then
				says(grab(world, people.owner, Vector3.zero, "drop"), "You carry nothing", label)
			elseif state[1] == "frozen" then
				expect(read(world, client, "KeystoneFrost").Parts.Ice, nil, `{label}: the ice`)
			end
			if what == "leaving" then
				people.bob = world:addPlayer({ Name = "Bob", UserId = BOB })
			end
			-- Until the next rocket is loaded.
			world:run(3)
			for command in TOOLS do
				try(world, people.owner, `un{command}`)
			end
		end
		run(world, people.owner, "clone eve,mod,admin,owner")
		world:assertNoErrors()
	end
end)

test("a tool does nothing to the clone that somebody above its giver made", function()
	local world, people = start()
	for _, command in { "gravitygun", "freezeray", "rocketlauncher" } do
		for _, maker in { "owner", "admin" } do
			-- Bob has no role. It counts what the admin who gave it may do.
			arm(world, people.admin, people.eve, command, if command == "rocketlauncher" then "500" else nil)
			people.eve.Character:PivotTo(CFrame.new(-40, 3, 0))
			people.owner.Character:PivotTo(CFrame.new(300, 3, 0))
			local copy = newCopy(world, people, nil, people[maker])
			local answer = use(world, people.eve, command, copy.HumanoidRootPart.Position, { Do = "grab" })
			world:run(1)
			if maker == "admin" then
				expect(answer.Message, nil, `what {command} says about a clone of the giver`)
			elseif command == "rocketlauncher" then
				expect(copy.Humanoid.Health, 100, "the health of a clone of the owner")
				dances(copy, command)
			else
				assert(string.find(answer.Message, "ranks above", 1, true), `it says "{answer.Message}"`)
				dances(copy, command)
			end
		end
	end
	world:assertNoErrors()
end)

test("the experience's own characters stay as they are, even one that looks like a clone", function()
	local world, people = start()
	local copy = newCopy(world, people, Vector3.new(200, 3, 200))
	copy.Archivable = true
	local npc = copy:Clone()
	npc.Parent = world.game.Workspace
	npc:PivotTo(CFrame.new(-40, 3, -20))
	for _, command in { "gravitygun", "freezeray", "rocketlauncher", "lightningtool" } do
		run(world, people.owner, `{command} me`)
		local tool = people.owner.Backpack:FindFirstChild(TOOLS[command] or "Lightning Staff")
		humanoid(people.owner):EquipTool(tool)
		world:run(0.1)
		local from = rootOf(people.owner).Position + Vector3.new(0, 4, 0)
		local direction = (npc.HumanoidRootPart.Position - from).Unit
		local answer = request(
			world,
			people.owner,
			KINDS[command] or "strike",
			{ Do = "grab", Origin = from, Direction = direction }
		)
		expect(answer.Ok, command ~= "gravitygun", `what {command} answers`)
		world:run(3)
		expect(npc.Humanoid.Health, 100, `the health after {command}`)
		near(npc.HumanoidRootPart.Position, Vector3.new(-40, 3, -20), 0.01, `where it is after {command}`)
		expect(npc.HumanoidRootPart.Anchored, true, `whether it is fixed after {command}`)
	end
	world:assertNoErrors()
end)

test("lightning, a nuke and a tornado reach clones as well", function()
	local world, people = start()
	run(world, people.owner, "lightningtool me 60")
	humanoid(people.owner):EquipTool(people.owner.Backpack["Lightning Staff"])
	local copy = newCopy(world, people)
	local from = rootOf(people.owner).Position + Vector3.new(0, 4, 0)
	local answer = request(world, people.owner, "strike", {
		Origin = from,
		Direction = (copy.HumanoidRootPart.Position - from).Unit,
	})
	assert(answer.Ok, answer.Message)
	flow(world, copy, 5)
	near(copy.Humanoid.Health, 40, 8, "its health after a bolt")
	dances(copy, "after a bolt")

	for _, name in { "owner", "admin", "eve", "mod" } do
		people[name].Character:PivotTo(CFrame.new(-900, 3, -900))
	end
	people.owner.Character:PivotTo(CFrame.new(0, 3, 300))
	copy:PivotTo(CFrame.new(-60, 3, 300))
	assert(request(world, people.owner, "run", "nuke me small", true).Ok ~= false, "there is no nuke")
	local start = copy.HumanoidRootPart.Position
	local wasThrown = false
	flow(world, copy, 25, function()
		wasThrown = wasThrown or not copy.HumanoidRootPart.Anchored
	end)
	expect(wasThrown, true, "whether a nuke throws it")
	assert(copy.HumanoidRootPart.Position.X < start.X - 5, "a nuke doesn't throw it away from it")
	dances(copy, "after a nuke")

	-- One that stands still, where the copy is a few studs from the middle.
	local Whirl = server(world, "Services.Whirl")
	local Timeline = world:require(folderOf(world).Shared.TornadoTimeline)
	local kind = Timeline.KINDS[3]
	for _, case in { { false, 1000, true }, { true, 0, true }, { true, 1e9, false } } do
		local isDeadly, level, survives = case[1], case[2], case[3]
		copy:PivotTo(CFrame.new(0, 3, 300))
		local whirl = world:await(Whirl.new, {
			Strength = 3,
			Points = table.create(Timeline.steps(kind), Vector3.new(8, 0, 300)),
			Deadly = isDeadly,
			Owner = people.owner,
			Level = level,
		})
		world:await(whirl.Look, 15)
		expect(copy.HumanoidRootPart.Anchored, not survives, "whether a tornado throws it")
		expect(copy.Humanoid.Health > 0, survives, `whether one of the level {level} spares it`)
		world:await(whirl.Finish)
		if survives then
			flow(world, copy, 4)
			dances(copy, "after a tornado")
		end
	end
	world:assertNoErrors()
end)

Harness.finish()
