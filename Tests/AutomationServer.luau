--[[
	A server with people of different roles and short ways to ask it something, for the specs about custom commands,
	scheduled events and shortcuts.

	  Olga  owner       everything
	  Adam  admin       may make custom commands, but not events
	  Mia   moderator   may use custom commands
	  Hugo  helper      may use custom commands
	  Bob, Cat          no role
]]

local Harness = require("./Harness")

local AutomationServer = {}

local STAFF = { admin = 2, moderator = 3, helper = 4 }

function AutomationServer.start(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		for _, role in config.Roles do
			if STAFF[role.Id] then
				role.Members.Users = { STAFF[role.Id] }
			end
		end
		if configure then
			configure(config)
		end
	end
	options.placeId = 4999
	options.users = options.users
		or {
			{ Name = "Olga", UserId = 1 },
			{ Name = "Adam", UserId = 2 },
			{ Name = "Mia", UserId = 3 },
		}
	local world = Harness.new(options)
	world:bootServer()
	local people = {}
	for _, entry in
		options.people or {
			{ "olga", "Olga", 1 },
			{ "adam", "Adam", 2 },
			{ "mia", "Mia", 3 },
			{ "hugo", "Hugo", 4 },
			{ "bob", "Bob", 10 },
			{ "cat", "Cat", 11 },
		}
	do
		people[entry[1]] = world:addPlayer({ Name = entry[2], UserId = entry[3] })
	end
	world:run(1)
	return world, people
end

function AutomationServer.request(world, player, kind, payload)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
end

--- Runs a line. Returns whether its last command worked and the message.
function AutomationServer.run(world, player, line)
	local answer = AutomationServer.request(world, player, "run", line)
	local results = answer.Results
	local last = results[#results]
	return last.Ok, last.Message or ""
end

function AutomationServer.succeed(world, player, line)
	local ok, message = AutomationServer.run(world, player, line)
	assert(ok, `"{line}" failed: {message}`)
	return message
end

function AutomationServer.refuse(world, player, line, expected)
	local ok, message = AutomationServer.run(world, player, line)
	assert(not ok, `"{line}" should have failed, but answered: {message}`)
	assert(string.find(message, expected, 1, true), `"{line}" answered "{message}", not "{expected}"`)
	return message
end

function AutomationServer.query(world, player, name)
	local answer = AutomationServer.request(world, player, "query", { Name = name })
	assert(answer.Ok, answer.Message)
	return answer.Data
end

--- An entry of a list by a field.
function AutomationServer.find(list, field, value)
	for _, entry in list do
		if entry[field] == value then
			return entry
		end
	end
	return nil
end

--- What the command log has, newest first.
function AutomationServer.log(world, player)
	return AutomationServer.query(world, player, "logs").Entries
end

--- How often a line is in the log.
function AutomationServer.count(world, player, text)
	local count = 0
	for _, entry in AutomationServer.log(world, player) do
		count += if entry.Text == text then 1 else 0
	end
	return count
end

--- Everything of a kind that the server sent to a player.
function AutomationServer.pushes(world, player, kind)
	world:run(0.1)
	local found = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == kind then
			table.insert(found, entry.arguments[2])
		end
	end
	return found
end

return AutomationServer
