--[[
	Features/Tornado/Server/Commands, Features/Tornado/Server/Whirl and Features/Tornado/Client/Effects/Tornado. The
	harness has no physics and draws nothing, so these check who is told what, where it goes, what is put on characters,
	that the client stays within its limits, and that nothing is left over. Where people are carried is worked out here
	in a very simple way. What it looks like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local ShakeWatch = require("./ShakeWatch")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, OTHER_ADMIN, MOD, BOB = 1, 10, 11, 20, 30
--- Seconds until it is on the ground, and until it is on the ground with all its strength.
local TOUCH, STRONG = 9, 12
--- The same for the widest, which grows for longer.
local WIDEST_STRONG = 20
local STRENGTHS = { "e1", "e2", "e3", "e4", "e5" }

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
				config.Commands.tornado = { Cooldown = 0 }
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
	-- Everyone is out of the way of what comes to the middle.
	for index, name in { "owner", "admin", "other", "mod", "bob" } do
		put(people[name], 0, 500 + index * 10)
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

--- A snapshot without what sounds that are playing hang from, which has to be in the terrain.
local function withoutSounds(world, seen)
	local sounds = {}
	for name in world:require(world.root.proxy.Shared.SoundList).ByName do
		sounds[Harness.nameOf(world, `Keystone{name}`)] = true
	end
	local rest = {}
	for path, value in seen do
		local name = string.match(path, "%.Terrain%.(%w+)")
		if not (name and sounds[name]) then
			rest[path] = value
		end
	end
	return rest
end

--- What the server told a player about tornadoes, oldest first.
local function told(world, player)
	world:run(0.1)
	local updates = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "effect" then
			local update = entry.arguments[2]
			if update.Name == "Tornado" then
				table.insert(updates, update)
			end
		end
	end
	return updates
end

local function health(player)
	return player.Character.Humanoid.Health
end
local function rootOf(player)
	return player.Character.HumanoidRootPart
end
local function pusher(player, name)
	local attachment = rootOf(player):FindFirstChild(name)
	return attachment and attachment:FindFirstChildOfClass("LinearVelocity")
end
--- Whether an effect is on for somebody. With hidden names no attribute says so.
local function isOn(world, player, name)
	return table.find(world:require(world.root.proxy.Server.Effects).GetNames(player), name) ~= nil
end
local function shield(player)
	return player.Character:FindFirstChildOfClass("ForceField")
end

--- The module that decides what a tornado does to people, with one that stands still in the middle.
local function standing(world, strength, options)
	options = options or {}
	local Keystone = world.game.ServerScriptService.Keystone
	local Whirl = world:require(Keystone.Features.Tornado.Server.Whirl)
	local Timeline =
		world:require(world.game.ReplicatedStorage.Keystone.Features.Tornado.Shared.TornadoTimeline)
	local kind, force = Timeline.KINDS[strength], Whirl.FORCES[strength]
	local count = Timeline.steps(kind)
	local points = table.create(count, options.at or Vector3.zero)
	local whirl = world:await(Whirl.new, {
		Strength = strength,
		Points = points,
		Deadly = options.deadly == true,
		Owner = options.owner,
		Level = options.level or 1000,
	})
	return whirl, force, kind
end

--[[
	Lets it look at everyone for some seconds from a moment on, and moves those who are carried or fall, as their own
	devices would. Calls look every time with the seconds that went by. Returns how often each of them was held.
]]
local TICK = 0.1
local function blow(world, whirl, players, from, seconds, look)
	local rise, along, held, times = {}, {}, {}, {}
	for step = 0, seconds / TICK do
		world:await(whirl.Look, from + step * TICK)
		for _, player in players do
			if not player.Character or health(player) <= 0 then
				continue
			end
			local force = pusher(player, "KeystoneWhirl")
			if force and not held[player] then
				times[player] = (times[player] or 0) + 1
			end
			held[player] = force ~= nil
			local place = rootOf(player).Position
			if force and force.Enabled then
				rise[player], along[player] =
					force.VectorVelocity.Y, force.VectorVelocity * Vector3.new(1, 0, 1)
			elseif rise[player] then
				rise[player] -= 196.2 * TICK
			else
				continue
			end
			local to = place + (along[player] + Vector3.new(0, rise[player], 0)) * TICK
			if to.Y <= 3 and rise[player] <= 0 and not force then
				to = Vector3.new(to.X, 3, to.Z)
				rise[player] = nil
			end
			player.Character:PivotTo(CFrame.new(to))
		end
		if look then
			look(step * TICK)
		end
		world:run(TICK)
	end
	return times
end

local function places(world, client)
	local game = world.game
	local camera = client:run(function()
		return game.Workspace.CurrentCamera
	end)
	return { game.Lighting, game.SoundService, camera, game.Workspace }
end

--- The effect's part on a client, and the instances below it by class.
local function made(world, client)
	return client:run(function()
		local counts = {}
		local base = world.game.Workspace:FindFirstChild("KeystoneTornado")
		for _, instance in base and base:GetDescendants() or {} do
			counts[instance.ClassName] = (counts[instance.ClassName] or 0) + 1
		end
		return base, counts
	end)
end

--- Plays one on a client alone, without the server. Returns what ends it.
local function play(world, client, params)
	local effect =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Tornado.Client.Effects.Tornado)
	local all = {
		Points = table.create(9, Vector3.zero),
		At = world.game.Workspace:GetServerTimeNow(),
		Strength = 3,
		Seed = 7,
	}
	for name, value in params do
		all[name] = value
	end
	local stop = client:run(effect, all)
	return function()
		client:run(stop)
	end
end

------------------------------------------------------------------------------------------- the command

test("everyone is told the same in one message, for every strength and spelling", function()
	local world, people = start()
	local Timeline =
		world:require(world.game.ReplicatedStorage.Keystone.Features.Tornado.Shared.TornadoTimeline)
	local before = #world.game.Workspace:GetDescendants()
	local lines = { [""] = 3 }
	for index, name in STRENGTHS do
		lines[name], lines[tostring(index)], lines[`EF{index}`] = index, index, index
	end
	local sent = 0
	for text, strength in lines do
		succeed(
			world,
			people.owner,
			`tornado {text}`,
			`An e{strength} tornado touches down in front of you in 9 seconds. Nobody gets hurt.`
		)
		sent += 1
		local first
		for _, player in people do
			local updates = told(world, player)
			expect(#updates, sent, "the number of messages")
			local params = updates[#updates].Params
			first = first or params
			expect(params.Seed, first.Seed, "the seed")
			expect(params.At, first.At, "the moment")
			expect(params.Strength, strength, "the strength")
		end
		expect(#world.game.Workspace:GetDescendants(), before, "the number of things in the Workspace")
		-- Its way is on the ground, and it goes on at its speed all the time.
		local kind = Timeline.KINDS[strength]
		local count, seconds = Timeline.steps(kind)
		expect(#first.Points, count, "the points of its way")
		for index, point in first.Points do
			assert(math.abs(point.Y) < 0.01, `a point at {point}`)
			local last = first.Points[index - 1]
			local speed = last and (point - last).Magnitude / seconds or kind.Speed
			assert(speed < kind.Speed * 1.05 and speed > kind.Speed * 0.6, `it travels at {speed}`)
		end
		-- It touches down where the owner looks, out of its own reach.
		local foot = Timeline.foot(first.Points, kind, TOUCH)
		assert(foot.Z < 510 - 60 and math.abs(foot.X) < 60, `it touches down at {foot}`)
		succeed(world, people.owner, "stoptornado", "Stopped the tornado.")
		sent += 1
	end
	assert(not people.owner:GetAttribute("Keystone_Tornado"), "it has an attribute")
	refuse(world, people.owner, "tornado e6", "e1")
	refuse(world, people.owner, "tornado 0", "e1")
	world:assertNoErrors()
end)

test("with a target it comes from somewhere and gets to where they were", function()
	local world, people = start()
	local Timeline =
		world:require(world.game.ReplicatedStorage.Keystone.Features.Tornado.Shared.TornadoTimeline)
	for strength = 1, 5 do
		succeed(
			world,
			people.owner,
			`tornado e{strength} bob`,
			`An e{strength} tornado touches down near Bob in 9 seconds. Nobody gets hurt.`
		)
		local updates = told(world, people.bob)
		local params, kind = updates[#updates].Params, Timeline.KINDS[strength]
		local _, lift = Timeline.times(kind)
		local closest = math.huge
		for t = TOUCH, lift, 0.1 do
			local away = Timeline.foot(params.Points, kind, t) - rootOf(people.bob).Position
			closest = math.min(closest, (away * Vector3.new(1, 0, 1)).Magnitude)
		end
		local first = (Timeline.foot(params.Points, kind, TOUCH) - rootOf(people.bob).Position).Magnitude
		assert(closest < 8, `an e{strength} only gets as close as {closest}`)
		assert(first > 40, `an e{strength} touches down {first} studs away`)
		succeed(world, people.owner, "stoptornado")
	end
	succeed(
		world,
		people.owner,
		"tornado 4 me yes",
		"An e4 tornado touches down near you in 9 seconds. It defeats people it picks up who rank below you."
	)
	world:assertNoErrors()
end)

test("its way stays on the map, and isn't thrown up by houses", function()
	local world, people = start({ floor = 500 })
	local Timeline =
		world:require(world.game.ReplicatedStorage.Keystone.Features.Tornado.Shared.TornadoTimeline)
	for index = 0, 24 do
		create(world, "Part", {
			Anchored = true,
			Size = Vector3.new(14, 30, 14),
			Position = Vector3.new(index % 5 * 80 - 160, 15, index // 5 * 80 - 160),
			Parent = world.game.Workspace,
		})
	end
	put(people.owner, 40, 40)
	for _ = 1, 6 do
		succeed(world, people.owner, "tornado e5")
		local updates = told(world, people.bob)
		local kind = Timeline.KINDS[5]
		for _, point in updates[#updates].Params.Points do
			assert(math.max(math.abs(point.X), math.abs(point.Z)) <= 250, `it leaves the map at {point}`)
			assert(point.Y < 1, `it climbs a house at {point}`)
		end
		assert(Timeline.foot(updates[#updates].Params.Points, kind, 30))
		succeed(world, people.owner, "stoptornado")
	end
	-- Without any ground it still works.
	for _, instance in world.game.Workspace:GetChildren() do
		if instance:IsA("BasePart") and instance.ClassName ~= "Terrain" then
			instance:Destroy()
		end
	end
	put(people.owner, 0, 0)
	succeed(world, people.owner, "tornado e3")
	succeed(world, people.owner, "stoptornado")
	succeed(world, people.owner, "tornado e3 me")
	world:assertNoErrors()
end)

test("it needs a rank and a yes, and there is one at a time, with a break", function()
	local world, people = start({ cooldown = true })
	refuse(world, people.owner, "stoptornado", "There is no tornado to stop.")
	refuse(world, people.bob, "tornado", "")
	refuse(world, people.bob, "stoptornado", "")
	refuse(world, people.mod, "tornado", "")
	refuse(world, people.admin, "tornado e1 owner", "")
	succeed(world, people.owner, "tornado e1")
	refuse(world, people.admin, "tornado", "There is a tornado already.")
	succeed(world, people.owner, "stoptornado")
	refuse(world, people.owner, "tornado", "Wait")
	-- The refusal didn't cost a turn.
	succeed(world, people.admin, "tornado e1")
	world:run(42)
	refuse(world, people.owner, "stoptornado", "There is no tornado to stop.")
	world:run(80)
	succeed(world, people.owner, "tornado e1")
	succeed(world, people.owner, "stoptornado")
	people.bob.Character:Destroy()
	people.bob.Character = nil
	refuse(world, people.admin, "tornado e1 bob", "Bob doesn't have a living character")
	local hello = world:invokeRemote(people.owner, world.game.ReplicatedStorage.Keystone.Request, "hello")
	for _, command in hello.Catalog.Commands do
		if command.Name == "tornado" then
			assert(command.Dangerous, "it doesn't ask for confirmation")
			expect(command.Category, "Fun", "the category")
			expect(command.Args[1].Words.e1, "weak, a thin rope", "what is said about e1")
		end
	end
	world:assertNoErrors()
end)

test("near the end of the map it touches down where there is room, and says when there is none", function()
	local world, people = start({ floor = 700 })
	local Timeline =
		world:require(world.game.ReplicatedStorage.Keystone.Features.Tornado.Shared.TornadoTimeline)
	local forces = world:require(world.game.ServerScriptService.Keystone.Features.Tornado.Server.Whirl).FORCES
	local function distance(strength)
		local updates = told(world, people.bob)
		local foot = Timeline.foot(updates[#updates].Params.Points, Timeline.KINDS[strength], TOUCH)
		return ((foot - rootOf(people.owner).Position) * Vector3.new(1, 0, 1)).Magnitude
	end
	-- The owner looks over the edge, which is close.
	put(people.owner, 0, -335)
	for strength = 1, 5 do
		for _ = 1, 4 do
			succeed(
				world,
				people.owner,
				`tornado e{strength}`,
				`An e{strength} tornado touches down near you in 9 seconds. Nobody gets hurt.`
			)
			local away = distance(strength)
			assert(
				away > forces[strength].Reach,
				`an e{strength} touches down {away} studs away and reaches {forces[strength].Reach}`
			)
			succeed(world, people.owner, "stoptornado")
		end
	end
	world.game.Workspace.Floor.Size = Vector3.new(130, 2, 130)
	put(people.owner, 0, 0)
	local ok, message = run(world, people.owner, "tornado e5")
	assert(ok and string.find(message, "right next to you", 1, true), message)
	assert(distance(5) > 30, `it touches down {distance(5)} studs away`)
	world:assertNoErrors()
end)

test("an error ends it for everyone, and there can be another one", function()
	local world, people = start()
	succeed(world, people.owner, "tornado e3 bob")
	for _ = 1, 400 do
		world:run(0.1)
		if pusher(people.bob, "KeystoneWhirl") then
			break
		end
	end
	assert(pusher(people.bob, "KeystoneWhirl"), "Bob wasn't held")
	local Timeline =
		world:require(world.game.ServerScriptService.Keystone.Features.Tornado.Shared.TornadoTimeline)
	local power = Timeline.power
	Timeline.power = function()
		error("made up")
	end
	world:run(0.3)
	Timeline.power = power
	expect(pusher(people.bob, "KeystoneWhirl"), nil, "a push after the error")
	refuse(world, people.owner, "stoptornado", "There is no tornado to stop.")
	world:run(8)
	expect(shield(people.bob), nil, "the force field")
	local warnings = 0
	for _, problem in world.errors do
		warnings += if string.find(tostring(problem.message or problem), "ended early", 1, true) then 1 else 0
	end
	expect(warnings, 1, "the number of warnings")
	world:clearErrors()
	succeed(world, people.owner, "tornado e3")
	succeed(world, people.owner, "stoptornado")
	world:assertNoErrors()
end)

test("an error in its very first step leaves nobody watching it", function()
	local world, people = start()
	local Whirl = world:require(world.game.ServerScriptService.Keystone.Features.Tornado.Server.Whirl)
	local make = Whirl.new
	Whirl.new = function(options)
		local whirl = make(options)
		whirl.Look = function()
			error("made up")
		end
		return whirl
	end
	succeed(world, people.owner, "tornado e3")
	world:run(0.5)
	Whirl.new = make
	local updates = told(world, people.bob)
	expect(updates[#updates].Enabled, false, "whether it is still shown")
	refuse(world, people.owner, "stoptornado", "There is no tornado to stop.")
	world:clearErrors()
end)

test("chat can only send the weaker ones that hurt nobody", function()
	local world, people = start()
	for _, text in { ";tornado e4", ";tornado 5 bob", ";tornado e1 bob yes" } do
		world:chat(people.owner, text)
		world:run(0.5)
		expect(#told(world, people.bob), 0, `messages after "{text}"`)
	end
	world:chat(people.owner, ";tornado e3")
	world:run(0.5)
	expect(#told(world, people.bob), 1, "messages")
	world:assertNoErrors()
end)

test("whoever joins sees it too, and stoptornado ends it for everyone", function()
	local world, people = start()
	succeed(world, people.owner, "tornado e2 bob")
	world:run(TOUCH + 5)
	local late = world:addPlayer({ Name = "Late", UserId = 40 })
	local client = world:bootClient(late)
	world:run(1)
	local updates = told(world, late)
	assert(#updates >= 1 and updates[1].Enabled, "the late one wasn't told")
	expect(updates[1].Params.At, told(world, people.bob)[1].Params.At, "the moment")
	local base, counts = made(world, client)
	assert(base and counts.Beam > 10, "nothing is seen by the late one")
	succeed(world, people.owner, "stoptornado")
	world:run(0.2)
	expect(made(world, client), nil, "what is left of it")
	local again = world:addPlayer({ Name = "Later", UserId = 41 })
	world:run(0.5)
	expect(#told(world, again), 0, "messages after the end")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- people

test(
	"each strength pulls, lifts, turns and throws people, a stronger one further, and nobody is hurt",
	function()
		local reached = {}
		for strength = 1, 5 do
			local world, people = start()
			local whirl, force = standing(world, strength, { owner = people.owner })
			local bob, mod = people.bob, people.mod
			put(bob, 0.6 * force.Hold, 0)
			put(mod, 0, 0.5 * (force.Hold + force.Reach))
			local highest, furthest, landed, fastest = 0, 0, nil, 0
			local from = if strength == 5 then WIDEST_STRONG else STRONG
			local times = blow(world, whirl, { bob }, from, 12, function(t)
				local place = rootOf(bob).Position
				highest, furthest = math.max(highest, place.Y), math.max(furthest, place.Magnitude)
				local push = pusher(bob, "KeystoneWhirl")
				if push then
					assert(isOn(world, bob, "Whirl"), "a push without its effect")
					local field = shield(bob)
					assert(field and not field.Visible, "no force field, or one that is seen")
					fastest = math.max(fastest, push.VectorVelocity.Magnitude)
					local turner = push.Parent:FindFirstChildOfClass("AngularVelocity")
					assert(math.abs(turner.AngularVelocity.Y - force.Turn) < 0.01, "they turn too fast")
				elseif times and highest > 5 and place.Y < 3.1 and not landed then
					landed = t
				end
				-- The other one stands where it only pulls: towards the middle and around it.
				local gust = pusher(mod, "KeystoneWind")
				assert(gust and isOn(world, mod, "Wind"), "no wind")
				local pull = gust.Parent:GetAttribute("Pull")
				assert(pull.Z < 0 and pull.X > 0 and pull.Y == 0, `the wind is {pull}`)
				assert(pull.Magnitude <= force.Pull + force.Drift, `the wind is {pull}`)
				assert(gust.MaxAxesForce.Y == 0, "the wind keeps people from jumping")
			end)
			assert(times[bob] >= 1 and times[bob] <= 3, `an e{strength} held them {times[bob]} times`)
			assert(highest > 0.6 * force.Height + 3, `an e{strength} lifts them to {highest}`)
			assert(highest < force.Height + 25, `an e{strength} lifts them to {highest}`)
			assert(fastest <= force.Out + force.Up, `an e{strength} moves them at {fastest}`)
			table.insert(reached, { highest, furthest })
			for name, player in people do
				expect(health(player), 100, `the health of {name}`)
			end
			world:await(whirl.Finish)
			world:run(7)
			for name, player in people do
				for _, left in { "KeystoneWind", "KeystoneWhirl" } do
					expect(rootOf(player):FindFirstChild(left), nil, `{left} on {name}`)
				end
				expect(shield(player), nil, `the force field of {name}`)
				expect(player:GetAttribute("Keystone_Wind"), nil, "the attribute")
			end
			world:assertNoErrors()
		end
		for strength = 2, 5 do
			for index, what in { "height", "distance" } do
				assert(
					reached[strength][index] > reached[strength - 1][index],
					`the {what} of an e{strength} is {reached[strength][index]}, not more than {reached[strength - 1][index]}`
				)
			end
		end
	end
)

test("the same person is held three times at most, with a rest after each", function()
	local world, people = start()
	local whirl, force = standing(world, 2, { owner = people.owner })
	local bob = people.bob
	local last, wasHeld = nil, false
	local times = blow(world, whirl, { bob }, STRONG, 18, function(t)
		local isHeld = pusher(bob, "KeystoneWhirl") ~= nil
		if isHeld and not wasHeld then
			assert(not last or t - last >= 5.9, `held again after {t - (last or 0)} seconds`)
		elseif wasHeld and not isHeld then
			last = t
		end
		wasHeld = isHeld
		if not isHeld and (not last or t - last > 3) then
			put(bob, 2, 0)
		end
	end)
	assert(times[bob] >= 2, `only held {times[bob]} times`)
	assert(times[bob] <= 3, `held {times[bob]} times`)
	assert(force.Hold > 2)
	world:assertNoErrors()
end)

test("those are left alone who sit, are held by something else, or have nothing below them", function()
	local world, people = start({ floor = 300 })
	local whirl = standing(world, 3, { owner = people.owner })
	local extra = {}
	for index, name in { "Flying", "Jailed", "Anchored", "Falling", "Ghost", "Over" } do
		extra[name] = world:addPlayer({ Name = name, UserId = 60 + index })
	end
	world:run(0.5)
	local seat = create(world, "Seat", {
		Anchored = true,
		Position = Vector3.new(6, 1, 0),
		Parent = world.game.Workspace,
	})
	put(people.admin, 6, 0)
	seat:Sit(people.admin.Character.Humanoid)
	put(people.bob, 8, 3)
	put(extra.Flying, -8, 0)
	put(extra.Jailed, 0, 8)
	put(extra.Anchored, 0, -8)
	put(extra.Ghost, -4, -4)
	put(people.mod, 5, 5)
	world:run(0.1)
	succeed(world, people.owner, "freeze bob && fly flying && jail jailed && noclip ghost")
	rootOf(extra.Anchored).Anchored = true
	extra.Falling.Character:PivotTo(CFrame.new(-6, 45, 0))
	extra.Over.Character:PivotTo(CFrame.new(0, 90, 0))
	for _ = 1, 10 do
		world:await(whirl.Look, STRONG)
		for name, player in { bob = people.bob, admin = people.admin } do
			expect(
				pusher(player, "KeystoneWhirl") or pusher(player, "KeystoneWind"),
				nil,
				`a push for {name}`
			)
		end
		for name, player in extra do
			expect(
				pusher(player, "KeystoneWhirl") or pusher(player, "KeystoneWind"),
				nil,
				`a push for {name}`
			)
		end
		world:run(0.1)
	end
	assert(pusher(people.mod, "KeystoneWhirl"), "the free one wasn't held")
	-- Whoever is jailed while it holds them is let go.
	succeed(world, people.owner, "freeze mod")
	world:await(whirl.Look, STRONG + 1)
	expect(pusher(people.mod, "KeystoneWhirl"), nil, "a push while frozen")
	world:assertNoErrors()
end)

test("nobody is thrown off the map, and who gets lost is put back", function()
	-- Everything but one side is a drop.
	local world, people = start({ floor = 60 })
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(400, 2, 60),
		Position = Vector3.new(220, -1, 0),
		Parent = world.game.Workspace,
	})
	local whirl = standing(world, 2, { owner = people.owner })
	put(people.bob, -5, 0)
	local way
	blow(world, whirl, { people.bob }, STRONG, 4, function()
		local push = pusher(people.bob, "KeystoneWhirl")
		way = push and push.VectorVelocity or way
	end)
	assert(way and way.X > 15, `the last push is {way}`)
	assert(rootOf(people.bob).Position.Y > 0)
	world:assertNoErrors()

	-- The ground is gone all of a sudden.
	world, people = start({ floor = 200 })
	whirl = standing(world, 2, { owner = people.owner })
	put(people.bob, 5, 0)
	world:await(whirl.Look, STRONG)
	assert(pusher(people.bob, "KeystoneWhirl"), "not held")
	world.game.Workspace.Floor.CFrame = CFrame.new(1000, -1, 0)
	for step = 1, 30 do
		world:await(whirl.Look, STRONG + step / 10)
		if not pusher(people.bob, "KeystoneWhirl") and step < 25 then
			people.bob.Character:PivotTo(CFrame.new(5, -40, 0))
		end
		world:run(0.1)
		if step > 10 and rootOf(people.bob).Position.Y > 0 then
			break
		end
	end
	assert(rootOf(people.bob).Position.Y > 0, `they are at {rootOf(people.bob).Position}`)

	-- On a rock that is too small to come down on, nobody is lifted at all.
	world, people = start({ floor = 24 })
	whirl = standing(world, 3, { owner = people.owner })
	put(people.bob, 5, 0)
	for step = 1, 10 do
		world:await(whirl.Look, STRONG + step / 10)
		expect(pusher(people.bob, "KeystoneWhirl"), nil, "a hold on a rock")
	end
	world:assertNoErrors()
end)

test("whoever is in the air when it is stopped isn't lost either", function()
	local world, people = start({ floor = 200 })
	local whirl = standing(world, 3, { owner = people.owner })
	put(people.bob, 5, 0)
	put(people.mod, -5, 0)
	world:await(whirl.Look, STRONG)
	assert(pusher(people.bob, "KeystoneWhirl") and pusher(people.mod, "KeystoneWhirl"), "not held")
	people.bob.Character:PivotTo(CFrame.new(5, 25, 0))
	people.mod.Character:PivotTo(CFrame.new(-5, 25, 0))
	world:await(whirl.Finish)
	for name, player in { bob = people.bob, mod = people.mod } do
		expect(pusher(player, "KeystoneWhirl"), nil, `a push for {name}`)
		assert(shield(player), `no force field for {name}`)
	end
	-- One of them comes down next to the map.
	people.bob.Character:PivotTo(CFrame.new(140, -30, 0))
	world:run(0.5)
	assert(rootOf(people.bob).Position.Y > 0, `they are at {rootOf(people.bob).Position}`)
	expect(rootOf(people.bob).Position.X, 5, "where they were put back")
	put(people.mod, -5, 0)
	world:run(7)
	expect(shield(people.bob) or shield(people.mod), nil, "a force field")
	world:assertNoErrors()
end)

test("a wide one reaches further as it grows", function()
	local world, people = start()
	local whirl, force = standing(world, 5, { owner = people.owner })
	put(people.bob, 0.9 * force.Reach, 0)
	put(people.mod, 0.8 * force.Hold, 0)
	world:await(whirl.Look, STRONG)
	expect(pusher(people.bob, "KeystoneWind"), nil, "the wind while it is slim")
	expect(pusher(people.mod, "KeystoneWhirl"), nil, "a hold while it is slim")
	world:await(whirl.Look, WIDEST_STRONG)
	assert(pusher(people.bob, "KeystoneWind"), "no wind")
	assert(pusher(people.mod, "KeystoneWhirl"), "no hold")
	world:assertNoErrors()
end)

test("the wind is only sent when it changes, and a way out isn't looked for all the time", function()
	local world, people = start({ floor = 24 })
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(400, 2, 400),
		Position = Vector3.new(300, -1, 0),
		Parent = world.game.Workspace,
	})
	local whirl, force = standing(world, 3, { owner = people.owner })
	put(people.bob, 5, 0)
	put(people.mod, 1000, 0)
	put(people.mod, 0, 0)
	world:await(whirl.Look, STRONG)
	local attachment = rootOf(people.bob):FindFirstChild("KeystoneWind")
	assert(attachment and force.Hold > 5, "no wind on the rock")
	local changes = 0
	attachment:GetAttributeChangedSignal("Pull"):Connect(function()
		changes += 1
	end)
	local rays, raycast = 0, Instances.methods.WorldRoot.Raycast
	Instances.methods.WorldRoot.Raycast = function(...)
		rays += 1
		return raycast(...)
	end
	local most = 0
	for step = 1, 9 do
		rays = 0
		world:await(whirl.Look, STRONG + step / 20)
		most = math.max(most, rays)
	end
	Instances.methods.WorldRoot.Raycast = raycast
	world:run(0.1)
	expect(changes, 0, "changes of a wind that stays the same")
	assert(most <= 20, `{most} rays in one look`)
	world:assertNoErrors()
end)

test("nobody is lifted when there is hardly any gravity", function()
	for gravity, isHeld in { [0] = false, [5] = false, [40] = true } do
		local world, people = start()
		world.game.Workspace.Gravity = gravity
		local whirl = standing(world, 2, { owner = people.owner })
		put(people.bob, 3, 0)
		world:await(whirl.Look, STRONG)
		expect(pusher(people.bob, "KeystoneWhirl") ~= nil, isHeld, `a hold with a gravity of {gravity}`)
		world:assertNoErrors()
	end
end)

test("walls give shelter, and a house all of it", function()
	for strength = 1, 5 do
		local world, people = start()
		local whirl, force = standing(world, strength, { owner = people.owner })
		local away = 0.8 * force.Reach
		local function box(size, position)
			create(world, "Part", {
				Anchored = true,
				Size = size,
				Position = position,
				Parent = world.game.Workspace,
			})
		end
		-- A wall towards the middle, a house, a roof alone, and nothing.
		box(Vector3.new(1, 12, 12), Vector3.new(away - 4, 6, 0))
		put(people.mod, away, 0)
		box(Vector3.new(1, 12, 12), Vector3.new(4 - away, 6, 0))
		box(Vector3.new(12, 1, 12), Vector3.new(-away, 12, 0))
		put(people.bob, -away, 0)
		box(Vector3.new(6, 1, 6), Vector3.new(0, 10, 0.5 * force.Hold))
		put(people.admin, 0, 0.5 * force.Hold)
		put(people.other, 0, -away)
		world:await(whirl.Look, if strength == 5 then WIDEST_STRONG else STRONG)
		local open = pusher(people.other, "KeystoneWind").VectorVelocity.Magnitude
		local wall = pusher(people.mod, "KeystoneWind")
		if strength <= 3 then
			expect(wall, nil, `the wind of an e{strength} behind a wall`)
		else
			local share = wall.VectorVelocity.Magnitude / open
			assert(math.abs(share - 1 / 3) < 0.02, `behind a wall it is {share} of the wind`)
		end
		expect(pusher(people.bob, "KeystoneWind"), nil, "the wind in a house")
		expect(pusher(people.admin, "KeystoneWhirl"), nil, "a hold under a roof")
		assert(pusher(people.admin, "KeystoneWind"), "no wind under a roof without walls")
		world:assertNoErrors()
	end
end)

test("nobody is told who is near it, so invisible staff stay unseen", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.owner, "invisible mod")
	local whirl = standing(world, 3, { owner = people.owner })
	put(people.mod, 8, 0)
	local before = #world.traffic
	world:await(whirl.Look, STRONG)
	world:run(0.5)
	assert(pusher(people.mod, "KeystoneWhirl"), "not held")
	for index = before + 1, #world.traffic do
		local entry = world.traffic[index]
		if entry.player == people.bob.Name and entry.arguments[1] == "effect" then
			error(`Bob was told of {entry.arguments[2].Name}`)
		end
	end
	expect(
		client:run(function()
			return shield(people.mod).Visible
		end),
		false,
		"whether the force field is seen"
	)
	world:assertNoErrors()
end)

test("deadly defeats only whom it picks up, who rank below and aren't protected", function()
	local world, people = start()
	local shielded = world:addPlayer({ Name = "Shielded", UserId = 31 })
	local immortal = world:addPlayer({ Name = "Immortal", UserId = 32 })
	local distant = world:addPlayer({ Name = "Distant", UserId = 33 })
	world:run(0.5)
	put(people.admin, 0, 0)
	put(people.mod, 5, 4)
	put(people.bob, 6, 0)
	put(people.other, 0, 6)
	put(people.owner, 0, -6)
	put(shielded, -6, 0)
	put(immortal, 5, 5)
	put(distant, 40, 0)
	create(world, "ForceField", { Parent = shielded.Character })
	succeed(world, people.owner, "god immortal")
	local level =
		world:require(world.game.ServerScriptService.Keystone.Server.Permissions).GetRole(people.admin).Level
	local whirl, force = standing(world, 3, { owner = people.admin, level = level, deadly = true })
	local least = {}
	local everyone =
		{ people.admin, people.mod, people.bob, people.other, people.owner, shielded, immortal, distant }
	blow(world, whirl, everyone, STRONG, force.Seconds + 1, function(t)
		for _, player in everyone do
			local now = player.Character and player.Character:FindFirstChild("Humanoid")
			least[player] = math.min(least[player] or math.huge, now and now.Health or 0)
		end
		if t < force.Seconds - 0.2 then
			expect(least[people.bob], 100, "health while it only holds them")
		end
	end)
	expect(least[people.bob], 0, "the health of Bob")
	expect(least[people.mod], 0, "the health of the moderator")
	expect(least[people.admin], 100, "the health of whoever started it")
	expect(least[people.other], 100, "the health of the same rank")
	expect(least[people.owner], 100, "the health of a higher rank")
	expect(least[shielded], 100, "the health in a force field")
	assert(least[immortal] > 0, "god mode didn't help")
	expect(least[distant], 100, "the health far away")
	world:assertNoErrors()
end)

test("whoever loses their rank meanwhile defeats nobody", function()
	local world, people = start()
	local Permissions = world:require(world.game.ServerScriptService.Keystone.Server.Permissions)
	succeed(world, people.owner, "setrole bob admin")
	local level = Permissions.GetRole(people.bob).Level
	local whirl = standing(world, 1, { owner = people.bob, level = level, deadly = true })
	succeed(world, people.owner, "removerole bob")
	world:await(whirl.Look, STRONG)
	-- Leaving doesn't give it back.
	world:removePlayer(people.bob)
	put(people.mod, 2, 0)
	local times = blow(world, whirl, { people.mod }, STRONG, 3)
	expect(times[people.mod], 1, "how often they were held")
	expect(health(people.mod), 100, "the health of the moderator")
	world:assertNoErrors()
end)

test("a deadly one defeats nobody any more once whoever started it has left", function()
	local world, people = start()
	local whirl = standing(world, 1, { owner = people.admin, deadly = true })
	put(people.mod, 2, 0)
	world:removePlayer(people.admin)
	local times = blow(world, whirl, { people.mod }, STRONG, 3)
	expect(times[people.mod], 1, "how often they were held")
	expect(health(people.mod), 100, "the health of the moderator")
	world:assertNoErrors()
end)

test("people can leave, respawn and be stopped in the middle of being held", function()
	local world, people = start()
	succeed(world, people.owner, "tornado e5 bob")
	local held = {}
	for _ = 1, 400 do
		world:run(0.1)
		for name, player in people do
			if player.Parent and player.Character and pusher(player, "KeystoneWhirl") then
				held[name] = true
			end
		end
		if held.bob and held.mod then
			break
		end
	end
	assert(held.bob and held.mod, "nobody was held on its way")
	world:removePlayer(people.mod)
	world:await(function()
		people.other:LoadCharacterAsync()
	end)
	world:run(0.5)
	succeed(world, people.owner, "stoptornado")
	expect(pusher(people.bob, "KeystoneWhirl"), nil, "a push after the end")
	expect(people.bob:GetAttribute("Keystone_Whirl"), nil, "the attribute")
	assert(shield(people.bob), "nothing protects them on the way down")
	world:run(8)
	expect(shield(people.bob), nil, "the force field")
	expect(health(people.bob), 100, "the health of Bob")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the client

test("walking in the wind works at once, on their own device", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local whirl, force = standing(world, 3, { owner = people.owner })
	put(people.bob, force.Hold + 10, 0)
	world:await(whirl.Look, STRONG)
	world:run(0.3)
	local function push()
		return client:run(function()
			return pusher(people.bob, "KeystoneWind").VectorVelocity
		end)
	end
	local pull = rootOf(people.bob).KeystoneWind:GetAttribute("Pull")
	assert((push() - pull).Magnitude < 0.01, `{push()} instead of {pull}`)
	client:run(function()
		people.bob.Character.Humanoid:Move(Vector3.new(1, 0, 0))
	end)
	world:run(0.1)
	local walked = push() - pull
	assert(math.abs(walked.X - 0.9 * 16) < 0.5, `walking adds {walked}`)
	-- They can get away from it.
	assert(push().X > 0, "nobody can walk against it")
	world:await(whirl.Finish)
	world:run(0.2)
	expect(pusher(people.bob, "KeystoneWind"), nil, "what is left of it")
	world:assertNoErrors()
end)

test("two devices see the same, also one that comes later", function()
	local world, people = start()
	local first = world:bootClient(people.bob)
	world:run(1)
	local at = world.game.Workspace:GetServerTimeNow()
	play(world, first, { At = at, Tier = "low", Strength = 4 })
	world:run(20)
	local second = world:bootClient(people.mod)
	world:run(1)
	play(world, second, { At = at, Tier = "low", Strength = 4 })
	world:run(1)
	-- Both look from the same place.
	for _, client in { first, second } do
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CameraType = client:env().Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(Vector3.new(0, 20, 300), Vector3.new(0, 60, 0))
		end)
	end
	world:run(0.5)
	local function read(client)
		return client:run(function()
			local seen = {}
			for _, instance in world.game.Workspace.KeystoneTornado:GetChildren() do
				if instance.ClassName == "Attachment" or instance.Name == "Debris" then
					table.insert(seen, { instance.Name, instance.CFrame })
				end
			end
			return seen
		end)
	end
	local one, two = read(first), read(second)
	expect(#one, #two, "how much there is")
	assert(#one > 40)
	for index, seen in one do
		local apart = (seen[2].Position - two[index][2].Position).Magnitude
		assert(apart < 0.01, `{seen[1]} {index} is {apart} studs apart`)
	end
	world:assertNoErrors()
end)

test("each tier stays within its limits at each strength", function()
	local limits = {
		low = { ParticleEmitter = 10, Beam = 45, Part = 25, Alive = 100 },
		medium = { ParticleEmitter = 10, Beam = 105, Part = 40, Alive = 160 },
		high = { ParticleEmitter = 10, Beam = 135, Part = 65, Alive = 230 },
	}
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	put(people.bob, 0, 120)
	for _, tier in { "low", "medium", "high" } do
		local most = limits[tier]
		local worst = {}
		for strength = 1, 5 do
			local stop = play(world, client, {
				Tier = tier,
				Strength = strength,
				At = world.game.Workspace:GetServerTimeNow() - 15,
			})
			world:run(1)
			local _, counts = made(world, client)
			counts.Alive = client:run(function()
				local sum = 0
				for _, instance in world.game.Workspace.KeystoneTornado:GetDescendants() do
					if instance:IsA("ParticleEmitter") and instance.Enabled then
						sum += instance.Rate * (instance.Lifetime.Min + instance.Lifetime.Max) / 2
					end
				end
				return math.ceil(sum)
			end)
			counts.Part += 1
			for class, limit in most do
				worst[class] = math.max(worst[class] or 0, counts[class] or 0)
				assert(
					counts[class] <= limit,
					`{tier} e{strength} has {counts[class]} of {class}, more than {limit}`
				)
			end
			for class in counts do
				assert(not string.find(class, "Light"), `it has a {class}`)
			end
			stop()
			world:run(0.1)
			expect(made(world, client), nil, "what is left of it")
		end
		Harness.note(
			`{tier}: {worst.ParticleEmitter} emitters, {worst.Beam} beams, {worst.Part} parts, {worst.Alive} particles at most`
		)
	end
	world:assertNoErrors()
end)

test("nothing of it can be touched, hit or stood on", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	play(world, client, { Strength = 5, Tier = "high" })
	world:run(12)
	client:run(function()
		local base = world.game.Workspace.KeystoneTornado
		local parts = { base }
		for _, instance in base:GetDescendants() do
			if instance:IsA("BasePart") then
				table.insert(parts, instance)
			end
		end
		assert(#parts > 20)
		for _, part in parts do
			assert(part.Anchored, `{part.Name} isn't anchored`)
			for _, name in { "CanCollide", "CanTouch", "CanQuery", "CastShadow" } do
				assert(part[name] == false, `{part.Name} has {name}`)
			end
		end
	end)
	world:assertNoErrors()
end)

test("everything is gone and as before in the end, on each kind of device", function()
	for _, tier in { "high", "low" } do
		local world, people = start()
		local client = world:bootClient(people.bob, if tier == "low" then { platform = "touch" } else nil)
		world:run(1)
		local before = snapshot(client, places(world, client))
		local lighting = snapshot(client, { world.game.Lighting })
		succeed(world, people.owner, "tornado e1")
		world:run(20)
		assert(made(world, client), "there is no tornado")
		same(lighting, snapshot(client, { world.game.Lighting }))
		world:run(24)
		same(before, snapshot(client, places(world, client)))
		-- Stopping early at any moment leaves nothing either.
		for _, seconds in { 0.05, 6, 14 } do
			succeed(world, people.owner, "tornado e3")
			world:run(seconds)
			succeed(world, people.owner, "stoptornado")
			world:run(0.5)
			expect(made(world, client), nil, "a tornado that stayed")
			-- Its sounds fade out.
			world:run(2.5)
			same(before, snapshot(client, places(world, client)))
		end
		world:assertNoErrors()
	end
end)

test("lighting, haze and clouds are never touched, so a nuke, weather and commands work with it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local lighting = world.game.Lighting
	local original = snapshot(client, { lighting, world.game.Workspace.Terrain })
	succeed(world, people.owner, "tornado e3")
	world:run(15)
	same(original, withoutSounds(world, snapshot(client, { lighting, world.game.Workspace.Terrain })))
	succeed(world, people.owner, "time 20 && fog 300 && rain")
	succeed(world, people.owner, "nuke bob small")
	world:run(14)
	succeed(world, people.owner, "stoptornado")
	world:run(1)
	succeed(world, people.owner, "tornado e2")
	world:run(4)
	succeed(world, people.owner, "stopnuke")
	succeed(world, people.owner, "clearweather && restorelighting")
	world:run(4)
	succeed(world, people.owner, "stoptornado")
	world:run(4)
	same(original, snapshot(client, { lighting, world.game.Workspace.Terrain }))
	world:assertNoErrors()
end)

--- The picture that the effect makes in the camera.
local function gradeOf(world, client)
	return client:run(function()
		local grade = world.game.Workspace.CurrentCamera:FindFirstChild("KeystoneTornado")
		return grade
			and {
				Brightness = grade.Brightness,
				Tint = grade.TintColor,
				Enabled = grade.Enabled,
			}
	end)
end

test("the picture darkens slowly, never flickers, and not at all with fullbright", function()
	local world, people = start()
	local client = world:bootClient(people.mod)
	world:run(1)
	put(people.mod, 0, 60)
	local stop = play(world, client, { Strength = 5 })
	local last
	for _ = 1, 68 * 4 do
		world:run(0.25)
		local grade = gradeOf(world, client)
		if last and grade then
			local change = math.abs(grade.Brightness - last.Brightness) / 0.25
			assert(change <= 0.03, `the brightness changes by {change} per second`)
			for _, channel in { "R", "G", "B" } do
				local turn = math.abs(grade.Tint[channel] - last.Tint[channel]) / 0.25
				assert(turn <= 0.12, `the tint changes by {turn} per second`)
			end
		end
		last = grade or last
	end
	assert(last.Brightness > -0.01, "it is still dark in the end")
	stop()
	play(world, client, { Strength = 5 })
	world:run(14)
	assert(gradeOf(world, client).Enabled)
	succeed(world, people.mod, "fullbright")
	world:run(0.5)
	expect(gradeOf(world, client).Enabled, false, "the picture with fullbright")
	local function hasSheet()
		return client:run(function()
			for _, instance in world.game.Workspace.KeystoneTornado:GetDescendants() do
				if instance.ClassName == "Beam" and instance.Name == "Sheet" and instance.Enabled then
					return true
				end
			end
			return false
		end)
	end
	expect(hasSheet(), false, "the dark sky with fullbright")
	succeed(world, people.mod, "unfullbright")
	world:run(0.5)
	expect(hasSheet(), true, "the dark sky without it")
	world:assertNoErrors()
end)

test("the camera shakes a little near a strong one, but not with reduced motion", function()
	for _, case in { { 5, false, true }, { 5, true, false }, { 1, false, false } } do
		local strength, reduced, shakes = table.unpack(case)
		local world, people = start()
		local client = world:bootClient(people.bob)
		client:set(world:service("GuiService"), "ReducedMotionEnabled", reduced)
		put(people.bob, 0, 30)
		world:run(1)
		local seen = ShakeWatch.start(world, client)
		local stop = play(world, client, {
			Strength = strength,
			At = world.game.Workspace:GetServerTimeNow() - 13,
		})
		world:run(4)
		if shakes then
			assert(seen.Turn > 0.1 and seen.Turn < 1, `the picture turned by {seen.Turn} degrees`)
			assert(seen.Shift < 0.4, `the picture moved by {seen.Shift} studs`)
		else
			expect(seen.Turn + seen.Shift, 0, "how far the picture moved")
		end
		stop()
		world:run(0.2)
		seen.Reset()
		world:run(0.5)
		expect(seen.Turn + seen.Shift, 0, "how far the picture is still moved when it is over")
		world:assertNoErrors()
	end
end)

test("it turns slower with reduced motion, which can also be asked for in the middle of it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	put(people.bob, 0, 200)
	play(world, client, { Strength = 3, At = world.game.Workspace:GetServerTimeNow() - 15 })
	world:run(0.5)
	--- How far the texture of an arc runs in a moment.
	local function speed()
		local function offset()
			return client:run(function()
				for _, instance in world.game.Workspace.KeystoneTornado:GetChildren() do
					if instance.Name == "Arc" and instance.Enabled then
						return Instances.record(instance).textureOffset
					end
				end
				error("no arc is seen")
			end)
		end
		local before = offset()
		world:run(1 / 30)
		return math.abs(offset() - before)
	end
	local usual = speed()
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	world:run(0.5)
	local calm = speed()
	assert(usual > 0 and calm > 0.3 * usual and calm < 0.5 * usual, `{calm} instead of {usual}`)
	world:assertNoErrors()
end)

test("whoever asks for less motion in the middle of it sees nothing jump", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	put(people.bob, 0, 200)
	play(world, client, { Strength = 4, Tier = "high", At = world.game.Workspace:GetServerTimeNow() - 25 })
	world:run(0.5)
	local function read()
		return client:run(function()
			local seen = {}
			for _, instance in world.game.Workspace.KeystoneTornado:GetChildren() do
				if instance.Name == "Debris" then
					table.insert(seen, instance.CFrame.Position)
				end
			end
			return seen
		end)
	end
	local furthest = { 0, 0 }
	for round = 1, 2 do
		local last = read()
		for _ = 1, 5 do
			world:step(1 / 60)
			for index, place in read() do
				-- A piece that starts a new flight is somewhere else, while it can't be seen.
				local step = (place - last[index]).Magnitude
				furthest[round] = math.max(furthest[round], if step > 60 then 0 else step)
			end
			last = read()
		end
		client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	end
	assert(furthest[1] > 0 and furthest[2] <= furthest[1] * 1.2, `{furthest[2]} instead of {furthest[1]}`)
	world:assertNoErrors()
end)

--- A camera at a place, and what is seen of the funnel from there: the ribbons and arcs that are drawn.
local function lookFrom(world, client, eye, at)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = client:env().Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(eye, at)
	end)
end
local function ribbons(world, client, name)
	return client:run(function()
		local seen = {}
		for _, instance in world.game.Workspace.KeystoneTornado:GetChildren() do
			if instance.Name == name and instance.Enabled then
				local solid = 0
				for _, key in instance.Transparency.Keypoints do
					solid = math.max(solid, 1 - key.Value)
				end
				table.insert(seen, {
					Solid = solid,
					Low = (instance.Attachment0.WorldPosition.Y + instance.Attachment1.WorldPosition.Y) / 2,
				})
			end
		end
		return seen
	end)
end

test("from within there is a closed wall down to the ground, at every strength and tier", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	for _, tier in { "low", "medium", "high" } do
		for strength = 1, 5 do
			lookFrom(world, client, Vector3.new(1, 5, 1), Vector3.new(0, 8, -50))
			local stop = play(world, client, {
				Tier = tier,
				Strength = strength,
				At = world.game.Workspace:GetServerTimeNow() - 21,
			})
			world:run(2)
			local low = 0
			for _, arc in ribbons(world, client, "Arc") do
				low += if arc.Low < 25 and arc.Solid > 0.9 then 1 else 0
			end
			assert(low >= 1, `{tier} e{strength} has {low} arcs near the ground`)
			expect(#ribbons(world, client, "Body"), 0, "ribbons of the body within it")
			stop()
			world:run(0.1)
		end
	end
	world:assertNoErrors()
end)

test("the funnel fades in for whoever comes in the middle", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	lookFrom(world, client, Vector3.new(0, 20, 300), Vector3.new(0, 60, 0))
	play(world, client, { Strength = 3, At = world.game.Workspace:GetServerTimeNow() - 20 })
	local function most()
		local solid = 0
		for _, ribbon in ribbons(world, client, "Body") do
			solid = math.max(solid, ribbon.Solid)
		end
		return solid
	end
	world:run(0.2)
	assert(most() < 0.2, `it is {most()} solid at once`)
	world:run(1.8)
	assert(most() > 0.9, `it is only {most()} solid`)
	world:assertNoErrors()
end)

test("what a frame changes stays little, since that is what costs a phone", function()
	local world, people = start()
	local client = world:bootClient(people.bob, { platform = "touch" })
	world:run(1)
	for strength, limit in { 170, 150, 150, 230, 170 } do
		lookFrom(world, client, Vector3.new(0, 8, 150), Vector3.new(0, 40, 0))
		local stop = play(world, client, {
			Tier = "low",
			Strength = strength,
			At = world.game.Workspace:GetServerTimeNow() - 18,
		})
		world:run(2)
		local changes, changed = 0, world.propertyChanged
		world.propertyChanged = function(...)
			changes += 1
			return changed(...)
		end
		for _ = 1, 30 do
			world:step(1 / 60)
		end
		world.propertyChanged = changed
		Harness.note(`low e{strength}: {math.round(changes / 30)} changes in a frame`)
		assert(changes / 30 <= limit, `an e{strength} changes {changes / 30} properties in a frame`)
		stop()
		world:run(0.1)
	end
	world:assertNoErrors()
end)

test("it takes less of the screen while a nuke or weather is there", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	lookFrom(world, client, Vector3.new(0, 20, 200), Vector3.new(0, 60, 0))
	play(world, client, { Strength = 5, Tier = "low", At = world.game.Workspace:GetServerTimeNow() - 25 })
	world:run(3)
	local function rate()
		return client:run(function()
			local sum = 0
			for _, instance in world.game.Workspace.KeystoneTornado:GetDescendants() do
				sum += if instance:IsA("ParticleEmitter") and instance.Enabled then instance.Rate else 0
			end
			return sum
		end)
	end
	local alone = rate()
	local nuke = Harness.nameOf(world, "KeystoneNuke")
	local other = client:run(function()
		local part = client:env().Instance.new("Part")
		part.Name = nuke
		part.Parent = world.game.Workspace
		return part
	end)
	world:run(1)
	local beside = rate()
	assert(beside < 0.75 * alone, `{beside} particles a second instead of {alone}`)
	client:run(function()
		other:Destroy()
	end)
	world:run(1)
	assert(rate() > 0.9 * alone, "it didn't come back")
	world:assertNoErrors()
end)

test("a new camera and an emptied Workspace are fine in the middle of it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	play(world, client, { Strength = 2 })
	world:run(12)
	client:run(function()
		local workspace = world.game.Workspace
		local old = workspace.CurrentCamera
		local camera = client:env().Instance.new("Camera")
		camera.Parent = workspace
		workspace.CurrentCamera = camera
		old:Destroy()
	end)
	world:run(0.2)
	assert(gradeOf(world, client), "the new camera doesn't have the picture")
	client:run(function()
		world.game.Workspace.KeystoneTornado:Destroy()
	end)
	world:run(0.5)
	expect(gradeOf(world, client), nil, "the picture that stayed in the camera")
	world:assertNoErrors()
end)

--- What is heard of it on a device, by name.
local function heard(world, client)
	local names = {}
	for name in world:require(world.root.proxy.Shared.SoundList).ByName do
		if string.find(name, "^Tornado.") then
			names[Harness.nameOf(world, `Keystone{name}`)] = name
		end
	end
	return client:run(function()
		local found = {}
		for _, sound in world.game.Workspace:GetDescendants() do
			local name = names[sound.Name]
			if name and sound:IsA("Sound") and sound.Playing then
				found[name] = sound.Volume
			end
		end
		return found
	end)
end

test("strong ones shake the ground and break things, and weak ones only howl", function()
	for strength, isStrong in { [1] = false, [5] = true } do
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		put(people.bob, 0, 40)
		local stop = play(world, client, { Strength = strength })
		local all, loudest = {}, 0
		for _ = 1, 100 do
			world:run(0.2)
			for name, volume in heard(world, client) do
				all[name] = true
				loudest = math.max(loudest, volume)
			end
		end
		assert(all.TornadoHowl and all.TornadoRoar and all.TornadoGrit, `strength {strength} is too silent`)
		expect(all.TornadoRumble == true, isStrong, "that the ground shakes")
		expect((all.TornadoBoards or all.TornadoMetal) == true, isStrong, "that things break")
		assert(loudest > 0.05 and loudest <= 1, `{loudest} loud`)
		stop()
		world:run(4)
		expect(next(heard(world, client)), nil, "a sound that stayed")
		world:assertNoErrors()
	end
end)

test("it is silent for whoever turned sounds off", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.bob, "sounds off")
	put(people.bob, 0, 40)
	play(world, client, { Strength = 5 })
	for _ = 1, 15 do
		world:run(1)
		expect(next(heard(world, client)), nil, "a sound")
	end
	world:assertNoErrors()
end)

Harness.finish()
