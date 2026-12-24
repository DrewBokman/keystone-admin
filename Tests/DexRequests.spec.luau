--[[
	What someone may try with requests to Dex's server side: without the right to, to get out of a punishment, against
	Keystone's parts outside of its folders, and with many actions in one request.
]]

local DexServer = require("./DexServer")
local Harness = require("./Harness")
local test = Harness.test
local Vector3 = Harness.types.Vector3

local newServer, join, run = DexServer.newServer, DexServer.join, DexServer.run
local dex, done, refused, make = DexServer.dex, DexServer.done, DexServer.refused, DexServer.make

local CONTEXT =
	{ "children", "unwatch", "changes", "root", "locate", "locatePrinted", "describe", "search", "inspect" }

local function keystone(world)
	return world:service("ServerScriptService").Keystone
end

--- A builder with Dex, the owner above them and a guest without a role.
local function opened(options)
	local world = newServer(options)
	local builder, owner = join(world, "builder"), join(world, "owner")
	local guest = world:addPlayer({ Name = "Guest", UserId = 90 })
	world:run(1)
	local ok, message = run(world, builder, "dex")
	assert(ok, message)
	return world, builder, owner, guest
end

--- Runs a check with a permission taken away, without anyone announcing it.
local function without(world, player, permission, callback)
	local Permissions = world:require(keystone(world).Server.Permissions)
	local has = Permissions.Has
	Permissions.Has = function(who, what)
		return not (who == player and (permission == nil or what == permission)) and has(who, what)
	end
	local ok, problem = pcall(callback)
	Permissions.Has = has
	assert(ok, problem)
end

-- ---------------------------------------------------------------- Session and permission

test("every action there is needs a session and the permission", function()
	local world, builder, _, guest = opened()
	local Dex = world:require(keystone(world).Server.Dex)
	local part = make(world, "Part", world:service("Workspace"), { Name = "Target" })
	local names = { "servercontext", "close" }
	for name in Dex.Actions do
		table.insert(names, name)
	end
	assert(#names > 14)
	table.insert(names, "batch")
	-- Slowly: whoever may not use Dex has no larger allowance for it either.
	local function tryAll(player, expected)
		for _, name in names do
			local reply = dex(world, player, name, part, "Name", "x")
			assert(not reply.Ok and not reply.Local and reply.Result == nil, `{name} was answered`)
			assert(string.find(reply.Message, expected, 1, true), `{name}: {reply.Message}`)
			world:run(0.5)
		end
		for _, name in CONTEXT do
			local reply = dex(world, player, "servercontext", name, 1)
			assert(not reply.Ok and reply.Result == nil, `{name} was answered`)
			world:run(0.5)
		end
	end
	-- They aren't even told that there is a Dex.
	tryAll(guest, "Not available")
	-- The permission is asked for again each time, even if nothing said that it changed
	for _, name in names do
		if not Dex.IsOpen(builder) then
			assert(run(world, builder, "dex"))
		end
		without(world, builder, nil, function()
			local reply = dex(world, builder, name, part, "Name", "x")
			assert(not reply.Ok and not reply.Local, `{name} went through without the permission`)
			assert(not Dex.IsOpen(builder), "the session went on")
		end)
	end
	assert(part.Parent and part.Name == "Target" and #part:GetTags() == 0)
	world:assertNoErrors()
end)

test("with code turned off there is no action for it, turned on Dex alone doesn't give it", function()
	local actions = {
		"loadstring",
		"loadstringclient",
		"runsavedscript",
		"checksyntax",
		"listscripts",
		"readscript",
		"savescript",
		"renamescript",
		"deletescript",
	}
	for _, isOn in { false, true } do
		local world, builder = opened({
			configure = function(config)
				config.CodeExecution.Enabled = isOn
				config.CodeExecution.Server = isOn
				config.CodeExecution.Clients = isOn
			end,
		})
		for _, action in actions do
			local reply = dex(world, builder, action, "workspace.Name = 'owned'", "x", 1)
			assert(not reply.Ok or not reply.Result.Ok, `{action} ran, code is {isOn}`)
			if not isOn then
				assert(reply.Message == "Dex has no such action.", `{action}: {reply.Message}`)
			end
			world:run(0.3)
		end
		assert(world:service("Workspace").Name == "Workspace")
		local known = dex(world, builder, "listscripts").Message ~= "Dex has no such action."
		assert(known == isOn, "the setting did nothing, so this test says nothing")
		assert(not builder.PlayerGui.Dex_Client.main_NewDex.Extensions:FindFirstChild("CodeExecution"))
	end
end)

test("a printed instance can't be guessed without the editor", function()
	local world, builder = opened()
	for _, token in { 1, 0 / 0, -1, "1", {} } do
		local reply = dex(world, builder, "servercontext", "locatePrinted", token)
		assert(not reply.Ok and not reply.Local)
	end
	assert(not dex(world, builder, "servercontext", "locatePrinted").Ok)
	world:assertNoErrors()
end)

test("whoever doesn't use Dex is sent nothing of it", function()
	local world, builder, owner, guest = opened()
	assert(run(world, owner, "dex"))
	table.clear(world.traffic)
	done(world, owner, "RemoteSpy", true, {})
	local hit = make(world, "RemoteEvent", world:service("ReplicatedStorage"), { Name = "Hit" })
	world:fireRemote(guest, hit, "x")
	world:execute("print('something for the console')")
	world:run(1)
	assert(run(world, builder, "undex"))
	world:run(2)
	local seen = 0
	for _, entry in world.traffic do
		local kind = entry.arguments and entry.arguments[1]
		if type(kind) == "string" and string.find(kind, "^dex") and entry.player then
			if kind == "dexspy" or kind == "dexlog" or kind == "dexclose" then
				seen += 1
			end
			assert(entry.player ~= "Guest", `the guest was sent {kind}`)
			assert(kind ~= "dexspy" or entry.player == "Olive", `{entry.player} was sent calls`)
		end
	end
	assert(seen >= 3, `{seen}`)
	assert(not guest.PlayerGui:FindFirstChild("Dex_Client"))
end)

test("what the owner's code prints isn't in the console of lower ranks", function()
	local world, builder, owner = opened({
		configure = function(config)
			config.CodeExecution.Enabled = true
			config.CodeExecution.Server = true
		end,
	})
	assert(run(world, owner, "dex"))
	table.clear(world.traffic)
	local ok, message = run(world, owner, "run print('token-1') warn('token-2') error('token-3')")
	assert(ok or message)
	world:run(2)
	local function look(value, seen)
		if type(value) == "string" then
			assert(not string.find(value, "token-", 1, true), `sent: {value}`)
		elseif type(value) == "table" and not seen[value] then
			seen[value] = true
			for key, item in value do
				look(item, seen)
			end
		end
	end
	local own = false
	for _, entry in world.traffic do
		if entry.player == "Bea" then
			look(entry.arguments, {})
		elseif entry.player == "Olive" then
			own = own or not pcall(look, entry.arguments, {})
		end
	end
	look(done(world, builder, "GetServerLogHistory"), {})
	assert(own or string.find(message, "token", 1, true), `the code didn't run: {message}`)
end)

-- ---------------------------------------------------------------- Getting out of a punishment

test("someone who is jailed is soon back in the cell after Teleport To", function()
	local world, builder, owner = opened()
	local far = make(world, "Part", world:service("Workspace"), { Anchored = true })
	far.CFrame = Harness.types.CFrame.new(5000, 10, 0)
	assert(run(world, owner, "jail Bea"))
	world:run(1)
	local root = builder.Character.HumanoidRootPart
	local cell = root.Position
	dex(world, builder, "Teleport", far)
	world:run(0.5)
	assert((root.Position - cell).Magnitude < 50, `out of the cell, at {root.Position}`)
	world:assertNoErrors()
end)

test("someone who is frozen stays where they are", function()
	local world, builder, owner = opened()
	local far = make(world, "Part", world:service("Workspace"), { Anchored = true })
	far.CFrame = Harness.types.CFrame.new(5000, 10, 0)
	assert(run(world, owner, "freeze Bea"))
	world:run(1)
	local root = builder.Character.HumanoidRootPart
	local before = root.Position
	-- Through properties Hold puts them back
	dex(world, builder, "setproperty", root, "CFrame", far.CFrame)
	world:run(0.5)
	assert((root.Position - before).Magnitude < 1, "a property moved them")
	refused(world, builder, "held in place", "Teleport", far)
	world:run(2)
	assert((root.Position - before).Magnitude < 1, `they went to {root.Position}`)
	world:assertNoErrors()
end)

test("someone who is muted can't give themselves the chat back", function()
	local world, builder, owner = opened()
	local own
	for _, descendant in world:service("TextChatService"):GetDescendants() do
		if descendant:IsA("TextSource") and descendant.UserId == builder.UserId then
			own = descendant
		end
	end
	assert(own, "no text source")
	assert(run(world, owner, "mute Bea"))
	world:run(1)
	assert(own.CanSend == false, "not muted")
	refused(world, builder, "while you are muted", "setproperty", own, "CanSend", true)
	refused(world, builder, "while you are muted", "destroy", own)
	-- The same for what they would be heard with
	local microphone = make(world, "AudioDeviceInput", world:service("Workspace"))
	refused(world, builder, "while you are muted", "setproperty", microphone, "Player", builder)
	world:run(3)
	assert(own.CanSend == false, "they can write again")
	-- Whoever isn't muted can still change these
	assert(run(world, owner, "dex"))
	done(world, owner, "setproperty", own, "CanSend", true)
	world:assertNoErrors()
end)

test("teleporting to something without a real place is refused", function()
	local world, builder = opened()
	local part = make(world, "Part", world:service("ServerStorage"), { Anchored = true })
	part.CFrame = Harness.types.CFrame.new(0 / 0, 0, 0)
	local chain = done(world, builder, "servercontext", "locate", part)
	local reply = dex(world, builder, "Teleport", { DexRef = chain[#chain][1] }, Vector3.zero)
	local position = builder.Character.HumanoidRootPart.Position
	assert(position == position, `the character is at {position}`)
	assert(not reply.Ok)
end)

-- ---------------------------------------------------------------- Keystone's own parts elsewhere

test("the chat commands of Keystone can't be taken away or renamed", function()
	local world, builder = opened()
	local own
	for _, descendant in world:service("TextChatService"):GetDescendants() do
		if descendant:IsA("TextChatCommand") and string.sub(descendant.PrimaryAlias, 1, 1) == ";" then
			own = descendant
		end
	end
	assert(own, "there is none")
	local alias = own.PrimaryAlias
	refused(world, builder, "part of Keystone", "setproperty", own, "PrimaryAlias", "/nothing")
	refused(world, builder, "part of Keystone", "destroy", own)
	-- A second one with the same name could take the command's place
	refused(world, builder, "part of Keystone", "copy", own)
	assert(own.PrimaryAlias == alias and own.Parent, "it was changed")
end)

-- ---------------------------------------------------------------- Many actions in one request

--- One action as a client puts it into a batch.
local function part(action, ...)
	local values = {}
	for index = 1, select("#", ...) do
		values[tostring(index)] = (select(index, ...))
	end
	return { Action = action, Count = select("#", ...), Values = values }
end

test("every action of a batch is checked and answered by itself", function()
	local world, builder, owner = opened()
	local lamp = make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	local hidden = make(world, "Folder", world:service("ServerStorage"), { Name = "Hidden" })
	local chain = done(world, builder, "servercontext", "locate", hidden)
	local replies = done(world, builder, "Batch", {
		part("SetProperty", lamp, "Transparency", 0.5),
		part("Destroy", world:service("ReplicatedStorage").Keystone),
		part("SetProperty", nil, "Name", "x"),
		part("Duplicate", lamp, world:service("Workspace"), true),
		part("SetProperty", owner.Character.Humanoid, "Health", 0),
		part("SetProperty", { DexRef = chain[#chain][1] }, "Name", "Found"),
		part("SetProperty", lamp, "Nope", 1),
	})
	assert(#replies == 7)
	assert(replies[1].Ok and lamp.Transparency == 0.5)
	assert(not replies[2].Ok and not replies[2].Local, "Keystone was deleted")
	assert(not replies[3].Ok and replies[3].Missing and replies[3].Local)
	assert(replies[4].Ok and replies[4].Result.Name == "Lamp" and replies[4].Result ~= lamp)
	assert(not replies[5].Ok and string.find(replies[5].Message, "not below yours", 1, true))
	assert(replies[6].Ok and hidden.Name == "Found")
	assert(not replies[7].Ok and replies[7].Local and not replies[7].Missing)
	world:assertNoErrors()
end)

test("a batch only takes a limited number of the actions meant for it", function()
	local world, builder = opened()
	local lamp = make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	local many = {}
	for index = 1, 51 do
		many[index] = part("SetProperty", lamp, "Name", "Changed")
	end
	for _, batch in { many, {}, "x", 5, { Action = "Destroy" } } do
		refused(world, builder, "A batch has", "batch", batch)
	end
	refused(world, builder, "A batch has", "batch")
	local wrong = {
		part("Batch", { part("Destroy", lamp) }),
		part("servercontext", "root"),
		part("remotespy", true, {}),
		part("teleport", lamp),
		part("close", "x"),
		"Destroy",
		{ Action = "Destroy" },
		{ Action = "Destroy", Count = 0 / 0, Values = { ["1"] = lamp } },
		{ Action = "Destroy", Count = 1.5, Values = { ["1"] = lamp } },
		{ Action = "Destroy", Count = 1e9, Values = { ["1"] = lamp } },
		{ Action = {}, Count = 1, Values = { ["1"] = lamp } },
	}
	for index, reply in done(world, builder, "batch", wrong) do
		assert(not reply.Ok and not reply.Local, `case {index} was accepted`)
	end
	assert(lamp.Parent and lamp.Name == "Lamp")
	world:assertNoErrors()
end)

test("what may be copied isn't more in a batch", function()
	local world, builder = opened()
	local box = make(world, "Folder", world:service("Workspace"))
	for _ = 1, 4000 do
		make(world, "Folder", box)
	end
	local parts = {}
	for index = 1, 30 do
		parts[index] = part("Duplicate", box, world:service("Workspace"), true)
	end
	local count = 0
	for _, reply in done(world, builder, "batch", parts) do
		count += if reply.Ok then 1 else 0
	end
	assert(count >= 10 and count <= 16, `{count} copies of 4001 instances`)
	world:assertNoErrors()
end)

test("someone who loses Dex during a batch gets nothing more of it", function()
	local world, builder = opened()
	local Permissions = world:require(keystone(world).Server.Permissions)
	local Dex = world:require(keystone(world).Server.Dex)
	local has = Permissions.Has
	local folder = make(world, "Folder", world:service("Workspace"))
	local lamp = make(world, "Part", folder, { Name = "Lamp" })
	local destroy = Dex.Actions.destroy
	Dex.Actions.destroy = function(...)
		Permissions.Has = function(player, permission)
			return player ~= builder and has(player, permission)
		end
		return destroy(...)
	end
	local replies = done(world, builder, "batch", {
		part("Destroy", make(world, "Part", folder)),
		part("SetProperty", lamp, "Name", "Changed"),
	})
	Permissions.Has = has
	assert(replies[1].Ok and not replies[2].Ok and lamp.Name == "Lamp")
end)

Harness.finish()
