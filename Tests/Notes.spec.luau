--[[
	Private notes of staff about players: who reads and changes them, that nobody else learns of them, the notice when
	somebody with a pinned one joins, and the section in the panel.
]]
local Harness = require("./Harness")
local Servers = require("./Fixtures/Servers")

local test = Harness.test

local OWNER, ADMIN, SECOND, HELPER, BOB = 1, 7, 8, 4, 30
local STORE = "Keystone_v1/global"

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

--- Olga owns the game, Adam and Amy are admins, Helga is a helper. Bob and Cleo are players.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		datastores = options.datastores,
		users = { { Name = "Gone", UserId = 500 } },
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN, SECOND }
				elseif role.Id == "helper" then
					role.Members.Users = { HELPER }
				end
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	local people = {}
	local function join(name, id)
		people[name] = world:addPlayer({ Name = name, UserId = id })
		return people[name]
	end
	join("Olga", OWNER)
	join("Adam", ADMIN)
	join("Helga", HELPER)
	join("Cleo", 101)
	if options.bob ~= false then
		join("Bob", BOB)
	end
	world:run(1)
	return world, people, join
end

local function send(world, player, kind, payload)
	world:run(1)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

local function run(world, player, line)
	local results = send(world, player, "run", line).Results
	local result = results[#results]
	return result.Ok, result.Message or "", result
end

local function succeed(world, player, line)
	local ok, message, result = run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return message, result
end

local function refuse(world, player, line, part)
	local ok, message = run(world, player, line)
	assert(not ok, `"{line}" worked: {message}`)
	has(message, part)
	return message
end

local function read(world, player, userId)
	return send(world, player, "query", { Name = "notes", Params = { UserId = userId } })
end

--- The texts that somebody sees, in their order.
local function texts(world, player, userId)
	local list = {}
	for _, note in (read(world, player, userId).Data or { Notes = {} }).Notes do
		table.insert(list, note.Text)
	end
	return table.concat(list, " | ")
end

local function flatten(value, into)
	into = into or {}
	if type(value) == "table" then
		for key, inner in value do
			flatten(key, into)
			flatten(inner, into)
		end
	else
		table.insert(into, tostring(value))
	end
	return into
end

--- Everything that the server sent to somebody since a moment, as text.
local function sentTo(world, player, from)
	local all = {}
	for index = from or 1, #world.traffic do
		local entry = world.traffic[index]
		if entry.direction == "client" and entry.player == player.Name then
			table.insert(all, table.concat(flatten(entry.arguments), "\n"))
		end
	end
	return table.concat(all, "\n")
end

--- The notices about pinned notes that somebody got since a moment.
local function notices(world, player, from)
	local found = {}
	for index = from or 1, #world.traffic do
		local entry = world.traffic[index]
		if
			entry.direction == "client"
			and entry.player == player.Name
			and entry.arguments[1] == "toast"
			and entry.arguments[2].IsNote
		then
			table.insert(found, entry.arguments[2])
		end
	end
	return found
end

test("staff write, read, pin and remove notes, with who wrote them and when", function()
	local world, people = start()
	has(succeed(world, people.Helga, "note bob Said   sorry\nfor the noise"), "Saved note 1 about Bob")
	succeed(world, people.Adam, "note bob Trades fair")
	local notes = read(world, people.Helga, BOB).Data.Notes
	expect(#notes, 2, "how many notes there are")
	expect(notes[1].Text, "Trades fair", "the newest")
	expect(notes[2].Text, "Said sorry for the noise", "the first one")
	expect(notes[2].ByName, "Helga", "who wrote it")
	assert(notes[2].At > 1767225600 and notes[2].CanChange and not notes[1].CanChange)
	-- A helper can't touch that of an admin. An admin can touch theirs.
	refuse(world, people.Helga, "unnote bob 2", "higher role")
	refuse(world, people.Helga, "pinnote bob 2", "higher role")
	succeed(world, people.Adam, "pinnote bob 1")
	refuse(world, people.Adam, "pinnote bob 1", "pinned already")
	expect(texts(world, people.Helga, BOB), "Said sorry for the noise | Trades fair", "the order")
	succeed(world, people.Adam, "unpinnote bob 1")
	succeed(world, people.Adam, "unnote bob 1")
	refuse(world, people.Adam, "unnote bob 1", "no note 1")
	-- Numbers aren't used again.
	has(succeed(world, people.Adam, "note bob Back again"), "note 3")
	-- For somebody who isn't here as well.
	succeed(world, people.Adam, "note Gone Left while we talked")
	expect(texts(world, people.Adam, 500), "Left while we talked", "the note about somebody who is gone")
	world:assertNoErrors()
end)

test("without a number the newest one is meant that it can be done with", function()
	local world, people = start()
	refuse(world, people.Helga, "unnote bob", "no notes")
	for _, name in { "One", "Two", "Three" } do
		succeed(world, people.Helga, `note bob {name}`)
	end
	succeed(world, people.Helga, "pinnote bob")
	succeed(world, people.Helga, "pinnote bob")
	expect(texts(world, people.Helga, BOB), "Three | Two | One", "what is pinned first")
	has(succeed(world, people.Helga, "unpinnote bob"), "Note 3")
	has(succeed(world, people.Helga, "unpinnote bob"), "Note 2")
	refuse(world, people.Helga, "unpinnote bob", "is pinned")
	has(succeed(world, people.Helga, "unnote bob"), "note 3")
	-- One that they can't see is never the one that is meant.
	succeed(world, people.Olga, "setrole bob helper")
	succeed(world, people.Olga, "note bob Secret")
	succeed(world, people.Olga, "removerole bob")
	has(succeed(world, people.Helga, "unnote bob"), "note 2")
	world:assertNoErrors()
end)

test("only staff above somebody see notes about them, whoever asks however", function()
	local world, people, join = start()
	local amy = join("Amy", SECOND)
	world:run(1)
	succeed(world, people.Olga, "note amy Shares her account")
	succeed(world, people.Olga, "note helga Too strict lately")
	local before = #world.traffic
	-- Herself, somebody of the same role, a lower role and a player.
	for _, player in { amy, people.Adam, people.Helga, people.Cleo } do
		local answer = read(world, player, SECOND)
		assert(
			not answer.Data or (answer.Data.IsClosed and #answer.Data.Notes == 0),
			`{player.Name} got an answer`
		)
		assert(not run(world, player, "notes amy"), `{player.Name} could list them`)
		assert(not run(world, player, "note amy x"), `{player.Name} could write one`)
		assert(not run(world, player, "unnote amy 1"), `{player.Name} could remove one`)
		assert(not run(world, player, "pinnote amy 1"), `{player.Name} could pin one`)
		assert(not string.find(sentTo(world, player, before), "account", 1, true), `{player.Name} was told`)
	end
	-- The answer is the same when there are none, so it says nothing.
	local some, none = read(world, people.Helga, SECOND).Data, read(world, people.Helga, OWNER).Data
	expect(some.IsClosed, none.IsClosed, "whether it is closed")
	expect(some.Problem, none.Problem, "what it says")
	expect(#read(world, people.Adam, HELPER).Data.Notes, 1, "what an admin sees about a helper")
	expect(read(world, people.Helga, HELPER).Data.IsClosed, true, "whether she sees her own")
	world:assertNoErrors()
end)

test("notes about staff don't turn up for lower staff when the person loses the role", function()
	local world, people, join = start()
	local dora = join("Dora", 60)
	world:run(1)
	succeed(world, people.Olga, "setrole dora admin")
	succeed(world, people.Olga, "note dora Warned about her bans")
	succeed(world, people.Olga, "pinnote dora 1")
	succeed(world, people.Olga, "removerole dora")
	world:run(1)
	expect(texts(world, people.Helga, dora.UserId), "", "what a helper sees")
	expect(texts(world, people.Adam, dora.UserId), "", "what an admin sees, the same role as hers then")
	expect(texts(world, people.Olga, dora.UserId), "Warned about her bans", "what the owner sees")
	refuse(world, people.Adam, "unnote dora 1", "no note 1")
	-- Nor from the notice when she joins again.
	world:removePlayer(dora)
	world:run(1)
	local from = #world.traffic
	join("Dora", 60)
	world:run(12)
	expect(#notices(world, people.Olga, from), 1, "how often the owner is told")
	expect(
		#notices(world, people.Adam, from) + #notices(world, people.Helga, from),
		0,
		"how often others are"
	)
	world:assertNoErrors()
end)

test("whoever a note is about, and players, never learn of it", function()
	local world, people = start()
	local from = #world.traffic
	world:chat(people.Helga, ";note bob Quokka lies about lag")
	world:run(2)
	succeed(world, people.Helga, "pinnote bob 1")
	succeed(world, people.Olga, "setrole bob admin")
	-- As an admin he can read the command log, and undoing isn't mentioned with what it undid.
	succeed(world, people.Olga, "note cleo Quokka again")
	succeed(world, people.Olga, "undo")
	local logs = send(world, people.Bob, "query", { Name = "logs", Params = { Name = "commands" } })
	local all = table.concat(flatten(logs), "\n")
	has(all, "setrole bob admin")
	for _, words in { "note bob", "note cleo", "pinnote", ";note", "Quokka" } do
		assert(not string.find(all, words, 1, true), `the log says "{words}"`)
	end
	for _, player in { people.Bob, people.Cleo } do
		local sent = sentTo(world, player, from)
		assert(not string.find(sent, "Quokka", 1, true), `{player.Name} got the text`)
	end
	-- Those who may see it got it only when they asked or were told.
	expect(texts(world, people.Helga, BOB), "", "what the helper sees now that he is above her")
	world:assertNoErrors()
end)

test("the text is filtered before it is saved, and one that can't be isn't saved", function()
	local world, people = start()
	succeed(world, people.Helga, "note bob He says badword all day")
	expect(texts(world, people.Helga, BOB), "He says ####### all day", "the text")
	assert(
		not string.find(table.concat(flatten(world.datastores[STORE]), "\n"), "badword", 1, true),
		"it was saved"
	)
	world.failing["TextService.FilterStringAsync"] = true
	refuse(world, people.Helga, "note bob Something else", "Nothing was saved")
	expect(#read(world, people.Helga, BOB).Data.Notes, 1, "how many were saved")
	-- What was saved isn't shown without the filter, either.
	local later, others = start({ datastores = world.datastores })
	later.failing["TextService.FilterStringAsync"] = true
	local shown = texts(later, others.Helga, BOB)
	assert(shown ~= "" and not string.find(shown, "all day", 1, true), `it shows "{shown}"`)
end)

test("there is a limit for the length, for each player and for pinned ones", function()
	local world, people = start()
	refuse(world, people.Helga, `note bob {string.rep("a", 301)}`, "300")
	refuse(world, people.Helga, "note bob", "")
	for index = 1, 20 do
		succeed(world, people.Helga, `note bob Number {index}`)
	end
	refuse(world, people.Helga, "note bob One more", "Remove one")
	for index = 1, 3 do
		succeed(world, people.Helga, `pinnote bob {index}`)
	end
	refuse(world, people.Helga, "pinnote bob 4", "Unpin one")
	succeed(world, people.Helga, "unnote bob 20")
	succeed(world, people.Helga, "note bob One more")
	world:assertNoErrors()
end)

test("what a device sends has to be a user ID", function()
	local world, people = start()
	for _, value in { 0 / 0, math.huge, 1.5, "30", 2 ^ 60, true } do
		local data = read(world, people.Helga, value).Data
		assert(not data or data.Problem, `{tostring(value)} was taken`)
	end
	local data = send(world, people.Helga, "query", { Name = "notes" }).Data
	assert(not data or data.Problem, "nothing at all was taken")
	expect(read(world, people.Cleo, BOB).Data, nil, "what a player gets")
	world:assertNoErrors()
end)

test("undo takes a note back, and puts a removed one back as it was", function()
	local world, people = start()
	succeed(world, people.Helga, "note bob First")
	succeed(world, people.Helga, "note bob Second")
	succeed(world, people.Helga, "undo")
	expect(texts(world, people.Helga, BOB), "First", "what is left")
	succeed(world, people.Helga, "pinnote bob 1")
	succeed(world, people.Helga, "unnote bob 1")
	succeed(world, people.Helga, "undo")
	local note = read(world, people.Helga, BOB).Data.Notes[1]
	assert(note.Text == "First" and note.Pinned and note.Number == 1 and note.ByName == "Helga")
	succeed(world, people.Helga, "undo")
	expect(read(world, people.Helga, BOB).Data.Notes[1].Pinned, false, "whether it is pinned")
	world:assertNoErrors()
end)

test("staff are told what is pinned when somebody joins, and when they come themselves", function()
	local world, people, join = start({ bob = false })
	world:addUser({ Name = "Bob", UserId = BOB })
	succeed(world, people.Helga, "note Bob Plain one")
	succeed(world, people.Helga, "note Bob Takes flags and runs")
	succeed(world, people.Helga, "pinnote Bob 2")
	world:run(10)
	local from = #world.traffic
	local bob = join("Bob", BOB)
	world:run(3)
	for _, player in { people.Olga, people.Adam, people.Helga } do
		local told = notices(world, player, from)
		expect(#told, 1, `how often {player.Name} was told`)
		has(told[1].Title, "Pinned note about Bob")
		expect(told[1].Text, "Takes flags and runs", "the notice")
		expect(told[1].UserId, BOB, "whom it is about")
	end
	expect(#notices(world, people.Cleo, from) + #notices(world, bob, from), 0, "how often players are told")
	-- Whoever comes later hears of all of them once.
	from = #world.traffic
	local amy = join("Amy", SECOND)
	world:run(12)
	expect(#notices(world, amy, from), 1, "how often somebody who comes is told")
	expect(#notices(world, people.Olga, from), 0, "how often the others are told again")
	-- A name that isn't pinned any more isn't told.
	succeed(world, people.Helga, "unpinnote bob 2")
	world:removePlayer(amy)
	world:run(1)
	from = #world.traffic
	amy = join("Amy", SECOND)
	world:run(12)
	expect(#notices(world, amy, from), 0, "how often about what isn't pinned")
	world:assertNoErrors()
end)

test("the setting turns the notice off", function()
	local world, people, join = start({
		bob = false,
		configure = function(config)
			config.Moderation.NotesOnJoin = false
		end,
	})
	world:addUser({ Name = "Bob", UserId = BOB })
	succeed(world, people.Helga, "note Bob Takes flags")
	succeed(world, people.Helga, "pinnote Bob 1")
	world:run(10)
	local from = #world.traffic
	join("Bob", BOB)
	world:run(10)
	expect(#notices(world, people.Helga, from), 0, "how often staff are told")
	world:assertNoErrors()
end)

test("whoever leaves while they are looked up breaks nothing", function()
	local world, people, join = start({ bob = false })
	world:addUser({ Name = "Bob", UserId = BOB })
	succeed(world, people.Helga, "note Bob Takes flags")
	succeed(world, people.Helga, "pinnote Bob 1")
	world:run(10)
	local from = #world.traffic
	for _ = 1, 3 do
		world:removePlayer(join("Bob", BOB))
	end
	join("Bob", BOB)
	world:run(5)
	expect(#notices(world, people.Helga, from), 1, "how often staff are told")
	world:assertNoErrors()
end)

test("every server has them, and two that write at once lose nothing", function()
	local all, here, there = Servers.start({}, { Helga = HELPER, Bob = BOB }, { Adam = ADMIN })
	Servers.succeed(all, here, here.people.Helga, "note bob From here")
	Servers.succeed(all, there, there.people.Adam, "note Bob From there")
	local answer =
		Servers.send(all, here, here.people.Helga, "query", { Name = "notes", Params = { UserId = BOB } })
	expect(#answer.Data.Notes, 2, "how many there are")
	assert(answer.Data.Notes[1].Number == 2 and answer.Data.Notes[2].Number == 1)
	here.world:assertNoErrors()
	there.world:assertNoErrors()
end)

test("a failing data store is said, and nothing is invented", function()
	local world, people = start()
	succeed(world, people.Helga, "note bob First")
	world.failDataStores = true
	refuse(world, people.Helga, "note bob Second", "could not be saved")
	refuse(world, people.Helga, "notes bob", "could not be loaded")
	local data = read(world, people.Helga, BOB).Data
	assert(data.Problem and not data.IsClosed and #data.Notes == 0)
	world.failDataStores = false
	expect(texts(world, people.Helga, BOB), "First", "what there is")
	world:assertNoErrors({ allowWarnings = true })
end)

test("eraseuser takes the notes about somebody, and they aren't told of any more", function()
	local world, people = start()
	succeed(world, people.Helga, "note bob Takes flags")
	succeed(world, people.Helga, "pinnote bob 1")
	assert(world.datastores[STORE][`notes/{BOB}`])
	succeed(world, people.Olga, "eraseuser 30")
	expect(world.datastores[STORE][`notes/{BOB}`], nil, "what is saved")
	expect(texts(world, people.Helga, BOB), "", "what staff see")
	local from = #world.traffic
	local amy = world:addPlayer({ Name = "Amy", UserId = SECOND })
	world:run(12)
	expect(#notices(world, amy, from), 0, "how often somebody is told")
	world:assertNoErrors()
end)

test("a typo in the name of the command doesn't put a note into a log", function()
	local world, people = start()
	for _, line in { "nte adam Quokka cheats", "notee adam Quokka cheats", "noteadam Quokka cheats" } do
		assert(not run(world, people.Olga, line), `"{line}" worked`)
		world:chat(people.Olga, `;{line}`)
	end
	-- What has nothing to do with notes is there as it was.
	run(world, people.Olga, "banana split")
	world:run(1)
	local all = ""
	for _, kind in { "commands", "chat" } do
		local logs =
			send(world, people.Adam, "query", { Name = "logs", Params = { Kind = kind, Name = kind } })
		all ..= table.concat(flatten(logs), "\n")
	end
	has(all, "banana split")
	has(all, "nte")
	assert(not string.find(all, "Quokka", 1, true), "a log has the note")
	world:assertNoErrors()
end)

test("undoing doesn't bring back a note that somebody removed or that was erased", function()
	local world, people = start()
	succeed(world, people.Helga, "note bob Quokka")
	succeed(world, people.Adam, "pinnote bob")
	succeed(world, people.Helga, "unnote bob")
	run(world, people.Adam, "undo")
	expect(texts(world, people.Olga, BOB), "", "what there is after undoing the pin")
	-- The same for a request to be forgotten, for all that is saved about somebody.
	succeed(world, people.Olga, "note bob Quokka")
	succeed(world, people.Olga, "unnote bob")
	succeed(world, people.Olga, "warn bob Quokka")
	succeed(world, people.Olga, "unwarn bob")
	succeed(world, people.Olga, "eraseuser 30")
	for _ = 1, 4 do
		-- Each of them, since one more would take back what the last one brought.
		run(world, people.Olga, "undo")
		local saved = table.concat(flatten(world.datastores[STORE]), "\n")
		assert(not string.find(saved, "Quokka", 1, true), "it is saved again")
	end
	world:assertNoErrors()
end)

test("what is unpinned or erased in another server isn't told of any more, nor brought back there", function()
	local all, here, there = Servers.start(
		{},
		{ Olga = OWNER },
		{ Helga = HELPER, Bob = BOB, Cleo = 101, Dan = 102 }
	)
	for _, name in { "dan", "bob", "cleo" } do
		Servers.succeed(all, there, there.people.Helga, `note {name} Quokka {name}`)
		Servers.succeed(all, there, there.people.Helga, `pinnote {name}`)
	end
	Servers.succeed(all, there, there.people.Helga, "unnote cleo")
	Servers.succeed(all, here, here.people.Olga, "unpinnote Bob")
	Servers.succeed(all, here, here.people.Olga, "eraseuser 101")
	all.run(2)
	local from = #there.world.traffic
	local amy = there.world:addPlayer({ Name = "Amy", UserId = SECOND })
	all.run(12)
	local told = notices(there.world, amy, from)
	expect(#told, 1, "how often somebody who comes is told")
	expect(told[1].Text, "Quokka dan", "what they are told")
	Servers.send(all, there, there.people.Helga, "run", "undo")
	expect(here.world.datastores[STORE]["notes/101"], nil, "what is saved about somebody erased")
	here.world:assertNoErrors()
	there.world:assertNoErrors()
end)

test("a player who comes and goes all the time doesn't cover the screens of staff", function()
	local world, people, join = start({ bob = false })
	world:addUser({ Name = "Bob", UserId = BOB })
	succeed(world, people.Helga, "note Bob Takes flags")
	succeed(world, people.Helga, "pinnote Bob")
	world:run(10)
	local from = #world.traffic
	for _ = 1, 10 do
		local bob = join("Bob", BOB)
		world:run(3)
		world:removePlayer(bob)
		world:run(1)
	end
	expect(#notices(world, people.Helga, from), 1, "how often staff are told")
	world:run(300)
	join("Bob", BOB)
	world:run(3)
	expect(#notices(world, people.Helga, from), 2, "how often with some minutes between")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the device

local function find(root, name)
	for _, object in root:GetDescendants() do
		if object.Name == name then
			return object
		end
	end
	return nil
end

--- Opens the page of a player in the panel.
local function openPerson(world, client, userId)
	client:run(function()
		local Stores = world.game.ReplicatedStorage.Keystone.Client.Stores
		client:require(Stores.Windows).OpenPanel({ Page = "players" })
		client:require(Stores.Panel).ShowPerson(userId)
	end)
	world:run(2)
end

test("the page of a player has the notes about them, and a field for another", function()
	local world, people = start()
	succeed(world, people.Adam, "note bob From an admin")
	local client = world:bootClient(people.Helga)
	world:run(2)
	openPerson(world, client, BOB)
	local section = find(client:gui().KeystonePanel, "Notes from staff")
	assert(section and section.Visible, "there is no section")
	assert(find(section, "Note"), "there is no note")
	assert(not find(find(section, "Note"), "Remove"), "a helper is offered to remove that of an admin")
	client:run(function()
		client
			:require(world.game.ReplicatedStorage.Keystone.Features.Notes.Client.Stores.Notes)
			.Draft(BOB)
			:set('Says "stop" && fly')
	end)
	world:run(0.2)
	client:click(find(section, "Save note"), { force = true })
	world:run(3)
	expect(texts(world, people.Adam, BOB), 'Says "stop" && fly | From an admin', "what was saved")
	local count = 0
	for _, object in section:GetChildren() do
		count += if object.Name == "Note" then 1 else 0
	end
	expect(count, 2, "how many are shown")
	client:click(find(section, "Remove"), { force = true })
	world:run(3)
	expect(texts(world, people.Adam, BOB), "From an admin", "what is left")
	-- Nothing about somebody above her, and no word about why.
	openPerson(world, client, OWNER)
	section = find(client:gui().KeystonePanel, "Notes from staff")
	assert(not section or not section.Visible, "there is a section about the owner")
	world:assertNoErrors()
end)

test("the notice leads to the notes", function()
	local world, people, join = start({ bob = false })
	world:addUser({ Name = "Bob", UserId = BOB })
	succeed(world, people.Helga, "note Bob Takes flags")
	succeed(world, people.Helga, "pinnote Bob 1")
	local client = world:bootClient(people.Helga)
	world:run(12)
	join("Bob", BOB)
	world:run(3)
	local open
	for _, object in client:gui():GetDescendants() do
		if object:IsA("TextButton") and object.Name == "Open" and client:isVisible(object) then
			open = object
		end
	end
	assert(open, "there is no button")
	client:click(open)
	world:run(2)
	local section = find(client:gui().KeystonePanel, "Notes from staff")
	assert(section and section.Visible and find(section, "Note"), "the notes aren't there")
	world:assertNoErrors()
end)

Harness.finish()
