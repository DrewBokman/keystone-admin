--!nocheck
--[[
	;undo: what every command changes and whether it comes back as it was, whose changes stay, and what can go wrong between
	a command and undoing it.
]]

local CommandLines = require("./CommandLines")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test, typeof = Harness.test, Harness.typeof

local STAFF = { owner = 1, admin = 2, moderator = 3, helper = 4 }

local function equal(actual, expected, what)
	assert(actual == expected, `{what or "value"}: expected {expected}, got {actual}`)
end

local function contains(text, part)
	assert(type(text) == "string" and string.find(text, part, 1, true), `"{text}" does not contain "{part}"`)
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

--- A server with a floor, staff, Bob, Cat and Dan, standing 20 studs from each other.
local function start(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		for _, role in config.Roles do
			if STAFF[role.Id] then
				role.Members.Users = { STAFF[role.Id] }
			end
		end
		for _, name in { "roll", "coinflip", "choose", "eightball", "undo" } do
			config.Commands[name] = { Cooldown = 0 }
		end
		if configure then
			configure(config)
		end
	end
	options.users = options.users or { { Name = "Offline", UserId = 50 } }
	options.gameId = 99
	options.products = {
		[CommandLines.HAT] = { Name = "Fedora", AssetTypeId = Enum.AssetType.Hat.Value },
	}
	local world = Harness.new(options)
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(2000, 2, 2000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	assert(world.game.Workspace.Terrain)
	world.game.Lighting.ClockTime = 14
	create(world, "Atmosphere", { Density = 0.3, Parent = world.game.Lighting })
	for name, color in { Red = "Really red", Blue = "Really blue" } do
		create(world, "Team", {
			Name = name,
			AutoAssignable = false,
			TeamColor = Types.BrickColor.new(color),
			Parent = world.game.Teams,
		})
	end
	create(world, "Tool", { Name = "Sword", Parent = world.game.ServerStorage })
	world:bootServer()
	world:run(0.5)
	local people = {}
	for index, entry in
		{
			{ "owner", "Olga", 1 },
			{ "admin", "Adam", 2 },
			{ "mod", "Mia", 3 },
			{ "helper", "Hugo", 4 },
			{ "bob", "Bob", 10 },
			{ "ann", "Ann", 11 },
			{ "dan", "Dan", 12 },
		}
	do
		people[entry[1]] = world:addPlayer({ Name = entry[2], UserId = entry[3] })
		people[entry[1]].Character:PivotTo(CFrame.new(index * 20, 3, 0))
	end
	world:run(1)
	return world, people
end

--- Runs a line. Returns the result of its last command.
local function send(world, player, line)
	world:require(world.game.ServerScriptService.Keystone.Server.Filter).TakeBack(player)
	local answer = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", line)
	assert(answer.Ok, `"{line}": {answer.Message}`)
	return answer.Results[#answer.Results]
end

local function succeed(world, player, line)
	local result = send(world, player, line)
	assert(result.Ok, `"{line}" failed: {result.Message}`)
	return result.Message or "", result.Undo
end

local function refuse(world, player, line, expected)
	local result = send(world, player, line)
	assert(not result.Ok, `"{line}" should have failed, but answered: {result.Message}`)
	contains(result.Message, expected)
end

local function query(world, player, name, params)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local answer = world:invokeRemote(player, request, "query", { Name = name, Params = params })
	assert(answer.Ok, answer.Message)
	return answer.Data
end

local function server(world, ...)
	local module = world.game.ServerScriptService.Keystone.Server
	for _, name in { ... } do
		module = module[name]
	end
	return world:require(module)
end

local function respawn(world, player)
	world:await(function()
		player:LoadCharacterAsync()
	end)
end

local function root(player)
	return player.Character.HumanoidRootPart
end

local function isNear(player, x, z)
	local at = root(player).Position
	return math.abs(at.X - x) < 1 and math.abs(at.Z - z) < 1
end

--------------------------------------------------------------------------------------------- every command

--- What may be in a definition besides the names of states.
local function decisionOf(command)
	local rule = command.Definition.Undo
	if rule == nil then
		return nil, "says nothing about Undo in its definition"
	elseif type(rule) == "string" then
		return rule, if rule == "nothing" or rule == "steps" then nil else `has Undo = "{rule}"`
	elseif rule.Never then
		local isSentence = string.match(rule.Never, "^[%u].+[%.%?]$") ~= nil
		return "never", if isSentence then nil else "has a reason in Undo.Never that is no sentence"
	end
	return "states", if #(rule.States or rule) > 0 then nil else "names no states in Undo"
end

test("every command has decided what undoing it does", function()
	local world = start()
	local Registry, States = server(world, "Registry"), server(world, "Services", "Undo", "States")
	local undecided, counts = {}, {}
	for _, command in Registry.GetAll() do
		local kind, problem = decisionOf(command)
		if problem then
			table.insert(undecided, `{command.Name} {problem}`)
			continue
		end
		counts[kind] = (counts[kind] or 0) + 1
		local rule = command.Definition.Undo
		for _, name in if kind == "states" then rule.States or rule else {} do
			if name ~= "Body" and not States.Find(name) then
				table.insert(undecided, `{command.Name} names the state "{name}", which nobody defined`)
			end
		end
	end
	assert(
		#undecided == 0,
		`see Services/Undo for what to write:\n        {table.concat(undecided, "\n        ")}`
	)
	Harness.note(
		`{counts.states} put back, {counts.never} never, {counts.nothing} change nothing, {counts.steps} run others`
	)
end)

--- A value as text, so that something made anew counts as the same: instances by their name, functions not at all.
local function write(value, depth): string
	local level = depth or 0
	if typeof(value) == "Instance" then
		return `{value.ClassName} {value.Name}`
	elseif type(value) == "function" or type(value) == "thread" then
		return "?"
	elseif type(value) == "number" then
		return string.format("%.2f", value)
	elseif typeof(value) ~= "table" or level > 3 then
		return if typeof(value) == "table" then "..." else tostring(value)
	end
	local parts = {}
	for key, item in value do
		-- A saved entry that comes back is a new version of it, and a role is given anew.
		if key == "Revision" or (value.Role and key == "At") then
			continue
		end
		table.insert(parts, `{write(key, level + 1)}={write(item, level + 1)}`)
	end
	table.sort(parts)
	return `\{{table.concat(parts, ", ")}}`
end

--- All states of everybody, where people are, and how many tools they have.
local function readAll(world, people)
	local States = server(world, "Services", "Undo", "States")
	local Characters = server(world, "Characters")
	local looks = {}
	for _, name in world.stateNames do
		local state = States.Find(name)
		for who, player in people do
			local key = if state.Of == "player"
				then player
				elseif state.Of == "server" then 0
				else player.UserId
			local values = world:awaitAs(world.server, state.Read, key)
			looks[`{name} of {if state.Of == "server" then "the server" else who}`] = write(values)
		end
	end
	for who, player in people do
		local parts = Characters.Get(player)
		looks[`place of {who}`] = if parts
			then `{math.round(parts.Root.Position.X)} {math.round(parts.Root.Position.Z)}`
			else "dead"
	end
	return looks
end

--- Lines that start with something to come back to, instead of nothing.
local FIRST = {
	speed = "speed bob 30",
	jumppower = "jumppower bob 90",
	fire = "fire bob",
	fly = "fly bob 30",
	god = "god bob",
	size = "size bob 1.5",
	color = "color bob blue",
	title = "title bob Old title",
	night = "time 15",
	fog = "fog 300",
	gravity = "gravity 100",
	music = "music 1838",
	musicvolume = "music 1838",
	rain = "snow",
	storm = "rain",
	clearweather = "storm",
	jail = "fly bob",
	setrole = "setrole bob moderator",
	removerole = "temprole bob moderator 2h",
	kill = "give bob sword",
	respawn = "give bob sword",
	theme = "theme terminal",
	setwarp = "setwarp hello && position 10 3 0",
	lock = "lock admin",
	countdown = "countdown 300",
	fov = "fov 100",
	view = "view ann",
	esp = "esp ann",
	bindkey = "bindkey K night",
	cleartools = "",
	acalerts = "acalerts off",
}

test("what a command changes is there again after undo", function()
	local world, people = start()
	local Registry = server(world, "Registry")
	local names = {}
	for _, command in Registry.GetAll() do
		local rule = command.Definition.Undo
		for _, name in if decisionOf(command) == "states" then rule.States or rule else {} do
			if name ~= "Body" and not table.find(names, name) then
				table.insert(names, name)
			end
		end
	end
	world.stateNames = names
	world:bootClient(people.owner)
	world:bootClient(people.bob)
	world:run(2)

	local request = world.game.ReplicatedStorage.Keystone.Request
	local catalog = world:invokeRemote(people.owner, request, "hello").Catalog
	local byName, undoOf = CommandLines.plan(catalog)
	local starts = {}
	for _, command in catalog.Commands do
		local undo = undoOf(command.Name)
		local target = undo and byName[string.match(undo, "^%S+")]
		if target and target ~= command then
			starts[target.Name] = starts[target.Name] or command
		end
	end

	local problems, covered = {}, 0
	local wanted = nil
	for _, command in catalog.Commands do
		local kind = decisionOf(Registry.Find(command.Name))
		if kind ~= "states" or CommandLines.AWAY[command.Name] or (wanted and not wanted[command.Name]) then
			continue
		end
		local function tell(text)
			table.insert(problems, `{command.Name}: {text}`)
		end
		if command.Name == "cleartools" then
			create(world, "Tool", { Name = "Lost sword", Parent = world.game.Workspace })
		end
		local base = readAll(world, people)
		local index = 0
		for _, player in people do
			index += 1
			if player.Character then
				player.Character:PivotTo(CFrame.new(index * 20, 3, 0))
			end
		end
		local first = CommandLines.before(command.Name)
			or (
				if FIRST[command.Name]
					then { FIRST[command.Name] }
					elseif starts[command.Name] then { CommandLines.write(starts[command.Name]) }
					else {}
			)
		for _, line in first do
			if line ~= "" then
				local result = send(world, people.owner, line)
				if not result.Ok then
					tell(`"{line}" before it failed: {result.Message}`)
				end
				world:run(0.3)
			end
		end
		world:run(1)
		local before = readAll(world, people)
		local line = CommandLines.fill(world, people.owner, CommandLines.write(command))
		local result = send(world, people.owner, line)
		if not result.Ok then
			tell(`"{line}" failed: {result.Message}`)
			continue
		end
		if not result.Undo then
			tell(`"{line}" has no button: {result.Message}`)
			continue
		end
		world:run(1.5)
		local answer = send(world, people.owner, `undo #{result.Undo}`)
		if not answer.Ok then
			tell(`undo of "{line}": {answer.Message}`)
			continue
		end
		contains(answer.Message, `Undid ;{command.Name}`)
		world:run(1.5)
		local after = readAll(world, people)
		for what, text in before do
			-- In a conga line people walk by themselves.
			if after[what] ~= text and not (command.Name == "conga" and string.match(what, "^place")) then
				tell(`{what} is\n            {after[what]} instead of\n            {text}`)
			end
		end
		covered += 1
		-- And what was before that, which undoes what was undone before.
		if #first > 0 and first[1] ~= "" then
			send(world, people.owner, "undo 10")
			world:run(1.5)
			for what, text in readAll(world, people) do
				if base[what] ~= text and not string.match(what, "^place") and base[what] ~= "nil" then
					tell(
						`with "{table.concat(first, " / ")}", {what} is\n            {text} instead of\n            {base[what]}`
					)
				end
			end
		end
		local ok, problem = pcall(world.assertNoErrors, world)
		if not ok then
			tell(problem)
			world:clearErrors()
		end
	end

	assert(#problems == 0, `\n        {table.concat(problems, "\n        ")}`)
	Harness.note(`{covered} commands`)
end)

--------------------------------------------------------------------------------------------- what comes back

local function speedOf(player)
	return player.Character.Humanoid.WalkSpeed
end

local function has(world, player, effect)
	return server(world, "Effects").Has(player, effect)
end

test("it goes back to what was before, not to the usual", function()
	local world, people = start()
	succeed(world, people.owner, "speed bob 30")
	succeed(world, people.owner, "speed bob 80")
	equal(succeed(world, people.owner, "undo"), "Undid ;speed for Bob.")
	equal(speedOf(people.bob), 30)
	succeed(world, people.owner, "undo")
	equal(speedOf(people.bob), 16)

	succeed(world, people.owner, "fire bob")
	succeed(world, people.admin, "fire bob,ann")
	equal(succeed(world, people.admin, "undo"), "Undid ;fire for Ann and Bob.")
	assert(has(world, people.bob, "Fire") and not has(world, people.ann, "Fire"), "Bob had fire before")

	succeed(world, people.owner, "mute bob 1h Spamming")
	local Moderation = server(world, "Services", "Moderation")
	local before = Moderation.GetMute(10)
	world:run(3)
	succeed(world, people.owner, "mute bob 7d Shouting")
	world:run(1)
	succeed(world, people.owner, "undo")
	local now = Moderation.GetMute(10)
	assert(now and now.Reason == before.Reason and now.Expires == before.Expires, "the old mute isn't back")
	world:run(1)
	succeed(world, people.owner, "undo")
	assert(not Moderation.GetMute(10), "they weren't muted at first")
	world:assertNoErrors()
end)

test("several go at once, the latest first, and each only once", function()
	local world, people = start()
	succeed(world, people.owner, "night")
	succeed(world, people.owner, "speed bob 40")
	succeed(world, people.owner, "freeze ann")
	succeed(world, people.owner, "gravity 50")
	equal(succeed(world, people.owner, "undo 3"), "Undid ;gravity, ;freeze for Ann, then ;speed for Bob.")
	equal(math.round(world.game.Workspace.Gravity), 196)
	equal(world.game.Lighting.ClockTime, 0)
	succeed(world, people.owner, "undo 10")
	equal(world.game.Lighting.ClockTime, 14)
	refuse(world, people.owner, "undo", "nothing in the last 5 minutes")
	refuse(world, people.owner, "undo 11", "from 1 to 10")
	refuse(world, people.owner, "undo 0", "from 1 to 10")
	refuse(world, people.owner, "undo nan", "from 1 to 10")
	refuse(world, people.owner, "undo -1", "from 1 to 10")
end)

test("a line with && is one step, and so is a custom command with all its later steps", function()
	local world, people = start()
	local _, id = succeed(world, people.owner, "speed bob 40 && night && fire ann")
	assert(id, "the last result has the button")
	contains(succeed(world, people.owner, "undo"), "Undid ;speed, ;night and ;fire")
	equal(speedOf(people.bob), 16)
	equal(world.game.Lighting.ClockTime, 14)
	assert(not has(world, people.ann, "Fire"))

	succeed(world, people.owner, "savecommand new 0 mess - night && speed bob 60 && wait 5 && freeze bob")
	_, id = succeed(world, people.owner, "mess")
	assert(id)
	world:run(1)
	contains(succeed(world, people.owner, "undo"), "Undid ;mess")
	equal(world.game.Lighting.ClockTime, 14)
	equal(speedOf(people.bob), 16)
	world:run(8)
	assert(not has(world, people.bob, "Freeze"), "what was still to come came anyway")

	succeed(world, people.owner, "mess")
	world:run(8)
	assert(has(world, people.bob, "Freeze"))
	succeed(world, people.owner, "undo")
	assert(not has(world, people.bob, "Freeze"), "a later step wasn't undone")
	equal(speedOf(people.bob), 16)
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- where people were

test("people come back to where they stood, standing still", function()
	local world, people = start()
	succeed(world, people.owner, "bring bob,ann,dan")
	assert(not isNear(people.bob, 100, 0))
	world:removePlayer(people.dan)
	world:run(0.5)
	root(people.bob).AssemblyLinearVelocity = Vector3.new(0, 90, 0)
	equal(succeed(world, people.owner, "undo"), "Undid ;bring for Ann and Bob. One player has left.")
	assert(isNear(people.bob, 100, 0) and isNear(people.ann, 120, 0), "they aren't back")
	equal(root(people.bob).AssemblyLinearVelocity.Magnitude, 0)

	succeed(world, people.owner, "goto bob")
	succeed(world, people.owner, "undo")
	assert(isNear(people.owner, 20, 0))
	world:assertNoErrors()
end)

test("whoever was launched, blown up or struck down is back alive, with their tools and health", function()
	local world, people = start()
	local bob = people.bob
	succeed(world, people.owner, "give bob sword")
	succeed(world, people.owner, "health bob 60")
	succeed(world, people.owner, "launch bob 200")
	world:run(0.5)
	bob.Character:PivotTo(CFrame.new(300, 150, 0))
	equal(succeed(world, people.owner, "undo"), "Undid ;launch for Bob.")
	assert(isNear(bob, 100, 0) and not has(world, bob, "Launch"), "still up there")

	for _, line in { "explode bob", "smite bob", "kill bob", "nuke bob" } do
		bob.Character:PivotTo(CFrame.new(100, 3, 0))
		people.ann.Character:PivotTo(CFrame.new(104, 3, 0))
		local _, id = succeed(world, people.owner, line)
		assert(id, `{line} has no button`)
		world:run(if line == "nuke bob" then 9 else 2)
		local isDead = bob.Character.Humanoid.Health <= 0
		contains(succeed(world, people.owner, "undo"), "Undid")
		world:run(0.5)
		assert(bob.Character.Humanoid.Health > 0, `dead after {line}, was dead: {isDead}`)
		assert(isNear(bob, 100, 0), `not where they stood after {line}: {root(bob).Position}`)
		local count = 0
		for _, place in { bob.Backpack, bob.Character } do
			count += if place:FindFirstChild("Sword") then 1 else 0
		end
		equal(count, 1, `swords after {line}`)
		assert(people.ann.Character.Humanoid.Health > 0 and isNear(people.ann, 104, 0), `Ann after {line}`)
		-- Nothing that was still on its way may arrive now.
		world:run(8)
		assert(isNear(bob, 100, 0) and bob.Character.Humanoid.Health > 0, `{line} went on after undo`)
	end
	world:assertNoErrors()
end)

test("a bolt that hasn't landed yet harms nobody any more", function()
	local world, people = start()
	local _, id = succeed(world, people.owner, "smite bob")
	assert(id)
	succeed(world, people.owner, "undo")
	world:run(5)
	assert(people.bob.Character.Humanoid.Health > 0, "it struck anyway")
end)

test("nobody is put into a wall, or back to a place that is gone", function()
	local world, people = start()
	succeed(world, people.owner, "bring bob")
	create(world, "Part", {
		Name = "Wall",
		Anchored = true,
		Size = Vector3.new(4, 20, 4),
		Position = Vector3.new(100, 10, 0),
		Parent = world.game.Workspace,
	})
	succeed(world, people.owner, "undo")
	local at = root(people.bob).Position
	assert(math.abs(at.X - 100) > 2 or math.abs(at.Z) > 2, `inside the wall at {at}`)
	assert((at - Vector3.new(100, 3, 0)).Magnitude < 25, `far from it at {at}`)

	succeed(world, people.owner, "bring ann")
	world.game.Workspace.Floor:Destroy()
	world.game.Workspace.Baseplate:Destroy()
	create(world, "Part", {
		Name = "Rest",
		Anchored = true,
		Size = Vector3.new(80, 2, 80),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	local before = root(people.ann).Position
	refuse(world, people.owner, "undo", "Ann stays put, because the place they were at is gone or blocked.")
	equal(root(people.ann).Position, before)
end)

test("whoever has respawned, was moved again or is held stays where they are", function()
	local world, people = start()
	succeed(world, people.owner, "bring bob,ann,dan")
	world:run(20)
	respawn(world, people.bob)
	people.bob.Character:PivotTo(CFrame.new(-50, 3, 0))
	succeed(world, people.admin, "position 0 3 60")
	succeed(world, people.admin, "bring ann")
	succeed(world, people.admin, "jail dan")
	world:run(1)
	local cell = root(people.dan).Position
	refuse(world, people.owner, "undo", "Nothing was put back.")
	assert(isNear(people.bob, -50, 0), "Bob was moved in a new life")
	equal(root(people.dan).Position, cell, "Dan in jail")
	succeed(world, people.admin, "undo")
	succeed(world, people.admin, "undo")
	-- Ann's undo of the second bring goes to where the first one had put her.
	assert(not isNear(people.ann, 0, 60), "Ann is still with Adam")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- whose it is

test("what somebody else has changed since stays, and undoing that doesn't bring ours back", function()
	local world, people = start()
	succeed(world, people.owner, "speed bob 30")
	succeed(world, people.admin, "speed bob 60")
	refuse(world, people.owner, "undo", "Bob was changed by another command since, and keeps that.")
	equal(speedOf(people.bob), 60)
	succeed(world, people.admin, "undo")
	equal(speedOf(people.bob), 16, "what was before both")

	succeed(world, people.owner, "night")
	succeed(world, people.admin, "time 9")
	refuse(
		world,
		people.owner,
		"undo",
		"Somebody has changed the light, fog or gravity since, so that stays."
	)
	equal(world.game.Lighting.ClockTime, 9)
end)

test("rights are looked at again: the command, and whoever ranks as high by now", function()
	local world, people = start()
	succeed(world, people.owner, "setrole ann admin")
	succeed(world, people.owner, "undo")
	succeed(world, people.owner, "setrole ann admin")
	succeed(world, people.ann, "speed bob,dan 40")
	succeed(world, people.owner, "setrole bob admin")
	equal(
		succeed(world, people.ann, "undo"),
		"Undid ;speed for Dan. Bob doesn't rank below you, so nothing was changed for them."
	)
	equal(speedOf(people.bob), 40)

	succeed(world, people.ann, "gravity 50")
	succeed(world, people.owner, "setrole ann helper")
	refuse(world, people.ann, "undo", "You can't undo gravity, because you can't use it any more.")
	equal(world.game.Workspace.Gravity, 50)
	succeed(world, people.owner, "removerole ann")
	refuse(world, people.ann, "undo", 'There is no command "undo" you can use')
	equal(world.game.Workspace.Gravity, 50)
end)

test("nobody can undo what others did, not even with its number", function()
	local world, people = start()
	local _, id = succeed(world, people.owner, "speed bob 40")
	refuse(world, people.admin, `undo #{id}`, "can't be undone any more")
	refuse(world, people.admin, "undo", "nothing in the last 5 minutes")
	refuse(world, people.bob, `undo #{id}`, "There is no command")
	for _, text in { "#0", "#-1", "#1e3", "#99999999999999", "#nan", "# 1", "#" } do
		assert(not send(world, people.owner, `undo {text}`).Ok, text)
	end
	equal(speedOf(people.bob), 40)
	succeed(world, people.owner, `undo #{id}`)
	refuse(world, people.owner, `undo #{id}`, "undone already")
	equal(speedOf(people.bob), 16)
end)

test("two requests at once undo it once", function()
	local world, people = start()
	succeed(world, people.owner, "speed bob 30")
	local _, id = succeed(world, people.owner, "kill bob")
	world:run(1)
	local answers = {}
	local Dispatcher = server(world, "Dispatcher")
	for _ = 1, 5 do
		world.scheduler:spawn(world.server, function()
			table.insert(answers, Dispatcher.Execute(people.owner, `undo #{id}`)[1])
		end)
	end
	world:run(3)
	local worked = 0
	for _, answer in answers do
		worked += if answer.Ok then 1 else 0
	end
	equal(worked, 1, "answers that worked")
	equal(#answers, 5)
	equal(speedOf(people.bob), 30, "the speed from before is on the new body")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- what can't

test("a command that can't be put back says so once and has no button", function()
	local world, people = start()
	succeed(world, people.owner, "speed ann 40")
	local _, id = succeed(world, people.owner, "kick dan")
	equal(id, nil)
	local answer = send(world, people.owner, "undo")
	assert(not answer.Ok)
	equal(
		answer.Message,
		";kick can't be undone. They can join again by themselves. Undo again for ;speed before it."
	)
	equal(speedOf(people.ann), 40)
	succeed(world, people.owner, "undo")
	equal(speedOf(people.ann), 16)

	_, id = succeed(world, people.owner, "speed ann 40 && announce Hello")
	assert(id)
	contains(succeed(world, people.owner, "undo"), "Undid ;speed for Ann. ;announce can't be undone.")
	_, id = succeed(world, people.owner, "ping")
	equal(id, nil)
	_, id = succeed(world, people.bob, "theme paper")
	equal(id, nil, "a button for somebody who can't use undo")
end)

test("a ban by mistake is lifted the usual way, unless somebody else has banned them since", function()
	local world, people = start()
	succeed(world, people.owner, "ban Offline 7d Cheating")
	contains(succeed(world, people.owner, "undo"), "They have to join again by themselves.")
	contains(succeed(world, people.owner, "baninfo Offline"), "")
	local Moderation = server(world, "Services", "Moderation")
	local function banned()
		local _, record = world:await(Moderation.GetRecord, 50)
		return record.Ban ~= nil
	end
	assert(not banned(), "still banned")
	succeed(world, people.admin, "ban Offline 7d Cheating")
	world:run(2)
	succeed(world, people.owner, "ban Offline 30d Worse")
	refuse(world, people.admin, "undo", "Somebody else has banned them since, so that stays.")
	contains(
		succeed(world, people.owner, "undo"),
		"They were banned already, and are again as they were before."
	)
	local _, record = world:await(Moderation.GetRecord, 50)
	equal(record.Ban.By, 2)
	equal(record.Ban.Reason, "Cheating")
	assert(record.Ban.Expires < os.time() + 8 * 86400, "still the longer one")
	assert(banned())
end)

--------------------------------------------------------------------------------------------- others meanwhile

test("what others do while a command is still loading stays", function()
	local world, people = start()
	succeed(world, people.owner, "musicvolume 50")
	local isDone = false
	world.scheduler:spawn(world.server, function()
		server(world, "Dispatcher").Execute(people.owner, "music 1838")
		isDone = true
	end)
	succeed(world, people.admin, "musicvolume 20")
	world:run(12)
	assert(isDone)
	succeed(world, people.owner, "undo")
	succeed(world, people.owner, "music 1838")
	local volume
	for _, sound in world.game:GetService("SoundService"):GetChildren() do
		volume = sound:IsA("Sound") and sound.Volume or volume
	end
	assert(math.abs(volume - 0.2) < 0.01, `the volume of somebody else is gone: {volume}`)
end)

test("undoing goto only takes oneself back", function()
	local world, people = start()
	succeed(world, people.admin, "goto ann")
	people.ann.Character.Humanoid.Health = 0
	world:run(0.5)
	equal(succeed(world, people.admin, "undo"), "Undid ;goto.")
	equal(people.ann.Character.Humanoid.Health, 0, "health of whoever was visited and died later")
	assert(isNear(people.admin, 40, 0))
end)

test("whoever ranks as high by now is safe after leaving too", function()
	local world, people = start()
	succeed(world, people.admin, "mute dan 1h")
	world:run(1)
	world:removePlayer(people.dan)
	world:run(1)
	succeed(world, people.admin, "unmute Dan")
	succeed(world, people.owner, "setrole Dan admin")
	refuse(world, people.admin, "undo", "not below your role")
	local _, record = world:await(server(world, "Services", "Moderation").GetRecord, 12)
	equal(record.Mute, nil)
end)

test("nobody gets out of a cell or a game by it", function()
	local world, people = start()
	succeed(world, people.owner, "noclip bob")
	succeed(world, people.owner, "clip bob")
	succeed(world, people.admin, "jail bob")
	refuse(world, people.owner, "undo", "Bob is in jail or in a game, and stays there.")
	assert(not server(world, "Effects").Has(people.bob, "Noclip"), "walks through the walls of the cell")
	succeed(world, people.admin, "unjail bob")

	succeed(world, people.owner, "bring bob")
	succeed(world, people.owner, "tag bob,dan,ann,me 3 classic now")
	world:run(25)
	assert(server(world, "Effects").Has(people.bob, "Game"))
	local at = root(people.bob).Position
	refuse(world, people.owner, "undo 2", "stays there")
	assert(isNear(people.bob, at.X, at.Z), "pulled out of the game")
end)

test("what a game or a show gave somebody doesn't come back after that", function()
	local world, people = start()
	succeed(world, people.owner, "tag bob,dan,ann,me 3 classic now")
	world:run(25)
	local Effects = server(world, "Effects")
	local fast
	for _, player in people do
		fast = if Effects.Has(player, "Speed") then player else fast
	end
	assert(fast, "nobody is it")
	succeed(world, people.owner, `speed {fast.Name} 50`)
	succeed(world, people.owner, "stopgame")
	world:run(2)
	succeed(world, people.owner, "undo 2")
	assert(not Effects.Has(fast, "Speed"), "fast without a game")
	equal(speedOf(fast), 16)

	succeed(world, people.owner, "dizzy bob 5")
	succeed(world, people.owner, "dizzy bob 20")
	succeed(world, people.owner, "undo")
	assert(not Effects.Has(people.bob, "Dizzy"), "still dizzy")
end)

test("a show answers only for whom it has reached", function()
	local world, people = start()
	succeed(world, people.owner, "tornado e1")
	world:run(1)
	people.bob.Character.Humanoid.Health = 0
	world:run(0.5)
	succeed(world, people.owner, "undo")
	equal(people.bob.Character.Humanoid.Health, 0, "health of whoever died of something else")

	-- What it did to their health comes back, but nobody who only stumbled is dragged back.
	local Harm = server(world, "Services", "Harm")
	succeed(world, people.owner, "earthquake")
	world:run(1)
	Harm.Hurt(people.dan, people.dan.Character.Humanoid, 30)
	root(people.dan).CFrame = CFrame.new(300, 3, 0)
	succeed(world, people.owner, "undo")
	equal(people.dan.Character.Humanoid.Health, 100)
	assert(isNear(people.dan, 300, 0), "dragged back from where they walked to")
end)

test("whoever was brought back by the anti-cheat or moved by the game stays there", function()
	local world, people = start()
	local Characters = server(world, "Characters")
	succeed(world, people.owner, "tornado e1")
	world:run(0.5)
	root(people.dan).CFrame = CFrame.new(900, 3, 900)
	Characters.Teleport(people.dan, CFrame.new(140, 3, 0), "kept")
	succeed(world, people.owner, "undo")
	assert(isNear(people.dan, 140, 0), "back to where they had cheated to")

	succeed(world, people.owner, "bring dan")
	Characters.Teleport(people.dan, CFrame.new(-300, 3, 0), "other")
	refuse(world, people.owner, "undo", "Dan was moved by something else since, and stays there.")
	assert(isNear(people.dan, -300, 0))
end)

test("what the game itself has set since stays", function()
	local world, people = start()
	local Lighting = world.game.Lighting
	succeed(world, people.owner, "brightness 1")
	succeed(world, people.owner, "brightness 5")
	Lighting.Brightness = 3
	refuse(world, people.owner, "undo", "The game has changed some of it by itself since, and that stays.")
	equal(Lighting.Brightness, 3)
end)

test("whoever was kicked for a warning has to come back by themselves, and the answer says so", function()
	local world, people = start({
		configure = function(config)
			config.Moderation.WarningsBeforeKick = 1
		end,
	})
	succeed(world, people.owner, "warn bob Spam")
	world:run(1)
	contains(succeed(world, people.owner, "undo"), "has to join again by themselves.")
	local _, record = world:await(server(world, "Services", "Moderation").GetRecord, 10)
	equal(#record.Warnings, 0)
end)

--------------------------------------------------------------------------------------------- how long

test("only so much is kept, for some minutes, and until they leave", function()
	local world, people = start()
	local Undo = server(world, "Services", "Undo")
	for index = 1, 14 do
		succeed(world, people.owner, `speed all {20 + index}`)
	end
	equal((Undo.Count()), 10, "steps of one person")
	contains(succeed(world, people.owner, "undo 10"), "Undid")
	equal(speedOf(people.bob), 24, "the four before them are out of reach")
	refuse(world, people.owner, "undo", "nothing in the last 5 minutes")

	local _, id = succeed(world, people.owner, "speed bob 90")
	world:run(305)
	refuse(world, people.owner, `undo #{id}`, "can't be undone any more")
	equal((Undo.Count()), 0, "steps after five minutes")

	succeed(world, people.admin, "give bob,ann sword")
	succeed(world, people.admin, "removetools bob,ann")
	world:removePlayer(people.bob)
	world:run(0.5)
	local _, changes = Undo.Count()
	assert(changes >= 1 and changes <= 3, `{changes} changes, though Bob has left`)
	world:removePlayer(people.admin)
	world:run(0.5)
	local steps, rest = Undo.Count()
	equal(steps, 0, "steps of somebody who left")
	equal(rest, 0)
	world:assertNoErrors()
end)

test("the newest can always be undone, and players without a role push nothing out", function()
	local world, people = start()
	local staff = { people.owner, people.admin }
	for index = 1, 7 do
		local player = world:addPlayer({ Name = `Staff{index}`, UserId = 100 + index })
		world:run(0.2)
		succeed(world, people.owner, `setrole Staff{index} admin`)
		table.insert(staff, player)
	end
	for round = 1, 8 do
		for index, player in staff do
			local _, id = succeed(world, player, `gravity {round * 10 + index}`)
			assert(id, `no button in round {round} for number {index}`)
		end
	end
	local steps = server(world, "Services", "Undo").Count()
	assert(steps <= 60, `{steps} steps`)

	succeed(world, people.owner, "speed ann 50")
	for index = 1, 80 do
		succeed(world, people.bob, if index % 2 == 0 then "theme paper" else "theme terminal")
	end
	equal(succeed(world, people.owner, "undo"), "Undid ;speed for Ann.")
end)

test("it doesn't touch a respawned body with what the old one had", function()
	local world, people = start()
	succeed(world, people.owner, "damage bob 40")
	respawn(world, people.bob)
	world:run(0.5)
	people.bob.Character.Humanoid.Health = 20
	local answer = send(world, people.owner, "undo")
	assert(not answer.Ok, answer.Message)
	contains(answer.Message, "Bob has respawned since.")
	equal(people.bob.Character.Humanoid.Health, 20)
end)

--------------------------------------------------------------------------------------------- the log and events

test("the log has a button for one's own commands and says what was undone", function()
	local world, people = start()
	succeed(world, people.owner, "speed bob 40")
	succeed(world, people.owner, "ping")
	local function entry(reader, text)
		for _, item in query(world, reader, "logs").Entries do
			if item.Text == text then
				return item
			end
		end
		return nil
	end
	local id = entry(people.owner, "speed bob 40").Undo
	equal(type(id), "number")
	equal(entry(people.owner, "ping").Undo, nil)
	equal(entry(people.admin, "speed bob 40").Undo, nil, "for others")
	succeed(world, people.owner, `undo #{id}`)
	equal(entry(people.owner, "speed bob 40").Undo, true)
	equal(entry(people.owner, `undo #{id}`).Note, "Undid ;speed")
end)

test("chat offers the button too, but not to somebody without undo", function()
	local world, people = start()
	world:chat(people.owner, ";speed bob 40")
	world:run(1)
	local function toast(player)
		for index = #world.traffic, 1, -1 do
			local sent = world.traffic[index]
			if sent.direction == "client" and sent.player == player.Name and sent.arguments[1] == "toast" then
				return sent.arguments[2]
			end
		end
		return nil
	end
	assert(toast(people.owner) and toast(people.owner).Undo, "no button after a command in chat")
	succeed(world, people.owner, `undo #{toast(people.owner).Undo}`)
	equal(speedOf(people.bob), 16)
end)

test("what an event did can be undone in the log by whoever saved it, but not by accident", function()
	local world, people = start()
	succeed(world, people.owner, 'saveevent new 0 dark "every 5" no night && speed all 50')
	world:run(310)
	equal(world.game.Lighting.ClockTime, 0, "the time after the event")
	refuse(world, people.owner, "undo 1", "")
	local found = nil
	for _, item in query(world, people.owner, "logs").Entries do
		found = found or (if type(item.Undo) == "number" then item.Undo else nil)
	end
	assert(found, "no button in the log")
	contains(succeed(world, people.owner, `undo #{found}`), "Undid the event dark")
	equal(world.game.Lighting.ClockTime, 14)
	equal(speedOf(people.bob), 16)
	world:assertNoErrors()
end)

test("a failed command still has its half put back, and a command that did nothing has no button", function()
	local world, people = start()
	succeed(world, people.owner, "fire bob")
	local answer = send(world, people.owner, "speed bob 40 && kick nobodyhere")
	assert(not answer.Ok)
	succeed(world, people.owner, "undo")
	equal(speedOf(people.bob), 16)
	succeed(world, people.owner, "unfire bob")
	local result = send(world, people.owner, "unfire bob")
	equal(result.Undo, nil)
end)

Harness.finish()
