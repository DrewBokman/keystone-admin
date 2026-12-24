--[[
	Dex on the server: who can open it, what each request does and what it refuses. Requests are sent the way a
	client would, through the Request remote. DexClient has what its windows do.
]]

local DexServer = require("./DexServer")
local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector3 = Harness.types.Enum, Harness.types.Vector3

local newServer, join, remote, opened =
	DexServer.newServer, DexServer.join, DexServer.remote, DexServer.opened
local dex, done, refused, run = DexServer.dex, DexServer.done, DexServer.refused, DexServer.run
local make, logged, expectLog, findGui =
	DexServer.make, DexServer.logged, DexServer.expectLog, DexServer.findGui

-- ---------------------------------------------------------------- Access

test("only the owner can use Dex by default", function()
	local world = newServer()
	local config = world:require(world:service("ServerScriptService").Keystone.Config)
	for _, role in config.Roles do
		if role.Id ~= "owner" and role.Id ~= "builder" then
			for _, permission in role.Permissions do
				assert(not string.find(permission, "^developer"), `{role.Id} has {permission}`)
				assert(permission ~= "*", role.Id)
			end
		end
	end
	local target = make(world, "Part", world:service("Workspace"))
	local people = { world:addPlayer({ Name = "Guest", UserId = 90 }) }
	for _, role in { "admin", "moderator", "helper" } do
		table.insert(people, join(world, role))
	end
	world:run(0.5)
	for _, player in people do
		for _, line in { "dex", "explorer", "newdex", "undex" } do
			local ok = run(world, player, line)
			assert(not ok, `{player.Name} could run {line}`)
		end
		assert(not findGui(world, player), `{player.Name} got Dex`)
		for _, action in { "Destroy", "SetProperty", "GetServerLogHistory", "ServerContext", "Close", 5, "" } do
			refused(world, player, "Dex isn't open", action, target, "Name", "x")
		end
		assert(player.Parent, `{player.Name} was kicked`)
	end
	assert(target.Parent and target.Name == "Part")
	world:assertNoErrors()
end)

test("the owner needs to open it first, and gets the only copy", function()
	local world = newServer()
	local owner, guest = join(world, "owner"), world:addPlayer({ Name = "Guest", UserId = 90 })
	world:run(0.5)
	refused(world, owner, "Dex isn't open", "GetServerLogHistory")
	assert(run(world, owner, "dex"))
	assert(findGui(world, owner) and not findGui(world, guest))

	local template = world:service("ServerScriptService").Keystone.Server.Dex.Dex_Client
	assert(template.main_NewDex.Enabled == false, "the template can't run")
	assert(template.main_NewDex.RunContext == Enum.RunContext.Client)
	assert(findGui(world, owner).main_NewDex.Enabled == true)
	for _, descendant in world:service("ReplicatedStorage"):GetDescendants() do
		assert(
			not string.find(string.lower(descendant.Name), "dex"),
			`{descendant:GetFullName()} is replicated`
		)
	end
	done(world, owner, "GetServerLogHistory")
	world:assertNoErrors()
end)

test("undex ends the session, and opening again starts a new one", function()
	local world, owner = opened()
	local first = findGui(world, owner)
	local id = first:GetAttribute("Session")
	done(world, owner, "Copy", make(world, "Part", world:service("Workspace")))
	assert(run(world, owner, "dex"))
	world:run(2)
	assert(not first.Parent, "the old copy is gone")
	local second = findGui(world, owner)
	assert(second and second:GetAttribute("Session") ~= id)
	assert(#done(world, owner, "Paste", world:service("Workspace")) == 0, "the clipboard starts empty")
	dex(world, owner, "Close", id)
	done(world, owner, "GetServerLogHistory")

	assert(run(world, owner, "undex"))
	refused(world, owner, "Dex isn't open", "GetServerLogHistory")
	world:run(2)
	assert(not findGui(world, owner))
	local ok, message = run(world, owner, "undex")
	assert(not ok and message == "Dex isn't open.")
	world:assertNoErrors()
end)

test("losing the role ends the session", function()
	local world = newServer({ configure = function() end })
	local owner = join(world, "owner")
	local guest = world:addPlayer({ Name = "Guest", UserId = 90 })
	world:run(0.5)
	assert(run(world, owner, "setrole Guest builder"))
	world:run(1)
	assert(run(world, guest, "dex"))
	local part = make(world, "Part", world:service("Workspace"))
	local id = done(world, guest, "ServerContext", "root")
	done(world, guest, "Copy", part)

	assert(run(world, owner, "removerole Guest"))
	refused(world, guest, "Dex isn't open", "Destroy", part)
	refused(world, guest, "Dex isn't open", "ServerContext", "children", id)
	refused(world, guest, "Dex isn't open", "Paste", world:service("Workspace"))
	world:run(2)
	assert(part.Parent and guest.Parent and not findGui(world, guest))
	world:assertNoErrors()
end)

test("the permission is checked on every request", function()
	local world, builder = opened("builder")
	done(world, builder, "GetServerLogHistory")
	-- Taken away without a role change, so nothing but the request itself can notice
	local Permissions = world:require(world:service("ServerScriptService").Keystone.Server.Permissions)
	local has = Permissions.Has
	Permissions.Has = function(player, permission)
		return permission ~= "developer.dex" and has(player, permission)
	end
	refused(world, builder, "can't use Dex anymore", "GetServerLogHistory")
	refused(world, builder, "Dex isn't open", "GetServerLogHistory")
	world:run(2)
	assert(not findGui(world, builder) and builder.Parent)
	world:assertNoErrors()
end)

test("a session doesn't outlive its player", function()
	local world, owner = opened()
	local part = make(world, "Part", world:service("Workspace"))
	done(world, owner, "Copy", part)
	owner:Kick("Bye")
	world:run(1)
	local again = join(world, "owner")
	world:run(0.5)
	refused(world, again, "Dex isn't open", "Paste", world:service("Workspace"))
	world:assertNoErrors()
end)

-- ---------------------------------------------------------------- Actions

test("properties, attributes and tags", function()
	local world, owner = opened()
	local part = make(world, "Part", world:service("Workspace"))
	done(world, owner, "SetProperty", part, "Anchored", true)
	done(world, owner, "SetProperty", part, "Position", Vector3.new(1, 2, 3))
	assert(part.Anchored and part.Position == Vector3.new(1, 2, 3))
	expectLog(world, "dex: set Workspace.Part.Anchored to true")

	local decal = make(world, "Decal", part)
	done(world, owner, "SetProperty", decal, "Texture", "1234")
	assert(decal.Texture == "rbxassetid://1234", decal.Texture)
	local label = make(world, "StringValue", part)
	done(world, owner, "SetProperty", label, "Value", "1234")
	assert(label.Value == "1234", "only asset ids are completed")

	done(world, owner, "SetPropertyAttribute", part, "Speed", 5)
	assert(part:GetAttribute("Speed") == 5)
	done(world, owner, "Clear", part, "Speed", true)
	assert(part:GetAttribute("Speed") == nil)
	expectLog(world, "dex: removed attribute Speed of Workspace.Part")
	local value = make(world, "ObjectValue", part, { Value = decal })
	done(world, owner, "Clear", value, "Value", false)
	assert(value.Value == nil)

	done(world, owner, "AddTag", part, "Lava")
	assert(part:HasTag("Lava"))
	done(world, owner, "RemoveTag", part, "Lava")
	assert(not part:HasTag("Lava"))
	expectLog(world, 'dex: removed tag "Lava" from Workspace.Part')
	world:assertNoErrors()
end)

test("creating, copying, moving and deleting", function()
	local world, owner = opened()
	local Workspace = world:service("Workspace")
	local folder = done(world, owner, "InstanceNew", "Folder", Workspace)
	assert(folder.ClassName == "Folder" and folder.Parent == Workspace)
	expectLog(world, "dex: created a Folder in Workspace")

	local part = make(world, "Part", folder)
	make(world, "Fire", part)
	local copy = done(world, owner, "Duplicate", part, folder)
	assert(copy ~= part and copy.Parent == folder and copy:FindFirstChildOfClass("Fire"))

	done(world, owner, "Copy", part)
	local other = make(world, "Folder", Workspace)
	local pasted = done(world, owner, "Paste", other)
	assert(#pasted == 1 and pasted[1].Parent == other)
	assert(#done(world, owner, "Paste", other) == 1, "it can be pasted more than once")
	done(world, owner, "ClearClipboard")
	assert(#done(world, owner, "Paste", other) == 0)

	done(world, owner, "SetProperty", part, "Parent", other)
	assert(part.Parent == other)
	expectLog(world, "dex: set Workspace.Folder.Part.Parent to Workspace.Folder")

	local model = make(world, "Model", Workspace)
	local a, b = make(world, "Part", model), make(world, "Part", model)
	assert(#done(world, owner, "Ungroup", model) == 2)
	assert(a.Parent == Workspace and b.Parent == Workspace and model.Parent == nil)
	refused(world, owner, "Only models", "Ungroup", part)
	refused(world, owner, "Only models", "Ungroup", Workspace)

	done(world, owner, "Destroy", part)
	assert(part.Parent == nil)
	expectLog(world, "dex: deleted Workspace.Folder.Part")
	world:assertNoErrors()
end)

test("the server view reaches what clients can't see", function()
	local world, owner = opened()
	local secret = make(world, "Folder", world:service("ServerStorage"), { Name = "Secret" })
	local root = done(world, owner, "ServerContext", "root")
	local children = done(world, owner, "ServerContext", "children", root, true).Children
	local storage
	for _, child in children do
		storage = if child[2] == "ServerStorage" then child[1] else storage
	end
	local inside = done(world, owner, "ServerContext", "children", storage, true).Children
	assert(#inside == 1 and inside[1][2] == "Secret" and inside[1][3] == "Folder")
	local reference = { DexRef = inside[1][1] }

	done(world, owner, "SetProperty", reference, "Name", "Renamed")
	assert(secret.Name == "Renamed")
	local created = done(world, owner, "InstanceNew", "Part", reference)
	assert(created.DexChain[#created.DexChain][2] == "Part" and secret:FindFirstChild("Part"))
	assert(#done(world, owner, "ServerContext", "changes").Changes > 0, "it notices the new name")

	local found = done(world, owner, "ServerContext", "search", "renam").Results
	assert(#found == 1 and found[1][#found[1]][2] == "Renamed")
	local values = done(
		world,
		owner,
		"ServerContext",
		"inspect",
		{ reference.DexRef },
		{ Folder = { "Name", "Nope" } }
	)
	assert(values[1].Values.Name == "Renamed" and values[1].Failed[1] == "Nope")
	done(world, owner, "ServerContext", "describe", reference.DexRef)
	done(world, owner, "ServerContext", "locate", world:service("Workspace"))
	done(world, owner, "ServerContext", "unwatch", storage)

	done(world, owner, "Destroy", reference)
	assert(secret.Parent == nil)
	refused(world, owner, "doesn't exist anymore", "SetProperty", reference, "Name", "x")
	refused(world, owner, "doesn't exist anymore", "ServerContext", "children", reference.DexRef)
	refused(world, owner, "Unknown server context", "ServerContext", "loadstring")
	world:assertNoErrors()
end)

test("hostile arguments are refused without errors", function()
	local world, owner = opened()
	local part = make(world, "Part", world:service("Workspace"))
	refused(world, owner, "no such action", "Loadstring", "print(1)")
	refused(world, owner, "no such action", nil)
	refused(world, owner, "no such action", { "Destroy" }, part)
	refused(world, owner, "Too many", "Destroy", part, 1, 2, 3, 4, 5, 6, 7, 8)
	for _, value in { "Workspace.Part", 5, true, {}, Vector3.zero } do
		for _, action in
			{ "Destroy", "Duplicate", "Copy", "Paste", "SetProperty", "SetPropertyAttribute", "Clear" }
		do
			refused(world, owner, "not an instance", action, value, value, value)
		end
		refused(world, owner, "not an instance", "InstanceNew", "Part", value)
	end
	for _, name in { 5, true, {}, "", string.rep("x", 101) } do
		dex(world, owner, "SetProperty", part, name, 1)
		refused(world, owner, "class name", "InstanceNew", name, part)
		refused(world, owner, "tag", "AddTag", part, name)
		refused(world, owner, "property name", "SetProperty", part, name, 1)
		refused(world, owner, "attribute name", "SetPropertyAttribute", part, name, 1)
	end
	refused(world, owner, "Tables", "SetProperty", part, "Name", { "x" })
	refused(world, owner, "Text can't be longer", "SetProperty", part, "Name", string.rep("x", 200001))
	refused(world, owner, "doesn't exist", "Destroy", { DexRef = 99999 })
	refused(world, owner, "doesn't exist", "Destroy", { DexRef = "1" })
	refused(world, owner, "doesn't exist", "Destroy", { DexRef = { 1 } })
	for _, arguments in
		{ {}, { "search" }, { "search", {} }, { "search", string.rep("x", 201) }, { "inspect", 1, 2 } }
	do
		assert(not dex(world, owner, "ServerContext", table.unpack(arguments)).Ok)
		world:run(0.1)
	end
	done(world, owner, "ServerContext", "inspect", { {}, "a", 99999 }, { Part = { {}, 5 } })
	assert(part.Parent and owner.Parent)
	world:assertNoErrors()
end)

test("engine errors are explained, and missing instances are left to the client", function()
	local world, owner = opened()
	local part = make(world, "Part", world:service("Workspace"))
	for _, arguments in { { "SetProperty", part, "Anchored", "maybe" }, { "InstanceNew", "Nope", part } } do
		local reply = dex(world, owner, table.unpack(arguments))
		assert(not reply.Ok and reply.Local and not string.find(reply.Message, ":%d+:"), reply.Message)
	end
	local missing = dex(world, owner, "Destroy", nil)
	assert(not missing.Ok and missing.Local)
	missing = dex(world, owner, "SetProperty", part, "Parent", nil)
	assert(not missing.Ok and missing.Local and part.Parent)
	local locked = make(world, "Part", world:service("Workspace"), { Archivable = false })
	refused(world, owner, "archivable", "Copy", locked)
	refused(world, owner, "archivable", "Duplicate", locked, world:service("Workspace"))
	world:assertNoErrors()
end)

test("the clipboard and copies are limited in size", function()
	local world, owner = opened()
	local Workspace = world:service("Workspace")
	local folder = make(world, "Folder", Workspace)
	for _ = 1, 100 do
		local inner = make(world, "Folder", folder)
		for _ = 1, 110 do
			make(world, "Folder", inner)
		end
	end
	done(world, owner, "Copy", folder)
	refused(world, owner, "at once", "Copy", folder)
	folder:Clone().Parent = folder
	refused(world, owner, "too many to copy", "Duplicate", folder, Workspace)
	done(world, owner, "ClearClipboard")
	local part = make(world, "Part", Workspace)
	for _ = 1, 500 do
		done(world, owner, "Copy", part)
		world:run(1 / 60)
	end
	refused(world, owner, "Only 500", "Copy", part)
	world:assertNoErrors()
end)

test("one change to many instances is one entry in the log", function()
	local world, owner = opened()
	for index = 1, 30 do
		local part = make(world, "Part", world:service("Workspace"), { Name = `P{index}` })
		done(world, owner, "SetProperty", part, "Anchored", true)
	end
	expectLog(
		world,
		"dex: set Workspace.P1.Anchored to true (also Workspace.P2, Workspace.P3, Workspace.P4, Workspace.P5 and 25 more)"
	)
	local part = make(world, "Part", world:service("Workspace"), { Name = "a\nKick everyone %s" })
	done(world, owner, "SetProperty", part, "Name", "%1 b\nc")
	expectLog(world, 'dex: set Workspace.a Kick everyone %s.Name to "%1 b c"')
	done(world, owner, "AddTag", part, "%s")
	expectLog(world, 'dex: added tag "%s" to Workspace.%1 b c')
end)

-- ---------------------------------------------------------------- Protections

test("Keystone can't be changed, copied or added to", function()
	local world, owner = opened()
	local builder = join(world, "builder")
	world:run(0.5)
	assert(run(world, builder, "dex"))
	local service = world:service("ServerScriptService")
	local Workspace = world:service("Workspace")
	local own = service.Keystone
	local replicated = world:service("ReplicatedStorage").Keystone
	local part = make(world, "Part", Workspace)
	done(world, owner, "Copy", part)
	for _, target in
		{
			own,
			own.Config,
			own.Server.Dex,
			replicated,
			replicated.Request,
			findGui(world, owner),
			findGui(world, builder),
		}
	do
		local parent, name = target.Parent, target.Name
		refused(world, owner, "Keystone", "Destroy", target)
		refused(world, owner, "Keystone", "SetProperty", target, "Name", "x")
		refused(world, owner, "Keystone", "SetProperty", target, "Parent", Workspace)
		refused(world, owner, "Keystone", "SetProperty", target, "parent", Workspace)
		refused(world, owner, "Keystone", "Clear", target, "Name", false)
		refused(world, owner, "Keystone", "SetPropertyAttribute", target, "A", 1)
		refused(world, owner, "Keystone", "AddTag", target, "A")
		refused(world, owner, "Keystone", "Copy", target)
		refused(world, owner, "Keystone", "Duplicate", target, Workspace)
		refused(world, owner, "Keystone", "Duplicate", part, target)
		refused(world, owner, "Keystone", "Paste", target)
		refused(world, owner, "Keystone", "InstanceNew", "Script", target)
		refused(world, owner, "Keystone", "SetProperty", part, "Parent", target)
		assert(target.Parent == parent and target.Name == name and #target:GetTags() == 0)
		world:run(0.5)
	end
	-- What contains it can be changed, but not taken away
	refused(world, owner, "Keystone", "Destroy", service)
	refused(world, owner, "Keystone", "Copy", service)
	refused(world, owner, "Keystone", "Destroy", owner.PlayerGui)
	refused(world, owner, "game itself", "SetProperty", world.game, "Name", "x")
	refused(world, owner, "can't be copied", "Copy", world.game)
	done(world, owner, "InstanceNew", "Folder", service)

	-- By id, the way the server view does it
	local chain = done(world, owner, "ServerContext", "locate", own.Config)
	refused(world, owner, "Keystone", "Destroy", { DexRef = chain[#chain][1] })
	world:assertNoErrors()
end)

test("nothing of the configuration can be read", function()
	local world, owner = opened()
	local config = world:service("ServerScriptService").Keystone.Config
	config:SetAttribute("Token", "secret")
	config:AddTag("secret")
	local value = make(world, "StringValue", config, { Value = "secret" })
	for _, target in { config, value } do
		local chain = done(world, owner, "ServerContext", "locate", target)
		local result = done(world, owner, "ServerContext", "inspect", { chain[#chain][1] }, {
			[target.ClassName] = { "Name", "Value", "Source", "Archivable" },
		})[1]
		assert(result.Values.Name == target.Name)
		assert(result.Values.Value == nil and result.Values.Source == nil)
		assert(next(result.Attributes) == nil and #result.Tags == 0)
	end
end)

test("people of the same or a higher rank are out of reach", function()
	local world, builder = opened("builder")
	local owner, admin = join(world, "owner"), join(world, "admin")
	world:run(1)
	local Workspace = world:service("Workspace")
	local part = make(world, "Part", Workspace)
	local character = owner.Character
	refused(world, builder, "can't delete", "Destroy", owner)
	refused(world, builder, "can't delete yourself", "Destroy", builder)
	for _, target in { character, character.HumanoidRootPart, owner.PlayerGui, owner.Backpack } do
		refused(world, builder, "not below yours", "Destroy", target)
		refused(world, builder, "not below yours", "SetProperty", target, "Name", "x")
		refused(world, builder, "not below yours", "SetProperty", target, "Parent", part)
		refused(world, builder, "not below yours", "InstanceNew", "Fire", target)
		refused(world, builder, "not below yours", "SetProperty", part, "Parent", target)
	end
	refused(world, builder, "not below yours", "SetProperty", character.Humanoid, "Health", 0)
	refused(world, builder, "not below yours", "SetProperty", owner, "Character", part)
	refused(world, builder, "not below yours", "Clear", owner, "Character", false)

	-- Not by way of what contains the character, nor by pretending it is their own
	local folder = make(world, "Folder", Workspace)
	character.Parent = folder
	refused(world, builder, "contains the character", "Destroy", folder)
	refused(
		world,
		builder,
		"contains the character",
		"SetProperty",
		folder,
		"Parent",
		world:service("ServerStorage")
	)
	refused(world, builder, "not below yours", "SetProperty", builder, "Character", character)
	assert(character.Humanoid.Health == 100 and character.Parent == folder and owner.Character == character)

	-- Everyone's rank is safe
	for _, name in { "UserId", "userId", "Name", "Parent" } do
		refused(world, builder, "can't be changed", "SetProperty", admin, name, 1)
	end
	refused(world, builder, "Keystone", "SetPropertyAttribute", admin, "Keystone_Fly", true)

	done(world, builder, "SetProperty", admin.Character.Humanoid, "Health", 50)
	done(world, builder, "SetPropertyAttribute", admin, "Coins", 5)
	assert(admin.Character.Humanoid.Health == 50 and admin:GetAttribute("Coins") == 5)
	done(world, builder, "Destroy", admin)
	world:run(0.2)
	assert(not admin.Parent)
	world:assertNoErrors()
end)

test("Dex and commands have separate allowances", function()
	local world, owner = opened()
	local client = world:bootClient(owner)
	world:run(5)
	--- Sends requests at the same moment. Returns how many worked and the last message of the others.
	local function burst(count, ...)
		local arguments = table.pack(...)
		local accepted, answered, message = 0, 0, nil
		client:run(function()
			for _ = 1, count do
				client:env().task.spawn(function()
					local reply = remote(world):InvokeServer(table.unpack(arguments, 1, arguments.n))
					answered += 1
					if reply.Ok then
						accepted += 1
					else
						message = reply.Message
					end
				end)
			end
		end)
		world:waitFor(function()
			return answered == count
		end)
		return accepted, message
	end

	local accepted, message = burst(260, "dex", "ClearClipboard")
	assert(accepted >= 190 and accepted <= 205, `{accepted} worked`)
	assert(string.find(message, "too fast", 1, true), message)
	accepted = burst(3, "run", "ping")
	assert(accepted == 3, "commands still work")

	accepted, message = burst(100, "run", "ping")
	assert(accepted < 20 and string.find(message, "too fast", 1, true), message)
	world:run(1)
	done(world, owner, "ClearClipboard")

	world:run(5)
	accepted, message = burst(100, "dex", "ServerContext", "search", "x")
	assert(accepted == 64 and string.find(message, "still running", 1, true), `{accepted}: {message}`)
	world:assertNoErrors()
end)

-- ---------------------------------------------------------------- Server console

test("server messages go to people with Dex open, in batches", function()
	local world, owner = opened()
	local guest = join(world, "admin")
	world:env().print("before")
	world:run(1)
	local history = done(world, owner, "GetServerLogHistory")
	assert(history[#history].message == "before")

	table.clear(world.traffic)
	for index = 1, 300 do
		world:env().print(`line {index}`)
	end
	world:run(1)
	local batches = {}
	for _, entry in world.traffic do
		if entry.arguments and entry.arguments[1] == "dexlog" then
			assert(entry.player == owner.Name, "only who has it open")
			table.insert(batches, entry.arguments[2])
		end
	end
	assert(#batches == 1 and #batches[1].Logs == 100 and batches[1].Dropped > 0, `{#batches} batches`)

	table.clear(world.traffic)
	for index = 1, 300 do
		world:env().print(`line {index} {string.rep("x", 5000)}`)
	end
	world:run(1)
	local length = 0
	for _, entry in world.traffic do
		if entry.arguments and entry.arguments[1] == "dexlog" then
			for _, message in entry.arguments[2].Logs do
				assert(#message.message < 4100, "long messages are cut")
				length += #message.message
			end
		end
	end
	assert(length > 90000 and length < 110000, `{length} bytes were sent`)
	assert(#done(world, owner, "GetServerLogHistory") <= 500)
	assert(guest.Parent)

	run(world, owner, "undex")
	table.clear(world.traffic)
	world:env().print("after")
	world:run(1)
	for _, entry in world.traffic do
		assert(not (entry.arguments and entry.arguments[1] == "dexlog"), "sent after closing")
	end
end)

Harness.finish()
