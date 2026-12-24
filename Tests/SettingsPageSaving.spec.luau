--[[
	Collecting changes on the page for the settings of the experience, reviewing them, and saving them for this place or
	for all.
]]

local Harness = require("./Harness")
local SettingsClient = require("./SettingsClient")
local SettingsServer = require("./SettingsServer")

local Enum = Harness.types.Enum
local test = Harness.test
local expect = SettingsClient.expect
local start = SettingsClient.start
local find = SettingsClient.find
local says = SettingsClient.says
local button = SettingsClient.button
local press = SettingsClient.press
local open = SettingsClient.open
local show = SettingsClient.show
local countDrafts = SettingsClient.countDrafts

------------------------------------------------------------------------------------------ saving

test("changes wait in a bar until they are saved or discarded", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	show(world, client, store, "interface")
	assert(not button(client, "Discard"), "there is a bar without changes")
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.Set("Moderation.WarningDays", 30)
	end)
	world:run(1)
	assert(says(client, "2 changes not saved"), "it doesn't say how many")
	expect(SettingsServer.saved(world), nil, "saved")
	-- They stay while the panel is closed.
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(says(client, "2 changes not saved"), "closing the panel lost them")
	press(world, client, "Discard")
	if button(client, "Discard them") then
		press(world, client, "Discard them")
	end
	expect(countDrafts(store), 0, "changes")
	assert(not button(client, "Discard"), "the bar stays")
	expect(SettingsServer.saved(world), nil, "saved")
	world:assertNoErrors()
end)

test("a review shows what happens, and one choice saves for this place or for all", function()
	for _, case in
		{
			{ Card = nil, Save = "Save for this place", Said = "Saved for this place", In = "place" },
			{ Card = "All places", Save = "Save for all places", Said = "Saved for all places", In = "all" },
		}
	do
		local world, client, get, grace, store = start()
		open(world, client, get)
		show(world, client, store, "interface")
		client:run(function()
			store.Set("Interface.Prefix", "!")
		end)
		world:run(1)
		press(world, client, "Review and save")
		world:run(2)
		assert(
			says(client, "Prefix") and says(client, "Now") and says(client, "Then"),
			"the change is not shown"
		)
		assert(says(client, "Counts at once"), "it doesn't say when it counts")
		if case.Card then
			press(world, client, case.Card, find(client, "Targets"))
			world:run(2)
		end
		press(world, client, case.Save)
		world:run(3)
		assert(says(client, case.Said), `it doesn't say "{case.Said}"`)
		assert(says(client, "Other servers follow within seconds, at the latest in six minutes."))
		expect(countDrafts(store), 0, "changes")
		local value = SettingsServer.read(world, grace).Values["Interface.Prefix"]
		expect(value.Place ~= nil, case.In == "place", "saved for the place")
		expect(value.All ~= nil, case.In == "all", "saved for all")
		expect(SettingsServer.module(world, "Settings").Interface.Prefix, "!", "what counts")
		press(world, client, "Undo", find(client, "SaveBar"))
		world:run(3)
		expect(store.Page:get(), "review", "page after undoing")
		press(world, client, "Save", find(client, "SaveBar"))
		world:run(3)
		expect(SettingsServer.module(world, "Settings").Interface.Prefix, ";", "what counts after undoing")
		world:assertNoErrors()
	end
end)

test("what is dangerous is asked about, and refusing it saves nothing", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	client:run(function()
		store.Set("AntiCheat.Enabled", false)
		store.OpenReview()
	end)
	world:run(3)
	press(world, client, "Save for this place")
	assert(says(client, "Save this anyway?"), "nothing is asked")
	press(world, client, "Cancel")
	world:run(1)
	expect(SettingsServer.saved(world), nil, "saved")
	press(world, client, "Save for this place")
	press(world, client, "Save anyway")
	world:run(3)
	expect(SettingsServer.module(world, "Settings").AntiCheat.Enabled, false, "what counts")
	world:assertNoErrors()
end)

test("what the server refuses is said, stays changed, and can't be saved", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	client:run(function()
		-- Two roles at the same level.
		store.Set("Roles.helper.Level", 200)
		store.OpenReview()
	end)
	world:run(3)
	assert(says(client, "Something is in the way"), "it isn't said")
	assert(says(client, "Not possible like this"))
	expect(button(client, "Save for this place").Interactable, false, "whether it can be saved")
	expect(countDrafts(store), 1, "changes")
	world:assertNoErrors()
end)

test("a lost answer isn't taken for a failure, and trying again saves nothing twice", function()
	local world, client, get, grace, store = start()
	open(world, client, get)
	local Net = get("Stores/Net")
	local ask = Net.Settings
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.OpenReview()
	end)
	world:run(3)
	-- Nothing arrives.
	Net.Settings = function(action, params)
		if action == "save" then
			return false, "The server didn't answer. Try again."
		end
		return ask(action, params)
	end
	press(world, client, "Save for this place")
	world:run(3)
	assert(says(client, "Not saved") and button(client, "Try again"), "the failure is not said")
	expect(countDrafts(store), 1, "changes")
	-- It arrives, and only the answer is lost.
	Net.Settings = function(action, params)
		local ok, answer = ask(action, params)
		if action == "save" then
			return false, "The server didn't answer. Try again."
		end
		return ok, answer
	end
	press(world, client, "Try again")
	world:run(10)
	assert(says(client, "Saved for this place"), "it was saved and not noticed")
	expect(#SettingsServer.read(world, grace).Past, 1, "times saved")
	world:assertNoErrors()
end)

test("somebody else's change meanwhile is shown, and one's own stays until it is decided", function()
	local world, client, get, grace, store = start()
	open(world, client, get)
	client:run(function()
		store.Set("Moderation.WarningsBeforeKick", 6)
	end)
	world:run(1)
	SettingsServer.save(world, grace, { { "Moderation.WarningsBeforeKick", 4 } }, "place")
	world:run(3)
	client:run(store.OpenReview)
	world:run(3)
	assert(says(client, "Changed by somebody else"), "it isn't said")
	press(world, client, "Keep mine")
	world:run(3)
	assert(not says(client, "Changed by somebody else"), "the decision doesn't count")
	press(world, client, "Save for this place")
	world:run(3)
	expect(SettingsServer.module(world, "Settings").Moderation.WarningsBeforeKick, 6, "what counts")
	world:assertNoErrors()
end)

test("during a safe start things can only be put back", function()
	local stores = {}
	local world, _, _, grace = start({ datastores = stores })
	SettingsServer.save(world, grace, { { "Moderation.WarningDays", 90 } }, "place")
	world:shutdown()
	local other, client, get, _, store = start({
		datastores = stores,
		configure = function(config)
			config.InGameSettings.IgnoreSaved = true
		end,
	})
	open(other, client, get)
	expect(store.View:get().Snapshot.State, "safe", "state")
	assert(says(client, "Safe start"), "it isn't said")
	client:run(function()
		store.Set("Interface.Prefix", "!")
	end)
	expect(countDrafts(store), 0, "changes")
	show(other, client, store, "history")
	press(other, client, "Put it back")
	other:run(3)
	press(other, client, "Save", find(client, "SaveBar"))
	other:run(3)
	expect(
		SettingsServer.read(other, grace and other.game.Players:GetPlayers()[1]).Values["Moderation.WarningDays"].Place,
		nil
	)
	other:assertNoErrors()
end)

test("a save that takes long says so, and is noticed even if its answer never comes", function()
	local world, client, get, grace, store = start()
	open(world, client, get)
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.OpenReview()
	end)
	world:run(3)
	local Net = get("Stores/Net")
	local ask = Net.Settings
	local isLost = true
	Net.Settings = function(action, params)
		local ok, answer = ask(action, params)
		while action == "save" and isLost do
			client:env().task.wait(1)
		end
		return ok, answer
	end
	press(world, client, "Save for this place")
	world:run(9)
	assert(says(client, "Saving for this place") and not says(client, "This takes longer than usual."))
	world:run(12)
	assert(says(client, "Saved for this place"), "it is saved and the page still waits")
	expect(#SettingsServer.read(world, grace).Past, 1, "times saved")
	isLost = false
	world:run(3)
	world:assertNoErrors()
end)

test("a save that hangs can be tried again, and is only saved once", function()
	local world, client, get, _, store = start()
	open(world, client, get)
	local Store = SettingsServer.module(world, "Store")
	local update = Store.Update
	local isStuck = true
	Store.Update = function(key, ...)
		while key == "settings" and isStuck do
			world.scheduler:wait(1)
		end
		return update(key, ...)
	end
	client:run(function()
		store.Set("Interface.Prefix", "!")
		store.OpenReview()
	end)
	world:run(3)
	press(world, client, "Save for this place")
	world:run(18)
	assert(says(client, "This takes longer than usual."), "it doesn't say that it takes long")
	world:run(80, 0.5)
	assert(says(client, "Not saved") and button(client, "Try again"), "it waits forever")
	expect(countDrafts(store), 1, "changes")
	press(world, client, "Try again")
	world:run(4)
	isStuck = false
	world:run(8)
	assert(says(client, "Saved for this place"), "it isn't saved")
	expect(SettingsServer.saved(world).Rev, 1, "times saved")
	world:assertNoErrors()
end)

test("what is saved for this place can be used in all of them", function()
	local world, client, get, grace, store = start()
	SettingsServer.save(world, grace, { { "Interface.Prefix", "!" } }, "place")
	open(world, client, get)
	show(world, client, store, "interface", "Interface.Prefix")
	world:run(1)
	press(world, client, "Use in all", SettingsClient.row(client, "Interface.Prefix"))
	assert(says(client, "Not saved yet. The same value, but for all places."), "nothing is drafted")
	press(world, client, "Review and save")
	world:run(3)
	expect(store.To:get(), "all", "where it is saved")
	assert(says(client, "!, in all places"), "the review doesn't say what changes")
	press(world, client, "This place", find(client, "Targets"))
	world:run(2)
	assert(
		says(client, "This place has all of this already. Choose all places to have it everywhere."),
		"it doesn't say why there is nothing to save"
	)
	press(world, client, "All places", find(client, "Targets"))
	world:run(2)
	press(world, client, "Save for all places")
	world:run(3)
	local value = SettingsServer.read(world, grace).Values["Interface.Prefix"]
	expect(value.All and value.All.V, "!", "saved for all")
	expect(value.Place, nil, "saved for the place")
	world:assertNoErrors()
end)

Harness.finish()
