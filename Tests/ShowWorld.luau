--[[
	What the tests of large shows share: a server with a floor and people of every rank, and ways to run commands, to see what
	devices are told and what is on characters, and to compare what a device has before and after.

		local world, people = ShowWorld.start({ cooldowns = { "meteors" } })
		ShowWorld.succeed(world, people.owner, "meteors 3")
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3

local OWNER, ADMIN, OTHER_ADMIN, MOD, BOB = 1, 10, 11, 20, 30

local ShowWorld = {}

function ShowWorld.create(world, className, properties)
	local instance = Instances.new(world, className).proxy
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent
	return instance
end

--- Puts someone's feet on a height there, looking north.
function ShowWorld.put(player, x, z, height)
	player.Character:PivotTo(CFrame.new(x, 3 + (height or 0), z))
end

--- A server with a floor whose top is at height 0. The owner is in the middle, the others beside them. Options: cooldowns
--- are names of commands that have none here, floor is how wide the floor is, build is called before the server starts.
function ShowWorld.start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		hidden = options.hidden,
		viewport = options.viewport,
		platform = options.platform,
		newJoints = options.newJoints,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN, OTHER_ADMIN }
				elseif role.Id == "moderator" then
					role.Members.Users = { MOD }
				end
			end
			-- Tests send many commands in no time.
			config.Limits.CommandBurst = 1000
			for _, name in options.cooldowns or {} do
				config.Commands[name] = { Cooldown = 0 }
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	ShowWorld.create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(options.floor or 2000, 2, options.floor or 2000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	-- Something else would make it later, and it would look new.
	ShowWorld.create(world, "Clouds", { Parent = world.game.Workspace.Terrain })
	if options.build then
		options.build(world)
	end
	world:bootServer()
	world:run(0.5)
	local people = {}
	for name, id in { owner = OWNER, admin = ADMIN, other = OTHER_ADMIN, mod = MOD, bob = BOB } do
		people[name] = world:addPlayer({
			Name = `{string.upper(string.sub(name, 1, 1))}{string.sub(name, 2)}`,
			UserId = id,
		})
	end
	world:run(0.5)
	ShowWorld.put(people.owner, 0, 0)
	for index, name in { "admin", "other", "mod", "bob" } do
		ShowWorld.put(people[name], index * 10, 0)
	end
	return world, people
end

--- Sends a line as a player. Returns whether it worked, and the message.
function ShowWorld.run(world, player, text)
	local request = Harness.remotes(world).Request
	local response = world:invokeRemote(player, request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

function ShowWorld.succeed(world, player, text, fragment)
	local ok, message = ShowWorld.run(world, player, text)
	assert(ok, `"{text}" failed: {message}`)
	assert(
		not fragment or string.find(message, fragment, 1, true),
		`"{text}" answered "{message}", which lacks "{fragment}"`
	)
	return message
end

function ShowWorld.refuse(world, player, text, fragment)
	local ok, message = ShowWorld.run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(
		string.find(message, fragment, 1, true),
		`"{text}" was refused with "{message}", which lacks "{fragment}"`
	)
end

function ShowWorld.expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

--- What the server told a player about an effect, oldest first.
function ShowWorld.told(world, player, effect)
	world:run(0.1)
	local updates = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "effect" then
			local update = entry.arguments[2]
			if update.Name == effect then
				table.insert(updates, update)
			end
		end
	end
	return updates
end

function ShowWorld.health(player)
	return player.Character.Humanoid.Health
end

--- What pushes a character now, or nil.
function ShowWorld.push(player)
	local attachment = player.Character.HumanoidRootPart:FindFirstChild("KeystoneBlast")
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity")
end

--- Physics, what moves with it, and the clock.
local VOLATILE = {
	CFrame = true,
	Position = true,
	Orientation = true,
	Rotation = true,
	Focus = true,
	WorldPivot = true,
	AssemblyLinearVelocity = true,
	AssemblyAngularVelocity = true,
}

--- Makes a dancing copy of Bob, who goes far away, and puts it on the floor.
function ShowWorld.clone(world, maker, bob, x, z)
	local before = {}
	for _, child in world.game.Workspace:GetChildren() do
		before[child] = true
	end
	ShowWorld.succeed(world, maker, "clone bob")
	ShowWorld.put(bob, 900, 900)
	for _, child in world.game.Workspace:GetChildren() do
		if not before[child] and child.Name == Harness.nameOf(world, "KeystoneCopy") then
			child:PivotTo(CFrame.new(x, 3, z))
			return child
		end
	end
	error("there is no copy", 2)
end

--- Lets time pass in which copies go where their constraints pull them, since the harness has no physics.
function ShowWorld.flow(world, copies, seconds)
	for _ = 1, math.ceil(seconds * 60) do
		world:step(1 / 60)
		for _, copy in copies do
			local root = copy:FindFirstChild("HumanoidRootPart")
			local pull = root and root:FindFirstChildWhichIsA("AlignPosition", true)
			local turn = root and root:FindFirstChildWhichIsA("AlignOrientation", true)
			if pull and turn and not root.Anchored then
				copy:PivotTo(CFrame.new(pull.Position) * turn.CFrame.Rotation)
			end
		end
	end
end

--- Everything that a client has in the world, the camera, the lighting and the sounds, as { [path] = value }.
function ShowWorld.snapshot(world, client)
	local game = world.game
	local camera = client:run(function()
		return game.Workspace.CurrentCamera
	end)
	local seen = {}
	local side = client.side
	local function add(record, path)
		-- With their defaults, since something that was set back has a value of its own.
		for name, member in record.class.members do
			if not VOLATILE[name] and member.kind == "property" then
				local works, value = pcall(Instances.read, record, name, side)
				seen[`{path}.{name}`] = if works then tostring(value) else nil
			end
		end
		seen[path] = record.class.name
	end
	for _, root in { game.Lighting, game.SoundService, camera, game.Workspace } do
		local list = client:run(function()
			return root:GetDescendants()
		end)
		add(Instances.record(root), root.Name)
		local counts = {}
		for _, instance in list do
			local name = client:run(function()
				return instance:GetFullName()
			end)
			counts[name] = (counts[name] or 0) + 1
			add(Instances.record(instance), `{name}#{counts[name]}`)
		end
	end
	return seen
end

--- Fails with what differs between two snapshots.
function ShowWorld.same(before, after)
	local problems = {}
	for path, value in before do
		if after[path] ~= value then
			table.insert(problems, `{path}: {value} became {after[path]}`)
		end
	end
	for path, value in after do
		if before[path] == nil then
			table.insert(problems, `{path}: {value} is new`)
		end
	end
	table.sort(problems)
	assert(#problems == 0, table.concat(problems, "\n", 1, math.min(#problems, 12)))
end

--- How many instances of each class a client has below a part of the Workspace, and that part.
function ShowWorld.made(world, client, name)
	return client:run(function()
		local counts = {}
		local base = world.game.Workspace:FindFirstChild(name)
		for _, instance in base and base:GetDescendants() or {} do
			counts[instance.ClassName] = (counts[instance.ClassName] or 0) + 1
		end
		return counts, base
	end)
end

--- Raises when something visible lies around the middle of the map. A part that waits for its turn without a place is there.
function ShowWorld.nothingWaits(world, client, name)
	client:run(function()
		local base = world.game.Workspace:FindFirstChild(name)
		for _, part in base and base:GetDescendants() or {} do
			assert(
				not part:IsA("BasePart") or part.Transparency == 1 or part.Position.Magnitude > 50,
				`{part.Name} can be seen in the middle of the map`
			)
		end
	end)
end

return ShowWorld
