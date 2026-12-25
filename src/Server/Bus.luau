--!strict
--[[
	Messages between servers of the same experience.

	Delivery is best effort. Treat a message as a hint to re-read saved data wherever that is
	possible, so that a lost message only means a delay.

		Bus.Send("roles")                                 to every other server
		Bus.Tell(serverId, "calls", { Key = key })        to one, which costs the others nothing
		Bus.Ask(serverId, "look", { UserId = 156 }, 4)    to one that answers, see Bus.Answer

	A message holds 1 kB at most. Handlers check what arrives like anything else from outside.
]]

local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")

local TOPIC = "Keystone"
--- Topic of one server, with its ID behind it.
local OWN_TOPIC = "Keystone:"
--- Longest ID of a server or a question that is taken from a message.
local MAX_ID = 64
--- Seconds until it is tried again to listen to the others. Twice as long after each failure, up to the second number.
local RETRY_SECONDS, MAX_RETRY_SECONDS = 5, 300

type Message = {
	Kind: string,
	From: string,
	Payload: any?,
	--- Number of a question, or of the one that it answers.
	Ask: string?,
	Reply: string?,
}

local Bus = {}

local handlers: { [string]: (payload: any, from: string) -> () } = {}
local answers: { [string]: (payload: any, from: string) -> any } = {}
--- What came back, by the number of the question.
local waiting: { [string]: (payload: any) -> () } = {}
--- Why this server doesn't hear what is sent to a topic.
local problems: { [string]: string } = {}

--- What the others call this server. Its JobId, which is also what a teleport needs.
Bus.Id = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

--- Handles messages of one kind from other servers. This server's own messages are not delivered to it. The handler also
--- gets the ID of the server that sent it.
function Bus.On(kind: string, handler: (payload: any, from: string) -> ())
	assert(not handlers[kind], `"{kind}" already has a handler`)
	handlers[kind] = handler
end

--- Answers questions of one kind from other servers. The answer has to fit into a message as well. Nil is an answer that
--- says nothing. May yield.
function Bus.Answer(kind: string, answer: (payload: any, from: string) -> any)
	assert(not answers[kind], `"{kind}" already has an answer`)
	answers[kind] = answer
end

local function publish(topic: string, message: Message): boolean
	local ok = pcall(function()
		MessagingService:PublishAsync(topic, message)
	end)
	return ok
end

--- Sends a message to every other server. Yields. Returns whether it was accepted.
function Bus.Send(kind: string, payload: any?): boolean
	return publish(TOPIC, { Kind = kind, From = Bus.Id, Payload = payload })
end

--- Sends a message to one other server. Yields. Returns whether it was accepted, which it also is when that server is gone.
function Bus.Tell(serverId: string, kind: string, payload: any?): boolean
	return publish(OWN_TOPIC .. serverId, { Kind = kind, From = Bus.Id, Payload = payload })
end

--- Asks one other server. Yields until it answers, for so many seconds at most. The first result is false when nothing came:
--- it can be gone, or the message got lost.
function Bus.Ask(serverId: string, kind: string, payload: any?, seconds: number): (boolean, any)
	local id = HttpService:GenerateGUID(false)
	local thread = coroutine.running()
	local isWaiting = true
	local isAsked = false
	local early: { any }? = nil
	waiting[id] = function(answer)
		waiting[id] = nil
		if not isWaiting then
			return
		end
		isWaiting = false
		if isAsked then
			task.spawn(thread, true, answer)
		else
			early = { answer }
		end
	end
	local ok = publish(OWN_TOPIC .. serverId, { Kind = kind, From = Bus.Id, Payload = payload, Ask = id })
	if early then
		return true, early[1]
	elseif not ok then
		isWaiting = false
		waiting[id] = nil
		return false, nil
	end
	isAsked = true
	task.delay(seconds, function()
		if isWaiting then
			isWaiting = false
			waiting[id] = nil
			task.spawn(thread, false, nil)
		end
	end)
	return coroutine.yield()
end

--- Why messages from other servers don't arrive here, or nil when nothing is known to be wrong.
function Bus.GetProblem(): string?
	local _, problem = next(problems)
	return problem
end

local function isId(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_ID
end

local function receive(message: any)
	local data = message.Data
	if type(data) ~= "table" or data.From == Bus.Id or not isId(data.From) then
		return
	elseif data.Reply ~= nil then
		local take = if isId(data.Reply) then waiting[data.Reply] else nil
		if take then
			take(data.Payload)
		end
		return
	elseif type(data.Kind) ~= "string" then
		return
	elseif data.Ask ~= nil then
		local answer = answers[data.Kind]
		if answer and isId(data.Ask) then
			local result = answer(data.Payload, data.From)
			publish(
				OWN_TOPIC .. data.From,
				{ Kind = data.Kind, From = Bus.Id, Payload = result, Reply = data.Ask }
			)
		end
		return
	end
	local handler = handlers[data.Kind]
	if handler then
		handler(data.Payload, data.From)
	end
end

--- Listens to a topic, trying again until that works. Yields.
local function listen(topic: string)
	local pause = RETRY_SECONDS
	--- Which attempt messages come from. Roblox can answer with an error although it did begin, and with a second one that
	--- works everything would arrive twice.
	local source: number? = nil
	local attempt = 0
	while true do
		attempt += 1
		local this = attempt
		local ok, reason = pcall(function()
			MessagingService:SubscribeAsync(topic, function(message: any)
				source = source or this
				if source == this then
					receive(message)
				end
			end)
		end)
		if ok then
			problems[topic] = nil
			return
		end
		local isNew = problems[topic] == nil
		problems[topic] = tostring(reason)
		if game.GameId == 0 then
			-- An unpublished place has no other servers.
			return
		elseif isNew then
			warn(`[Keystone] Messages from other servers are unavailable. It is tried again: {reason}`)
		end
		task.wait(pause)
		pause = math.min(pause * 2, MAX_RETRY_SECONDS)
	end
end

--- Starts listening. Safe to call where MessagingService is unavailable.
function Bus.Start()
	for _, topic in { TOPIC, OWN_TOPIC .. Bus.Id } do
		task.spawn(listen, topic)
	end
end

return Bus
