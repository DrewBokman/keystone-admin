--[[
	Reports that players send about each other: who may send how many, who sees them, what everybody is told, and that
	nothing happens by itself. With the button and the form on a device, and the page for staff.
]]
local Harness = require("./Harness")

local Vector2 = Harness.types.Vector2
local test = Harness.test

local OWNER, ADMIN, HELPER, BOB = 1, 7, 4, 30

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

--- Olga owns the game, Adam is an admin and Helga a helper. Bob and everyone in names are players.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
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
	if options.staff ~= false then
		join("Olga", OWNER)
		join("Adam", ADMIN)
		join("Helga", HELPER)
	end
	join("Bob", BOB)
	for index, name in options.names or { "Cleo", "Dan" } do
		join(name, 100 + index)
	end
	world:run(1)
	return world, people, join
end

local function send(world, player, kind, payload)
	world:run(2.1)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

local function run(world, player, text)
	local response = send(world, player, "run", text)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

local function report(world, by, target, reason)
	return send(world, by, "report", { UserId = target.UserId, Reason = reason or "Cheating or exploiting" })
end

local function list(world, viewer)
	return send(world, viewer, "query", { Name = "reports", Params = {} }).Data or {}
end

--- The number of the newest open report about somebody, whoever may see it.
local function idOf(world, player)
	local viewer = world.game.Players:GetPlayerByUserId(OWNER) or world.game.Players:GetPlayerByUserId(ADMIN)
	local Reports = world:require(world.root.proxy.Features.Reports.Server.Reports)
	for _, one in Reports.List(viewer) do
		if one.UserId == player.UserId then
			return one.Id
		end
	end
	return 0
end

--- What the server sent to one player since a moment, as text.
local function sentTo(world, player, from)
	local found = {}
	for index = from or 1, #world.traffic do
		local entry = world.traffic[index]
		if entry.direction == "client" and entry.player == player.Name then
			table.insert(found, entry)
		end
	end
	return found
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

local function wasTold(world, player, words, from)
	for _, entry in sentTo(world, player, from) do
		if string.find(table.concat(flatten(entry.arguments), "\n"), words, 1, true) then
			return true
		end
	end
	return false
end

--- Something on the screen. Scripts have the same names.
local function find(root, name)
	for _, one in root:GetDescendants() do
		if one.Name == name and one:IsA("GuiObject") then
			return one
		end
	end
	return nil
end

--- Whatever can be pressed right now and says something, or with a second text a label that does.
local function pressable(client, text, label)
	for _, one in client:gui():GetDescendants() do
		if one:IsA("TextLabel") and one.Text == (text or label) and client:isVisible(one) then
			return if label then one else one:FindFirstAncestorWhichIsA("GuiButton")
		end
	end
	return error(`there is no "{text or label}"`)
end

test("a report reaches staff, and whoever sent it hears that it did", function()
	local world, people = start()
	local answer = report(world, people.Cleo, people.Bob, "flying over the map")
	assert(answer.Ok, answer.Message)
	has(answer.Message, "also to those in other servers")
	world:run(6)
	assert(wasTold(world, people.Helga, "flying over the map"), "staff weren't told")
	assert(not wasTold(world, people.Dan, "flying"), "another player was told")
	local data = list(world, people.Helga)
	expect(data.Open, 1, "how many are open")
	expect(data.Reports[1].Name, "Bob", "whom it is about")
	expect(data.Reports[1].Reasons[1].Name, "Cleo", "who said it")
	expect(data.Reports[1].Reasons[1].Text, "flying over the map", "what they said")
	expect(data.Reports[1].Points, nil, "the score, for somebody who may not see the anti-cheat")
	expect(list(world, people.Olga).Reports[1].Points, 0, "the score for the owner")
end)

test("the command works in chat for people without a role", function()
	local world, people = start()
	world:chat(people.Cleo, ";report bob he is flying")
	world:run(6)
	expect(list(world, people.Helga).Open, 1, "how many are open")
	assert(wasTold(world, people.Cleo, "Roblox's rules"), "Roblox's own reports weren't mentioned")
end)

test("many reports of one player are one, and nothing happens to them", function()
	local names = {}
	for index = 1, 30 do
		names[index] = `Mob{index}`
	end
	local world, people = start({ names = names })
	local from = #world.traffic + 1
	for _, name in names do
		assert(
			world:invokeRemote(
				people[name],
				world.game.ReplicatedStorage.Keystone.Request,
				"report",
				{ UserId = BOB, Reason = "Cheating or exploiting" }
			).Ok
		)
	end
	world:run(30)
	local data = list(world, people.Helga)
	expect(#data.Reports, 1, "how many reports there are")
	expect(data.Reports[1].Count, 30, "how many players said it")
	assert(#data.Reports[1].Reasons <= 12, "all the reasons were kept")
	local toasts = 0
	for _, entry in sentTo(world, people.Helga, from) do
		if entry.arguments[1] == "toast" then
			toasts += 1
		end
	end
	assert(toasts >= 1 and toasts <= 5, `staff got {toasts} notices for one report`)
	expect(#world.kicks, 0, "how many were kicked")
	expect(people.Bob.Character.Humanoid.WalkSpeed, 16, "how fast Bob is")
end)

test("whoever was reported never learns of it", function()
	local world, people = start({
		configure = function(config)
			-- Everyone may read what happened, and what was typed.
			for _, role in config.Roles do
				if role.Id == "helper" then
					table.insert(role.Permissions, "logs.*")
				end
			end
		end,
	})
	local from = #world.traffic + 1
	report(world, people.Cleo, people.Bob, "unmistakable words")
	report(world, people.Cleo, people.Helga, "about the helper")
	world:chat(people.Dan, ";report helga secret words")
	world:run(8)
	for _, name in { "Bob", "Dan" } do
		for _, words in { "unmistakable", "secret words", "Reports" } do
			assert(not wasTold(world, people[name], words, from), `{name} was sent "{words}"`)
		end
	end
	assert(not wasTold(world, people.Helga, "about the helper", from), "the helper was told of their own")
	assert(not wasTold(world, people.Helga, "secret words", from), "the chat log told the helper")
	expect(list(world, people.Helga).Open, 1, "how many the helper sees")
	expect(list(world, people.Adam).Open, 2, "how many the admin sees")
	local own = list(world, people.Helga).Reports
	expect(own[1].Name, "Bob", "whom the helper reads about")
	-- The answer doesn't tell that it is about staff, and a report can't be found by its number.
	expect(
		report(world, people.Dan, people.Bob, "Spam").Message,
		report(world, people.Bob, people.Adam, "Spam").Message,
		"the answer about staff"
	)
	local id = idOf(world, people.Helga)
	assert(id > 0)
	local ok, message = run(world, people.Helga, `takereport {id}`)
	assert(not ok, "the helper took a report about themselves")
	has(message, `There is no report {id}`)
end)

test("one player can only send a few, and only one about each", function()
	local world, people, join = start({ names = { "Cleo", "Dan", "Eve", "Finn", "Gus" } })
	assert(report(world, people.Cleo, people.Bob).Ok)
	local again = report(world, people.Cleo, people.Bob, "again")
	assert(not again.Ok)
	has(again.Message, "already reported")
	expect(list(world, people.Helga).Reports[1].Count, 1, "how many said it")
	assert(report(world, people.Cleo, people.Dan).Ok)
	assert(report(world, people.Cleo, people.Eve).Ok)
	local more = report(world, people.Cleo, people.Finn)
	assert(not more.Ok)
	has(more.Message, "several reports already")
	-- Coming back doesn't help.
	world:removePlayer(people.Cleo)
	world:run(1)
	local cleo = join("Cleo", people.Cleo.UserId)
	world:run(1)
	assert(not report(world, cleo, people.Finn).Ok, "joining again gave new reports")
	world:run(130)
	assert(report(world, cleo, people.Finn).Ok, "time didn't give one back")
end)

test("what isn't a proper report is refused", function()
	local world, people = start()
	assert(not report(world, people.Cleo, people.Cleo).Ok, "somebody reported themselves")
	for _, payload in
		{
			false,
			"bob",
			{},
			{ UserId = "30", Reason = "x" },
			{ UserId = 0 / 0, Reason = "x" },
			{ UserId = math.huge, Reason = "x" },
			{ UserId = 30.5, Reason = "x" },
			{ UserId = 999, Reason = "x" },
			{ UserId = BOB, Reason = {} },
			{ UserId = BOB, Reason = "" },
			{ UserId = BOB, Reason = "  \n " },
			{ UserId = BOB, Reason = string.rep("a", 5000) },
			{ UserId = BOB, Reason = string.rep("a", 400) },
			{ UserId = BOB, Reason = "\255\254" },
		}
	do
		world:run(3)
		local answer = send(world, people.Cleo, "report", payload)
		assert(answer == nil or answer.Ok ~= true, "something that isn't a report arrived")
	end
	expect(list(world, people.Helga).Open, 0, "how many arrived")
	-- None of these counted against what they may send.
	assert(report(world, people.Cleo, people.Bob, "line one\nline two").Ok)
	expect(list(world, people.Helga).Reports[1].Reasons[1].Text, "line one line two", "the text")
	world:assertNoErrors()
end)

test("own words are filtered before anybody reads them", function()
	local world, people = start()
	assert(report(world, people.Cleo, people.Bob, "he said badword to me").Ok)
	world:run(6)
	expect(list(world, people.Helga).Reports[1].Reasons[1].Text, "he said ####### to me", "the text")
	assert(not wasTold(world, people.Helga, "badword"), "staff got the text as it was")
end)

test("the answer keeps invisible staff a secret", function()
	local world, people = start({ staff = false, names = { "Cleo", "Dan" } })
	has(report(world, people.Cleo, people.Bob).Message, "also to those in other servers")
	local adam = world:addPlayer({ Name = "Adam", UserId = ADMIN })
	world:run(8)
	assert(wasTold(world, adam, "One open report"), "staff weren't told of what waited for them")
	assert(run(world, adam, "invisible me"))
	has(report(world, people.Dan, people.Bob).Message, "also to those in other servers")
	world:run(6)
	expect(list(world, adam).Reports[1].Count, 2, "how many said it")
	-- Nor do lower staff read who looks at it.
	local helga = world:addPlayer({ Name = "Helga", UserId = HELPER })
	world:run(2)
	local id = idOf(world, people.Bob)
	assert(run(world, adam, `takereport {id}`))
	expect(list(world, helga).Reports[1].Claim.Name, "Somebody", "who looks at it, for a helper")
	local ok, message = run(world, helga, `takereport {id}`)
	assert(not ok)
	has(message, "Somebody is looking at it")
	assert(run(world, adam, `closereport {id} nothing`))
	expect(list(world, helga).Reports[1].Closed.Name, "Somebody", "who closed it, for a helper")
	expect(list(world, adam).Reports[1].Closed.Name, "Adam", "who closed it, for themselves")
end)

test("staff take a report, close it with a result and open it again", function()
	local world, people = start()
	report(world, people.Cleo, people.Bob)
	local id = idOf(world, people.Bob)
	assert(run(world, people.Adam, `takereport {id}`))
	local ok, message = run(world, people.Helga, `takereport {id}`)
	assert(not ok, "two took the same")
	has(message, "Adam is looking at it")
	ok, message = run(world, people.Helga, `closereport {id} handled`)
	assert(not ok, "it was closed while somebody else had it")
	ok = run(world, people.Olga, `dropreport {id}`)
	assert(not ok, "somebody gave away what another one has")
	local from = #world.traffic + 1
	assert(run(world, people.Adam, `closereport {id} handled`))
	world:run(1)
	assert(wasTold(world, people.Cleo, "Staff looked into", from), "whoever sent it wasn't thanked")
	assert(not wasTold(world, people.Bob, "Staff looked into", from), "whoever it was about was told")
	local data = list(world, people.Adam)
	expect(data.Open, 0, "how many are open")
	expect(data.Reports[1].Closed.Outcome, "handled", "what came of it")
	assert(run(world, people.Adam, `reopenreport {id}`))
	expect(list(world, people.Adam).Open, 1, "how many are open again")
	-- A new one about the same player keeps the old one closed.
	assert(run(world, people.Helga, `closereport {id} unclear`))
	assert(report(world, people.Dan, people.Bob).Ok)
	ok, message = run(world, people.Adam, `reopenreport {id}`)
	assert(not ok)
	has(message, "newer open report")
end)

test("a report is free again when whoever took it leaves, and stays when the player does", function()
	local world, people = start()
	report(world, people.Cleo, people.Bob)
	local id = idOf(world, people.Bob)
	assert(run(world, people.Helga, `takereport {id}`))
	world:removePlayer(people.Helga)
	world:removePlayer(people.Bob)
	world:run(1)
	local data = list(world, people.Adam)
	expect(data.Reports[1].Claim, nil, "who has it")
	expect(data.Reports[1].IsHere, false, "whether Bob is here")
	assert(run(world, people.Adam, `closereport {id} nothing`))
	world:assertNoErrors()
end)

test("only staff can read or close reports", function()
	local world, people = start()
	report(world, people.Cleo, people.Bob)
	local id = idOf(world, people.Bob)
	for _, text in
		{ "reports", `takereport {id}`, `closereport {id} nothing`, `dropreport {id}`, `reopenreport {id}` }
	do
		assert(not run(world, people.Dan, text), `a player could use {text}`)
	end
	local answer = list(world, people.Dan)
	assert(answer == nil or answer.Reports == nil, "a player got the list")
	expect(list(world, people.Helga).Open, 1, "how many are open")
end)

test("the setting turns all of it off", function()
	local world, people = start({
		configure = function(config)
			config.Moderation.Reports = false
		end,
	})
	local answer = report(world, people.Cleo, people.Bob)
	assert(answer == nil or not answer.Ok, "a report was taken")
	assert(not run(world, people.Cleo, "report bob flying"), "the command worked")
	assert(not run(world, people.Helga, "reports"), "the list opened")
	local client = world:bootClient(people.Cleo)
	world:run(2)
	expect(find(client:gui(), "ReportButton"), nil, "the button")
	world:assertNoErrors()
end)

test("others can listen to what is added", function()
	local world, people = start()
	local heard = {}
	world:require(world.root.proxy.Features.Reports.Server.Reports).Added:Connect(function(added, reason)
		table.insert(heard, { added.Name, added.Count, reason.Text })
	end)
	report(world, people.Cleo, people.Bob, "Spam")
	report(world, people.Dan, people.Bob, "badword all the time")
	expect(#heard, 2, "how often it fired")
	expect(heard[2][1], "Bob", "whom it is about")
	expect(heard[2][2], 2, "how many said it")
	expect(heard[2][3], "####### all the time", "the text")
end)

test("nothing else tells staff that they were reported", function()
	local world, people = start({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "helper" then
					table.insert(role.Permissions, "logs.*")
				end
			end
		end,
	})
	report(world, people.Cleo, people.Bob)
	world:run(6)
	local before = list(world, people.Helga)
	local from = #world.traffic + 1
	report(world, people.Cleo, people.Helga)
	world:chat(people.Dan, ";report helga secret words")
	world:chat(people.Dan, ";help && report helga secret words")
	world:run(8)
	for _, entry in sentTo(world, people.Helga, from) do
		expect(entry.arguments[1] == "reports", false, "whether news came without a change")
	end
	for _, kind in { "commands", "chat" } do
		local answer = send(world, people.Helga, "query", { Name = "logs", Params = { Kind = kind } }).Data
		expect(answer.Kind, kind, "which log it is")
		for _, entry in answer.Entries do
			assert(not string.find(entry.Text, "report", 1, true), `the {kind} log has "{entry.Text}"`)
		end
	end
	expect(list(world, people.Helga).Open, before.Open, "how many the helper sees")
	-- Numbers have gaps anyway, so that one that is missing says nothing.
	local gaps = 0
	local last = before.Reports[1].Id
	for index = 1, 12 do
		local one = world:addPlayer({ Name = `New{index}`, UserId = 500 + index })
		world:run(1)
		local by = world:addPlayer({ Name = `By{index}`, UserId = 600 + index })
		world:run(1)
		assert(report(world, by, one).Ok)
		local id = idOf(world, one)
		assert(id > last, "a later one has a lower number")
		gaps += if id > last + 1 then 1 else 0
		last = id
	end
	assert(gaps > 1, "numbers are in a row")
end)

test("what is typed while reports are off is in no log either", function()
	local world, people = start({
		configure = function(config)
			config.Moderation.Reports = false
		end,
	})
	world:chat(people.Dan, ";report helga secret words")
	world:run(2)
	for _, kind in { "commands", "chat" } do
		local answer = send(world, people.Olga, "query", { Name = "logs", Params = { Kind = kind } }).Data
		for _, entry in answer.Entries do
			assert(not string.find(entry.Text, "secret", 1, true), `the {kind} log has "{entry.Text}"`)
		end
	end
end)

test("one player who goes on and on is still one", function()
	local world, people = start()
	assert(report(world, people.Cleo, people.Bob, "first words").Ok)
	assert(report(world, people.Dan, people.Bob, "what Dan says").Ok)
	for index = 1, 4 do
		world:run(601)
		assert(report(world, people.Cleo, people.Bob, `later words {index}`).Ok)
	end
	local one = list(world, people.Helga).Reports[1]
	expect(one.Count, 2, "how many players said it")
	expect(#one.Reasons, 2, "how many reasons there are")
	expect(one.Reasons[1].Text, "later words 4", "the last thing that was said")
	expect(one.Reasons[2].Text, "what Dan says", "what somebody else said")
end)

test("closing a report doesn't make room for the same again", function()
	local world, people = start()
	assert(report(world, people.Cleo, people.Bob).Ok)
	assert(run(world, people.Helga, `closereport {idOf(world, people.Bob)} nothing`))
	local again = report(world, people.Cleo, people.Bob)
	assert(not again.Ok, "it was sent again right away")
	has(again.Message, "again in 10 minutes")
	world:run(600)
	assert(report(world, people.Cleo, people.Bob).Ok, "it can never be sent again")
end)

test("taking a report can't keep others from it", function()
	local world, people = start()
	report(world, people.Cleo, people.Bob)
	local id = idOf(world, people.Bob)
	assert(run(world, people.Adam, `takereport {id}`))
	assert(not run(world, people.Helga, `takereport {id}`), "a lower role took it over")
	assert(not run(world, people.Helga, `closereport {id} nothing`), "a lower role closed it")
	expect(list(world, people.Helga).Reports[1].Claim.CanTake, false, "whether a helper could")
	assert(run(world, people.Adam, `dropreport {id}`))
	assert(run(world, people.Helga, `takereport {id}`))
	expect(list(world, people.Adam).Reports[1].Claim.CanTake, true, "whether an admin could")
	local from = #world.traffic + 1
	assert(run(world, people.Adam, `takereport {id}`), "an admin couldn't take it over")
	assert(wasTold(world, people.Helga, "Adam took over", from), "whoever had it wasn't told")
	-- Nor does it stay with somebody who may not see it any more.
	assert(run(world, people.Olga, "setrole Dan helper"))
	assert(run(world, people.Adam, `dropreport {id}`))
	assert(run(world, people.Dan, `takereport {id}`))
	assert(run(world, people.Olga, "removerole Dan"))
	expect(list(world, people.Helga).Reports[1].Claim, nil, "who has it after losing the role")
	assert(run(world, people.Helga, `takereport {id}`))
end)

test("invisible staff stay a secret when they report somebody or close it", function()
	local world, people = start()
	assert(run(world, people.Adam, "invisible me"))
	assert(report(world, people.Adam, people.Bob, "Spam").Ok)
	assert(report(world, people.Cleo, people.Bob, "Spam").Ok)
	local text = table.concat(flatten(list(world, people.Helga)), "\n")
	assert(not string.find(text, "Adam", 1, true), "a helper read who is invisible")
	assert(not string.find(text, "Level", 1, true), "a helper got a level")
	expect(list(world, people.Olga).Reports[1].Reasons[2].Name, "Adam", "who said it, for the owner")
	local from = #world.traffic + 1
	assert(run(world, people.Adam, `closereport {idOf(world, people.Bob)} nothing`))
	world:run(2)
	assert(not wasTold(world, people.Cleo, "looked into", from), "a player learned that staff are here")
end)

test("somebody who has just joined can be reported, and staff are told", function()
	local world, people = start({
		configure = function(config)
			-- Then Roblox has to be asked about everyone who joins.
			config.Roles[2].Members.Groups = { { Id = 7, MinRank = 100 } }
		end,
	})
	world.latency = 2
	local new = world:addPlayer({ Name = "Newt", UserId = 77 })
	local from = #world.traffic + 1
	assert(
		world:invokeRemote(
			people.Cleo,
			world.game.ReplicatedStorage.Keystone.Request,
			"report",
			{ UserId = new.UserId, Reason = "Spam" }
		).Ok
	)
	world:run(6)
	assert(wasTold(world, people.Helga, "Newt was reported", from), "staff weren't told")
end)

for _, device in { "desktop", "touch" } do
	test(`a player reports somebody with the button, {device}`, function()
		local world, people = start({
			configure = function(config)
				config.Hidden = true
			end,
		})
		local client = world:bootClient(people.Cleo, {
			platform = if device == "touch" then "touch" else nil,
			viewport = if device == "touch" then Vector2.new(390, 844) else nil,
		})
		world:run(2)
		local gui = client:gui()
		local button = find(gui, "ReportButton")
		assert(button, "there is no button")
		assert(button.AbsoluteSize.X >= 44 and button.AbsoluteSize.Y >= 44, "the button is too small to hit")
		for _, one in gui:GetDescendants() do
			assert(not string.find(string.lower(one.Name), "keystone"), `"{one.Name}" says what it is`)
		end
		client:click(button:FindFirstChild("Report a player"))
		world:run(1)
		client:click(pressable(client, "Bob"))
		world:run(1)
		client:click(pressable(client, "Cheating"))
		local box = nil
		for _, one in client:gui():GetDescendants() do
			box = if one:IsA("TextBox") and client:isVisible(one) then one else box
		end
		client:type(assert(box, "there is nowhere to write"), "through walls")
		world:run(1)
		client:click(pressable(client, "Send report"))
		world:run(3)
		assert(pressable(client, nil, "Report sent"), "there is no answer")
		expect(
			world
				:require(world.root.proxy.Features.Reports.Server.Reports)
				.List(people.Helga)[1].Reasons[1].Text,
			"Cheating or exploiting: through walls",
			"the text"
		)
		world:assertNoErrors()
	end)
end

test("staff who lose their role keep the button, and get theirs back with it", function()
	local world, people = start({
		configure = function(config)
			config.Hidden = true
		end,
	})
	local client = world:bootClient(people.Cleo)
	world:run(2)
	local function setRole(id)
		world:chat(people.Olga, if id then `;setrole Cleo {id}` else ";removerole Cleo")
		world:run(9)
	end
	for _ = 1, 2 do
		setRole("helper")
		assert(find(client:gui(), "Commands"), "staff's part didn't come")
		assert(find(client:gui(), "ReportButton"), "the button went when the role came")
		setRole(nil)
		assert(not find(client:gui(), "Commands"), "staff's part stayed")
		client:click(find(client:gui(), "ReportButton"):FindFirstChildWhichIsA("GuiButton"))
		world:run(1)
		assert(pressable(client, "Bob"), "the form is empty")
		client:click(find(client:gui(), "ReportButton"):FindFirstChildWhichIsA("GuiButton"))
		world:run(1)
	end
	world:assertNoErrors()
end)

test("players get the button and nothing else, and it can be turned off", function()
	local world, people = start({
		configure = function(config)
			config.Interface.ReportButton = false
		end,
	})
	local client = world:bootClient(people.Cleo)
	world:run(2)
	expect(find(client:gui(), "ReportButton"), nil, "the button")
	local answer = report(world, people.Cleo, people.Bob)
	assert(answer == nil or not answer.Ok, "the form's request worked without a button")
	assert(run(world, people.Cleo, "report bob flying"), "the command didn't work")
end)

Harness.finish()
