--[[
	The page for the settings of the experience: roles, what they can use, the search, history and export, phones, and
	that nothing keeps running.
]]

local fs = require("@lune/fs")

local Harness = require("./Harness")
local SettingsClient = require("./SettingsClient")
local SettingsServer = require("./SettingsServer")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
local test = Harness.test
local expect = SettingsClient.expect
local start = SettingsClient.start
local panel = SettingsClient.panel
local find = SettingsClient.find
local says = SettingsClient.says
local button = SettingsClient.button
local press = SettingsClient.press
local open = SettingsClient.open
local show = SettingsClient.show
local row = SettingsClient.row
local countDrafts = SettingsClient.countDrafts

local PORTRAIT = Vector2.new(390, 844)

---------------------------------------------------------------------------------------- roles

test("a new role is made between two others, and deleting it again leaves nothing", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "roles")
	press(world, client, "New role")
	client:type(find(client, "New"):FindFirstChildWhichIsA("TextBox", true), "Trial Mod")
	world:run(0.5)
	press(world, client, "Helper", find(client, "New"))
	press(world, client, "Create role")
	expect(store.Page:get(), "roles/trialmod", "page")
	local drafts = store.Drafts:get()
	expect(drafts["Roles.trialmod.Exists"].Value, true, "exists")
	expect(drafts["Roles.trialmod.Level"].Value, 150, "level")
	expect(drafts["Roles.trialmod.Inherits"].Value, "helper", "inherits")
	expect((store.Count(store.View:get())), 1, "changes that are counted")
	client:run(function()
		store.DeleteRole("trialmod")
	end)
	expect(countDrafts(store), 0, "changes")
	world:assertNoErrors()
end)

test("a tick says what a role can use, whatever the reason is", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	local Rights = get("Panel/GameSettings/Rights")
	client:run(function()
		-- Helpers inherit this from players.
		Rights.Set(store.View:get(), "helper", { "general.help" }, false)
	end)
	local list = store.Drafts:get()["Roles.helper.Permissions"].Value
	assert(table.find(list, "-general.help"), "it isn't taken away")
	client:run(function()
		Rights.Set(store.View:get(), "helper", { "general.help" }, true)
	end)
	expect(countDrafts(store), 0, "changes after ticking it again")

	show(world, client, store, "commands/kick")
	world:run(1)
	client:click(find(client, "Roles"):FindFirstChild("player"))
	world:run(1)
	assert(
		table.find(store.Drafts:get()["Roles.player.Permissions"].Value, "moderation.kick"),
		"nothing changed"
	)
	assert(says(client, "New", find(client, "Roles")), "it isn't marked")
	-- The highest role keeps everything.
	local owner = find(client, "Roles"):FindFirstChild("owner")
	assert(owner.Interactable == false and says(client, "Always", owner))
	world:assertNoErrors()
end)

test("changing ticks never changes what isn't asked for", function()
	local world, client, get = start()
	local Ticks = get("Panel/GameSettings/Ticks")
	local Grants = client:require(world.game.ReplicatedStorage.Keystone.Shared.Grants)
	local random = Harness.types.Random.new(7)
	local everything = { "roles", "code.server", "code.client" }
	for _, category in { "a", "b", "c" } do
		for index = 1, 5 do
			table.insert(everything, `{category}.{index}`)
		end
	end
	for permission in Grants.EXPLICIT do
		table.insert(everything, permission)
	end
	local entries = table.clone(everything)
	table.move({ "a.*", "b.*", "c.*", "*", "later.*", "unknown.thing" }, 1, 6, #entries + 1, entries)
	for round = 1, 250 do
		local roles = {}
		for index, id in { "low", "middle", "high" } do
			local list = {}
			for _ = 1, random:NextInteger(0, 5) do
				local entry = entries[random:NextInteger(1, #entries)]
				table.insert(list, if random:NextNumber() < 0.3 then `-{entry}` else entry)
			end
			roles[index] =
				{ Id = id, Permissions = list, Inherits = ({ nil, "low", "middle" } :: any)[index] }
		end
		local id = roles[random:NextInteger(1, 3)].Id
		local chosen = {}
		if random:NextNumber() < 0.5 then
			local category = ({ "a", "b", "c" })[random:NextInteger(1, 3)]
			for index = 1, 5 do
				chosen[index] = `{category}.{index}`
			end
		else
			chosen[1] = everything[random:NextInteger(1, #everything)]
		end
		local isOn = random:NextNumber() < 0.5
		local list = Ticks.Set(roles, id, everything, chosen, isOn)
		local after = {}
		for index, role in roles do
			after[index] = if role.Id == id
				then { Id = id, Inherits = role.Inherits, Permissions = list }
				else role
		end
		local old, new = Grants.Compile(roles), Grants.Compile(after)
		for _, permission in everything do
			local wanted = Grants.Has(old, id, permission)
			if table.find(chosen, permission) then
				wanted = isOn
			end
			expect(Grants.Has(new, id, permission), wanted, `round {round}, {permission} of {id}`)
		end
	end
end)

------------------------------------------------------------------------------------- finding things

test("a search finds settings, roles and commands, and leads to them", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	local List = get("Panel/GameSettings/List")
	local function first(text)
		local result = List.Find(store.View:get(), text)[1]
		return if result then result.Path or result.Page else nil
	end
	expect(first("kick"), "commands/kick", "a command by its name")
	expect(first("command prefix"), "Interface.Prefix", "a setting by a word of its group")
	expect(first("Moderation.WarningDays"), "Moderation.WarningDays", "a setting by its path")
	expect(first("helper"), "roles/helper", "a role")
	expect(first("frobnicate"), nil, "nothing")
	local box = panel(client):FindFirstChildWhichIsA("TextBox", true)
	for _, object in panel(client):GetDescendants() do
		if object:IsA("TextBox") and object.PlaceholderText == "Search settings" then
			box = object
		end
	end
	client:type(box, "forgotten")
	world:run(0.6)
	client:click(says(client, "Warnings are forgotten after", find(client, "Results")))
	world:run(1.5)
	expect(store.Page:get(), "moderation", "page")
	assert(client:isVisible(row(client, "Moderation.WarningDays")), "it isn't in sight")
	client:run(function()
		store.Search:set("frobnicate")
	end)
	world:run(0.6)
	assert(says(client, 'Nothing matches "frobnicate"'))
	world:assertNoErrors()
end)

test("a search goes by what people call things, and has settings before commands", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	local List = get("Panel/GameSettings/List")
	local view = store.View:get()
	for text, path in
		{
			hotkey = "Interface.CommandBarKey",
			["dark mode"] = "Interface.Theme",
			alt = "Moderation.BanAltAccounts",
			hacker = "AntiCheat.Enabled",
			["log length"] = "Limits.LogLength",
			siren = "NukeSiren",
		}
	do
		local result = List.Find(view, text)[1]
		expect(result and result.Path, path, `what "{text}" finds`)
	end
	for text, page in
		{
			["add admin"] = "roles",
			gamepass = "roles",
			["group rank"] = "roles",
			permissions = "roles",
			cooldown = "commands",
			backup = "export",
			revert = "history",
			animations = "own",
		}
	do
		local isFound = false
		for index, result in List.Find(view, text) do
			isFound = isFound or (index <= 5 and result.Page == page and not result.Path)
		end
		assert(isFound, `"{text}" doesn't find {page}`)
	end
	local wasCommand = false
	for _, result in List.Find(view, "chat") do
		local isCommand = string.match(result.Page, "^commands/") ~= nil
		assert(isCommand or not wasCommand, `{result.Title} comes after a command`)
		wasCommand = isCommand
	end
	world:assertNoErrors()
end)

test("the history lists changes and undoes them, and the export has the values", function()
	local world, client, get, grace, store = start()
	SettingsServer.save(world, grace, { { "Moderation.WarningDays", 180 } }, "all")
	SettingsServer.save(
		world,
		grace,
		{ { "Interface.Prefix", "!" }, { "Commands.fly.Cooldown", 30 } },
		"place"
	)
	open(world, client, get)
	show(world, client, store, "history")
	assert(says(client, "2 settings saved for this place."), "the place is not counted")
	assert(says(client, "1 setting saved for all places."), "all places are not counted")
	local ConfigText = get("Panel/GameSettings/ConfigText")
	local text = ConfigText.Write(store.View:get(), true)
	for _, line in
		{
			'Config.Interface.Prefix = "!"',
			"Config.Moderation.WarningDays = 180",
			"Config.Commands = { fly = { Cooldown = 30 } }",
		}
	do
		assert(string.find(text, line, 1, true), `"{line}" is missing in\n{text}`)
	end
	assert(not string.find(text, "Config.Roles", 1, true), "roles that nobody changed are in it")
	press(world, client, "Undo", find(client, "Changes"))
	world:run(3)
	expect(store.Page:get(), "review", "page")
	press(world, client, "Save", find(client, "SaveBar"))
	world:run(3)
	expect(SettingsServer.module(world, "Settings").Interface.Prefix, ";", "what counts")
	expect(SettingsServer.module(world, "Settings").Moderation.WarningDays, 180, "what was saved before")
	world:assertNoErrors()
end)

test("the export of everything says the same as what counts", function()
	local world, client, get, grace, store = start()
	SettingsServer.save(world, grace, {
		{ "Rules", { 'Say "hello".', "No \\ here" } },
		{ "Interface.Accent", "#112233" },
		{ "Roles.helper.Members.Users", { 10, 11 } },
		{ "Commands.kick.Disabled", true },
	}, "place")
	open(world, client, get)
	local text = get("Panel/GameSettings/ConfigText").Write(store.View:get(), false)
	local source, times = string.gsub(fs.readFile("src/Config.luau"), "return Config%s*$", function()
		return `{text}\nreturn Config\n`
	end)
	expect(times, 1, "places to paste it at")
	local config = client:execute(source)
	expect(config.Rules[1], 'Say "hello".', "a text with quotes")
	expect(config.Rules[2], "No \\ here", "a text with a backslash")
	expect(config.Interface.Accent, "#112233", "a colour")
	expect(config.Commands.kick.Disabled, true, "a command")
	expect(#config.Roles, 5, "roles")
	for _, role in config.Roles do
		if role.Id == "helper" then
			expect(table.concat(role.Members.Users, " "), "10 11", "people")
			expect(role.Level, 100, "level")
		end
	end
	world:assertNoErrors()
end)

test("the export keeps long IDs, and a text can't add code to it", function()
	local world, client, get, grace, store = start()
	-- IDs of new sounds and meshes have 15 digits.
	local id = 117023139832275
	local nasty = '" .. error("x") .. "]] \\" --[[ `{1}`'
	SettingsServer.save(world, grace, {
		{ "NukeSiren", id },
		{ "Rules", { nasty } },
		{ "Roles.helper.Name", 'He"lper\\' },
	}, "all")
	open(world, client, get)
	local text = get("Panel/GameSettings/ConfigText").Write(store.View:get(), true)
	expect(string.match(text, "Config%.NukeSiren = (%S+)"), "117023139832275", "the ID")
	local config = client:execute(`local Config = \{\}\n{text}\nreturn Config`)
	expect(config.Rules[1], nasty, "the text")
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------- phones and rest

test("on a phone the list comes first, and one goes back step by step", function()
	local world, client, get, _, store = start({ platform = "touch", viewport = PORTRAIT })
	open(world, client, get)
	assert(says(client, "Settings") and says(client, "Just for you") and not says(client, "Animations"))
	press(world, client, "Interface", find(client, "Groups"))
	assert(says(client, "Key for flight") or says(client, "Theme"), "the group did not open")
	client:run(function()
		store.Set("Interface.Theme", "Paper")
	end)
	world:run(1)
	press(world, client, "Review", find(client, "SaveBar"))
	world:run(2)
	local save = button(client, "Save for this place") or error("it can't be saved")
	local low, high = save.AbsolutePosition.Y + save.AbsoluteSize.Y, PORTRAIT.Y
	assert(low <= high and save.AbsoluteSize.Y >= 44, "the button is hard to reach")
	client:run(store.CloseReview)
	world:run(1)
	expect(store.Page:get(), "interface", "page after the review")
	world:assertNoErrors()
end)

test("a place with a value of its own keeps it, unless the box says that it takes the new one", function()
	local stores, bus = {}, {}
	local arena, arenaPlayer = SettingsServer.withCreator({ datastores = stores, bus = bus, placeId = 200 })
	SettingsServer.save(arena, arenaPlayer, { { "Moderation.WarningsBeforeKick", 9 } }, "place")
	local world, client, get, _, store =
		start({ datastores = stores, bus = bus, places = { [200] = "Arena" } })
	open(world, client, get)
	client:run(function()
		store.Set("Moderation.WarningsBeforeKick", 4)
		store.OpenReview()
		store.SaveFor("all")
	end)
	world:run(4)
	assert(says(client, "Places with values of their own"), "the other place is not mentioned")
	client:click(find(client, "200"))
	world:run(3)
	press(world, client, "Save for all places")
	if button(client, "Save anyway") then
		press(world, client, "Save anyway")
	end
	world:run(4)
	expect(countDrafts(store), 0, "changes")
	local saved = SettingsServer.saved(world)
	expect(saved.All["Moderation.WarningsBeforeKick"].V, 4, "for all places")
	local other = saved.Places["200"]
	expect(other and other["Moderation.WarningsBeforeKick"], nil, "for the other place")
	world:assertNoErrors()
end)

test("without animations everything is still there", function()
	local world, client, get, _, store = start()
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	world:run(0.5)
	open(world, client, get)
	for _, page in { "interface", "roles", "roles/helper", "commands/kick", "history" } do
		show(world, client, store, page)
	end
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.OpenReview()
	end)
	world:run(3)
	assert(says(client, "Review and save") and button(client, "Save for this place"))
	press(world, client, "Keep editing")
	assert(says(client, "1 change not saved"))
	world:assertNoErrors()
end)

test("Escape goes back one step before it closes the panel", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "roles/helper")
	client:run(function()
		store.Set("Roles.helper.Name", "Guide")
		store.OpenReview()
	end)
	world:run(1)
	client:tapKey(Enum.KeyCode.Escape)
	world:run(1)
	expect(store.Page:get(), "roles/helper", "after the review")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(1)
	expect(store.Page:get(), "roles", "after the role")
	assert(says(client, "Roles and staff"), "the panel closed")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(1)
	assert(not says(client, "Roles and staff"), "the panel is still open")
	world:assertNoErrors()
end)

test("nothing moves once it is at rest, and nothing is left when it is built again", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	local Motion = get("Theme/Motion")
	for _, page in
		{ "own", "interface", "roles", "roles/helper", "commands", "commands/kick", "history", "export" }
	do
		show(world, client, store, page)
		world:run(1.5)
		expect(Motion.activeCount(), 0, `moving springs on {page}`)
	end
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.OpenReview()
	end)
	world:run(3)
	expect(Motion.activeCount(), 0, "moving springs in the review")
	client:run(function()
		get("Stores/Runner").Run("theme paper")
	end)
	world:run(3)
	expect(store.Page:get(), "review", "page in the new theme")
	assert(says(client, "1 change"), "the bar is gone")
	client:tapKey(Enum.KeyCode.F4)
	world:run(1.5)
	expect(Motion.activeCount(), 0, "moving springs after closing")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- gamepads

--- Whether what is selected with a gamepad is in an object.
local function isIn(world, client, object)
	return client:run(function()
		local selected = world:service("GuiService").SelectedObject
		return selected ~= nil and object ~= nil and selected:IsDescendantOf(object)
	end)
end

test("with a gamepad, B goes back one step, and something stays selected on the way", function()
	local world, client, get, _, store = start({ platform = "gamepad" })
	open(world, client, get)
	local guiService = world:service("GuiService")
	local detail = find(client, "DetailPane")
	show(world, client, store, "roles")
	client:run(function()
		guiService.SelectedObject = find(client, "helper")
		store.Page:set("roles/helper")
	end)
	world:run(2)
	assert(isIn(world, client, detail), "nothing of the page is selected")
	client:tapKey(Enum.KeyCode.ButtonB)
	world:run(2)
	expect(store.Page:get(), "roles", "page after B")
	assert(get("Stores/Windows").PanelOpen:get(), "B closed the panel")
	assert(isIn(world, client, detail), "nothing is selected after going back")
	client:tapKey(Enum.KeyCode.ButtonB)
	world:run(1)
	assert(not get("Stores/Windows").PanelOpen:get(), "B doesn't close it from a page of the list")
	world:assertNoErrors()
end)

test("with a gamepad, what is selected doesn't get lost when it goes away", function()
	local world, client, get, _, store = start({ platform = "gamepad" })
	open(world, client, get)
	local guiService = world:service("GuiService")
	show(world, client, store, "interface", "Interface.Prefix")
	client:run(function()
		store.Set("Interface.Prefix", "!")
	end)
	world:run(1)
	local line = row(client, "Interface.Prefix")
	client:run(function()
		guiService.SelectedObject = button(client, "Undo", line)
	end)
	world:run(0.2)
	client:run(function()
		store.Undo("Interface.Prefix")
	end)
	world:run(1)
	assert(isIn(world, client, find(client, "DetailPane")), "nothing is selected any more")
	-- Whoever ends it themselves meant it.
	client:run(function()
		guiService.SelectedObject = nil
	end)
	world:run(1)
	assert(not isIn(world, client, panel(client)), "it is selected again after ending it")
	world:assertNoErrors()
end)

test("with a gamepad a key is typed, and closing the panel ends waiting for one", function()
	local world, client, get, _, store = start({ platform = "gamepad" })
	open(world, client, get)
	show(world, client, store, "interface", "Interface.PanelKey")
	world:run(1)
	local box = row(client, "Interface.PanelKey"):FindFirstChildWhichIsA("TextBox", true)
	assert(client:isVisible(box), "there is nothing to type into")
	client:run(function()
		box:CaptureFocus()
		box.Text = "F6"
	end)
	world:run(0.5)
	expect(store.Drafts:get()["Interface.PanelKey"].Value, "F6", "key")

	local other, desktop, getOther, _, page = start()
	open(other, desktop, getOther)
	show(other, desktop, page, "interface", "Interface.PanelKey")
	other:run(1)
	desktop:click(row(desktop, "Interface.PanelKey"):FindFirstChildWhichIsA("TextButton", true))
	other:run(0.3)
	local Windows = getOther("Stores/Windows")
	expect(Windows.Capturing:get(), true, "whether it waits")
	desktop:run(Windows.ClosePanel)
	other:run(1)
	expect(Windows.Capturing:get(), false, "whether it still waits")
	desktop:tapKey(Enum.KeyCode.F4)
	other:run(1)
	assert(Windows.PanelOpen:get(), "the panel's key does nothing any more")
	expect(countDrafts(page), 0, "changes")
	world:assertNoErrors()
	other:assertNoErrors()
end)

Harness.finish()
