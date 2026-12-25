--!strict
--[[
	Tells staff what the anti-cheat found, and keeps it in the log. Never the player, except that they were moved
	back or stopped, so that somebody it happens to by mistake can say so.

	Staff hear of a player when their score gets high, or right away from checks that are there to be told about.
	Several about one player within a minute become one.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Calibration = require(script.Parent.Calibration)
local Checks = require(script.Parent.Checks)
local Log = require(Server.Log)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Score = require(script.Parent.Score)
local Settings = require(Server.Settings)
local States = require(Server.Services.Undo.States)
local Types = require(script.Parent.Types)
local Views = require(Server.Parent.Shared.AntiCheatTypes)

type CheckId = Types.CheckId

local Notices = {}

--- For what is told about a check rather than a player.
local TITLE = "Anti-cheat"
--- Seconds that a notice stays on the screen, unless it is about a high score. That one stays until somebody has seen it.
local SHOWN_SECONDS = 10
--- Between two notices about one player.
local MIN_SECONDS = 60
--- A score that stays high is only told again after this time, or once it rose by so many points.
local AGAIN_SECONDS = 300
local AGAIN_POINTS = 15
--- One mistake alone never makes a score worth telling.
local MIN_INCIDENTS = 3
--- Checks that one notice names, and players.
local MAX_NAMED = 3
local MAX_NAMES = 6
--- Wait after a role is known, so that a notice doesn't come before the interface.
local ARRIVE_SECONDS = 5

--- What is still to be told about a player, by check in the order they came.
type Waiting = { Player: Player, Order: { CheckId }, Texts: { [CheckId]: string } }

local waiting: { [number]: Waiting } = {}
--- By user ID: when staff were told last, and for which score.
local told: { [number]: { At: number, ScoreAt: number, Score: number } } = {}
--- By user ID: when a notice about somebody reached anyone, in Unix time.
local seen: { [number]: number } = {}
--- By user ID: when staff were told that putting them back doesn't help.
local spent: { [number]: number } = {}
--- By user ID of those who don't want to be told in this server.
local muted: { [number]: boolean } = {}
--- Notices by hour of os.clock.
local counts: { [number]: number } = {}

--- "Bob", or "Bob (@bob123)" when their display name is something else.
function Notices.GetName(player: { Name: string, DisplayName: string }): string
	return if player.DisplayName == player.Name then player.Name else `{player.DisplayName} (@{player.Name})`
end

--- Turns notices on or off for one member of staff, for as long as this server runs.
function Notices.SetAlerts(player: Player, isOn: boolean)
	muted[player.UserId] = if isOn then nil else true
end

States.Define("Alerts", {
	Of = "self",
	Noun = "your notices",
	Read = function(userId: number)
		return { IsMuted = muted[userId] }
	end,
	Put = function(userId: number, _, before: boolean?)
		muted[userId] = before
		return true
	end,
})

--- Whether somebody is told about what the anti-cheat finds.
function Notices.HasAlerts(player: Player): boolean
	return not muted[player.UserId] and Permissions.Has(player, "anticheat.alerts")
end

--- Notices in this server in the last 24 hours.
function Notices.CountToday(): number
	local total = 0
	for hour, count in counts do
		if os.clock() // 3600 - hour < 24 then
			total += count
		end
	end
	return total
end

--- Shows a notice about a player to everyone who wants them, except to that player. Returns whether anyone was there.
local function show(subject: Player, title: string, text: string, isUrgent: boolean): boolean
	local hour = os.clock() // 3600
	counts[hour] = (counts[hour] or 0) + 1
	counts[hour - 24] = nil
	local notice: Views.Notice = {
		Kind = "warning",
		Title = title,
		Text = text,
		Duration = SHOWN_SECONDS,
		UserId = subject.UserId,
		IsUrgent = isUrgent,
	}
	local isSeen = false
	for _, player in Players:GetPlayers() do
		if player ~= subject and Notices.HasAlerts(player) then
			Network.Push(player, "toast", notice)
			isSeen = true
		end
	end
	return isSeen
end

local function upperFirst(text: string): string
	return (string.gsub(text, "^%l", string.upper))
end

--- "4 times in a minute", or nil when it was only once.
local function describeTimes(record: Score.Record, check: CheckId): string?
	local times = Score.CountRecent(record, 60, check)
	return if times > 1 then `{times} times in a minute` else nil
end

local function send(userId: number)
	local entry = waiting[userId]
	waiting[userId] = nil
	if not entry then
		return
	end
	local record = Score.Find(userId)
	local parts = {}
	for index, check in entry.Order do
		if index > MAX_NAMED then
			table.insert(parts, `and {#entry.Order - MAX_NAMED} more`)
			break
		end
		local times = if record then describeTimes(record, check) else nil
		table.insert(
			parts,
			`{string.lower(Checks.All[check].Name)}: {entry.Texts[check]}{if times then `, {times}` else ""}`
		)
	end
	local text = table.concat(parts, "; ")
	local total = if record then (Score.Sum(record)) else 0
	if total >= 1 then
		text ..= `. Score {math.round(total)}`
	end
	if record and record.Back > 0 then
		text ..= `. Put back {if record.Back == 1 then "once" else `{record.Back} times`}`
	end
	text ..= "."

	local before = told[userId]
	told[userId] = {
		At = os.clock(),
		ScoreAt = if before then before.ScoreAt else -math.huge,
		Score = if before then before.Score else 0,
	}
	Log.Add("anticheat", entry.Player, upperFirst(text))
	-- Everything is in the log and on the page. On the screen the clearest is enough.
	local isHigh = total >= Settings.AntiCheat.NoticeAt
	local more = #entry.Order - 1
	local isSeen = show(
		entry.Player,
		`{Notices.GetName(entry.Player)} {if isHigh then "may be cheating" else "did something odd"}`,
		upperFirst(parts[1])
			.. (if more > 0
				then `, and {if more == 1 then "one other thing" else `{more} other things`}`
				else "")
			.. ".",
		isHigh
	)
	if isSeen then
		seen[userId] = os.time()
	end
end

--- When staff who were here were told about somebody last, in Unix time, or nil.
function Notices.GetToldAt(userId: number): number?
	return seen[userId]
end

--- Starts over with somebody whose points were cleared, so that staff hear of it when the score gets high again.
function Notices.Forget(userId: number)
	waiting[userId], told[userId], spent[userId], seen[userId] = nil, nil, nil, nil
end

--- Tells everyone who has anticheat.alerts and didn't turn them off, and adds to the "anticheat" log. The text is
--- in Keystone's words and says what the player did: "called something that nothing uses". Several about one
--- player within a minute become one.
function Notices.Tell(player: Player, check: CheckId, text: string)
	local userId = player.UserId
	local entry = waiting[userId]
	if not entry then
		entry = { Player = player, Order = {}, Texts = {} }
		waiting[userId] = entry
		local last = told[userId]
		-- Deferred, so that what comes in the same moment is told together.
		task.delay(if last then math.max(0, last.At + MIN_SECONDS - os.clock()) else 0, send, userId)
	end
	if not entry.Texts[check] then
		table.insert(entry.Order, check)
	end
	entry.Texts[check] = text
end

--- Tells the same people right away, for what was done to a player. The text starts after their name.
function Notices.TellNow(player: Player, text: string)
	Log.Add("anticheat", player, `{upperFirst(text)}.`)
	show(player, Notices.GetName(player), `{upperFirst(text)}.`, false)
end

--- Tells the same people something that isn't about one player.
function Notices.TellAll(text: string)
	for _, player in Players:GetPlayers() do
		if Notices.HasAlerts(player) then
			Network.Toast(player, text, "warning", TITLE)
		end
	end
end

--- Tells them that a player goes on although they were put back and held as often as anyone is. Without it, giving up
--- would look like it had stopped.
function Notices.TellSpent(player: Player)
	local now = os.clock()
	local last = spent[player.UserId]
	if last and now - last < AGAIN_SECONDS then
		return
	end
	spent[player.UserId] = now
	Notices.TellNow(
		player,
		"goes on although they were put back and held several times. Only a kick stops them now"
	)
end

--- Adds to the "anticheat" log without telling anyone.
function Notices.Note(player: Player, _check: CheckId, text: string)
	Log.Add("anticheat", player, upperFirst(text))
end

--- Tells everyone with alerts, and those who may configure the anti-cheat, that a check does nothing for a while because
--- it went off for these players. Only somebody who looks at them can tell whether they did it together, on purpose.
local function tellSuspended(text: string, players: { Player })
	local names: { string } = {}
	for index, player in players do
		if index > MAX_NAMES then
			table.insert(names, `{#players - MAX_NAMES} more`)
			break
		end
		table.insert(names, Notices.GetName(player))
	end
	text ..= ` It was {table.concat(names, ", ")}.`
	for _, player in Players:GetPlayers() do
		if
			Permissions.Has(player, "anticheat.configure")
			or (Notices.HasAlerts(player) and not table.find(players, player))
		then
			Network.Toast(player, text, "warning", TITLE)
		end
	end
end

--- Tells those who may configure the anti-cheat something about a check. Returns whether anyone was there.
local function tellOwners(text: string): boolean
	local isTold = false
	for _, player in Players:GetPlayers() do
		if Permissions.Has(player, "anticheat.configure") then
			Network.Toast(player, text, "info", TITLE)
			isTold = true
		end
	end
	return isTold
end

--- What is missing until staff are told about a player's score, in words. Empty when nothing is.
function Notices.GetMissing(record: Score.Record?): { string }
	local total = if record then (Score.Sum(record)) else 0
	local incidents = if record then Score.CountRecent(record, 600) else 0
	local missing: { string } = {}
	if total < Settings.AntiCheat.NoticeAt then
		table.insert(missing, `{math.ceil(Settings.AntiCheat.NoticeAt - total)} more points`)
	end
	if incidents < MIN_INCIDENTS then
		table.insert(missing, `{MIN_INCIDENTS - incidents} more incidents within 10 minutes`)
	end
	return missing
end

--- Looks at a score that just rose.
local function onNoted(incident: Types.Incident)
	local player, check = incident.Player, incident.Check
	-- By the mode it comes with, so that a check which is there to be told about still is when it may do more here.
	-- One incident of the others says little.
	if Calibration.GetMode(check) == "notice" or Checks.All[check].Mode ~= "correct" then
		Notices.Tell(player, check, Checks.Describe(incident))
		return
	end
	local record = Score.Find(player.UserId)
	if not record or #Notices.GetMissing(record) > 0 then
		return
	end
	local total = Score.Sum(record)
	local before = told[player.UserId]
	local now = os.clock()
	if before and now - before.ScoreAt < AGAIN_SECONDS and total < before.Score + AGAIN_POINTS then
		return
	end
	told[player.UserId] = { At = if before then before.At else -math.huge, ScoreAt = now, Score = total }
	-- What gave the most, with the clearest incident of each.
	local tallies = Score.GetTallies(record)
	local order: { CheckId } = {}
	for id, points in tallies do
		if points >= 1 then
			table.insert(order, id)
		end
	end
	table.sort(order, function(a, b)
		return tallies[a] > tallies[b]
	end)
	for _, id in order do
		for index = #record.Entries, 1, -1 do
			local entry = record.Entries[index]
			if entry.Check == id and entry.Verdict == "counted" then
				Notices.Tell(player, id, Checks.Describe(entry.Worst))
				break
			end
		end
	end
end

--- Starts telling staff about scores that got high.
function Notices.Start()
	Score.Noted:Connect(onNoted)
	Score.Undone:Connect(function(player, outcome, count)
		if outcome == "held" then
			-- Every time, or somebody would stand still without knowing why.
			Network.Toast(
				player,
				"You were stopped for a moment because of how you moved. If that was a mistake, tell staff.",
				"info"
			)
		elseif count == 2 then
			Network.Toast(player, "You were moved back.", "info")
		end
	end)
	Calibration.Told:Connect(function(news)
		if news.Players then
			tellSuspended(news.Text, news.Players)
		elseif tellOwners(news.Text) and news.Kind == "question" then
			Calibration.NoteAsked(news.Check)
		end
	end)
	-- Questions that came up while nobody was there to answer them.
	Permissions.RoleChanged:Connect(function(player)
		task.wait(ARRIVE_SECONDS)
		if player.Parent ~= Players or not Permissions.Has(player, "anticheat.configure") then
			return
		end
		for _, check in Calibration.GetUnasked() do
			local question = Calibration.GetQuestion(check)
			if question then
				Network.Toast(player, question, "info", TITLE)
				Calibration.NoteAsked(check)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		-- What is still waiting is told, since they may be gone because of it.
		if waiting[player.UserId] then
			send(player.UserId)
		end
	end)
end

return Notices
