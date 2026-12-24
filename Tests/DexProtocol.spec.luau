--[[
	What Dex's windows rely on in the server's answers: only differences are sent, failures say what may be done about
	them, and a player is teleported in a way that the rest of Keystone knows of.
]]

local DexServer = require("./DexServer")
local Harness = require("./Harness")
local test = Harness.test
local CFrame, Vector3 = Harness.types.CFrame, Harness.types.Vector3

local newServer, join, opened, run = DexServer.newServer, DexServer.join, DexServer.opened, DexServer.run
local dex, done, refused, make = DexServer.dex, DexServer.done, DexServer.refused, DexServer.make

--- The id that a player's session has for an instance.
local function idOf(world, player, instance)
	local chain = done(world, player, "ServerContext", "locate", instance)
	return chain[#chain][1]
end

local function changes(world, player)
	return done(world, player, "ServerContext", "changes").Changes
end

test("only what changed below a watched instance is sent", function()
	local world, owner = opened()
	local holder = make(world, "Folder", world:service("ServerStorage"), { Name = "Holder" })
	local parts = {}
	for index = 1, 50 do
		parts[index] = make(world, "Part", holder, { Name = `Part{index}` })
	end
	local id = idOf(world, owner, holder)
	assert(#done(world, owner, "ServerContext", "children", id, true).Children == 50)
	assert(#changes(world, owner) == 0)

	parts[1].Name = "Renamed"
	local gone = idOf(world, owner, parts[2])
	parts[2]:Destroy()
	make(world, "Folder", holder, { Name = "New" })
	local found = changes(world, owner)
	assert(#found == 1 and found[1].Id == id and found[1].Count == 50 and not found[1].Children)
	local added = {}
	for _, description in found[1].Added do
		added[description[2]] = description[3]
	end
	assert(added.Renamed == "Part" and added.New == "Folder" and #found[1].Added == 2)
	assert(#found[1].Removed == 1 and found[1].Removed[1] == gone)
	assert(#changes(world, owner) == 0, "sent twice")

	-- Something that comes and goes again between two requests isn't worth an answer
	make(world, "Folder", holder):Destroy()
	assert(#changes(world, owner) == 0)

	-- Watching it again starts over with all of it
	done(world, owner, "ServerContext", "unwatch", id)
	parts[3].Name = "Unseen"
	assert(#changes(world, owner) == 0)
	assert(#done(world, owner, "ServerContext", "children", id, true).Children == 50)
	world:assertNoErrors()
end)

test("a script that is turned off changes its row, also far down in a long list", function()
	local world, owner = opened()
	local holder = make(world, "Folder", world:service("ServerStorage"))
	local first = make(world, "Script", holder, { Name = "First" })
	for _ = 1, 300 do
		make(world, "Folder", holder)
	end
	local last = make(world, "Script", holder, { Name = "Last" })
	done(world, owner, "ServerContext", "children", idOf(world, owner, holder), true)
	first.Enabled = false
	local found = changes(world, owner)
	assert(#found == 1 and #found[1].Added == 1 and found[1].Added[1][6] == false)
	-- Too far down to be watched, but Dex made this change itself
	done(world, owner, "SetProperty", last, "Enabled", false)
	found = changes(world, owner)
	assert(#found == 1 and found[1].Added[1][2] == "Last" and found[1].Added[1][6] == false)
	done(world, owner, "SetProperty", last, "Name", "Renamed")
	found = changes(world, owner)
	assert(#found == 1 and found[1].Added[1][2] == "Renamed")

	-- Which of Keystone's own scripts are off is not shown
	local copy = world:service("ServerScriptService").Keystone.Server.Dex.Dex_Client.main_NewDex
	assert(copy.Enabled == false)
	local chain = done(world, owner, "ServerContext", "locate", copy)
	assert(chain[#chain][6] == true)
	world:assertNoErrors()
end)

test("a search says whether there is more", function()
	local world, owner = opened()
	local storage = world:service("ServerStorage")
	for _ = 1, 500 do
		make(world, "Folder", storage, { Name = "Needle" })
	end
	local found = done(world, owner, "ServerContext", "search", "NEEDLE")
	assert(#found.Results == 500 and found.Truncated == false)
	make(world, "Folder", storage, { Name = "Needle" })
	found = done(world, owner, "ServerContext", "search", "needle")
	assert(#found.Results == 500 and found.Truncated == true)
	world:assertNoErrors()
end)

test("a failure says whether the client may go on by itself, and why", function()
	local world, owner = opened()
	local part = make(world, "Part", world:service("Workspace"))
	-- An instance that only the client has arrives as nil
	local reply = dex(world, owner, "SetProperty", nil, "Name", "x")
	assert(not reply.Ok and reply.Missing and reply.Local)
	reply = dex(world, owner, "Duplicate", part, nil)
	assert(not reply.Ok and reply.Missing and reply.Local)
	-- The server can't
	reply = dex(world, owner, "SetProperty", part, "Nope", 1)
	assert(not reply.Ok and not reply.Missing and reply.Local and #reply.Message > 0)
	-- The server doesn't want to
	reply = refused(world, owner, "part of Keystone", "Destroy", world:service("ReplicatedStorage").Keystone)
	assert(not reply.Missing)
	-- Dex shows failures itself, so Keystone doesn't as well
	table.clear(world.traffic)
	dex(world, owner, "SetProperty", part, "Nope", 1)
	for _, entry in world.traffic do
		assert(not (entry.arguments and entry.arguments[1] == "toast"), "the failure was shown twice")
	end
	world:assertNoErrors()
end)

test("teleporting puts the caller on top of something, facing the same way", function()
	local world, owner = opened()
	world:run(1)
	local root = owner.Character.HumanoidRootPart
	owner.Character:PivotTo(CFrame.new(0, 5, 0) * CFrame.Angles(0, 1, 0))
	local target =
		make(world, "Part", world:service("ServerStorage"), { Size = Vector3.new(4, 2, 4), Anchored = true })
	target.CFrame = CFrame.new(300, 20, 40)
	local before = root.CFrame.LookVector
	done(world, owner, "Teleport", { DexRef = idOf(world, owner, target) }, Vector3.new(1, 0, 0))
	assert((root.Position - Vector3.new(301, 24, 40)).Magnitude < 0.01, tostring(root.Position))
	assert((root.CFrame.LookVector - before).Magnitude < 0.01)
	DexServer.expectLog(world, "dex: teleported to ServerStorage.Part")

	refused(world, owner, "Select a part or model", "Teleport", world:service("Workspace"))
	refused(world, owner, "Select a part or model", "Teleport", world:service("ServerStorage"))
	for _, offset in { Vector3.new(0 / 0, 0, 0), Vector3.new(math.huge, 0, 0), Vector3.new(0, 20000, 0) } do
		refused(world, owner, "offset", "Teleport", target, offset)
	end
	assert(dex(world, owner, "Teleport", nil).Missing)
	assert((root.Position - Vector3.new(301, 24, 40)).Magnitude < 0.01)
	world:assertNoErrors()
end)

test("a copy that its player unloaded has time to say goodbye", function()
	local world, owner = opened()
	local copy = owner.PlayerGui.Dex_Client
	done(world, owner, "Close", copy:GetAttribute("Session"))
	refused(world, owner, "Dex isn't open", "GetServerLogHistory")
	world:run(4)
	assert(copy.Parent, "it was cut short")
	-- A new one doesn't wait for it, and isn't closed by it
	assert(run(world, owner, "dex"))
	world:run(3)
	assert(not copy.Parent)
	done(world, owner, "GetServerLogHistory")
	world:assertNoErrors()
end)

test("sounds come from Config, and what is wrong there is ignored", function()
	local world = newServer({
		configure = function(config)
			config.Dex = {
				Sounds = false,
				SoundVolume = 0.5,
				CustomSounds = { Click = 123, Open = "", Close = {}, ["Not a name"] = 5 },
				IgnoredRemotes = { "Noise", 5 },
			}
		end,
	})
	local owner = join(world, "owner")
	world:run(0.5)
	assert(run(world, owner, "dex"))
	local copy = owner.PlayerGui.Dex_Client
	assert(copy:GetAttribute("Sounds") == false and copy:GetAttribute("SoundVolume") == 0.5)
	assert(copy:GetAttribute("SoundClick") == 123 and copy:GetAttribute("SoundOpen") == "")
	assert(copy:GetAttribute("SoundClose") == nil)
end)

test("a long message is cut between two characters, and says how much is missing", function()
	local world, owner = opened()
	world:env().print("x" .. string.rep("\u{E9}", 3000))
	world:env().print(string.rep("y", 4000))
	world:run(0.5)
	local history = done(world, owner, "GetServerLogHistory")
	local cut, whole = history[#history - 1].message, history[#history].message
	assert(utf8.len(cut), "half a character is left")
	assert(cut == `x{string.rep("\u{E9}", 1999)}... (1001 characters cut)`, string.sub(cut, -40))
	assert(whole == string.rep("y", 4000), "it was cut for no reason")
end)

test("someone who may use the Remote Spy from now on is told how to get it", function()
	local world = newServer({
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Permissions = { "developer.dex", table.unpack(role.Permissions) }
				elseif role.Id == "builder" then
					role.Permissions = { "developer.dex", "developer.remotes" }
				end
			end
		end,
	})
	local owner, guest = join(world, "owner"), world:addPlayer({ Name = "Guest", UserId = 90 })
	world:run(0.5)
	assert(run(world, owner, "setrole Guest admin"))
	assert(run(world, guest, "dex"))
	local function told()
		local count = 0
		for _, entry in world.traffic do
			local arguments = entry.arguments
			if arguments and arguments[1] == "toast" and entry.player == "Guest" then
				count += if string.find(arguments[2].Text, "Remote Spy", 1, true) then 1 else 0
			end
		end
		table.clear(world.traffic)
		return count
	end
	assert(told() == 0)
	assert(run(world, owner, "setrole Guest builder"))
	world:run(0.5)
	assert(told() == 1, "nobody told them")
	local ok, message = run(world, guest, "dex")
	assert(ok, message)
	world:run(1.5) -- Until the first copy is gone
	assert(guest.PlayerGui.Dex_Client.main_NewDex.Extensions:FindFirstChild("RemoteSpy"))
	assert(told() == 0)
	world:assertNoErrors()
end)

Harness.finish()
