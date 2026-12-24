--!nonstrict
-- Client and server logs, one entry per line

local LogService = game:GetService("LogService")

local Batch = require(script.Parent.Parent.Core.Batch)
local Server = require(script.Parent.Server)
local State = require(script.Parent.Parent.Core.State)

local LIMIT = 2000
local LINE_LIMIT = 100
local UPDATE_INTERVAL = 0.1

local Logs = {}
Logs.__index = Logs

--- Collects logs until the scope is destroyed
function Logs.new(scope)
	local self = setmetatable({
		Client = State.value({}),
		Server = State.value({}),
		_changed = {},
		_entries = { Client = {}, Server = {} },
	}, Logs)

	self._update = Batch(scope, UPDATE_INTERVAL, function()
		for context in self._changed do
			local entries = self._entries[context]
			-- Trim here, there can be a lot of messages
			if #entries > LIMIT then
				entries = table.move(entries, #entries - LIMIT + 1, #entries, 1, {})
				self._entries[context] = entries
			end
			(self :: any)[context]:set(table.clone(entries))
		end
		table.clear(self._changed)
	end)

	for _, log in LogService:GetLogHistory() do
		self:_add("Client", log.message, log.messageType, log.timestamp)
	end
	scope:Connect(LogService.MessageOut, function(message, messageType)
		self:_add("Client", message, messageType, os.time())
	end)

	task.spawn(function()
		local pending, latest = {}, nil
		local function add(logs)
			for _, log in logs do
				-- Those sent around the same time as the history can be in both
				if log.id > latest then
					latest = log.id
					self:_add("Server", log.message, log.messageType, log.timestamp)
				end
			end
		end
		Server.listen(scope, "dexlog", function(logs)
			if latest then
				add(logs)
			else
				table.insert(pending, logs)
			end
		end)
		local ok, history = Server.invoke("GetServerLogHistory")
		latest = 0
		add(if ok and type(history) == "table" then history else {})
		for _, logs in pending do
			add(logs)
		end
	end)
	return self
end

function Logs:_add(context, message, messageType, timestamp)
	local entries = self._entries[context]
	local time = os.date("%H:%M:%S", timestamp)
	for index, text in string.split(string.gsub(message, "\r", ""), "\n") do
		if index > LINE_LIMIT then
			break
		end
		table.insert(entries, {
			Message = message,
			Text = text,
			Time = if index == 1 then time else "",
			Type = messageType,
		})
	end
	self._changed[context] = true
	self._update()
end

--- Adds a message of Dex itself, which isn't in the logs of Roblox.
function Logs:Add(context: string, message: string, messageType: Enum.MessageType)
	self:_add(context, message, messageType, os.time())
end

function Logs:Clear(context: string)
	self._entries[context] = {}
	self._changed[context] = true
	self._update()
end

return Logs
