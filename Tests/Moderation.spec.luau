--[[
	Kicks, bans, warnings, mutes, jail, the server lock and logs, run the way a client would: as
	text through the Request remote.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local test = Harness.test

local STAFF = { owner = 1, admin = 2, moderator = 3, helper = 4 }

--- A server with one member of each staff role configured by user ID.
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
	options.users = options.users
		or {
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

local function request(world, player, kind, payload)
	-- Regains the allowance used by earlier requests.
	world:run(0.5)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

--- Runs one command. Returns whether it worked and the message.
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

local function query(world, player, name, params)
	local response = request(world, player, "query", { Name = name, Params = params })
	assert(response.Ok, response.Message)
	return response.Data
end

--- The last thing of a kind the server sent to a player.
local function lastPush(world, player, kind)
	world:run(0.1)
	for index = #world.traffic, 1, -1 do
		local entry = world.traffic[index]
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == kind then
			return entry.arguments[2]
		end
	end
	return nil
end

local function contains(text, part)
	assert(type(text) == "string" and string.find(text, part, 1, true), `"{text}" does not contain "{part}"`)
end

local function saved(world, key)
	local entry = world.datastores["Keystone_v1/global"] and world.datastores["Keystone_v1/global"][key]
	return entry and entry.value
end

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {tostring(actual)}, not {tostring(expected)}`, 2)
	end
end

--- Whether a chat message reaches the others.
local function canTalk(world, player)
	local before = #world.chatLog
	world:chat(player, "hello")
	return #world.chatLog > before
end

test("kick removes players with a filtered reason and a readable message", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world:addPlayer({ Name = "Bob", UserId = 10 })
	world:addPlayer({ Name = "Cat", UserId = 11 })
	contains(succeeds(world, mia, "kick bob being a badword today"), "Kicked Bob")
	world:run(0.1)
	assert(#world.kicks == 1 and world.kicks[1].Name == "Bob")
	contains(world.kicks[1].message, "being a ####### today")

	-- Roblox throws away messages above 500 bytes, and one character can take several.
	succeeds(world, mia, "kick cat " .. string.rep("漢", 150))
	world:run(0.1)
	assert(#world.kicks[2].message <= 500 and utf8.len(world.kicks[2].message))
	contains(world.kicks[2].message, "漢...")
	fails(world, mia, "kick me", "yourself")
	fails(world, mia, "kick all " .. string.rep("a", 201), "at most 200")
	world:assertNoErrors()
end)

test("kicking everyone spares the caller and everyone who is not below them", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world:addPlayer({ Name = "Adam", UserId = 2 })
	world:addPlayer({ Name = "Bob", UserId = 10 })
	world:addPlayer({ Name = "Cat", UserId = 11 })
	contains(succeeds(world, mia, "kick all"), "Bob and Cat")
	world:run(0.1)
	assert(#world.kicks == 2 and #world.players == 2)
	fails(world, mia, "kick adam", "not below your role")
	world:assertNoErrors()
end)

test("nothing happens when the text filter is down", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world:addPlayer({ Name = "Bob", UserId = 10 })
	world.failing["TextService.FilterStringAsync"] = true
	for _, line in { "kick bob rude", "ban bob 1h rude", "warn bob rude", "mute bob 1h rude" } do
		fails(world, mia, line, "text filter")
	end
	assert(#world.kicks == 0 and saved(world, "user/10") == nil and not world.bans[10])
	succeeds(world, mia, "kick bob")
	world:assertNoErrors()
end)

test("a target who leaves while the reason is filtered is reported", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world.scheduler:delay(world.test, 0.52, function()
		world:removePlayer(bob)
	end)
	fails(world, mia, "kick bob rude", "already left")
	assert(#world.kicks == 0)
	world:assertNoErrors()
end)

test("ban works on people in the server and offline ones, and unban lifts it", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world:addPlayer({ Name = "Bob", UserId = 10 })

	contains(succeeds(world, mia, "ban bob 7d badword spam"), "Banned Bob for 7 days")
	world:run(0.2)
	local ban = world.bans[10][1]
	assert(ban.Duration == 7 * 86400 and ban.DisplayReason == "####### spam")
	contains(ban.PrivateReason, "By Mia (3)")
	assert(world:addPlayer({ Name = "Bob", UserId = 10 }) == nil, "Bob got back in")

	contains(succeeds(world, mia, "ban @offline"), "permanently")
	assert(world.bans[50][1].Duration == -1)
	local listed = query(world, mia, "bans", {})
	assert(listed.Total == 2 and listed.Pages == 1 and not listed.Problem)
	assert(listed.Bans[1].UserId == 50 and listed.Bans[1].Expires == nil)
	assert(listed.Bans[2].Name == "Bob" and listed.Bans[2].Reason == "####### spam")
	assert(query(world, mia, "bans", { Search = "SPAM" }).Total == 1)
	assert(query(world, mia, "bans", { Search = "50" }).Bans[1].Name == "offline")

	contains(succeeds(world, mia, "unban 50"), "Unbanned Offline")
	assert(world.bans[50][1].Ban == false)
	assert(query(world, mia, "bans", {}).Total == 1)
	succeeds(world, mia, "bans")
	assert(lastPush(world, mia, "open").Page == "bans")
	world:assertNoErrors()
end)

test("in chat, a name that nobody here has isn't taken for a stranger's username", function()
	local world = newServer({ users = { { Name = "Mia", UserId = 3 }, { Name = "bob", UserId = 777 } } })
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local offender = world:addPlayer({ Name = "xx_bob12", DisplayName = "Bob", UserId = 10 })
	world:run(1)
	world:removePlayer(offender)
	world:chat(mia, ";ban bob")
	world:run(1)
	expect(world.bans[777], nil, "the ban of somebody who never was here")
	local toast = lastPush(world, mia, "toast")
	expect(toast.Kind, "error", "the kind of answer")
	expect(
		toast.Text,
		'Nobody here is called "bob". For the account with that username type @bob, or use the command bar.',
		"the answer"
	)

	world:chat(mia, ";ban @bob 1d")
	world:run(1)
	assert(world.bans[777], "a complete username doesn't work from chat")
	world:chat(mia, ";unban bob")
	world:run(1)
	expect(world.bans[777][1].Ban, false, "whether they are still banned")
	world:chat(mia, ";ban 777 1d")
	world:run(1)
	expect(world.bans[777][1].Ban, true, "whether a user ID works from chat")
	succeeds(world, mia, "unban 777")

	-- The command bar says that they aren't here, and asks.
	succeeds(world, mia, "ban bob 1d")

	-- Whoever is here can still be shortened.
	local cleo = world:addPlayer({ Name = "Cleopatra", UserId = 11 })
	world:run(1)
	world:chat(mia, ";ban cleo 1d")
	world:run(1)
	assert(world.bans[cleo.UserId], "Cleopatra isn't banned")
	world:assertNoErrors()
end)

test("ban respects rank for offline users and refuses when it can't be checked", function()
	local world = newServer({
		configure = function(config)
			config.Roles[1].Members.Groups = { { Id = 77, MinRank = 200 } }
		end,
	})
	world:addUser({ Name = "Boss", UserId = 60, groups = { [77] = 250 } })
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	fails(world, mia, "ban @boss", "not below your role")
	fails(world, mia, "ban 2", "not below your role")
	world.failing["GroupService.GetGroupsAsync"] = true
	fails(world, mia, "ban @offline", "could not be checked")
	assert(next(world.bans) == nil)
	fails(world, mia, "ban me", "yourself")
	world:assertNoErrors()
end)

test("ban lengths are limited", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	fails(world, mia, "ban 50 999999999999999999999y", "10 years")
	fails(world, mia, "ban 50 30s", "can't be shorter than 1 minute")
	fails(world, mia, "ban 50 0d", "length of time")
	fails(world, mia, "ban 50 nan", "length of time")
	fails(world, mia, "ban 50 rude", "length of time")
	fails(world, mia, "ban 99999999999999999999999", "no user")
	assert(next(world.bans) == nil)
	world:assertNoErrors()
end)

test("a refused ban changes nothing, an unsaved one says so", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world.failing["Players.BanAsync"] = true
	fails(world, mia, "ban 50 1d", "did not accept")
	assert(saved(world, "bans") == nil)
	world.failing["Players.BanAsync"] = nil
	world.failDataStores = true
	contains(succeeds(world, mia, "ban 50 1d"), "ban list could not be updated")
	assert(world.bans[50][1].Ban)
	contains(query(world, mia, "bans", {}).Problem, "could not be loaded")
	world:assertNoErrors({ allowWarnings = true })
end)

test("expired bans leave the list and the list stays bounded", function()
	local list = {}
	for id = 1, 2100 do
		list[tostring(1000 + id)] = {
			UserId = 1000 + id,
			Name = `User{id}`,
			By = 1,
			ByName = "Ann",
			At = 1000000000 + id,
			Expires = if id > 2090 then 1000000001 else nil,
		}
	end
	local world = newServer({
		datastores = {
			["Keystone_v1/global"] = { bans = { value = list, version = 1, userIds = {}, metadata = {} } },
		},
	})
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local first = query(world, mia, "bans", {})
	assert(first.Total == 2090 and #first.Bans == 50 and first.Pages == 42)
	local last = query(world, mia, "bans", { Page = 9999 })
	assert(last.Page == 42 and #last.Bans == 40)
	for _, page in { 0, -1, 1.5, 0 / 0, math.huge, "2", {} } do
		assert(query(world, mia, "bans", { Page = page, Search = {} }).Page == 1)
	end

	succeeds(world, mia, "ban 50")
	local after = saved(world, "bans")
	local count = 0
	for _ in after do
		count += 1
	end
	assert(count == 2000 and after["50"] and not after["1001"] and not after["3095"])
	world:assertNoErrors()
end)

test("baninfo combines Roblox's history with what was saved", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	succeeds(world, mia, "ban 50 1d rude")
	world:run(5)
	succeeds(world, mia, "unban 50")
	world:run(5)
	succeeds(world, mia, "baninfo 50")
	local rows = lastPush(world, mia, "listing").Rows
	assert(#rows == 3 and rows[1].Label == "Not banned" and rows[2].Label == "Unbanned")
	contains(rows[3].Label, "Banned for 1 day: rude")
	contains(rows[3].Detail, "By Mia")
	succeeds(world, mia, "ban 50 2d again")
	world.failing["Players.GetBanHistoryAsync"] = true
	succeeds(world, mia, "baninfo 50")
	rows = lastPush(world, mia, "listing").Rows
	contains(rows[2].Label, "Banned: again")
	world:assertNoErrors({ allowWarnings = true })
end)

test("warnings add up, survive rejoining and end in a kick", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	fails(world, hugo, "warn bob", "reason is missing")
	contains(succeeds(world, hugo, "warn bob first badword"), "1 warning.")
	local shown = lastPush(world, bob, "announce")
	assert(shown.Title == "You have been warned" and shown.Text == "first #######")
	world:removePlayer(bob)
	bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	contains(succeeds(world, hugo, "warn bob second"), "2 warnings.")

	-- Two at the same moment must both count.
	local remote = world.game.ReplicatedStorage.Keystone.Request
	world.updateConflicts = 1
	local answered = 0
	for _, moderator in { hugo, mia } do
		world.scheduler:spawn(
			world:clientOf(world.players[table.find({ "Hugo", "Mia" }, moderator.Name)]),
			function()
				remote:InvokeServer("run", "warn bob again")
				answered += 1
			end
		)
	end
	world:waitFor(function()
		return answered == 2
	end)
	world:run(0.2)
	assert(#saved(world, "user/10").Warnings == 4, `{#saved(world, "user/10").Warnings} warnings`)
	assert(#world.kicks == 1)
	contains(world.kicks[1].message, "after")

	succeeds(world, mia, "warnings 10")
	local rows = lastPush(world, mia, "listing").Rows
	assert(#rows == 4)
	contains(rows[4].Label, "1. first")
	contains(succeeds(world, mia, "unwarn 10 1"), "warning 1")
	contains(succeeds(world, mia, "unwarn 10"), "warning 4")
	fails(world, mia, "unwarn 10 1", "no warning with number 1")
	fails(world, hugo, "unwarn 10", "There is no command")
	assert(#saved(world, "user/10").Warnings == 2)
	world:assertNoErrors()
end)

test("a warning counts once when Roblox saves it and answers with an error", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world.lostAnswers["user/10"] = 2
	contains(succeeds(world, mia, "warn bob spam"), "1 warning.")
	assert(#saved(world, "user/10").Warnings == 1, `{#saved(world, "user/10").Warnings} warnings`)
	assert(#world.kicks == 0, "one warning got somebody kicked")

	-- The same words again are another warning.
	contains(succeeds(world, mia, "warn bob spam"), "2 warnings.")
	world.lostAnswers["user/10"] = 1
	contains(succeeds(world, mia, "unwarn bob"), "warning 2")
	assert(#saved(world, "user/10").Warnings == 1, "it took away more than one")
	world.lostAnswers["user/10"] = 1
	contains(succeeds(world, mia, "unwarn bob 1"), "warning 1")
	assert(bob.Parent)
	world:assertNoErrors()
end)

test("it also counts once when somebody else warns them before it is tried again", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world:addPlayer({ Name = "Bob", UserId = 10 })
	world.lostAnswers["user/10"] = 1
	local isAnswered = false
	world.scheduler:spawn(world:clientOf(world.players[1]), function()
		world.game.ReplicatedStorage.Keystone.Request:InvokeServer("run", "warn bob first")
		isAnswered = true
	end)
	world:waitFor(function()
		return saved(world, "user/10") ~= nil
	end)
	succeeds(world, mia, "warn bob second")
	assert(not isAnswered, "the first one wasn't tried again after the second")
	world:waitFor(function()
		return isAnswered
	end)
	assert(#saved(world, "user/10").Warnings == 2, `{#saved(world, "user/10").Warnings} warnings`)
	assert(#world.kicks == 0)
	succeeds(world, mia, "warnings 10")
	assert(#lastPush(world, mia, "listing").Rows == 2)
	world:assertNoErrors()
end)

test("taking a warning away takes one, also when they get another before it is tried again", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	world:addPlayer({ Name = "Bob", UserId = 10 })
	succeeds(world, mia, "warn bob first")
	world.lostAnswers["user/10"] = 1
	local isAnswered = false
	world.scheduler:spawn(world:clientOf(world.players[1]), function()
		world.game.ReplicatedStorage.Keystone.Request:InvokeServer("run", "unwarn bob")
		isAnswered = true
	end)
	world:waitFor(function()
		return #saved(world, "user/10").Warnings == 0
	end)
	succeeds(world, hugo, "warn bob second")
	assert(not isAnswered, "the first one wasn't tried again after the second")
	world:waitFor(function()
		return isAnswered
	end)
	local left = saved(world, "user/10").Warnings
	assert(#left == 1 and left[1].Reason == "second", `{#left} warnings are left`)
	world:assertNoErrors()
end)

test("saved warnings are bounded and an outage warns nobody", function()
	local world = newServer({
		configure = function(config)
			config.Moderation.WarningsBeforeKick = 0
		end,
	})
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	for index = 1, 55 do
		succeeds(world, mia, `warn bob number {index}`)
	end
	local warnings = saved(world, "user/10").Warnings
	assert(#warnings == 50 and warnings[1].Number == 6 and warnings[50].Number == 55)
	assert(#world.kicks == 0)
	world.failDataStores = true
	local before = #world.traffic
	fails(world, mia, "warn bob lost", "nobody was warned")
	for index = before + 1, #world.traffic do
		assert(world.traffic[index].arguments[1] ~= "announce" or world.traffic[index].player ~= bob.Name)
	end
	world:assertNoErrors({ allowWarnings = true })
end)

test("mute covers every channel, later ones too, and ends on time", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	assert(canTalk(world, bob))
	contains(succeeds(world, hugo, "mute bob 1m badword"), "Muted Bob for 1 minute")
	contains(lastPush(world, bob, "toast").Text, "#######")
	assert(not canTalk(world, bob) and canTalk(world, hugo))

	local channel = world.game:GetService("TextChatService").TextChannels
	world:await(function()
		local later = channel.RBXGeneral:Clone()
		for _, child in later:GetChildren() do
			child:Destroy()
		end
		later.Name = "Later"
		later.Parent = channel
		later:AddUserAsync(10)
	end)
	world:run(0.1)
	local source = channel.Later:FindFirstChildWhichIsA("TextSource")
	assert(source.CanSend == false, "a later channel is open")

	succeeds(world, hugo, "mutes")
	contains(lastPush(world, hugo, "listing").Rows[1].Detail, "ends in")
	world:run(60, 0.25)
	assert(canTalk(world, bob) and source.CanSend)
	contains(lastPush(world, bob, "toast").Text, "no longer muted")
	world:assertNoErrors()
end)

test("a mute holds after rejoining and in other servers, and unmute reaches them", function()
	local first = newServer()
	local shared = { datastores = first.datastores, bus = first.bus }
	local second = newServer({ datastores = shared.datastores, bus = shared.bus })
	local hugo = first:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = first:addPlayer({ Name = "Bob", UserId = 10 })
	succeeds(first, hugo, "mute bob")
	first:removePlayer(bob)
	bob = first:addPlayer({ Name = "Bob", UserId = 10 })
	assert(not canTalk(first, bob), "rejoining cleared the mute")
	first:removePlayer(bob)

	local there = second:addPlayer({ Name = "Bob", UserId = 10 })
	second:run(0.5)
	assert(not canTalk(second, there), "another server cleared the mute")
	contains(succeeds(first, hugo, "unmute 10"), "Unmuted Bob")
	first:run(0.5)
	second:run(1)
	assert(canTalk(second, there), "the unmute did not reach the other server")
	fails(first, hugo, "unmute 10", "is not muted")
	first:assertNoErrors()
	second:assertNoErrors()
end)

test("an unmute reaches another server although the message about it got lost", function()
	local first = newServer()
	local second = newServer({ datastores = first.datastores, bus = first.bus })
	local hugo = first:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = first:addPlayer({ Name = "Bob", UserId = 10 })
	succeeds(first, hugo, "mute bob")
	first:removePlayer(bob)
	local there = second:addPlayer({ Name = "Bob", UserId = 10 })
	second:run(0.5)
	second.loseMessages = true
	succeeds(first, hugo, "unmute 10")
	second:run(5)
	assert(not canTalk(second, there))
	second:run(400, 1)
	assert(canTalk(second, there), "they stay muted as long as they are there")
	first:assertNoErrors()
	second:assertNoErrors()
end)

test("a mute during an outage holds in this server and says so", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	world.failDataStores = true
	contains(succeeds(world, hugo, "mute bob 1h"), "only applies in this server")
	assert(not canTalk(world, bob))
	world:removePlayer(bob)
	world.failDataStores = false
	bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	assert(not canTalk(world, bob), "rejoining cleared an unsaved mute")
	contains(lastPush(world, bob, "toast").Text, "You are muted for 59 minutes")
	world:assertNoErrors({ allowWarnings = true })
end)

test("someone who joins during an outage is muted once it ends", function()
	local first = newServer()
	local hugo = first:addPlayer({ Name = "Hugo", UserId = 4 })
	first:addPlayer({ Name = "Bob", UserId = 10 })
	succeeds(first, hugo, "mute bob")
	local second = newServer({ datastores = first.datastores })
	second:run(1)
	second.failDataStores = true
	local bob = second:addPlayer({ Name = "Bob", UserId = 10 })
	second:run(15, 0.1)
	second.failDataStores = false
	second:run(40, 0.1)
	assert(not canTalk(second, bob))
	second:assertNoErrors({ allowWarnings = true })
end)

test("a save that is retried can't undo a later unmute", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	world.failDataStores = true
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local muted = false
	world.scheduler:spawn(world:clientOf(world.players[1]), function()
		remote:InvokeServer("run", "mute bob")
		muted = true
	end)
	assert(hugo)
	world:run(0.5)
	assert(not canTalk(world, bob))
	world.failDataStores = false
	run(world, mia, "unmute bob")
	world:waitFor(function()
		return muted
	end, 20)
	assert(canTalk(world, bob))
	assert(not (saved(world, "user/10") or {}).Mute, "the retried save muted Bob again")
	world:assertNoErrors({ allowWarnings = true })
end)

test("an unmute leaves alone what the experience silenced", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	local general = world.game:GetService("TextChatService").TextChannels.RBXGeneral
	local source
	for _, child in general:GetChildren() do
		if child:IsA("TextSource") and child.UserId == 10 then
			source = child
		end
	end
	source.CanSend = false
	succeeds(world, hugo, "mute bob")
	succeeds(world, hugo, "unmute bob")
	assert(not source.CanSend and not canTalk(world, bob))
	world:assertNoErrors()
end)

test("mute silences voice for everyone and restores it", function()
	local world = newServer()
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	local input = Instances.new(world, "AudioDeviceInput", world.server).proxy
	input.AccessType = Harness.types.Enum.AccessModifierType.Deny
	input:SetUserIdAccessList({ 99 })
	input.Parent = bob
	succeeds(world, hugo, "mute bob")
	assert(input.AccessType.Name == "Allow" and #input:GetUserIdAccessList() == 0)
	succeeds(world, hugo, "unmute bob")
	assert(input.AccessType.Name == "Deny" and input:GetUserIdAccessList()[1] == 99)
	world:assertNoErrors()
end)

test("staff can't lift their own punishments", function()
	local world = newServer()
	local ann = world:addPlayer({ Name = "Ann", UserId = 1 })
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	world:run(1)
	succeeds(world, ann, "mute mia")
	succeeds(world, ann, "warn mia behave")
	succeeds(world, ann, "jail mia")
	for _, line in { "unmute me", "unmute 3", "unwarn me", "unwarn @mia", "unjail me", "unjail all" } do
		fails(world, mia, line, "yourself")
	end
	fails(world, mia, "unmute ann", "not below your role")
	assert(not canTalk(world, mia))
	world:assertNoErrors()
end)

test("muted staff can't get around it with commands that show text", function()
	local world = newServer()
	local ann = world:addPlayer({ Name = "Ann", UserId = 1 })
	local adam = world:addPlayer({ Name = "Adam", UserId = 2 })
	world:addPlayer({ Name = "Bob", UserId = 10 })
	succeeds(world, ann, "mute adam")
	for _, line in { "announce hello", "broadcast hello", "message bob hello" } do
		fails(world, adam, line, "You are muted")
	end
	succeeds(world, ann, "unmute adam")
	succeeds(world, adam, "announce hello")
	world:assertNoErrors()
end)

test("jail can't be left by moving, resetting or rejoining", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	local cat = world:addPlayer({ Name = "Cat", UserId = 11 })
	world:run(0.5)
	local home = bob.Character:GetPivot().Position
	contains(succeeds(world, mia, "jail bob,cat"), "Jailed Bob and Cat")
	world:run(0.5)

	local cell
	local function isInside(player)
		local position = player.Character:GetPivot().Position
		return position.Y > 2900 and position.Y < 3100
	end
	assert(
		isInside(bob) and isInside(cat),
		`they are at {bob.Character:GetPivot().Position} and {cat.Character:GetPivot().Position}`
	)
	cell = bob.Character:GetPivot().Position
	assert((cat.Character:GetPivot().Position - cell).Magnitude > 20, "both are in one cell")

	bob.Character:PivotTo(bob.Character:GetPivot() + home - cell)
	world:run(0.5)
	assert(isInside(bob), "walking out worked")
	bob.Character.Humanoid.Health = 0
	world:run(8)
	assert(bob.Character.Humanoid.Health > 0 and isInside(bob), "resetting worked")
	world:removePlayer(bob)
	world:run(1)
	bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	assert(isInside(bob), "rejoining worked")
	assert(query(world, mia, "profile", { UserId = 10 }).Jailed)

	fails(world, mia, "jail bob", "already")
	contains(succeeds(world, mia, "unjail bob"), "Released Bob")
	world:run(1)
	assert((bob.Character:GetPivot().Position - home).Magnitude < 5, "Bob is not back where he was")
	fails(world, mia, "unjail bob", "not in jail")
	succeeds(world, mia, "unjail all")
	world:run(0.5)
	assert(not world.game.Workspace:FindFirstChild("KeystoneCell"), "a cell was left behind")
	world:assertNoErrors()
end)

test("a cell that the experience removes is built again, for those who are here", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	local workspace = world.game.Workspace
	local function cells()
		local list = {}
		for _, child in workspace:GetChildren() do
			if child.Name == "KeystoneCell" then
				table.insert(list, child)
			end
		end
		return list
	end
	succeeds(world, mia, "jail bob")
	world:run(1)
	local first = cells()[1]
	assert(first and #first:GetChildren() == 6, "there is no cell")
	for what, remove in
		{
			["destroyed"] = function(cell)
				cell:Destroy()
			end,
			["taken out"] = function(cell)
				cell.Parent = nil
			end,
			["without its floor"] = function(cell)
				cell:GetChildren()[1]:Destroy()
			end,
			["emptied"] = function(cell)
				cell:ClearAllChildren()
			end,
		}
	do
		remove(cells()[1])
		world:run(0.6)
		local now = cells()
		assert(#now == 1 and #now[1]:GetChildren() == 6, `{what}: there is no whole cell`)
		local away = (bob.Character:GetPivot().Position - now[1]:GetChildren()[1].Position).Magnitude
		assert(away < 20, `{what}: the cell is {away} studs away`)
	end
	local kept = cells()[1]
	world:run(2)
	assert(cells()[1] == kept, "a whole cell is built again")

	-- Nobody needs one who isn't here, and there is one as soon as they are.
	world:removePlayer(bob)
	world:run(1)
	assert(#cells() == 0, "there is a cell for somebody who left")
	bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	assert(#cells() == 1, `there are {#cells()} cells after coming back`)
	succeeds(world, mia, "unjail bob")
	world:run(1)
	assert(#cells() == 0, "a cell was left behind")
	world:assertNoErrors()
end)

test("a locked server only lets the role in", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	fails(world, mia, "lock admin", "above your role")
	fails(world, mia, "lock player", "Use unlock")
	fails(world, mia, "unlock", "not locked")
	contains(succeeds(world, mia, "lock"), "Helper and higher")
	world:addPlayer({ Name = "Bob", UserId = 10 })
	world:addPlayer({ Name = "Hugo", UserId = 4 })
	world:run(1)
	assert(#world.kicks == 1 and world.kicks[1].Name == "Bob")
	contains(world.kicks[1].message, "This server is locked")
	succeeds(world, mia, "unlock")
	world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	assert(#world.kicks == 1)
	world:assertNoErrors()
end)

test("logs are filtered, searchable and follow the permissions of their commands", function()
	local world = newServer({
		configure = function(config)
			config.Commands = { chatlogs = { Permission = "secret.chatlogs" } }
		end,
	})
	local ann = world:addPlayer({ Name = "Ann", UserId = 1 })
	local hugo = world:addPlayer({ Name = "Hugo", UserId = 4 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:chat(bob, "a badword appears")
	world:removePlayer(bob)
	run(world, hugo, "kick nobody badword")

	local chat = query(world, ann, "logs", { Kind = "chat" })
	assert(#chat.Kinds == 4 and chat.Entries[1].Text == "a ####### appears" and chat.Entries[1].Name == "Bob")
	local commands = query(world, ann, "logs", {})
	assert(commands.Entries[1].Text == "kick nobody #######" and commands.Entries[1].Ok == false)
	assert(#query(world, ann, "logs", { Kind = "joins", Search = "BOB" }).Entries == 2)

	local refused = query(world, hugo, "logs", { Kind = "chat" })
	assert(#refused.Entries == 0 and #refused.Kinds == 2 and not table.find(refused.Kinds, "chat"))
	fails(world, hugo, "chatlogs", "There is no command")
	succeeds(world, hugo, "logs bob")
	local opened = lastPush(world, hugo, "open")
	assert(opened.Page == "logs" and opened.Tab == "commands" and opened.Search == "bob")

	world.failing["TextService.FilterStringAsync"] = true
	world:chat(ann, "secret words")
	contains(query(world, ann, "logs", { Kind = "chat" }).Entries[1].Text, "secret words")
	run(world, hugo, "nonsense")
	contains(query(world, ann, "logs", {}).Entries[1].Text, "Hidden")
	world:assertNoErrors()
end)

test("what people without a role try is only filtered once somebody reads the log", function()
	local world = newServer()
	local ann = world:addPlayer({ Name = "Ann", UserId = 1 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 10 })
	world:run(1)
	local calls = 0
	local original = world.async
	world.async = function(self, name, ...)
		calls += if name == "TextService.FilterStringAsync" then 1 else 0
		return original(self, name, ...)
	end
	for _ = 1, 5 do
		succeeds(world, bob, string.rep("help help && ", 7) .. "help help")
		run(world, bob, "nonsense badword")
	end
	expect(calls, 0, "the number of texts that were filtered with nobody reading")

	-- Those who wrote it can be gone by then.
	world:removePlayer(bob)
	local entries = query(world, ann, "logs", {}).Entries
	expect(entries[1].Text, "nonsense #######", "the last line in the log")
	expect(entries[2].Text, "help help", "the line before it")
	expect(calls, #entries, "the number of texts that were filtered for the reader")
	query(world, ann, "logs", {})
	expect(calls, #entries, "the number after reading it again")

	-- What staff type is ready at once, in their own name.
	run(world, ann, "kick nobody badword")
	expect(calls, #entries + 1, "the number after a command of staff")
	world:assertNoErrors()
end)

test("profile describes people here and elsewhere, and survives bad input", function()
	local world = newServer()
	local mia = world:addPlayer({ Name = "Mia", UserId = 3 })
	local bob = world:addPlayer({ Name = "Bob", DisplayName = "Bobby", UserId = 10, AccountAge = 12 })
	succeeds(world, mia, "warn bob one")
	succeeds(world, mia, "mute bob 1h loud")
	succeeds(world, mia, "ban 50 1d")

	local here = query(world, mia, "profile", { UserId = 10 })
	assert(here.Name == "Bob" and here.DisplayName == "Bobby" and here.AccountAge == 12 and here.InServer)
	assert(here.Role.Id == "player" and here.CanManage and #here.Warnings == 1 and here.Mute.Reason == "loud")
	assert(here.JoinedAt and not here.Ban and not here.Jailed and not here.Problem)
	local away = query(world, mia, "profile", { UserId = 50 })
	assert(away.Name == "Offline" and not away.InServer and away.Ban.ByName == "Mia" and away.CanManage)
	assert(query(world, mia, "profile", { UserId = 2 }).CanManage == false)

	for _, id in { "10", 0 / 0, math.huge, 1.5, 2 ^ 60, {} } do
		contains(query(world, mia, "profile", { UserId = id }).Problem, "not a user ID")
	end
	contains(query(world, mia, "profile", {}).Problem, "not a user ID")
	world.failDataStores = true
	contains(query(world, mia, "profile", { UserId = 10 }).Problem, "could not be loaded")
	local denied = request(world, bob, "query", { Name = "profile", Params = { UserId = 3 } })
	assert(not denied.Ok)
	world:assertNoErrors({ allowWarnings = true })
end)

Harness.finish()
