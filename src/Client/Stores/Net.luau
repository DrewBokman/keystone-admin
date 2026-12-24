--!strict
--- Talks to Server/Network.luau.

local Keystone = script.Parent.Parent.Parent
local Types = require(Keystone.Shared.Types)

local Net = {}

local request = Keystone:WaitForChild("Request") :: RemoteFunction
local push = Keystone:WaitForChild("Push") :: RemoteEvent

local handlers: { [string]: (payload: any) -> () } = {}

local function send(kind: string, payload: any?): any
	local ok, result = pcall(function()
		return request:InvokeServer(kind, payload)
	end)
	if not ok or type(result) ~= "table" then
		return { Ok = false, Message = "The server didn't answer. Try again." }
	end
	return result
end

--- Connects to the server. Returns nil and a reason when that fails. Yields.
function Net.Hello(): ({ Catalog: Types.Catalog, Effects: { Types.EffectUpdate } }?, string?)
	local response = send("hello")
	if not response.Ok then
		return nil, response.Message
	end
	return response, nil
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

--- Reads or changes the settings of the experience, for whoever may. Server/Configure.luau lists the actions.
--- Returns false and a reason only when there was no usable answer, so a save that was refused is in the data. Yields.
function Net.Settings(action: string, params: { [string]: any }?): (boolean, any)
	local response = send("settings", { Action = action, Params = params or {} })
	return response.Ok, if response.Ok then response.Data else response.Message
end

--- Handles one kind of message from the server.
function Net.On(kind: string, handler: (payload: any) -> ())
	assert(not handlers[kind], `"{kind}" already has a handler`)
	handlers[kind] = handler
end

--- Starts delivering messages. Call once every handler is in place. Earlier ones were queued.
function Net.Listen()
	push.OnClientEvent:Connect(function(kind: string, payload: any)
		local handler = handlers[kind]
		if handler then
			handler(payload)
		end
	end)
end

return Net
