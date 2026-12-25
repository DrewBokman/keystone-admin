--!strict
--[[
	Votes that all players take part in. One poll runs at a time.

	Everyone is sent the poll with their own vote. How many voted for what goes only to those whose
	role may start polls while it runs, and to everyone when it is over. Votes are counted here,
	one for each user ID, so rejoining doesn't give anyone a second one.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local States = require(script.Parent.Undo.States)
local Types = require(Server.Parent.Shared.Types)

type Running = {
	Id: number,
	Question: string,
	Options: { string },
	From: string,
	--- User ID of who started it. Not shown to anybody.
	By: number?,
	--- When it ends, on the clock that all devices share.
	Ends: number,
	--- Option by user ID.
	Votes: { [number]: number },
	--- Whether staff are about to be sent new counts.
	Queued: boolean,
}

export type Outcome = { Question: string, Options: { string }, Counts: { number }, Total: number }

--- Most often that counts are sent, in seconds.
local COUNT_INTERVAL = 0.5

local Poll = {}

local current: Running? = nil
local lastId = 0

local function count(poll: Running): ({ number }, number)
	local counts = table.create(#poll.Options, 0)
	local total = 0
	for _, option in poll.Votes do
		counts[option] += 1
		total += 1
	end
	return counts, total
end

local function mayStart(player: Player): boolean
	local command = Registry.Find("poll")
	return command ~= nil and Permissions.Has(player, command.Permission)
end

local function send(player: Player, poll: Running, isOver: boolean, isNew: boolean?)
	local update: Types.PollUpdate = {
		Id = poll.Id,
		Question = poll.Question,
		Options = poll.Options,
		From = poll.From,
		Ends = poll.Ends,
		IsOver = isOver,
		IsNew = isNew,
		Choice = poll.Votes[player.UserId],
		Counts = if isOver or mayStart(player) then (count(poll)) else nil,
	}
	Network.Push(player, "poll", update)
end

--- Sends staff the new counts, once for any number of votes in a short time.
local function queueCounts(poll: Running)
	if poll.Queued then
		return
	end
	poll.Queued = true
	task.delay(COUNT_INTERVAL, function()
		poll.Queued = false
		if current ~= poll then
			return
		end
		for _, player in Players:GetPlayers() do
			if mayStart(player) then
				send(player, poll, false)
			end
		end
	end)
end

--- Ends the poll and shows everyone the result. Returns nil when there is none.
function Poll.Finish(): Outcome?
	local poll = current
	current = nil
	if not poll then
		return nil
	end
	for _, player in Players:GetPlayers() do
		send(player, poll, true)
	end
	local counts, total = count(poll)
	return { Question = poll.Question, Options = poll.Options, Counts = counts, Total = total }
end

--- Starts a poll. The texts must already be filtered. Returns false when another is running.
function Poll.Start(
	from: string,
	question: string,
	options: { string },
	seconds: number,
	by: Player?
): boolean
	if current then
		return false
	end
	lastId += 1
	local poll: Running = {
		Id = lastId,
		Question = question,
		Options = options,
		From = from,
		By = if by then by.UserId else nil,
		Ends = Workspace:GetServerTimeNow() + seconds,
		Votes = {},
		Queued = false,
	}
	current = poll
	for _, player in Players:GetPlayers() do
		send(player, poll, false, true)
	end
	task.delay(seconds, function()
		if current == poll then
			Poll.Finish()
		end
	end)
	return true
end

function Poll.IsRunning(): boolean
	return current ~= nil
end

--- Whether somebody started the poll that runs.
function Poll.IsBy(player: Player): boolean
	return current ~= nil and current.By == player.UserId
end

--- Counts a vote, instead of an earlier one of the same person. Returns the option's text, or nil
--- and a reason.
function Poll.Vote(player: Player, option: number): (string?, string?)
	local poll = current
	if not poll then
		return nil, "There is no poll to vote in."
	end
	local text = poll.Options[option]
	if not text then
		return nil, `This poll has {#poll.Options} options.`
	end
	if poll.Votes[player.UserId] ~= option then
		poll.Votes[player.UserId] = option
		send(player, poll, false)
		queueCounts(poll)
	end
	return text, nil
end

Players.PlayerAdded:Connect(function(player)
	if current then
		Permissions.AwaitRole(player)
		local poll = current
		if poll then
			send(player, poll, false)
		end
	end
end)

States.DefineShow("Poll", function()
	return current
end, Poll.Finish)

return Poll
