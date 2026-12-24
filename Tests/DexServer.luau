--[[
	What the specs of Dex share: a server with one more role that may use Dex, and requests as a client sends them.
]]

local Harness = require("./Harness")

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

return {
	STAFF = STAFF,
	NAMES = NAMES,
	newServer = newServer,
	join = join,
	remote = remote,
	dex = dex,
	done = done,
	refused = refused,
	run = run,
	opened = opened,
	make = make,
	logged = logged,
	expectLog = expectLog,
	findGui = findGui,
}
