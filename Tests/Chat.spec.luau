-- Commands typed in chat, with every way Roblox can tell of them, and the chat log.

local Harness = require("./Harness")
local test = Harness.test
local Enum = Harness.types.Enum

local function start(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		for _, role in config.Roles do
			if role.Id == "helper" then
				role.Members.Users = { 4 }
			end
		end
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	world:bootServer()
	local ann = world:addPlayer({ Name = "Ann", UserId = 1 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	return world, ann, bob, world.game.ServerScriptService.Keystone
end

--- The newest entries of the command log, oldest first.
local function ran(world, keystone)
	local lines = {}
	for _, entry in world:require(keystone.Server.Log).Read("commands", 100) do
		table.insert(lines, 1, entry.Text)
	end
	return table.concat(lines, "|")
end

local function toasts(world, player)
	local texts = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "toast" then
			table.insert(texts, entry.arguments[2].Text)
		end
	end
	return texts
end

local function objects(world)
	local found = {}
	for _, child in world:service("TextChatService"):GetChildren() do
		if child:IsA("TextChatCommand") then
			table.insert(found, child)
		end
	end
	return found
end

local function expect(actual, wanted, what)
	assert(actual == wanted, `{what} is "{actual}", not "{wanted}"`)
end

local SETUPS = {
	["the current chat"] = {},
	["the current chat, when Chatted leaves out commands"] = { silentCommands = true },
	["platform-integrated chat"] = { platformChat = true },
	["platform-integrated chat, when Chatted leaves out commands"] = {
		platformChat = true,
		silentCommands = true,
	},
	["the old chat"] = { chatVersion = Enum.ChatVersion.LegacyChatService },
}

for name, options in SETUPS do
	test(`each command in chat runs once with {name}`, function()
		local world, ann, bob, keystone = start(table.clone(options))
		world:chat(ann, ";speed bob 30")
		world:chat(ann, ";speed bob 31")
		world:chat(ann, ";WS bob 32")
		world:run(1)
		world:chat(ann, ";freeze bob && ping")
		world:run(20)
		world:chat(ann, ";speed bob 33")
		world:run(1)
		expect(
			ran(world, keystone),
			"speed bob 30|speed bob 31|WS bob 32|freeze bob|ping|speed bob 33",
			"the log"
		)
		expect(bob.Character.Humanoid.WalkSpeed, 33, "the speed")
		-- Bob isn't told that it exists.
		world:chat(bob, ";kick ann")
		world:run(1)
		assert(#world.kicks == 0)
		expect(toasts(world, bob)[1], 'There is no command "kick" you can use.', "the answer")
		expect(#toasts(world, bob), 1, "the number of answers")
		world:assertNoErrors()
	end)
end

test("commands typed in chat are not shown to others, and the rest of the chat is", function()
	local world, ann, bob = start()
	world:chat(ann, ";speed bob 30")
	expect(#world.chatLog, 0, "the number of messages")
	world:chat(bob, "hello")
	world:chat(bob, ";) nice")
	world:chat(bob, ";-;")
	expect(#world.chatLog, 3, "the number of messages")
	world:chat(bob, ";nonsense")
	world:run(1)
	expect(toasts(world, bob)[1], 'There is no command "nonsense" you can use.', "the answer")
	expect(#toasts(world, bob), 1, "the number of answers")
	world:assertNoErrors()
end)

test("every name has one object, which says nothing about Keystone or its staff", function()
	local world, ann, _, keystone = start()
	local registry = world:require(keystone.Server.Registry)
	local function check()
		local left = {}
		for _, command in registry.GetAll() do
			for _, name in { command.Name, table.unpack(command.Aliases) } do
				left[`;{name}`] = true
			end
		end
		for _, object in objects(world) do
			expect(object.Name, "TextChatCommand", "the name of an object")
			assert(not object.AutocompleteVisible, "commands are suggested to everyone")
			assert(not object.DeliverMessage, "commands are shown to everyone")
			for _, alias in { object.PrimaryAlias, object.SecondaryAlias } do
				assert(alias == "" or left[alias], `{alias} is there twice, or for nothing`)
				left[alias] = nil
			end
		end
		assert(next(left) == nil, `{next(left)} has no object`)
	end
	check()

	-- Also those of other scripts, and names that start with a digit.
	local count = 0
	world:require(keystone.API).AddCommand({
		Name = "coins",
		Aliases = { "2coins", "money" },
		Category = "Economy",
		Description = "Counts.",
		Run = function()
			count += 1
			return nil
		end,
	})
	world:run(1)
	check()
	for _, line in { ";coins", ";2coins", ";money" } do
		world:chat(ann, line)
	end
	world:run(1)
	expect(count, 3, "how often it ran")
	world:assertNoErrors()
end)

test("without ChatCommands there are no objects and nothing runs", function()
	local world, ann, _, keystone = start({
		configure = function(config)
			config.ChatCommands = false
		end,
	})
	expect(#objects(world), 0, "the number of objects")
	world:chat(ann, ";speed bob 30")
	world:run(1)
	expect(ran(world, keystone), "", "the log")
	expect(#world.chatLog, 1, "the number of messages")
	world:assertNoErrors()
end)

test("another prefix works in chat too", function()
	local world, ann, bob = start({
		silentCommands = true,
		configure = function(config)
			config.Interface.Prefix = "!"
		end,
	})
	world:chat(ann, "!speed bob 30")
	world:chat(ann, ";speed bob 40")
	world:run(1)
	expect(bob.Character.Humanoid.WalkSpeed, 30, "the speed")
	world:assertNoErrors()
end)

local function chatLog(world, player)
	return world:invokeRemote(
		player,
		world.game.ReplicatedStorage.Keystone.Request,
		"query",
		{ Name = "logs", Params = { Kind = "chat" } }
	).Data
end

test("the chat log says so when Roblox keeps the text of chat to itself", function()
	local world, ann, bob = start({ platformChat = true })
	expect(chatLog(world, ann).NoText, nil, "NoText before anyone wrote")
	world:chat(bob, "hello")
	world:chat(ann, ";speed bob 30")
	local answer = chatLog(world, ann)
	assert(#answer.Entries == 0 and answer.NoText, "empty messages are listed")

	local client = world:bootClient(ann)
	world:run(1)
	world:chat(ann, ";chatlogs")
	world:run(2)
	local found = false
	for _, object in client:gui():GetDescendants() do
		found = found
			or object:IsA("TextLabel")
				and object.Text == "Roblox no longer tells games what people say"
				and client:isVisible(object)
	end
	assert(found, "the page doesn't explain it")
	world:assertNoErrors()
end)

test("chat is logged as long as its text arrives", function()
	local world, ann, bob = start()
	world:chat(bob, "hello badword")
	local answer = chatLog(world, ann)
	expect(answer.Entries[1].Text, "hello #######", "the entry")
	expect(answer.NoText, nil, "NoText")
	-- An author who left can't be filtered for any more, so the reader stands in.
	world:chat(bob, "bye badword")
	world:removePlayer(bob)
	expect(chatLog(world, ann).Entries[1].Text, "bye #######", "the entry of someone who left")
	world:assertNoErrors()
end)

test("helpers don't read chat unless Config.luau says so", function()
	local world = start()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	world:run(1)
	local answer = chatLog(world, hugo)
	assert(#answer.Entries == 0 and not table.find(answer.Kinds, "chat"), "a helper reads chat")
	assert(table.find(answer.Kinds, "commands") and table.find(answer.Kinds, "joins"))
	world:assertNoErrors()
end)

Harness.finish()
