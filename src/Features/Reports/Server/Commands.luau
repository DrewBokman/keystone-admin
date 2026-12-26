--!strict
--- Commands and data for reports that players send about each other. The work is done in Server/Reports.luau, and that
--- with other servers in Server/Calls.

local Players = game:GetService("Players")

local Arguments = require("@Server/Arguments")
local Calls = require("./Calls")
local Checks = require("@Features/AntiCheat/Server/AntiCheat/Checks")
local Network = require("@Server/Network")
local Permissions = require("@Server/Permissions")
local Queries = require("@Server/Queries")
local Registry = require("@Server/Registry")
local Replay = require("@Features/Replays/Server/Replay")
local ReportReasons = require("@Features/Reports/Shared/ReportReasons")
local Reports = require("./Reports")
local Score = require("@Features/AntiCheat/Server/AntiCheat/Score")
local Settings = require("@Server/Settings")
local StaffStats = require("@Features/StaffStats/Server/StaffStats")

type Context = Registry.Context

local CATEGORY = "Moderation"
--- Permission to see what the anti-cheat found.
local SEE_FINDINGS = "anticheat.view"
--- Findings that are shown with a report. The others are on the anti-cheat page.
local MAX_FINDINGS = 3
local MAX_SEARCH = 100
--- Seconds between two journeys of one person, since each asks other servers and Roblox.
local JOIN_COOLDOWN = 3

--- Reports, the newest first, for which other servers are asked for replays at once.
local MAX_LOADED = 8

--- What closing with each outcome answers.
local OUTCOMES: { [string]: string } = {
	handled = "Closed it as dealt with.",
	nothing = "Closed it: nothing was found.",
	unclear = "Closed it as unclear.",
}

--- What the anti-cheat knows about somebody, for those who may see it: their points and the last findings.
local function describeFindings(reader: Player, userId: number): (number?, { any })
	if not Settings.AntiCheat.Enabled or not Permissions.Has(reader, SEE_FINDINGS) then
		return nil, {}
	end
	local record = Score.Find(userId)
	if not record then
		return 0, {}
	end
	local entries = table.clone(record.Entries)
	table.sort(entries, function(a: Score.Entry, b: Score.Entry)
		return if a.Until ~= b.Until then a.Until > b.Until else a.Id > b.Id
	end)
	local findings = {}
	for index = 1, math.min(#entries, MAX_FINDINGS) do
		local entry = entries[index]
		table.insert(findings, {
			Id = entry.Id,
			Name = Checks.All[entry.Check].Name,
			Text = Checks.Describe(entry.Worst),
			Times = entry.Times,
			At = entry.Until,
			Counted = entry.Verdict == "counted",
		})
	end
	return math.round((Score.Sum(record))), findings
end

--[[
	Query "reports"

	Params: none

	Returns:
		Open     how many of them are open
		More     how many wait in other servers that found no room in the list
		Back     whether the reader can go back to the server that they came from
		Busy     what the reader would leave behind who goes to another server, such as "have a poll running here", or
		         missing
		Reports  those that the reader may see, open ones first, then the newest first:
			Id, UserId, Name, DisplayName
			IsHere    whether they are in this server
			Elsewhere { Place, Players, State, CanJoin } for one from another server: the name of the place when it is
			          another one, how many players were there, "left" when the player left it since, "closed" when it is
			          gone, and whether joinreport can work
			Count     how many players reported them
			Reasons   the last ones, newest first: Id, Name of who said it, Text, At
			From, Until  Unix time of the first and the last
			Claim     { Name, IsMe, CanTake, IsAway, IsComing } of who looks at it, whether the reader can take over,
			          whether they do it in another server or are on their way to it, or missing
			Closed    { Name, At, Outcome } or missing
			Points    what the anti-cheat's score of them is, or missing for readers who may not know
			Findings  the last things that it found: Id, Name, Text, Times, At, Counted
			Replays   see Replay in Features/AntiCheat/Shared/AntiCheatTypes.luau. Missing for readers who may not watch any
			Replay    the number of the one from when the report came in, once it is there

	An interface that shows them gets a "reports" message with Open whenever something changed, and asks again.
]]
Queries.Define("reports", {
	Permission = Reports.VIEW,
	IsOn = Reports.IsOn,
	Read = function(reader)
		local list = {}
		local loaded = 0
		for _, report in Reports.List(reader) do
			local reasons = {}
			for index = #report.Reasons, 1, -1 do
				local reason = report.Reasons[index]
				table.insert(reasons, {
					Id = reason.Id,
					Name = Reports.NameFor(reader, reason),
					Text = reason.Text,
					At = reason.At,
				})
			end
			local isHere = Players:GetPlayerByUserId(report.UserId) ~= nil
			local points: number?, findings: { any } = nil, {}
			if isHere or not report.Elsewhere then
				-- What the anti-cheat of another server found isn't known here, which isn't the same as nothing.
				points, findings = describeFindings(reader, report.UserId)
			end
			local mayReplay = Replay.IsOn() and Permissions.Has(reader, Replay.VIEW)
			local replays = if mayReplay then Replay.List(reader, report.UserId) else nil
			if mayReplay and not report.Closed and loaded < MAX_LOADED then
				-- A "reports" message comes when there are any.
				loaded += 1
				task.spawn(Replay.LoadElsewhere, report.UserId, false)
			end
			local own: number? = nil
			for _, replay in (replays or {}) :: { any } do
				if replay.Id == report.Replay then
					own = replay.Id
				end
			end
			local claim, closed, home = report.Claim, report.Closed, report.Elsewhere
			table.insert(list, {
				Id = report.Id,
				UserId = report.UserId,
				Name = report.Name,
				DisplayName = report.DisplayName,
				IsHere = isHere,
				Elsewhere = if home
					then {
						Place = if home.PlaceId ~= game.PlaceId then Reports.DescribeHome(home) else nil,
						Players = home.Players,
						State = report.State,
						CanJoin = not isHere and not closed and home.Kind ~= "reserved",
					}
					else nil,
				Count = report.Count,
				Reasons = reasons,
				From = report.From,
				Until = report.Until,
				Claim = if claim
					then {
						Name = Reports.NameFor(reader, claim),
						IsMe = claim.UserId == reader.UserId,
						CanTake = not Reports.IsHeld(report, reader),
						IsAway = claim.IsAway,
						IsComing = claim.IsComing,
					}
					else nil,
				Closed = if closed
					then {
						Name = Reports.NameFor(reader, closed.By),
						At = closed.At,
						Outcome = closed.Outcome,
					}
					else nil,
				Points = points,
				Findings = findings,
				Replays = replays,
				Replay = own,
			})
		end
		return {
			Open = Reports.CountOpen(reader),
			More = Calls.CountMore(),
			Back = Calls.GetBack(reader) ~= nil,
			Busy = Calls.GetBusy(reader),
			Reports = list,
		}
	end,
})

--- The report that a command is about. Fails when there is none.
local function find(context: Context, id: number): Reports.Report
	local report = Reports.Find(context.Executor, id)
	if not report then
		context:Fail(`There is no report {id}. Use reports to see them.`)
	end
	return report :: Reports.Report
end

local NUMBER = { Name = "number", Type = "integer", Description = "Which report", Min = 1 }

local NOW = {
	Name = "now",
	Type = "option",
	Options = { "now" },
	Description = "Goes even when you are in the middle of something here",
	Optional = true,
}

--- Whether reports go to other servers in this game.
local function isCalling(): boolean
	return Reports.IsOn() and Settings.Moderation.CallStaff
end

Settings.Follow({ "Moderation.Reports", "Moderation.CallStaff", "AntiCheat.Replays" }, Registry.Update)

return {
	{
		Name = "report",
		Category = "General",
		Description = "Tells the staff of this game about a player. To report them to Roblox, use Report in its menu.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
			{
				Name = "reason",
				Type = "text",
				Description = "What they did",
				MaxLength = ReportReasons.MAX_LENGTH,
			},
		},
		IsDiscreet = true,
		IsOn = Reports.IsOn,
		Undo = { Never = "Staff can see it already." },
		Run = function(context: Context, player: Player, reason: string): string?
			local ok, message = Reports.Add(context.Executor, player, reason)
			if not ok then
				context:Fail(message)
			end
			return `{message} If they broke Roblox's rules, also use Report in Roblox's menu.`
		end,
	},
	{
		Name = "reports",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Opens the list of players who were reported.",
		Args = {
			{
				Name = "search",
				Type = "text",
				Description = "Only show reports containing this",
				Optional = true,
				MaxLength = MAX_SEARCH,
			},
		},
		IsOn = Reports.IsOn,
		Undo = "nothing",
		Run = function(context: Context, search: string?): string?
			Network.Push(context.Executor, "open", { Page = "reports", Search = search })
			return nil
		end,
	},
	{
		Name = "takereport",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Shows other staff that you are looking at a report. Takes over from lower roles.",
		Args = { NUMBER },
		IsOn = Reports.IsOn,
		Undo = { Never = "Use dropreport to leave it to others." },
		Run = function(context: Context, id: number): string?
			local report = find(context, id)
			if report.Closed then
				context:Fail("That report is closed already.")
			end
			local claim = report.Claim
			local isMine = claim ~= nil and claim.UserId == context.Executor.UserId
			local ok, problem = Calls.Claim(report, context.Executor, true)
			if not ok then
				context:Fail(problem :: string)
			end
			if not isMine then
				StaffStats.Taken(context.Executor, report)
			end
			return `You are looking at the report about {report.DisplayName}.`
		end,
	},
	{
		Name = "dropreport",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Leaves a report that you took to other staff.",
		Args = { NUMBER },
		IsOn = Reports.IsOn,
		Undo = { Never = "Use takereport to take it again." },
		Run = function(context: Context, id: number): string?
			local report = find(context, id)
			local claim = report.Claim
			if report.Closed or not claim or claim.UserId ~= context.Executor.UserId then
				context:Fail("You aren't looking at that report.")
			end
			Calls.Claim(report, context.Executor, false)
			return `The report about {report.DisplayName} is free for others again.`
		end,
	},
	{
		Name = "closereport",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Closes a report. Nothing happens to the player because of it.",
		Args = {
			NUMBER,
			{
				Name = "result",
				Type = "option",
				Options = Reports.Outcomes,
				Description = "handled when you did something about it, nothing when it wasn't true",
			},
		},
		IsOn = Reports.IsOn,
		Undo = { Never = "Use reopenreport to open it again." },
		Run = function(context: Context, id: number, outcome: string): string?
			local report = find(context, id)
			if report.Closed then
				context:Fail("That report is closed already.")
			end
			local claim = report.Claim
			if claim and Reports.IsHeld(report, context.Executor) then
				context:Fail(`{Reports.NameFor(context.Executor, claim)} is looking at it. Ask them first.`)
			end
			local ok, problem = Calls.Close(report, context.Executor, outcome :: any)
			if not ok then
				context:Fail(problem :: string)
			end
			StaffStats.Closed(context.Executor, report, outcome :: any)
			return if Calls.GetBack(context.Executor)
				then `{OUTCOMES[outcome]} Use lastserver to go back to where you came from.`
				else OUTCOMES[outcome]
		end,
	},
	{
		Name = "reopenreport",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Opens a closed report again.",
		Args = { NUMBER },
		IsOn = Reports.IsOn,
		Undo = { Never = "Use closereport to close it again." },
		Run = function(context: Context, id: number): string?
			local report = find(context, id)
			local closed = report.Closed
			if not closed then
				context:Fail("That report is open.")
			elseif not Calls.Reopen(report) then
				context:Fail(`There is a newer open report about {report.DisplayName} already.`)
			end
			StaffStats.Reopened(context.Executor, report, (closed :: any).By.UserId)
			return `The report about {report.DisplayName} is open again.`
		end,
	},
	{
		Name = "joinreport",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Takes you to the server that a report is from. The report is yours on the way there.",
		Args = {
			NUMBER,
			NOW,
		},
		Cooldown = JOIN_COOLDOWN,
		IsOn = isCalling,
		Undo = "nothing",
		Run = function(context: Context, id: number, now: string?): string?
			local report = find(context, id)
			if report.Closed then
				context:Fail("That report is closed already.")
			end
			local busy = Calls.GetBusy(context.Executor, report)
			if busy and not now then
				context:Fail(`You {busy}. To go anyway, use joinreport {id} now.`)
			end
			local ok, message = Calls.Join(context.Executor, report)
			if not ok then
				context:Fail(message)
			end
			-- It is theirs from here on. They only do the rest over there.
			StaffStats.Taken(context.Executor, report)
			return message
		end,
	},
	{
		Name = "joinplayer",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Takes you to the server of this game that a player is in.",
		Args = {
			{ Name = "player", Type = "user" },
			NOW,
		},
		Cooldown = JOIN_COOLDOWN,
		IsOn = isCalling,
		Undo = "nothing",
		Run = function(context: Context, user: Arguments.User, now: string?): string?
			-- With a report about them others see that somebody is on the way.
			local report = Reports.FindElsewhere(context.Executor, user.UserId)
			local busy = Calls.GetBusy(context.Executor, report)
			if busy and not now then
				context:Fail(`You {busy}. To go anyway, use joinplayer {user.Name} now.`)
			end
			local ok, message
			if report then
				ok, message = Calls.Join(context.Executor, report)
				if ok then
					StaffStats.Taken(context.Executor, report)
				end
			else
				ok, message = Calls.JoinPlayer(context.Executor, user.UserId, user.Name)
			end
			if not ok then
				context:Fail(message)
			end
			return message
		end,
	},
	{
		Name = "lastserver",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Takes you back to the server that you came from with a join command, if it still runs.",
		Cooldown = JOIN_COOLDOWN,
		IsOn = isCalling,
		Undo = "nothing",
		Run = function(context: Context): string?
			local ok, message = Calls.GoBack(context.Executor)
			if not ok then
				context:Fail(message)
			end
			return message
		end,
	},
} :: { Registry.Definition }
