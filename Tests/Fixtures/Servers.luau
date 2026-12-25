--[[
	Several servers of one experience that run side by side and share messages, memory and saved data:

		local all, here, there = Servers.start({}, { Bob = 30 }, { Adam = 7 })
		all.run(2)                                      -- time passes in all of them
		Servers.succeed(all, there, there.people.Adam, "replay 30")

	`options[index]` can have placeId, placeVersion, maxPlayers, privateServerId, privateServerOwnerId for one server, and
	options.configure(config, index) changes its settings. options.Harness takes the place of the harness, for pictures. User 7 and 8 are admins, 4 is a helper and 1 the owner.
]]
local Harness = require("../Harness")

local OWNER, ADMIN, SECOND, HELPER = 1, 7, 8, 4
local START = 1767225600

local Servers = { START = START }

local function has(text, part)
	assert(text and string.find(text, part, 1, true), `"{tostring(text)}" doesn't have "{part}" in it`)
end

--- Servers of one experience. Each has { name = user ID } of who is in it.
function Servers.start(options, ...)
	local servers = {}
	for index, names in { ... } do
		local own = options[index] or {}
		local first = servers[1] and servers[1].world
		local world = (options.Harness or Harness).new({
			creatorId = OWNER,
			startTime = START,
			guidSeed = 1000 + index,
			placeId = own.placeId,
			placeVersion = own.placeVersion,
			maxPlayers = own.maxPlayers,
			privateServerId = own.privateServerId,
			privateServerOwnerId = own.privateServerOwnerId,
			places = {
				{ Name = "Start Place", PlaceId = 2000001 },
				{ Name = "Crossroads", PlaceId = 2000002 },
			},
			bus = first and first.bus,
			memory = first and first.memory,
			datastores = first and first.datastores,
			configure = function(config)
				config.Limits.CommandBurst = 1000
				for _, role in config.Roles do
					if role.Id == "admin" then
						role.Members.Users = { ADMIN, SECOND }
					elseif role.Id == "helper" then
						role.Members.Users = { HELPER }
					end
				end
				if options.configure then
					options.configure(config, index)
				end
			end,
		})
		local server = { world = world, people = {}, index = index }
		servers[index] = server
		world:bootServer()
		for name, id in names do
			server.people[name] = world:addPlayer({ Name = name, UserId = id })
		end
	end
	-- Roblox knows everybody, wherever they are.
	for _, server in servers do
		for index, names in { ... } do
			for name, id in names do
				if index ~= server.index then
					server.world:addUser({ Name = name, UserId = id })
				end
			end
		end
	end
	local all = { servers = servers }
	--- Lets time pass in all of them, side by side.
	function all.run(seconds)
		for _ = 1, math.ceil(seconds / 0.05 - 1e-6) do
			for _, server in servers do
				if not server.world.isClosed then
					server.world:step(0.05)
				end
			end
		end
	end
	all.run(1)
	return all, table.unpack(servers)
end

--- Sends a request while time passes everywhere, and gives the answer.
function Servers.send(all, server, player, kind, payload, seconds)
	-- Not faster than somebody could.
	all.run(1)
	local world, answers = server.world, {}
	world:startRemote(answers, player, world.game.ReplicatedStorage.Keystone.Request, kind, payload)
	for _ = 1, (seconds or 20) * 10 do
		if answers[1] ~= nil then
			return answers[1]
		end
		all.run(0.1)
	end
	return error(`{kind} had no answer`)
end

function Servers.run(all, server, player, text)
	local result = Servers.send(all, server, player, "run", text).Results[1]
	return result.Ok, result.Message or ""
end

function Servers.succeed(all, server, player, text)
	local ok, message = Servers.run(all, server, player, text)
	assert(ok, `"{text}" failed: {message}`)
	return message
end

function Servers.refuse(all, server, player, text, part)
	local ok, message = Servers.run(all, server, player, text)
	assert(not ok, `"{text}" worked: {message}`)
	has(message, part)
end

function Servers.report(all, server, by, target, reason)
	return Servers.send(
		all,
		server,
		by,
		"report",
		{ UserId = target.UserId, Reason = reason or "Cheating or exploiting" }
	)
end

function Servers.list(all, server, viewer)
	return Servers.send(all, server, viewer, "query", { Name = "reports", Params = {} }).Data
end

--- Everything that a device was sent, as text.
function Servers.flatten(value, into)
	if type(value) == "table" and getmetatable(value) == nil then
		for key, inner in value do
			Servers.flatten(key, into)
			Servers.flatten(inner, into)
		end
	else
		table.insert(into, tostring(value))
	end
	return into
end

function Servers.wasTold(server, player, words, from)
	for index = from or 1, #server.world.traffic do
		local entry = server.world.traffic[index]
		if entry.direction == "client" and entry.player == player.Name then
			if string.find(table.concat(Servers.flatten(entry.arguments, {}), "\n"), words, 1, true) then
				return true
			end
		end
	end
	return false
end

--- Lets somebody go where they were sent, as Roblox does.
function Servers.arrive(server, name, id)
	server.people[name] = server.world:addPlayer({ Name = name, UserId = id })
	return server.people[name]
end

function Servers.clean(all)
	for _, server in all.servers do
		server.world:assertNoErrors()
	end
end

return Servers
