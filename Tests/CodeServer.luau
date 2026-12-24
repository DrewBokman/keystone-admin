--[[
	A server with code execution on and people who may do different things with it, for the specs about its
	security.

	  Olive  owner       everything
	  Bea    level 900   run, runclient and code
	  Dev    level 850   runclient and code, but not run
	  Dex    level 800   every category, such as "developer.*"
	  Adam   level 500   the admin of the default config
	  Sia    level 300   code only
	  Bob, Cleo          no role
]]

local Harness = require("./Harness")

local CodeServer = {}

local PEOPLE = { Olive = 1, Bea = 3, Adam = 4, Dev = 5, Dex = 6, Sia = 7, Bob = 10, Cleo = 11 }
local ORDER = { "Olive", "Adam", "Bea", "Dev", "Dex", "Sia", "Bob", "Cleo" }
local CATEGORIES = {
	"roles.*",
	"server.*",
	"world.*",
	"tools.*",
	"fun.*",
	"moderation.*",
	"character.*",
	"movement.*",
	"teleport.*",
	"camera.*",
	"logs.*",
	"general.*",
	"developer.*",
}

--- Options are those of Harness.new, and `off` to leave the toggle off.
function CodeServer.new(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.CodeExecution.Enabled = not options.off
		local function role(id, level, permissions, user)
			table.insert(config.Roles, {
				Id = id,
				Name = id,
				Level = level,
				Color = "#FFFFFF",
				Inherits = "admin",
				Permissions = permissions,
				Members = { Users = { user } },
			})
		end
		role("builder", 900, { "developer.run", "developer.runclient", "developer.code" }, PEOPLE.Bea)
		role("device", 850, { "developer.runclient", "developer.code" }, PEOPLE.Dev)
		role("dexer", 800, CATEGORIES, PEOPLE.Dex)
		role("seer", 300, { "developer.code" }, PEOPLE.Sia)
		for _, entry in config.Roles do
			if entry.Id == "owner" then
				entry.Members.Users = { PEOPLE.Olive }
			elseif entry.Id == "admin" then
				entry.Members.Users = { PEOPLE.Adam }
			end
		end
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	world:bootServer()
	world:run(0.1)
	local players = {}
	for _, name in ORDER do
		players[name] = world:addPlayer({ Name = name, UserId = PEOPLE[name] })
	end
	world:run(1)
	return world, players
end

function CodeServer.server(world)
	return world.game.ServerScriptService.Keystone.Server
end

function CodeServer.request(world, player, ...)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, ...)
end

--- Runs a line. Returns whether it worked, the message and the whole result.
function CodeServer.run(world, player, line)
	world:run(0.5)
	local response = CodeServer.request(world, player, "run", line)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message or "", last
end

function CodeServer.expect(world, player, line)
	local ok, message, result = CodeServer.run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return result, message
end

function CodeServer.query(world, player, name, params)
	world:run(0.5)
	return CodeServer.request(world, player, "query", { Name = name, Params = params or {} })
end

--- A run as the page gets it.
function CodeServer.read(world, player, id)
	local answer = CodeServer.query(world, player, "coderun", { Id = id })
	assert(answer.Ok, answer.Message)
	return assert(answer.Data.Run, `there is no run #{id}`)
end

--- Takes the code of the newest run on a device in place of the runner, as a changed client could. Returns
--- the key that reports need.
function CodeServer.claim(world, player)
	local newest = nil
	for _, object in player.PlayerGui:GetChildren() do
		newest = if object.Name == "KeystoneRun" then object else newest
	end
	local answer = CodeServer.request(world, player, "code", "ready", newest:GetAttribute("Session"))
	assert(answer.Ok, answer.Message)
	return answer.Key, answer.Order
end

--- Sends a report in place of the runner.
function CodeServer.report(world, player, key, changes)
	local entry = { State = "running", Steps = 1, Lines = {}, Omitted = 0, Over = false }
	for name, value in changes or {} do
		entry[name] = value
	end
	return CodeServer.request(world, player, "code", "report", key, entry)
end

--- The newest entry of someone in the command log, as someone else sees it.
function CodeServer.logged(world, reader, author, search)
	for _, entry in CodeServer.query(world, reader, "logs", { Search = search }).Data.Entries do
		if entry.UserId == author.UserId then
			return entry
		end
	end
	return nil
end

return CodeServer
