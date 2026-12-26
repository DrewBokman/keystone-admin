--!strict
--- Posts what happens without a command: reports by players, scores of the anti-cheat that get high, and staff who join.
--- Apart from the rest of the alerts, since what does something to players needs those and this needs what they do.

local Players = game:GetService("Players")

local Alerts = require("../Alerts")
local Checks = require("@Features/AntiCheat/Server/AntiCheat/Checks")
local Effects = require("@Server/Effects")
local Permissions = require("@Server/Permissions")
local Reports = require("@Features/Reports/Server/Reports")
local Score = require("@Features/AntiCheat/Server/AntiCheat/Score")
local Settings = require("@Server/Settings")

local Sources = {}

--- Joint reports that are posted again.
local POSTED_AGAIN: { [number]: boolean } = { [1] = true, [3] = true, [5] = true, [10] = true, [20] = true }
--- A score that stays high is only posted again after this time, or once it rose by so many points.
local AGAIN_SECONDS = 900
local AGAIN_POINTS = 20
--- One mistake alone is never worth a message.
local MIN_INCIDENTS = 3
--- Checks that a message names.
local MAX_NAMED = 3
--- Seconds until the same member of staff is posted again.
local JOINED_SECONDS = 900
--- Seconds that somebody who joins has for becoming invisible, or Features/Reports/Server/Calls for doing that for them.
local SETTLE_SECONDS = 15

--- By user ID: the score that was posted last, and when.
local posted: { [number]: { At: number, Score: number } } = {}
--- How many had joined each report when it was posted last.
local counts: { [Reports.Report]: number } = setmetatable({}, { __mode = "k" }) :: any
--- By user ID: when it was posted that somebody joined.
local joined: { [number]: number } = {}

--- Forgets those who don't matter any more, so that this doesn't grow for as long as the server runs.
local function trim()
	local now = os.clock()
	for userId, last in posted do
		if now - last.At >= AGAIN_SECONDS then
			posted[userId] = nil
		end
	end
	for userId, at in joined do
		if now - at >= JOINED_SECONDS then
			joined[userId] = nil
		end
	end
end

--- Somebody was reported here. Not posted is a report about staff, who may be able to read the channel, and one that
--- another server has posted already.
local function onReport(report: Reports.Report, said: Reports.Reason)
	local level = report.Level
	local target = Players:GetPlayerByUserId(report.UserId)
	if target and Permissions.IsKnown(target) then
		level = Permissions.GetRole(target).Level
	end
	if level > 0 or report.Elsewhere or not POSTED_AGAIN[report.Count] or counts[report] == report.Count then
		return
	end
	counts[report] = report.Count
	Alerts.Post("Report", {
		People = { { UserId = report.UserId, Name = report.Name, DisplayName = report.DisplayName } },
		Reason = said.Text,
		Fields = if report.Count > 1
			then { { Name = "Reported by", Value = `{report.Count} players` } }
			else nil,
	})
end

--- Somebody got points. Not posted are those of staff, who may be able to read the channel and would know from it what
--- the anti-cheat knows about them.
local function onNoted(player: Player)
	local from = Settings.Discord.AntiCheatAt
	local record = Score.Find(player.UserId)
	if from == 0 or not record or not Alerts.IsOn("Finding") then
		return
	end
	if Permissions.IsKnown(player) and Permissions.GetRole(player).Level > 0 then
		return
	end
	local total = Score.Sum(record)
	local last = posted[player.UserId]
	if total < from or Score.CountRecent(record, 600) < MIN_INCIDENTS then
		return
	elseif last and os.clock() - last.At < AGAIN_SECONDS and total < last.Score + AGAIN_POINTS then
		return
	end
	trim()
	posted[player.UserId] = { At = os.clock(), Score = total }

	local tallies = Score.GetTallies(record)
	local order: { string } = {}
	for check, points in tallies do
		if points >= 1 then
			table.insert(order, check)
		end
	end
	table.sort(order, function(a, b)
		return tallies[a] > tallies[b]
	end)
	local signs: { string } = {}
	for index = 1, math.min(#order, MAX_NAMED) do
		signs[index] = `{Checks.All[order[index]].Name} {math.round(tallies[order[index]])}`
	end
	Alerts.Post("Finding", {
		People = { player },
		Reason = `{table.concat(signs, ", ")}{if #order > MAX_NAMED then " and others" else ""}`,
		Fields = { { Name = "Points", Value = `{math.round(total)}` } },
	})
end

--- Whether it is a secret that somebody is here.
local function isHidden(player: Player): boolean
	return Settings.Moderation.HideInvisibleStaff and Effects.Has(player, "Invisible")
end

--- Somebody joined. Waits a moment after their role is known, so that nobody is given away who arrives invisible.
local function onJoin(player: Player)
	if not Alerts.IsOn("StaffJoined") then
		return
	end
	local role = Permissions.AwaitRole(player)
	if role.Level <= 0 then
		return
	end
	task.wait(SETTLE_SECONDS)
	trim()
	if player.Parent == Players and not joined[player.UserId] and not isHidden(player) then
		joined[player.UserId] = os.clock()
		Alerts.Post("StaffJoined", { People = { player }, Fields = { { Name = "Role", Value = role.Name } } })
	end
end

--- Starts listening.
function Sources.Start()
	Reports.Added:Connect(onReport)
	Score.Noted:Connect(function(incident)
		onNoted(incident.Player)
	end)
	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end
end

return Sources
