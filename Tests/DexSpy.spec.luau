--[[
	The Remote Spy of Dex on the server: who gets to see calls, which ones, and that nothing of it stays behind.
]]

local luau = require("@lune/luau")

local DexServer = require("./DexServer")
local Harness = require("./Harness")
local test = Harness.test

local newServer, join, run = DexServer.newServer, DexServer.join, DexServer.run
local dex, done, refused, make = DexServer.dex, DexServer.done, DexServer.refused, DexServer.make

--- A server with the owner, who has Dex open, a player, and a remote of the experience.
local function watched(options)
	local world = newServer(options)
	local owner = join(world, "owner")
	local guest = world:addPlayer({ Name = "Guest", UserId = 90 })
	local hit = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
	-- The experience listens too. Otherwise Roblox keeps calls for whoever listens first
	hit.OnServerEvent:Connect(function() end)
	world:run(0.5)
	assert(run(world, owner, "dex"))
	table.clear(world.traffic)
	return world, owner, guest, hit
end

--- Fires a remote the way a player's device does.
local function fire(world, player, remote, ...)
	world:fireRemote(player, remote, ...)
end

--- The calls that a player was sent since the last time, how many were left out, and why it stopped.
local function received(world, player)
	world:run(0.5)
	local calls, dropped, stopped = {}, 0, nil
	for _, entry in world.traffic do
		if entry.arguments and entry.arguments[1] == "dexspy" and entry.player == player.Name then
			local batch = entry.arguments[2]
			table.move(batch.Calls, 1, #batch.Calls, #calls + 1, calls)
			dropped += batch.Dropped
			stopped = batch.Stopped or stopped
		end
	end
	table.clear(world.traffic)
	return calls, dropped, stopped
end

test("calls of the experience's remotes are shown to who watches, and to nobody else", function()
	local world, owner, guest, hit = watched()
	fire(world, guest, hit, 1)
	assert(#received(world, owner) == 0, "recorded before anyone asked")

	done(world, owner, "RemoteSpy", true, {})
	fire(world, guest, hit, "head", 5)
	local calls = received(world, owner)
	assert(#calls == 1)
	local call = calls[1]
	assert(call.Name == "Hit" and call.Direction == "ToServer" and call.Method == "FireServer")
	assert(call.Player == "Guest" and call.UserId == 90)
	assert(call.Arguments[1] == '"head"' and call.Arguments[2] == "5")
	assert(call.Remote == 'game:GetService("ReplicatedStorage").Hit', call.Remote)

	-- One that is made later
	local later = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Later" })
	fire(world, guest, later)
	assert(received(world, owner)[1].Name == "Later")

	done(world, owner, "RemoteSpy", false)
	fire(world, guest, hit, 2)
	assert(#received(world, owner) == 0, "still recorded")
	DexServer.expectLog(world, "dex: started the remote spy")
	DexServer.expectLog(world, "dex: stopped the remote spy")
	world:assertNoErrors()
end)

test("Keystone's own remotes never show up unless somebody asks for them", function()
	local world, owner, guest = watched()
	done(world, owner, "RemoteSpy", true, {})
	table.clear(world.traffic)
	local folder = world:service("ReplicatedStorage").Keystone
	local count = 0
	for _, remote in folder:GetDescendants() do
		if remote:IsA("BaseRemoteEvent") and remote.Name ~= "Push" then
			count += 1
			fire(world, guest, remote, "x")
		end
	end
	assert(count > 0, "there is nothing to try this with")
	world:run(0.5)
	run(world, owner, "speed me 20")
	assert(#received(world, owner) == 0)
end)

test("the spy needs a permission of its own", function()
	-- What was given for Dex, even with everything in its category, doesn't include it
	for _, permissions in { { "developer.dex" }, { "developer.*" } } do
		local world = newServer({
			configure = function(config)
				for _, role in config.Roles do
					if role.Id == "builder" then
						role.Permissions = permissions
					end
				end
			end,
		})
		local builder = join(world, "builder")
		world:run(0.5)
		assert(run(world, builder, "dex"))
		local extensions = builder.PlayerGui.Dex_Client.main_NewDex.Extensions
		assert(not extensions:FindFirstChild("RemoteSpy"), "the window came along")
		refused(world, builder, "developer.remotes", "RemoteSpy", true, {})
		done(world, builder, "RemoteSpy", false)
		world:assertNoErrors()
	end

	local world = newServer({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "builder" then
					role.Permissions = { "developer.dex", "developer.remotes" }
				elseif role.Id == "admin" then
					role.Level, role.Permissions = 700, { "roles.*" }
				end
			end
		end,
	})
	local builder, admin = join(world, "builder"), join(world, "admin")
	local owner = join(world, "owner")
	world:addPlayer({ Name = "Guest", UserId = 90 })
	world:run(0.5)
	assert(run(world, builder, "dex"))
	assert(builder.PlayerGui.Dex_Client.main_NewDex.Extensions:FindFirstChild("RemoteSpy"))
	done(world, builder, "RemoteSpy", true, {})
	-- Nobody can give what they don't have themselves
	local ok, message = run(world, admin, "setrole Guest builder")
	assert(not ok and string.find(message, "developer.", 1, true), message)
	assert(run(world, owner, "setrole Guest builder"))
end)

test("losing the permission, Dex or the player stops it", function()
	local world, owner, guest, hit = watched()
	local Permissions = world:require(world:service("ServerScriptService").Keystone.Server.Permissions)
	local spy = world:require(world:service("ServerScriptService").Keystone.Server.Dex).Spy
	done(world, owner, "RemoteSpy", true, {})
	local has = Permissions.Has
	Permissions.Has = function(player, permission)
		return permission ~= "developer.remotes" and has(player, permission)
	end
	fire(world, guest, hit, "secret")
	local calls, _, stopped = received(world, owner)
	assert(#calls == 0 and stopped == "Permission", tostring(stopped))
	assert(not spy:IsWatching(owner))
	Permissions.Has = has

	for _, close in
		{
			function()
				assert(run(world, owner, "undex"))
			end,
			function()
				assert(run(world, owner, "dex"))
			end,
			function()
				owner:Kick("Bye")
			end,
		}
	do
		if not owner.PlayerGui:FindFirstChild("Dex_Client") then
			assert(run(world, owner, "dex"))
		end
		done(world, owner, "RemoteSpy", true, {})
		assert(spy:IsWatching(owner))
		close()
		world:run(2)
		assert(not spy:IsWatching(owner) and next(spy._connections) == nil and #spy._listeners == 0)
	end
	world:assertNoErrors()
end)

test("filters are respected, and hostile ones do no harm", function()
	local world, owner, guest, hit = watched({
		configure = function(config)
			config.Dex = { IgnoredRemotes = { "Noise" } }
		end,
	})
	local noise = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Noise" })
	local other = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Other" })
	done(world, owner, "RemoteSpy", true, { Ignored = { 'game:GetService("ReplicatedStorage").Hit' } })
	fire(world, guest, hit)
	fire(world, guest, noise)
	fire(world, guest, other)
	local calls = received(world, owner)
	assert(#calls == 1 and calls[1].Name == "Other")
	done(world, owner, "RemoteSpy", true, { OnlyMine = true })
	fire(world, guest, hit)
	fire(world, owner, hit)
	calls = received(world, owner)
	assert(#calls == 1 and calls[1].Player == "Olive")
	local many = table.create(5000, string.rep("x", 5000))
	for _, filters in
		{ 5, "x", { Ignored = 5 }, { Ignored = many }, { Ignored = { {}, 5 } }, { OnlyMine = {} } }
	do
		done(world, owner, "RemoteSpy", true, filters)
	end
	for _, isOn in { 1, "true", {} } do
		assert(dex(world, owner, "RemoteSpy", isOn).Ok)
		assert(#received(world, owner) == 0)
	end
	world:assertNoErrors()
end)

test("a flood is cut short and counted", function()
	local world, owner, guest, hit = watched()
	done(world, owner, "RemoteSpy", true, {})
	for index = 1, 1000 do
		fire(world, guest, hit, index)
	end
	local calls, dropped = received(world, owner)
	assert(#calls <= 200 and #calls + dropped == 1000, `{#calls} and {dropped}`)
	world:assertNoErrors()
end)

test("the experience can report what the spy can't see", function()
	local world, owner, guest, hit = watched()
	local api = world:require(world:service("ServerScriptService").Keystone.API)
	local ask = make(world, "RemoteFunction", world:service("ReplicatedStorage"), { Name = "Ask" })
	local env = world:env()
	api.WrapInvoke(ask, function(player, question)
		assert(question ~= "bad", "That was bad")
		return `{player.Name}: {question}`
	end)
	assert(world:invokeRemote(guest, ask, "how") == "Guest: how")
	done(world, owner, "RemoteSpy", true, {})
	assert(world:invokeRemote(guest, ask, "how") == "Guest: how")
	api.LogRemote(hit, "ToClient", "FireClient", guest, table.pack(env.Vector3.new(1, 2, 3)))
	local calls = received(world, owner)
	assert(#calls == 2 and calls[1].Method == "InvokeServer" and calls[1].Returned[1] == '"Guest: how"')
	assert(calls[2].Direction == "ToClient" and calls[2].Arguments[1] == "Vector3.new(1, 2, 3)")
	-- Keystone's own can't be reported by accident
	api.LogRemote(
		world:service("ReplicatedStorage").Keystone.Push,
		"ToClient",
		"FireClient",
		guest,
		table.pack()
	)
	assert(#received(world, owner) == 0)
end)

local function keystone(world)
	return world:service("ServerScriptService").Keystone
end

--- The same with the spy turned on.
local function spying()
	local world, owner, guest, hit = watched()
	done(world, owner, "RemoteSpy", true, {})
	table.clear(world.traffic)
	return world, owner, guest, hit
end

-- ---------------------------------------------------------------- Losing the permission

test("a call that waits to be sent isn't sent to someone demoted meanwhile", function()
	local world, owner, guest, hit = spying()
	local builder = join(world, "builder")
	world:run(0.5)
	local Permissions = world:require(keystone(world).Server.Permissions)
	local has = Permissions.Has
	world:fireRemote(guest, hit, "secret")
	Permissions.Has = function(player, permission)
		return player ~= owner and has(player, permission)
	end
	local calls = received(world, owner)
	Permissions.Has = has
	assert(#calls == 0, "it was sent")
	assert(builder)
end)

test("a second session doesn't go on with the first one's spy", function()
	local world, owner, guest, hit = spying()
	assert(run(world, owner, "dex"))
	table.clear(world.traffic)
	world:fireRemote(guest, hit, "x")
	assert(#received(world, owner) == 0)
	world:assertNoErrors()
end)

test("the log says when a spy ended, whatever ended it", function()
	for name, stop in
		{
			undex = function(world, owner)
				assert(run(world, owner, "undex"))
			end,
			permission = function(world, owner)
				local Permissions = world:require(keystone(world).Server.Permissions)
				local has = Permissions.Has
				Permissions.Has = function(player, permission)
					return permission ~= "developer.remotes" and has(player, permission)
				end
				world:run(1)
				Permissions.Has = has
				assert(owner)
			end,
		}
	do
		local world, owner = spying()
		world:run(2)
		stop(world, owner)
		world:run(2)
		local found = false
		for _, text in DexServer.logged(world) do
			found = found or string.find(text, "stopped the remote spy", 1, true) ~= nil
		end
		assert(found, `nothing in the log after {name}`)
	end
end)

-- ---------------------------------------------------------------- What guests can send

test("arguments made to be expensive are handled in bounded time", function()
	local world, _, guest, hit = spying()
	local wide, deep = {}, {}
	for index = 1, 40 do
		wide[index] = table.create(20000, 1)
	end
	for _ = 1, 150 do
		deep = { deep, deep = string.rep("x", 100) }
	end
	local before = os.clock()
	for _ = 1, 10 do
		world:fireRemote(guest, hit, wide)
		world:fireRemote(guest, hit, deep, string.rep('"\n', 100000))
	end
	local with = os.clock() - before
	local Dex = world:require(keystone(world).Server.Dex)
	local owner = world:service("Players"):FindFirstChild("Olive")
	Dex.Spy:Unwatch(owner)
	before = os.clock()
	for _ = 1, 10 do
		world:fireRemote(guest, hit, wide)
		world:fireRemote(guest, hit, deep, string.rep('"\n', 100000))
	end
	local alone = os.clock() - before
	print(
		string.format(
			"        20 large calls: %.0f ms with the spy, %.0f ms without",
			with * 1000,
			alone * 1000
		)
	)
	-- Only catches costs that explode: the machine that runs this may be busy
	assert(with < alone * 5 + 2)
	world:assertNoErrors()
end)

test("one player who floods doesn't hide what the others send", function()
	local world, owner, guest, hit = spying()
	local other = world:addPlayer({ Name = "Other", UserId = 91 })
	world:run(1.5)
	table.clear(world.traffic)
	for index = 1, 300 do
		world:fireRemote(guest, hit, index)
	end
	world:fireRemote(other, hit, "important")
	local calls = received(world, owner)
	local found = false
	for _, call in calls do
		found = found or call.Player == "Other"
	end
	assert(found, `none of {#calls} calls is the other player's`)
end)

test("text in a call can't get out of a comment in the code to repeat it", function()
	local world = spying()
	local Format =
		world:require(keystone(world).Server.Dex.Dex_Client.main_NewDex.Extensions.RemoteSpy.Format)
	for _, name in { "]]]os.exit()--", "]]]]x", "]==]]x", "]=]=]x", "a]" } do
		-- One that isn't in the game becomes a comment with its name
		local lost = make(world, "Folder", nil, { Name = name })
		local text = Format.value(lost)
		local _, open = string.find(text, "--[[", 1, true)
		local close = string.find(text, "]]", (open :: number) + 1, true)
		assert(close == #text - 1, `it ends early: {text}`)
	end
end)

test("the code to repeat a call never runs what an instance is called", function()
	local world = spying()
	local Format =
		world:require(keystone(world).Server.Dex.Dex_Client.main_NewDex.Extensions.RemoteSpy.Format)
	local lost = make(world, "Folder", nil, { Name = "]]],require(123)--" })
	local formatted = Format.arguments({ lost }, 1)
	local code = Format.call('game:GetService("ReplicatedStorage").Hit', "FireServer", formatted)
	local ran = nil
	local remote = { FireServer = function() end }
	local run = luau.load(code, {
		environment = {
			table = table,
			game = {
				GetService = function()
					return { Hit = remote }
				end,
			},
			require = function(id)
				ran = id
			end,
		} :: any,
	})
	run()
	assert(ran == nil, `it required {ran}:\n{code}`)
end)

-- ---------------------------------------------------------------- What the experience reports

test("reporting a call never raises an error in the experience's script", function()
	local world, _, guest, hit = spying()
	local api = world:require(keystone(world).API)
	for index, arguments in
		{ { hit, "ToClient", "FireClient", guest, nil }, { hit, "ToClient", "FireClient", guest, 5 } }
	do
		local ok, problem = pcall(api.LogRemote, table.unpack(arguments, 1, 5))
		assert(ok, `case {index} works while nobody watches, and then: {problem}`)
	end
end)

test("a wrapped RemoteFunction answers the same with and without somebody watching", function()
	local world, owner, guest = spying()
	local api = world:require(keystone(world).API)
	local ask = make(world, "RemoteFunction", world:service("ReplicatedStorage"), { Name = "Ask" })
	api.WrapInvoke(ask, function(player, ...)
		if (...) == "fail" then
			error("no", 0)
		end
		return player.UserId, nil, select("#", ...), nil
	end)
	local function answers()
		local all = {}
		for _, arguments in
			{ table.pack(), table.pack(1, nil, 3), table.pack(string.rep("x", 1e6)), table.pack("fail") }
		do
			local result = table.pack(
				pcall(world.invokeRemote, world, guest, ask, table.unpack(arguments, 1, arguments.n))
			)
			table.insert(all, `{result.n} {tostring(result[1])} {tostring(result[2])} {tostring(result[4])}`)
		end
		return table.concat(all, "\n")
	end
	local with = answers()
	done(world, owner, "RemoteSpy", false)
	assert(with == answers(), with)
end)

test("the spy can't be turned on by reporting, or by whoever only has the module's name", function()
	local world, _, guest, hit = spying()
	local builder = join(world, "builder")
	world:run(0.5)
	assert(run(world, builder, "dex"))
	table.clear(world.traffic)
	for _, isOn in { true, 1, "true", {} } do
		local reply = dex(world, builder, "RemoteSpy", isOn, {})
		assert(isOn ~= true or not reply.Ok)
	end
	world:fireRemote(guest, hit, "x")
	assert(#received(world, builder) == 0)
end)

Harness.finish()
