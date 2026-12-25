--!strict
--[[
	Sends alerts one message after another, and never faster than Discord wants.

	All servers of the game share one webhook, and Discord allows it only a few messages. So alerts wait a moment for
	others and leave together, there is a pause after each message, and the pause grows while Discord says that it is too
	much. What can't be sent for long is left out and counted, and the next message says how many that were.

	Whoever adds an alert never waits for any of this.
]]

local Places = require(script.Parent.Parent.Parent.Places)
local Message = require(script.Parent.Message)
local Webhook = require(script.Parent.Webhook)

--- What became of the last request.
export type State = Webhook.Kind | "untried"

local Outbox = {}

--- Seconds that an alert waits for others.
local GATHER_SECONDS = 2
--- Seconds between two messages, and how long that can get while Discord limits us.
local PAUSE_SECONDS, MAX_PAUSE = 4, 60
--- Alerts that wait at most, and for how many seconds.
local MAX_WAITING = 80
local MAX_AGE = 900
--- Tries for one message while nothing answers, and the seconds after the first of them. They double each time.
local MAX_TRIES = 6
local RETRY_SECONDS = 2
--- Seconds until it is tried again after it couldn't work, if there is anything to post then. A webhook that Discord
--- doesn't know is never tried again by itself, because Discord locks out whoever does that.
local TRY_AGAIN: { [string]: number } = { missing = 300, off = 300, refused = 900, wrong = math.huge }
--- Seconds for what is left when the server closes. Roblox gives 30 to everything together.
local CLOSE_SECONDS = 12

local waiting: { Message.Alert } = {}
local leftOut = 0
local state: State = "untried"
--- os.clock until which nothing is sent because it can't work.
local closedUntil = -math.huge
--- os.clock from which on the next message goes out, and before which none may, not even the last one of a server.
local nextAt, blockedUntil = -math.huge, -math.huge
local pause = PAUSE_SECONDS
local isRunning = false
--- Goes up when everything that waits is dropped, so that what is on its way then doesn't come back.
local drops = 0
--- os.clock by which everything has to be done. Set when the server closes.
local deadline: number? = nil
--- What was said in the output already.
local said: { [string]: boolean } = {}

local PROBLEMS: { [string]: string } = {
	missing = "there is no address to post to",
	wrong = "Discord doesn't know the address of the webhook, so nothing is posted any more",
	off = "this game doesn't allow HTTP requests",
	refused = "Discord doesn't let this server in, so it is tried again later",
}

--- Keeps what became of a request. Says it in the output too, once, unless somebody is looking at the answer.
local function note(kind: Webhook.Kind, isSeen: boolean?)
	state = kind
	local problem = if isSeen then nil else PROBLEMS[kind]
	if problem and not said[kind] then
		said[kind] = true
		warn(`[Keystone] Discord alerts: {problem}. The Settings page says what to do.`)
	end
	if kind == "sent" then
		said = {}
	end
end

--- What became of the last request, whether it was an alert or a test.
function Outbox.GetState(): State
	return state
end

--- Seconds until Discord allows the next message.
function Outbox.GetWait(): number
	return math.max(0, blockedUntil - os.clock())
end

--- What messages say about this server.
local function describePlace(): Message.Place
	local id = string.match(game.JobId, "^%w+") or "in Studio"
	-- Nobody can follow a link into a private server.
	local isPublic = game.JobId ~= "" and game.PlaceId > 0 and game.PrivateServerId == ""
	return {
		Name = Places.GetName(game.PlaceId) or "This game",
		Server = id,
		Address = if isPublic
			then string.format(
				"https://www.roblox.com/games/start?placeId=%.0f&gameInstanceId=%s",
				game.PlaceId,
				game.JobId
			)
			else nil,
	}
end

--- Waits until a time by os.clock, or for less once the server closes. Yields.
local function waitUntil(time: number)
	while os.clock() < time and not deadline do
		task.wait(math.min(0.25, time - os.clock()))
	end
end

local function clear()
	leftOut += #waiting
	table.clear(waiting)
end

--- Takes the pause into account that somebody asked for.
local function takeTurn(answer: Webhook.Answer)
	local now = os.clock()
	if answer.Wait then
		blockedUntil = math.max(blockedUntil, now + answer.Wait)
	end
	if answer.Kind == "limited" then
		-- Every server hears the same, so they shouldn't all come back at once.
		pause = math.min(pause * 2, MAX_PAUSE)
		nextAt = blockedUntil + math.random() * pause / 4
	else
		if answer.Kind == "sent" then
			pause = math.max(PAUSE_SECONDS, pause * 0.75)
		end
		nextAt = now + pause
	end
end

--- Waits until the next message can go. A server that closes leaves out the pause, but nothing that it has to wait.
--- Returns false when there is no time for that any more. Yields.
local function awaitTurn(): boolean
	waitUntil(nextAt)
	while os.clock() < blockedUntil do
		local ends = deadline
		if ends and blockedUntil >= ends then
			return false
		end
		task.wait(math.min(0.25, blockedUntil - os.clock()))
	end
	local ends = deadline
	return not ends or os.clock() < ends
end

--- Sends the next message. Returns false when it makes no sense to go on. Yields.
local function sendNext(): boolean
	local tries = 0
	while awaitTurn() do
		-- Nobody needs to hear now what happened long ago.
		while waiting[1] and os.time() - waiting[1].At > MAX_AGE do
			table.remove(waiting, 1)
			leftOut += 1
		end
		if #waiting == 0 then
			return true
		end
		local alerts, lost = table.clone(waiting), leftOut
		local message, count = Message.Build(alerts, describePlace(), lost)
		-- Taken out while they are on their way, so that nothing can throw out what is sent.
		waiting = table.move(waiting, count + 1, #waiting, 1, {})
		leftOut = 0
		local before = drops
		local answer = Webhook.Post(message)
		takeTurn(answer)
		note(answer.Kind)
		if answer.Kind == "sent" then
			return true
		elseif drops ~= before then
			-- Nobody wants these any more, but maybe what came since.
			if TRY_AGAIN[answer.Kind] then
				closedUntil = os.clock() + TRY_AGAIN[answer.Kind]
				return false
			end
			return true
		elseif answer.Kind == "rejected" then
			-- The next ones may be fine.
			leftOut += lost + count
			return true
		end

		-- Back to where they were, before what came meanwhile.
		leftOut += lost
		waiting = table.move(waiting, 1, #waiting, count + 1, table.move(alerts, 1, count, 1, {}))
		while #waiting > MAX_WAITING do
			table.remove(waiting, 1)
			leftOut += 1
		end
		if TRY_AGAIN[answer.Kind] then
			closedUntil = os.clock() + TRY_AGAIN[answer.Kind]
			return false
		end
		if answer.Kind == "down" then
			tries += 1
			if tries >= MAX_TRIES then
				return false
			end
			blockedUntil = math.max(blockedUntil, os.clock() + RETRY_SECONDS * 2 ^ (tries - 1))
		end
	end
	return false
end

--- Sends everything that is waiting. Yields.
local function run()
	task.spawn(Places.Load)
	waitUntil(os.clock() + GATHER_SECONDS)
	while #waiting > 0 do
		if not sendNext() then
			clear()
		end
	end
end

--- Adds an alert. Doesn't yield and never raises.
function Outbox.Add(alert: Message.Alert)
	if os.clock() < closedUntil then
		leftOut += 1
		return
	end
	table.insert(waiting, alert)
	if #waiting > MAX_WAITING then
		-- The oldest of those that matter least.
		local least = 1
		for index, other in waiting do
			if Message.WeightOf(other) < Message.WeightOf(waiting[least]) then
				least = index
			end
		end
		table.remove(waiting, least)
		leftOut += 1
	end
	if not isRunning then
		isRunning = true
		task.spawn(function()
			local ok = pcall(run)
			isRunning = false
			if not ok then
				-- Without the error itself, since nobody knows what is in it.
				warn("[Keystone] Discord alerts: something went wrong, so some were left out.")
				clear()
			end
		end)
	end
end

--- Sends one message right away, whatever went wrong before, and looks up the address again. While Discord wants
--- a pause it sends nothing and says so. Yields.
function Outbox.SendNow(build: (place: Message.Place) -> { [string]: any }): Webhook.Answer
	if Outbox.GetWait() > 0 then
		return { Kind = "limited", Wait = Outbox.GetWait() }
	end
	Places.Load()
	Webhook.Forget()
	local answer = Webhook.Post(build(describePlace()))
	takeTurn(answer)
	note(answer.Kind, true)
	closedUntil = if TRY_AGAIN[answer.Kind] then os.clock() + TRY_AGAIN[answer.Kind] else -math.huge
	return answer
end

--- Forgets what is known about the webhook, so that it is tried again.
function Outbox.Reopen()
	closedUntil = -math.huge
end

--- Forgets everything that waits, without a word about it. For when alerts are turned off.
function Outbox.Drop()
	drops += 1
	leftOut = 0
	table.clear(waiting)
end

--- Starts sending what is left when the server closes.
function Outbox.Start()
	game:BindToClose(function()
		local ends = os.clock() + CLOSE_SECONDS
		deadline = ends
		while isRunning and os.clock() < ends do
			task.wait()
		end
	end)
end

return Outbox
