-- What is saved about people, and how it is deleted.

local fs = require("@lune/fs")

local Harness = require("./Harness")
local test = Harness.test

local OWNER, ADMIN, MODERATOR, BOB, GONE = 1, 2, 3, 10, 50
local STORE = "Keystone_v1/global"

--- A document as DataStores have it.
local function entry(value)
	return { value = value, version = 1, userIds = {}, metadata = {} }
end

local function start(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		for _, role in config.Roles do
			if role.Id == "admin" then
				role.Members.Users = { ADMIN }
			elseif role.Id == "moderator" then
				role.Members.Users = { MODERATOR }
			end
		end
		if configure then
			configure(config)
		end
	end
	options.placeId = 4999
	options.users = {
		{ Name = "Olga", UserId = OWNER },
		{ Name = "Adam", UserId = ADMIN },
		{ Name = "Mia", UserId = MODERATOR },
		{ Name = "Bob", UserId = BOB },
		{ Name = "Gone", UserId = GONE },
		{ Name = "Other", UserId = 777 },
	}
	local world = Harness.new(options)
	world:bootServer()
	local people = {
		olga = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		adam = world:addPlayer({ Name = "Adam", UserId = ADMIN }),
		mia = world:addPlayer({ Name = "Mia", UserId = MODERATOR }),
	}
	world:run(1)
	return world, people
end

local function request(world, player, kind, payload)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

local function run(world, player, line)
	local result = request(world, player, "run", line).Results[1]
	return result.Ok, result.Message or ""
end

local function succeed(world, player, line)
	local ok, message = run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return message
end

local function refuse(world, player, line, expected)
	local ok, message = run(world, player, line)
	assert(not ok and string.find(message, expected, 1, true), `"{line}" answered "{message}"`)
end

local function saved(world, key)
	local found = (world.datastores[STORE] or {})[key]
	return found and found.value
end

--- Everywhere in the saved data where a value or a key is one of the given ones.
local function findSaved(world, wanted)
	local places = {}
	local function search(value, path)
		if table.find(wanted, value) then
			table.insert(places, path)
		elseif type(value) == "table" then
			for key, inner in value do
				if table.find(wanted, key) then
					table.insert(places, `{path}.{key}`)
				end
				search(inner, `{path}.{key}`)
			end
		end
	end
	for key, document in world.datastores[STORE] do
		search(document.value, key)
	end
	table.sort(places)
	return places
end

local function listing(world, player)
	for index = #world.traffic, 1, -1 do
		local sent = world.traffic[index]
		if sent.player == player.Name and sent.arguments[1] == "listing" then
			return sent.arguments[2]
		end
	end
	return error("nothing was listed")
end

local function detail(list, label)
	for _, row in list.Rows do
		if row.Label == label then
			return row.Detail
		end
	end
	return error(`{label} is not listed`)
end

test("staff are saved by user ID only, and shown with the name they have now", function()
	local world, people = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	succeed(world, people.mia, "warn bob spamming")
	succeed(world, people.mia, "mute bob 1h spamming")
	succeed(world, people.mia, "ban gone 1d cheating")
	succeed(world, people.adam, "setrole gone helper")
	succeed(world, people.adam, "setwarp Tower")
	world:run(1)
	local names = findSaved(world, { "Mia", "Adam", "ByName" })
	assert(#names == 0, `staff are named in {table.concat(names, ", ")}`)
	assert(saved(world, "user/10").Warnings[1].By == MODERATOR)

	local profile = request(world, people.olga, "query", { Name = "profile", Params = { UserId = BOB } }).Data
	assert(profile.Warnings[1].ByName == "Mia" and profile.Mute.ByName == "Mia")
	assert(request(world, people.olga, "query", { Name = "bans" }).Data.Bans[1].ByName == "Mia")
	for _, role in request(world, people.olga, "query", { Name = "roles" }).Data.Roles do
		for _, assignment in role.Assignments or {} do
			assert(assignment.ByName == "Adam")
		end
	end
	assert(bob)
	world:assertNoErrors()
end)

test("documents of one person carry their user ID", function()
	local world, people = start()
	world:addPlayer({ Name = "Bob", UserId = BOB })
	succeed(world, people.mia, "warn bob spamming")
	succeed(world, people.mia, "ban gone")
	succeed(world, people.adam, "theme paper")
	world:run(5)
	local documents = world.datastores[STORE]
	for key, userId in { ["user/10"] = BOB, ["user/50"] = GONE, theme_2 = ADMIN } do
		assert(#documents[key].userIds == 1 and documents[key].userIds[1] == userId, key)
	end
	assert(#documents.bans.userIds == 0, "the ban list belongs to nobody in particular")
	world:assertNoErrors()
end)

test("names of staff in older data are not used, and go with the next change", function()
	local world, people = start({
		datastores = {
			[STORE] = {
				["user/10"] = entry({
					Warnings = {
						{ Number = 1, Reason = "old", By = GONE, ByName = "OldName", At = 1760000000 },
					},
				}),
				bans = entry({
					["50"] = { UserId = GONE, Name = "Gone", By = BOB, ByName = "OldName", At = 1760000000 },
				}),
				roles = entry({
					["50"] = { Role = "helper", Name = "Gone", By = BOB, ByName = "OldName", At = 1 },
				}),
			},
		},
	})
	world:addPlayer({ Name = "Bob", UserId = BOB })
	local profile = request(world, people.olga, "query", { Name = "profile", Params = { UserId = BOB } }).Data
	assert(profile.Warnings[1].ByName == "Gone" and profile.Warnings[1].Reason == "old")
	succeed(world, people.mia, "warn bob again")
	succeed(world, people.mia, "ban other")
	succeed(world, people.olga, "setrole bob helper")
	world:run(1)
	local names = findSaved(world, { "OldName", "ByName" })
	assert(#names == 0, `the old name is still in {table.concat(names, ", ")}`)
	assert(
		#saved(world, "user/10").Warnings == 2 and saved(world, "bans")["50"] and saved(world, "roles")["50"]
	)
	world:assertNoErrors()
end)

test("eraseuser deletes everything about someone, whether or not they still exist", function()
	local world, people = start({
		datastores = {
			[STORE] = {
				warps_77 = entry({ tower = { Name = "Tower", X = 1, Y = 2, Z = 3, Heading = 0, By = BOB } }),
				-- As saved by a server with code execution on.
				code_scripts = entry({
					a = { Name = "a", Source = "return 1", By = BOB, Revision = 1, At = 1 },
				}),
				theme_10 = entry("Paper"),
				capes_10 = entry("simple"),
				sounds_10 = entry("quiet"),
				shake_10 = entry("low"),
				["user/11"] = entry({
					Warnings = { { Number = 1, Reason = "x", By = BOB, At = 1767000000 } },
				}),
			},
		},
	})
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	succeed(world, people.adam, "setrole bob moderator")
	succeed(world, bob, "ban gone 7d")
	succeed(world, people.adam, "removerole bob")
	succeed(world, people.adam, "setrole bob helper")
	succeed(world, people.mia, "warn bob spamming")
	succeed(world, people.mia, "mute bob")
	succeed(world, people.mia, "ban other perm x")
	world:run(1)
	assert(#findSaved(world, { BOB, "10", "Bob" }) > 5)

	succeed(world, people.olga, "eraseuser 10")
	world:run(5)
	local left = findSaved(world, { BOB, "10", "Bob" })
	-- Only as the one who warned and banned others, which the answer says.
	local where = table.concat(left, ", ")
	assert(where == "user/11.Warnings.1.By, user/50.Ban.By", `he is still in {where}`)
	for _, key in { "user/10", "theme_10", "sounds_10", "capes_10", "shake_10" } do
		assert(saved(world, key) == nil, key)
	end
	assert(saved(world, "warps_77").tower.X == 1 and saved(world, "code_scripts").a.Source == "return 1")
	assert(saved(world, "bans")["50"].By == 0 and saved(world, "bans")["777"], "bans of others are gone")

	-- At once in this server as well.
	local list = listing(world, people.olga)
	assert(detail(list, "Warnings, mute, ban") == "Deleted")
	assert(detail(list, "Punishments they gave") and detail(list, "Bans at Roblox"))
	succeed(world, people.mia, "mutes")
	assert(#listing(world, people.mia).Rows == 0, "the mute goes on")
	refuse(world, bob, "warn mia x", "There is no command")
	succeed(world, people.mia, "bans")
	succeed(world, people.mia, "baninfo gone")
	assert(#findSaved(world, { "Bob" }) == 0)

	-- A second time finds nothing and changes nothing. Nor does someone nobody has heard of.
	succeed(world, people.olga, "eraseuser 10")
	succeed(world, people.olga, "eraseuser 987654321")
	refuse(world, people.olga, "eraseuser bob", "needs a number")
	refuse(world, people.olga, "eraseuser 0", "can't be lower")
	world:assertNoErrors()
end)

test("a theme that is about to be saved doesn't come back", function()
	local world, people = start()
	succeed(world, people.adam, "theme paper")
	succeed(world, people.adam, "theme terminal")
	succeed(world, people.olga, "eraseuser 2")
	world:run(30)
	assert(saved(world, "theme_2") == nil, "the theme was saved again")
	world:assertNoErrors()
end)

test("only the highest role erases, after being asked, and never from chat", function()
	local world, people = start({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					table.insert(role.Permissions, "*")
				end
			end
		end,
	})
	refuse(world, people.adam, "eraseuser 10", "Only Owner can do this.")
	refuse(world, people.mia, "eraseuser 10", "There is no command")
	for _, command in request(world, people.olga, "hello").Catalog.Commands do
		assert(command.Name ~= "eraseuser" or command.Dangerous, "nothing asks first")
	end
	world:chat(people.olga, ";eraseuser 10")
	world:run(1)
	local toast
	for _, sent in world.traffic do
		if sent.player == "Olga" and sent.arguments[1] == "toast" then
			toast = sent.arguments[2].Text
		end
	end
	assert(toast == "Use the command bar for this, which asks first.", toast)
	world:assertNoErrors()
end)

test("a part that can't be deleted is named, and the rest is done", function()
	local world, people = start()
	world:addPlayer({ Name = "Bob", UserId = BOB })
	succeed(world, people.mia, "warn bob x")
	world.failing["DataStore.RemoveAsync"] = true
	refuse(world, people.olga, "eraseuser 10", "Run it again")
	local list = listing(world, people.olga)
	assert(detail(list, "Warnings, mute, ban") == "Failed, run it again")
	assert(detail(list, "Ban list") == "Deleted")
	world.failing["DataStore.RemoveAsync"] = nil
	succeed(world, people.olga, "eraseuser 10")
	assert(saved(world, "user/10") == nil)
	world:assertNoErrors({ allowWarnings = true })
end)

test("other servers forget as well", function()
	local bus, datastores = {}, {}
	local world, people = start({ bus = bus, datastores = datastores })
	local other = start({ bus = bus, datastores = datastores })
	local bob = other:addPlayer({ Name = "Bob", UserId = BOB })
	world:addPlayer({ Name = "Bob", UserId = BOB })
	succeed(world, people.mia, "mute bob")
	succeed(world, people.adam, "setrole bob moderator")
	world:run(1)
	other:run(3)
	local keystone = other.game.ServerScriptService.Keystone
	local moderation = other:require(keystone.Features.Moderation.Server.Moderation)
	local permissions = other:require(keystone.Server.Permissions)
	assert(moderation.IsMuted(bob) and permissions.GetRole(bob).Id == "moderator", "nothing arrived")
	succeed(world, people.olga, "eraseuser 10")
	world:run(1)
	other:run(3)
	assert(not moderation.IsMuted(bob), "the mute goes on")
	assert(permissions.GetRole(bob).Id == "player", "the role stays")
	other:assertNoErrors()
	world:assertNoErrors()
end)

test("old warnings are forgotten, unless Config.luau keeps them", function()
	for days, expected in { [365] = 1, [0] = 2, [100000] = 2 } do
		local now = os.time({ year = 2026, month = 1, day = 1 })
		local world, people = start({
			startTime = now,
			datastores = {
				[STORE] = {
					["user/10"] = entry({
						Warnings = {
							{ Number = 1, Reason = "old", By = 3, At = now - 400 * 86400 },
							{ Number = 2, Reason = "new", By = 3, At = now - 300 * 86400 },
						},
						Mute = { By = 3, At = now - 9000, Expires = now - 8000 },
					}),
				},
			},
			configure = function(config)
				config.Moderation.WarningDays = days
				config.Moderation.WarningsBeforeKick = 0
			end,
		})
		world:addPlayer({ Name = "Bob", UserId = BOB })
		succeed(world, people.mia, "warnings bob")
		assert(
			#listing(world, people.mia).Rows == expected,
			`{#listing(world, people.mia).Rows} with {days} days`
		)
		succeed(world, people.mia, "warn bob again")
		local record = saved(world, "user/10")
		assert(#record.Warnings == expected + 1 and record.Warnings[expected + 1].Number == 3)
		assert(record.Mute == nil, "a mute that ended is kept")
		world:assertNoErrors()
	end
end)

test("the licences are in the model and match those in the repository", function()
	local source = fs.readFile("src/Licences.luau")
	local plain = string.gsub(source, "%s+", " ")
	local function contains(text, what)
		assert(string.find(plain, (string.gsub(text, "%s+", " ")), 1, true), `{what} is missing`)
	end
	local licence = fs.readFile("LICENSE")
	contains(string.match(licence, "Permission is hereby granted.*SOFTWARE%."), "the licence")
	contains(string.match(licence, "Copyright [^\n]*"), "the copyright of Keystone")
	local count = 0
	for block in string.gmatch(fs.readFile("NOTICE.md"), "```text\n(.-)```") do
		count += 1
		contains(string.match(block, "Copyright [^\n]*"), "a copyright line of NOTICE.md")
		contains(string.match(block, "Permission is hereby granted.*SOFTWARE%."), "a licence of NOTICE.md")
	end
	assert(count == 2, `{count} licences in NOTICE.md`)
	contains("Copyright (c) 2026 Drew Bokman and NewDex contributors.", "New Dex")
	for _, name in
		{ "SnowyShiro", "karl-police", "EasternBloxxer", "xs4u", "GuestDaProtogen", "LorekeeperZinnia" }
	do
		contains(name, name)
	end
	for _, path in
		{
			"src/Server/Dex/init.luau",
			"src/Shared/Flight.luau",
			"src/Features/Movement/Client/Effects/Fly.luau",
		}
	do
		local text = fs.readFile(path)
		assert(
			not string.find(path, "Dex", 1, true)
				or string.find(text, "Copyright (c) 2026 Drew Bokman and NewDex contributors", 1, true),
			path
		)
		assert(
			string.find(text, "Copyright (c) 2016-2026 Sceleratis", 1, true)
				and string.find(text, "Keystone/Licences", 1, true),
			path
		)
	end
	local world = start()
	assert(world.game.ServerScriptService.Keystone.Licences:IsA("ModuleScript"))
end)

Harness.finish()
