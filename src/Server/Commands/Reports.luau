--!strict
--- Commands and data for reports that players send about each other. The work is done in Services/Reports.luau.

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Checks = require(Server.AntiCheat.Checks)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Queries = require(Server.Queries)
local Registry = require(Server.Registry)
local Replay = require(Server.AntiCheat.Replay)
local ReportReasons = require(Server.Parent.Shared.ReportReasons)
local Reports = require(Server.Services.Reports)
local Score = require(Server.AntiCheat.Score)
local Settings = require(Server.Settings)

type Context = Registry.Context

local CATEGORY = "Moderation"
--- Permission to see what the anti-cheat found.
local SEE_FINDINGS = "anticheat.view"
--- Findings that are shown with a report. The others are on the anti-cheat page.
local MAX_FINDINGS = 3
local MAX_SEARCH = 100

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
		Reports  those that the reader may see, open ones first, then the newest first:
			Id, UserId, Name, DisplayName
			IsHere    whether they are in this server
			Count     how many players reported them
			Reasons   the last ones, newest first: Id, Name of who said it, Text, At
			From, Until  Unix time of the first and the last
			Claim     { Name, IsMe, CanTake } of who looks at it, and whether the reader can take over, or missing
			Closed    { Name, At, Outcome } or missing
			Points    what the anti-cheat's score of them is, or missing for readers who may not know
			Findings  the last things that it found: Id, Name, Text, Times, At, Counted
			Replays   see Replay in Shared/AntiCheatTypes.luau. Missing for readers who may not watch any
			Replay    the number of the one from when the report came in, once it is there

	An interface that shows them gets a "reports" message with Open whenever something changed, and asks again.
]]
Queries.Define("reports", {
	Permission = Reports.VIEW,
	IsOn = Reports.IsOn,
	Read = function(reader)
		local list = {}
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
			local points, findings = describeFindings(reader, report.UserId)
			local replays = if Replay.IsOn() and Permissions.Has(reader, Replay.VIEW)
				then Replay.List(reader, report.UserId)
				else nil
			local own: number? = nil
			for _, replay in (replays or {}) :: { any } do
				if replay.Id == report.Replay then
					own = replay.Id
				end
			end
			local claim, closed = report.Claim, report.Closed
			table.insert(list, {
				Id = report.Id,
				UserId = report.UserId,
				Name = report.Name,
				DisplayName = report.DisplayName,
				IsHere = Players:GetPlayerByUserId(report.UserId) ~= nil,
				Count = report.Count,
				Reasons = reasons,
				From = report.From,
				Until = report.Until,
				Claim = if claim
					then {
						Name = Reports.NameFor(reader, claim),
						IsMe = claim.UserId == reader.UserId,
						CanTake = not Reports.IsHeld(report, reader),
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
		return { Open = Reports.CountOpen(reader), Reports = list }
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

Settings.Follow({ "Moderation.Reports", "AntiCheat.Replays" }, Registry.Update)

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
		Run = function(context: Context, id: number): string?
			local report = find(context, id)
			if report.Closed then
				context:Fail("That report is closed already.")
			end
			local claim = report.Claim
			if not Reports.Claim(report, context.Executor, true) and claim then
				context:Fail(`{Reports.NameFor(context.Executor, claim)} is looking at it already.`)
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
		Run = function(context: Context, id: number): string?
			local report = find(context, id)
			local claim = report.Claim
			if report.Closed or not claim or claim.UserId ~= context.Executor.UserId then
				context:Fail("You aren't looking at that report.")
			end
			Reports.Claim(report, context.Executor, false)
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
		Run = function(context: Context, id: number, outcome: string): string?
			local report = find(context, id)
			if report.Closed then
				context:Fail("That report is closed already.")
			end
			local claim = report.Claim
			if claim and Reports.IsHeld(report, context.Executor) then
				context:Fail(`{Reports.NameFor(context.Executor, claim)} is looking at it. Ask them first.`)
			end
			Reports.Close(report, context.Executor, outcome :: any)
			return OUTCOMES[outcome]
		end,
	},
	{
		Name = "reopenreport",
		Category = CATEGORY,
		Permission = Reports.VIEW,
		Description = "Opens a closed report again.",
		Args = { NUMBER },
		IsOn = Reports.IsOn,
		Run = function(context: Context, id: number): string?
			local report = find(context, id)
			if not report.Closed then
				context:Fail("That report is open.")
			elseif not Reports.Reopen(report) then
				context:Fail(`There is a newer open report about {report.DisplayName} already.`)
			end
			return `The report about {report.DisplayName} is open again.`
		end,
	},
} :: { Registry.Definition }
