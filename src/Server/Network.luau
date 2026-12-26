--!strict
--[[
	The only connection between clients and Keystone.

	  Request (RemoteFunction)  client -> server: "hello", "run", "query" and "dex", "code" from devices
	                            that run code, when that is turned on, "settings" from the creator, "strike",
	                            "grab", "freeze", "rocket", "hook" and "portal" from whoever has the tool for it, "report"
	                            from players who report somebody, "find" from seekers in a game of hide
	                            and seek, "film" from whoever makes one or is shown one, "photo" from
	                            whoever is in photo mode, "bots" from whoever sees bots with a camera that is
	                            far from their character, and "shoot" and "boss" from whoever is in a boss fight
	  Push    (RemoteEvent)     server -> client: messages, effects and updates
	  Stream  (UnreliableRemoteEvent)  server -> client: where bots are, several times a second, see Features/Bots/Shared/HordeWire

	Players see them under other names, see Shared/Disguise. What isn't in their tree is told those by Network.Describe.

	Everything a client sends is untrusted. It is type checked, size limited and rate limited
	here, and what it asks for is authorised again by the dispatcher or the query itself.
]]

local Players = game:GetService("Players")

local Disguise = require("@Shared/Disguise")
local Settings = require("./Settings")
local Tap = require("./Tap")
local Types = require("@Shared/Types")

local Network = {}

--- Requests one player can have running at the same time.
local MAX_ACTIVE = 8

--- What one player may send: at once, regained per second, and running at the same time.
type Allowance = { Burst: number, Rate: number, MaxActive: number }
type Bucket = { Tokens: number, Updated: number, Active: number }
type Handler = (player: Player, ...any) -> any
type Observer = (player: Player, kind: string) -> ()

--- What each kind of request costs from the player's allowance.
local COSTS: { [string]: number } = {
	hello = 1,
	run = 1,
	query = 0.5,
	dex = 1,
	code = 1,
	settings = 1,
	strike = 1,
	grab = 1,
	freeze = 1,
	rocket = 1,
	hook = 1,
	portal = 1,
	find = 1,
	film = 1,
	photo = 1,
	report = 1,
	shoot = 1,
	boss = 1,
	bots = 1,
}

--- Kinds that don't share the allowance for commands, so neither can hold up the other.
local OWN_ALLOWANCES: { [string]: Allowance } = {
	-- Dex polls twice a second with up to 11 requests, and sends one per instance when it acts on a
	-- selection. Its client keeps below these numbers, see Stores/Server.luau in Server/Dex.
	dex = { Burst = 200, Rate = 60, MaxActive = 64 },
	-- Every run on a device reports up to four times a second, see Features/Code/Server/Code/Package.
	code = { Burst = 60, Rate = 30, MaxActive = 30 },
	-- So that a limit that somebody saved too low can always be put right.
	settings = { Burst = 20, Rate = 2, MaxActive = 3 },
	-- A staff takes longer than that to charge. The rest is for clicks that come too early.
	strike = { Burst = 8, Rate = 4, MaxActive = 2 },
	-- A form that somebody fills in. How many reports are taken is up to Features/Reports/Server/Reports.
	report = { Burst = 6, Rate = 0.5, MaxActive = 1 },
	freeze = { Burst = 8, Rate = 4, MaxActive = 2 },
	rocket = { Burst = 8, Rate = 4, MaxActive = 2 },
	-- Each shot of a grapple hook is let go of again.
	hook = { Burst = 12, Rate = 6, MaxActive = 3 },
	portal = { Burst = 8, Rate = 4, MaxActive = 2 },
	find = { Burst = 8, Rate = 4, MaxActive = 2 },
	-- Presses of somebody who makes a film or skips one, and who leaves photo mode.
	film = { Burst = 10, Rate = 1, MaxActive = 3 },
	photo = { Burst = 4, Rate = 1, MaxActive = 2 },
	-- A blaster fires up to 4.5 times a second, see Features/Boss/Server/Boss/Blaster.
	shoot = { Burst = 12, Rate = 6, MaxActive = 6 },
	boss = { Burst = 4, Rate = 1, MaxActive = 2 },
	-- Where a camera is that flies around, twice a second at most, see Features/Bots/Client/Effects/Horde/Focus.
	bots = { Burst = 8, Rate = 3, MaxActive = 2 },
	-- Whoever carries something says up to 12 times a second where they aim, see
	-- Features/Gadgets/Client/Effects/GravityGun.
	grab = { Burst = 40, Rate = 20, MaxActive = 8 },
}

local handlers: { [string]: Handler } = {}
local observers: { Observer } = {}
--- What players are told who may not ask for anything any more in this session.
local blocked: { [Player]: string } = {}
--- For kinds that only exist for some players.
local filters: { [string]: (player: Player) -> boolean } = {}
--- By player, then by kind for those with their own allowance. "" is shared by all others.
local buckets: { [Player]: { [string]: Bucket } } = {}
local push: RemoteEvent? = nil
local stream: UnreliableRemoteEvent? = nil
local replicated: Instance? = nil

local function getAllowance(kind: string): Allowance
	return OWN_ALLOWANCES[kind]
		or { Burst = Settings.Limits.CommandBurst, Rate = Settings.Limits.CommandRate, MaxActive = MAX_ACTIVE }
end

local function getBucket(player: Player, kind: string): Bucket
	local name = if OWN_ALLOWANCES[kind] then kind else ""
	local own = buckets[player]
	if not own then
		own = {}
		buckets[player] = own
	end
	local bucket = own[name]
	if not bucket then
		bucket = { Tokens = getAllowance(kind).Burst, Updated = os.clock(), Active = 0 }
		own[name] = bucket
	end
	return bucket
end

--- Takes from a player's allowance. Also used for commands typed in chat.
function Network.Allow(player: Player, kind: string): boolean
	local cost = COSTS[kind] or 1
	local allowance = getAllowance(kind)
	local bucket = getBucket(player, kind)
	local now = os.clock()
	bucket.Tokens = math.min(allowance.Burst, bucket.Tokens + (now - bucket.Updated) * allowance.Rate)
	bucket.Updated = now
	if bucket.Tokens < cost then
		return false
	end
	bucket.Tokens -= cost
	return true
end

--- The one answer for everything that a player can't ask for, whether it exists or not.
Network.REFUSAL = table.freeze({ Ok = false, Message = "Not available." })

--- Handles one kind of request. The handler's result is sent back to the client. For players that
--- isFor says no to, the kind is as unknown as one that was made up. It must not yield.
function Network.Handle(kind: string, handler: Handler, isFor: ((player: Player) -> boolean)?)
	assert(COSTS[kind], `Unknown request kind "{kind}"`)
	handlers[kind] = handler
	filters[kind] = isFor
end

--- Calls a function for every request before anything about it is checked, so also for those that are refused. The
--- kind is empty when there is no such kind, or when only the creator may know about it. The function has to be quick and may not yield or fail.
function Network.Observe(observer: Observer)
	table.insert(observers, observer)
end

--- Refuses everything that a player asks for until they leave, with a message. Dispatcher asks GetBlock for commands,
--- since those also come from chat.
function Network.Block(player: Player, message: string)
	if player.Parent == Players then
		blocked[player] = message
	end
end

--- What a player is told who may not ask for anything any more, or nil for all others.
function Network.GetBlock(player: Player): string?
	return blocked[player]
end

--- Checks a request and has it handled. Returns what the client is answered.
local function answer(player: Player, kind: unknown, ...: unknown): any
	local isKnown = type(kind) == "string" and handlers[kind] ~= nil
	local isFor = isKnown and (not filters[kind :: string] or filters[kind :: string](player))
	local shown = if isKnown and (isFor or kind ~= "settings") then kind :: string else ""
	for _, observer in observers do
		observer(player, shown)
	end
	-- Also for what isn't theirs, so that nobody can tell it apart by how much is answered.
	if not Network.Allow(player, if isFor then kind :: string else "") then
		return { Ok = false, Message = "You're doing that too fast. Wait a moment." }
	elseif not isFor then
		return Network.REFUSAL
	end
	assert(type(kind) == "string", "checked above")
	-- Connecting still works, so that a player keeps what everyone has.
	if blocked[player] and kind ~= "hello" then
		return { Ok = false, Message = blocked[player] }
	end

	local bucket = getBucket(player, kind)
	if bucket.Active >= getAllowance(kind).MaxActive then
		return { Ok = false, Message = "Your earlier requests are still running." }
	end
	bucket.Active += 1
	local ok, result = pcall(handlers[kind], player, ...)
	bucket.Active -= 1

	if not ok then
		-- The client gets no details, since errors can contain paths and data.
		warn(`[Keystone] Request "{kind}" from {player.Name} failed: {result}`)
		return { Ok = false, Message = "Something went wrong." }
	end
	return result
end

local function onRequest(player: Player, kind: unknown, ...: unknown): any
	local tap = Tap.Request
	if not tap then
		return answer(player, kind, ...)
	end
	local finish = tap(player, table.pack(kind, ...))
	local result = answer(player, kind, ...)
	if finish then
		finish(result)
	end
	return result
end

--- Sends something to one player.
function Network.Push(player: Player, kind: string, payload: any)
	if push and player.Parent == Players then
		push:FireClient(player, kind, payload)
		local tap = Tap.Push
		if tap then
			tap(player, kind, payload)
		end
	end
end

--- Sends where bots are to one player. It may get lost or come late, so whoever sends it says everything again now and then.
function Network.Stream(player: Player, packet: buffer)
	if stream and player.Parent == Players then
		stream:FireClient(player, packet)
		local tap = Tap.Stream
		if tap then
			tap(player, buffer.len(packet))
		end
	end
end

--- Shows a short message. Undo is for the answer of a command, see Types.CommandResult.
function Network.Toast(player: Player, text: string, kind: Types.MessageKind?, title: string?, undo: number?)
	local toast: Types.Toast = { Kind = kind or "info", Text = text, Title = title, Undo = undo }
	Network.Push(player, "toast", toast)
end

--- Shows a large message. The text must already be filtered.
function Network.Announce(players: { Player }, announcement: Types.Announcement)
	for _, player in players do
		Network.Push(player, "announce", announcement)
	end
end

--- Opens a window with a list of rows.
function Network.ShowList(player: Player, listing: Types.Listing)
	Network.Push(player, "listing", listing)
end

--- The folder that clients can see, which holds the remotes. Nil until everything has started.
function Network.GetFolder(): Instance?
	return replicated
end

--- Tells a script that is sent on its own where to find the remotes: the attributes Home, Request and Push of what it
--- is in have the names of the folder in ReplicatedStorage and of those in it.
function Network.Describe(container: Instance)
	container:SetAttribute("Home", if replicated then replicated.Name else nil)
	container:SetAttribute("Request", Disguise.Get("Request"))
	container:SetAttribute("Push", Disguise.Get("Push"))
	-- The attribute that Keystone's own windows have, see Client/Core/New.
	container:SetAttribute("Mark", Disguise.Get("KeystoneMark"))
end

--- Creates the remotes inside the replicated folder. Call once handlers are in place.
function Network.Start(folder: Instance)
	replicated = folder
	local pushRemote = Instance.new("RemoteEvent")
	pushRemote.Name = Disguise.Get("Push")
	push = pushRemote

	local streamRemote = Instance.new("UnreliableRemoteEvent")
	streamRemote.Name = Disguise.Get("Stream")
	stream = streamRemote

	local request = Instance.new("RemoteFunction")
	request.Name = Disguise.Get("Request")
	request.OnServerInvoke = onRequest

	-- Clients only ever talk through Request. Nothing acts on what comes in through Push or Stream: the
	-- anti-cheat listens there, because only a cheat uses them that way.
	pushRemote.Parent = folder
	streamRemote.Parent = folder
	request.Parent = folder

	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			buckets[player], blocked[player] = nil, nil
		end)
	end)
end

return Network
