--!nocheck
--[[
	A headless stand-in for Roblox, good enough to boot the real server and client code and to render the UI.

	local Harness = require("./Harness")

	Harness.test("bans survive a restart", function()
		local world = Harness.new({ configure = function(config) ... end })
		world:bootServer()
		local player = world:addPlayer({ Name = "Ada", UserId = 7 })
		local client = world:bootClient(player)
		...
		world:assertNoErrors()
	end)
	Harness.finish()

	Everything runs in virtual time: nothing happens until world:step, world:run, or an input function.
	Spec code runs outside of scripts, so functions that yield have to go through world:await(function).

	Where things are
		World.luau            clock, scripts, errors; world:step, run, await, waitFor, shutdown
		Client.luau           what a person can do: click, type, pressKey, hover, scroll, drag
		Instances.luau        properties, tree, replication model
		Datatypes.luau        Vector3, UDim2, CFrame, TweenInfo, ...
		Services/             behaviour of Roblox services, by topic
		Layout.luau           GUI layout;  Snapshot.luau  GUI as data for Tests/Preview
		ApiDump.txt           which members exist, from GenerateApi.luau
]]
local process = require("@lune/process")

local Context = require("@self/Context")
local Datatypes = require("@self/Datatypes")
local Renamed = require("@self/Renamed")
local World = require("@self/World")

require("@self/Services/Async")
require("@self/Services/Run")
require("@self/Services/Remotes")
require("@self/Services/Parts")
require("@self/Services/Players")
require("@self/Services/Characters")
require("@self/Services/Servers")
require("@self/Services/Data")
require("@self/Services/Encoding")
require("@self/Services/Text")
require("@self/Services/Platform")
require("@self/Services/Gui")
require("@self/Services/Input")
require("@self/Services/InputActions")
require("@self/Services/Reflection")
require("@self/Services/Meshes")
require("@self/Services/Navigation")
require("@self/Client")

local Harness = {}

--- Roblox value types for spec code: local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
Harness.types = Datatypes
--- typeof that knows instances and Roblox types. The builtin does not.
Harness.typeof = Datatypes.typeof

--- Creates a world and mounts the source folder into ServerScriptService. Options, all optional:
---   src            folder to mount instead of "src"; relative paths start at the repository root
---   addons         { [name] = folder } to mount in an Addons folder of it, relative to the repository root
---   configure      function(config) called with what Config.luau returned, before scripts see it
---   hidden         leaves Config.Hidden on, as it is for games. Specs run without it by default, so that they can look
---                  at things by name. KEYSTONE_HIDDEN=1 in the environment turns it on for all that don't say, and
---                  has them find things by their readable names anyway, see Renamed.luau
---   viewport       Vector2, default 1280 x 720
---   platform       "desktop", "touch" or "gamepad": the default for clients
---   isStudio, creatorId, creatorType, gameId, placeId, privateServerId, privateServerOwnerId, maxPlayers
---   authorityMode  "Server" for a place with server authority. By default clients simulate their character
---   ping           what GetNetworkPing gives, default 0.05 seconds. Also an option of addPlayer
---   movementFiresSignals  tells the server's property signals of movement that a client simulated as well
---   startTime      Unix time of the first moment, default 2026-01-01
---   resetsPoses    whether devices put every joint and bone of characters back in each frame, as animations may
---   latency        seconds that web calls take, default 0.05
---   datastores, bus, memory, bans      state shared with another world of the same experience
---   users          list of { Name, UserId, ... } that exist without being in the game
---   groups, products, places, filteredWords, chatVersion, httpEnabled, studioApiAccess
---   secrets        { [name] = text } that HttpService:GetSecret finds
---   platformChat: Player.Chatted only gives empty texts, as with platform-integrated chat
---   silentCommands: Player.Chatted doesn't fire for commands that a TextChatCommand keeps from being sent
---   guessDefaults  properties the harness knows nothing about read as zero or the first enum item instead of
---                  failing, for code that reads every property there is
function Harness.new(options)
	local all = table.clone(options or {})
	local configure = all.configure
	local isForced = all.hidden == nil and process.env.KEYSTONE_HIDDEN == "1"
	all.configure = function(config)
		if not all.hidden and not isForced then
			config.Hidden = false
		end
		if configure then
			configure(config)
		end
	end
	local world = World.new(all)
	if isForced then
		Renamed.follow(world)
	end
	return world
end

--- The folder in ReplicatedStorage that everyone gets, whatever it is called.
function Harness.tree(world)
	for _, child in world:service("ReplicatedStorage"):GetChildren() do
		if child:IsA("Folder") and child:FindFirstChild("Client") and child:FindFirstChild("Shared") then
			return child
		end
	end
	error("tree: the server has not made it, or hasn't been booted")
end

--- A module by its path in a side, wherever it is: in the folder of that side, or in that of a feature. The tree is
--- world.root.proxy or what a client has. What it is in can be left out, if that is directly in the side, such as
--- Surge. Fails when there is none.
---   Harness.find(Harness.tree(world), "Client", "Stores/Poll")
---   Harness.find(world.root.proxy, "Server", "AntiCheat.Movement")
function Harness.find(tree, side: string, path: string)
	local places = { tree:FindFirstChild(side) }
	for _, feature in tree.Features:GetChildren() do
		table.insert(places, feature:FindFirstChild(side))
	end
	for _, place in table.clone(places) do
		for _, inside in place:GetChildren() do
			table.insert(places, inside)
		end
	end
	for _, place in places do
		local at = place
		for name in string.gmatch(path, "[^./]+") do
			at = at and at:FindFirstChild(name)
		end
		-- A folder can have the same name as the module of a feature.
		if at and at:IsA("ModuleScript") then
			return at
		end
	end
	error(`find: there is no module {path} in {side}`)
end

--- The name that something has in this world: Harness.nameOf(world, "KeystoneTitle"). The same without hidden names.
function Harness.nameOf(world, readable: string): string
	return world:require(world.root.proxy.Shared.Disguise).Get(readable)
end

--- What clients talk to Keystone through: { Folder, Request, Push }. Use this rather than a path, so that
--- a spec doesn't depend on where the remotes are.
function Harness.remotes(world)
	local folder = Harness.tree(world)
	return {
		Folder = folder,
		Request = folder:FindFirstChildOfClass("RemoteFunction"),
		Push = folder:FindFirstChildOfClass("RemoteEvent"),
	}
end

------------------------------------------------------------------------------------------- test runner

local passed, failed = 0, {}
local silent = {}
local filter = process.args[1]
--- Which of how many parts of the tests to run, for "2/4".
local part, parts = string.match(filter or "", "^(%d+)/(%d+)$")
local position = 0

--- Runs one test. `lune run Tests/X.spec.luau word` only runs tests whose name contains the word, and with 2/4 instead of a
--- word every fourth one, from the second on.
function Harness.test(name: string, callback: () -> ())
	position += 1
	if part then
		if position % tonumber(parts) ~= tonumber(part) % tonumber(parts) then
			return
		end
	elseif filter and not name:lower():find(filter:lower(), 1, true) then
		return
	end
	local ok, problem = xpcall(callback, function(problem)
		return `{tostring(problem)}\n{Context.traceback()}`
	end)
	-- A failure may leave a script side active.
	Context.side = nil
	Context.depth = 0
	if ok then
		passed += 1
		print(`  ok    {name}`)
	else
		table.insert(failed, name)
		print(`  FAIL  {name}\n        {tostring(problem):gsub("\n", "\n        ")}`)
	end
end

--- Notes about events that scripts listened to but that can never fire here.
function Harness.note(message: string)
	silent[message] = true
end

--- Prints the summary and exits, with status 1 when a test failed.
function Harness.finish()
	for message in silent do
		print(`  note  {message}`)
	end
	print(`\n{passed} passed, {#failed} failed`)
	for _, name in failed do
		print(`  failed: {name}`)
	end
	process.exit(if #failed > 0 then 1 else 0)
end

World.extend({
	setup = function(world)
		local note = world.noteSilentEvent
		world.noteSilentEvent = function(self, name)
			note(self, name)
			Harness.note(`the harness never fires {name}`)
		end
	end,
})

return Harness
