--!strict
--[[
	Lets Dex see instances that aren't replicated.
	Clients can't receive those, so they get an id and send back { DexRef = id }.
	Check that the player is authorized before calling any of this.
]]

local Guard = require(script.Parent.Guard)

local CHILD_LIMIT = 5000
local SEARCH_LIMIT = 500
local SEARCH_CHUNK = 5000
local SEARCH_DELAY = 0.1 -- Searches that follow each other within this many seconds replace the earlier ones
local SEARCH_SIZE_LIMIT = 20000 -- Results with all their ancestors, for trees that are very deep
local INSPECT_LIMIT = 50
local PROPERTY_LIMIT = 400
local NAME_LIMIT = 200 -- Children watched for renames and Enabled changes, per instance
local WATCH_LIMIT = 500
local IDLE_TIME = 15 -- Stop watching after this many seconds without a request

--- All that can be read from Keystone's own folder, so that nothing from Config leaks out.
local PRIVATE_PROPERTIES = { Name = true, ClassName = true, Parent = true, Archivable = true }

--- What the client was last sent of a watched instance's children: how each looks by its id, and how many.
type Sent = { Children: { [number]: string }, Count: number }

type Session = {
	--- Ids by instance, and the other way round.
	Ids: { [Instance]: number },
	Instances: { [number]: Instance },
	--- Functions that stop watching, by id.
	Watched: { [number]: () -> () },
	WatchCount: number,
	--- Ids whose children changed since the client last asked.
	Dirty: { [number]: boolean },
	--- What the client knows, by the id of the parent. Only differences from it are sent.
	Sent: { [number]: Sent },
	--- When the client last asked for anything, from os.clock.
	LastRequest: number,
	--- Number of the latest search. Older ones stop.
	Search: number,
}

type Description = { any }

local ServerContext = {}

--- Finds an instance that code run from Dex has printed, from the number in its link. Set by what runs code.
ServerContext.findPrinted = nil :: ((token: any) -> Instance?)?

local sessions: { [Player]: Session } = {}
local nextId = 1 -- Never reused, old ids could point to the wrong instance

local function getSession(player: Player): Session
	local session = sessions[player]
	if not session then
		session = {
			Ids = {},
			Instances = {},
			Watched = {},
			WatchCount = 0,
			Dirty = {},
			Sent = {},
			LastRequest = os.clock(),
			Search = 0,
		}
		sessions[player] = session
	end
	return session
end

local function getId(session: Session, instance: Instance): number
	local id = session.Ids[instance]
	if not id then
		id = nextId
		nextId += 1
		session.Ids[instance] = id
		session.Instances[id] = instance
	end
	return id
end

local function isInGame(instance: Instance): boolean
	return instance == game or instance:IsDescendantOf(game)
end

--- The instance with an id, if there is one and it's still in the game.
local function findInstance(session: Session, id: unknown): Instance?
	local instance = if type(id) == "number" then session.Instances[id] else nil
	return if instance and isInGame(instance) then instance else nil
end

local function getInstance(session: Session, id: unknown): Instance
	return findInstance(session, id) or Guard.Refuse("This instance doesn't exist anymore.")
end

-- { id, name, class name, has children, parent id, is enabled, the instance itself if the client has it }
local function describe(session: Session, instance: Instance): Description
	local name, parent = instance.Name, instance.Parent -- Errors if we can't access it
	-- Whether Keystone's own scripts are on is nobody's business, like everything else about them
	local isDisabled = instance:IsA("BaseScript")
		and not (instance :: BaseScript).Enabled
		and not Guard.IsPrivate(instance)
	return {
		getId(session, instance),
		name,
		instance.ClassName,
		instance:FindFirstChildWhichIsA("Instance") ~= nil,
		if parent then getId(session, parent) else 0,
		not isDisabled,
		instance,
	} :: Description
end

-- Describes the instance and its ancestors, outermost first
local function describeChain(session: Session, instance: Instance): { Description }
	local ancestors: { Instance } = {}
	local current: Instance? = instance
	while current and current ~= game do
		table.insert(ancestors, current)
		current = current.Parent
	end
	local chain: { Description } = {}
	for index = #ancestors, 1, -1 do
		table.insert(chain, describe(session, ancestors[index]))
	end
	return chain
end

--- What a row shows of an instance: name, class name, whether it has children, and whether it's enabled.
local function getSignature(description: Description): string
	return `{description[2]}\0{description[3]}\0{description[4]}\0{description[6]}`
end

--- Remembers which children of a watched instance the client is about to be sent.
local function remember(session: Session, id: number, children: { Description }, count: number)
	local signatures: { [number]: string } = {}
	for _, description in children do
		signatures[description[1]] = getSignature(description)
	end
	session.Sent[id] = { Children = signatures, Count = count }
end

--- What changed in the children of a watched instance since they were last sent. Added has new children and
--- those whose row looks different, Removed the ids of those that are gone. Nil if nothing shows.
local function getDifferences(
	session: Session,
	id: number,
	children: { Description },
	count: number
): { [string]: any }?
	local before = session.Sent[id]
	remember(session, id, children, count)
	if not before then
		return { Id = id, Children = children, Count = count }
	end
	local now = session.Sent[id].Children
	local added: { Description }, removed: { number } = {}, {}
	for _, description in children do
		if before.Children[description[1]] ~= now[description[1]] then
			table.insert(added, description)
		end
	end
	for childId in before.Children do
		if now[childId] == nil then
			table.insert(removed, childId)
		end
	end
	if #added == 0 and #removed == 0 and count == before.Count then
		return nil
	end
	return { Id = id, Added = added, Removed = removed, Count = count }
end

local function unwatch(session: Session, id: number)
	local disconnect = session.Watched[id]
	if disconnect then
		session.Watched[id] = nil
		session.Dirty[id] = nil
		session.Sent[id] = nil
		session.WatchCount -= 1
		disconnect()
	end
end

local function watch(session: Session, id: number, instance: Instance)
	if session.Watched[id] or session.WatchCount >= WATCH_LIMIT then
		return
	end
	local function changed()
		session.Dirty[id] = true
	end
	local names: { [Instance]: { RBXScriptConnection } } = {}
	local count = 0
	local function watchName(child: Instance)
		if count < NAME_LIMIT and not names[child] then
			count += 1
			local hadChildren = child:FindFirstChildWhichIsA("Instance") ~= nil
			local function checkChildren()
				local hasChildren = child:FindFirstChildWhichIsA("Instance") ~= nil
				if hasChildren ~= hadChildren then
					hadChildren = hasChildren
					changed()
				end
			end
			local connections = {
				child:GetPropertyChangedSignal("Name"):Connect(changed),
				child.ChildAdded:Connect(checkChildren),
				child.ChildRemoved:Connect(checkChildren),
			}
			-- Scripts that are off look different
			if child:IsA("BaseScript") then
				table.insert(connections, child:GetPropertyChangedSignal("Enabled"):Connect(changed))
			end
			names[child] = connections
		end
	end
	local added = instance.ChildAdded:Connect(function(child)
		pcall(watchName, child)
		changed()
	end)
	local removed = instance.ChildRemoved:Connect(function(child)
		if names[child] then
			for _, connection in names[child] do
				connection:Disconnect()
			end
			names[child] = nil
			count -= 1
		end
		changed()
	end)
	for _, child in instance:GetChildren() do
		pcall(watchName, child)
	end
	session.WatchCount += 1
	session.Watched[id] = function()
		added:Disconnect()
		removed:Disconnect()
		for _, connections in names do
			for _, connection in connections do
				connection:Disconnect()
			end
		end
	end
end

local function describeChildren(session: Session, instance: Instance): ({ Description }, number)
	local children, described = instance:GetChildren(), {} :: { Description }
	for index = 1, math.min(#children, CHILD_LIMIT) do
		local ok, description = pcall(describe, session, children[index])
		if ok then
			table.insert(described, description)
		end
	end
	return described, #children
end

-- Clears removed instances so they can be garbage collected
local function sweep(session: Session)
	for id, instance in table.clone(session.Instances) do
		local ok, isPresent = pcall(isInGame, instance)
		if not ok or not isPresent then
			unwatch(session, id)
			session.Instances[id] = nil
			session.Ids[instance] = nil
		end
	end
end

--- Forgets everything about a player's server view. Their ids stop working.
function ServerContext.remove(player: Player)
	local session = sessions[player]
	if session then
		for id in table.clone(session.Watched) do
			unwatch(session, id)
		end
		session.Search += 1 -- Stops the one that is running
		sessions[player] = nil
	end
end

--- Has every client that shows an instance's row get it again with its next request for changes. For changes
--- made through Dex, since only the first NAME_LIMIT children are watched for how they look.
function ServerContext.changed(instance: Instance)
	local parent = instance.Parent
	if not parent then
		return
	end
	for _, session in sessions do
		local id = session.Ids[parent]
		if id and session.Watched[id] then
			session.Dirty[id] = true
		end
	end
end

--- Turns { DexRef } args into instances. Returns true if there were any.
function ServerContext.decode(player: Player, args: { [any]: any }): boolean
	local found = false
	for index, value in args do
		if type(value) == "table" and value.DexRef ~= nil then
			args[index] = getInstance(getSession(player), value.DexRef)
			found = true
		end
	end
	return found
end

--- Opposite of decode, for results
function ServerContext.encode(player: Player, result: any): any
	local session = getSession(player)
	if typeof(result) == "Instance" then
		return { DexChain = describeChain(session, result) }
	elseif type(result) == "table" then
		local encoded: { [any]: any } = {}
		for index, value in result do
			encoded[index] = if typeof(value) == "Instance"
				then { DexChain = describeChain(session, value) }
				else value
		end
		return encoded
	end
	return result
end

local Requests: { [string]: (session: Session, ...any) -> any } = {}

-- Describes the children of an instance and watches them, if asked to
function Requests.children(session: Session, id: any, shouldWatch: any)
	local instance = getInstance(session, id)
	if shouldWatch then
		watch(session, id, instance)
		session.Dirty[id] = nil
	end
	local children, count = describeChildren(session, instance)
	if session.Watched[id] then
		remember(session, id, children, count)
	end
	return { Children = children, Count = count }
end

function Requests.unwatch(session: Session, id: any)
	if type(id) == "number" then
		unwatch(session, id)
	end
	return true
end

-- The children of watched instances that changed, as differences from what was sent before.
-- The game's id lets the client check that its session still exists.
function Requests.changes(session: Session)
	local changes = {}
	local dirty = session.Dirty
	session.Dirty = {}
	for id in dirty do
		local instance = findInstance(session, id)
		if instance then
			local children, count = describeChildren(session, instance)
			local change = getDifferences(session, id, children, count)
			if change then
				table.insert(changes, change)
			end
		end
	end
	return { Root = getId(session, game), Changes = changes }
end

function Requests.root(session: Session)
	return getId(session, game)
end

-- For selecting a client instance in the server view
function Requests.locate(session: Session, instance: any)
	local target = if typeof(instance) == "Instance" then instance :: Instance else nil
	if not target or not target:IsDescendantOf(game) then
		Guard.Refuse("This instance isn't on the server.")
	end
	return describeChain(session, target :: Instance)
end

--- An instance that code run from Dex printed, by the number in its link.
function Requests.locatePrinted(session: Session, token: any)
	local find = ServerContext.findPrinted
	local instance = if find then find(token) else nil
	if not instance or not instance:IsDescendantOf(game) then
		Guard.Refuse("This instance isn't in the game anymore.")
	end
	return describeChain(session, instance :: Instance)
end

function Requests.describe(session: Session, id: any)
	return describeChain(session, getInstance(session, id))
end

-- Finds instances whose name contains the query, ignoring case. Returns { Results, Truncated }: the chains
-- of the first ones, and whether there may be more. Nil if a newer search started.
function Requests.search(session: Session, query: any)
	if type(query) ~= "string" or #query == 0 or #query > 200 then
		Guard.Refuse("Search for something between 1 and 200 characters long.")
	end
	query = string.lower(query)
	session.Search += 1
	local search = session.Search
	-- Of several searches sent at once, only the last one goes through the game
	task.wait(SEARCH_DELAY)
	if session.Search ~= search then
		return nil
	end
	local results, size, isTruncated = {}, 0, false
	for index, instance in game:GetDescendants() do
		if index % SEARCH_CHUNK == 0 then
			task.wait()
			if session.Search ~= search then
				return nil
			end
		end
		local ok, name = pcall(function()
			return string.lower(instance.Name)
		end)
		if ok and string.find(name, query, 1, true) and instance:IsDescendantOf(game) then
			if #results >= SEARCH_LIMIT or size >= SEARCH_SIZE_LIMIT then
				isTruncated = true
				break
			end
			local described, chain = pcall(describeChain, session, instance)
			if described then
				table.insert(results, chain)
				size += #chain
			end
		end
	end
	return { Results = results, Truncated = isTruncated }
end

-- names: properties to read, by class name
function Requests.inspect(session: Session, ids: any, names: any)
	if type(ids) ~= "table" or type(names) ~= "table" then
		Guard.Refuse("Invalid request.")
	end
	local results = {}
	for index = 1, math.min(#ids, INSPECT_LIMIT) do
		local instance = findInstance(session, ids[index])
		local properties = if instance then names[instance.ClassName] else nil
		-- Left out if it's gone, the client checks for that
		if not instance or type(properties) ~= "table" then
			continue
		end
		local isPrivate = Guard.IsPrivate(instance)
		local values: { [string]: any } = {}
		local failed: { string } = {}
		for position = 1, math.min(#properties, PROPERTY_LIMIT) do
			local name = properties[position]
			if type(name) ~= "string" then
				continue
			elseif isPrivate and not PRIVATE_PROPERTIES[name] then
				table.insert(failed, name)
				continue
			end
			local ok, value = pcall(function()
				return (instance :: any)[name]
			end)
			if not ok or type(value) == "function" or typeof(value) == "RBXScriptSignal" then
				table.insert(failed, name)
			elseif typeof(value) == "Instance" then
				local described, chain = pcall(describeChain, session, value)
				values[name] = if described and #chain > 0 then { DexChain = chain } else nil
			else
				values[name] = value
			end
		end
		table.insert(results, {
			Id = ids[index],
			Chain = describeChain(session, instance),
			Values = values,
			Failed = failed,
			Attributes = if isPrivate then {} else instance:GetAttributes(),
			Tags = if isPrivate then {} else instance:GetTags(),
		})
	end
	return results
end

--- Answers what the server view asks for, such as "children" or "inspect". Can yield.
function ServerContext.request(player: Player, name: unknown, ...: any): any
	local request = if type(name) == "string" then Requests[name] else nil
	if not request then
		Guard.Refuse("Unknown server context request.")
	end
	local session = getSession(player)
	session.LastRequest = os.clock()
	return (request :: any)(session, ...)
end

task.spawn(function()
	while true do
		task.wait(IDLE_TIME)
		for player, session in table.clone(sessions) do
			if not player.Parent or os.clock() - session.LastRequest > IDLE_TIME then
				ServerContext.remove(player) -- The client restarts if it's still there
			else
				sweep(session)
			end
		end
	end
end)

return ServerContext
