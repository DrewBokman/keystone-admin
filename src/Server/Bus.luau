--!strict
--[[
	Messages between servers of the same experience.

	Delivery is best effort. Treat a message as a hint to re-read saved data wherever that is
	possible, so that a lost message only means a delay.
]]

local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")

local TOPIC = "Keystone"

local Bus = {}

local handlers: { [string]: (payload: any) -> () } = {}
local serverId = HttpService:GenerateGUID(false)

--- Handles messages of one kind from other servers. This server's own messages are not delivered to it.
function Bus.On(kind: string, handler: (payload: any) -> ())
	assert(not handlers[kind], `"{kind}" already has a handler`)
	handlers[kind] = handler
end

--- Sends a message to every other server. Yields. Returns whether it was accepted.
function Bus.Send(kind: string, payload: any?): boolean
	local ok = pcall(function()
		MessagingService:PublishAsync(TOPIC, { Kind = kind, From = serverId, Payload = payload })
	end)
	return ok
end

--- Starts listening. Safe to call where MessagingService is unavailable.
function Bus.Start()
	task.spawn(function()
		local ok, problem = pcall(function()
			MessagingService:SubscribeAsync(TOPIC, function(message)
				local data = message.Data
				if type(data) ~= "table" or data.From == serverId then
					return
				end
				local handler = handlers[data.Kind]
				if handler then
					handler(data.Payload)
				end
			end)
		end)
		if not ok and game.GameId ~= 0 then
			warn(`[Keystone] Messages from other servers are unavailable: {problem}`)
		end
	end)
end

return Bus
