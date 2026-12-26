--!strict
--- Talks to Server/Network.luau.

local Keystone = script.Parent.Parent.Parent
local Disguise = require("@Shared/Disguise")
local Parts = require("./Parts")
local Types = require("@Shared/Types")

local Net = {}

local request = Keystone:WaitForChild(Disguise.Get("Request")) :: RemoteFunction
local push = Keystone:WaitForChild(Disguise.Get("Push")) :: RemoteEvent

--- Messages that need no module which may still be on its way. They come right away, because staff's part can take a
--- minute on a slow connection. All others wait for it, in the order they came.
local EARLY: { [string]: boolean } = { toast = true, announce = true, listing = true, poll = true }

local handlers: { [string]: (payload: any) -> () } = {}
--- What waits for modules that are still on their way, in the order it came. Starts is the effect that it starts.
local waiting: { { Run: () -> (), Starts: string? } } = {}

local function send(kind: string, payload: any?): any
	local ok, result = pcall(function()
		return request:InvokeServer(kind, payload)
	end)
	if not ok or type(result) ~= "table" then
		return { Ok = false, Message = "The server didn't answer. Try again." }
	end
	return result
end

export type Hello = {
	Catalog: Types.Catalog,
	Effects: { Types.EffectUpdate },
	--- Containers of modules that this player should have, see Stores/Parts.
	Parts: { string },
}

--- Connects to the server. With the name of a container that didn't arrive, and whether something on this device removed
--- it, it is sent again. Returns nil and a reason when that fails. Yields.
function Net.Hello(lost: string?, isRemoved: boolean?): (Hello?, string?)
	local response = send("hello", if lost then { Lost = lost, IsRemoved = isRemoved } else nil)
	if not response.Ok then
		return nil, response.Message
	end
	return response, nil
end

--- Tells the server that staff's part runs here, or it would warn that it doesn't.
function Net.TellStarted()
	task.spawn(send, "hello", { IsStarted = true })
end

--- Sends a line of commands to run. Returns one result per command that was tried. Yields.
function Net.Run(input: string): { Types.CommandResult }
	local response = send("run", input)
	if not response.Ok then
		return { { Ok = false, Message = response.Message } }
	end
	return response.Results
end

--- Loads data for the panel. Returns whether it worked, and the data or a reason. Yields.
function Net.Query(name: string, params: { [string]: any }?): (boolean, any)
	local response = send("query", { Name = name, Params = params or {} })
	return response.Ok, if response.Ok then response.Data else response.Message
end

--- Reads or changes the settings of the experience, for whoever may. Features/Settings/Server/Configure.luau lists the
--- actions. Returns false and a reason only when there was no usable answer, so a save that was refused is in the data.
--- Yields.
function Net.Settings(action: string, params: { [string]: any }?): (boolean, any)
	local response = send("settings", { Action = action, Params = params or {} })
	return response.Ok, if response.Ok then response.Data else response.Message
end

--- Asks for a bolt from the staff that this player holds, where a ray from the camera ends. Returns whether one comes.
--- Yields.
function Net.Strike(origin: Vector3, direction: Vector3): boolean
	return send("strike", { Origin = origin, Direction = direction }).Ok == true
end

--- Tells staff about a player. Returns whether that worked, and what to say about it. Yields.
function Net.Report(userId: number, reason: string): (boolean, string)
	local response = send("report", { UserId = userId, Reason = reason })
	return response.Ok == true, response.Message or "That didn't work. Try again."
end

--- Uses another tool that this player holds: "freeze" or "rocket" to shoot, or "grab" with what to Do. Returns whether it
--- did, the reason if not or something to say about it, and everything that the server answered. Yields.
function Net.UseTool(kind: string, payload: { [string]: any }): (boolean, string?, { [string]: any })
	local answer: any = send(kind, payload)
	return answer.Ok == true, answer.Message, answer
end

--- Says where the camera is, for the bots around it, or with nil that it is back with the character. Returns whether the server
--- takes that. Yields.
function Net.TellView(place: Vector3?): boolean
	return send("bots", if place then { X = place.X, Z = place.Z } else {}).Ok == true
end

--- Handles one kind of message from the server.
function Net.On(kind: string, handler: (payload: any) -> ())
	assert(not handlers[kind], `"{kind}" already has a handler`)
	handlers[kind] = handler
end

--- Stops handling one kind of message.
function Net.Off(kind: string)
	handlers[kind] = nil
end

--- Handles what comes on the stream of bots, together with others who do: the first byte says for whom it is. Returns a function that
--- stops it.
function Net.OnStream(handler: (packet: buffer) -> ()): () -> ()
	local connection: RBXScriptConnection? = nil
	local hasStopped = false
	task.spawn(function()
		-- A server that is older than this module never makes it, which is no reason to warn anybody.
		local stream = Keystone:WaitForChild(Disguise.Get("Stream"), math.huge) :: UnreliableRemoteEvent
		if not hasStopped then
			connection = stream.OnClientEvent:Connect(handler)
		end
	end)
	return function()
		hasStopped = true
		if connection then
			connection:Disconnect()
		end
	end
end

local function runWaiting()
	while waiting[1] and not Parts.IsBusy() do
		task.spawn((table.remove(waiting, 1) :: any).Run)
	end
end

--- Calls a function once all modules that were announced before are there. Everything goes in the order it came in.
function Net.WhenReady(action: () -> ())
	table.insert(waiting, { Run = action })
	runWaiting()
end

--- Handles a message as if it had just arrived: at once, or when the modules are there that it may need.
function Net.Deliver(kind: string, payload: any)
	local isEffect = kind == "effect" and type(payload) == "table"
	if isEffect and not payload.Enabled then
		-- What ends an effect needs nothing new and can't wait: a part that got lost can take minutes, and somebody would
		-- go on flying who isn't allowed to any more. It also ends one that hasn't started yet.
		for index = #waiting, 1, -1 do
			if waiting[index].Starts == payload.Name then
				table.remove(waiting, index)
			end
		end
	end
	local handler = handlers[kind]
	if handler and (EARLY[kind] or (isEffect and not payload.Enabled)) then
		handler(payload)
		return
	end
	table.insert(waiting, {
		Run = function()
			local late = handlers[kind]
			if late then
				late(payload)
			end
		end,
		Starts = if isEffect then payload.Name else nil,
	})
	runWaiting()
end

--- Starts delivering messages. Call once every handler is in place. Earlier ones were queued.
function Net.Listen()
	Parts.Idle:Connect(runWaiting)
	push.OnClientEvent:Connect(function(kind: string, payload: any)
		if kind == "parts" then
			local update = payload :: Types.PartsUpdate
			Parts.Expect(update.Names or {})
			if update.Drop then
				Parts.Drop(update.Drop)
			end
			return
		end
		Net.Deliver(kind, payload)
	end)
end

return Net
