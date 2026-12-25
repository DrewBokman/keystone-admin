--!strict
--- Messages to players and control over this server.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Alerts = require(Server.Services.Alerts)
local Bus = require(Server.Bus)
local Disguise = require(Server.Parent.Shared.Disguise)
local Duration = require(Server.Parent.Shared.Duration)
local Filter = require(Server.Filter)
local Format = require(Server.Format)
local Moderation = require(Server.Services.Moderation)
local Network = require(Server.Network)
local Registry = require(Server.Registry)
local States = require(Server.Services.Undo.States)

type Context = Registry.Context

local MAX_MESSAGE = 300
--- MessagingService accepts 1 kB in all. This leaves room for the name and the envelope.
local MAX_BROADCAST_BYTES = 700
local MAX_NAME_BYTES = 80

--- What people see when they are removed because the server is shutting down.
local closingMessage: string? = nil
--- Set on Workspace while a countdown runs: when it ends, on the clock all devices share.
--- Client/Shell/Countdown.luau shows it.
local COUNTDOWN = Disguise.Get("Keystone_Countdown")
--- How long "Time is up" stays on screen, in seconds.
local COUNTDOWN_LINGER = 3

--- Starts a countdown that ends at a time of Workspace:GetServerTimeNow, in place of the one before.
local function countDown(ends: number)
	Workspace:SetAttribute(COUNTDOWN, ends)
	task.delay(ends - Workspace:GetServerTimeNow() + COUNTDOWN_LINGER, function()
		-- Another countdown may have replaced this one.
		if Workspace:GetAttribute(COUNTDOWN) == ends then
			Workspace:SetAttribute(COUNTDOWN, nil)
		end
	end)
end

States.Define("Countdown", {
	Of = "server",
	Noun = "the countdown",
	Read = function()
		return { Ends = Workspace:GetAttribute(COUNTDOWN) }
	end,
	Put = function(_, _, before: number?)
		if not before then
			Workspace:SetAttribute(COUNTDOWN, nil)
			return true
		elseif before <= Workspace:GetServerTimeNow() then
			return false, "The countdown would be over by now."
		end
		countDown(before)
		return true
	end,
})

--- Seconds a message stays up, depending on how long it takes to read.
local function readingTime(text: string): number
	return math.clamp(3 + #text / 14, 5, 20)
end

--- Filters a message that others will read, at most one a minute. Stops the command when that isn't
--- possible.
local function submit(context: Context, text: string): string
	if not string.find(text, "%S") then
		context:Fail("Write a message first.")
	end
	local filtered, problem = Filter.Submit(context.Executor, text)
	if not filtered then
		context:Fail(problem :: string)
	end
	return filtered :: string
end

local function announce(text: string, from: string, title: string)
	Network.Announce(Players:GetPlayers(), {
		Title = title,
		Text = text,
		From = from,
		Duration = readingTime(text),
	})
end

-- The sending server has checked permission and filtered the text. Only the shape is checked
-- here, so that nothing malformed or oversized reaches players.
Bus.On("broadcast", function(payload)
	if type(payload) ~= "table" then
		return
	end
	local text, from = payload.Text, payload.From
	if type(text) ~= "string" or #text > MAX_BROADCAST_BYTES or not utf8.len(text) then
		return
	end
	if type(from) ~= "string" or #from > MAX_NAME_BYTES or not utf8.len(from) then
		return
	end
	announce(text, from, "Announcement to all servers")
end)

Players.PlayerAdded:Connect(function(player)
	if closingMessage then
		player:Kick(closingMessage)
	end
end)

return Registry.AllowUnattended({
	{
		Name = "announce",
		Category = "Server",
		WritesText = true,
		Description = "Shows a large message to everyone in this server.",
		Args = {
			{ Name = "text", Type = "text", MaxLength = MAX_MESSAGE },
		},
		Undo = { Never = "People have read it already." },
		Run = function(context: Context, text: string)
			announce(submit(context, text), Format.Sender(context.Executor), "Announcement")
			return "Announcement sent."
		end,
	},
	{
		Name = "broadcast",
		Category = "Server",
		WritesText = true,
		Description = "Shows a large message to everyone in every server.",
		Dangerous = true,
		Args = {
			{ Name = "text", Type = "text", MaxLength = MAX_MESSAGE },
		},
		Undo = { Never = "People have read it already." },
		Run = function(context: Context, text: string)
			if #text > MAX_BROADCAST_BYTES then
				context:Fail("That message is too long to send to other servers. Shorten it.")
			end
			local filtered = submit(context, text)
			local from = Format.Sender(context.Executor)
			if not Bus.Send("broadcast", { Text = filtered, From = from }) then
				Filter.TakeBack(context.Executor)
				context:Fail("Other servers can't be reached right now. Use announce for this server only.")
			end
			announce(filtered, from, "Announcement to all servers")
			return "Announcement sent to every server."
		end,
	},
	{
		Name = "message",
		Category = "Server",
		WritesText = true,
		Description = "Shows a notice from the staff to the players you choose. They can't answer it.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "text", Type = "text", MaxLength = MAX_MESSAGE },
		},
		Undo = { Never = "People have read it already." },
		Run = function(context: Context, players: { Player }, text: string)
			local filtered = submit(context, text)
			Network.Announce(players, {
				Title = "Notice from the staff",
				Text = filtered,
				From = Format.Sender(context.Executor),
				Duration = readingTime(filtered),
				Sound = "Message",
			})
			return `Message sent to {Format.Players(players)}.`
		end,
	},
	{
		Name = "countdown",
		Category = "Server",
		Description = "Counts down on everyone's screen. A new one replaces it.",
		Args = {
			{ Name = "seconds", Type = "integer", Min = 1, Max = 600 },
		},
		Undo = { "Countdown" },
		Run = function(_: Context, seconds: number)
			countDown(Workspace:GetServerTimeNow() + seconds)
			return `Started a countdown of {Duration.Format(seconds)}.`
		end,
	},
	{
		Name = "stopcountdown",
		Category = "Server",
		Description = "Stops the countdown.",
		Undo = { "Countdown" },
		Run = function(context: Context)
			if not Workspace:GetAttribute(COUNTDOWN) then
				context:Nothing("There is no countdown running.")
			end
			Workspace:SetAttribute(COUNTDOWN, nil)
			return "Stopped the countdown."
		end,
	},
	{
		Name = "shutdown",
		Category = "Server",
		Description = "Removes everyone and closes this server.",
		Dangerous = true,
		Args = {
			{ Name = "reason", Type = "text", Optional = true, MaxLength = 200 },
		},
		Undo = { Never = "The server is closing." },
		Run = function(context: Context, reason: string?)
			local message = "This server was shut down."
			local shown: string? = nil
			if reason and string.find(reason, "%S") then
				if Moderation.IsMuted(context.Executor) then
					context:Fail("You are muted, so others can't see what you write.")
				end
				-- Like other reasons it doesn't need the minute, and nobody is left to answer it.
				local filtered, problem = Filter.ForBroadcast(context.Executor, reason)
				if not filtered then
					context:Fail(`{problem} It works right away without a reason.`)
				end
				message ..= ` Reason: {filtered}`
				shown = filtered
			end
			-- Set first, so nobody can slip back in while the others are being removed.
			closingMessage = message
			-- Goes out while the server closes.
			Alerts.Post("Shutdown", {
				By = context.Executor,
				Reason = shown,
				Fields = { { Name = "Players", Value = tostring(#Players:GetPlayers()) } },
			})
			for _, player in Players:GetPlayers() do
				player:Kick(message)
			end
			return nil
		end,
	},
}, { "broadcast" })
