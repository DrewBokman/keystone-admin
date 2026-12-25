--!nocheck
-- DataStoreService, MemoryStoreService, MessagingService and HttpService.
local serde = require("@lune/serde")

local Context = require("../Context")
local Datatypes = require("../Datatypes")
local Instances = require("../Instances")
local Serializer = require("../Serializer")
local Servers = require("./Servers")
local Signal = require("../Signal")
local World = require("../World")

local Enum = Datatypes.Enum
local throw = Context.throw
local read = Instances.read

----------------------------------------------------------------------------------------- DataStores

local KEY_LIMIT = 50
local VALUE_LIMIT = 4194304

--- Waits like a real request and fails when the test asked for it.
local function request(world, name)
	if world.options.isStudio and world.options.studioApiAccess == false then
		throw("403: Cannot write to DataStore from studio if API access is not enabled. API, Key: ")
	end
	world.dataStoreRequests += 1
	world:async(`DataStore.{name}`)
	if world.failDataStores then
		throw(
			if type(world.failDataStores) == "string"
				then world.failDataStores
				else "502: API Services rejected request with error. HTTP 500 (Internal Server Error)"
		)
	end
end

local function checkKey(key)
	if key == "" then
		throw("101: Key name can't be empty.")
	elseif #key > KEY_LIMIT then
		throw(`102: Key name exceeds the {KEY_LIMIT} character limit.`)
	end
end

local function encode(value)
	if value == nil then
		throw("104: Cannot store nil in data store.")
	end
	local copy = Serializer.store(value)
	local problem = Serializer.checkPlain(copy)
	if problem then
		throw(
			`104: Cannot store {problem} in data store. Data stores can only accept valid UTF-8 characters.`
		)
	elseif Serializer.size(copy) > VALUE_LIMIT then
		throw("105: Serialized value exceeds 4 MB limit.")
	end
	return copy
end

local function checkOrdered(record, value)
	if record.ordered and (type(value) ~= "number" or value ~= math.floor(value)) then
		local kind = if type(value) == "number" then "double" else type(value)
		throw(`103: {kind} is not allowed in ordered data stores.`)
	end
end

local function checkUserIds(userIds)
	for _, id in userIds or {} do
		if type(id) ~= "number" then
			throw("513: User ID array must contain only numbers")
		end
	end
end

local keyInfo

--- The table behind a store. It only holds plain values, so worlds can share it.
local function entriesOf(record)
	local stores = record.world.datastores
	stores[record.storeId] = stores[record.storeId] or {}
	return stores[record.storeId]
end

local function write(record, key, value, userIds, metadata)
	local world = record.world
	local entries = entriesOf(record)
	local old = entries[key]
	local now = math.floor((world.epoch + world.scheduler.now) * 1000)
	entries[key] = {
		value = value,
		version = (if old then old.version else 0) + 1,
		created = if old then old.created else now,
		updated = now,
		userIds = userIds or if old then old.userIds else {},
		metadata = metadata or if old then old.metadata else {},
	}
	record.cache = record.cache or {}
	record.cache[key] = { entry = entries[key], at = world.scheduler.now }
	return entries[key]
end

function keyInfo(world, entry)
	local record = Instances.create(world, "DataStoreKeyInfo")
	record.props.CreatedTime = entry.created
	record.props.UpdatedTime = entry.updated
	record.props.Version = string.format("%016X", entry.version)
	record.entry = entry
	return record.proxy
end
Instances.define("methods", "DataStoreKeyInfo", {
	GetUserIds = function(record)
		return table.clone(record.entry.userIds)
	end,
	GetMetadata = function(record)
		return Serializer.store(record.entry.metadata)
	end,
})

--- How long GetAsync returns the same answer to this server, unless told not to.
local CACHE_SECONDS = 4

local function get(record, world, key, options)
	checkKey(key)
	record.cache = record.cache or {}
	local cached = record.cache[key]
	local usesCache = options == nil or read(Instances.record(options), "UseCache")
	if not usesCache or not cached or world.scheduler.now - cached.at >= CACHE_SECONDS then
		request(world, "GetAsync")
		cached = { entry = entriesOf(record)[key], at = world.scheduler.now }
		record.cache[key] = cached
	end
	local entry = cached.entry
	local late = world.slowReads[key]
	if late then
		world.slowReads[key] = nil
		world.scheduler:wait(late)
	end
	if not entry then
		return nil, nil
	end
	return Serializer.store(entry.value), keyInfo(world, entry)
end

local function set(record, world, key, value, userIds, options)
	checkKey(key)
	checkUserIds(userIds)
	local copy = encode(value)
	checkOrdered(record, copy)
	request(world, "SetAsync")
	local metadata = options and Instances.record(options).metadata
	return string.format("%016X", write(record, key, copy, userIds, metadata).version)
end

local function update(record, world, key, transform)
	checkKey(key)
	request(world, "UpdateAsync")
	local entry = entriesOf(record)[key]
	local old = if entry then Serializer.store(entry.value) else nil
	-- Other servers writing at the same time make the engine run the transform again.
	for _ = 1, world.updateConflicts do
		transform(Serializer.store(old), if entry then keyInfo(world, entry) else nil)
	end
	local rival = world.rivalSaves[key]
	if rival ~= nil then
		world.rivalSaves[key] = nil
		transform(Serializer.store(old), if entry then keyInfo(world, entry) else nil)
		entry = write(record, key, encode(rival), {}, {})
		old = Serializer.store(entry.value)
	end
	local value, userIds, metadata =
		world.scheduler:callback(transform, old, if entry then keyInfo(world, entry) else nil)
	if value == nil then
		return nil, nil
	end
	checkUserIds(userIds)
	local copy = encode(value)
	checkOrdered(record, copy)
	local saved = write(record, key, copy, userIds or {}, metadata or {})
	if (world.lostAnswers[key] or 0) > 0 then
		world.lostAnswers[key] -= 1
		throw("504: Request timed out.")
	end
	local late = world.slowAnswers[key]
	if late then
		world.slowAnswers[key] = nil
		world.scheduler:wait(late)
	end
	return Serializer.store(copy), keyInfo(world, saved)
end

Instances.define("methods", "GlobalDataStore", {
	GetAsync = get,
	SetAsync = set,
	UpdateAsync = update,
	IncrementAsync = function(record, world, key, delta, userIds)
		checkKey(key)
		request(world, "IncrementAsync")
		local entry = entriesOf(record)[key]
		local old = if entry then entry.value else 0
		if type(old) ~= "number" then
			throw("106: Value is not an integer.")
		end
		return write(record, key, old + (delta or 1), userIds).value
	end,
	RemoveAsync = function(record, world, key)
		checkKey(key)
		request(world, "RemoveAsync")
		local entries = entriesOf(record)
		local entry = entries[key]
		entries[key] = nil
		record.cache = record.cache or {}
		record.cache[key] = { at = world.scheduler.now }
		if entry then
			return Serializer.store(entry.value), keyInfo(world, entry)
		end
		return nil, nil
	end,
})
Instances.define("methods", "DataStore", {
	ListKeysAsync = function(record, world, prefix, pageSize)
		request(world, "ListKeysAsync")
		local keys = {}
		for key in entriesOf(record) do
			if key:sub(1, #(prefix or "")) == (prefix or "") then
				table.insert(keys, key)
			end
		end
		table.sort(keys)
		for index, key in keys do
			local item = Instances.create(world, "DataStoreKey")
			item.props.KeyName = key
			keys[index] = item.proxy
		end
		return world:pages("DataStoreKeyPages", keys, if pageSize and pageSize > 0 then pageSize else 50)
	end,
})
Instances.define("methods", "OrderedDataStore", {
	GetSortedAsync = function(record, world, ascending, pageSize, low, high)
		if pageSize < 1 or pageSize > 100 then
			throw("108: Page size must be within a predefined range [1-100]")
		end
		request(world, "GetSortedAsync")
		local list = {}
		for key, entry in entriesOf(record) do
			if (not low or entry.value >= low) and (not high or entry.value <= high) then
				table.insert(list, { key = key, value = entry.value })
			end
		end
		table.sort(list, function(a, b)
			if a.value == b.value then
				return a.key < b.key
			end
			return (a.value < b.value) == ascending
		end)
		return world:pages("DataStorePages", list, pageSize)
	end,
})
Instances.define("methods", "DataStoreSetOptions", {
	SetMetadata = function(record, _, metadata)
		record.metadata = Serializer.store(metadata)
	end,
	GetMetadata = function(record)
		return record.metadata or {}
	end,
})

local function getStore(className, prefix)
	return function(_, world, name, scope)
		if not Instances.isServerView(Context.side) then
			throw("DataStore can't be accessed from client")
		elseif world.gameRecord.props.GameId == 0 then
			throw("You must publish this place to the web to access DataStore.")
		elseif name == "" then
			throw("DataStore name can't be empty string.")
		elseif name and #name > KEY_LIMIT then
			throw("DataStore name is too long.")
		end
		local id = `{prefix}{name or ""}/{scope or "global"}`
		local record = world.storeRecords[id]
		if not record then
			record = Instances.create(world, className)
			record.props.Name = name or "GlobalDataStore"
			record.storeId = id
			record.ordered = className == "OrderedDataStore"
			world.storeRecords[id] = record
		end
		return record.proxy
	end
end
Instances.define("methods", "DataStoreService", {
	GetDataStore = getStore("DataStore", ""),
	GetOrderedDataStore = getStore("OrderedDataStore", "ordered:"),
	GetGlobalDataStore = getStore("DataStore", "legacy:"),
	GetRequestBudgetForRequestType = function(_, world)
		return world.requestBudget
	end,
})

------------------------------------------------------------------------------------ MessagingService

local MESSAGE_LIMIT = 1024

Instances.define("methods", "MessagingService", {
	PublishAsync = function(_, world, topic, message)
		if not Instances.isServerView(Context.side) then
			throw("MessagingService: PublishAsync can only be called from the server")
		elseif #topic == 0 or #topic > 80 then
			throw("Invalid topic. Topic must be a string of 1 to 80 characters.")
		end
		local copy = Serializer.store(message, "message")
		if Serializer.size(copy) > MESSAGE_LIMIT then
			throw("Unable to publish: message is larger than the 1kB limit.")
		end
		world:async("MessagingService.PublishAsync")
		local now = world.scheduler.now
		while world.published[1] and now - world.published[1] >= 60 do
			table.remove(world.published, 1)
		end
		if #world.published >= 600 + 240 * #world.players then
			throw("MessagingService: Request rejected: too many messages were sent by this server.")
		end
		table.insert(world.published, now)
		for _, subscriber in table.clone(world.bus[topic] or {}) do
			if subscriber.connected() then
				local target = subscriber.world
				local loses = target.loseMessages
				if target.isClosed or loses == true or (loses and loses(topic, copy)) then
					-- Delivery is best effort.
					continue
				end
				target.scheduler:delay(subscriber.side, target.latency, function()
					if subscriber.connected() then
						subscriber.handler({
							Data = Serializer.store(copy),
							Sent = world.epoch + world.scheduler.now,
						})
					end
				end)
			end
		end
	end,
	SubscribeAsync = function(_, world, topic, handler)
		if not Instances.isServerView(Context.side) then
			throw("MessagingService: SubscribeAsync can only be called from the server")
		elseif #topic == 0 or #topic > 80 then
			throw("Invalid topic. Topic must be a string of 1 to 80 characters.")
		end
		world:async("MessagingService.SubscribeAsync")
		-- A real connection object, so that Disconnect and Connected work.
		local signal = Signal.new(world, `MessagingService {topic}`)
		local connection = signal.proxy:Connect(handler)
		world.bus[topic] = world.bus[topic] or {}
		table.insert(world.bus[topic], {
			world = world,
			side = Context.side,
			handler = handler,
			connected = function()
				return connection.Connected
			end,
		})
		if world.lostSubscriptions > 0 then
			world.lostSubscriptions -= 1
			throw("504: Request timed out.")
		end
		return connection
	end,
})

---------------------------------------------------------------------------------- MemoryStoreService

local KEY_CHARACTERS = 128
local MEMORY_VALUE_LIMIT = 32 * 1024
--- 45 days in seconds.
local LONGEST_EXPIRATION = 3888000

local function memoryStore(className, prefix)
	return function(_, world, name)
		if not Instances.isServerView(Context.side) then
			throw("MemoryStoreService can only be used from the server")
		end
		local id = prefix .. name
		world.memory[id] = world.memory[id] or {}
		local record = Instances.create(world, className)
		record.props.Name = name
		record.entries = world.memory[id]
		return record.proxy
	end
end
Instances.define("methods", "MemoryStoreService", {
	GetHashMap = memoryStore("MemoryStoreHashMap", "map:"),
	GetSortedMap = memoryStore("MemoryStoreSortedMap", "sorted:"),
	GetQueue = memoryStore("MemoryStoreQueue", "queue:"),
})

--- Waits like a real request, and counts what it costs.
local function memoryRequest(record, world, name, units)
	if world.options.isStudio and world.gameRecord.props.GameId == 0 then
		throw("MemoryStore: the place has to be published.")
	end
	world:async(`MemoryStore.{name}`)
	if not world.experience:spend(units, world.epoch + world.scheduler.now) then
		throw("RequestThrottled: Recent MemoryStores requests hit one or more limits.")
	end
end

local function live(record, key)
	local entry = record.entries[key]
	if entry and entry.expires <= record.world.epoch + record.world.scheduler.now then
		record.entries[key] = nil
		return nil
	end
	return entry
end

local function putMemory(record, key, value, expiration, sortKey)
	local world = record.world
	if type(key) ~= "string" or #key == 0 or #key > KEY_CHARACTERS then
		throw("InvalidRequest: The key must be a string of 1 to 128 characters.")
	elseif type(expiration) ~= "number" or not (expiration >= 0 and expiration <= LONGEST_EXPIRATION) then
		throw("InvalidRequest: The expiration time must be between 0 and 3888000 seconds.")
	elseif value == nil then
		throw("InvalidRequest: The value can't be nil.")
	elseif sortKey ~= nil and type(sortKey) ~= "number" and type(sortKey) ~= "string" then
		throw("InvalidRequest: The sort key must be a number or a string.")
	elseif type(sortKey) == "string" and #sortKey > KEY_CHARACTERS then
		throw("InvalidRequest: The sort key is too long.")
	end
	local copy = encode(value)
	local size = Servers.weigh(copy)
	if size > MEMORY_VALUE_LIMIT then
		throw("ItemValueSizeTooLarge: The value size exceeds the limit of 32 KB.")
	end
	local old = live(record, key)
	local grows = size - (if old then Servers.weigh(old.value) else -#key - 8)
	local experience = world.experience
	if grows > 0 and experience:bytes() + grows > experience:memoryLimit() then
		throw("TotalMemoryOverLimit: The experience is over its memory quota.")
	end
	record.entries[key] = {
		value = copy,
		sortKey = sortKey,
		expires = world.epoch + world.scheduler.now + expiration,
	}
end

local mapMethods = {
	GetAsync = function(record, world, key)
		memoryRequest(record, world, "GetAsync", 1)
		local entry = live(record, key)
		if entry then
			return Serializer.store(entry.value), entry.sortKey
		end
		return nil
	end,
	SetAsync = function(record, world, key, value, expiration, sortKey)
		memoryRequest(record, world, "SetAsync", 1)
		putMemory(record, key, value, expiration, sortKey)
		return true
	end,
	RemoveAsync = function(record, world, key)
		memoryRequest(record, world, "RemoveAsync", 1)
		record.entries[key] = nil
	end,
	UpdateAsync = function(record, world, key, transform, expiration)
		memoryRequest(record, world, "UpdateAsync", 2)
		local entry = live(record, key)
		local old = if entry then Serializer.store(entry.value) else nil
		-- Other servers writing at the same time make the engine run the transform again.
		for _ = 1, world.updateConflicts do
			world.scheduler:callback(transform, Serializer.store(old), entry and entry.sortKey)
		end
		local value, sortKey = world.scheduler:callback(transform, old, entry and entry.sortKey)
		if value == nil then
			return nil
		end
		putMemory(record, key, value, expiration, sortKey)
		return Serializer.store(value), sortKey
	end,
}

--- Whether an item comes before another in ascending order: numbers, then texts, then those without a sort key, and
--- by their key when that is the same.
local function rank(sortKey)
	return if type(sortKey) == "number" then 1 elseif type(sortKey) == "string" then 2 else 3
end
local function isBefore(sortKey, key, otherSortKey, otherKey)
	local first, second = rank(sortKey), rank(otherSortKey)
	if first ~= second then
		return first < second
	elseif first ~= 3 and sortKey ~= otherSortKey then
		return sortKey < otherSortKey
	end
	return key ~= nil and otherKey ~= nil and key < otherKey
end

Instances.define("methods", "MemoryStoreHashMap", mapMethods)
Instances.define("methods", "MemoryStoreSortedMap", mapMethods)
Instances.define("methods", "MemoryStoreSortedMap", {
	GetSizeAsync = function(record, world)
		memoryRequest(record, world, "GetSizeAsync", 1)
		local count = 0
		for key in table.clone(record.entries) do
			count += if live(record, key) then 1 else 0
		end
		return count
	end,
	--- Bounds are { key = string?, sortKey = (number | string)? }, and what is at one of them isn't returned.
	GetRangeAsync = function(record, world, direction, count, lower, upper)
		if type(count) ~= "number" or count < 1 or count > 200 then
			throw("InvalidRequest: The count must be between 1 and 200.")
		end
		local list = {}
		for key in table.clone(record.entries) do
			local entry = live(record, key)
			if
				entry
				and (not lower or isBefore(lower.sortKey, lower.key, entry.sortKey, key))
				and (not upper or isBefore(entry.sortKey, key, upper.sortKey, upper.key))
			then
				table.insert(
					list,
					{ key = key, value = Serializer.store(entry.value), sortKey = entry.sortKey }
				)
			end
		end
		local ascending = direction == Enum.SortDirection.Ascending
		table.sort(list, function(a, b)
			return if ascending
				then isBefore(a.sortKey, a.key, b.sortKey, b.key)
				else isBefore(b.sortKey, b.key, a.sortKey, a.key)
		end)
		local found = table.move(list, 1, math.min(#list, count), 1, {})
		memoryRequest(record, world, "GetRangeAsync", math.max(1, #found))
		return found
	end,
})

-------------------------------------------------------------------------------------------- HttpService

local function httpRequest(world, request)
	if not world.options.httpEnabled and world.options.httpEnabled ~= nil then
		throw("Http requests are not enabled. Enable via game settings")
	end
	if not Instances.isServerView(Context.side) then
		throw("Http requests can only be executed by game server")
	elseif not tostring(request.Url):match("^https?://") then
		throw(`{request.Url}: Trust check failed`)
	elseif request.Url:match("^https?://[%w%.]*roblox%.com") then
		throw("HttpService is not allowed to access ROBLOX resources")
	end
	table.insert(world.http, request)
	world:async("HttpService")
	-- Tests answer requests with world.httpHandler = function(request) return { StatusCode, Body, Headers } end.
	local response = if world.httpHandler then world.httpHandler(request) else nil
	response = response or { StatusCode = 200, Body = "" }
	response.StatusCode = response.StatusCode or 200
	response.StatusMessage = response.StatusMessage or if response.StatusCode < 400 then "OK" else "Error"
	response.Success = response.StatusCode >= 200 and response.StatusCode < 300
	response.Headers = response.Headers or {}
	response.Body = response.Body or ""
	return response
end

local function bodyOf(response)
	if not response.Success then
		throw(`HTTP {response.StatusCode} ({response.StatusMessage})`)
	end
	return response.Body
end

--- Stands for an empty table, which the engine writes as an empty list wherever it is.
local EMPTY = "\1empty"

--- JSON does not know most Roblox types; the engine writes null for them.
local function toJson(value)
	local kind = Datatypes.typeof(value)
	if kind == "number" and (value ~= value or math.abs(value) == math.huge) then
		return nil
	elseif kind == "table" then
		if next(value) == nil then
			return EMPTY
		end
		local result = {}
		if #value > 0 then
			for index = 1, #value do
				result[index] = toJson(value[index])
			end
		else
			for key, entry in value do
				result[tostring(key)] = toJson(entry)
			end
		end
		return result
	elseif kind == "string" or kind == "number" or kind == "boolean" then
		return value
	end
	return nil
end

Instances.define("methods", "HttpService", {
	GenerateGUID = function(_, world, wrap)
		local id = world:guid():upper()
		return if wrap == false then id else "{" .. id .. "}"
	end,
	JSONEncode = function(_, _, value)
		local plain = toJson(value)
		if plain == nil then
			return "null"
		end
		return (string.gsub(serde.encode("json", plain), '"\\u0001empty"', "[]"))
	end,
	JSONDecode = function(_, _, text)
		local ok, result = pcall(serde.decode, "json", text)
		if not ok then
			throw("Can't parse JSON")
		end
		return result
	end,
	GetSecret = function(_, world, key)
		local content = (world.options.secrets or {})[key]
		if not content then
			throw("Can't find secret with given key")
		end
		return Datatypes.secret(key, content)
	end,
	UrlEncode = function(_, _, text)
		return (
			text:gsub("[^%w]", function(character)
				return string.format("%%%02X", character:byte())
			end)
		)
	end,
	GetAsync = function(_, world, url, _, headers)
		return bodyOf(httpRequest(world, { Url = url, Method = "GET", Headers = headers or {} }))
	end,
	PostAsync = function(_, world, url, data, contentType, _, headers)
		return bodyOf(httpRequest(world, {
			Url = url,
			Method = "POST",
			Body = data,
			ContentType = if contentType then contentType.Name else "ApplicationJson",
			Headers = headers or {},
		}))
	end,
	RequestAsync = function(_, world, options)
		-- Secrets are only opened here, on their way out.
		local url = Datatypes.unseal(options.Url) or options.Url
		if type(url) ~= "string" then
			throw("RequestAsync: Url must be a string")
		end
		return httpRequest(world, {
			Url = url,
			Method = options.Method or "GET",
			Headers = options.Headers or {},
			Body = options.Body,
		})
	end,
})

World.extend({
	setup = function(world)
		local options = world.options
		-- storeId -> key -> entry. Pass one world's datastores to another to test persistence.
		world.datastores = options.datastores or {}
		world.storeRecords = {}
		world.dataStoreRequests = 0
		world.requestBudget = 100
		-- Set to true, or to an error message, to make every DataStore call fail.
		world.failDataStores = false
		-- How often UpdateAsync reruns its transform, as it does when servers collide.
		world.updateConflicts = 0
		-- By key, how many of the next UpdateAsync calls save and raise an error all the same.
		world.lostAnswers = {}
		-- By key, what another server saves while the next UpdateAsync is at it, so that its transform runs again.
		world.rivalSaves = {}
		-- By key, how many seconds late the next GetAsync answers, with what was there when it was asked.
		world.slowReads = {}
		-- By key, how many seconds late the next UpdateAsync answers that saves something. What it saved is there at once.
		world.slowAnswers = {}
		-- How many of the next SubscribeAsync calls work and raise an error all the same.
		world.lostSubscriptions = 0
		-- topic -> subscribers. Shared by the servers of one experience.
		world.bus = world.bus or options.bus or {}
		world.memory = world.memory or options.memory or {}
		-- Requests sent through HttpService.
		world.http = {}
		world:serviceRecord("HttpService").props.HttpEnabled = options.httpEnabled ~= false
	end,
})

return nil
