--[[
	Attacks on Dex. By people who may not use it, and by staff who may, but want to reach someone above
	them, Keystone itself, or bring the server to a halt. Dex.spec.luau covers how it normally behaves.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local test = Harness.test
local Enum, Vector3 = Harness.types.Enum, Harness.types.Vector3

--- Every role of the default configuration. Admins get Dex in most tests, although they aren't owners.
local STAFF = { owner = 1, admin = 2, moderator = 3, helper = 4, player = 5 }
local NAMES = { owner = "Olive", admin = "Adam", moderator = "Mia", helper = "Hugo", player = "Pam" }
local BELOW_OWNER = { "admin", "moderator", "helper", "player" }

local ACTIONS = {
	"destroy",
	"clearclipboard",
	"duplicate",
	"copy",
	"paste",
	"setproperty",
	"setpropertyattribute",
	"clear",
	"ungroup",
	"instancenew",
	"addtag",
	"removetag",
	"getserverloghistory",
	"servercontext",
	"close",
}

--- A server where admins, whose level is 500, may use Dex unless options.default is set.
local function newServer(options)
	options = options or {}
	local world = Harness.new({
		guessDefaults = true,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id ~= "player" then
					role.Members.Users = { STAFF[role.Id] }
				end
				if role.Id == "admin" and not options.default then
					table.insert(role.Permissions, "developer.dex")
				end
			end
		end,
	})
	world:bootServer()
	return world
end

local function join(world, role)
	return world:addPlayer({ Name = NAMES[role], UserId = STAFF[role] })
end

local function dex(world, player, ...)
	local request = world:service("ReplicatedStorage").Keystone.Request
	return world:invokeRemote(player, request, "dex", ...)
end

local function done(world, player, ...)
	local reply = dex(world, player, ...)
	assert(reply.Ok, `{(...)} failed: {reply.Message}`)
	return reply.Result
end

local function refused(world, player, expected, ...)
	local reply = dex(world, player, ...)
	assert(not reply.Ok, `{(...)} should have been refused ({expected})`)
	assert(string.find(reply.Message, expected, 1, true), `"{reply.Message}" does not contain "{expected}"`)
	assert(not reply.Local, `{(...)} may not be applied by the client either`)
	assert(reply.Result == nil, "a refusal carries no data")
end

--- Sends a request without waiting. Returns a table that gets the reply once there is one.
local function start(client, ...)
	local arguments = table.pack(...)
	local answer = {}
	client:run(function()
		local env = client:env()
		env.task.spawn(function()
			local request = env.game:GetService("ReplicatedStorage").Keystone.Request
			answer.Reply = request:InvokeServer("dex", table.unpack(arguments, 1, arguments.n))
		end)
	end)
	return answer
end

local function run(world, player, line)
	world:run(1)
	local request = world:service("ReplicatedStorage").Keystone.Request
	local response = world:invokeRemote(player, request, "run", line)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

--- An admin with Dex open, and the owner above them.
local function opened()
	local world = newServer()
	local admin, owner = join(world, "admin"), join(world, "owner")
	world:run(1)
	local ok, message = run(world, admin, "dex")
	assert(ok, message)
	return world, admin, owner
end

local function make(world, className, parent, properties)
	local instance = world:env().Instance.new(className)
	for name, value in properties or {} do
		instance[name] = value
	end
	instance.Parent = parent
	return instance
end

local function keystone(world)
	return world:service("ServerScriptService").Keystone
end

--- Handlers connected to the signals of an instance and all it contains.
local function countConnections(instance)
	local count = 0
	local all = instance:GetDescendants()
	table.insert(all, instance)
	for _, each in all do
		for _, signal in Instances.record(each).signals do
			count += #signal.connections
		end
	end
	return count
end

-- ---------------------------------------------------------------- People without Dex

test("no role below Owner gets anything out of Dex by default", function()
	local world = newServer({ default = true })
	local owner = join(world, "owner")
	local part = make(world, "Part", world:service("Workspace"))
	world:run(0.5)
	-- The owner's open session must not help anyone else, nor must the ids in it
	assert(run(world, owner, "dex"))
	local copy = owner.PlayerGui.Dex_Client
	local id = done(world, owner, "ServerContext", "root")
	for _, role in BELOW_OWNER do
		local player = join(world, role)
		world:run(0.5)
		assert(not run(world, player, "dex"), `{role} opened Dex`)
		for _, action in ACTIONS do
			refused(world, player, "Dex isn't open", action, part, "Name", "x")
			refused(world, player, "Dex isn't open", action, { DexRef = id }, "Name", "x")
			world:run(0.5)
		end
		refused(world, player, "Dex isn't open", "servercontext", "children", id)
		refused(world, player, "Dex isn't open", "close", copy:GetAttribute("Session"))
		assert(not player.PlayerGui:FindFirstChild("Dex_Client"))
		local client = world:bootClient(player)
		world:run(1)
		client:run(function()
			for _, descendant in client:env().game:GetDescendants() do
				assert(not string.find(descendant.Name, "Dex"), `{role} can see {descendant:GetFullName()}`)
			end
		end)
	end
	assert(part.Parent and part.Name == "Part" and #part:GetTags() == 0)
	done(world, owner, "GetServerLogHistory")
	world:assertNoErrors()
end)

test("nothing is answered after a demotion, not even what was asked before", function()
	local world = newServer()
	local owner, admin = join(world, "owner"), join(world, "player")
	local client = world:bootClient(admin)
	world:run(1)
	assert(run(world, owner, "setrole Pam admin"))
	world:run(1)
	assert(run(world, admin, "dex"))
	-- Enough for a search to take several frames
	local folder = make(world, "Folder", world:service("ServerStorage"), { Name = "Secret" })
	for _ = 1, 30 do
		local inner = make(world, "Folder", folder)
		for _ = 1, 1000 do
			make(world, "Folder", inner)
		end
	end
	world:run(1)

	local Permissions = world:require(keystone(world).Server.Permissions)
	local search = start(client, "servercontext", "search", "secret")
	local created = start(client, "instancenew", "Folder", world:service("Workspace"))
	world:step()
	world:step()
	assert(not search.Reply, "the search is too fast for this test")
	-- In the middle of both
	local has = Permissions.Has
	Permissions.Has = function(player, permission)
		return player ~= admin and has(player, permission)
	end
	Permissions.RoleChanged:Fire(admin, Permissions.GetDefaultRole())
	world:run(1)
	assert(search.Reply and not search.Reply.Ok and not search.Reply.Result, "the search was answered")
	assert(created.Reply and (created.Reply.Ok or not created.Reply.Result))
	refused(world, admin, "Dex isn't open", "servercontext", "root")
	world:assertNoErrors()
end)

test("Dex can't be opened for someone who has left", function()
	local world, admin = opened()
	local Dex = world:require(keystone(world).Server.Dex)
	local gui = admin.PlayerGui
	admin:Kick("Bye")
	world:run(1)
	-- A player who leaves while a command is running can still have their interface
	local stand = setmetatable({}, {
		__index = function(_, key)
			if key == "FindFirstChildOfClass" then
				return function()
					return gui
				end
			end
			return admin[key]
		end,
	})
	assert(not Dex.Open(stand) and not Dex.IsOpen(stand))
end)

-- ---------------------------------------------------------------- Reaching people of a higher rank

test("no action reaches a higher rank, its character or its interface", function()
	local world, admin, owner = opened()
	local Workspace = world:service("Workspace")
	local part = make(world, "Part", Workspace)
	local character = owner.Character
	done(world, admin, "copy", part)
	for _, target in { owner, character, character.Humanoid, owner.PlayerGui, owner.Backpack } do
		local before, name = target.Parent, target.Name
		local chain = done(world, admin, "servercontext", "locate", target)
		for _, reference in { target, { DexRef = chain[#chain][1] } } do
			for _, request in
				{
					{ "destroy", reference },
					{ "duplicate", part, reference },
					{ "paste", reference },
					{ "setproperty", reference, "Archivable", false },
					{ "setproperty", reference, "archivable", false },
					{ "setproperty", part, "Parent", reference },
					{ "setpropertyattribute", reference, "A", 1 },
					{ "clear", reference, "A", true },
					{ "clear", reference, "Parent", false },
					{ "ungroup", reference },
					{ "instancenew", "Script", reference },
					{ "addtag", reference, "A" },
					{ "removetag", reference, "A" },
				}
			do
				local reply = dex(world, admin, table.unpack(request))
				assert(not reply.Ok and not reply.Local, `{request[1]} reached {target}`)
			end
			world:run(0.3)
		end
		assert(target.Parent == before and target.Name == name and #target:GetTags() == 0)
	end
	assert(character.Humanoid.Health == 100 and part.Parent == Workspace)
	world:assertNoErrors()
end)

test("a higher rank can't be taken away with what contains it", function()
	local world, admin, owner = opened()
	local Workspace = world:service("Workspace")
	local model = make(world, "Model", Workspace)
	local inner = make(world, "Model", model)
	local character = owner.Character
	character.Parent = inner
	for _, target in { model, inner } do
		refused(world, admin, "contains the character", "destroy", target)
		refused(world, admin, "contains the character", "ungroup", target)
		refused(
			world,
			admin,
			"contains the character",
			"setproperty",
			target,
			"parent",
			world:service("Lighting")
		)
		-- A character is destroyed on respawn
		refused(world, admin, "contains the character", "setproperty", admin, "Character", target)
	end
	-- Not even without a character or an open Dex in the way
	local Guard = world:require(keystone(world).Server.Dex.Guard)
	owner.Character = nil
	character:Destroy()
	admin.PlayerGui.Dex_Client:Destroy()
	world:run(0.2)
	local ok, problem = pcall(Guard.Remove, admin, world:service("Players"))
	assert(not ok and string.find(Guard.GetRefusal(problem) or "", "Olive"), "all players could be deleted")
	assert(owner.Parent)
	world:assertNoErrors()
end)

test("nothing can be attached to a higher rank", function()
	local world, admin, owner = opened()
	local Workspace = world:service("Workspace")
	local part = make(world, "Part", Workspace, { Anchored = true })
	local weld = make(world, "WeldConstraint", part, { Part0 = part })
	refused(world, admin, "not below yours", "setproperty", weld, "Part1", owner.Character.HumanoidRootPart)
	assert(weld.Part1 == nil)
	done(world, admin, "setproperty", weld, "Part1", admin.Character.HumanoidRootPart)
	world:assertNoErrors()
end)

test("a higher rank can't be silenced in the chat", function()
	local world, admin, owner = opened()
	local pam = join(world, "player")
	world:run(0.5)
	local sources = {}
	for _, descendant in world:service("TextChatService"):GetDescendants() do
		if descendant:IsA("TextSource") then
			sources[descendant.UserId] = descendant
		end
	end
	local source = assert(sources[owner.UserId], "the owner has no text source")
	refused(world, admin, "not below yours", "setproperty", source, "CanSend", false)
	refused(world, admin, "not below yours", "destroy", source)
	assert(source.CanSend and source.Parent)
	done(world, admin, "setproperty", sources[pam.UserId], "CanSend", false)
	world:assertNoErrors()
end)

test("nobody can pass for someone else", function()
	local world, admin, owner = opened()
	local pam = join(world, "player")
	world:run(0.5)
	for _, player in { admin, pam } do
		for _, name in { "Name", "name", "UserId", "userId", "Parent", "parent", "DisplayName" } do
			refused(world, admin, "can't be changed", "setproperty", player, name, "Olive")
			refused(world, admin, "can't be changed", "clear", player, name, false)
		end
		refused(world, admin, "not below yours", "setproperty", player, "Character", owner.Character)
	end
	assert(admin.DisplayName ~= "Olive" and pam.Parent and admin.Character ~= owner.Character)
	world:assertNoErrors()
end)

-- ---------------------------------------------------------------- Tampering with Keystone

test("odd property names don't get around the checks", function()
	local world, admin = opened()
	local pam = join(world, "player")
	world:run(0.5)
	-- Whatever reads a name as C text stops at the zero
	for _, name in { "Parent\0", "parent\0x", "UserId\0", "Name\n" } do
		refused(world, admin, "no such property", "setproperty", pam, name, world:service("Lighting"))
		refused(world, admin, "no such property", "clear", pam, name, false)
	end
	assert(pam.Parent and pam.Name == "Pam")
	world:assertNoErrors()
end)

test("effects can't be faked", function()
	local world, admin = opened()
	local pam = join(world, "player")
	world:run(0.5)
	local API = world:require(keystone(world).API)
	for _, player in { admin, pam } do
		refused(world, admin, "Keystone", "setpropertyattribute", player, "Keystone_Fly", true)
		done(world, admin, "addtag", player, "Keystone_Fly")
		assert(not API.HasEffect(player, "Fly") and player:GetAttribute("Keystone_Fly") == nil)
	end
	assert(run(world, admin, "fly me"))
	refused(world, admin, "Keystone", "clear", admin, "Keystone_Fly", true)
	assert(admin:GetAttribute("Keystone_Fly") == true)
	-- The countdown on everyone's screen
	local Workspace = world:service("Workspace")
	refused(world, admin, "Keystone", "setpropertyattribute", Workspace, "Keystone_Countdown", 1e9)
	world:assertNoErrors()
end)

test("Keystone can't be sandboxed, moved or taken apart through a folder around it", function()
	local world, admin = opened()
	local service = world:service("ServerScriptService")
	local own = keystone(world)
	local model = make(world, "Model", service)
	own.Parent = model
	refused(world, admin, "Keystone", "destroy", model)
	refused(world, admin, "Keystone", "ungroup", model)
	refused(world, admin, "Keystone", "copy", model)
	refused(world, admin, "Keystone", "duplicate", model, world:service("Workspace"))
	refused(world, admin, "Keystone", "setproperty", model, "Parent", world:service("ReplicatedStorage"))
	refused(world, admin, "Keystone", "setproperty", model, "Sandboxed", true)
	refused(world, admin, "Keystone", "setproperty", admin, "Character", model)
	assert(own.Parent == model and model.Parent == service and model.Sandboxed == false)
	world:assertNoErrors()
end)

test("callbacks of the game can't be removed", function()
	local world, admin = opened()
	local remote = make(world, "RemoteFunction", world:service("ReplicatedStorage"))
	remote.OnServerInvoke = function()
		return "answer"
	end
	refused(world, admin, "can't be cleared", "clear", remote, "OnServerInvoke", false)
	refused(
		world,
		admin,
		"can't be cleared",
		"clear",
		world:service("MarketplaceService"),
		"ProcessReceipt",
		false
	)
	assert(world:invokeRemote(admin, remote) == "answer")
	world:assertNoErrors()
end)

test("ids only work in the session they were given to", function()
	local world, admin, owner = opened()
	assert(run(world, owner, "dex"))
	local secret = make(world, "Folder", world:service("ServerStorage"), { Name = "Secret" })
	local chain = done(world, owner, "servercontext", "locate", secret)
	local reference = { DexRef = chain[#chain][1] }
	refused(world, admin, "doesn't exist", "destroy", reference)
	refused(world, admin, "doesn't exist", "servercontext", "describe", reference.DexRef)
	assert(
		#done(world, admin, "servercontext", "inspect", { reference.DexRef }, { Folder = { "Name" } }) == 0
	)
	done(world, admin, "servercontext", "unwatch", reference.DexRef)
	-- Their own stop working when they start over
	local own = done(world, admin, "servercontext", "locate", secret)
	assert(run(world, admin, "dex"))
	refused(world, admin, "doesn't exist", "destroy", { DexRef = own[#own][1] })
	assert(secret.Parent)
	world:assertNoErrors()
end)

test("the configuration can't be read through any request", function()
	local world, admin = opened()
	local config = keystone(world).Config
	make(world, "StringValue", config, { Name = "Holder", Value = "hidden words" })
	config:SetAttribute("Token", "hidden words")
	local link = make(world, "ObjectValue", world:service("Workspace"))
	refused(world, admin, "Keystone", "setproperty", link, "Value", config)
	link.Value = config
	table.clear(world.traffic)
	local names = { "Value", "value", "Value\0", "Source", "Name", "Holder", "Token", "Parent" }
	local classes = { ModuleScript = names, StringValue = names, ObjectValue = names }
	for _, target in { config, config.Holder, link } do
		local chain = done(world, admin, "servercontext", "locate", target)
		local id = chain[#chain][1]
		done(world, admin, "servercontext", "children", id, true)
		done(world, admin, "servercontext", "describe", id)
		done(world, admin, "servercontext", "inspect", { id }, classes)
		refused(world, admin, "Keystone", "copy", if target == link then config else target)
	end
	done(world, admin, "servercontext", "changes")
	done(world, admin, "servercontext", "search", "hidden")
	local function look(value, seen)
		if type(value) == "string" then
			assert(not string.find(value, "hidden words", 1, true), "it was sent to the client")
		elseif type(value) == "table" and not seen[value] then
			seen[value] = true
			for key, item in value do
				look(key, seen)
				look(item, seen)
			end
		end
	end
	look(world.traffic, {})
	assert(#world.traffic > 0)
	world:assertNoErrors()
end)

-- ---------------------------------------------------------------- Holding up the server

test("copies can't pile up until the server stops", function()
	local world, admin = opened()
	local Workspace = world:service("Workspace")
	local folder = make(world, "Folder", Workspace)
	for _ = 1, 5000 do
		make(world, "Folder", folder)
	end
	local target = make(world, "Folder", Workspace)
	done(world, admin, "copy", folder)
	local pasted = 0
	for _ = 1, 30 do
		pasted += if dex(world, admin, "paste", target).Ok then 1 else 0
		pasted += if dex(world, admin, "duplicate", folder, target).Ok then 1 else 0
	end
	assert(pasted >= 4 and pasted <= 14, `{pasted} copies of 5000 instances`)
	refused(world, admin, "Wait a moment", "paste", target)
	-- Starting over doesn't help
	assert(run(world, admin, "dex"))
	world:run(0.1)
	local more = 0
	for _ = 1, 30 do
		more += if dex(world, admin, "duplicate", folder, target).Ok then 1 else 0
	end
	assert(more <= 4, `{more} more after opening it again`)
	world:run(20)
	done(world, admin, "duplicate", folder, target)
	world:assertNoErrors()
end)

test("something copied into itself doesn't grow without limit", function()
	local world, admin = opened()
	local part = make(world, "Folder", world:service("Workspace"))
	for _ = 1, 40 do
		dex(world, admin, "duplicate", part, part)
	end
	assert(#part:GetDescendants() < 40000, `{#part:GetDescendants()} instances`)
	world:assertNoErrors()
end)

test("many searches at once go through the game once", function()
	local world, admin = opened()
	local client = world:bootClient(admin)
	world:run(1)
	for index = 1, 2000 do
		make(world, "Folder", world:service("ServerStorage"), { Name = `Item{index}` })
	end
	world:run(1)
	local answers = {}
	for _ = 1, 40 do
		table.insert(answers, start(client, "servercontext", "search", "item"))
		world:step()
	end
	world:run(1)
	local full = 0
	for _, answer in answers do
		assert(answer.Reply and answer.Reply.Ok)
		if answer.Reply.Result then
			full += 1
			assert(#answer.Reply.Result.Results <= 500)
		end
	end
	assert(full == 1, `{full} searches were completed`)
	world:assertNoErrors()
end)

test("searching a very deep tree gives a limited answer", function()
	local world, admin = opened()
	local current = world:service("ServerStorage")
	for _ = 1, 1500 do
		current = make(world, "Folder", current, { Name = "Deep" })
	end
	local found = done(world, admin, "servercontext", "search", "deep")
	assert(found.Truncated, "it doesn't say that there is more")
	local results = found.Results
	local size = 0
	for _, chain in results do
		size += #chain
	end
	assert(#results > 0 and size < 25000, `{size} descriptions`)
	local chain = done(world, admin, "servercontext", "locate", current)
	assert(#chain == 1501 and chain[1][2] == "ServerStorage" and chain[1501][5] == chain[1500][1])
	world:assertNoErrors()
end)

test("watching is limited, and hostile lists are cut short", function()
	local world, admin = opened()
	local holder = make(world, "Folder", world:service("ServerStorage"))
	for _ = 1, 600 do
		make(world, "Folder", holder)
	end
	local before = countConnections(holder)
	local chain = done(world, admin, "servercontext", "locate", holder)
	local children = done(world, admin, "servercontext", "children", chain[#chain][1]).Children
	for _, child in children do
		dex(world, admin, "servercontext", "children", child[1], true)
		world:step()
	end
	local watched = countConnections(holder) - before
	assert(watched > 0 and watched <= 1000, `{watched} connections`)

	local ids, names = {}, {}
	for index = 1, 5000 do
		ids[index] = children[index % 600 + 1][1]
		names[index] = `Name{index}`
	end
	local results = done(world, admin, "servercontext", "inspect", ids, { Folder = names })
	assert(#results == 50 and #results[1].Failed <= 400)
	for _, id in { 0 / 0, math.huge, -1, 1.5, true, { DexRef = 1 } } do
		refused(world, admin, "doesn't exist", "servercontext", "children", id, true)
		done(world, admin, "servercontext", "unwatch", id)
	end
	world:assertNoErrors()
end)

-- ---------------------------------------------------------------- What stays behind

test("closing leaves nothing behind, however it happens", function()
	local ways = {
		undex = function(world, player)
			assert(run(world, player, "undex"))
		end,
		demotion = function(world)
			assert(run(world, world.boss, "setrole Pam helper"))
		end,
		leaving = function(_, player)
			player:Kick("Bye")
		end,
		["opening it again"] = function(world, player)
			assert(run(world, player, "dex"))
		end,
	}
	for name, close in ways do
		local world = newServer()
		world.boss = join(world, "owner")
		local player = join(world, "player")
		world:run(1)
		assert(run(world, world.boss, "setrole Pam admin"))
		world:run(1)
		assert(run(world, player, "dex"))
		local copy = player.PlayerGui.Dex_Client
		local holder = make(world, "Folder", world:service("ServerStorage"))
		local item = make(world, "Part", holder)
		local before = countConnections(holder)
		local chain = done(world, player, "servercontext", "locate", holder)
		done(world, player, "servercontext", "children", chain[#chain][1], true)
		assert(countConnections(holder) > before)

		-- What is in the clipboard has no parent, so note it when it's made
		local clone, kept = Instances.clone, nil
		Instances.clone = function(...)
			kept = clone(...)
			return kept
		end
		done(world, player, "copy", item)
		Instances.clone = clone
		assert(kept and not kept.destroyed)

		if name == "leaving" then
			-- A respawn on the way changes nothing
			world:await(function()
				player:LoadCharacter()
			end)
			assert(player.PlayerGui.Dex_Client == copy)
			done(world, player, "servercontext", "changes")
		end
		close(world, player)
		world:run(2)
		assert(countConnections(holder) == before, `still watching after {name}`)
		assert(not copy.Parent, `the copy is still there after {name}`)
		assert(kept.destroyed, `the clipboard is still there after {name}`)
		if name ~= "opening it again" then
			local Dex = world:require(keystone(world).Server.Dex)
			assert(not Dex.IsOpen(player), `the session outlived {name}`)
		end
		world:assertNoErrors()
	end
end)

Harness.finish()
