--[[
	Keystone's own traffic in the Remote Spy: what is shown of it and to whom, what never is, and that watching changes
	nothing and costs nothing while nobody does.
]]

local Clients = require("./Fixtures/anticheat/Clients")
local DexServer = require("./DexServer")
local DexWindows = require("./DexWindows")
local Harness = require("./Harness")
local test = Harness.test

local join, run, done, make = DexServer.join, DexServer.run, DexServer.done, DexServer.make
local REQUEST, PUSH = "Keystone: Request", "Keystone: Push"

local function module(world, path)
	local at = world:service("ServerScriptService").Keystone.Server
	for _, name in string.split(path, ".") do
		at = at[name]
	end
	return world:require(at)
end

--- A server with somebody of a role who watches Keystone's traffic, and a guest. "builder" may use the spy here.
local function watched(role, configure)
	local world = DexServer.newServer({
		creatorId = 1,
		configure = function(config)
			for _, one in config.Roles do
				if one.Id == "builder" then
					one.Permissions = { "developer.dex", "developer.remotes" }
				end
			end
			if configure then
				configure(config)
			end
		end,
	})
	local viewer = join(world, role or "owner")
	local guest = world:addPlayer({ Name = "Guest", UserId = 90 })
	world:run(1)
	assert(run(world, viewer, "dex"))
	done(world, viewer, "RemoteSpy", true, { Own = true })
	world:run(1.5)
	table.clear(world.traffic)
	return world, viewer, guest
end

--- The rows that somebody was sent since the last time, those of one name if given, and how many were left out.
local function rows(world, viewer, name)
	world:run(0.5)
	local list, dropped = {}, 0
	for _, entry in world.traffic do
		if entry.arguments and entry.arguments[1] == "dexspy" and entry.player == viewer.Name then
			dropped += entry.arguments[2].Dropped
			for _, call in entry.arguments[2].Calls do
				if not name or call.Name == name then
					table.insert(list, call)
				end
			end
		end
	end
	table.clear(world.traffic)
	return list, dropped
end

--- All that is written in some rows.
local function textOf(list)
	local parts = {}
	for _, call in list do
		table.insert(parts, `{call.Name} {call.Player}`)
		for _, values in { call.Arguments, call.Returned or {} } do
			table.move(values, 1, #values, #parts + 1, parts)
		end
	end
	return table.concat(parts, "\n")
end

local function has(text, part)
	return string.find(text, part, 1, true) ~= nil
end

local function request(world, player, ...)
	return world:invokeRemote(player, DexServer.remote(world), ...)
end

-- ---------------------------------------------------------------- What is shown

test("requests and pushes have readable names, with what was sent and answered", function()
	local world, owner = watched()
	request(world, owner, "run", "speed me 20")
	request(world, owner, "query", { Name = "roles", Params = {} })
	module(world, "Network").Toast(owner, "Hello there")
	local list = rows(world, owner)
	local ran, asked, told
	for _, call in list do
		if call.Name == REQUEST and call.Arguments[1] == '"run"' then
			ran = call
		elseif call.Name == REQUEST and call.Arguments[1] == '"query"' then
			asked = call
		elseif call.Name == PUSH and call.Arguments[1] == '"toast"' then
			told = call
		end
	end
	assert(ran and ran.Arguments[2] == '"speed me 20"' and has(ran.Returned[1], "Ok = true"), textOf(list))
	assert(ran.Remote == REQUEST and ran.Player == "Olive" and ran.UserId == 1 and ran.Own == true)
	assert(ran.Direction == "ToServer" and ran.Method == "InvokeServer")
	assert(asked and has(asked.Arguments[2], '"roles"') and has(asked.Returned[1], "Data ="))
	assert(told and told.Direction == "ToClient" and has(told.Arguments[2], "Hello there"))
	world:assertNoErrors()
end)

test("it is a filter like the others, and off for whoever doesn't ask", function()
	local world, owner, guest = watched()
	local Tap = module(world, "Tap")
	assert(Tap.Request and Tap.Push and Tap.Beat)
	for _, filters in { {}, { Own = 1 }, { Own = "true" }, { Own = false } } do
		done(world, owner, "RemoteSpy", true, { Own = true })
		assert(Tap.Request)
		done(world, owner, "RemoteSpy", true, filters)
		assert(not Tap.Request and not Tap.Push and not Tap.Beat, "it still costs something")
	end
	table.clear(world.traffic)
	run(world, owner, "speed me 20")
	assert(#rows(world, owner) == 0)

	done(world, owner, "RemoteSpy", true, { Own = true, Ignored = { PUSH } })
	request(world, owner, "run", "speed me 20")
	module(world, "Network").Toast(owner, "x")
	local list = rows(world, owner)
	assert(#list == 1 and list[1].Name == REQUEST, textOf(list))
	done(world, owner, "RemoteSpy", true, { Own = true, OnlyMine = true })
	request(world, guest, "nonsense")
	assert(#rows(world, owner) == 0)

	-- Whatever ends it takes the hooks away
	assert(run(world, owner, "undex"))
	world:run(1)
	assert(not Tap.Request and not Tap.Push and not Tap.Beat)
	assert(run(world, owner, "dex"))
	done(world, owner, "RemoteSpy", true, { Own = true })
	owner:Kick("Bye")
	world:run(1)
	assert(not Tap.Request)
	world:assertNoErrors()
end)

test("nobody sees that somebody else sent a report, since it could be about them", function()
	local world, owner, guest = watched()
	assert(request(world, guest, "report", { UserId = owner.UserId, Reason = "Spam" }).Ok)
	for _, line in { "report @Olive secret words", ";help && report @Olive secret words" } do
		request(world, guest, "run", line)
	end
	local text = textOf(rows(world, owner))
	assert(not has(text, "report") and not has(text, "secret"), text)
	-- What they do themselves is there, as anything else is.
	request(world, owner, "report", { UserId = guest.UserId, Reason = "Spam" })
	assert(has(textOf(rows(world, owner)), '"report"'))
	world:assertNoErrors()
end)

test("the spy never shows what Dex sends, so it can't go round in circles", function()
	local world, owner, guest = watched()
	for _ = 1, 5 do
		done(world, owner, "RemoteSpy", true, { Own = true })
		done(world, owner, "GetServerLogHistory")
		world:env().print("for the console")
		world:run(0.5)
	end
	request(world, guest, "dex", "RemoteSpy", true)
	local list = rows(world, owner)
	assert(#list == 0, textOf(list))
end)

test("nothing listens to Keystone's remotes", function()
	local world, owner = watched()
	make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
	world:run(20)
	local spy, Guard = module(world, "Dex").Spy, module(world, "Dex.Guard")
	local count = 0
	for remote in spy._connections do
		count += 1
		assert(not Guard.IsOwn(remote), `{remote.Name} is listened to`)
	end
	assert(count > 0 and owner)
end)

-- ---------------------------------------------------------------- Who sees what

test("whoever watches sees themselves and lower roles, as those are at the time", function()
	local world, builder, guest = watched("builder")
	local owner = join(world, "owner")
	local admin = join(world, "admin")
	world:run(2)
	table.clear(world.traffic)
	for _, player in { owner, admin, guest, builder } do
		request(world, player, "nonsense", player.Name)
		module(world, "Network").Toast(player, "x")
	end
	local from = {}
	local list, dropped = rows(world, builder)
	for _, call in list do
		from[call.Player] = (from[call.Player] or 0) + 1
	end
	assert(not from.Olive, "the owner's calls were shown")
	assert(from.Adam == 2 and from.Guest == 2 and from.Bea == 2, textOf(list))
	assert(dropped == 0, "it says that there was something else")

	-- While a request of one runs, that one is given the same role as who watches
	local Permissions = module(world, "Permissions")
	local function give(player, role)
		local ok, problem =
			Permissions.SetAssignment(owner, player, if role then Permissions.FindRole(role) else nil)
		assert(ok, problem)
	end
	module(world, "Network").Handle("run", function(_, role)
		give(guest, if role ~= "" then role else nil)
		return { Ok = true, Results = {} }
	end)
	local function kinds()
		local text = {}
		for _, call in rows(world, builder, REQUEST) do
			table.insert(text, call.Arguments[1])
		end
		return table.concat(text, " ")
	end
	request(world, guest, "nonsense")
	local reply = request(world, guest, "run", "builder")
	assert(reply.Ok, reply.Message)
	assert(Permissions.GetRole(guest).Id == "builder", Permissions.GetRole(guest).Id)
	request(world, guest, "nonsense")
	local shown = kinds()
	assert(shown == '"nonsense"', `an equal role was shown: {shown}`)
	-- It began while they had that role, so it stays out when they lose it
	request(world, guest, "run", "")
	assert(kinds() == "")
	request(world, guest, "nonsense")
	assert(kinds() == '"nonsense"')
end)

test("nothing tells a watcher that somebody else gets to see more", function()
	local world, builder = watched("builder")
	local owner = join(world, "owner")
	local hit = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
	hit.OnServerEvent:Connect(function() end)
	assert(run(world, owner, "dex"))
	done(world, owner, "RemoteSpy", true, { Own = true })
	world:run(1.5)
	table.clear(world.traffic)
	local ids = {}
	for _ = 1, 2 do
		request(world, builder, "nonsense")
		world:fireRemote(builder, hit, 1)
		local list = rows(world, builder)
		assert(#list == 2)
		for _, call in list do
			ids[call.Name] = ids[call.Name] or {}
			table.insert(ids[call.Name], call.Id)
		end
		for _ = 1, 3 do
			module(world, "Network").Toast(owner, "x")
		end
	end
	for name, own in ids do
		assert(own[2] == own[1] + 1, `{name} has a gap in its ids`)
	end
	assert(ids.Hit[1] ~= ids[REQUEST][1] and ids.Hit[2] ~= ids[REQUEST][1])
end)

test("the Settings page is only for those who have it", function()
	for _, isCreator in { false, true } do
		local world, builder, guest = watched("builder", function(config)
			config.InGameSettings.Users = if isCreator then { 90, DexServer.STAFF.builder } else { 90 }
		end)
		local Creators = module(world, "Creators")
		assert(Creators.Get(guest) == "yes" and (Creators.Get(builder) == "yes") == isCreator)
		local reply = request(world, guest, "settings", { Action = "read", Params = { Note = "words" } })
		assert(reply.Ok, reply.Message)
		module(world, "Network").Push(guest, "settings", { Stamp = "stamp-1" })
		request(world, builder, "settings", { Action = "read" })
		request(world, guest, "hello")
		local list = rows(world, builder)
		local text = textOf(list)
		assert(has(text, '"settings"') == isCreator, text)
		assert(has(text, "stamp-1") == isCreator)
		assert(not has(text, "words"), "what another one typed there")
		assert(has(text, '"hello"') and not has(text, "CanConfigure"), "it shows who may change settings")
	end
end)

test("somebody with the Settings page but no role isn't given away by getting the panel", function()
	for _, isCreator in { false, true } do
		local world, builder, guest = watched("builder", function(config)
			config.InGameSettings.Users = if isCreator then { 90, DexServer.STAFF.builder } else { 90 }
		end)
		module(world, "Network").Push(guest, "parts", { Names = { "part-1" } })
		request(world, guest, "hello", { IsStarted = true })
		local list = rows(world, builder)
		assert((#list > 0) == isCreator, textOf(list))
		request(world, guest, "hello", { Lost = "part-2" })
		request(world, guest, "hello")
		local text = textOf(rows(world, builder, REQUEST))
		assert(not has(text, "part-") and not has(text, "Parts") and has(text, "Catalog"), text)
		-- Their own is all there
		module(world, "Network").Push(builder, "parts", { Names = { "part-3" } })
		assert(has(textOf(rows(world, builder)), "part-3"))
	end
end)

test("what commands answered others isn't passed on, nor names that somebody made up", function()
	local world, builder = watched("builder")
	local admin = join(world, "admin")
	world:run(2)
	local reply = request(world, admin, "run", "setwarp Tower")
	assert(reply.Results[1].Ok, reply.Results[1].Message)
	rows(world, builder)
	reply = request(world, admin, "run", "speed me 20 && warp Tower")
	assert(#reply.Results == 2 and reply.Results[2].Ok, reply.Results[#reply.Results].Message)
	local list = rows(world, builder, REQUEST)
	local text = textOf(list)
	assert(#list == 1 and has(text, "speed me 20; warp (hidden)"), text)
	assert(not has(text, "Tower") and not has(text, "Message") and has(text, "Ok = true"), text)
	-- Whoever ran it sees all of it
	request(world, builder, "run", "warp Tower")
	text = textOf(rows(world, builder, REQUEST))
	assert(has(text, "warp Tower") and has(text, "Message = "), text)
end)

test("what others typed, and what only they may know, isn't passed on", function()
	local world, builder, guest = watched("builder")
	local admin = join(world, "admin")
	local Network = module(world, "Network")
	world:run(2)
	table.clear(world.traffic)
	request(world, admin, "run", "announce rude-1 words")
	request(world, admin, "run", "rude-2")
	request(world, admin, "run", "kick rude-3")
	request(world, admin, "run", "speed me 20 && message Guest rude-4")
	request(world, admin, "query", { Name = "logs", Params = { Kind = "commands", Search = "rude-5" } })
	Network.Toast(guest, "rude-6")
	Network.Announce({ guest }, { Title = "rude-7", Text = "rude-8", Duration = 5 })
	Network.ShowList(guest, { Title = "rude-9", Rows = { { Label = "rude-9" } } })
	Network.Push(admin, "anticheat", { People = "rude-10" })
	Network.Push(admin, "madeUpLater", { Text = "rude-11" })
	local list = {}
	for _, call in rows(world, builder) do
		-- The announcement was for them as well
		if call.Player ~= "Bea" then
			table.insert(list, call)
		end
	end
	local text = textOf(list)
	assert(not has(text, "rude"), text)
	assert(has(text, "announce (hidden)") and has(text, "speed me 20"), text)
	for _, kind in { "toast", "announce", "listing", "anticheat", "madeUpLater" } do
		assert(has(text, `"{kind}"`), `{kind} is missing`)
	end
	-- Their own is all there
	request(world, builder, "run", "announce mine-1 words")
	assert(has(textOf(rows(world, builder)), "mine-1 words"))
end)

test(
	"the names of films and whom a camera follows aren't passed on, and neither is what somebody opened",
	function()
		local world, builder = watched("builder")
		local owner = join(world, "admin")
		world:run(2)
		table.clear(world.traffic)
		request(world, owner, "run", "film")
		request(world, owner, "film", { Do = "save", Name = "rude-1", Film = {} })
		request(world, owner, "film", { Do = "subject", UserId = 90 })
		request(world, owner, "run", "playfilm rude-2 all")
		local text = textOf(rows(world, builder))
		assert(not has(text, "rude"), text)
		assert(has(text, '"save"') and has(text, '"subject"') and not has(text, "UserId = 90"), text)
	end
)

test("nobody sees keys of code on devices, or who can't be found", function()
	local world, owner, guest = watched()
	local Network = module(world, "Network")
	Network.Handle("code", function()
		return { Ok = true, Key = "secret-1", Order = { Source = "secret-2" } }
	end)
	for _, player in { owner, guest } do
		request(world, player, "code", "ready", "secret-3")
		request(world, player, "code", "secret-4")
		request(world, player, "code", "report", "secret-5", { Lines = { "secret-6" } })
		Network.Push(player, "effect", {
			Name = "Track",
			Enabled = true,
			Params = { Style = "box", Hidden = { 777001 } },
		})
		Network.Push(player, "effectData", { Name = "Track", Data = { Hidden = { 777001 } } })
	end
	local list = rows(world, owner)
	local text = textOf(list)
	assert(not has(text, "secret") and not has(text, "777001"), text)
	assert(has(text, '"ready"') and has(text, "box") and not has(text, "effectData"), text)
end)

-- ---------------------------------------------------------------- Limits

test("a flood of Keystone's calls takes nothing from the game's, and is cut short", function()
	local world, owner, guest = watched()
	local other = world:addPlayer({ Name = "Other", UserId = 91 })
	local hit = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
	hit.OnServerEvent:Connect(function() end)
	world:run(2)
	table.clear(world.traffic)
	local described = 0
	local Format = world:require(
		world:service("ServerScriptService").Keystone.Server.Dex.Dex_Client.main_NewDex.Extensions.RemoteSpy.Format
	)
	local format = Format.arguments
	Format.arguments = function(...)
		described += 1
		return format(...)
	end
	for index = 1, 500 do
		module(world, "Network").Toast(guest, `message {index}`)
	end
	assert(described <= 70, `{described} were written out`)
	module(world, "Network").Toast(other, "x")
	for index = 1, 100 do
		world:fireRemote(guest, hit, index)
	end
	local list, dropped = rows(world, owner)
	local own, hits, others = 0, 0, 0
	for _, call in list do
		own += if call.Own then 1 else 0
		hits += if call.Name == "Hit" then 1 else 0
		others += if call.Player == "Other" then 1 else 0
	end
	assert(hits == 100, `{hits} of the game's calls`)
	assert(own <= 70 and own + dropped >= 501, `{own} and {dropped}`)
	assert(others == 1, "one player hides the others")
end)

test("a mistake while watching doesn't reach what is watched", function()
	local world, owner, guest = watched()
	local spy = module(world, "Dex").Spy
	spy.BeginOwn = function()
		error("a mistake")
	end
	assert(request(world, guest, "nonsense").Message == "Not available.")
	module(world, "Network").Toast(owner, "x")
	world:run(0.5)
	local count = 0
	for _, entry in world.output do
		count += if string.find(entry.message or entry.text or "", "a mistake", 1, true) then 1 else 0
	end
	assert(count <= 1, `it was told {count} times`)
end)

-- ---------------------------------------------------------------- The anti-cheat's scripts

test("the anti-cheat's messages are shown without keys, tags, results or numbers of a round", function()
	local game = Clients.new({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "owner" then
					role.Members.Users = { 1 }
				end
			end
		end,
	})
	local world = game.world
	local Plan, Verify = game.place:module("AntiCheat.Beat.Plan"), game.place:module("AntiCheat.Beat.Verify")
	local secrets = {}
	local function keep(number)
		-- Small ones are also counts
		if number > 100000 then
			secrets[tostring(number)] = true
			secrets[string.format("%x", number)] = true
		end
	end
	local encode, draw, read = Plan.EncodeWords, Plan.DrawPair, Verify.Read
	Plan.EncodeWords = function(kind, words)
		if kind == Plan.SECRET then
			keep(words[1])
			keep(words[2])
		end
		return encode(kind, words)
	end
	Plan.DrawPair = function(...)
		local pair = draw(...)
		keep(pair[1])
		keep(pair[2])
		return pair
	end
	Verify.Read = function(message)
		local beat, entries = read(message)
		for _, entry in entries or {} do
			keep(entry.Tag)
			for _, result in entry.Results do
				keep(result)
			end
		end
		return beat, entries
	end

	local owner = game:join("Olive", { UserId = 1, boot = false })
	local bob = game:join("Bob")
	local Dex = game.place:module("Dex")
	assert(Dex.Open(owner))
	Dex.Spy:Watch(owner, { Own = true })
	table.clear(world.traffic)
	local list = {}
	for _ = 1, 12 do
		game:run(10)
		local new = rows(world, owner)
		table.move(new, 1, #new, #list + 1, list)
	end
	local text = textOf(list)
	local count = 0
	for secret in secrets do
		count += 1
		assert(not has(text, secret), `{secret} is in it`)
	end
	assert(count > 20, `only {count} secrets were found to look for`)
	assert(not has(text, "buffer"), "a message was passed on")

	local seen = {}
	for _, call in list do
		seen[`{call.Name} {call.Direction}`] = true
	end
	for _, name in { "Link", "Body", "Engine", "Face" } do
		assert(seen[`Keystone: {name} ToClient`], `nothing was sent to {name}`)
		assert(seen[`Keystone: {name} (fast) ToClient`], `nothing was sent to {name} quickly`)
		assert(seen[`Keystone: {name} ToServer`], `nothing came from {name}`)
	end
	for _, part in { '"Key"', 'Key = "hidden"', '"Questions"', '"Answers"', 'Tag = "hidden"', '"Started"' } do
		assert(has(text, part), `{part} is missing`)
	end

	-- The same comes out for them as when nobody watches
	assert(game.Beat.GetState(bob).Status == "healthy", game.Beat.GetState(bob).Status)
	game:assertClean(bob)
end)

test("a message that can't be read is never passed on", function()
	local world = DexServer.newServer()
	local Outline = module(world, "AntiCheat.Beat.Outline")
	local Plan = module(world, "AntiCheat.Beat.Plan")
	local text = "token-1234567890"
	for _, message in
		{
			text,
			{ text },
			1234567890,
			buffer.fromstring(text),
			buffer.fromstring("\2\1" .. text),
			buffer.create(0),
		}
	do
		local described = Outline.Describe(true, message)
		assert(described[1] == "Something unreadable")
		for key, value in described[2] do
			assert(key == "Type" or key == "Bytes", key)
			assert(value ~= text and value ~= 1234567890)
		end
	end
	assert(Outline.Describe(true, nil)[2].Type == "nil")
	assert(Outline.Describe(true, buffer.fromstring(string.char(Plan.PANIC)))[1] == "Gave up")
	assert(Outline.Describe(true, buffer.fromstring(string.char(Plan.LEAVING)))[1] == "Leaves PlayerGui")
	assert(Outline.Describe(false, Plan.EncodeWords(Plan.STOP, {}))[1] == "Stop")
	local ready =
		Outline.Describe(true, buffer.fromstring(string.char(Plan.READY, Plan.VERSION, 0, 3 + Plan.IS_AWAY)))
	assert(ready[1] == "Started" and ready[2].Odd == 3 and ready[2].HasLeftPlayerGui == true)
end)

-- ---------------------------------------------------------------- The window

test("the switch in the window shows and hides them, and they can only be looked at", function()
	local world, client, owner = DexWindows.opened()
	local shown, press = DexWindows.shown, DexWindows.press
	DexWindows.openApp(world, client, "Remote Spy")
	module(world, "Network").Toast(owner, "Hello there")
	world:run(0.7)
	local row = assert(shown(client, PUSH), "it isn't there")
	client:click(row)
	world:run(0.3)
	local detail
	for _, box in client:gui():GetDescendants() do
		if box:IsA("TextBox") and box.Parent.Name == "Detail" then
			detail = box.Text
		end
	end
	assert(has(detail, "Hello there") and has(detail, "can only be looked at"), detail)
	assert(not has(detail, ":FireClient(") and not has(detail, "Run this on the server"), detail)

	press(client, "Keystone")
	world:run(0.7)
	assert(not shown(client, PUSH) and not shown(client, REQUEST), "it is still shown")
	assert(not module(world, "Tap").Push, "the server still records it")
	module(world, "Network").Toast(owner, "Hello again")
	world:run(0.5)
	press(client, "Keystone")
	world:run(0.7)
	assert(shown(client, PUSH), "it doesn't come back")

	-- Closing and opening the window keeps the choice
	press(client, "Keystone")
	world:run(0.5)
	DexWindows.openApp(world, client, "Remote Spy")
	DexWindows.openApp(world, client, "Remote Spy")
	assert(not module(world, "Tap").Push, "the choice was forgotten")
	world:assertNoErrors()
end)

test("a device leaves Keystone's remotes alone", function()
	local world, client = DexWindows.opened()
	local modules = client:gui():FindFirstChild("Dex_Client").main_NewDex
	local Store = client:require(modules.Extensions.RemoteSpy.Store)
	local Scope = client:require(modules.Core.Scope)
	local Host = client:require(modules.Core.Host)
	make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
	world:run(0.5)
	local store = client:run(function()
		local new = Store.new(Scope.new())
		new:SetRecording(true)
		return new
	end)
	local count = 0
	for remote in store._connected do
		count += 1
		assert(not Host.isOwnRemote(remote), `{remote.Name} is listened to`)
	end
	assert(count > 0)
end)

test(
	"with other names as well, nothing listens to the anti-cheat's scripts or to anything else of Keystone",
	function()
		local game = Clients.new({
			guessDefaults = true,
			configure = function(config)
				for _, role in config.Roles do
					if role.Id == "owner" then
						role.Members.Users = { 1 }
					end
				end
			end,
		})
		local world = game.world
		local owner = game:join("Olive", { UserId = 1 })
		local client = game.clients[owner]
		make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
		game:run(70)
		assert(game.place:module("Dex").Open(owner))
		world:run(3)
		local modules
		for _, gui in owner.PlayerGui:GetChildren() do
			modules = modules or gui:FindFirstChild("main_NewDex")
		end
		local Store = client:require(modules.Extensions.RemoteSpy.Store)
		local Scope = client:require(modules.Core.Scope)
		local store = client:run(function()
			local new = Store.new(Scope.new())
			new:SetRecording(true)
			return new
		end)
		game:run(70)
		local spy, own = game.place:module("Dex").Spy, {}
		local remotes = Harness.remotes(world)
		own[remotes.Push], own[remotes.Request] = true, true
		local function collect()
			for _, script in { "Link", "Body", "Engine", "Face" } do
				for _, child in game:find(owner, script):GetChildren() do
					if child:IsA("BaseRemoteEvent") then
						own[child] = true
					end
				end
			end
		end
		collect()
		-- Also those of a copy that comes while Dex is open.
		local old = game:find(owner, "Body")
		old:Destroy()
		game:run(70)
		assert(game:find(owner, "Body") ~= old, "there is no new copy")
		collect()
		local outside = 0
		client:run(function()
			for remote in own do
				outside += if remote.Parent == world:service("ReplicatedStorage") then 1 else 0
			end
		end)
		assert(outside == 8, `{outside} have left their containers`)
		for _, connected in { store._connected, spy._connections } do
			local count = 0
			for remote in connected do
				count += 1
				assert(not own[remote], `{remote.Name} is listened to`)
			end
			assert(count == 1, `{count} are listened to`)
		end
		local seen = {}
		for _, call in store.Calls:get() do
			seen[call.Name] = true
			assert(string.sub(call.Name, 1, 10) == "Keystone: ", call.Name)
		end
		assert(seen["Keystone: Link"] and seen["Keystone: Face (fast)"], "the scripts are missing")
		assert(game.Beat.GetState(owner).Status == "healthy", game.Beat.GetState(owner).Status)
		game:assertClean(owner)
	end
)

Harness.finish()
