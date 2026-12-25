--[[
	Roles: who gets which one, what it allows, and every way of trying to get more than that.
]]

local Harness = require("./Harness")
local test = Harness.test

local STAFF = { owner = 1, admin = 2, moderator = 3, helper = 4 }
local NAMES = { "Ann", "Adam", "Mia", "Hugo" }

local function newServer(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		for _, role in config.Roles do
			if STAFF[role.Id] then
				role.Members.Users = { STAFF[role.Id] }
			end
		end
		if configure then
			configure(config)
		end
	end
	options.users = {
		{ Name = "Ann", UserId = 1 },
		{ Name = "Adam", UserId = 2 },
		{ Name = "Mia", UserId = 3 },
		{ Name = "Hugo", UserId = 4 },
		{ Name = "Offline", UserId = 50 },
	}
	local world = Harness.new(options)
	world:bootServer()
	return world
end

local function join(world, userId)
	return world:addPlayer({ Name = NAMES[userId], UserId = userId })
end

local function request(world, player, kind, payload)
	world:run(0.5)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

local function run(world, player, line)
	local response = request(world, player, "run", line)
	assert(response.Ok, response.Message)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

local function succeeds(world, player, line)
	local ok, message = run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return message
end

local function fails(world, player, line, expected)
	local ok, message = run(world, player, line)
	assert(not ok, `"{line}" should have failed, but answered: {message}`)
	assert(string.find(message, expected, 1, true), `"{line}" answered "{message}", not "{expected}"`)
end

local function contains(text, part)
	assert(type(text) == "string" and string.find(text, part, 1, true), `"{text}" does not contain "{part}"`)
end

--- The role a player has according to the server.
local function roleOf(world, player)
	local ok, message = run(world, player, "role")
	assert(ok, message)
	return string.match(message, " is (%a+) %(level")
end

local function savedRoles(world)
	local entry = world.datastores["Keystone_v1/global"] and world.datastores["Keystone_v1/global"].roles
	return if entry then entry.value else {}
end

test("roles come from user IDs, groups, passes and ownership, and the highest wins", function()
	local world = newServer({
		configure = function(config)
			local byId = {}
			for _, role in config.Roles do
				byId[role.Id] = role
			end
			byId.moderator.Members.Groups = { { Id = 7, MinRank = 100 } }
			byId.helper.Members.Groups = { { Id = 7, Rank = 50 } }
			byId.helper.Members.GamePasses = { 900 }
		end,
	})
	local function check(options, expected)
		assert(roleOf(world, world:addPlayer(options)) == expected, `{options.Name} is not {expected}`)
	end
	check({ Name = "Ann", UserId = 1 }, "Owner")
	check({ Name = "Rank100", UserId = 20, groups = { [7] = 100 } }, "Moderator")
	check({ Name = "Rank50", UserId = 21, groups = { [7] = 50 } }, "Helper")
	check({ Name = "Rank60", UserId = 22, groups = { [7] = 60 } }, "Player")
	check({ Name = "Buyer", UserId = 23, gamepasses = { 900 } }, "Helper")
	check({ Name = "Both", UserId = 24, gamepasses = { 900 }, groups = { [7] = 255 } }, "Moderator")
	world:assertNoErrors()
end)

test("a command that isn't allowed looks like one that doesn't exist", function()
	local world = newServer()
	local hugo = join(world, 4)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	for _, line in { "ban bob", "setrole bob helper", "lock", "bans", "unwarn bob" } do
		fails(world, hugo, line, "There is no command")
	end
	fails(world, bob, "kick hugo", "There is no command")
	fails(world, bob, "logs", "There is no command")
	for _, name in { "bans", "logs", "roles", "profile", "nothing" } do
		local response = request(world, bob, "query", { Name = name })
		assert(not response.Ok and response.Message == "You don't have access to this.")
	end
	world:assertNoErrors()
end)

test("nobody can give or take a role that is not below their own", function()
	local world = newServer()
	local ann, adam = join(world, 1), join(world, 2)
	local mia = join(world, 3)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })

	fails(world, adam, "setrole bob admin", "below your own")
	fails(world, adam, "setrole bob owner", "below your own")
	fails(world, adam, "temprole bob owner 1h", "below your own")
	fails(world, adam, "setrole ann player", "not below your role")
	fails(world, adam, "setrole 1 helper", "not below your role")
	fails(world, adam, "removerole ann", "not below your role")
	fails(world, adam, "setrole me owner", "own role")
	fails(world, adam, "setrole 2 moderator", "own role")
	fails(world, adam, "removerole me", "own role")
	fails(world, ann, "setrole bob owner", "below your own")
	assert(next(savedRoles(world)) == nil)

	contains(succeeds(world, adam, "setrole bob moderator"), "Bob is now Moderator")
	assert(roleOf(world, bob) == "Moderator")
	fails(world, bob, "kick mia", "not below your role")
	fails(world, mia, "kick bob", "not below your role")
	succeeds(world, ann, "setrole 50 admin")
	fails(world, adam, "removerole 50", "not below your role")
	fails(world, adam, "setrole 50 helper", "not below your role")
	world:assertNoErrors()
end)

test("in chat, nobody gets a role because of a name that nobody here has", function()
	local world = newServer()
	local ann = join(world, 1)
	world:run(1)
	for _, line in { "setrole offline admin", "temprole offline admin 1h" } do
		world:chat(ann, `;{line}`)
		world:run(1)
		assert(not savedRoles(world)["50"], `"{line}" gave a stranger a role`)
	end
	world:chat(ann, ";setrole @offline admin")
	world:run(1)
	assert(savedRoles(world)["50"].Role == "admin", "a complete username doesn't work from chat")
	world:chat(ann, ";removerole offline")
	world:run(1)
	assert(not savedRoles(world)["50"], "the role is still there")
	succeeds(world, ann, "setrole offline admin")
	world:assertNoErrors()
end)

test("the saved list is checked again while saving", function()
	-- Another server made Offline an admin, and this one has not heard of it.
	local datastores = {}
	local world = newServer({ datastores = datastores })
	local adam = join(world, 2)
	world:run(1)
	datastores["Keystone_v1/global"] = datastores["Keystone_v1/global"] or {}
	datastores["Keystone_v1/global"].roles = {
		value = { ["50"] = { Role = "admin", Name = "Offline", By = 1, ByName = "Ann", At = 1 } },
		version = 1,
		userIds = {},
		metadata = {},
	}
	fails(world, adam, "setrole 50 helper", "below your own")
	assert(savedRoles(world)["50"].Role == "admin")
	world:assertNoErrors()
end)

test("being demoted while a command runs stops it", function()
	local world = newServer()
	local ann = join(world, 1)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	local cat = world:addPlayer({ Name = "Cat", UserId = 11 })
	succeeds(world, ann, "setrole bob admin")
	world:run(1)

	-- Filtering takes long enough for the demotion to arrive in between.
	world.latency = 1
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local outcomes = {}
	local bobSide = world:clientOf(world.players[2])
	for index, line in { "kick cat rude", "setrole cat moderator", "ban 50 1h rude" } do
		world.scheduler:spawn(bobSide, function()
			local response = remote:InvokeServer("run", line)
			outcomes[index] = response.Results[1]
		end)
	end
	world:step()
	world.latency = 0.01
	succeeds(world, ann, "removerole bob")
	world.latency = 0.05
	world:waitFor(function()
		return outcomes[1] and outcomes[2] and outcomes[3]
	end, 30)
	for _, outcome in outcomes do
		assert(not outcome.Ok, `a demoted player's {outcome.Command} still worked`)
	end
	assert(#world.kicks == 0 and savedRoles(world)["11"] == nil and cat.Parent)
	world:assertNoErrors()
end)

test("being demoted while a reason is filtered stops the ban of someone offline", function()
	local world = newServer()
	local ann = join(world, 1)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	succeeds(world, ann, "setrole bob moderator")
	world:run(1)
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local outcome
	world.scheduler:spawn(world:clientOf(world.players[2]), function()
		outcome = remote:InvokeServer("run", "ban 50 1h rude").Results[1]
	end)
	-- Looking up the user takes 0.05 seconds. The filter is asked right after that.
	world:run(0.08)
	world.latency = 2
	world:run(0.05)
	world.latency = 0.01
	succeeds(world, ann, "removerole bob")
	assert(not outcome, "the ban was over before the demotion")
	world:waitFor(function()
		return outcome
	end)
	contains(outcome.Message, "Your role changed")
	assert(next(world.bans) == nil and bob.Parent)
	world:assertNoErrors()
end)

test("roles of offline users need a certain answer", function()
	local world = newServer({
		configure = function(config)
			config.Roles[2].Members.Groups = { { Id = 7, MinRank = 100 } }
		end,
	})
	local adam = join(world, 2)
	world:addUser({ Name = "Peer", UserId = 60, groups = { [7] = 200 } })
	fails(world, adam, "setrole 60 helper", "not below your role")
	world.failing["GroupService.GetGroupsAsync"] = true
	fails(world, adam, "setrole 60 helper", "could not be checked")
	fails(world, adam, "removerole 50", "could not be checked")
	assert(next(savedRoles(world)) == nil)
	world:assertNoErrors()
end)

test("roles from the configuration are explained, not removed", function()
	local world = newServer()
	local ann = join(world, 1)
	local mia = join(world, 3)
	fails(world, ann, "removerole mia", "Config.luau")
	fails(world, ann, "setrole mia player", "Config.luau")
	fails(world, ann, "setrole mia helper", "would change nothing")
	fails(world, ann, "removerole 50", "has no role")
	fails(world, ann, "temprole mia player 1h", "removerole")

	succeeds(world, ann, "setrole mia admin")
	assert(roleOf(world, mia) == "Admin")
	contains(succeeds(world, ann, "removerole mia"), "still Moderator")
	assert(roleOf(world, mia) == "Moderator")
	world:assertNoErrors()
end)

test("temporary roles end on time, here and while offline", function()
	local world = newServer()
	local ann = join(world, 1)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	contains(succeeds(world, ann, "temprole bob moderator 2m"), "for 2 minutes")
	contains(select(2, run(world, bob, "role")), "for another 1 minute")
	world:run(110, 0.25)
	assert(roleOf(world, bob) == "Moderator")
	world:run(15, 0.25)
	fails(world, bob, "kick ann", "There is no command")
	assert(roleOf(world, bob) == "Player")

	succeeds(world, ann, "setrole bob helper")
	contains(succeeds(world, ann, "temprole bob moderator 1h"), "replaced their saved role Helper")
	fails(world, ann, "temprole bob helper perm", "can't be longer")
	fails(world, ann, "temprole bob helper 5s", "can't be shorter")
	fails(world, ann, "temprole bob helper", "duration is missing")
	world:assertNoErrors()
end)

test("an expired role does not protect against someone below it", function()
	local world = newServer({
		datastores = {
			["Keystone_v1/global"] = {
				roles = {
					value = {
						["50"] = {
							Role = "admin",
							Name = "Offline",
							By = 1,
							ByName = "Ann",
							At = 1,
							Expires = 2,
						},
					},
					version = 1,
					userIds = {},
					metadata = {},
				},
			},
		},
	})
	succeeds(world, join(world, 2), "setrole 50 helper")
	assert(savedRoles(world)["50"].Role == "helper")
	world:assertNoErrors()
end)

test("roles reach other servers and survive an outage", function()
	local first = newServer()
	local second = newServer({ datastores = first.datastores, bus = first.bus })
	local ann = join(first, 1)
	local bob = second:addPlayer({ Name = "Bob", UserId = 10 })
	assert(roleOf(second, bob) == "Player")
	first:addUser({ Name = "Bob", UserId = 10 })
	succeeds(first, ann, "setrole 10 helper")
	first:run(0.5)
	second:run(1)
	assert(roleOf(second, bob) == "Helper")

	first.failDataStores = true
	fails(first, ann, "setrole 10 moderator", "could not be saved")
	first.failDataStores = false
	assert(savedRoles(first)["10"].Role == "helper")
	first:assertNoErrors({ allowWarnings = true })
	second:assertNoErrors()
end)

test("an older read of the roles doesn't give back one that was just taken away", function()
	local world = newServer()
	local ann = join(world, 1)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	--- Another server says that a role changed, so this one reads. The answer takes a while.
	local function readSlowly()
		world.slowReads.roles = 3
		world:awaitAs(world.server, function()
			world.game
				:GetService("MessagingService")
				:PublishAsync("Keystone", { Kind = "roles", From = "other" })
		end)
		world:run(0.3)
		assert(world.slowReads.roles == nil, "it didn't read")
	end
	succeeds(world, ann, "setrole bob helper")
	assert(roleOf(world, bob) == "Helper")
	readSlowly()
	succeeds(world, ann, "removerole bob")
	assert(roleOf(world, bob) == "Player")
	world:run(5)
	assert(roleOf(world, bob) == "Player", "the older read gave the role back")

	succeeds(world, ann, "setrole bob helper")
	readSlowly()
	succeeds(world, ann, "eraseuser 10")
	world:run(5)
	assert(roleOf(world, bob) == "Player", "the older read gave the role back after erasing them")
	world:assertNoErrors()
end)

test("a save whose answer comes late doesn't give back a role that was taken away meanwhile", function()
	local world = newServer()
	local other = newServer({ datastores = world.datastores, bus = world.bus })
	local ann, there = join(world, 1), join(other, 1)
	local bob = world:addPlayer({ Name = "Offline", UserId = 50 })
	local cleo = world:addPlayer({ Name = "Cleo", UserId = 11 })
	--- Gives Cleo a role, which is saved at once, but this server hears of that three seconds later.
	local function giveSlowly()
		world.slowAnswers.roles = 3
		local isAnswered = false
		world.scheduler:spawn(world:clientOf(world.players[1]), function()
			world.game.ReplicatedStorage.Keystone.Request:InvokeServer("run", "setrole cleo helper")
			isAnswered = true
		end)
		world:run(0.5)
		assert(world.slowAnswers.roles == nil and not isAnswered, "it wasn't saved, or answered at once")
	end
	-- Somebody else in this server, and then in another one.
	for what, remove in
		{
			["here"] = function()
				succeeds(world, ann, "removerole offline")
			end,
			["in another server"] = function()
				succeeds(other, there, "removerole 50")
				other:run(0.5)
				world:run(1)
			end,
		}
	do
		succeeds(world, ann, "setrole offline helper")
		giveSlowly()
		remove()
		assert(roleOf(world, bob) == "Player", `{what}: they still have it`)
		world:run(5)
		-- Their role is worked out again when they come back.
		world:removePlayer(bob)
		bob = world:addPlayer({ Name = "Offline", UserId = 50 })
		world:run(1)
		assert(roleOf(world, bob) == "Player", `{what}: the late answer gave the role back`)
		assert(roleOf(world, cleo) == "Helper", `{what}: what was saved with it is lost`)
		succeeds(world, ann, "removerole cleo")
	end
	world:assertNoErrors()
	other:assertNoErrors()
end)

test("a failed start with DataStores down never hands out or keeps roles it can't prove", function()
	local seeded = {
		["Keystone_v1/global"] = {
			roles = {
				value = { ["10"] = { Role = "admin", Name = "Bob", By = 1, ByName = "Ann", At = 1 } },
				version = 1,
				userIds = {},
				metadata = {},
			},
		},
	}
	local world = newServer({ datastores = seeded })
	world.failDataStores = true
	local mia = join(world, 3)
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(20, 0.1)
	assert(roleOf(world, bob) == "Player" and roleOf(world, mia) == "Moderator")
	-- Bob could be an admin, so he is not treated as someone Mia ranks above while offline.
	world:removePlayer(bob)
	fails(world, mia, "ban 10", "could not be checked")
	world.failDataStores = false
	bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(70, 0.1)
	assert(roleOf(world, bob) == "Admin")
	world:assertNoErrors({ allowWarnings = true })
end)

test("the roles query lists assignments and what may be changed", function()
	local world = newServer()
	local ann, adam = join(world, 1), join(world, 2)
	succeeds(world, ann, "setrole 50 admin")
	succeeds(world, adam, "setrole 4 moderator")
	local response = request(world, adam, "query", { Name = "roles" })
	assert(response.Ok, response.Message)
	local roles = {}
	for _, role in response.Data.Roles do
		roles[role.Id] = role
	end
	assert(response.Data.Roles[1].Id == "owner" and #response.Data.Roles == 5)
	assert(not roles.admin.CanAssign and roles.moderator.CanAssign and not roles.player.CanAssign)
	assert(roles.admin.Assignments[1].UserId == 50 and not roles.admin.Assignments[1].CanChange)
	assert(roles.admin.Assignments[1].ByName == "Ann" and roles.admin.Here[1].Name == "Adam")
	assert(roles.moderator.Assignments[1].Name == "Hugo" and roles.moderator.Assignments[1].CanChange)
	succeeds(world, ann, "roles")
	world:assertNoErrors()
end)

test("hostile requests are refused without errors", function()
	local world = newServer()
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local function send(...)
		world:run(0.5)
		return world:invokeRemote(bob, remote, ...)
	end
	assert(not send().Ok and not send(5).Ok and not send("setrole", "bob owner").Ok)
	for _, payload in { 5, {}, true, "", "   ", "&&", string.rep("a", 5000), "\0", "\255\254" } do
		local response = send("run", payload)
		assert(response.Ok and not response.Results[1].Ok)
	end
	for _, payload in { 5, {}, { Name = 5 }, { Name = "bans", Params = 5 }, { Name = {} } } do
		assert(not send("query", payload).Ok)
	end
	local allowed = 0
	for _ = 1, 40 do
		if world:invokeRemote(bob, remote, "run", "role").Ok then
			allowed += 1
		end
	end
	assert(allowed < 30, "requests are not limited")
	world:assertNoErrors()
end)

Harness.finish()
