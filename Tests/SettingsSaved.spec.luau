--[[
	Settings that the creator saves in the game: for this place and for all, in several servers, and when the data
	store fails. SettingsLive.spec is about what single settings do then, and SettingsAbuse.spec about everyone else.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")
local test = Harness.test

local module, read, save, trySave, review, has, saved, join =
	SettingsServer.module,
	SettingsServer.read,
	SettingsServer.save,
	SettingsServer.trySave,
	SettingsServer.review,
	SettingsServer.has,
	SettingsServer.saved,
	SettingsServer.join

local function prefix(world)
	return module(world, "Settings").Interface.Prefix
end

--- Several servers of one experience, each with its creator in it.
local function servers(places, options)
	local datastores, bus = {}, {}
	local worlds, graces = {}, {}
	for index, place in places do
		local own = table.clone(options or {})
		own.datastores, own.bus, own.placeId = datastores, bus, place
		worlds[index], graces[index] = SettingsServer.withCreator(own)
	end
	return worlds, graces
end

local function runAll(worlds, seconds)
	for _ = 1, seconds do
		for _, world in worlds do
			world:run(1)
		end
	end
end

local function counts(snapshot, path)
	local value = snapshot.Values[path]
	if value.Place and not value.Place.Unused then
		return value.Place.V, "place"
	elseif value.All and not value.All.Unused then
		return value.All.V, "all"
	end
	return value.Config.V, "config"
end

test("the page gets every setting with where it comes from", function()
	local world, grace = SettingsServer.withCreator({
		products = { [100] = { Name = "Arena", AssetTypeId = 9 } },
	})
	local snapshot = read(world, grace)
	assert(snapshot.State == "ready" and snapshot.Place.Name == "Arena" and snapshot.Place.Id == "100")
	local outline = snapshot.Outline
	assert(#outline.Options > 40 and #outline.Groups == 13 and #outline.Commands > 100)
	for _, option in outline.Options do
		assert(snapshot.Values[option.Path], option.Path)
	end
	for _, role in snapshot.Roles do
		for name in outline.RoleFields do
			assert(snapshot.Values[`Roles.{role.Id}.{name}`], `{role.Id} {name}`)
		end
	end
	local value, from = counts(snapshot, "Interface.Prefix")
	assert(value == ";" and from == "config" and snapshot.Values["Interface.Prefix"].IsSet)
	assert(#snapshot.Values["Roles.admin.Members.Users"].Config.V == 1)
	-- It is only sent again when there is something new in it.
	local again = SettingsServer.get(world, grace, "read", { Outline = outline.Id })
	assert(again.Outline == nil)
	world:assertNoErrors()
end)

test("a change counts at once and in later servers, for this place only or for all", function()
	local worlds, graces = servers({ 100, 200 })
	local snapshot = save(worlds[1], graces[1], { { "Interface.Prefix", "!" } }, "place")
	assert(prefix(worlds[1]) == "!")
	local value, from = counts(snapshot, "Interface.Prefix")
	assert(value == "!" and from == "place")
	runAll(worlds, 5)
	assert(prefix(worlds[2]) == ";", "another place took it over")

	snapshot = save(worlds[2], graces[2], { { "Interface.Prefix", "?" } }, "all")
	assert(prefix(worlds[2]) == "?")
	runAll(worlds, 5)
	assert(prefix(worlds[1]) == "!", "the place has its own value")
	assert(snapshot.Others["100"] == 1)

	-- What is saved for a place wins over what is saved for all, also in a new server.
	local later = SettingsServer.new({ datastores = worlds[1].datastores })
	assert(prefix(later) == "!")
	later:shutdown()
	for _, world in worlds do
		world:assertNoErrors()
	end
end)

test("saving for all places takes this place's own value away, so that the new one counts here", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" } }, "place")
	local answer = review(world, grace, { { "Interface.Prefix", "?" } }, "all")
	assert(#answer.Changes == 2 and answer.Changes[2].Why and answer.Changes[2].In == "100")
	local snapshot = save(world, grace, { { "Interface.Prefix", "?" } }, "all")
	assert(prefix(world) == "?" and snapshot.Values["Interface.Prefix"].Place == nil)
	world:assertNoErrors()
end)

test("other places keep their own values, unless they are named", function()
	local worlds, graces = servers({ 100, 200 })
	save(worlds[1], graces[1], { { "Interface.Prefix", "!" }, { "Limits.MaxChain", 3 } }, "place")
	runAll(worlds, 5)
	local answer = review(worlds[2], graces[2], { { "Interface.Prefix", "?" } }, "all")
	assert(
		#answer.Keeps == 1
			and answer.Keeps[1].Place == "100"
			and answer.Keeps[1].Paths[1] == "Interface.Prefix"
	)
	save(worlds[2], graces[2], { { "Interface.Prefix", "?" } }, "all", { Others = { "100" } })
	runAll(worlds, 6)
	assert(prefix(worlds[1]) == "?")
	assert(module(worlds[1], "Settings").Limits.MaxChain == 3, "something else went with it")
end)

test("putting back one, or all, goes back to the level below", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" }, { "Limits.MaxChain", 3 } }, "all")
	save(world, grace, { { "Interface.Prefix", "?" } }, "place")
	assert(prefix(world) == "?")
	save(world, grace, { { "Interface.Prefix", Reset = true, In = "100" } }, "place")
	assert(prefix(world) == "!")
	save(world, grace, {
		{ "Interface.Prefix", Reset = true, In = "all" },
		{ "Limits.MaxChain", Reset = true, In = "all" },
	}, "place")
	assert(prefix(world) == ";" and module(world, "Settings").Limits.MaxChain == 8)
	assert(next(saved(world).All) == nil and next(saved(world).Places) == nil)
	world:assertNoErrors()
end)

test("a safe start ignores what is saved, and lets the creator put it back", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" }, { "Roles.admin.Members.Users", {} } }, "all")
	local safe, again = SettingsServer.withCreator({
		datastores = world.datastores,
		configure = function(config)
			config.InGameSettings.IgnoreSaved = true
		end,
	})
	assert(prefix(safe) == ";" and #module(safe, "Settings").Roles == 5)
	local snapshot = read(safe, again)
	assert(
		snapshot.State == "safe" and snapshot.Obstacle and snapshot.Values["Interface.Prefix"].All.V == "!"
	)
	local answer = trySave(safe, again, { { "Interface.Prefix", "?" } }, "all")
	assert(not answer.Saved and has(answer.Review.Problems, "Safe start"))
	save(safe, again, { { "Interface.Prefix", Reset = true, In = "all" } })
	assert(saved(safe).All["Interface.Prefix"] == nil and saved(safe).All["Roles.admin.Members.Users"])
end)

test("everyone who has the page open hears of a change, and nobody else", function()
	local worlds, graces = servers({ 100, 100 }, {
		configure = function(config)
			config.InGameSettings.Users = { 12 }
		end,
	})
	local eve = join(worlds[2], "Eve", 12)
	local bob = join(worlds[2], "Bob", 10)
	read(worlds[2], graces[2])
	local from = #worlds[2].traffic
	save(worlds[1], graces[1], { { "Interface.Prefix", "!" } }, "all")
	runAll(worlds, 5)
	assert(prefix(worlds[2]) == "!")
	local told = {}
	for index = from + 1, #worlds[2].traffic do
		local entry = worlds[2].traffic[index]
		if entry.arguments[1] == "settings" then
			table.insert(told, entry)
		end
	end
	assert(#told == 1, `{#told} messages`)
	assert(told[1].player == "Grace", told[1].player)
	assert(told[1].arguments[2].Stamp == read(worlds[2], graces[2]).Stamp)
	assert(eve.Parent and bob.Parent)
end)

test("a lost message only delays a change", function()
	local worlds, graces = servers({ 100, 100 })
	worlds[2].bus, worlds[1].bus = {}, {}
	save(worlds[1], graces[1], { { "Interface.Prefix", "!" } }, "place")
	worlds[2]:run(20)
	assert(prefix(worlds[2]) == ";")
	worlds[2]:run(361, 0.5)
	assert(prefix(worlds[2]) == "!")
end)

test("two servers can't save over each other without somebody seeing it", function()
	local worlds, graces = servers({ 100, 100 })
	local first, second = read(worlds[1], graces[1]), read(worlds[2], graces[2])
	save(worlds[1], graces[1], { { "Interface.Prefix", "!" } }, "place")
	-- The second one doesn't know yet, since it hasn't run.
	local answer = SettingsServer.get(
		worlds[2],
		graces[2],
		"save",
		SettingsServer.build(second, { { "Interface.Prefix", "?" } }, "place", { Stamp = first.Stamp })
	)
	assert(not answer.Saved and answer.Message and #answer.Review.Conflicts == 1)
	assert(answer.Review.Conflicts[1].Cell.V == "!" and not answer.Review.CanSave)
	assert(answer.Snapshot.Stamp ~= second.Stamp)
	-- Having seen it, the same change goes through.
	local rev = answer.Review.Conflicts[1].Cell.R
	save(worlds[2], graces[2], { { "Interface.Prefix", "?", Seen = { All = 0, Place = rev } } }, "place")
	assert(prefix(worlds[2]) == "?" and saved(worlds[2]).Rev == 2)

	-- Different settings don't get in each other's way, but the review has to be a new one.
	local stale = read(worlds[1], graces[1])
	save(worlds[2], graces[2], { { "Limits.MaxChain", 3 } }, "place")
	answer = SettingsServer.get(
		worlds[1],
		graces[1],
		"save",
		SettingsServer.build(stale, { { "Limits.LogLength", 100 } }, "place", { Stamp = "0:" })
	)
	assert(not answer.Saved and #answer.Review.Conflicts == 0 and answer.Review.CanSave)
	save(worlds[1], graces[1], { { "Limits.LogLength", 100 } }, "place")
	assert(saved(worlds[1]).Rev == 4)
end)

test("a data store that is down when a server starts leaves Config.luau, until it is back", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" }, { "Roles.admin.Members.Users", {} } }, "all")

	local later = Harness.new({
		datastores = world.datastores,
		creatorId = 1,
		placeId = 100,
		configure = function(config)
			config.Roles[2].Members.Users = { 2 }
		end,
	})
	later.failDataStores = true
	later:bootServer()
	local again = later:addPlayer({ Name = "Grace", UserId = 1 })
	local adam = later:addPlayer({ Name = "Adam", UserId = 2 })
	later:run(20)
	local Permissions = module(later, "Permissions")
	assert(Permissions.GetRole(adam).Id == "admin" and prefix(later) == ";")
	local snapshot = read(later, again)
	assert(snapshot.State == "loading" and snapshot.Obstacle)
	local toasts = 0
	for _, entry in later.traffic do
		if
			entry.arguments[1] == "toast"
			and string.find(entry.arguments[2].Text, "couldn't be loaded", 1, true)
		then
			toasts += 1
			assert(entry.player == "Grace", entry.player)
		end
	end
	assert(toasts == 1, `{toasts} toasts`)
	local answer = trySave(later, again, { { "Interface.Prefix", "?" } })
	assert(not answer.Saved and answer.Message)

	later.failDataStores = false
	later:run(45)
	assert(prefix(later) == "!" and Permissions.GetRole(adam).Id == "player")
	assert(read(later, again).State == "ready")
end)

test("a save that fails changes nothing, and can be tried again without happening twice", function()
	local world, grace = SettingsServer.withCreator()
	local request = SettingsServer.build(read(world, grace), { { "Interface.Prefix", "!" } }, "all")
	world.failDataStores = true
	local answer = SettingsServer.get(world, grace, "save", request)
	assert(not answer.Saved and string.find(answer.Message, "nothing has changed", 1, true))
	assert(prefix(world) == ";" and saved(world) == nil)
	world.failDataStores = false
	for _ = 1, 3 do
		assert(SettingsServer.get(world, grace, "save", request).Saved)
	end
	assert(saved(world).Rev == 1 and #saved(world).Past == 1)
	assert(prefix(world) == "!")
end)

test("a save that Roblox reports as failed, though it wasn't, counts as saved", function()
	local world, grace = SettingsServer.withCreator()
	local Store = module(world, "Store")
	local update = Store.Update
	Store.Update = function(...)
		update(...)
		return false, nil
	end
	local snapshot = save(world, grace, { { "Interface.Prefix", "!" } }, "all")
	assert(counts(snapshot, "Interface.Prefix") == "!" and prefix(world) == "!" and saved(world).Rev == 1)
end)

test("a write that has to be done again uses what is there by then", function()
	local world, grace = SettingsServer.withCreator()
	world.updateConflicts = 2
	save(world, grace, { { "Interface.Prefix", "!" } }, "all")
	assert(saved(world).Rev == 1 and #saved(world).Past == 1)
end)

test("the page says what is saved, who did it, and can put it back as it was", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" } }, "all")
	local snapshot = save(world, grace, { { "Interface.Prefix", "?" } }, "all")
	local newest = snapshot.Past[1]
	assert(newest.By == 1 and newest.Items[1].Old.V == "!" and newest.Items[1].New.V == "?")
	assert(snapshot.Values["Interface.Prefix"].All.By == 1)
	save(world, grace, { { "Interface.Prefix", newest.Items[1].Old.V, In = "all" } })
	assert(prefix(world) == "!" and snapshot.Size.Used < snapshot.Size.Max)
end)

test("what is saved can't get too large", function()
	local world, grace = SettingsServer.withCreator()
	local problem
	for index = 1, 12 do
		local rules = {}
		for line = 1, 25 do
			rules[line] = `{index} {line} {string.rep("x", 200)}`
		end
		local answer = trySave(world, grace, {
			{ "Rules", rules },
			{ `Roles.r{index}.Exists`, true },
			{ `Roles.r{index}.Level`, index },
			{ `Roles.r{index}.Permissions`, table.move(rules, 1, 0, 1, { `x.{string.rep("y", 90)}` }) },
			{ `Commands.kick.Cooldown`, index },
		}, "place")
		problem = problem or (not answer.Saved and answer)
	end
	-- One place alone fits. More of them don't.
	assert(problem == nil or problem == false, "this should have fit")
	local Document = module(world, "Settings.Document")
	local document = Document.Copy(saved(world))
	for place = 1, 15 do
		document.Places[tostring(1000 + place)] =
			{ Rules = { V = { string.rep("z", 400), string.rep("w", 400) }, R = 1, At = 1, By = 1 } }
		for index = 1, 6 do
			document.Places[tostring(1000 + place)][`Roles.r{index}.Permissions`] = {
				V = {
					`a.{string.rep("b", 90)}`,
					`c.{string.rep("d", 90)}`,
					`e.{string.rep("f", 90)}`,
					`g.{string.rep("h", 90)}`,
				},
				R = 1,
				At = 1,
				By = 1,
			}
		end
	end
	world.datastores["Keystone_v1/global"].settings.value = document
	world:run(361, 0.5)
	local answer =
		trySave(world, grace, { { "Limits.MaxChain", 3 }, { "Rules", { string.rep("q", 450) } } }, "all")
	assert(not answer.Saved and has(answer.Review.Problems, "no room"))
	-- Putting something back always works.
	save(world, grace, { { "Rules", Reset = true, In = "1001" } })
end)

test("saving is noted in the log, without what was changed to", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Moderation.AppealText", "Ask in our group." }, { "Limits.MaxChain", 3 } }, "all")
	local entries = module(world, "Log").Read("commands", 5)
	assert(entries[1].Text == "Changed 2 settings for all places (Limits, Moderation)", entries[1].Text)
	assert(entries[1].UserId == 1 and entries[1].Ok)
end)

test("erasing a person takes them out of what is saved, also out of its history", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, {
		{ "Roles.helper.Members.Users", { 10, 11 } },
		{ "AntiCheat.Exempt.Users", { 10 } },
	}, "all")
	save(world, grace, { { "Roles.helper.Members.Users", { 10 } } }, "place")
	local ok, message = SettingsServer.run(world, grace, "eraseuser 10")
	assert(ok, message)
	local text = require("@lune/serde").encode("json", saved(world))
	assert(not string.find(text, "%f[%d]10%f[%D]"), text)
	assert(string.find(text, "11", 1, true))
	assert(module(world, "Settings").Roles[4].Users[10] == nil)
end)

test("one line says at the start what doesn't come from Config.luau", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" }, { "Limits.MaxChain", 3 } }, "all")
	local later = SettingsServer.new({ datastores = world.datastores })
	local found = false
	for _, entry in later.output or later.prints or {} do
		found = found
			or string.find(entry.message or entry, "Interface.Prefix, Limits.MaxChain. Set", 1, true)
				~= nil
	end
	assert(found, "nothing was printed")
end)

test("a document that this version can't read stays as it is", function()
	for _, value in { "text", { Version = 99, Rev = 5, Last = "x", All = {}, Places = {}, Past = {} } } do
		local datastores = {}
		local first = SettingsServer.withCreator({ datastores = datastores })
		save(first, first.players[1].proxy, { { "Limits.MaxChain", 3 } })
		datastores["Keystone_v1/global"].settings.value = value
		local world, grace = SettingsServer.withCreator({ datastores = datastores })
		local snapshot = read(world, grace)
		assert(snapshot.State == "blocked" and snapshot.Obstacle)
		assert(not trySave(world, grace, { { "Limits.MaxChain", 4 } }).Saved)
		assert(saved(world) == value or saved(world).Version == 99)
	end
end)

Harness.finish()
