--[[
	Who may see and change settings, and what happens when somebody else tries, when a client sends nonsense, or when
	the creator is about to break something.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")
local test = Harness.test
local Enum = Harness.types.Enum

local ask, module, read, save, trySave, review, has, saved, join, run =
	SettingsServer.ask,
	SettingsServer.module,
	SettingsServer.read,
	SettingsServer.save,
	SettingsServer.trySave,
	SettingsServer.review,
	SettingsServer.has,
	SettingsServer.saved,
	SettingsServer.join,
	SettingsServer.run

local ACTIONS = { "read", "review", "save", "names", "find" }

local function hello(world, player)
	return world:invokeRemote(player, Harness.remotes(world).Request, "hello").Catalog
end

--- Fails unless somebody gets nothing at all, in the same words as for a request that doesn't exist.
local function getsNothing(world, player)
	assert(hello(world, player).CanConfigure == nil, "the catalog says so")
	local request = Harness.remotes(world).Request
	local unknown = world:invokeRemote(player, request, "nonsense", {})
	for _, action in ACTIONS do
		world:run(1)
		local answer = world:invokeRemote(player, request, "settings", { Action = action, Params = {} })
		assert(not answer.Ok and answer.Message == unknown.Message and answer.Data == nil, action)
	end
end

local function mayUse(world, player)
	assert(hello(world, player).CanConfigure == true)
	assert(read(world, player).Stamp)
end

test("only the creator has the page, whatever role others have", function()
	local world, grace = SettingsServer.withCreator()
	local adam, bob = join(world, "Adam", 2), join(world, "Bob", 10)
	mayUse(world, grace)
	getsNothing(world, adam)
	getsNothing(world, bob)
	-- The highest role there is, with every permission.
	local ok, message = run(world, grace, "setrole bob admin")
	assert(ok, message)
	save(world, grace, { { "Roles.owner.Members.Users", { 10 } } }, "all")
	assert(module(world, "Permissions").GetRole(bob).Id == "owner")
	getsNothing(world, bob)
	world:assertNoErrors()
end)

test(
	"a refused request looks the same, however often it is sent, and says nothing to the anti-cheat",
	function()
		local world = SettingsServer.new()
		local bob = join(world, "Bob", 10)
		local request = Harness.remotes(world).Request
		local seen = {}
		module(world, "Network").Observe(function(_, kind)
			table.insert(seen, kind)
		end)
		local made = world:invokeRemote(bob, request, "nonsense", {})
		assert(world:invokeRemote(bob, request, "settings", { Action = "read" }).Message == made.Message)
		for _ = 1, 100 do
			-- Also once it was too often.
			local answer = world:invokeRemote(bob, request, "settings", { Action = "read" })
			assert(not answer.Ok and answer.Data == nil)
		end
		for _, kind in seen do
			assert(kind == "", "the kind is known to others")
		end
		-- It uses up what they may send, which only holds up themselves, and not for long.
		world:run(5)
		assert(world:invokeRemote(bob, request, "run", "help").Ok)
	end
)

test("in the experience of a group it is the owner of the group", function()
	local group = { creatorType = Enum.CreatorType.Group, creatorId = 7 }
	local world = SettingsServer.new(group)
	local owner = join(world, "Bob", 10, { groups = { [7] = 255 } })
	local second = join(world, "Cleo", 11, { groups = { [7] = 254 } })
	local stranger = join(world, "Eve", 12)
	mayUse(world, owner)
	getsNothing(world, second)
	getsNothing(world, stranger)
	-- The user with the same ID as the group is nobody.
	getsNothing(world, join(world, "Seven", 7))
	save(world, owner, { { "Interface.Prefix", "!" } }, "all")
	-- Somebody else owns the group now, and the server finds out as soon as it matters.
	world.users[10].groups[7] = 200
	local answer = ask(
		world,
		owner,
		"save",
		SettingsServer.build(
			{ Values = {}, Stamp = "1:", Roles = {} },
			{ { "Interface.Prefix", "?" } },
			"all"
		)
	)
	assert(not answer.Ok, "they could still save")
	assert(saved(world).All["Interface.Prefix"].V == "!")
	getsNothing(world, owner)
	world:assertNoErrors()
end)

test("nobody gets the page while Roblox doesn't say who owns the group", function()
	local world = SettingsServer.new({ creatorType = Enum.CreatorType.Group, creatorId = 7 })
	world.failing = world.failing or {}
	local Permissions = module(world, "Permissions")
	local owner = join(world, "Bob", 10, { groups = { [7] = 255 } })
	assert(module(world, "Creators").Get(owner) == "yes")
	Permissions.Refresh = function()
		return false
	end
	local answer = trySave(world, owner, { { "Interface.Prefix", "?" } }, "all")
	assert(not answer.Saved and string.find(answer.Message, "couldn't be checked", 1, true))
	Permissions.GetRank = function()
		return nil
	end
	assert(module(world, "Creators").Get(owner) == "unknown")
	assert(not ask(world, owner, "read", {}).Ok)
end)

test("Config.luau can name others, or turn the page off for everyone", function()
	local world = SettingsServer.new({
		configure = function(config)
			config.InGameSettings.Users = { 12 }
		end,
	})
	local eve = join(world, "Eve", 12)
	mayUse(world, eve)
	save(world, eve, { { "Interface.Prefix", "!" } }, "all")

	local off, grace = SettingsServer.withCreator({
		datastores = world.datastores,
		configure = function(config)
			config.InGameSettings.Enabled = false
			config.InGameSettings.Users = { 12 }
		end,
	})
	getsNothing(off, grace)
	getsNothing(off, join(off, "Eve", 12))
	-- What was saved still counts.
	assert(module(off, "Settings").Interface.Prefix == "!")
end)

test("in Studio everyone has the page only as long as nothing is really saved", function()
	local world = SettingsServer.new({ isStudio = true, studioApiAccess = false, gameId = 0 })
	mayUse(world, join(world, "Bob", 10))
	local live = SettingsServer.new({ isStudio = true })
	if module(live, "Store").IsPersistent() then
		getsNothing(live, join(live, "Bob", 10))
		local grace = join(live, "Grace", 1)
		assert(string.find(read(live, grace).Notes[1], "live experience", 1, true))
	end
end)

test("nothing about settings reaches anyone but the creator", function()
	local world, grace = SettingsServer.withCreator()
	local adam = join(world, "Adam", 2)
	hello(world, adam)
	hello(world, grace)
	read(world, grace)
	save(world, grace, {
		{ "Roles.helper.Members.Users", { 987654 } },
		{ "AntiCheat.Exempt.Users", { 987655 } },
		{ "Interface.Prefix", "!" },
	}, "all")
	world:run(3)
	local serde = require("@lune/serde")
	local pushes = 0
	for _, entry in world.traffic do
		if entry.player == "Adam" then
			local ok, text = pcall(serde.encode, "json", entry.arguments[2] or {})
			assert(entry.arguments[1] ~= "settings", "a push")
			if ok then
				assert(
					not string.find(text, "98765", 1, true) and not string.find(text, "CanConfigure", 1, true),
					text
				)
			end
			pushes += 1
		end
	end
	assert(pushes > 0 and hello(world, adam).Interface.Prefix == "!")
end)

test("nonsense in a request changes nothing and breaks nothing", function()
	local world, grace = SettingsServer.withCreator()
	local request = Harness.remotes(world).Request
	local good = SettingsServer.build(read(world, grace), { { "Interface.Prefix", "!" } }, "all")
	local JUNK =
		{ false, 0, 0 / 0, math.huge, "", "x", string.rep("x", 1000), {}, { {} }, { a = 1 }, Vector3 }
	local function send(payload)
		world:run(0.6)
		local answer = world:invokeRemote(grace, request, "settings", payload)
		assert(type(answer) == "table")
		if answer.Ok and answer.Data and answer.Data.Saved then
			error("it was saved")
		end
	end
	for _, junk in JUNK do
		send(junk)
		send({ Action = junk })
		for _, action in ACTIONS do
			if action ~= "read" then
				send({ Action = action, Params = junk })
			end
		end
	end
	for _, field in { "Changes", "To", "Stamp", "Id" } do
		for _, junk in JUNK do
			local bad = table.clone(good)
			bad[field] = junk
			send({ Action = "save", Params = bad })
		end
	end
	for _, field in { "Path", "In", "Reset", "Value", "Seen" } do
		for _, junk in JUNK do
			local bad = table.clone(good)
			bad.Changes = { table.clone(good.Changes[1]) }
			bad.Changes[1][field] = junk
			if not (field == "Reset" and junk == false) then
				send({ Action = "save", Params = bad })
			end
		end
	end
	for _, kind in { "Users", "Groups", "Passes", "Places" } do
		for _, junk in JUNK do
			send({ Action = "names", Params = { [kind] = junk } })
		end
	end
	assert(saved(world) == nil)
	world:assertNoErrors()
end)

test("requests have limits", function()
	local world, grace = SettingsServer.withCreator()
	local snapshot = read(world, grace)
	local many = {}
	for index = 1, 501 do
		many[index] = { `Commands.x{index}.Disabled`, true }
	end
	local answer = SettingsServer.get(world, grace, "save", SettingsServer.build(snapshot, many, "all"))
	assert(not answer.Saved and string.find(answer.Message, "too much", 1, true))
	local rules = table.create(60, string.rep("x", 2000))
	answer = SettingsServer.get(
		world,
		grace,
		"save",
		SettingsServer.build(snapshot, { { "Rules", rules } }, "all")
	)
	assert(not answer.Saved and string.find(answer.Message, "too much", 1, true))
	for _, id in { "short", string.rep("a", 41), "with spaces in it", "" } do
		local request = SettingsServer.build(snapshot, { { "Interface.Prefix", "!" } }, "all", { Id = id })
		assert(not SettingsServer.get(world, grace, "save", request).Saved, id)
	end
	-- Too fast. What commands may use stays as it is.
	world:run(20)
	local request = Harness.remotes(world).Request
	local refused = 0
	for _ = 1, 40 do
		if not world:invokeRemote(grace, request, "settings", { Action = "names", Params = {} }).Ok then
			refused += 1
		end
	end
	assert(refused >= 15 and refused <= 21, tostring(refused))
	assert(world:invokeRemote(grace, request, "run", "help").Ok)
end)

test("a value is checked by the server, and a path only counts once", function()
	local world, grace = SettingsServer.withCreator()
	for path, value in
		{
			["Interface.Prefix"] = "abc",
			["Interface.PanelKey"] = "W",
			["Interface.Accent"] = "red",
			["Interface.Theme"] = "Missing",
			["Moderation.WarningsBeforeKick"] = -1,
			["Limits.CommandBurst"] = 5000,
			["Limits.CommandRate"] = "fast",
			["AntiCheat.KickAt"] = 5,
			["AntiCheat.Checks.Speed"] = "ban",
			["Moderation.AppealText"] = "see www.example.com",
			["Roles.admin.Members.Users"] = { "Bob" },
			["Roles.admin.Members.Groups"] = { { Id = 7 } },
			["Roles.admin.Level"] = 0,
			["Roles.admin.Color"] = "blue",
			["Roles.nobody.Level"] = 5,
			["Roles.admin.Exists"] = "no",
			["Commands.kick.Permission"] = "general.help",
			["Nothing"] = 1,
		}
	do
		local answer = trySave(world, grace, { { path, value } }, "all", { Confirmed = true })
		assert(not answer.Saved and #answer.Review.Problems > 0, path)
		assert(answer.Review.Problems[1].Path == path and #answer.Review.Problems[1].Text > 5, path)
	end
	local answer = trySave(world, grace, { { "Interface.Prefix", "!" }, { "Interface.Prefix", "?" } }, "all")
	assert(not answer.Saved and has(answer.Review.Problems, "twice"))
	answer = trySave(world, grace, { { "Interface.Prefix", "!", In = "200" } }, "all")
	assert(not answer.Saved and has(answer.Review.Problems, "other places"))
	assert(not trySave(world, grace, {}, "all").Saved)
	assert(saved(world) == nil)
	world:assertNoErrors()
end)

test("what is locked can't be saved, and says why", function()
	local world, grace = SettingsServer.withCreator()
	for _, option in read(world, grace).Outline.Options do
		if option.Lock or option.OnlyOff then
			local value = if option.OnlyOff then true else option.Default
			local answer = trySave(world, grace, { { option.Path, value } }, "all", { Confirmed = true })
			assert(not answer.Saved, option.Path)
			assert(answer.Review.Problems[1].Text == (option.Lock or option.OnlyOff), option.Path)
		end
	end
	assert(saved(world) == nil)
end)

test("nobody can lock themselves out with roles", function()
	local world, grace = SettingsServer.withCreator()
	local function refused(values, text)
		local answer = trySave(world, grace, values, "all", { Confirmed = true })
		assert(not answer.Saved, text)
		assert(has(answer.Review.Problems, text), `{#answer.Review.Problems} problems, not "{text}"`)
	end
	refused({ { "Roles.owner.Permissions", { "moderation.*" } } }, "has to be able to do everything")
	refused({ { "Roles.owner.Permissions", { "*", "-roles.*" } } }, "has to be able to do everything")
	refused({ { "Roles.admin.Level", 2000 } }, "has to be able to do everything")
	refused({ { "Roles.admin.Level", 200 } }, "both at level")
	refused({ { "Roles.helper.Inherits", "admin" } }, "inherits itself")
	refused({ { "Roles.helper.Inherits", "nobody" } }, "does not exist")
	refused({ { "Roles.player.Exists", false } }, "always exists")
	refused({ { "Roles.player.Members.Users", { 10 } } }, "Everyone who plays")
	refused({
		{ "Roles.owner.Exists", false },
		{ "Roles.admin.Exists", false },
		{ "Roles.moderator.Exists", false },
		{ "Roles.helper.Exists", false },
	}, "has to be able to do everything")
	assert(saved(world) == nil)

	-- A role of one's own can be given up, but has to be confirmed. The page is still there afterwards.
	local config, creator = SettingsServer.withCreator({
		configure = function(config)
			config.CreatorIsOwner = false
			config.Roles[1].Members.Users = { 1 }
		end,
	})
	local values = { { "Roles.owner.Members.Users", {} } }
	local answer = trySave(config, creator, values, "all")
	assert(not answer.Saved and answer.Review.CanSave and answer.Review.NeedsConfirm)
	assert(has(answer.Review.Lines, "You go from Owner to Player."))
	save(config, creator, values, "all")
	assert(module(config, "Permissions").GetRole(creator).Id == "player")
	mayUse(config, creator)
end)

test("what is dangerous has to be confirmed", function()
	local world, grace = SettingsServer.withCreator()
	join(world, "Bob", 10)
	for text, values in
		{
			["Everyone who plays can use more commands."] = {
				{ "Roles.player.Permissions", { "general.*", "moderation.*" } },
			},
			["Admin can do everything"] = { { "Roles.admin.Permissions", { "*" } } },
			["Bob gets Owner, which can do everything."] = { { "Roles.owner.Members.Users", { 10 } } },
			["Everyone in group 7 with rank 5 and above gets Helper."] = {
				{ "Roles.helper.Members.Groups", { { Id = 7, MinRank = 5 } } },
			},
			["Everyone who owns the game pass 99 gets Helper."] = {
				{ "Roles.helper.Members.GamePasses", { 99 } },
			},
			["Nothing looks for cheating any more"] = { { "AntiCheat.Enabled", false } },
			["Warnings older than 5 days are deleted"] = { { "Moderation.WarningDays", 5 } },
			["The role Helper is deleted."] = { { "Roles.helper.Exists", false } },
		}
	do
		local answer = trySave(world, grace, values, "all")
		assert(not answer.Saved and answer.Review.CanSave and answer.Review.NeedsConfirm, text)
		local line = has(answer.Review.Lines, text)
		assert(line and line.Kind == "danger", text)
	end
	assert(saved(world) == nil)
	local harmless = review(world, grace, { { "Interface.Prefix", "!" } }, "all")
	assert(harmless.CanSave and not harmless.NeedsConfirm and #harmless.Lines == 0)
	-- Also through what other settings let through already.
	local answer = review(world, grace, {
		{ "Roles.helper.Exists", false },
		{ "Roles.moderator.Permissions", { "moderation.kik" } },
	}, "all")
	assert(has(answer.Lines, 'Nothing in Keystone needs "moderation.kik"'))
end)

test("roles can be made, moved and deleted, and what was theirs goes along", function()
	local world, grace = SettingsServer.withCreator()
	local bob = join(world, "Bob", 10)
	local Permissions = module(world, "Permissions")
	local NEW = {
		{ "Roles.builder.Exists", true },
		{ "Roles.builder.Name", "Builder" },
		{ "Roles.builder.Level", 50 },
		{ "Roles.builder.Permissions", { "world.*" } },
		{ "Roles.builder.Members.Users", { 10 } },
	}
	save(world, grace, NEW, "place")
	assert(Permissions.GetRole(bob).Name == "Builder")

	-- One field of a role that is only here takes the whole role to all places.
	local answer = review(world, grace, { { "Roles.builder.Name", "Maker" } }, "all")
	assert(#answer.Changes == 10, tostring(#answer.Changes))
	save(world, grace, { { "Roles.builder.Name", "Maker" } }, "all")
	assert(saved(world).Places["100"] == nil and saved(world).All["Roles.builder.Level"].V == 50)
	assert(Permissions.GetRole(bob).Name == "Maker")

	-- Somebody inherits from it, and another has it through setrole.
	save(world, grace, { { "Roles.helper.Inherits", "builder" } }, "place")
	local ok, message = run(world, grace, "setrole cleo builder")
	assert(ok, message)
	answer = review(world, grace, { { "Roles.builder.Exists", false } }, "all")
	assert(has(answer.Lines, "1 person has it through the command setrole and loses it."))
	local snapshot = save(world, grace, { { "Roles.builder.Exists", false } }, "all")
	assert(Permissions.GetRole(bob).Id == "player")
	for path in saved(world).All do
		assert(not string.find(path, "builder", 1, true), path)
	end
	assert(snapshot.RoleIds.builder, "somebody still has it through setrole")
	assert(module(world, "Settings").Roles[4].Inherits == nil)

	-- It comes back with its people, which has to be confirmed.
	answer = review(world, grace, NEW, "all")
	assert(has(answer.Lines, "1 person had Builder before").Kind == "danger")

	-- One of Config.luau is only hidden. Undoing brings everything back.
	save(world, grace, { { "Roles.helper.Members.Users", { 11 } } }, "all")
	local before = saved(world).All["Roles.helper.Members.Users"]
	snapshot = save(world, grace, { { "Roles.helper.Exists", false } }, "all")
	assert(saved(world).All["Roles.helper.Exists"].V == false and before)
	assert(#module(world, "Settings").Roles == 4)
	local undo = {}
	for _, item in snapshot.Past[1].Items do
		table.insert(undo, { item.Path, item.Old and item.Old.V, Reset = item.Old == nil, In = item.In })
	end
	save(world, grace, undo)
	assert(#module(world, "Settings").Roles == 5 and module(world, "Settings").Roles[4].Users[11])
	world:assertNoErrors()
end)

test("texts that others read go through the filter, when they are saved and later", function()
	local world, grace = SettingsServer.withCreator({ filteredWords = { "badword" } })
	for _, values in
		{
			{ { "Roles.admin.Name", "badword" } },
			{ { "Rules", { "Be kind.", "No badword" } } },
			{ { "Moderation.AppealText", "badword here" } },
		}
	do
		local answer = trySave(world, grace, values, "all")
		assert(not answer.Saved and string.find(answer.Message, "filter", 1, true), answer.Message)
	end
	assert(saved(world) == nil)
	save(world, grace, { { "Roles.admin.Name", "Chief" }, { "Rules", { "Be kind.", "Have fun." } } }, "all")

	-- What was allowed then isn't any more.
	local later, again = SettingsServer.withCreator({
		datastores = world.datastores,
		filteredWords = { "chief", "fun" },
	})
	later:run(2)
	local Settings = module(later, "Settings")
	assert(Settings.Roles[2].Name == "Admin", Settings.Roles[2].Name)
	assert(#Settings.Rules == 1 and Settings.Rules[1] == "Be kind.")
	assert(read(later, again).Values["Roles.admin.Name"].All.Unused)
end)

test("others who may use the page write like everyone else, one text a minute", function()
	local world = SettingsServer.new({
		configure = function(config)
			config.InGameSettings.Users = { 12 }
		end,
	})
	local eve = join(world, "Eve", 12)
	save(world, eve, { { "Roles.admin.Name", "Chief" } }, "all")
	local answer = trySave(world, eve, { { "Roles.admin.Name", "Boss" } }, "all")
	assert(not answer.Saved and string.find(answer.Message, "a minute", 1, true), answer.Message)
	-- What nobody reads doesn't need it.
	save(world, eve, { { "Interface.Prefix", "!" } }, "all")
	world:run(60, 0.5)
	save(world, eve, { { "Roles.admin.Name", "Boss" } }, "all")
end)

test("people, groups, passes, places, sounds and meshes can be found", function()
	local world, grace = SettingsServer.withCreator({
		groups = { [7] = { Name = "Club", Roles = { { Rank = 255, Name = "Boss" } } } },
		products = {
			[99] = { Name = "VIP" },
			[500] = { Name = "Horn", AssetTypeId = 3 },
			[600] = { Name = "Cape", AssetTypeId = 4 },
			[200] = { Name = "Lobby", AssetTypeId = 9 },
		},
	})
	local function find(kind, text)
		return SettingsServer.get(world, grace, "find", { Kind = kind, Text = text })
	end
	assert(
		find("user", "Bob").Id == 10 and find("user", "10").Name == "Bob" and find("user", "@bob").Id == 10
	)
	assert(find("user", "Nobody_").Problem and find("user", "???").Problem and find("user", "999999").Problem)
	assert(find("group", "https://www.roblox.com/communities/7/Club").Ranks[1].Name == "Boss")
	assert(find("pass", "99").Name == "VIP" and find("pass", "98").Problem)
	assert(
		find("sound", "500").Name == "Horn" and find("sound", "600").Problem and find("mesh", "600").Id == 600
	)
	assert(not ask(world, grace, "find", { Kind = "weather", Text = "1" }).Ok)
	local names = SettingsServer.get(world, grace, "names", {
		Users = { 10, 999999 },
		Groups = { 7, 8 },
		Passes = { 99 },
		Places = { 200 },
	})
	assert(names.Users["10"].Name == "Bob" and names.Users["999999"] == nil)
	assert(names.Groups["7"].Name == "Club" and names.Groups["8"] == nil)
	assert(names.Passes["99"] == "VIP" and names.Places["200"] == "Lobby")
	world:assertNoErrors()
end)

test("a change of hands is pointed out", function()
	local world, grace = SettingsServer.withCreator()
	save(world, grace, { { "Interface.Prefix", "!" } }, "all")
	local sold = SettingsServer.new({ datastores = world.datastores, creatorId = 12 })
	local eve = join(sold, "Eve", 12)
	local found = false
	for _, note in read(sold, eve).Notes do
		found = found or string.find(note, "belongs to someone else", 1, true) ~= nil
	end
	assert(found)
	getsNothing(sold, join(sold, "Grace", 1))
end)

Harness.finish()
