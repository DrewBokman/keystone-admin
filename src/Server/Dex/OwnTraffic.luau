--!strict
--[[
	Shows the Remote Spy what Keystone itself sends and receives: requests with their answers, pushes, and the messages
	of the anti-cheat's scripts.

	Network and Beat report it through Server/Tap, and only while somebody watches. Nothing listens to the remotes, on
	the server or on a device: a second listener could take what belongs to the first, and the anti-cheat's must not be
	touched. What Dex itself sends is left out, or the spy would report what it sends about what it sent.

	Whoever watches sees what goes to and from themselves, and people whose role is lower. That is decided for each call:

	  * Nobody sees keys and tags, those of the anti-cheat (see Beat/Outline) or of code on devices. Nor who is hidden
	    from somebody.
	  * Requests and pushes of the Settings page are only for those who have it, and so is what would show that somebody
	    else has it.
	  * Where bots are goes to everybody many times a second, so that is one line a second with how much it was, and not what.
	  * Nobody learns that somebody else sent a report: it could be about whoever watches.
	  * Of others, only what is listed here is shown, and the rest is "hidden". What they type isn't filtered yet, and
	    what they are told can be about things that whoever watches has no permission for, or about who watches. A new
	    kind of push or query stays hidden until somebody adds it here.
]]

local Creators = require("../Creators")
local Outline = require("@Features/AntiCheat/Server/AntiCheat/Beat/Outline")
local Parser = require("@Shared/Parser")
local Permissions = require("../Permissions")
local Queries = require("../Queries")
local Registry = require("../Registry")
local RemoteSpy = require("./RemoteSpy")
local Settings = require("../Settings")
local Tap = require("../Tap")
local Types = require("@Shared/Types")

type Table = { [any]: any }

local OwnTraffic = {}

local HIDDEN = "hidden"
local SEE_CODE = "developer.code"

--- The fields of each push that others may see too, as long as they can see its receiver.
local PUSHED: { [string]: { string } } = {
	announce = { "Duration", "Sound" },
	codelimits = { "Id", "Limits" },
	codestop = { "Id", "Reason" },
	effect = { "Name", "Enabled", "Params" },
	effectData = { "Name", "Data" },
	open = { "Page", "Tab" },
	reports = { "Open" },
	poll = { "Id", "Question", "Options", "From", "Ends", "IsOver", "IsNew" },
	settings = { "Stamp" },
	shake = { "Name", "Places", "At" },
	sound = { "Name", "Places", "Ends", "At" },
	toast = { "Kind" },
}
--- Queries whose answer has no text that isn't filtered, so that whoever may ask the same may see it.
local ANSWERED: { [string]: boolean } = { bans = true, people = true, profile = true, roles = true }

--- Types of arguments that are names which somebody made up. Each reader is shown those filtered, see Warps.Label.
local NAMES: { [string]: boolean } = { warp = true, script = true, film = true }

--- Only some fields of a table, and a note when there are others. What isn't a table is hidden.
local function pick(value: any, fields: { string }): any
	if type(value) ~= "table" then
		return if value == nil then nil else HIDDEN
	end
	local shown: Table = {}
	for _, field in fields do
		shown[field] = value[field]
	end
	for field in value do
		if shown[field] == nil then
			shown.Rest = HIDDEN
			break
		end
	end
	return shown
end

--- An effect without the list of those whom its player may not find.
local function withoutHidden(effect: any): any
	if type(effect) ~= "table" or type(effect.Params) ~= "table" or effect.Params.Hidden == nil then
		return effect
	end
	local shown, params = table.clone(effect), table.clone(effect.Params)
	params.Hidden, shown.Params = HIDDEN, params
	return shown
end

--- What somebody else's interface may know, for who watches. Who may change the settings isn't for everyone.
local function describeCatalog(viewer: Player, catalog: any): any
	if type(catalog) ~= "table" or not Permissions.CanSeeRoles(viewer) then
		return HIDDEN
	end
	return pick(catalog, { "Role", "Commands", "Queries", "Interface" })
end

-- ---------------------------------------------------------------- Requests

--- The arguments of a request, or nil when they can only be told with the answer.
local function describeRequest(viewer: Player, player: Player, arguments: Table): any
	local kind, payload = arguments[1], arguments[2]
	if kind == "code" then
		-- Its second argument is the key that a device reports with. What it reports is on the page about code.
		local action = if payload == "ready" or payload == "report" then payload else HIDDEN
		return if arguments.n > 2 then table.pack(kind, action, HIDDEN) else table.pack(kind, action)
	elseif viewer == player then
		return arguments
	elseif kind == "run" then
		return nil
	elseif kind == "hello" then
		return table.pack(kind, pick(payload, {}))
	elseif kind == "settings" then
		return table.pack(kind, pick(payload, { "Action" }))
	elseif kind == "strike" or kind == "freeze" or kind == "rocket" or kind == "find" or kind == "shoot" then
		return table.pack(kind, pick(payload, { "Origin", "Direction" }))
	elseif kind == "hook" or kind == "portal" then
		return table.pack(kind, pick(payload, { "Do", "Which", "Origin", "Direction" }))
	elseif kind == "grab" then
		return table.pack(kind, pick(payload, { "Do", "Origin", "Direction", "Distance" }))
	elseif kind == "film" then
		-- The name of a film isn't filtered yet, and whom a camera follows is nobody's business.
		return table.pack(kind, pick(payload, { "Do", "Places" }))
	elseif kind == "photo" or kind == "boss" then
		return table.pack(kind, pick(payload, { "Do" }))
	elseif kind == "bots" then
		-- Where somebody's camera is can tell whom they watch.
		return table.pack(kind, HIDDEN)
	elseif kind == "query" and type(payload) == "table" then
		local params: Table = {}
		for name, value in if type(payload.Params) == "table" then payload.Params else {} do
			local isShown = type(value) == "number" or type(value) == "boolean" or name == "Kind"
			params[name] = if isShown then value else HIDDEN
		end
		return table.pack(kind, { Name = payload.Name, Params = params })
	end
	return arguments
end

--- Whether a part of a line can be shown to others: it is for this command, which takes nothing that somebody made up.
local function isPlain(segment: Types.Segment, command: Registry.Command): boolean
	if Registry.Find(segment.Tokens[1].Value) ~= command or Registry.HasFreeText(command) then
		return false
	end
	for _, arg in command.Args do
		if NAMES[arg.Type] then
			return false
		end
	end
	return true
end

--- A line of commands that somebody else typed, and what came of it. Only the names of the commands, and all of those
--- that worked and take no text. What a command answered is hidden, since it can be about something that whoever watches
--- has no permission for, or have what somebody wrote or what code printed in it.
local function describeRun(input: any, result: any): (string, any)
	if type(result) ~= "table" or type(result.Results) ~= "table" then
		return HIDDEN, pick(result, { "Ok", "Message" })
	end
	local results: { Table } = result.Results
	local segments: { Types.Segment } = {}
	-- Nothing was read that isn't text, or is too long.
	if type(input) == "string" and results[1] and results[1].Command ~= nil then
		for _, segment in Parser.Parse(input, Settings.Interface.Prefix, Registry.FindArgs) do
			if #segment.Tokens > 0 then
				table.insert(segments, segment)
			end
		end
	end
	local lines: { string } = {}
	local shown: { Table } = {}
	for index, one in results do
		local command = if type(one.Command) == "string" then Registry.Find(one.Command) else nil
		local segment = segments[index]
		if command and segment and one.Ok and isPlain(segment, command) then
			local first, last = segment.Tokens[1], segment.Tokens[#segment.Tokens]
			lines[index] = string.sub(input, first.Start, last.Finish)
		else
			lines[index] = if command then `{command.Name} ({HIDDEN})` else HIDDEN
		end
		shown[index] = pick(one, { "Command", "Ok" })
	end
	return table.concat(lines, "; "), { Ok = result.Ok, Results = shown }
end

--- What a request was answered, and its arguments if they weren't told before.
local function describeAnswer(viewer: Player, player: Player, arguments: Table, result: any): (any, any)
	local kind = arguments[1]
	if kind == "code" then
		return table.pack(pick(result, { "Ok", "Message" })), nil
	elseif kind == "hello" and type(result) == "table" then
		local shown = if viewer == player
			then table.clone(result)
			else pick(result, { "Ok", "Message", "Catalog", "Effects" })
		if type(shown.Effects) == "table" then
			local effects = {}
			for index, effect in shown.Effects do
				effects[index] = withoutHidden(effect)
			end
			shown.Effects = effects
		end
		if viewer ~= player and shown.Catalog then
			shown.Catalog = describeCatalog(viewer, shown.Catalog)
		end
		return table.pack(shown), nil
	elseif viewer == player then
		return table.pack(result), nil
	elseif kind == "run" then
		local line, shown = describeRun(arguments[2], result)
		return table.pack(shown), table.pack(kind, line)
	elseif kind == "query" then
		local name = if type(arguments[2]) == "table" then arguments[2].Name else nil
		local isShown = type(name) == "string" and ANSWERED[name] and Queries.MayRead(viewer, name)
		return table.pack(if isShown then result else pick(result, { "Ok", "Message" })), nil
	elseif kind == "settings" then
		return table.pack(pick(result, { "Ok", "Message" })), nil
	end
	-- Whatever else a device can ask for doesn't exist, and is answered so.
	return table.pack(result), nil
end

-- ---------------------------------------------------------------- Pushes

--- What was pushed to somebody, as whoever watches may see it.
local function describePush(viewer: Player, player: Player, kind: string, payload: any): any
	if kind == "effect" then
		payload = withoutHidden(payload)
	end
	if viewer == player then
		return payload
	elseif kind == "catalog" then
		return describeCatalog(viewer, payload)
	elseif kind == "role" then
		return if Permissions.CanSeeRoles(viewer) then payload else HIDDEN
	elseif kind == "code" then
		-- Of code that the receiver started, which the page about code shows to the same people.
		return if Permissions.Has(viewer, SEE_CODE) then payload else HIDDEN
	elseif
		(kind == "effect" or kind == "effectData")
		and type(payload) == "table"
		and payload.Name == "Film"
	then
		-- The names of films were filtered for whoever makes one.
		return pick(payload, { "Name", "Enabled" })
	end
	return pick(payload, PUSHED[kind] or {})
end

--- Whether a push isn't recorded for anyone: Dex's own, and the news that somebody can't be found any more.
local function isLeftOut(kind: string, payload: any): boolean
	return string.sub(kind, 1, 3) == "dex"
		or (
			kind == "effectData"
			and type(payload) == "table"
			and type(payload.Data) == "table"
			and payload.Data.Hidden ~= nil
		)
end

-- ---------------------------------------------------------------- Watching

--- Whether a request sends a report about a player, with the form or as a command.
local function isReport(kind: unknown, payload: unknown): boolean
	return kind == "report" or (kind == "run" and type(payload) == "string" and Registry.HasDiscreet(payload))
end

--- Whether somebody may see that a player sent or was sent something of a kind. Whoever has the Settings page gets the
--- part of the interface that is for staff even without a role, so "parts" of others would give them away.
local function maySee(viewer: Player, player: Player, kind: unknown): boolean
	if not Permissions.CanManage(viewer, player) then
		return false
	end
	local isAboutSettings = kind == "settings" or (kind == "parts" and viewer ~= player)
	return not isAboutSettings or Creators.Get(viewer) == "yes"
end

local hasFailed = false

--- Keeps a mistake in here from stopping what is only looked at. It is told once, not for each call.
local function guard<R, A...>(callback: (A...) -> R): (A...) -> R?
	return function(...: A...): R?
		local ok, result = pcall(callback, ...)
		if ok then
			return result
		elseif not hasFailed then
			hasFailed = true
			warn(`[Keystone] The Remote Spy could not show a call of Keystone: {result}`)
		end
		return nil
	end
end

local function onRequest(spy: RemoteSpy.RemoteSpy, player: Player, arguments: Table): any
	local kind, payload = arguments[1], arguments[2]
	if kind == "dex" then
		return nil
	end
	-- A device says with this that the part for staff runs there.
	local isStart = kind == "hello" and type(payload) == "table" and payload.IsStarted ~= nil
	local isDiscreet = isReport(kind, payload)
	local finish = spy:BeginOwn({
		Name = "Keystone: Request",
		ClassName = "RemoteFunction",
		Direction = "ToServer",
		Method = "InvokeServer",
		Player = player,
		MaySee = function(viewer)
			return maySee(viewer, player, if isStart then "parts" else kind)
				and (viewer == player or not isDiscreet)
		end,
		Arguments = function(viewer)
			return describeRequest(viewer, player, arguments)
		end,
		Returned = function(viewer, result)
			return describeAnswer(viewer, player, arguments, result)
		end,
	})
	return if finish then guard(finish :: (any) -> any) else nil
end

local function onPush(spy: RemoteSpy.RemoteSpy, player: Player, kind: string, payload: any)
	if isLeftOut(kind, payload) then
		return
	end
	local finish = spy:BeginOwn({
		Name = "Keystone: Push",
		ClassName = "RemoteEvent",
		Direction = "ToClient",
		Method = "FireClient",
		Player = player,
		MaySee = function(viewer)
			return maySee(viewer, player, kind)
		end,
		Arguments = function(viewer)
			return table.pack(kind, describePush(viewer, player, kind, payload))
		end,
	})
	if finish then
		finish(nil)
	end
end

--- The unreliable channel of a script is "(fast)", which still fits into the list.
local function onBeat(
	spy: RemoteSpy.RemoteSpy,
	player: Player,
	slot: number,
	isToServer: boolean,
	isReliable: boolean,
	message: unknown
)
	local finish = spy:BeginOwn({
		Name = `Keystone: {Outline.SCRIPTS[slot]}{if isReliable then "" else " (fast)"}`,
		ClassName = if isReliable then "RemoteEvent" else "UnreliableRemoteEvent",
		Direction = if isToServer then "ToServer" else "ToClient",
		Method = if isToServer then "FireServer" else "FireClient",
		Player = player,
		MaySee = function(viewer)
			return maySee(viewer, player, nil)
		end,
		Arguments = function()
			return Outline.Describe(isToServer, message)
		end,
	})
	if finish then
		finish(nil)
	end
end

type Streamed = { At: number, Packets: number, Bytes: number }
--- What has gone to each player since their last line about bots.
local streamed: { [Player]: Streamed } = setmetatable({}, { __mode = "k" }) :: any

local function onStream(spy: RemoteSpy.RemoteSpy, player: Player, bytes: number)
	local now = os.clock()
	local sum = streamed[player]
	if not sum then
		sum = { At = now, Packets = 0, Bytes = 0 }
		streamed[player] = sum
	end
	sum.Packets += 1
	sum.Bytes += bytes
	if now - sum.At < 1 then
		return
	end
	streamed[player] = nil
	local finish = spy:BeginOwn({
		Name = "Keystone: Bots",
		ClassName = "UnreliableRemoteEvent",
		Direction = "ToClient",
		Method = "FireClient",
		Player = player,
		MaySee = function(viewer)
			return maySee(viewer, player, nil)
		end,
		Arguments = function()
			return table.pack("bots", { Packets = sum.Packets, Bytes = sum.Bytes })
		end,
	})
	if finish then
		finish(nil)
	end
end

--- Starts or stops recording for a spy. There is only one.
function OwnTraffic.SetOn(spy: RemoteSpy.RemoteSpy, isOn: boolean)
	if not isOn then
		Tap.Request, Tap.Push, Tap.Beat, Tap.Stream = nil, nil, nil, nil
		table.clear(streamed)
		return
	end
	Tap.Request = guard(function(player: Player, arguments: Table): any
		return onRequest(spy, player, arguments)
	end)
	Tap.Push = guard(function(player: Player, kind: string, payload: any)
		onPush(spy, player, kind, payload)
		return nil
	end) :: any
	Tap.Stream = guard(function(player: Player, bytes: number)
		onStream(spy, player, bytes)
		return nil
	end) :: any
	Tap.Beat = guard(
		function(player: Player, slot: number, isToServer: boolean, isReliable: boolean, message: unknown)
			onBeat(spy, player, slot, isToServer, isReliable, message)
			return nil
		end
	) :: any
end

return OwnTraffic
