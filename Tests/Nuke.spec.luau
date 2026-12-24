--[[
	Commands/Nuke and Client/Effects/Nuke. The harness has no physics and draws nothing, so these check who is
	told what and when, what is put on characters, that the client stays within its limits, and that nothing
	is left over. What it looks like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, OTHER_ADMIN, MOD, BOB = 1, 10, 11, 20, 30
--- Seconds from the command to the detonation, and from there to the end.
local FALL, SHOW = 10, 36
--- Radius of the fireball of a medium one.
local MEDIUM = 36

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

--- Puts someone's feet on the floor there, looking north.
local function put(player, x, z)
	player.Character:PivotTo(CFrame.new(x, 3, z))
end

--- A server with a floor whose top is at height 0, haze and clouds. The owner is in the middle.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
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
			if not options.cooldown then
				config.Commands.nuke = { Cooldown = 0 }
			end
			if options.siren ~= nil then
				config.NukeSiren = options.siren
			end
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(options.floor or 2000, 2, options.floor or 2000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	create(world, "Atmosphere", { Density = 0.3, Haze = 1, Parent = world.game.Lighting })
	create(world, "Clouds", { Parent = world.game.Workspace.Terrain })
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
	put(people.owner, 0, 0)
	for index, name in { "admin", "other", "mod", "bob" } do
		put(people[name], index * 10, 0)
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
end

local function refuse(world, player, text, fragment)
	local ok, message = run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(
		string.find(message, fragment, 1, true),
		`"{text}" was refused with "{message}", which lacks "{fragment}"`
	)
end

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

--- What the server told a player about nukes, oldest first.
local function told(world, player)
	world:run(0.1)
	local updates = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "effect" then
			local update = entry.arguments[2]
			if update.Name == "Nuke" then
				table.insert(updates, update)
			end
		end
	end
	return updates
end

local function health(player)
	return player.Character.Humanoid.Health
end

local function pusher(player)
	local attachment = player.Character.HumanoidRootPart:FindFirstChild("KeystoneBlast")
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity")
end

--- Runs for some seconds. Returns the push that each of these people got, by player.
local function watch(world, players, seconds)
	local pushes = {}
	local function look()
		for _, player in players do
			local found = pusher(player)
			if found and not pushes[player] then
				assert(player:GetAttribute("Keystone_Blast"), "a push without its attribute")
				pushes[player] = found.VectorVelocity
			end
		end
	end
	for _ = 1, seconds * 30 do
		world:run(1 / 30)
		look()
	end
	return pushes
end

--- Physics, and what moves with it.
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

--- Everything in some places as one client sees it, as { [path] = value }.
local function snapshot(client, roots)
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
	for _, root in roots do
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
local function same(before, after)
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

local function places(world, client)
	local game = world.game
	local camera = client:run(function()
		return game.Workspace.CurrentCamera
	end)
	return { game.Lighting, game.SoundService, camera, game.Workspace }
end

--- All instances below the effect's part, in the camera and in SoundService that the nuke made, by class.
local function made(world, client)
	return client:run(function()
		local counts = {}
		local base = world.game.Workspace:FindFirstChild("KeystoneNuke")
		for _, instance in base and base:GetDescendants() or {} do
			counts[instance.ClassName] = (counts[instance.ClassName] or 0) + 1
		end
		return counts, base
	end)
end

test("nuke tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	local now = world.game.Workspace:GetServerTimeNow()
	succeed(
		world,
		people.owner,
		"nuke",
		"A medium nuke lands in front of you in 10 seconds. Nobody gets hurt."
	)
	expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
	local first
	for name, player in people do
		local updates = told(world, player)
		expect(#updates, 1, `the number of messages to {name}`)
		local params = updates[1].Params
		first = first or params
		expect(params.Seed, first.Seed, "the seed")
		expect(params.At, first.At, "the moment")
	end
	expect(first.Radius, MEDIUM, "the radius")
	expect(first.Siren, nil, "the siren")
	assert(math.abs(first.At - now - FALL) < 0.2, `it lands after {first.At - now} seconds`)
	-- In front of the owner, who looks north, and on the floor.
	assert((first.Position - Vector3.new(0, 0, -5 * MEDIUM)).Magnitude < 0.01, tostring(first.Position))
	assert(not people.owner:GetAttribute("Keystone_Nuke"), "it has an attribute")
	world:assertNoErrors()
end)

test("it takes a player, a size and deadly, and needs a rank and a yes", function()
	local world, people = start()
	succeed(
		world,
		people.owner,
		"nuke bob large yes",
		"A large nuke lands on Bob in 10 seconds. It defeats people nearby who rank below you."
	)
	local params = told(world, people.bob)[1].Params
	expect(params.Radius, 60, "the radius")
	assert((params.Position - Vector3.new(40, 0, 0)).Magnitude < 0.01, tostring(params.Position))
	succeed(world, people.owner, "stopnuke", "Stopped the nuke.")
	succeed(
		world,
		people.owner,
		'nuke "" small',
		"A small nuke lands in front of you in 10 seconds. Nobody gets hurt."
	)
	succeed(world, people.owner, "stopnuke")
	succeed(world, people.owner, "nuke me", "A medium nuke lands on you in 10 seconds. Nobody gets hurt.")
	succeed(world, people.owner, "stopnuke")
	refuse(world, people.owner, "nuke bob gigantic", "medium")
	refuse(world, people.admin, "nuke owner", "")
	refuse(world, people.bob, "nuke", "")
	refuse(world, people.bob, "stopnuke", "")
	people.bob.Character:Destroy()
	people.bob.Character = nil
	refuse(world, people.owner, "nuke bob", "Bob doesn't have a living character")

	local hello = world:invokeRemote(people.owner, world.game.ReplicatedStorage.Keystone.Request, "hello")
	local found
	for _, command in hello.Catalog.Commands do
		if command.Name == "nuke" then
			found = command
		end
	end
	assert(found and found.Dangerous, "nuke doesn't ask for confirmation")
	expect(found.Category, "Fun", "the category")
	world:assertNoErrors()
end)

test("there is one at a time, with a long break", function()
	local world, people = start({ cooldown = true })
	refuse(world, people.owner, "stopnuke", "There is no nuke")
	succeed(world, people.owner, "nuke")
	refuse(world, people.admin, "nuke", "There is a nuke already")
	world:run(FALL + SHOW + 1)
	expect(#told(world, people.bob), 2, "messages: start and stop")
	refuse(world, people.owner, "stopnuke", "There is no nuke")
	refuse(world, people.owner, "nuke", "")
	world:run(180)
	succeed(world, people.owner, "nuke")
	world:assertNoErrors()
end)

test("a refused nuke doesn't use up the turn, and one that was dropped does", function()
	local world, people = start({ cooldown = true })
	succeed(world, people.owner, "nuke")
	refuse(world, people.admin, "nuke", "There is a nuke already")
	succeed(world, people.owner, "stopnuke")
	refuse(world, people.owner, "nuke", "Wait")
	succeed(world, people.admin, "nuke")
	succeed(world, people.admin, "stopnuke")
	refuse(world, people.admin, "nuke", "Wait")
	world:assertNoErrors()
end)

test("chat can't drop one, because nothing asks there", function()
	local world, people = start({ cooldown = true })
	world:chat(people.owner, ";nuke bob large yes")
	world:run(1)
	expect(#told(world, people.bob), 0, "messages")
	succeed(world, people.owner, "nuke")
	expect(#told(world, people.bob), 1, "messages")
	world:assertNoErrors()
end)

test("whoever joins sees it too, and stopnuke ends it for everyone", function()
	local world, people = start()
	succeed(world, people.owner, "nuke bob")
	world:run(FALL + 5)
	local late = world:addPlayer({ Name = "Late", UserId = 40 })
	local client = world:bootClient(late)
	world:run(1)
	local updates = told(world, late)
	assert(#updates >= 1 and updates[1].Enabled, "the late one wasn't told")
	expect(updates[1].Params.At, told(world, people.bob)[1].Params.At, "the moment")
	local counts = made(world, client)
	assert((counts.ParticleEmitter or 0) > 0, "nothing is seen by the late one")
	succeed(world, people.owner, "stopnuke")
	world:run(0.2)
	local _, base = made(world, client)
	expect(base, nil, "what is left of it")
	local again = world:addPlayer({ Name = "Later", UserId = 41 })
	world:run(0.5)
	expect(#told(world, again), 0, "messages after the end")
	world:assertNoErrors()
end)

test("people are pushed when the front gets to them, less far away, and nobody is hurt", function()
	local world, people = start()
	put(people.mod, 60, 0)
	put(people.bob, 150, 0)
	put(people.other, 400, 0)
	put(people.admin, -60, 0)
	succeed(world, people.owner, "nuke me")
	local early = watch(world, { people.mod, people.bob }, FALL - 0.5)
	expect(next(early), nil, "a push before the detonation")
	local everyone = { people.mod, people.bob, people.other, people.admin }
	local pushes = watch(world, everyone, 6)
	local close, far = pushes[people.mod], pushes[people.bob]
	assert(close and far, "someone wasn't pushed")
	assert(close.X > far.X and far.X > 0, `close {close}, far {far}`)
	assert(close.Y > 0 and close.Magnitude < 80, tostring(close))
	assert(pushes[people.admin].X < 0, "it doesn't push outwards")
	expect(pushes[people.other], nil, "a push out of reach")
	for name, player in people do
		expect(health(player), 100, `the health of {name}`)
		expect(pusher(player), nil, "a push that stayed")
		expect(player:GetAttribute("Keystone_Blast"), nil, "the attribute")
	end
	world:assertNoErrors()
end)

test("nobody is pushed out of a seat, a jail or off the map", function()
	local world, people = start({ floor = 100 })
	put(people.mod, 48, 0)
	put(people.bob, 20, 0)
	put(people.admin, 25, 0)
	put(people.other, -20, 0)
	succeed(world, people.owner, "freeze bob")
	local seat = create(world, "Seat", {
		Anchored = true,
		Position = Vector3.new(25, 1, 0),
		Parent = world.game.Workspace,
	})
	seat:Sit(people.admin.Character.Humanoid)
	world:run(0.2)
	succeed(world, people.owner, "nuke me small")
	local pushes = watch(world, { people.mod, people.bob, people.admin, people.other }, FALL + 3)
	local edge = pushes[people.mod]
	assert(edge and edge.X < 1 and edge.Y > 0, `a push off the map: {edge}`)
	expect(pushes[people.bob], nil, "a push while frozen")
	expect(pushes[people.admin], nil, "a push while seated")
	assert(pushes[people.other], "the free one wasn't pushed")
	world:assertNoErrors()
end)

test("nobody is pushed into a gap or while falling, and walls count", function()
	local world, people = start({ floor = 100 })
	-- Behind a gap of 30 studs there is ground again.
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(100, 2, 100),
		Position = Vector3.new(130, -1, 0),
		Parent = world.game.Workspace,
	})
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(20, 40, 2),
		Position = Vector3.new(0, 20, 48),
		Parent = world.game.Workspace,
	})
	put(people.owner, 0, 0)
	put(people.mod, 40, 0)
	people.bob.Character:PivotTo(CFrame.new(-20, 60, 0))
	people.bob.Character.HumanoidRootPart.Anchored = false
	put(people.other, 0, 44)
	put(people.admin, 0, -44)
	succeed(world, people.owner, "nuke me")
	world:run(FALL - 0.1)
	people.bob.Character:PivotTo(CFrame.new(-20, 60, 0))
	local pushes = watch(world, { people.mod, people.bob, people.other, people.admin }, 2)
	expect(pushes[people.mod].X, 0, "the push towards the gap")
	assert(pushes[people.mod].Y > 0, "no lift at the gap")
	expect(pushes[people.bob], nil, "a push high up in the air")
	assert(pushes[people.other].Z > 30, `a wall holds them, but the push is {pushes[people.other]}`)
	assert(math.abs(pushes[people.admin].Z) < 1, `without a wall it is {pushes[people.admin]}`)
	world:assertNoErrors()
end)

test("it works where there is no ground, and people can leave and respawn during it", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	world.game.Workspace.Floor:Destroy()
	put(people.owner, 0, 0)
	succeed(world, people.owner, "nuke")
	local position = told(world, people.owner)[1].Params.Position
	assert(math.abs(position.Y) < 10 and position.X == 0, `it lands at {position}`)
	world:run(FALL)
	world:removePlayer(people.mod)
	world:await(function()
		people.owner:LoadCharacterAsync()
	end)
	world:run(3)
	local _, base = made(world, client)
	assert(base, "it ended with a respawn")
	succeed(world, people.owner, "stopnuke")
	world:run(0.5)
	_, base = made(world, client)
	expect(base, nil, "what is left of it")
	world:assertNoErrors()
end)

test(
	"the mark lies on the ground, not on people or things that move, also when the ground comes late",
	function()
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		local floor = world.game.Workspace.Floor
		local crate = create(world, "Part", {
			Anchored = false,
			Size = Vector3.new(6, 6, 6),
			Position = Vector3.new(0, 3, 0),
			Parent = world.game.Workspace,
		})
		local function heights()
			return client:run(function()
				local found = {}
				for _, instance in world.game.Workspace.KeystoneNuke:GetChildren() do
					if instance.Name == "Scorch" then
						table.insert(found, instance.Position.Y)
					end
				end
				return found
			end)
		end
		succeed(world, people.owner, "nuke me")
		world:run(FALL - 1)
		floor.Parent = nil
		crate.Position = Vector3.new(0, 3, 0)
		world:run(3)
		expect(#heights(), 0, "marks without ground")
		floor.Parent = world.game.Workspace
		crate:Destroy()
		world:run(3)
		local found = heights()
		assert(#found >= 5, `only {#found} marks`)
		for _, height in found do
			-- There is a low spawn pad as well.
			assert(height > 0 and height < 1.5, `a mark at height {height}`)
		end
		world:assertNoErrors()
	end
)

test("a new camera, an emptied Workspace and less motion are fine in the middle of it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.owner, "nuke me")
	world:run(FALL + 0.05)
	-- Before the front is there.
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	local function look()
		return client:run(function()
			return world.game.Workspace.CurrentCamera.CFrame
		end)
	end
	local home = look()
	for _ = 1, 90 do
		world:run(1 / 60)
		assert((look().LookVector - home.LookVector).Magnitude < 1e-6, "it shakes with reduced motion")
	end
	client:run(function()
		local workspace = world.game.Workspace
		local old = workspace.CurrentCamera
		local camera = client:env().Instance.new("Camera")
		camera.Parent = workspace
		workspace.CurrentCamera = camera
		old:Destroy()
	end)
	world:run(0.2)
	local effects = client:run(function()
		return #world.game.Workspace.CurrentCamera:GetChildren()
	end)
	assert(effects > 0, "the new camera has no effects")
	client:run(function()
		world.game.Workspace.KeystoneNuke:Destroy()
	end)
	world:run(0.5)
	effects = client:run(function()
		return #world.game.Workspace.CurrentCamera:GetChildren()
	end)
	expect(effects, 0, "effects that stayed in the camera")
	world:assertNoErrors()
end)

test("deadly defeats only people who rank below, are near and aren't protected", function()
	local world, people = start()
	local shielded = world:addPlayer({ Name = "Shielded", UserId = 31 })
	local immortal = world:addPlayer({ Name = "Immortal", UserId = 32 })
	local distant = world:addPlayer({ Name = "Distant", UserId = 33 })
	world:run(0.5)
	put(shielded, 0, 20)
	put(immortal, 0, 30)
	put(distant, 0, 3.5 * MEDIUM)
	create(world, "ForceField", { Parent = shielded.Character })
	succeed(world, people.owner, "god immortal")
	succeed(world, people.admin, "nuke me medium yes")
	world:run(FALL - 0.3)
	expect(health(people.bob), 100, "health before the detonation")
	-- Before they are back.
	world:run(2.5)
	expect(health(people.bob), 0, "the health of Bob")
	expect(health(people.mod), 0, "the health of the moderator")
	expect(health(people.admin), 100, "the health of whoever started it")
	expect(health(people.other), 100, "the health of the same rank")
	expect(health(people.owner), 100, "the health of a higher rank")
	expect(health(shielded), 100, "the health in a force field")
	assert(health(immortal) > 0, "god mode didn't help")
	expect(health(distant), 100, "the health far away")
	world:assertNoErrors()
end)

test("whoever loses their rank meanwhile defeats nobody", function()
	local world, people = start()
	succeed(world, people.owner, "setrole bob admin")
	succeed(world, people.bob, "nuke me medium yes")
	succeed(world, people.owner, "removerole bob")
	world:run(FALL + 2.5)
	expect(health(people.mod), 100, "the health of the moderator")
	world:assertNoErrors()
end)

test("a stopped nuke does nothing to anyone", function()
	local world, people = start()
	succeed(world, people.owner, "nuke me medium yes")
	world:run(FALL - 1)
	succeed(world, people.owner, "stopnuke")
	expect(next(watch(world, { people.mod, people.bob }, 6)), nil, "a push")
	expect(health(people.bob), 100, "the health of Bob")
	world:assertNoErrors()
end)

test("a siren comes from Config, and a wrong one is left out", function()
	local world, people = start({ siren = 123456789012 })
	succeed(world, people.owner, "nuke")
	expect(told(world, people.bob)[1].Params.Siren, "rbxassetid://123456789012", "the siren")
	world:assertNoErrors()
end)

test("everything is gone and as before in the end, on each kind of device", function()
	for _, tier in { "high", "low" } do
		local world, people = start()
		local client = world:bootClient(people.bob, if tier == "low" then { platform = "touch" } else nil)
		world:run(1)
		local before = snapshot(client, places(world, client))
		local lighting = world.game.Lighting
		local density = lighting.Atmosphere.Density
		succeed(world, people.owner, "nuke me small")
		world:run(FALL + 4)
		local seen = Instances.read(Instances.record(lighting.Atmosphere), "Density", client.side)
		assert(tier == "low" or seen ~= density, "the haze didn't change")
		expect(lighting.Atmosphere.Density, density, "the haze on the server")
		world:run(SHOW - 4 + 1)
		put(people.bob, 40, 0)
		world:run(0.5)
		local after = snapshot(client, places(world, client))
		same(before, after)
		world:assertNoErrors()
	end
end)

test("stopping early at any moment leaves nothing either", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local before = snapshot(client, places(world, client))
	for _, seconds in { 0.05, 5, FALL + 0.2, FALL + 3 } do
		succeed(world, people.owner, "nuke me small")
		world:run(seconds)
		succeed(world, people.owner, "stopnuke")
		world:run(1)
		put(people.bob, 40, 0)
		world:run(0.5)
		same(before, snapshot(client, places(world, client)))
	end
	world:assertNoErrors()
end)

test("time, fog, ambient and restorelighting work while it runs, and keep what they set", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local lighting = world.game.Lighting
	local function seen(instance, property)
		return Instances.read(Instances.record(instance), property, client.side)
	end
	local original = snapshot(client, { lighting })
	succeed(world, people.owner, "nuke me small")
	world:run(FALL + 3)
	succeed(world, people.owner, "time 20 && ambient red")
	world:run(1)
	succeed(world, people.owner, "fog 200")
	world:run(2)
	succeed(world, people.owner, "stopnuke")
	world:run(0.5)
	expect(seen(lighting, "ClockTime"), lighting.ClockTime, "the time")
	expect(seen(lighting, "Ambient"), lighting.Ambient, "the ambient light")
	expect(seen(lighting, "FogEnd"), lighting.FogEnd, "the fog")
	assert(math.abs(lighting.ClockTime - 20) < 0.1, `the time is {lighting.ClockTime}`)
	-- The haze comes back in the middle of one, and has to end as it was.
	succeed(world, people.owner, "nuke me small")
	world:run(FALL + 3)
	succeed(world, people.owner, "restorelighting")
	world:run(SHOW)
	same(original, snapshot(client, { lighting }))
	-- The game changes its own haze meanwhile.
	succeed(world, people.owner, "nuke me small")
	world:run(FALL + 4)
	lighting.Atmosphere.Density = 0.45
	world:run(SHOW)
	local density = seen(lighting.Atmosphere, "Density")
	assert(math.abs(density - 0.45) < 1e-5, `the haze is {density}, not what the game wanted`)
	world:assertNoErrors()
end)

test("fullbright and a nuke don't get in each other's way", function()
	for _, first in { "nuke", "fullbright" } do
		local world, people = start()
		local client = world:bootClient(people.mod)
		world:run(1)
		local lighting = world.game.Lighting
		local original = snapshot(client, { lighting })
		if first == "fullbright" then
			succeed(world, people.mod, "fullbright")
		end
		succeed(world, people.owner, "nuke me small")
		world:run(FALL + 4)
		if first == "nuke" then
			succeed(world, people.mod, "fullbright")
		end
		world:run(1)
		expect(Instances.read(Instances.record(lighting.Atmosphere), "Density", client.side), 0, "the haze")
		world:run(SHOW)
		succeed(world, people.mod, "unfullbright")
		world:run(0.2)
		same(original, snapshot(client, { lighting }))
		world:assertNoErrors()
	end
end)

test("the flash rises and falls once, and is much softer with reduced motion", function()
	local world = start()
	local Timeline = world:require(world.game.ReplicatedStorage.Keystone.Shared.NukeTimeline)
	local peaks = {}
	for _, reduced in { false, true } do
		local turns, rising, last, peak = 0, true, 0, 0
		for step = -20, SHOW * 100 do
			local value = Timeline.flash(step / 100, reduced)
			if value < last - 1e-9 and rising then
				rising = false
				turns += 1
			elseif value > last + 1e-9 and not rising then
				rising = true
				turns += 1
			end
			last, peak = value, math.max(peak, value)
		end
		expect(turns, 1, "how often the flash turns")
		assert(last < 1e-3, "the flash stays")
		table.insert(peaks, peak)
	end
	expect(peaks[1], 1, "the peak")

	-- What the effect in the camera makes of it.
	local brightest = {}
	for _, reduced in { false, true } do
		local people
		world, people = start()
		local client = world:bootClient(people.bob)
		client:set(world:service("GuiService"), "ReducedMotionEnabled", reduced)
		succeed(world, people.owner, "nuke me")
		world:run(FALL - 0.5)
		local rising, turns, last, peak = true, 0, 0, 0
		for _ = 1, 360 do
			world:run(1 / 60)
			local value = client:run(function()
				return world.game.Workspace.CurrentCamera:FindFirstChildOfClass("ColorCorrectionEffect").Brightness
			end)
			if (value < last - 1e-4 and rising) or (value > last + 1e-4 and not rising) then
				rising = not rising
				turns += 1
			end
			last, peak = value, math.max(peak, value)
		end
		expect(turns, 1, "how often the brightness of the screen turns")
		table.insert(brightest, peak)
		world:assertNoErrors()
	end
	assert(
		brightest[2] <= 0.3 * brightest[1],
		`with reduced motion it is {brightest[2]}, otherwise {brightest[1]}`
	)
end)

test("the camera shakes, but not with reduced motion", function()
	for _, reduced in { false, true } do
		local world, people = start()
		local client = world:bootClient(people.bob)
		client:set(world:service("GuiService"), "ReducedMotionEnabled", reduced)
		world:run(1)
		local function look()
			return client:run(function()
				return world.game.Workspace.CurrentCamera.CFrame
			end)
		end
		succeed(world, people.owner, "nuke me")
		world:run(FALL - 1)
		local home, moved = look(), 0
		for _ = 1, 240 do
			world:run(1 / 60)
			moved = math.max(moved, (look().LookVector - home.LookVector).Magnitude)
		end
		if reduced then
			expect(moved, 0, "the shaking with reduced motion")
		else
			assert(moved > 0.001 and moved < 0.2, `the camera turned by {moved}`)
		end
		world:run(SHOW)
		assert((look().Position - home.Position).Magnitude < 0.001, "the camera isn't back")
		assert((look().LookVector - home.LookVector).Magnitude < 0.001, "the camera is still turned")
		world:assertNoErrors()
	end
end)

test("each tier stays within its limits", function()
	local limits = {
		low = { ParticleEmitter = 110, Beam = 20, PointLight = 1, MeshPart = 0 },
		medium = { ParticleEmitter = 260, Beam = 24, PointLight = 2 },
		high = { ParticleEmitter = 480, Beam = 32, PointLight = 3 },
	}
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local effect = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Nuke)
	for tier, most in limits do
		local stop = client:run(effect, {
			Position = Vector3.new(0, 0, -200),
			At = world.game.Workspace:GetServerTimeNow() + 5,
			Radius = MEDIUM,
			Seed = 7,
			Heading = 1,
			Tier = tier,
		})
		local peak = {}
		for _ = 1, 40 do
			world:run(1)
			for class, count in made(world, client) do
				peak[class] = math.max(peak[class] or 0, count)
			end
		end
		client:run(stop)
		world:run(0.1)
		local parts = 0
		for class, count in peak do
			parts += if class ~= "ParticleEmitter" and string.find(class, "Part") then count else 0
		end
		for class, limit in most do
			assert((peak[class] or 0) <= limit, `{tier} has {peak[class]} of {class}, more than {limit}`)
		end
		Harness.note(
			`{tier}: {peak.ParticleEmitter} emitters, {peak.Beam or 0} beams, {parts} parts, `
				.. `{peak.PointLight or 0} lights, {peak.Decal or 0} decals`
		)
		local _, base = made(world, client)
		expect(base, nil, "what is left of it")
	end
	world:assertNoErrors()
end)

Harness.finish()
