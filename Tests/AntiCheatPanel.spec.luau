--[[
	What staff see of the anti-cheat, on a real client and server: who gets the page, what it shows and runs, that it
	stays up to date without losing its place, and what there is of it elsewhere. The incidents are made up and go
	through the real Score. Whether a check finds the right thing is tested with the checks.
]]

local Harness = require("./Harness")

local Types = Harness.types
local Enum, Vector2 = Types.Enum, Types.Vector2
local test = Harness.test

local OWNER, ADMIN, MODERATOR, HELPER, BOB, CARL = 1, 7, 31, 32, 12, 13
local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT, LANDSCAPE = Vector2.new(390, 844), Vector2.new(844, 390)
local QUERIES = { "acoverview", "acpeople", "acperson" }

local function expect(actual, wanted, what)
	if actual ~= wanted then
		error(`{what or "value"}: expected {tostring(wanted)}, got {tostring(actual)}`, 2)
	end
end

--- A server with one member of each role and two players, checks that act, and a client for one of them.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		configure = function(config)
			local members = { admin = ADMIN, moderator = MODERATOR, helper = HELPER }
			for _, role in config.Roles do
				if members[role.Id] then
					role.Members.Users = { members[role.Id] }
				end
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	local place = { world = world, players = {}, runs = {}, asked = {} }
	function place.module(name)
		return world:require(world.root.proxy.Features.AntiCheat.Server.AntiCheat[name])
	end
	if options.learned ~= false then
		local Calibration = place.module("Calibration")
		Calibration.IsArmed = function()
			return true
		end
	end
	for _, person in
		{
			{ Name = "owner", UserId = OWNER, DisplayName = "Olivia" },
			{ Name = "ada_l", UserId = ADMIN, DisplayName = "Ada" },
			{ Name = "grace_h", UserId = MODERATOR, DisplayName = "Grace" },
			{ Name = "hugo_h", UserId = HELPER, DisplayName = "Hugo" },
			{ Name = "bob_1", UserId = BOB, DisplayName = "Bob" },
			{ Name = "carl_2", UserId = CARL, DisplayName = "Carl" },
		}
	do
		place.players[person.UserId] = world:addPlayer(person)
	end
	for index = 1, options.more or 0 do
		place.players[1000 + index] = world:addPlayer({
			Name = `visitor_{index}`,
			UserId = 1000 + index,
			DisplayName = `Visitor {index}`,
		})
	end

	--- Something was found about somebody.
	function place.find(userId, check, numbers, outcome)
		local Score = place.module("Score")
		Score.Add({
			Player = place.players[userId],
			Check = check,
			Strength = 1,
			Numbers = numbers,
			At = world:env().os.clock(),
		})
		if outcome then
			Score.NoteOutcome(place.players[userId], outcome)
		end
	end

	--- Enough was found about somebody to list them, and too little to tell anybody.
	function place.suspect(userId)
		place.find(userId, "Rise", { 20, 8 })
		place.find(userId, "Speed", { 47, 18 }, "back")
	end

	--- Has a client join in, with everything it runs and asks for written down.
	function place.client(userId, given)
		local client = world:bootClient(place.players[userId], given)
		world:run(1)
		local Net = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Net)
		local run, query = Net.Run, Net.Query
		Net.Run = function(line)
			table.insert(place.runs, line)
			return run(line)
		end
		Net.Query = function(name, params)
			table.insert(place.asked, name)
			return query(name, params)
		end
		return client
	end
	return place
end

local function store(place, client, name)
	local keystone = place.world.game.ReplicatedStorage.Keystone
	return client:require(Harness.find(keystone, "Client", `Stores/{name or "AntiCheat"}`))
end

local function open(place, client, page)
	client:run(function()
		store(place, client, "Windows").OpenPanel({ Page = page or "anticheat" })
	end)
	place.world:run(1)
end

local function find(client, name, root)
	return (root or client:gui().KeystonePanel):FindFirstChild(name, true)
end

--- Whether some visible text contains this.
local function says(client, text, root)
	for _, object in (root or client:gui().KeystonePanel):GetDescendants() do
		if
			object:IsA("TextLabel")
			and string.find(object.Text, text, 1, true)
			and client:isVisible(object)
		then
			return true
		end
	end
	return false
end

local function shows(client, text, root)
	if not says(client, text, root) then
		error(`"{text}" is nowhere`, 2)
	end
end

--- The visible button with exactly this text in it, or nil.
local function button(client, text, root)
	for _, object in (root or client:gui().KeystonePanel):GetDescendants() do
		if object:IsA("TextButton") and client:isVisible(object) then
			if object.Text == text then
				return object
			end
			for _, label in object:GetDescendants() do
				if label:IsA("TextLabel") and label.Text == text then
					return object
				end
			end
		end
	end
	return nil
end

--- The digits of the first score in a pane that can be seen.
local function number(client, root)
	local digits = ""
	for _, label in find(client, "Total", root):GetDescendants() do
		if label:IsA("TextLabel") and client:isVisible(label) then
			digits ..= label.Text
		end
	end
	assert(digits ~= "", "there is no score")
	return digits
end

local function press(place, client, text)
	client:click(button(client, text) or error(`There is no button that says "{text}"`, 2))
	place.world:run(0.8)
end

local function show(place, client, shown)
	client:run(function()
		store(place, client).Show(shown)
	end)
	place.world:run(1)
end

--- A visible name of a player in the list, and where it is.
local function rowOf(client, name)
	for _, label in find(client, "ListPane"):GetDescendants() do
		if label:IsA("TextLabel") and label.Text == name and client:isVisible(label) then
			return label
		end
	end
	return nil
end

--- The labels in the navigation that don't fit.
local function cutLabels(client)
	local cut = {}
	for _, label in find(client, "Navigation"):GetDescendants() do
		if label:IsA("TextLabel") and client:isVisible(label) and not label.TextFits then
			table.insert(cut, label.Text)
		end
	end
	return table.concat(cut, ", ")
end

------------------------------------------------------------------------------------------- who may see it

test("someone without the permission gets no page, no data and no Why", function()
	local place = start()
	local client = place.client(HELPER)
	place.find(BOB, "Speed", { 31, 18 })
	place.find(BOB, "Rise", { 26, 8 })
	place.find(BOB, "Reach", { 38, 12 })
	place.world:run(1)
	open(place, client, "players")
	expect(find(client, "anticheat", find(client, "Navigation")), nil, "the page in the navigation")
	client:run(function()
		store(place, client, "Panel").ShowPerson(BOB)
	end)
	place.world:run(1)
	assert(not says(client, "Speed: 31"), "the page of a player tells what was found")

	-- Going there anyway only says so.
	open(place, client, "anticheat")
	shows(client, "Your role can't open this page")
	client:run(function()
		local AntiCheat = store(place, client)
		expect(AntiCheat.IsAllowed(), false, "allowed")
		-- Something that was on its way when the permission went.
		AntiCheat.Receive({ People = { IsOn = true, People = {}, Others = 0 } })
		for _, view in { "Overview", "People", "Details" } do
			expect(AntiCheat[view].Data:get(), nil, view)
		end
	end)
	for _, name in QUERIES do
		expect(table.find(place.asked, name), nil, `asked for {name}`)
		local ok = select(
			2,
			pcall(function()
				return place.world:invokeRemote(
					place.players[HELPER],
					Harness.remotes(place.world).Request,
					"query",
					name,
					{ UserId = BOB }
				)
			end)
		)
		assert(type(ok) ~= "table" or not ok.Data, `the server answered {name}`)
	end
	-- A toast about somebody has nothing to open.
	client:run(function()
		expect(#store(place, client, "Toasts").List:get(), 0, "messages")
	end)
	place.world:assertNoErrors()
end)

test("losing the permission takes the page and the data away", function()
	local place = start()
	local function setRole(role)
		local response = place.world:invokeRemote(
			place.players[OWNER],
			Harness.remotes(place.world).Request,
			"run",
			`setrole @carl_2 {role}`
		)
		assert(response.Results[1].Ok, response.Results[1].Message)
	end
	setRole("moderator")
	local client = place.client(CARL)
	place.suspect(BOB)
	open(place, client)
	shows(client, "47 studs/s where 18 is possible")
	place.world:run(0.5)
	setRole("helper")
	place.world:run(1.5)
	assert(not says(client, "47 studs/s"), "what was found is still there")
	client:run(function()
		for _, view in { "Overview", "People", "Details" } do
			expect(store(place, client)[view].Data:get(), nil, view)
		end
	end)
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the first look

test("it is calm when nobody stands out, and says who needs a look when somebody does", function()
	local place = start()
	local client = place.client(MODERATOR)
	open(place, client)
	shows(client, "Nothing to do")
	shows(client, "Nobody here")
	place.suspect(BOB)
	place.world:run(1)
	-- A few points are listed and are no reason to call anybody.
	shows(client, "Too fast: 47 studs/s where 18 is possible")
	assert(not says(client, "needs a look"), "it asks for a look after two incidents")
	place.find(BOB, "Hover", { 19 })
	place.find(BOB, "Reach", { 38, 12 })
	place.world:run(1)
	shows(client, "Bob needs a look")
	place.world:assertNoErrors()
end)

test("who needs a look is one press away, one after another, and so is the overview", function()
	for _, viewport in { DESKTOP, PORTRAIT } do
		local place = start()
		local client = place.client(MODERATOR, { viewport = viewport })
		for _, userId in { BOB, CARL } do
			place.suspect(userId)
			place.find(userId, "Hover", { 19 })
			place.find(userId, "Reach", { 38, 12 })
		end
		place.find(CARL, "Arguments", { 1 })
		place.world:run(1)
		open(place, client)
		local function shown()
			local result
			client:run(function()
				result = store(place, client).Shown:get()
			end)
			return result
		end
		local isNarrow = viewport == PORTRAIT
		press(place, client, "2 players need a look")
		expect(shown().Id, CARL, "the first")
		shows(client, "@carl_2")
		if isNarrow then
			-- The list is behind the details here.
			show(place, client, nil)
		else
			press(place, client, "2 players need a look")
			expect(shown().Id, BOB, "the next")
		end
		client:click(find(client, "Overview", find(client, "ListPane")))
		place.world:run(1)
		expect(shown().Kind, "overview", "what the other button opens")
		shows(client, "Incidents")
		place.world:assertNoErrors()
	end
end)

test("those with few points are listed on request", function()
	local place = start({ learned = false })
	local client = place.client(MODERATOR)
	place.find(BOB, "Speed", { 31, 18 })
	place.world:run(0.5)
	open(place, client)
	expect(rowOf(client, "Bob"), nil, "somebody without points in the list")
	client:click(find(client, "More", find(client, "ListPane")))
	place.world:run(1)
	assert(rowOf(client, "Bob"), "Bob isn't listed")
	press(place, client, "Only show who stands out")
	expect(rowOf(client, "Bob"), nil, "Bob after leaving them out again")
	place.world:assertNoErrors()
end)

test("it follows what happens, and keeps who is selected and how far they scrolled", function()
	local place = start()
	local client = place.client(MODERATOR)
	place.suspect(BOB)
	place.find(BOB, "Tools", { 3, 1 })
	place.suspect(CARL)
	for _ = 1, 3 do
		-- These only count, and make their page long enough to scroll.
		place.find(CARL, "Drop", { 60, 44 })
		place.find(CARL, "Teleport", { 61, 9 })
		place.world:run(61, 0.5)
	end
	place.suspect(CARL)
	place.suspect(BOB)
	place.find(BOB, "Tools", { 3, 1 })
	place.world:run(0.5)
	open(place, client)
	press(place, client, "Carl")
	assert(
		rowOf(client, "Bob").AbsolutePosition.Y < rowOf(client, "Carl").AbsolutePosition.Y,
		"Bob isn't first"
	)
	local scroller = find(client, "Scroller", find(client, "DetailPane"))
	scroller.CanvasPosition = Vector2.new(0, 60)
	place.world:run(0.3)
	local before = scroller.CanvasPosition.Y
	place.find(CARL, "Arguments", { 2 })
	place.find(CARL, "Hover", { 24 }, "held")
	place.find(CARL, "Reach", { 30, 12 })
	place.world:run(1.5)
	assert(
		rowOf(client, "Carl").AbsolutePosition.Y < rowOf(client, "Bob").AbsolutePosition.Y,
		"Carl didn't move up"
	)
	shows(client, "studs away where 12 is allowed", find(client, "DetailPane"))
	expect(find(client, "Scroller", find(client, "DetailPane")), scroller, "the details")
	expect(scroller.CanvasPosition.Y, before, "how far they scrolled")
	client:run(function()
		expect(store(place, client).Shown:get().Id, CARL, "who is shown")
	end)
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- one person

test("a person's page tells what was measured, what was done and what is missing for a kick", function()
	local place = start({
		configure = function(config)
			config.AntiCheat.Checks = { Speed = "kick", Reach = "kick" }
		end,
	})
	local client = place.client(ADMIN)
	place.find(BOB, "Speed", { 47, 18 }, "back")
	place.find(BOB, "Reach", { 38, 12 })
	place.world:run(0.5)
	open(place, client)
	press(place, client, "Bob")
	local pane = find(client, "DetailPane")
	for _, text in
		{
			"@bob_1",
			"of 100 points",
			"Last 10 minutes",
			"Too little to say anything",
			"From too far away: 38 studs away where 12 is allowed",
			"put back once",
			"Kick at 80",
			"of 80 points. Missing: ",
			"more points from checks that may kick",
		}
	do
		shows(client, text, pane)
	end
	-- The list says the same number, however much older it is.
	expect(number(client, pane), number(client, find(client, "ListPane")), "the score")
	local scroller = find(client, "Scroller", pane)
	scroller.CanvasPosition = Vector2.new(0, 400)
	place.world:run(0.3)
	for _, text in
		{
			"3.2 times what is allowed",
			"47 studs/s where 18 is possible",
			"2.6 times what is possible",
			"Put back",
		}
	do
		shows(client, text, pane)
	end
	place.world:assertNoErrors()
end)

test("a high score is called what it is, and says that staff were told", function()
	local place = start()
	local client = place.client(MODERATOR)
	place.suspect(BOB)
	place.find(BOB, "Hover", { 19 })
	place.find(BOB, "Reach", { 38, 12 })
	place.find(BOB, "Arguments", { 1 })
	place.world:run(1.5)
	open(place, client)
	press(place, client, "Bob needs a look")
	local pane = find(client, "DetailPane")
	shows(client, "Probably cheating", pane)
	shows(client, "Staff were told", pane)
	shows(client, "Yes, ", pane)
	shows(client, "Off in this game", pane)
	place.world:assertNoErrors()
end)

test("clearing a score asks first, and what was found stays", function()
	local place = start()
	place.suspect(BOB)
	place.find(BOB, "Reach", { 38, 12 })
	place.world:run(0.5)
	local client = place.client(ADMIN)
	open(place, client)
	press(place, client, "Bob")
	press(place, client, "Clear score")
	expect(place.runs[#place.runs], nil, "a line before the answer")
	local dialog = client:gui().KeystoneConfirm
	client:click(button(client, "Run acclear", dialog) or error("there is no question"))
	place.world:run(1.5)
	assert(string.find(place.runs[#place.runs], "^acclear @bob_1"), `ran {place.runs[#place.runs]}`)
	local pane = find(client, "DetailPane")
	shows(client, "Nothing that counts against them now", pane)
	shows(client, "cleared their points", pane)
	local scroller = find(client, "Scroller", pane)
	scroller.CanvasPosition = Vector2.new(0, 400)
	place.world:run(0.3)
	shows(client, "points, cleared", pane)
	place.world:assertNoErrors()
end)

test("actions are commands, and only those that somebody may use are there", function()
	local place = start()
	place.suspect(BOB)
	place.world:run(0.5)
	local client = place.client(ADMIN)
	open(place, client)
	press(place, client, "Bob")
	press(place, client, "Allow for a while")
	-- The button of the form has the same name as the one that opened it.
	client:click(find(client, "Send") or error("the form has no button"))
	place.world:run(1.2)
	expect(place.runs[#place.runs], "allow @bob_1", "line")
	shows(client, "for another 10 minutes")
	place.world:assertNoErrors()
end)

test("a moderator can look and act on players, but not change what the anti-cheat does", function()
	local place = start()
	place.suspect(BOB)
	place.world:run(0.5)
	local client = place.client(MODERATOR)
	open(place, client)
	press(place, client, "Bob")
	assert(button(client, "Kick"), "a moderator can't kick here")
	expect(button(client, "Allow for a while"), nil, "allow")
	expect(button(client, "Clear score"), nil, "clear")
	press(place, client, "Checks")
	show(place, client, { Kind = "check", Id = "Speed" })
	shows(client, "How far it may go")
	expect(button(client, "Off"), nil, "a way to turn it off")
	expect(button(client, "Back to the default"), nil, "a way to change it back")
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- checks

test("a check's mode is a choice that runs the command, and can be put back", function()
	local place = start()
	local client = place.client(ADMIN)
	open(place, client)
	press(place, client, "Checks")
	press(place, client, "Too fast")
	press(place, client, "Only watch")
	expect(place.runs[#place.runs], "acmode Speed watch", "line")
	expect(place.module("Calibration").GetMode("Speed"), "watch", "mode")
	shows(client, 'The default is "Undo it"')
	press(place, client, "Back to the default")
	expect(place.module("Calibration").GetMode("Speed"), "correct", "mode afterwards")
	place.world:assertNoErrors()
end)

test("an open question can be answered from the overview", function()
	local place = start({ learned = false })
	local world = place.world
	local Learning, Calibration = place.module("Learning"), place.module("Calibration")
	world:await(function()
		return world
			:require(world.root.proxy.Server.Store)
			.Update(`anticheat/{world.game.PlaceId}`, function()
				local document = Learning.new()
				Learning.Teach(
					document,
					"Walls",
					{ Teachers = 40, Seconds = 50000, Counts = { all = 30 }, Shared = { all = 3 } },
					1
				)
				return document
			end)
	end)
	world:await(function()
		return Calibration.SetMode("Rise", "notice")
	end)
	place.find(BOB, "Walls", { 4 })
	local client = place.client(ADMIN)
	open(place, client)
	shows(client, "3 trusted players went through walls")
	shows(client, "Seen here lately with: Bob.")
	shows(client, "Nobody gets points for it from now on")
	shows(client, '"Through walls" starts right away')
	press(place, client, "Part of my game")
	expect(place.runs[#place.runs], "acanswer Walls feature", "line")
	world:run(1)
	assert(not says(client, "3 trusted players went through walls"), "the question is still there")
	world:assertNoErrors()
end)

--- Lets some have played for a few minutes. What a check finds about others doesn't suspend it.
local function settle(place, ...)
	for _, userId in { ... } do
		for _ = 1, 3 do
			place.module("Calibration").NoteActive(place.players[userId], 60)
		end
	end
end

test("a check that went off for many says that it is suspended and why", function()
	local place = start()
	settle(place, BOB, CARL, HELPER, MODERATOR)
	for _, userId in { BOB, CARL, HELPER, MODERATOR } do
		place.find(userId, "Step", { 14, 5 })
	end
	place.world:run(0.5)
	local client = place.client(ADMIN)
	open(place, client)
	shows(client, '"Jumped floors" is paused')
	shows(client, "more likely a mistake")
	-- That little is found now is no good news.
	shows(client, "A check is paused")
	shows(client, "It went off for many players.")
	press(place, client, "Let it act again")
	expect(place.runs[#place.runs], "acmode Step on", "line")
	place.world:run(0.5)
	assert(not says(client, '"Jumped floors" is paused'), "it is still paused")
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- elsewhere

test("when most checks are paused, nothing says that everything is fine", function()
	local place = start()
	settle(place, BOB, CARL, HELPER, MODERATOR, OWNER)
	for _, check in { "Step", "Speed", "Rise", "Hover", "Walls", "Reach", "Rate", "Arguments", "Tools" } do
		for _, userId in { BOB, CARL, HELPER, MODERATOR, OWNER } do
			place.find(userId, check, { 14, 5 })
		end
	end
	place.world:run(0.5)
	local client = place.client(ADMIN)
	open(place, client)
	shows(client, "Mostly paused")
	shows(client, "Little is looked at right now")
	assert(not says(client, "Nothing to do", find(client, "ListPane")), "it says that all is well")
	place.world:assertNoErrors()
end)

test("a notice has buttons that lead to the person, and none comes while they are looked at", function()
	local place = start()
	local client = place.client(MODERATOR)
	local function incidents()
		place.find(BOB, "Speed", { 47, 18 })
		place.find(BOB, "Rise", { 26, 8 })
		place.find(BOB, "Reach", { 38, 12 })
		place.find(BOB, "Hover", { 19 })
		place.world:run(1.5)
	end
	incidents()
	local toasts = client:gui().KeystoneToasts
	-- It is about a high score, so it waits, and there is only the latest one about Bob.
	place.world:run(15)
	incidents()
	place.world:run(60)
	client:run(function()
		expect(#store(place, client, "Toasts").List:get(), 1, "notices about Bob")
	end)
	local card = toasts:FindFirstChild("Card", true)
	assert(card and says(client, "Bob (@bob_1) may be cheating", card), "the notice is gone")
	-- Its page says the same at the top, so the notice would only cover that.
	open(place, client)
	client:run(function()
		expect(#store(place, client, "Toasts").List:get(), 0, "notices on the page")
		store(place, client, "Windows").ClosePanel()
	end)
	place.world:run(310, 1)
	incidents()
	client:click(toasts:FindFirstChild("Watch", true) or error("nothing to watch with"))
	place.world:run(1)
	expect(place.runs[#place.runs], "view @bob_1", "line")
	client:run(function()
		store(place, client, "Toasts").List:set({})
	end)
	place.world:run(310, 1)
	incidents()
	client:click(toasts:FindFirstChild("Details", true) or error("the notice has no button"))
	place.world:run(1.5)
	client:run(function()
		expect(store(place, client, "Panel").Page:get(), "anticheat", "page")
		expect(store(place, client).Shown:get().Id, BOB, "who is shown")
		expect(store(place, client).IsShowing(BOB), true, "whether Bob is looked at")
		expect(store(place, client).IsShowing(CARL), false, "whether Carl is looked at")
		store(place, client, "Windows").ClosePanel()
	end)
	place.world:run(1)
	client:run(function()
		expect(store(place, client).IsShowing(BOB), false, "whether Bob is looked at with the panel closed")
	end)
	place.world:assertNoErrors()
end)

test("a player's own page has a section only when something was found, and leads to the rest", function()
	local place = start()
	local client = place.client(MODERATOR)
	place.find(BOB, "Speed", { 47, 18 })
	place.world:run(0.5)
	open(place, client, "players")
	press(place, client, "Carl")
	expect(button(client, "See what was found"), nil, "the section of somebody without incidents")
	press(place, client, "Bob")
	shows(client, "Too fast: 47 studs/s where 18 is possible")
	press(place, client, "See what was found")
	client:run(function()
		expect(store(place, client, "Panel").Page:get(), "anticheat", "page")
	end)
	place.world:assertNoErrors()
end)

test("the logs have what was found, and lead to the person", function()
	local place = start()
	local client = place.client(MODERATOR)
	place.find(BOB, "Speed", { 47, 18 })
	place.find(BOB, "Rise", { 26, 8 })
	place.find(BOB, "Reach", { 38, 12 })
	place.find(BOB, "Hover", { 19 })
	place.world:run(1)
	open(place, client, "logs")
	client:click(find(client, "anticheat", find(client, "ListPane")))
	place.world:run(1)
	press(place, client, "bob_1")
	press(place, client, "Why")
	client:run(function()
		expect(store(place, client).Shown:get().Id, BOB, "who is shown")
	end)
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- phones and input

for name, viewport in { ["upright"] = PORTRAIT, ["sideways"] = LANDSCAPE } do
	test(`on a phone held {name} every page can be reached and no label is cut`, function()
		local place = start()
		local client = place.client(OWNER, { platform = "touch", viewport = viewport })
		place.suspect(BOB)
		open(place, client)
		expect(cutLabels(client), "", "cut labels")
		assert(rowOf(client, "Bob"), "there is no room for the list")
		press(place, client, "More")
		-- The last one can be further down.
		local list = find(client, "Pages"):FindFirstAncestorWhichIsA("ScrollingFrame")
		list.CanvasPosition = Vector2.new(0, 1000)
		place.world:run(0.2)
		press(place, client, "Settings")
		client:run(function()
			expect(store(place, client, "Panel").Page:get(), "settings", "page")
		end)
		place.world:assertNoErrors()
	end)
end

test("turning a phone keeps the page, the person and where More leads", function()
	local place = start()
	local client = place.client(OWNER, { platform = "touch", viewport = PORTRAIT })
	place.suspect(BOB)
	open(place, client)
	press(place, client, "Bob")
	client:resize(LANDSCAPE)
	place.world:run(1)
	shows(client, "@bob_1")
	expect(cutLabels(client), "", "cut labels")
	client:resize(PORTRAIT)
	place.world:run(1)
	shows(client, "@bob_1")
	place.world:assertNoErrors()
end)

test("with a gamepad, B goes from a person back to the list first", function()
	local place = start()
	local client = place.client(MODERATOR, { platform = "gamepad", viewport = PORTRAIT })
	place.suspect(BOB)
	open(place, client)
	show(place, client, { Kind = "person", Id = BOB })
	shows(client, "@bob_1")
	client:tapKey(Enum.KeyCode.ButtonB)
	place.world:run(1)
	client:run(function()
		expect(store(place, client).Shown:get(), nil, "what is shown")
		expect(store(place, client, "Windows").PanelOpen:get(), true, "whether the panel is open")
	end)
	place.world:assertNoErrors()
end)

test("the arrow keys go through the players and the checks from the search field", function()
	local place = start()
	local client = place.client(MODERATOR)
	place.suspect(BOB)
	place.suspect(CARL)
	place.find(CARL, "Tools", { 3, 1 })
	open(place, client)
	local function down()
		client:focus(find(client, "Input", find(client, "ListPane")))
		client:tapKey(Enum.KeyCode.Down)
		place.world:run(1)
		local shown
		client:run(function()
			shown = store(place, client).Shown:get()
		end)
		return shown and shown.Id
	end
	expect(down(), CARL, "the first")
	expect(down(), BOB, "the second")
	press(place, client, "Checks")
	expect(type(down()), "string", "a check")
	place.world:assertNoErrors()
end)

test("with reduced motion everything is in place at once", function()
	local place = start()
	local client = place.client(MODERATOR)
	client:set(place.world:service("GuiService"), "ReducedMotionEnabled", true)
	place.suspect(BOB)
	place.suspect(CARL)
	place.find(CARL, "Tools", { 2, 1 })
	open(place, client)
	local first = rowOf(client, "Carl").AbsolutePosition.Y
	place.find(BOB, "Reach", { 38, 12 })
	place.find(BOB, "Hover", { 20 })
	local moved = {}
	for _ = 1, 60 do
		place.world:run(1 / 60)
		local label = rowOf(client, "Carl")
		if label then
			moved[label.AbsolutePosition.Y] = true
		end
	end
	local places = 0
	for _ in moved do
		places += 1
	end
	assert(places <= 2, `Carl was at {places} places, starting at {first}`)
	place.world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- how much it costs

test("60 people only make rows for those in view, and nothing runs once it is closed", function()
	local place = start({ more = 60 })
	place.module("Calibration").NoteHit = function() end
	for index = 1, 60 do
		place.find(1000 + index, "Speed", { 24 + index % 20, 18 })
		place.find(1000 + index, "Reach", { 20 + index % 10, 12 })
	end
	local client = place.client(MODERATOR)
	open(place, client)
	local rows = 0
	for _, object in find(client, "ListPane"):GetDescendants() do
		if object:IsA("TextLabel") and string.find(object.Text, "^Visitor %d+$") then
			rows += 1
		end
	end
	assert(rows > 3 and rows < 25, `there are {rows} rows`)
	local asked = #place.asked
	for turn = 1, 5 do
		place.find(1000 + turn, "Rise", { 20, 8 })
		place.world:run(0.5)
	end
	expect(#place.asked, asked, "queries while it follows")
	client:run(function()
		store(place, client, "Windows").ClosePanel()
	end)
	place.world:run(2)
	client:run(function()
		local AntiCheat = store(place, client)
		local before = AntiCheat.People.Data:get()
		place.before = before
	end)
	place.find(1009, "Rise", { 20, 8 })
	place.world:run(2)
	client:run(function()
		expect(store(place, client).People.Data:get(), place.before, "the list after it was closed")
	end)
	place.world:assertNoErrors()
end)

Harness.finish()
