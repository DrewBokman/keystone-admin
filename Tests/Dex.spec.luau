--[[
	Dex: who can open it, what each request does, what it refuses, and how its client behaves next to
	Keystone's interface. Requests are sent the way a client would, through the Request remote.
]]

local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector2, Vector3 = Harness.types.Enum, Harness.types.Vector2, Harness.types.Vector3

local STAFF = { owner = 1, builder = 2, admin = 3, moderator = 4, helper = 5 }
local NAMES = { owner = "Olive", builder = "Bea", admin = "Adam", moderator = "Mia", helper = "Hugo" }

--- A server whose config has one more role, "builder", which may use Dex and is below the owner.
local function newServer(options)
	options = options or {}
	options.guessDefaults = true
	local configure = options.configure
	options.configure = function(config)
		table.insert(config.Roles, {
			Id = "builder",
			Name = "Builder",
			Level = 600,
			Color = "#FFFFFF",
			Inherits = "admin",
			Permissions = { "developer.dex" },
			Members = {},
		})
		for _, role in config.Roles do
			if STAFF[role.Id] then
				role.Members.Users = { STAFF[role.Id] }
			end
		end
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	world:bootServer()
	return world
end

local function join(world, role)
	return world:addPlayer({ Name = NAMES[role], UserId = STAFF[role] })
end

local function remote(world)
	return world:service("ReplicatedStorage").Keystone.Request
end

local function dex(world, player, ...)
	return world:invokeRemote(player, remote(world), "dex", ...)
end

--- Sends a request that has to work and returns its result.
local function done(world, player, ...)
	local reply = dex(world, player, ...)
	assert(reply.Ok, `{(...)} failed: {reply.Message}`)
	return reply.Result
end

--- Sends a request that has to be refused with a message containing some text.
local function refused(world, player, expected, ...)
	local reply = dex(world, player, ...)
	assert(not reply.Ok, `{(...)} should have been refused ({expected})`)
	assert(string.find(reply.Message, expected, 1, true), `"{reply.Message}" does not contain "{expected}"`)
	assert(not reply.Local, `{(...)} may not be applied by the client either`)
	return reply
end

local function run(world, player, line)
	world:run(1)
	local response = world:invokeRemote(player, remote(world), "run", line)
	assert(response.Ok, response.Message)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

--- A server with one person who has Dex open, without a running client.
local function opened(role, options)
	local world = newServer(options)
	local player = join(world, role or "owner")
	world:run(0.5)
	local ok, message = run(world, player, "dex")
	assert(ok, message)
	return world, player
end

local function make(world, className, parent, properties)
	local instance = world:env().Instance.new(className)
	for name, value in properties or {} do
		instance[name] = value
	end
	instance.Parent = parent
	return instance
end

--- Texts of the command log, newest first.
local function logged(world)
	world:run(1.2)
	local Log = world:require(world:service("ServerScriptService").Keystone.Server.Log)
	local texts = {}
	for _, entry in Log.Read("commands", 100) do
		table.insert(texts, entry.Text)
	end
	return texts
end

local function expectLog(world, text)
	local texts = logged(world)
	assert(table.find(texts, text), `the log has no "{text}":\n{table.concat(texts, "\n")}`)
end

local function findGui(world, player)
	return player.PlayerGui:FindFirstChild("Dex_Client")
end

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

	local found = done(world, owner, "ServerContext", "search", "renam")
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
		world:env().print(`line {index} {string.rep("x", 3000)}`)
	end
	world:run(1)
	local batches = {}
	for _, entry in world.traffic do
		if entry.arguments and entry.arguments[1] == "dexlog" then
			assert(entry.player == owner.Name, "only who has it open")
			table.insert(batches, entry.arguments[2])
		end
	end
	assert(#batches == 1 and #batches[1] == 100, `{#batches} batches`)
	assert(#batches[1][1].message < 2100, "long messages are cut")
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

-- ---------------------------------------------------------------- Client

--- The visible label, button or empty box with a text, or nil.
local function shown(client, text)
	for _, descendant in client:gui():GetDescendants() do
		local own
		if descendant:IsA("TextBox") then
			own = descendant.PlaceholderText
		elseif descendant:IsA("TextLabel") or descendant:IsA("TextButton") then
			own = descendant.Text
		end
		if own == text and client:isVisible(descendant) then
			return descendant
		end
	end
	return nil
end

local function press(client, text)
	local found = assert(shown(client, text), `"{text}" is not on the screen`)
	client:click(found.AbsolutePosition + Vector2.new(4, 6))
end

local function openedClient(role)
	local world = newServer()
	local player = join(world, role or "owner")
	local client = world:bootClient(player)
	world:run(1)
	assert(run(world, player, "dex"))
	world:run(2)
	assert(shown(client, "Explorer") and shown(client, "Properties"), "Dex didn't open")
	return world, client, player
end

--- Names of what Dex has on a client's screen.
local function parts(client)
	local names = {}
	for _, child in client:gui():GetChildren() do
		if string.find(child.Name, "^Dex_") then
			table.insert(names, child.Name)
		end
	end
	return names
end

local function selectInstance(world, client, name)
	client:type(assert(shown(client, "Search instances")), name)
	world:run(1)
	press(client, name)
	world:run(0.3)
end

test("the client opens below Keystone and closes completely", function()
	local world, client, owner = openedClient()
	for _, child in client:gui():GetChildren() do
		if string.find(child.Name, "^Dex_") and child.Name ~= "Dex_SelectionVisuals" then
			assert(child.DisplayOrder < 1000, `{child.Name} covers Keystone`)
		end
	end
	world:await(function()
		owner:LoadCharacter()
	end)
	world:run(1)
	assert(shown(client, "Explorer"), "it stays open when respawning")

	assert(run(world, owner, "undex"))
	world:run(2)
	assert(#parts(client) == 0, `left behind: {table.concat(parts(client), ", ")}`)

	assert(run(world, owner, "dex"))
	world:run(2)
	assert(run(world, owner, "dex"))
	world:run(2)
	assert(shown(client, "Explorer"), "opening it twice leaves one")
	local seen = {}
	for _, name in parts(client) do
		assert(not seen[name], `two of {name}`)
		seen[name] = true
	end

	press(client, "Dex")
	world:run(0.5)
	press(client, "Unload Dex")
	world:run(2)
	assert(#parts(client) == 0)
	refused(world, owner, "Dex isn't open", "GetServerLogHistory")
	world:assertNoErrors()
end)

test("the console shows each server message once", function()
	local world, client = openedClient()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local modules = dexGui.main_NewDex
	local Scope = client:require(modules.Core.Scope)
	local Logs = client:require(modules.Stores.Logs)
	world:env().print("first")
	-- The history is requested while "second" is still waiting to be sent
	world:env().print("second")
	local logs = client:run(function()
		return Logs.new(Scope.new())
	end)
	world:run(1)
	world:env().print("second")
	world:run(1)
	local texts = {}
	for _, entry in logs.Server:get() do
		table.insert(texts, entry.Text)
	end
	assert(table.concat(texts, " "):find("first second second$"), table.concat(texts, " "))
	world:assertNoErrors()
end)

test("losing the role closes the client's windows", function()
	local world = newServer()
	local owner = join(world, "owner")
	local guest = world:addPlayer({ Name = "Guest", UserId = 90 })
	local client = world:bootClient(guest)
	world:run(1)
	assert(run(world, owner, "setrole Guest builder"))
	world:run(1)
	assert(run(world, guest, "dex"))
	world:run(2)
	assert(shown(client, "Explorer"))
	assert(run(world, owner, "removerole Guest"))
	world:run(2)
	assert(#parts(client) == 0 and guest.Parent)
	world:assertNoErrors()
end)

--- The box with the value of a property that is on the screen.
local function valueBox(client, property)
	local label = assert(shown(client, property), `{property} is not listed`)
	for _, descendant in client:gui():GetDescendants() do
		if
			descendant:IsA("TextBox")
			and client:isVisible(descendant)
			and descendant.AbsolutePosition.Y == label.AbsolutePosition.Y
		then
			return descendant
		end
	end
	return error(`{property} has no box`)
end

test("selecting, editing and deleting in the client's windows", function()
	local world, client = openedClient()
	local part = make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	world:run(0.5)
	selectInstance(world, client, "Lamp")

	client:type(shown(client, "Search properties"), "Transparency")
	world:run(0.5)
	client:type(valueBox(client, "Transparency"), ".5\n")
	world:run(0.5)
	assert(part.Transparency == 0.5, `Transparency is {part.Transparency}`)
	expectLog(world, "dex: set Workspace.Lamp.Transparency to 0.5")

	press(client, "Lamp")
	client:tapKey(Enum.KeyCode.Delete)
	world:run(0.5)
	assert(part.Parent == nil, "deleted on the server")
	world:assertNoErrors()
end)

test("what the server refuses doesn't happen on the client either", function()
	local world, client, owner = openedClient()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local Instances = client:require(dexGui.main_NewDex.Actions.Instances)
	local folder = world:service("ReplicatedStorage").Keystone
	local selection = {
		Items = {
			get = function()
				return { folder.Request }
			end,
		},
		Set = function(self, items)
			self.Kept = items
		end,
	}
	local actions = Instances.new(selection, {}, {}, {}, false)
	client:run(function()
		actions:SetProperty(folder.Request, "Name", "Broken")
		actions:Delete({ folder.Request })
	end)
	assert(client:run(function()
		return folder:FindFirstChild("Request") ~= nil
	end))
	assert(#selection.Kept == 1, "what wasn't deleted stays selected")

	-- An instance that only this client has can still be changed
	local own = client:run(function()
		local created = client:env().Instance.new("Folder")
		created.Parent = client:env().workspace
		actions:SetProperty(created, "Name", "Mine")
		return created
	end)
	assert(client:run(function()
		return own.Name
	end) == "Mine")
	client:run(function()
		actions:Delete({ own })
	end)
	assert(client:run(function()
		return own.Parent
	end) == nil)
	assert(owner.Parent)
	world:assertNoErrors()
end)

test("shortcuts don't reach through Keystone's windows", function()
	local world, client = openedClient()
	local part = make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	world:run(0.5)
	selectInstance(world, client, "Lamp")
	client:run(function()
		local env = client:env()
		local gui = env.Instance.new("ScreenGui")
		gui.Name, gui.DisplayOrder = "KeystoneTest", 1001
		local cover = env.Instance.new("Frame")
		cover.Size, cover.Active = env.UDim2.fromScale(1, 1), true
		cover.Parent = gui
		gui.Parent = client:gui()
	end)
	world:run(0.2)
	client:tapKey(Enum.KeyCode.Delete)
	world:run(0.5)
	assert(part.Parent, "deleted through another window")
	world:assertNoErrors()
end)

test("a big selection isn't cut short by the allowance", function()
	local world, client = openedClient()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local Instances = client:require(dexGui.main_NewDex.Actions.Instances)
	local folder = make(world, "Folder", world:service("Workspace"))
	for _ = 1, 400 do
		make(world, "Part", folder)
	end
	world:run(1)
	local selection = {
		Items = {
			get = function()
				return {}
			end,
		},
		Set = function() end,
	}
	client:run(function()
		Instances.new(selection, {}, {}, {}, false):Delete(folder:GetChildren())
	end)
	assert(#folder:GetChildren() == 0, `{#folder:GetChildren()} left`)
	world:assertNoErrors()
end)

test("extensions are loaded from the Extensions folder", function()
	local world = newServer()
	local template = world:service("ServerScriptService").Keystone.Server.Dex.Dex_Client
	assert(template.main_NewDex.Extensions.ClassName == "Folder")
	assert(#template.main_NewDex.Extensions:GetChildren() == 0)
end)

Harness.finish()
