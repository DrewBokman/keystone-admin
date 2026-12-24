--[[
	A server whose creator changes settings, for the specs about that. Grace (user ID 1) owns the experience, Adam is an
	admin by Config.luau, and Bob has no role.
]]

local Harness = require("./Harness")

local SettingsServer = {}

SettingsServer.CREATOR = 1
SettingsServer.ADMIN = 2
SettingsServer.PLACE = 100

local lastId = 0

--- Options are those of Harness.new. Give two servers the same datastores and bus to make them one experience.
function SettingsServer.new(options)
	options = options or {}
	options.creatorId = options.creatorId or SettingsServer.CREATOR
	options.placeId = options.placeId or SettingsServer.PLACE
	options.users = options.users
		or {
			{ Name = "Grace", UserId = 1 },
			{ Name = "Adam", UserId = 2 },
			{ Name = "Bob", UserId = 10 },
			{ Name = "Cleo", UserId = 11 },
			{ Name = "Eve", UserId = 12 },
		}
	local configure = options.configure
	options.configure = function(config)
		for _, role in config.Roles do
			if role.Id == "admin" then
				role.Members.Users = { SettingsServer.ADMIN }
			end
		end
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	world:bootServer()
	world:run(0.5)
	return world
end

--- A server with its creator in it.
function SettingsServer.withCreator(options)
	local world = SettingsServer.new(options)
	local grace = SettingsServer.join(world, "Grace", 1)
	return world, grace
end

function SettingsServer.join(world, name, userId, more)
	local options = { Name = name, UserId = userId }
	for key, value in more or {} do
		options[key] = value
	end
	local player = world:addPlayer(options)
	world:run(1)
	return player
end

--- A module of the server, by its name with dots.
function SettingsServer.module(world, name)
	local current = world.game.ServerScriptService.Keystone.Server
	for _, part in string.split(name, ".") do
		current = current[part]
	end
	return world:require(current)
end

--- The answer to any request, as a client gets it.
function SettingsServer.ask(world, player, action, params)
	world:run(1)
	return world:invokeRemote(
		player,
		Harness.remotes(world).Request,
		"settings",
		{ Action = action, Params = params }
	)
end

--- The data of an answer that has to be one.
function SettingsServer.get(world, player, action, params)
	local response = SettingsServer.ask(world, player, action, params)
	assert(response.Ok, `{action} failed: {response.Message}`)
	return response.Data
end

function SettingsServer.read(world, player)
	return SettingsServer.get(world, player, "read", {})
end

function SettingsServer.run(world, player, line)
	world:run(1)
	local response = world:invokeRemote(player, Harness.remotes(world).Request, "run", line)
	assert(response.Ok, response.Message)
	local result = response.Results[#response.Results]
	return result.Ok, result.Message or ""
end

--- What the page sends for some changes. values is a list of { path, value } or { path, Reset = true, In = level }.
--- Without a list of what was seen, it is what the snapshot has.
function SettingsServer.build(snapshot, values, to, extra)
	local changes = {}
	for index, entry in values do
		local value = snapshot.Values[entry[1]]
		local function seen(cell)
			return if cell then cell.R else 0
		end
		local exists = { All = 0, Place = 0 }
		for _, role in snapshot.Roles do
			if entry[1] == `Roles.{role.Id}.Exists` then
				exists = role.Seen
			end
		end
		changes[index] = {
			Path = entry[1],
			Value = entry[2],
			Reset = entry.Reset,
			In = entry.In,
			Seen = entry.Seen
				or if value then { All = seen(value.All), Place = seen(value.Place) } else exists,
		}
	end
	lastId += 1
	local request = {
		Changes = changes,
		To = to or "place",
		Stamp = snapshot.Stamp,
		Id = string.format("change-%08d", lastId),
	}
	for key, value in extra or {} do
		request[key] = value
	end
	return request
end

function SettingsServer.review(world, player, values, to, extra)
	local snapshot = SettingsServer.read(world, player)
	return SettingsServer.get(world, player, "review", SettingsServer.build(snapshot, values, to, extra))
end

--- Saves without expecting anything of the answer.
function SettingsServer.trySave(world, player, values, to, extra)
	local snapshot = SettingsServer.read(world, player)
	return SettingsServer.get(world, player, "save", SettingsServer.build(snapshot, values, to, extra))
end

--- Saves, confirming whatever has to be confirmed. Returns the new snapshot.
function SettingsServer.save(world, player, values, to, extra)
	extra = extra or {}
	extra.Confirmed = true
	local answer = SettingsServer.trySave(world, player, values, to, extra)
	if not answer.Saved then
		local reasons = { answer.Message or "no message" }
		for _, problem in if answer.Review then answer.Review.Problems else {} do
			table.insert(reasons, `{problem.Path}: {problem.Text}`)
		end
		for _, conflict in if answer.Review then answer.Review.Conflicts else {} do
			table.insert(reasons, `conflict about {conflict.Path}`)
		end
		error(`not saved: {table.concat(reasons, "; ")}`, 2)
	end
	return answer.Snapshot
end

--- What is saved, or nil.
function SettingsServer.saved(world)
	local store = world.datastores["Keystone_v1/global"]
	return if store and store.settings then store.settings.value else nil
end

--- Whether a text is in one of some lines or problems.
function SettingsServer.has(entries, text)
	for _, entry in entries do
		if string.find(entry.Text, text, 1, true) then
			return entry
		end
	end
	return nil
end

--- What a review says, for messages of tests.
function SettingsServer.lines(review)
	local texts = {}
	for _, line in review.Lines do
		table.insert(texts, `{line.Kind}: {line.Text}`)
	end
	for _, change in review.Changes do
		if change.Note then
			table.insert(texts, `{change.Path}: {change.Note}`)
		end
	end
	for _, problem in review.Problems do
		table.insert(texts, `problem {problem.Path}: {problem.Text}`)
	end
	return `[{table.concat(texts, " | ")}]`
end

--- Whether a review asks for more than a look at the values.
function SettingsServer.isPointedOut(review)
	for _, change in review.Changes do
		if change.Note then
			return true
		end
	end
	return review.NeedsConfirm
end

function SettingsServer.toRole(config, id)
	for _, role in config.Roles do
		if role.Id == id then
			return role
		end
	end
	error(`There is no role {id}`)
end

--- What is saved, as another version or a server with another Config.luau could have left it. all has values by path,
--- places the same by the ID of the place, and more replaces parts of the document.
function SettingsServer.document(all, places, more)
	local function level(values)
		local entries = {}
		for path, value in values do
			entries[path] = { V = value, R = 1, At = 1, By = 1 }
		end
		return entries
	end
	local document = { Version = 1, Rev = 1, Last = "elsewhere-1", All = level(all), Places = {}, Past = {} }
	for place, values in places or {} do
		document.Places[place] = level(values)
	end
	for name, value in more or {} do
		document[name] = value
	end
	return document
end

--- Data stores for Harness.new with a document in them.
function SettingsServer.stores(document)
	return {
		["Keystone_v1/global"] = {
			settings = {
				value = document,
				version = 1,
				created = 0,
				updated = 0,
				userIds = {},
				metadata = {},
			},
		},
	}
end

return SettingsServer
