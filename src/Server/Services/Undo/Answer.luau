--!strict
--- Puts what came of undoing something into words: what is back, for how many, and honestly what isn't and why.

local Players = game:GetService("Players")

local Server = script.Parent.Parent.Parent
local Format = require(Server.Format)
local Settings = require(Server.Settings)

--- What came of one step.
export type Report = {
	--- What it is called: its commands, such as ";bring".
	Commands: { string },
	Never: { { Name: string, Reason: string } },
	But: { string },
	Left: number,
	By: Player,
	--- Whom something was put back for, and whether anything was at all.
	Done: { [any]: boolean },
	HasDone: boolean,
	--- Whom it wasn't for, by the reason.
	Failed: { [string]: { Player } },
	--- Whether later commands of it were called off.
	WasStopped: boolean,
}

--- Reasons that are about people, in the order in which they are told. The first is for one of them and the second for
--- several, with their names in front.
local REASONS: { { Name: string, One: string, Many: string } } = {
	{ Name = "left", One = "has left", Many = "have left" },
	{
		Name = "rank",
		One = "doesn't rank below you, so nothing was changed for them",
		Many = "don't rank below you, so nothing was changed for them",
	},
	{
		Name = "changed",
		One = "was changed by another command since, and keeps that",
		Many = "were changed by another command since, and keep that",
	},
	{
		Name = "moved",
		One = "was moved by something else since, and stays there",
		Many = "were moved by something else since, and stay there",
	},
	{
		Name = "held",
		One = "is in jail or in a game, and stays there",
		Many = "are in jail or in a game, and stay there",
	},
	{ Name = "respawned", One = "has respawned since", Many = "have respawned since" },
	{
		Name = "gone",
		One = "stays put, because the place they were at is gone or blocked",
		Many = "stay put, because the places they were at are gone or blocked",
	},
	{ Name = "dead", One = "couldn't be respawned", Many = "couldn't be respawned" },
}
local isAboutPeople: { [string]: boolean } = {}
for _, reason in REASONS do
	isAboutPeople[reason.Name] = true
end

local Answer = {}

function Answer.New(
	commands: { string },
	never: { { Name: string, Reason: string } },
	but: { string },
	left: number,
	by: Player
): Report
	return {
		Commands = commands,
		Never = never,
		But = but,
		Left = left,
		By = by,
		Done = {},
		HasDone = false,
		Failed = {},
		WasStopped = false,
	}
end

--- Notes that something is back, for a player, a user or everybody.
function Answer.Succeed(report: Report, player: Player?, key: any)
	report.HasDone = true
	if player or (type(key) == "number" and key > 0) then
		report.Done[player or key] = true
	end
end

--- Notes why something isn't: one of the reasons above for a player, or a sentence.
function Answer.Fail(report: Report, reason: string, player: Player?)
	local people = report.Failed[reason] or {}
	report.Failed[reason] = people
	if player and not table.find(people, player) then
		table.insert(people, player)
	end
end

--- ";bring", ";bring and ;fire" or ";bring, ;fire and 3 more".
function Answer.Name(names: { string }): string
	if #names <= 2 then
		return table.concat(names, " and ")
	elseif #names == 3 then
		return `{names[1]}, {names[2]} and {names[3]}`
	end
	return `{names[1]}, {names[2]} and {#names - 2} more`
end

--- Says that a command can't be undone.
function Answer.Never(never: { Name: string, Reason: string }): string
	return `{Settings.Interface.Prefix}{never.Name} can't be undone. {never.Reason}`
end

--- Whom something is back for, as " for Bob", or "" when that is nobody in particular or only whoever asked.
local function describeDone(report: Report): string
	local people: { Player } = {}
	local count = 0
	for key in report.Done do
		count += 1
		local player = if typeof(key) == "Instance" then key else Players:GetPlayerByUserId(key)
		if player then
			table.insert(people, player)
		end
	end
	if count == 0 or (count == 1 and people[1] == report.By) then
		return ""
	elseif #people < count then
		return if count == 1 then "" else ` for {count} players`
	end
	table.sort(people, function(first: Player, second: Player)
		return first.DisplayName < second.DisplayName
	end)
	return ` for {Format.Players(people)}`
end

--- What didn't come back and why, one sentence for each reason.
local function describeFailed(report: Report): { string }
	local lines: { string } = {}
	for _, reason in REASONS do
		local people = report.Failed[reason.Name] or {}
		local count = #people + if reason.Name == "left" then report.Left else 0
		if count == 0 then
			continue
		end
		local who = if count == 1 and people[1]
			then people[1].DisplayName
			elseif count == 1 then "One player"
			else tostring(count)
		table.insert(lines, `{who} {if count == 1 then reason.One else reason.Many}.`)
	end
	local others: { string } = {}
	for reason in report.Failed do
		if not isAboutPeople[reason] then
			table.insert(others, reason)
		end
	end
	table.sort(others)
	table.move(others, 1, #others, #lines + 1, lines)
	return lines
end

--- The answer for whoever undid one or several steps.
function Answer.Describe(reports: { Report }): {
	Ok: boolean,
	IsNothing: boolean,
	Message: string,
	Commands: { string },
}
	local done: { string } = {}
	local rest: { string } = {}
	local all: { string } = {}
	local hasFailed = false
	local function add(line: string)
		if not table.find(rest, line) then
			table.insert(rest, line)
		end
	end
	for _, report in reports do
		table.move(report.Commands, 1, #report.Commands, #all + 1, all)
		if report.HasDone or report.WasStopped then
			local name = if #report.Commands > 0 then Answer.Name(report.Commands) else "what was running"
			table.insert(done, name .. describeDone(report))
			for _, but in report.But do
				add(but)
			end
			for _, never in report.Never do
				add(Answer.Never(never))
			end
		end
		for _, line in describeFailed(report) do
			hasFailed = true
			add(line)
		end
	end
	local tail = table.concat(rest, " ")
	if #done > 0 then
		local what = if #done == 1
			then done[1]
			elseif #done == 2 then `{done[1]}, then {done[2]}`
			else `{table.concat(done, ", ", 1, #done - 1)}, then {done[#done]}`
		return {
			Ok = true,
			IsNothing = false,
			Message = if tail ~= "" then `Undid {what}. {tail}` else `Undid {what}.`,
			Commands = all,
		}
	elseif hasFailed then
		return { Ok = false, IsNothing = false, Message = `Nothing was put back. {tail}`, Commands = all }
	end
	local name = if #all > 0 then Answer.Name(all) else "that"
	return {
		Ok = false,
		IsNothing = true,
		Message = `What {name} did is over already, so there is nothing to put back.`,
		Commands = all,
	}
end

return Answer
