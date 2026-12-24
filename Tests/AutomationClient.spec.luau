--[[
	Pinned lines, keys and the Automation page on a real client. What the server does is in Tests/Automation.spec.luau,
	Tests/AutomationEvents.spec.luau and Tests/AutomationShortcuts.spec.luau.
]]

local AutomationServer = require("./AutomationServer")
local Harness = require("./Harness")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
local test = Harness.test
local succeed, query, find = AutomationServer.succeed, AutomationServer.query, AutomationServer.find

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what or "value"}: expected {expected}, got {value}`, 2)
	end
end

--- A server whose owner has the interface running, and short ways to look at it and use it. `lines` run before.
local function start(lines, options)
	options = options or {}
	local world, people = AutomationServer.start(options)
	for _, line in lines or {} do
		succeed(world, people.olga, line)
		world:run(1)
	end
	local client = world:bootClient(people[options.as or "olga"])
	world:run(1)
	local screen = { world = world, people = people, client = client }

	--- A client module by its path, such as "Stores/Runner".
	function screen.get(path)
		local module = world.game.ReplicatedStorage.Keystone.Client
		for name in string.gmatch(path, "[^/]+") do
			module = module[name]
		end
		return client:require(module)
	end
	--- The first visible object with a name or a text.
	function screen.find(name, text, class)
		for _, object in client:gui():GetDescendants() do
			if
				object:IsA(class or "GuiObject")
				and (not name or object.Name == name)
				and (not text or ((object:IsA("TextLabel") or object:IsA("TextButton")) and object.Text == text))
				and client:isVisible(object)
			then
				return object
			end
		end
		return nil
	end
	function screen.see(name, text, class)
		return screen.find(name, text, class) or error(`nothing visible is {name or ""} "{text or ""}"`, 2)
	end
	function screen.press(name, text)
		client:click(screen.see(name, text))
		world:run(1)
	end
	function screen.says(fragment)
		for _, object in client:gui():GetDescendants() do
			if
				object:IsA("TextLabel")
				and string.find(object.Text, fragment, 1, true)
				and client:isVisible(object)
			then
				return true
			end
		end
		return false
	end
	function screen.open(tab)
		client:run(function()
			screen.get("Stores/Windows").OpenPanel({ Page = "automation", Tab = tab })
		end)
		world:run(1.5)
	end
	--- Writes into the visible text box that has a placeholder, the empty one if there are several.
	function screen.write(placeholder, text)
		local chosen
		for _, box in client:gui():GetDescendants() do
			if box:IsA("TextBox") and box.PlaceholderText == placeholder and client:isVisible(box) then
				chosen = if chosen and box.Text ~= "" then chosen else box
			end
		end
		assert(chosen, `there is no field for "{placeholder}"`)
		client:focus(chosen)
		client:type(chosen, text)
		world:run(0.2)
		client:run(function()
			chosen:ReleaseFocus()
		end)
		-- A press elsewhere closes the suggestions.
		client:click(screen.see(nil, "Automation").AbsolutePosition + Vector2.new(4, 4))
		world:run(0.3)
	end
	function screen.openBar()
		if client.side.platform == "touch" then
			client:click(screen.see("Commands"))
		else
			client:tapKey(Enum.KeyCode.Semicolon)
		end
		world:run(0.6)
	end
	--- What the command bar suggests.
	function screen.offers()
		local labels = {}
		for _, object in client:gui():GetDescendants() do
			if object.Name == "Row" and client:isVisible(object) and object:FindFirstChild("Name", true) then
				table.insert(labels, object)
			end
		end
		table.sort(labels, function(a, b)
			return a.AbsolutePosition.Y < b.AbsolutePosition.Y
		end)
		for index, row in labels do
			labels[index] = string.gsub(row:FindFirstChild("Name", true).Text, "<[^>]+>", "")
		end
		return labels
	end
	function screen.count(text)
		return AutomationServer.count(world, people.olga, text)
	end
	function screen.question()
		return screen.get("Stores/Questions").Current:get()
	end
	return screen
end

------------------------------------------------------------------------------------------------ pins

test("pins come first in the command bar, and choosing one runs it", function()
	local screen = start({ "pin night", "pin kick", "pin day" })
	screen.openBar()
	local offers = screen.offers()
	expect(offers[1], "night")
	expect(offers[2], "kick")
	expect(offers[3], "day")
	-- A pinned command isn't suggested a second time.
	expect(table.find(offers, "kick", 3), nil, "kick again")

	screen.client:tapKey(Enum.KeyCode.Down)
	screen.world:run(0.1)
	screen.client:tapKey(Enum.KeyCode.Return)
	screen.world:run(1)
	expect(screen.count("night"), 1, "runs with Enter")

	screen.openBar()
	screen.client:pressKey(Enum.KeyCode.LeftControl)
	screen.client:tapKey(Enum.KeyCode.Three)
	screen.client:releaseKey(Enum.KeyCode.LeftControl)
	screen.world:run(1)
	expect(screen.count("day"), 1, "runs with Ctrl 3")

	-- One that needs more is only filled in.
	screen.openBar()
	screen.client:pressKey(Enum.KeyCode.LeftControl)
	screen.client:tapKey(Enum.KeyCode.Two)
	screen.client:releaseKey(Enum.KeyCode.LeftControl)
	screen.world:run(0.5)
	expect(screen.client:focused().Text, "kick ")
end)

test("a line is pinned from the command bar and the Commands page", function()
	local screen = start()
	screen.openBar()
	screen.client:type(screen.client:focused(), ";heal me")
	screen.world:run(0.3)
	screen.press("Pin")
	expect(query(screen.world, screen.people.olga, "shortcuts").Pins[1], "heal me")
	screen.press("Unpin")
	expect(#query(screen.world, screen.people.olga, "shortcuts").Pins, 0)

	screen.client:tapKey(Enum.KeyCode.Escape)
	screen.world:run(1)
	screen.client:run(function()
		screen.get("Stores/Windows").OpenPanel({ Page = "commands" })
		screen.get("Stores/Panel").Search.commands:set("night")
	end)
	screen.world:run(1.5)
	screen.press(nil, "night")
	screen.press("Pin to the command bar")
	expect(query(screen.world, screen.people.olga, "shortcuts").Pins[1], "night")
end)

test("pins are moved and taken away on the page", function()
	local screen = start({ "pin night", "pin day", "pin heal me" })
	local function pins()
		return table.concat(query(screen.world, screen.people.olga, "shortcuts").Pins, ", ")
	end
	screen.open("shortcuts")
	screen.press(nil, "heal me")
	screen.press(nil, "Move up")
	expect(pins(), "night, heal me, day")
	screen.see(nil, "Pin 2")
	-- What happens to them elsewhere is followed, so the right one goes.
	succeed(screen.world, screen.people.olga, "unpin 1")
	screen.world:run(1)
	screen.see(nil, "Pin 1")
	screen.press(nil, "Unpin")
	expect(pins(), "day")
	expect(screen.get("Stores/Automation").Shortcut:get(), nil, "still open")

	screen.press(nil, "Pin a line")
	screen.write("Such as kick bob or night", "clearweather")
	screen.press(nil, "Pin it")
	expect(pins(), "day, clearweather")
end)

test("a tap on a pin runs it on a phone", function()
	local screen = start({ "pin night" }, { platform = "touch", viewport = Vector2.new(844, 390) })
	screen.openBar()
	screen.press(nil, "night")
	expect(screen.count("night"), 1)
end)

test("a pin that asks first still asks", function()
	local screen = start({ "pin ban bob" })
	screen.openBar()
	screen.client:pressKey(Enum.KeyCode.LeftControl)
	screen.client:tapKey(Enum.KeyCode.One)
	screen.client:releaseKey(Enum.KeyCode.LeftControl)
	screen.world:run(1)
	assert(screen.question(), "it didn't ask")
	assert(not screen.people.bob:GetAttribute("Kicked") and screen.people.bob.Parent, "Bob is gone")
	expect(screen.count("ban bob"), 0)
end)

------------------------------------------------------------------------------------------------ keys

test("a key runs its line once, however long it is held", function()
	local screen = start({ "bindkey K night", "bindkey Ctrl+J day" })
	local client, world = screen.client, screen.world
	client:pressKey(Enum.KeyCode.K)
	world:run(2)
	expect(screen.count("night"), 1, "held")
	client:releaseKey(Enum.KeyCode.K)
	client:tapKey(Enum.KeyCode.K)
	world:run(0.5)
	expect(screen.count("night"), 2, "again")

	client:tapKey(Enum.KeyCode.J)
	world:run(0.5)
	expect(screen.count("day"), 0, "without Ctrl")
	client:pressKey(Enum.KeyCode.LeftControl)
	client:tapKey(Enum.KeyCode.K)
	client:tapKey(Enum.KeyCode.J)
	client:releaseKey(Enum.KeyCode.LeftControl)
	world:run(0.5)
	expect(screen.count("day"), 1, "with Ctrl")
	expect(screen.count("night"), 2, "K with Ctrl is another key")
end)

test("keys do nothing while somebody types, is asked something, or chooses a key", function()
	local screen = start({ "bindkey K night", "bindkey L ban bob" })
	local client, world = screen.client, screen.world
	screen.openBar()
	client:type(client:focused(), "k")
	client:tapKey(Enum.KeyCode.K)
	world:run(0.5)
	expect(screen.count("night"), 0, "typing in the bar")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)

	client:tapKey(Enum.KeyCode.L)
	world:run(0.5)
	assert(screen.question(), "the key didn't ask")
	client:tapKey(Enum.KeyCode.K)
	world:run(0.5)
	expect(screen.count("night"), 0, "while asked")
	expect(screen.count("ban bob"), 0)
	client:tapKey(Enum.KeyCode.Escape)
	world:run(1)

	screen.get("Stores/Windows").Capturing:set(true)
	client:tapKey(Enum.KeyCode.K)
	world:run(0.5)
	expect(screen.count("night"), 0, "while a key is chosen")
	screen.get("Stores/Windows").Capturing:set(false)
	client:tapKey(Enum.KeyCode.K)
	world:run(0.5)
	expect(screen.count("night"), 1)
end)

test("a key with a line that needs more opens the command bar with it, without typing itself", function()
	local screen = start({ "bindkey K kick" })
	screen.client:tapKey(Enum.KeyCode.K)
	screen.world:run(0.6)
	expect(screen.client:focused().Text, "kick ")
end)

test("a key that is chosen on the page is checked and saved", function()
	local screen = start({ "bindkey K night" })
	local client = screen.client
	screen.open("shortcuts")
	screen.press(nil, "Give a key a line")
	local function choose(key, modifier)
		client:click(screen.see("KeyField"):FindFirstChild("Key"))
		screen.world:run(0.2)
		if modifier then
			client:pressKey(modifier)
		end
		client:tapKey(key)
		if modifier then
			client:releaseKey(modifier)
		end
		screen.world:run(0.3)
	end
	choose(Enum.KeyCode.W)
	assert(screen.see("About").Text ~= "This key is free.", "W walks")
	choose(Enum.KeyCode.Semicolon)
	assert(string.find(screen.see("About").Text, "command bar", 1, true), screen.see("About").Text)
	choose(Enum.KeyCode.E)
	assert(string.find(screen.see("About").Text, "flight", 1, true), screen.see("About").Text)
	choose(Enum.KeyCode.F4, Enum.KeyCode.LeftControl)
	assert(string.find(screen.see("About").Text, "panel", 1, true), screen.see("About").Text)
	choose(Enum.KeyCode.K)
	assert(string.find(screen.see("About").Text, "night", 1, true), screen.see("About").Text)
	choose(Enum.KeyCode.G, Enum.KeyCode.LeftControl)
	expect(screen.see("About").Text, "This key is free.")
	screen.write("Such as fly or heal me", "heal me")
	screen.press(nil, "Add")
	local keys = query(screen.world, screen.people.olga, "shortcuts").Keys
	expect(#keys, 2)
	expect(find(keys, "Key", "Ctrl+G").Line, "heal me")

	-- Another key for the same line gives the first one back.
	choose(Enum.KeyCode.H)
	screen.press(nil, "Save")
	keys = query(screen.world, screen.people.olga, "shortcuts").Keys
	expect(find(keys, "Key", "Ctrl+G"), nil)
	expect(find(keys, "Key", "H").Line, "heal me")
end)

test("a phone has pins and nothing about keys", function()
	local screen = start(
		{ "pin night", "bindkey K day" },
		{ platform = "touch", viewport = Vector2.new(844, 390) }
	)
	screen.open("shortcuts")
	screen.see(nil, "night")
	assert(not screen.says("key"), "says something about keys")
	expect(screen.find(nil, "day"), nil)
	expect(screen.find("Give a key a line"), nil)
end)

test("shortcuts go with the role", function()
	local screen = start({ "setrole bob helper" }, { as = "bob" })
	local Shortcuts = screen.get("Stores/Shortcuts")
	expect(Shortcuts.CanUse(), true)
	succeed(screen.world, screen.people.bob, "bindkey K help")
	screen.world:run(0.5)
	expect(#Shortcuts.Keys:get(), 1)
	succeed(screen.world, screen.people.olga, "removerole bob")
	screen.world:run(1)
	expect(Shortcuts.CanUse(), false)
	expect(#Shortcuts.Keys:get(), 0)
	screen.client:tapKey(Enum.KeyCode.K)
	screen.world:run(0.5)
	expect(#screen.world.errors, 0, "errors")
end)

------------------------------------------------------------------------------------------------ the page

test("a command is made, used, changed, deleted and brought back on the page", function()
	local screen = start()
	local world, olga = screen.world, screen.people.olga
	screen.open("commands")
	screen.press(nil, "New command")
	screen.write("One word, such as bossfight", "bossfight")
	screen.write("Type a command, such as announce", "night")
	screen.press(nil, "Command")
	screen.write("Type a command, such as announce", "speed {player} 30")
	screen.press(nil, "Save")
	world:run(1)
	local saved = query(world, olga, "customcommands").Commands[1]
	expect(saved.Name, "bossfight")
	expect(table.concat(saved.Steps, " | "), "night | speed {player} 30")
	screen.see(nil, "Saved")
	succeed(world, olga, "bossfight bob")
	expect(screen.people.bob.Character.Humanoid.WalkSpeed, 30)

	-- What is wrong is said where it is, before and after the server saw it.
	screen.write("Type a command, such as announce", "nonsense")
	local Automation = screen.get("Stores/Automation")
	expect(Automation.IsDirty(Automation.Drafts.commands:get()), true)
	screen.press(nil, "Save")
	expect(#query(world, olga, "customcommands").Commands[1].Steps, 2)
	assert(screen.says("nonsense"), "doesn't say what is wrong")

	screen.client:run(function()
		local draft = Automation.Drafts.commands:get()
		draft.Steps:set({ { Id = 1, Text = "day" } })
	end)
	screen.press(nil, "Save")
	expect(query(world, olga, "customcommands").Commands[1].Steps[1], "day")

	screen.press(nil, "Delete")
	expect(#query(world, olga, "customcommands").Commands, 0)
	expect(Automation.Drafts.commands:get(), nil, "still open")
	screen.press(nil, "Undo")
	expect(query(world, olga, "customcommands").Commands[1].Name, "bossfight")
end)

test("what somebody else saved shows up, and isn't overwritten", function()
	local screen = start({ "savecommand new 0 ourparty - night" })
	local world, olga = screen.world, screen.people.olga
	local Automation = screen.get("Stores/Automation")
	screen.open("commands")
	screen.press(nil, "ourparty")
	local revision = query(world, olga, "customcommands").Commands[1].Revision
	succeed(world, olga, `savecommand ourparty {revision} ourparty - day`)
	world:run(8)
	expect(Automation.GetSteps(Automation.Drafts.commands:get())[1], "day", "follows")

	-- But not while something is being written here.
	screen.write("What it does, if you like", "")
	screen.client:run(function()
		local draft = Automation.Drafts.commands:get()
		Automation.SetStep(draft, draft.Steps:get()[1].Id, "clearweather")
	end)
	succeed(world, olga, `savecommand ourparty {revision + 1} ourparty - night`)
	world:run(8)
	expect(Automation.GetSteps(Automation.Drafts.commands:get())[1], "clearweather", "what was written")
	screen.press(nil, "Save")
	expect(query(world, olga, "customcommands").Commands[1].Steps[1], "night", "overwritten")
	assert(Automation.Drafts.commands:get().Failure:get(), "doesn't say why")
end)

test("placeholders and commands are suggested, without those that can't be a step", function()
	local screen = start()
	screen.open("commands")
	screen.press(nil, "New command")
	local box
	for _, object in screen.client:gui():GetDescendants() do
		if object:IsA("TextBox") and object.PlaceholderText == "Type a command, such as announce" then
			box = object
		end
	end
	screen.client:focus(box)
	screen.client:type(box, "savecomm")
	screen.world:run(0.5)
	expect(screen.find(nil, "savecommand"), nil, "savecommand")
	screen.client:set(box, "Text", "")
	screen.client:type(box, "heal")
	screen.world:run(0.5)
	screen.see(nil, "heal")
	screen.client:tapKey(Enum.KeyCode.Tab)
	screen.world:run(0.5)
	expect(box.Text, "heal ")
	screen.see(nil, "{players}")
	screen.client:type(box, "{")
	screen.world:run(0.3)
	screen.client:tapKey(Enum.KeyCode.Tab)
	screen.world:run(0.5)
	assert(string.find(box.Text, "heal {players?}"), box.Text)
	assert(screen.says("bossfight") or screen.says(";name <"), "usage")
end)

test("a paused event can be saved again as it is", function()
	local screen = start({ "savecommand new 0 show - night", 'saveevent new 0 Party "every 60" no show' })
	local world, olga, adam = screen.world, screen.people.olga, screen.people.adam
	local revision = query(world, olga, "customcommands").Commands[1].Revision
	succeed(world, adam, `savecommand show {revision} show - day`)
	AutomationServer.refuse(world, olga, "runevent party", "Adam changed show")
	screen.open("events")
	screen.press(nil, "Party")
	assert(screen.says("Adam changed show after this event was saved."), "doesn't say why")
	screen.press(nil, "Save again")
	world:run(1)
	expect(query(world, olga, "events").Events[1].PausedHere, nil)
	screen.see(nil, "Saved")
	succeed(world, olga, "runevent party")
	expect(screen.count("day"), 1)
end)

test("a question about a command says what it runs, whatever its author wrote", function()
	local screen = start({ 'savecommand new 0 gift "Free cake for all" night && shutdown' })
	screen.openBar()
	screen.client:type(screen.client:focused(), "gift\n")
	screen.world:run(0.5)
	local question = screen.question()
	assert(question, "didn't ask")
	assert(string.find(question.Text, "It runs night and shutdown.", 1, true), question.Text)
	expect(#screen.world.kicks, 0)
end)

test("a time on the player's clock is saved in UTC and comes back the same", function()
	local screen = start({ 'saveevent new 0 Party "at 18:00 fri" no night' })
	local Automation = screen.get("Stores/Automation")
	local When = screen.client:require(screen.world.game.ReplicatedStorage.Keystone.Shared.Automation.When)
	local timing = { Kind = "at", Every = 60, After = 10, Time = "01:30", Days = {} }
	for index = 1, 7 do
		timing.Days[index] = When.DAYS[index] == "mon"
	end
	Automation.GetOffset = function()
		return 120
	end
	-- Monday 01:30 two hours ahead is still Sunday in UTC.
	expect(Automation.WriteWhen(timing), "at 23:30 sun")
	expect(When.Format(Automation.ReadWhen("at 23:30 sun")), "at 01:30 mon")
	timing.Days = table.create(7, false)
	local text, problem = Automation.WriteWhen(timing)
	expect(text, nil)
	assert(string.find(problem, "day", 1, true), problem)

	screen.open("events")
	screen.press(nil, "Party")
	screen.press(nil, "Pause")
	expect(query(screen.world, screen.people.olga, "events").Events[1].IsPaused, true)
	screen.press(nil, "Let it go on")
	expect(query(screen.world, screen.people.olga, "events").Events[1].IsPaused, false)
	screen.press(nil, "Run now")
	screen.world:run(1)
	expect(query(screen.world, screen.people.olga, "events").Events[1].Last.Ok, true)
end)

test("people see the tabs that they may use", function()
	local screen = start({ "savecommand new 0 ourparty - night" }, { as = "mia" })
	screen.open("events")
	screen.see(nil, "First in the command bar")
	expect(screen.find("events", "Events"), nil, "the tab with events")
	expect(screen.find("commands", "Commands"), nil, "the tab with commands")
end)

Harness.finish()
