--[[
	A server with people who play hide and seek, tag, a race or zombies, for the specs about that. The harness has no physics and nobody
	walks by themselves, so people are put where they would be, a step at a time.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3
local test = Harness.test

local OWNER = 1
local IDS = { owner = OWNER, admin = 20, bob = 30, eve = 31, mod = 32, dan = 33 }
local NAMES = { "owner", "admin", "bob", "eve", "mod", "dan" }
--- What a request is answered that doesn't exist for somebody.
local UNKNOWN = "Not available."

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

--- A server with a wide floor whose top is at height 0, and people on it who are 60 studs apart.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		hidden = options.hidden,
		datastores = options.datastores,
		bus = options.bus,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for _, name in { "tag", "hideandseek", "race", "zombies", "army" } do
				config.Commands[name] = { Cooldown = 0 }
			end
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { IDS.admin }
				elseif role.Id == "moderator" then
					role.Members.Users = { IDS.mod }
				end
			end
			if options.configure then
				options.configure(config)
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
	for index = 1, options.count or 5 do
		local name = NAMES[index]
		people[name] = world:addPlayer({
			Name = `{string.upper(string.sub(name, 1, 1))}{string.sub(name, 2)}`,
			UserId = IDS[name],
		})
	end
	world:run(1)
	for index = 1, options.count or 5 do
		people[NAMES[index]].Character:PivotTo(CFrame.new(index * 60 - 60, 3, -500))
	end
	world:run(0.2)
	return world, people
end

local function server(world, path)
	local module = world.game.ServerScriptService.Keystone.Server
	for name in string.gmatch(path, "[^.]+") do
		module = module[name]
	end
	return world:require(module)
end

local function request(world, player, ...)
	local folder = world.game.ReplicatedStorage:FindFirstChild("Keystone")
		or server(world, "Network").GetFolder()
	return world:invokeRemote(player, folder:FindFirstChild(Harness.nameOf(world, "Request")), ...)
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

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

local function has(world, player, effect)
	return server(world, "Effects").Has(player, effect)
end

--- What devices of those who play show, which is also what the server goes by.
local function viewOf(world, player)
	for _, update in server(world, "Effects").GetClientEffects(player) do
		if update.Name == "Game" then
			return update.Params
		end
	end
	return nil
end

local function rowOf(world, viewer, player)
	for _, row in viewOf(world, viewer).Rows do
		if row.UserId == player.UserId then
			return row
		end
	end
	return nil
end

local function roleOf(world, player)
	local row = rowOf(world, player, player)
	return row and row.Role
end

--- Those who have a role, in the order of NAMES.
local function withRole(world, people, role)
	local list = {}
	for _, name in NAMES do
		if people[name] and viewOf(world, people[name]) and roleOf(world, people[name]) == role then
			table.insert(list, people[name])
		end
	end
	return list
end

local function put(player, x, z, y)
	player.Character:PivotTo(CFrame.new(x, y or 3, z))
end

--- Walks somebody somewhere at a speed that anybody can have.
local function walk(world, player, to, speed)
	local step = (speed or 16) * 0.05
	while (to - rootOf(player).Position).Magnitude > step do
		local from = rootOf(player).Position
		player.Character:PivotTo(CFrame.new(from + (to - from).Unit * step))
		world:run(0.05)
	end
	player.Character:PivotTo(CFrame.new(to))
	world:run(0.1)
end

--- Sends everybody far from each other, in a circle around where the game is. As their own devices would, over some time.
local function scatter(world, people, around)
	local middle = around or viewOf(world, people.owner).Middle
	local index, count = 0, 0
	for _ in people do
		count += 1
	end
	for _, player in people do
		index += 1
		local angle = index / count * 2 * math.pi
		for part = 1, 4 do
			local away = 80 * part / 4
			player.Character:PivotTo(
				CFrame.new(middle.X + math.cos(angle) * away, 3, middle.Z + math.sin(angle) * away)
			)
			world:run(0.06)
		end
	end
end

--- Takes everybody along at once, lets them run apart, and waits until it counts.
local function play(world, people, line)
	run(world, people.owner, line)
	world:run(0.5)
	assert(viewOf(world, people.owner), "there is no game")
	local view = viewOf(world, people.owner)
	if view.Kind ~= "race" then
		local free = {}
		for _, player in people do
			if not rootOf(player).Anchored then
				table.insert(free, player)
			end
		end
		scatter(world, free, view.Middle)
	end
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 0.2)
	expect(viewOf(world, people.owner).Phase, "play", "the phase")
end

--- Puts somebody right next to another one, as if they had run there.
local function meet(world, chaser, target)
	local place = rootOf(target).Position
	put(chaser, place.X + 30, place.Z)
	world:run(3)
	walk(world, chaser, place + Vector3.new(3, 0, 0), 40)
end

return {
	CFrame = CFrame,
	Vector3 = Vector3,
	IDS = IDS,
	NAMES = NAMES,
	UNKNOWN = UNKNOWN,
	test = test,
	expect = expect,
	near = near,
	says = says,
	create = create,
	start = start,
	server = server,
	request = request,
	try = try,
	run = run,
	rootOf = rootOf,
	has = has,
	viewOf = viewOf,
	rowOf = rowOf,
	roleOf = roleOf,
	withRole = withRole,
	put = put,
	walk = walk,
	scatter = scatter,
	play = play,
	meet = meet,
}
