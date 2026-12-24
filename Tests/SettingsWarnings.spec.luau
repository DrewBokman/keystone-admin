--[[
	What has to be pointed out before it is saved, and what people get who may not see the settings. SettingsAbuse.spec
	has requests that are made up.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")

local test = Harness.test
local join = SettingsServer.join
local module = SettingsServer.module
local review = SettingsServer.review
local save = SettingsServer.save

--------------------------------------------------------------------------------------------------- what is pointed out

local function confirms(name, world, grace, values)
	local answer = review(world, grace, values, "all")
	assert(answer.CanSave, `{name}: can't be saved {SettingsServer.lines(answer)}`)
	assert(answer.NeedsConfirm, `{name}: nothing to confirm {SettingsServer.lines(answer)}`)
end

test("exchanging one exempt role for the role of all players has to be confirmed", function()
	local world, grace = SettingsServer.withCreator()
	local bob = SettingsServer.join(world, "Bob", 10)
	save(world, grace, { { "AntiCheat.Exempt.Roles", { "admin" } } }, "all")
	local values = { { "AntiCheat.Exempt.Roles", { "player" } } }
	local answer = SettingsServer.trySave(world, grace, values, "all")
	local isExempt = SettingsServer.module(world, "AntiCheat.Score").IsExempt(bob)
	assert(not answer.Saved, `saved without a confirmation, and Bob is exempt: {isExempt}`)
end)

test("exchanging one exempt person for another has to be confirmed", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "AntiCheat.Exempt.Users", { 2 } } }, "all")
	confirms("users", world, grace, { { "AntiCheat.Exempt.Users", { 12 } } })
end)

test("turning every check off has to be confirmed, like turning the anti-cheat off", function()
	local world, grace = SettingsServer.withCreator()
	local values = {}
	for _, option in SettingsServer.read(world, grace).Outline.Options do
		if string.find(option.Path, "^AntiCheat%.Checks%.") then
			table.insert(values, { option.Path, "off" })
		end
	end
	assert(#values > 10, #values)
	confirms(`{#values} checks off`, world, grace, values)
end)

test("letting every check only watch is at least pointed out", function()
	local world, grace = SettingsServer.withCreator()
	local values = {}
	for _, option in SettingsServer.read(world, grace).Outline.Options do
		if string.find(option.Path, "^AntiCheat%.Checks%.") and option.Default ~= "watch" then
			table.insert(values, { option.Path, "watch" })
		end
	end
	local answer = review(world, grace, values, "all")
	assert(
		answer.CanSave and SettingsServer.isPointedOut(answer),
		`{#values} checks: {#answer.Lines} lines, no note`
	)
end)

test("points that are hardly ever reached are at least pointed out", function()
	local world, grace = SettingsServer.withCreator()
	local answer = review(world, grace, { { "AntiCheat.NoticeAt", 200 }, { "AntiCheat.KickAt", 200 } }, "all")
	assert(answer.CanSave and SettingsServer.isPointedOut(answer), SettingsServer.lines(answer))
end)

test("dangerous commands for a role that anyone can buy have to be confirmed", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, {
		{ "Roles.vip.Exists", true },
		{ "Roles.vip.Name", "Vip" },
		{ "Roles.vip.Level", 5 },
		{ "Roles.vip.Members.GamePasses", { 99 } },
	}, "all")
	confirms("buyers", world, grace, { { "Roles.vip.Permissions", { "moderation.*" } } })
end)

test("dangerous commands for everyone with a rank in a group have to be confirmed", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Roles.helper.Members.Groups", { { Id = 7, MinRank = 1 } } } }, "all")
	confirms("members", world, grace, {
		{ "Roles.helper.Inherits", "admin" },
		{ "Roles.admin.Inherits", nil },
		{ "Roles.moderator.Inherits", nil },
	})
end)

test("the review names every rank that gets a role", function()
	local world, grace = SettingsServer.withCreator()
	local answer = review(
		world,
		grace,
		{ { "Roles.admin.Members.Groups", { { Id = 7, Rank = 1, MinRank = 255 } } } },
		"all"
	)
	if answer.CanSave then
		-- Rank 1 is every member of the group.
		assert(
			SettingsServer.has(answer.Lines, "rank 1 ") or SettingsServer.has(answer.Lines, "1 or"),
			SettingsServer.lines(answer)
		)
	end
end)

test("shortening the logs says that entries are lost", function()
	local world, grace = SettingsServer.withCreator()
	local answer = review(world, grace, { { "Limits.LogLength", 10 } }, "all")
	assert(SettingsServer.isPointedOut(answer), SettingsServer.lines(answer))
end)

test("turning code on again in another place has to be confirmed", function()
	local function configure(config)
		config.CodeExecution.Enabled = true
	end
	local other, owner = SettingsServer.withCreator({ placeId = 200, configure = configure })
	save(other, owner, { { "CodeExecution.Enabled", false }, { "AntiCheat.KickForMovement", true } }, "place")
	assert(not SettingsServer.module(other, "Code").IsOn(), "the setup is wrong")
	local world, grace = SettingsServer.withCreator({ datastores = other.datastores, configure = configure })
	local values = { { "CodeExecution.Enabled", Reset = true, In = "200" } }
	-- The same for this place is asked about.
	local answer = SettingsServer.trySave(world, grace, values, "place")
	assert(not answer.Saved, "saved without a confirmation, so code runs in place 200 again")
end)

test("turning the anti-cheat off in another place has to be confirmed", function()
	local other, owner = SettingsServer.withCreator({ placeId = 200 })
	save(other, owner, { { "AntiCheat.Enabled", false } }, "all")
	save(other, owner, { { "AntiCheat.Enabled", true } }, "place")
	local world, grace = SettingsServer.withCreator({ datastores = other.datastores })
	local answer =
		SettingsServer.trySave(world, grace, { { "AntiCheat.Enabled", Reset = true, In = "200" } }, "place")
	assert(not answer.Saved, "saved without a confirmation, so the anti-cheat is off in place 200")
end)

test("the same for this place is asked about", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	save(world, grace, { { "CodeExecution.Enabled", false } }, "place")
	confirms("code", world, grace, { { "CodeExecution.Enabled", Reset = true, In = "100" } })
end)

test("permissions through inheritance, commands and defaults can't hide from the review", function()
	local world, grace = SettingsServer.withCreator()
	confirms("inherits owner", world, grace, {
		{ "Roles.helper.Inherits", "owner" },
		{ "Roles.moderator.Inherits", nil },
		{ "Roles.admin.Inherits", nil },
		{ "Roles.owner.Inherits", nil },
	})
	confirms(
		"player inherits",
		world,
		grace,
		{ { "Roles.player.Inherits", "helper" }, { "Roles.helper.Inherits", nil } }
	)
	confirms("run", world, grace, { { "Roles.helper.Permissions", { "developer.run" } } })
	save(world, grace, { { "Roles.player.Permissions", { "moderation.*", "-moderation.ban" } } }, "all")
	confirms("deny removed", world, grace, { { "Roles.player.Permissions", { "moderation.*" } } })
	save(
		world,
		grace,
		{ { "Commands.ban.Disabled", true }, { "Roles.player.Permissions", { "moderation.*" } } },
		"all"
	)
	confirms("command on again", world, grace, { { "Commands.ban.Disabled", Reset = true, In = "all" } })
end)

test("saving for all places says what that does in places with settings of their own", function()
	local places = { ["200"] = { ["Roles.helper.Inherits"] = "admin" } }
	for index = 1, 30 do
		places[tostring(1000 + index)] = { ["Interface.Prefix"] = "!" }
	end
	local world, grace = SettingsServer.withCreator({
		datastores = SettingsServer.stores(SettingsServer.document({}, places)),
	})
	-- Only in place 200 helpers have it as well.
	save(world, grace, { { "Roles.admin.Inherits", nil }, { "Roles.moderator.Inherits", nil } }, "all")
	local answer = review(world, grace, { { "Roles.admin.Permissions", { "developer.run" } } }, "all")
	assert(SettingsServer.has(answer.Lines, "In place 200: Helper"), SettingsServer.lines(answer))
	assert(SettingsServer.has(answer.Lines, "wasn't worked out"), "it doesn't say that there are more")
	assert(answer.NeedsConfirm)
end)

test("bans are only called dangerous while something can lead to one", function()
	local world, grace = SettingsServer.withCreator()
	local answer = review(world, grace, { { "AntiCheat.Ban", true } }, "all")
	assert(not answer.NeedsConfirm and SettingsServer.has(answer.Lines, "Bans do nothing yet"))
	confirms("bans", world, grace, { { "AntiCheat.Ban", true }, { "AntiCheat.KickForMovement", true } })
end)

test("settings that do nothing at the moment say so", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	local values = SettingsServer.read(world, grace).Values
	assert(string.find(values["AntiCheat.KickAt"].Hint, "Kick first", 1, true))
	assert(values["CodeExecution.Server"].Hint == nil)
	assert(values["AntiCheat.Checks.Speed"].Hint, "it doesn't say that the check is still learning")
	save(world, grace, { { "CodeExecution.Enabled", false }, { "AntiCheat.KickForMovement", true } }, "all")
	values = SettingsServer.read(world, grace).Values
	assert(values["AntiCheat.KickAt"].Hint == nil, values["AntiCheat.KickAt"].Hint)
	assert(string.find(values["CodeExecution.Server"].Hint, "off", 1, true))
end)

test("a command that is turned off is said once, not for every role", function()
	local world, grace = SettingsServer.withCreator()
	local answer = review(world, grace, { { "Commands.nuke.Disabled", true } }, "all")
	assert(#answer.Lines == 1 and SettingsServer.has(answer.Lines, "Nobody can use this command any more."))
end)

test("a level that another role has is shown at the role whose level changed", function()
	local world, grace = SettingsServer.withCreator()
	for _, case in { { "helper", 200 }, { "moderator", 100 }, { "admin", 200 } } do
		local path = `Roles.{case[1]}.Level`
		local answer = review(world, grace, { { path, case[2] } }, "all")
		assert(#answer.Problems > 0, `{path} can be saved`)
		for _, problem in answer.Problems do
			assert(problem.Path == path, `{problem.Path} instead of {path}`)
		end
	end
end)

----------------------------------------------------------------------------------------------------------- who may not

--- Whether a text is anywhere in some data.
local function contains(data, text)
	if type(data) == "string" then
		return string.find(data, text, 1, true) ~= nil
	elseif type(data) ~= "table" then
		return false
	end
	for key, value in data do
		if contains(key, text) or contains(value, text) then
			return true
		end
	end
	return false
end

test("strangers get the same answer as for a made-up request, and cause no work", function()
	local world, grace = SettingsServer.withCreator({ filteredWords = {} })
	local adam, bob = join(world, "Adam", 2), join(world, "Bob", 10)
	SettingsServer.save(world, grace, { { "Roles.owner.Members.Users", { 2 } } }, "all")
	assert(module(world, "Permissions").GetRole(adam).Id == "owner", "the setup is wrong")
	local params = SettingsServer.build(
		SettingsServer.read(world, grace),
		{ { "Limits.MaxChain", 5 } },
		"all",
		{ Confirmed = true }
	)
	local remotes, rev = Harness.remotes(world), SettingsServer.saved(world).Rev
	-- The parts of the server that a request which is let through would use.
	local used = 0
	for _, name in { "Get", "Update" } do
		local Store = module(world, "Store")
		local original = Store[name]
		Store[name] = function(key, ...)
			used += if key == "settings" then 1 else 0
			return original(key, ...)
		end
	end
	local Names = module(world, "Names")
	local of = Names.Of
	Names.Of = function(...)
		used += 1
		return of(...)
	end
	local Network = module(world, "Network")
	for _, player in { adam, bob } do
		for index = 1, 60 do
			for _, action in { "read", "review", "save", "names", "find", "Read", index } do
				local answer = world:invokeRemote(
					player,
					remotes.Request,
					"settings",
					{ Action = action, Params = params }
				)
				local isKnown = answer.Message == Network.REFUSAL.Message
					or string.find(answer.Message, "too fast", 1, true) ~= nil
				assert(not answer.Ok and isKnown and answer.Data == nil, answer.Message)
			end
		end
		world:fireRemote(player, remotes.Push, "settings", { Stamp = "x" })
	end
	assert(
		used == 0 and SettingsServer.saved(world).Rev == rev,
		`{used} uses, Rev {SettingsServer.saved(world).Rev} instead of {rev}`
	)
	for _, entry in world.traffic do
		assert(
			entry.direction ~= "client" or entry.player == "Grace" or entry.arguments[1] ~= "settings",
			`{entry.player} {entry.direction} {entry.remote}`
		)
	end
end)

test("no command or query changes or shows the settings to somebody else", function()
	local world, grace = SettingsServer.withCreator()
	local adam = join(world, "Adam", 2)
	SettingsServer.save(
		world,
		grace,
		{ { "Roles.owner.Members.Users", { 2 } }, { "Moderation.AppealText", "Ask in our group." } },
		"all"
	)
	local request = Harness.remotes(world).Request
	local catalog = world:invokeRemote(adam, request, "hello").Catalog
	assert(catalog.CanConfigure == nil)
	for name in catalog.Queries do
		world:run(1)
		local answer = world:invokeRemote(adam, request, "query", { Name = name, Params = {} })
		for _, secret in { "Ask in our group.", "InGameSettings", "IgnoreSaved", "Moderation.AppealText" } do
			assert(not contains(answer.Data, secret), `{name} has "{secret}"`)
		end
	end
	assert(SettingsServer.saved(world).Rev == 1)
end)

test("whoever leaves or loses the page while a request runs gets nothing", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			config.InGameSettings.Users = { 2 }
		end,
	})
	local adam = join(world, "Adam", 2)
	assert(grace)
	world.latency = 2
	local answers = {}
	world:startRemote(
		answers,
		adam,
		Harness.remotes(world).Request,
		"settings",
		{ Action = "read", Params = {} }
	)
	world:run(0.1)
	module(world, "Settings").InGameSettings.Users[2] = nil
	world:run(15)
	assert(answers[1] and not answers[1].Ok and answers[1].Data == nil)
end)

Harness.finish()
