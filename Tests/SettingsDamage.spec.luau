--[[
	Saved settings that don't fit: together with another Config.luau, from another version, or damaged. Nobody loses the
	highest role by that, there is always a way back, and it doesn't cost the server much.
]]

local Harness = require("./Harness")
local SettingsServer = require("./SettingsServer")

local test = Harness.test
local join = SettingsServer.join
local module = SettingsServer.module
local save = SettingsServer.save

---------------------------------------------------------------------------------------------- with another Config.luau

local function problems(answer)
	return `{answer.Message} {if answer.Review then SettingsServer.lines(answer.Review) else ""}`
end

--- A server whose data store has these settings already.
local function later(all, places, configure, more)
	local options =
		{ datastores = SettingsServer.stores(SettingsServer.document(all, places)), configure = configure }
	for name, value in more or {} do
		options[name] = value
	end
	local world, grace = SettingsServer.withCreator(options)
	world:run(14)
	return world, grace
end

local function isOwner(world, grace)
	local Permissions = SettingsServer.module(world, "Permissions")
	local role = Permissions.GetRole(grace)
	assert(Permissions.RoleHas(role, "*"), `the creator is {role.Id} and can't do everything`)
end

test("a saved level can't put the creator below everything once Config.luau has other levels", function()
	-- It was fine when it was saved, with the owner at 1000.
	local world, grace = later({ ["Roles.admin.Level"] = 950 }, nil, function(config)
		SettingsServer.toRole(config, "owner").Level = 900
	end)
	isOwner(world, grace)
end)

test("saving for all places can't take the highest role away in a place with other levels", function()
	local first, creator = SettingsServer.withCreator()
	save(first, creator, { { "Roles.admin.Level", 950 } }, "all")
	local world, grace = SettingsServer.withCreator({
		datastores = first.datastores,
		placeId = 200,
		configure = function(config)
			SettingsServer.toRole(config, "owner").Level = 900
		end,
	})
	world:run(14)
	isOwner(world, grace)
end)

test("saving for all places can't take the highest role away where a place has its own levels", function()
	-- The same Config.luau everywhere, and nothing but the page.
	local other, owner = SettingsServer.withCreator({ placeId = 200 })
	save(other, owner, { { "Roles.admin.Level", 950 } }, "place")
	local world, grace = SettingsServer.withCreator({ datastores = other.datastores, bus = other.bus })
	local answer = SettingsServer.trySave(
		world,
		grace,
		{ { "Roles.owner.Level", 900 } },
		"all",
		{ Confirmed = true }
	)
	local again, creator = SettingsServer.withCreator({ placeId = 200, datastores = other.datastores })
	if answer.Saved then
		isOwner(again, creator)
	end
end)

test("saved permissions of the highest role that take everything away don't count", function()
	local world, grace = later({ ["Roles.owner.Permissions"] = { "general.*" } })
	isOwner(world, grace)
end)

test("the highest role that is deleted in what is saved doesn't leave one that can do less", function()
	local world, grace = later({ ["Roles.owner.Exists"] = false })
	isOwner(world, grace)
end)

test("everything can be put back, whatever Config.luau says by now", function()
	local world, grace = SettingsServer.withCreator({
		configure = function(config)
			SettingsServer.toRole(config, "helper").Level = SettingsServer.toRole(config, "moderator").Level
		end,
	})
	save(world, grace, { { "Roles.helper.Level", 50 } }, "all")
	local answer = SettingsServer.trySave(
		world,
		grace,
		{ { "Roles.helper.Level", Reset = true, In = "all" } },
		"all",
		{ Confirmed = true }
	)
	assert(answer.Saved, problems(answer))
end)

test("a safe start lets everything be put back, whatever Config.luau says by now", function()
	local world, grace = later(
		{ ["Interface.PanelKey"] = "F6", ["Roles.helper.Level"] = 50 },
		nil,
		function(config)
			config.InGameSettings.IgnoreSaved = true
			config.Interface.PanelKey = config.Interface.CommandBarKey
			SettingsServer.toRole(config, "helper").Level = SettingsServer.toRole(config, "moderator").Level
		end
	)
	local answer = SettingsServer.trySave(world, grace, {
		{ "Interface.PanelKey", Reset = true, In = "all" },
		{ "Roles.helper.Level", Reset = true, In = "all" },
	}, "all", { Confirmed = true })
	assert(answer.Saved, problems(answer))
end)

test("a list that is too long keeps what it takes away", function()
	local list = { "moderation.*" }
	for index = 1, 499 do
		table.insert(list, `custom.p{index}`)
	end
	table.insert(list, "-moderation.ban")
	local world = later({ ["Roles.helper.Permissions"] = list })
	local Permissions = SettingsServer.module(world, "Permissions")
	assert(Permissions.RoleHas(Permissions.FindRole("helper"), "moderation.kick"), "nothing was read")
	assert(not Permissions.RoleHas(Permissions.FindRole("helper"), "moderation.ban"), "helpers can ban now")
end)

test("code that was turned off stays off when that can't be read any more", function()
	for _, bad in { "off", 0, {} } do
		local world = later({ ["CodeExecution.Enabled"] = bad }, nil, function(config)
			config.CodeExecution.Enabled = true
		end)
		assert(not SettingsServer.module(world, "Code").IsOn(), `it is on with {typeof(bad)}`)
	end
end)

test("code stays off while what is saved is from a newer version", function()
	local world = SettingsServer.new({
		datastores = SettingsServer.stores(
			SettingsServer.document({ ["CodeExecution.IsOff"] = true }, nil, { Version = 2 })
		),
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	world:run(14)
	assert(not SettingsServer.module(world, "Code").IsOn())
end)

test(
	"every setting at its extremes leaves the panel, chat and the page usable, and can be put back",
	function()
		local world, grace = SettingsServer.withCreator()
		local bob = SettingsServer.join(world, "Bob", 10)
		for _, isLow in { true, false } do
			local values = {}
			for _, option in SettingsServer.read(world, grace).Outline.Options do
				local rule = option.Rule
				if option.Lock or option.OnlyOff then
					continue
				elseif rule.Kind == "number" then
					table.insert(
						values,
						{ option.Path, if isLow then (if rule.Zero then 0 else rule.Min) else rule.Max }
					)
				elseif rule.Kind == "boolean" then
					table.insert(values, { option.Path, not isLow })
				elseif rule.Kind == "choice" then
					table.insert(values, {
						option.Path,
						(if isLow then rule.Choices[1] else rule.Choices[#rule.Choices]).Value,
					})
				elseif rule.Kind == "list" then
					table.insert(values, { option.Path, {} })
				end
			end
			local snapshot = save(world, grace, values, "all")
			world:run(12)
			local request = Harness.remotes(world).Request
			assert(world:invokeRemote(grace, request, "hello").Ok, "no catalog")
			world:run(12)
			assert(world:invokeRemote(grace, request, "run", "help").Results[1].Ok, "no commands")
			world:run(12)
			local before = SettingsServer.saved(world).Rev
			assert(before == snapshot.Past[1].Rev)
			local back = {}
			for _, entry in values do
				if SettingsServer.saved(world).All[entry[1]] then
					table.insert(back, { entry[1], Reset = true, In = "all" })
				end
			end
			save(world, grace, back, "all")
			assert(next(SettingsServer.saved(world).All) == nil)
		end
		assert(bob.Parent)
		world:assertNoErrors({ allowWarnings = true })
	end
)

------------------------------------------------------------------------------------------------------- anything at all

local function snippets(world)
	local Schema = module(world, "Settings.Schema")
	local paths = {}
	for _, option in Schema.Options do
		table.insert(paths, option.Path)
	end
	for _, id in { "owner", "admin", "moderator", "helper", "player", "new", "other", "__index" } do
		table.insert(paths, `Roles.{id}.Exists`)
		for name in Schema.RoleFields do
			table.insert(paths, `Roles.{id}.{name}`)
		end
	end
	for _, command in { "kick", "ban", "nothing", "inspect", "run" } do
		for name in Schema.CommandFields do
			table.insert(paths, `Commands.{command}.{name}`)
		end
	end
	return paths
end

local function any(random)
	local simple = {
		true,
		false,
		0,
		1,
		-1,
		1.5,
		100,
		200,
		500,
		1000,
		1e9,
		1e300,
		2 ^ 53,
		0 / 0,
		math.huge,
		"",
		"off",
		"kick",
		"F4",
		"E",
		"Semicolon",
		";",
		"!",
		"admin",
		"helper",
		"new",
		"*",
		"-*",
		"moderation.*",
		"#FFFFFF",
		"Graphite",
		"\0",
		"\255",
	}
	local roll = random:NextNumber()
	if roll < 0.7 then
		return simple[random:NextInteger(1, #simple)]
	end
	local list = {}
	for index = 1, random:NextInteger(0, 4) do
		local key = if random:NextNumber() < 0.8 then index else simple[random:NextInteger(16, #simple)]
		if key ~= nil then
			list[key] = if random:NextNumber() < 0.3
				then {
					Id = random:NextInteger(0, 9),
					MinRank = simple[random:NextInteger(1, #simple)],
					Rank = if roll > 0.9 then 5 else nil,
				}
				else simple[random:NextInteger(1, #simple)]
		end
	end
	return list
end

test("random documents never raise, and what counts is always complete", function()
	local world, grace = SettingsServer.withCreator()
	local Document, Settings, Permissions =
		module(world, "Settings.Document"), module(world, "Settings"), module(world, "Permissions")
	local paths = snippets(world)
	local random = Random and Random.new(7) or Harness.types.Random.new(7)
	for round = 1, 250 do
		local function level()
			local entries = {}
			for _ = 1, random:NextInteger(0, 40) do
				entries[paths[random:NextInteger(1, #paths)]] =
					{ V = any(random), R = any(random), At = any(random), By = any(random) }
			end
			return entries
		end
		local raw = {
			Version = any(random),
			Rev = any(random),
			Last = any(random),
			All = level(),
			Places = { ["100"] = level() },
			Past = any(random),
		}
		local ok, problem = pcall(function()
			Settings.Use((Document.Read(raw)))
		end)
		assert(ok, `round {round}: {problem}`)
		assert(
			#Settings.Roles >= 1 and Settings.Roles[#Settings.Roles].Level == 0,
			`round {round}: no default role`
		)
		assert(
			type(Settings.Interface.Prefix) == "string" and typeof(Settings.Interface.FlightKey) == "EnumItem"
		)
		assert(Settings.AntiCheat.NoticeAt <= Settings.AntiCheat.KickAt, "NoticeAt")
		assert(Permissions.GetRole(grace))
		-- Nothing that is locked can come from there.
		assert(
			not Settings.CodeExecution.Enabled
				and Settings.InGameSettings.Enabled
				and next(Settings.InGameSettings.Users) == nil
		)
		assert(
			Settings.CreatorIsOwner
				and not Settings.InGameSettings.IgnoreSaved
				and Settings.DataStoreName == "Keystone_v1"
		)
	end
	for _, entry in world.errors do
		local text = entry.message
		assert(
			string.find(text, "ToolFolders", 1, true)
				or string.find(text, "inherits", 1, true)
				or string.find(text, "stays off", 1, true),
			text
		)
	end
end)

test("a document of another shape doesn't stop the server, and says so to the creator", function()
	for _, raw in
		{
			"text",
			5,
			true,
			{ 1, 2, 3 },
			{ All = "x", Places = 5, Past = "y" },
			{ Version = 99 },
			{ Version = "2" },
		}
	do
		local world, grace = SettingsServer.withCreator({ datastores = SettingsServer.stores(raw) })
		local snapshot = SettingsServer.read(world, grace)
		assert(snapshot.State == "ready" or snapshot.Obstacle, tostring(raw))
		assert(module(world, "Permissions").GetRole(grace).Id == "owner")
		world:assertNoErrors()
	end
end)

test("a tool folder that Roblox doesn't let scripts read doesn't take the other tools away", function()
	local world, grace = SettingsServer.withCreator()
	local tool = world:env().Instance.new("Tool")
	tool.Name = "Sword"
	tool.Parent = world.game.ServerStorage
	world:run(1)
	local Tools = module(world, "Services.Tools")
	assert(Tools.Find("sword"), "the setup is wrong")
	local answer =
		SettingsServer.trySave(world, grace, { { "ToolFolders", { "CoreGui", "ServerStorage" } } }, "all")
	assert(SettingsServer.has(answer.Review.Problems, "Can't be in CoreGui"), "it can be saved")
	-- Roblox can add others that raise when a script looks into them.
	local Folders = module(world, "Folders")
	local find = Folders.Find
	Folders.Find = function(path)
		return if path == "Locked"
			then setmetatable({}, {
				__index = function()
					error("The current thread cannot access this")
				end,
			})
			else find(path)
	end
	SettingsServer.save(world, grace, { { "ToolFolders", { "Locked", "ServerStorage" } } }, "all")
	assert(Tools.Find("sword"), "there are no tools any more")
end)

test("a tool folder can't be what players carry", function()
	local world, grace = SettingsServer.withCreator()
	local bob = join(world, "Bob", 10)
	local answer = SettingsServer.review(world, grace, { { "ToolFolders", { "Players" } } }, "all")
	assert(not answer.CanSave or SettingsServer.isPointedOut(answer), "nothing is said")
	assert(bob)
end)

test("erasing works when what is saved is damaged, and never says more than it did", function()
	local world, grace = SettingsServer.withCreator({
		datastores = SettingsServer.stores(
			SettingsServer.document(
				{ ["Roles.helper.Members.Users"] = { 10, 11 } },
				{ ["200"] = { ["AntiCheat.Exempt.Users"] = { 10 } } },
				{ Version = 2 }
			)
		),
	})
	local Saved = module(world, "Saved")
	assert(world:await(Saved.Erase, 10) == false, "it can't change a newer document")
	assert(grace)
end)

test("only what is in the way of the highest role doesn't count, the newest first", function()
	local document = SettingsServer.document({
		["Roles.admin.Level"] = 2000,
		["Roles.moderator.Level"] = 1500,
		["Interface.Prefix"] = "!",
	})
	document.All["Roles.moderator.Level"].R = 2
	document.Rev = 2
	local world, grace = SettingsServer.withCreator({ datastores = SettingsServer.stores(document) })
	world:run(14)
	local values = SettingsServer.read(world, grace).Values
	assert(values["Roles.admin.Level"].All.Unused and values["Roles.moderator.Level"].All.Unused)
	assert(not values["Interface.Prefix"].All.Unused, "something else doesn't count either")

	-- With the owner above one of them, only the other is in the way.
	local other, owner = SettingsServer.withCreator({
		datastores = SettingsServer.stores(document),
		configure = function(config)
			SettingsServer.toRole(config, "owner").Level = 1800
		end,
	})
	other:run(14)
	values = SettingsServer.read(other, owner).Values
	assert(values["Roles.admin.Level"].All.Unused, "the admin is above the owner")
	assert(not values["Roles.moderator.Level"].All.Unused, "more is left out than has to be")
end)

--------------------------------------------------------------------------------------------------------- what it costs

--- In seconds. Far more than any of this takes, as other programs may keep the computer busy, and far less than comparing
--- every entry with every other one would.
local LIMIT = 2

local function timed(callback)
	local started = os.clock()
	local result = callback()
	return os.clock() - started, result
end

test("an ordinary review is quick", function()
	local world, grace = SettingsServer.withCreator()
	local snapshot = SettingsServer.read(world, grace)
	local request = SettingsServer.build(snapshot, { { "Interface.Prefix", "!" } }, "all")
	local seconds = timed(function()
		return SettingsServer.get(world, grace, "review", request)
	end)
	assert(seconds < LIMIT, string.format("%.2f s", seconds))
end)

test("a list with far too many entries is refused without comparing all of them", function()
	local world, grace = SettingsServer.withCreator()
	local snapshot = SettingsServer.read(world, grace)
	local users = {}
	for index = 1, 12000 do
		users[index] = 10000 + index
	end
	local request = SettingsServer.build(snapshot, { { "AntiCheat.Exempt.Users", users } }, "all")
	local seconds, answer = timed(function()
		return SettingsServer.get(world, grace, "review", request)
	end)
	assert(#answer.Problems > 0)
	assert(seconds < LIMIT, string.format("one request of 72 KB keeps the server busy for %.1f s", seconds))
end)

test("a saved list that is far too long doesn't keep every server busy at the start", function()
	local world = SettingsServer.new()
	local Document, Settings = module(world, "Settings.Document"), module(world, "Settings")
	local rules = {}
	for index = 1, 12000 do
		rules[index] = `rule number {index}`
	end
	local document = Document.Read(SettingsServer.document({ Rules = rules }))
	local seconds = timed(function()
		Settings.Use(document)
	end)
	assert(#Settings.Rules == 50)
	assert(
		seconds < LIMIT,
		string.format("%.1f s for a document of %d KB", seconds, Document.GetSize(document) // 1000)
	)
end)

test("deleting many roles at once doesn't keep the server busy", function()
	local world, grace = SettingsServer.withCreator()
	for first = 1, 121, 60 do
		local values = {}
		for index = first, first + 59 do
			table.insert(values, { `Roles.r{index}.Exists`, true })
			table.insert(values, { `Roles.r{index}.Level`, 300 + index / 1 })
			if #values > 190 then
				break
			end
		end
		if first < 121 then
			SettingsServer.save(world, grace, values, "all")
		end
	end
	local gone = {}
	for index = 1, 100 do
		gone[index] = { `Roles.r{index}.Exists`, false }
	end
	local snapshot = SettingsServer.read(world, grace)
	local request = SettingsServer.build(snapshot, gone, "all")
	local seconds, answer = timed(function()
		return SettingsServer.get(world, grace, "review", request)
	end)
	assert(answer.CanSave, SettingsServer.lines(answer))
	assert(seconds < LIMIT, string.format("a review of 100 deleted roles takes %.1f s", seconds))
end)

test("a new role with everything set is quick", function()
	local world, grace = SettingsServer.withCreator()
	local snapshot = SettingsServer.read(world, grace)
	local seconds = timed(function()
		return SettingsServer.get(
			world,
			grace,
			"review",
			SettingsServer.build(snapshot, {
				{ "Roles.a.Exists", true },
				{ "Roles.a.Level", 50 },
				{ "Roles.a.Permissions", { "moderation.*", "world.*" } },
			}, "all")
		)
	end)
	assert(seconds < LIMIT, string.format("%.2f s", seconds))
end)

Harness.finish()
