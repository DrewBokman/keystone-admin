--!strict
--[[
	Records calls made to the game's remotes and sends them to the players watching.

	Roblox only lets the server see what clients send it, so this records RemoteEvent and
	UnreliableRemoteEvent calls from clients by itself. Each watcher's own client records what
	the server sends to them. RemoteFunction invokes, and events the server fires, are recorded
	only when the game reports them with Log or WrapInvoke.

	Remotes are only listened to while someone watches. A RemoteEvent that nothing listens to
	queues its calls until something does, so a remote that is listened to here for the first
	time can hand its queue to the spy instead of a script that connects later.

	A call is only written out when a watcher wants it and has room for it this second: room for
	MaxCallsPerSecond calls and MAX_CHARACTERS characters. Watchers can ignore remotes and hide
	other players' calls (see Watch), and those calls don't count against their limit. Each player
	has a small share of their own, so one who calls all the time can't hide the others. Format
	limits the arguments: at most 50 of them, 2000 characters each and 8000 in all.

	Calls of what is Excluded aren't recorded that way. BeginOwn takes those that whoever sends or
	receives them reports, for watchers who asked for them. They have limits of their own, smaller
	than the others (OWN_PART), so they take no room from the game's calls. A watcher's client
	doesn't record these itself.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FLUSH_INTERVAL = 0.1
local QUEUE_LIMIT = 200 -- Per watcher, between flushes
local MAX_IGNORED = 200 -- Remote paths a watcher can ignore
local MAX_PATH = 1000 -- Characters of an ignored remote path
local MAX_ERROR = 2000 -- Characters kept of the error an invoke raised
local MAX_CHARACTERS = 100000 -- Per watcher each second, so large calls can't flood them
-- What part of the limits one player's calls always have room for, even when others used them up. All
-- shares together get as much again as the limits.
local SHARE = 1 / 12
-- What part of the limits there is, on top of them, for calls from BeginOwn
local OWN_PART = 1 / 2
-- Where the ids of those calls start, which is above all others. Each watcher's are counted by themselves, as gaps would
-- tell that somebody else gets to see more.
local OWN_IDS = 2 ^ 40

-- Limits that differ from the usual ones
export type Config = {
	IgnoredNames: { string }?,
	MaxDepth: number?,
	MaxEntries: number?,
	MaxCallsPerSecond: number?,
}

-- What it uses of the RemoteSpy extension's Format module
export type Format = {
	arguments: (args: { any }, count: number, options: any) -> { string },
	types: (args: { any }, count: number) -> { string },
	path: (instance: Instance) -> string,
}

--- See new
export type Options = {
	Config: Config?,
	Format: Format,
	Excluded: ((remote: Instance) -> boolean)?,
	Send: (player: Player, batch: { [string]: any }) -> (),
	CanWatch: ((player: Player) -> boolean)?,
	OnOwnWanted: ((isWanted: boolean) -> ())?,
}

-- A recorded call, as watchers are sent it
export type Call = {
	Id: number,
	Time: number,
	Direction: string, -- "ToServer" or "ToClient"
	Method: string,
	Remote: string, -- Its path
	Name: string,
	ClassName: string,
	Player: string?,
	UserId: number?,
	Arguments: { string },
	Types: { string },
	Omitted: number,
	Error: string?,
	Returned: { string }?,
	ReturnedOmitted: number?,
	Own: boolean?, -- Whether it's from BeginOwn. Then Remote is only a name
}

-- A call for BeginOwn. Each watcher can get to see something else of it
export type OwnCall = {
	Name: string, -- Shown and ignored by
	ClassName: string,
	Direction: string,
	Method: string,
	Player: Player,
	-- Asked for each watcher when the call begins, and again when it ends
	MaySee: (viewer: Player) -> boolean,
	-- What to show of the arguments, as a table.pack result. Nil if Returned gives them
	Arguments: (viewer: Player) -> any,
	-- The same for what was returned, and for the arguments if they could only be told now
	Returned: ((viewer: Player, result: any) -> (any, any))?,
}

-- Calls queued for a watcher, and what's used up of the limits for them
type Lane = {
	Queue: { Call },
	Sent: number,
	Characters: number,
	Window: number,
	-- What each player's calls took of the limits this second
	Shares: { [Player]: { Calls: number, Characters: number } },
}

-- A player who watches: what's queued for them, and their limits and filters
type Watcher = Lane & {
	Dropped: number,
	Ignored: { [string]: boolean },
	OnlyMine: boolean,
	WantsOwn: boolean,
	Own: Lane, -- For calls from BeginOwn
	OwnId: number, -- Of the last of those
}

-- A call described by _begin, and the watchers it's for
type Pending = { Call: Call, Player: Player?, Targets: { [Player]: Watcher } }

local RemoteSpy = {}
RemoteSpy.__index = RemoteSpy

type Data = {
	_config: Config,
	_format: Format,
	_excluded: (remote: Instance) -> boolean,
	_deliver: (player: Player, batch: { [string]: any }) -> (),
	_canWatch: (player: Player) -> boolean,
	_onOwnWanted: (isWanted: boolean) -> (),
	_isOwnWanted: boolean,
	_ignored: { [string]: boolean }, -- Remote names from IgnoredNames
	_watchers: { [Player]: Watcher },
	_connections: { [Instance]: RBXScriptConnection },
	_listeners: { RBXScriptConnection },
	_nextId: number,
	_flush: RBXScriptConnection?,
}
export type RemoteSpy = typeof(setmetatable({} :: Data, RemoteSpy))

--- options: Config (names to ignore and limits), Format (the Format module), Excluded (says which
--- remotes to never record), Send (brings a batch of calls to a watcher), CanWatch, a
--- function(player): boolean checked before each send, and OnOwnWanted, called with whether
--- anyone wants calls from BeginOwn when that changes.
function RemoteSpy.new(options: Options): RemoteSpy
	local config: Config = options.Config or {}
	local self: RemoteSpy = setmetatable(
		{
			_config = config,
			_format = options.Format,
			_excluded = options.Excluded or function()
				return false
			end,
			_deliver = options.Send,
			_canWatch = options.CanWatch or function()
				return true
			end,
			_onOwnWanted = options.OnOwnWanted or function() end,
			_isOwnWanted = false,
			_ignored = {},
			_watchers = {},
			_connections = {},
			_listeners = {},
			_nextId = 1,
			_flush = nil,
		} :: Data,
		RemoteSpy
	)
	self:SetIgnored((config.IgnoredNames or {}) :: { string })
	return self
end

--- Replaces the names of the remotes that are left out.
function RemoteSpy.SetIgnored(self: RemoteSpy, names: { string })
	table.clear(self._ignored)
	for _, name in names do
		self._ignored[name] = true
	end
end

function RemoteSpy._formatOptions(self: RemoteSpy): { [string]: number? }
	return {
		MaxDepth = self._config.MaxDepth,
		MaxEntries = self._config.MaxEntries,
		MaxString = 400,
	}
end

function RemoteSpy._shouldRecord(self: RemoteSpy, remote: Instance): boolean
	return not self._ignored[remote.Name] and not self._excluded(remote)
end

--- Values as Luau, within Format's limits. Returns them, their types, and how many values were
--- left out.
function RemoteSpy._describe(self: RemoteSpy, values: any): ({ string }, { string }, number)
	if type(values) ~= "table" then
		return {}, {}, 0 -- The game's scripts report calls too, and may have nothing to say about these
	end
	local Format = self._format
	local count = if type(values.n) == "number" then values.n else #values
	local formatted = Format.arguments(values, count, self:_formatOptions())
	return formatted, Format.types(values, #formatted), count - #formatted
end

--- Starts a new second for a watcher's limits once the last one is over
local function refreshWindow(lane: Lane, now: number)
	if now - lane.Window >= 1 then
		lane.Window, lane.Sent, lane.Characters, lane.Shares = now, 0, 0, {}
	end
end

--- How many more calls can be queued for a watcher: what's left of this second's limit after
--- what was sent and what's queued, and never more than QUEUE_LIMIT between flushes. None once
--- the calls queued this second reach MAX_CHARACTERS. Twice as much for a player, if given, who
--- hasn't used up their share. part is what part of the limits there is, all of them if left out.
function RemoteSpy._room(self: RemoteSpy, lane: Lane, now: number, player: Player?, part: number?): number
	refreshWindow(lane, now)
	local perSecond = math.ceil((self._config.MaxCallsPerSecond or 120) * (part or 1))
	local characters = MAX_CHARACTERS * (part or 1)
	local share = if player then lane.Shares[player] or { Calls = 0, Characters = 0 } else nil
	local hasShare = share ~= nil
		and share.Calls < math.floor(perSecond * SHARE)
		and share.Characters < characters * SHARE
	local factor = if hasShare then 2 else 1
	if lane.Characters >= characters * factor then
		return 0
	end
	return math.min(QUEUE_LIMIT, perSecond * factor - lane.Sent) - #lane.Queue
end

--- About how many characters a call takes to send
local function size(call: Call): number
	local total = #call.Remote + #(call.Error or "")
	for _, list: { string } in { call.Arguments, call.Types, call.Returned or {} } do
		for _, text in list do
			total += #text
		end
	end
	return total
end

--- Queues a call, and counts what it takes of the limits
local function enqueue(lane: Lane, call: Call, player: Player?, characters: number)
	table.insert(lane.Queue, call)
	lane.Characters += characters
	if player then
		local share = lane.Shares[player] or { Calls = 0, Characters = 0 }
		lane.Shares[player] = share
		share.Calls += 1
		share.Characters += characters
	end
end

--[[
	Describes a call for the watchers who want it and have room for it, and returns it with those
	watchers, or nil if there are none. Watchers without room have it counted as dropped. Nothing
	is queued until _finish, so an invoke can be described before its handler runs.
]]
function RemoteSpy._begin(
	self: RemoteSpy,
	remote: Instance,
	direction: string,
	method: string,
	player: Player?,
	args: any
): Pending?
	if next(self._watchers) == nil or not self:_shouldRecord(remote) then
		return nil
	end
	local Format = self._format
	local path: string? = nil
	local function getPath(): string
		path = path or Format.path(remote)
		return path :: string
	end
	-- Each watcher's client records the events the server sends to it
	local delivered = direction == "ToClient" and remote:IsA("BaseRemoteEvent")
	local now = os.clock()
	local targets: { [Player]: Watcher } = {}
	for viewer, watcher in self._watchers do
		if
			(next(watcher.Ignored) ~= nil and watcher.Ignored[getPath()])
			or (watcher.OnlyMine and player ~= nil and player ~= viewer)
			or (delivered and (player == nil or player == viewer))
		then
			continue
		elseif self:_room(watcher, now, player) > 0 then
			targets[viewer] = watcher
		else
			watcher.Dropped += 1
		end
	end
	-- Formatting is the expensive part, skip it when nobody has room
	if next(targets) == nil then
		return nil
	end
	local arguments, types, omitted = self:_describe(args)
	local call: Call = {
		Id = self._nextId,
		Time = Workspace:GetServerTimeNow(),
		Direction = direction,
		Method = method,
		Remote = getPath(),
		Name = remote.Name,
		ClassName = remote.ClassName,
		Player = if player then player.Name else nil,
		UserId = if player then player.UserId else nil,
		Arguments = arguments,
		Types = types,
		Omitted = omitted,
	}
	self._nextId += 1
	return { Call = call, Player = player, Targets = targets }
end

--- Adds what an invoke returned (a table.pack result), or problem, the text of the error it
--- raised, to a call from _begin. Then queues the call for its watchers.
function RemoteSpy._finish(self: RemoteSpy, pending: Pending, result: any, problem: string?)
	local call = pending.Call
	if problem then
		call.Error = string.sub(problem, 1, MAX_ERROR)
	elseif result then
		local returned, _, omitted = self:_describe(result)
		call.Returned, call.ReturnedOmitted = returned, omitted
	end
	local now, characters, player = os.clock(), size(call), pending.Player
	for viewer, watcher in pending.Targets do
		-- An invoke's handler can yield, so the watcher may have stopped or run out of room
		if self._watchers[viewer] ~= watcher then
			continue
		elseif self:_room(watcher, now, player) > 0 then
			enqueue(watcher, call, player, characters)
		else
			watcher.Dropped += 1
		end
	end
end

--[[
	Describes a call that the spy doesn't hear itself, for the watchers who want those, may see it
	and have room for it. Returns the function that queues it, which gets what was returned, or
	nil if there are no such watchers. Nothing is asked for or written out for anyone else, and
	calls that a watcher may not see don't count as dropped.
]]
function RemoteSpy.BeginOwn(self: RemoteSpy, own: OwnCall): ((result: any) -> ())?
	local player = own.Player
	local now = os.clock()
	local pending: { [Player]: { Call: Call, Watcher: Watcher } } = {}
	for viewer, watcher in self._watchers do
		if
			not watcher.WantsOwn
			or watcher.Ignored[own.Name]
			or (watcher.OnlyMine and player ~= viewer)
			or not own.MaySee(viewer)
		then
			continue
		elseif self:_room(watcher.Own, now, player, OWN_PART) <= 0 then
			watcher.Dropped += 1
			continue
		end
		local arguments, types, omitted = self:_describe(own.Arguments(viewer))
		pending[viewer] = {
			Watcher = watcher,
			Call = {
				Id = 0,
				Time = Workspace:GetServerTimeNow(),
				Direction = own.Direction,
				Method = own.Method,
				Remote = own.Name,
				Name = own.Name,
				ClassName = own.ClassName,
				Player = player.Name,
				UserId = player.UserId,
				Arguments = arguments,
				Types = types,
				Omitted = omitted,
				Own = true,
			},
		}
	end
	if next(pending) == nil then
		return nil
	end
	local describe = own.Returned or function(): (any, any)
		return nil, nil
	end
	return function(result: any)
		now = os.clock()
		for viewer, entry in pending do
			local watcher, call = entry.Watcher, entry.Call
			-- The answer can take a while, in which all of this can have changed
			if self._watchers[viewer] ~= watcher or not watcher.WantsOwn or not own.MaySee(viewer) then
				continue
			elseif self:_room(watcher.Own, now, player, OWN_PART) <= 0 then
				watcher.Dropped += 1
				continue
			end
			local returned, late = describe(viewer, result)
			if late then
				call.Arguments, call.Types, call.Omitted = self:_describe(late)
			end
			if returned then
				local formatted, _, omitted = self:_describe(returned)
				call.Returned, call.ReturnedOmitted = formatted, omitted
			end
			watcher.OwnId += 1
			call.Id = OWN_IDS + watcher.OwnId
			enqueue(watcher.Own, call, player, size(call))
		end
	end
end

--- Tells OnOwnWanted when the first watcher wants calls from BeginOwn, or the last one doesn't anymore
function RemoteSpy._updateOwn(self: RemoteSpy)
	local isWanted = false
	for _, watcher in self._watchers do
		isWanted = isWanted or watcher.WantsOwn
	end
	if self._isOwnWanted ~= isWanted then
		self._isOwnWanted = isWanted
		self._onOwnWanted(isWanted)
	end
end

--- Records a call. direction is "ToServer" or "ToClient". player is who sent or received it.
--- args is a table.pack result. result, if given, is a table.pack of what an invoke returned.
--- Watchers make the code that repeats the call from Remote, Method and Arguments. An event
--- sent to a watcher, or to every player, isn't sent to them again: their client records it.
function RemoteSpy.Log(
	self: RemoteSpy,
	remote: Instance,
	direction: string,
	method: string,
	player: Player?,
	args: any,
	result: any?
)
	local pending = self:_begin(remote, direction, method, player, args)
	if pending then
		self:_finish(pending, result)
	end
end

function RemoteSpy._listen(self: RemoteSpy, remote: Instance)
	if self._connections[remote] or not remote:IsA("BaseRemoteEvent") or not self:_shouldRecord(remote) then
		return
	end
	self._connections[remote] = (remote :: RemoteEvent).OnServerEvent:Connect(function(player: Player, ...)
		self:Log(remote, "ToServer", "FireServer", player, table.pack(...))
	end)
end

function RemoteSpy._start(self: RemoteSpy)
	local function visit(instance: Instance)
		pcall(self._listen, self, instance)
	end
	table.insert(self._listeners, game.DescendantAdded:Connect(visit))
	table.insert(
		self._listeners,
		game.DescendantRemoving:Connect(function(instance: Instance)
			local connection = self._connections[instance]
			if connection then
				connection:Disconnect()
				self._connections[instance] = nil
			end
		end)
	)
	for _, service in game:GetChildren() do
		local ok, descendants = pcall(service.GetDescendants, service)
		if ok then
			for _, instance in descendants do
				visit(instance)
			end
		end
	end

	local elapsed = 0
	self._flush = RunService.Heartbeat:Connect(function(delta: number)
		elapsed += delta
		if elapsed >= FLUSH_INTERVAL then
			elapsed = 0
			self:_send()
		end
	end)
end

function RemoteSpy._stop(self: RemoteSpy)
	for _, connection in self._connections do
		connection:Disconnect()
	end
	for _, connection in self._listeners do
		connection:Disconnect()
	end
	local flush = self._flush
	if flush then
		flush:Disconnect()
		self._flush = nil
	end
	table.clear(self._connections)
	table.clear(self._listeners)
end

-- Sends each watcher what was queued for them, up to their limit for this second
function RemoteSpy._send(self: RemoteSpy)
	local perSecond = self._config.MaxCallsPerSecond or 120
	local now = os.clock()
	for player, watcher in table.clone(self._watchers) do
		-- Their rank can go down while they watch
		if not self._canWatch(player) then
			self:Unwatch(player, "Permission")
			continue
		end
		refreshWindow(watcher, now)
		refreshWindow(watcher.Own, now)
		local queue, own = watcher.Queue, watcher.Own.Queue
		if #queue == 0 and #own == 0 and watcher.Dropped == 0 then
			continue
		end
		local allowed = math.max(0, perSecond * 2 - watcher.Sent) -- With everyone's shares
		local calls = table.move(queue, 1, math.min(#queue, allowed), 1, {})
		local dropped = watcher.Dropped + (#queue - #calls)
		watcher.Queue, watcher.Dropped = {}, 0
		watcher.Sent += #calls
		-- _room only let as many in as may be sent
		table.move(own, 1, #own, #calls + 1, calls)
		watcher.Own.Queue = {}
		watcher.Own.Sent += #own
		if player.Parent == Players then
			self._deliver(player, { Calls = calls, Dropped = dropped })
		end
	end
end

--- A watcher's filters from their client, checked because a client can send anything. Returns
--- the ignored remote paths as a set, whether only their own calls are wanted, and whether
--- those from BeginOwn are.
local function readFilters(filters: any): ({ [string]: boolean }, boolean, boolean)
	local ignored: { [string]: boolean } = {}
	if type(filters) ~= "table" then
		return ignored, false, false
	end
	if type(filters.Ignored) == "table" then
		local count = 0
		for _, path in filters.Ignored do
			count += 1
			if count > MAX_IGNORED then
				break
			elseif type(path) == "string" and #path <= MAX_PATH then
				ignored[path] = true
			end
		end
	end
	return ignored, filters.OnlyMine == true, filters.Own == true
end

--[[
	Starts sending calls to a player. filters comes from their client: { Ignored, OnlyMine, Own }.
	Calls to remotes whose paths are in Ignored aren't sent to them, and with OnlyMine, neither
	are calls other players sent or received. Those from BeginOwn only are with Own. Calling it again
	while they watch replaces their filters, unless filters is nil.
]]
function RemoteSpy.Watch(self: RemoteSpy, player: Player, filters: any?)
	local watcher = self._watchers[player]
	if watcher then
		if filters ~= nil then
			watcher.Ignored, watcher.OnlyMine, watcher.WantsOwn = readFilters(filters)
			if not watcher.WantsOwn then
				watcher.Own.Queue = {}
			end
			self:_updateOwn()
		end
		return
	end
	local first = next(self._watchers) == nil
	local ignored, onlyMine, wantsOwn = readFilters(filters)
	self._watchers[player] = {
		Queue = {},
		Dropped = 0,
		Sent = 0,
		Characters = 0,
		Window = os.clock(),
		Shares = {},
		Ignored = ignored,
		OnlyMine = onlyMine,
		WantsOwn = wantsOwn,
		Own = { Queue = {}, Sent = 0, Characters = 0, Window = os.clock(), Shares = {} },
		OwnId = 0,
	}
	if first then
		self:_start()
	end
	self:_updateOwn()
end

--- Stops sending calls to a player. If reason is given, such as "Permission", their client is
--- told, so it can show that calls to the server aren't recorded anymore.
function RemoteSpy.Unwatch(self: RemoteSpy, player: Player, reason: string?)
	if not self._watchers[player] then
		return
	end
	self._watchers[player] = nil
	self:_updateOwn()
	if reason and player.Parent == Players then
		self._deliver(player, { Calls = {}, Dropped = 0, Stopped = reason })
	end
	if next(self._watchers) == nil then
		self:_stop()
	end
end

function RemoteSpy.IsWatching(self: RemoteSpy, player: Player): boolean
	return self._watchers[player] ~= nil
end

--[[
	Sets remoteFunction.OnServerInvoke to handler, recording each invoke and what it returned, or
	the error it raised, which is then raised again for the client. The arguments are written out
	before handler runs, so changes it makes to them don't show.
]]
function RemoteSpy.WrapInvoke(
	self: RemoteSpy,
	remoteFunction: RemoteFunction,
	handler: (Player, ...any) -> ...any
)
	assert(
		typeof(remoteFunction) == "Instance" and remoteFunction:IsA("RemoteFunction"),
		"Expected a RemoteFunction."
	)
	assert(type(handler) == "function", "Expected a handler function.")
	remoteFunction.OnServerInvoke = function(player: Player, ...)
		local pending = self:_begin(remoteFunction, "ToServer", "InvokeServer", player, table.pack(...))
		local outcome = table.pack(pcall(handler, player, ...))
		local ok = outcome[1]
		local returned = table.pack(table.unpack(outcome, 2, outcome.n))
		if pending then
			self:_finish(pending, if ok then returned else nil, if ok then nil else tostring(returned[1]))
		end
		if not ok then
			error(returned[1], 0)
		end
		return table.unpack(returned, 1, returned.n)
	end
end

return RemoteSpy
