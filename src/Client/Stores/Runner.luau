--!strict
--[[
	Runs what the player asked for, from the command bar or the panel, and shows the outcome.

		local results = Runner.Run("kick bob being rude")

	Asks first when a command is marked as dangerous, or as one to ask about for a group. Keeps the history and how often each
	command was used, for this session.
]]

local Client = script.Parent.Parent
local Cautions = require(script.Parent.Cautions)
local Cut = require(Client.Parent.Shared.Cut)
local Groups = require(Client.Parent.Shared.Groups)
local Net = require(script.Parent.Net)
local Parser = require(Client.Parent.Shared.Parser)
local Questions = require(script.Parent.Questions)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Steps = require(Client.Parent.Shared.Automation.Steps)
local Toasts = require(script.Parent.Toasts)
local Types = require(Client.Parent.Shared.Types)

--- Lines remembered.
local MAX_HISTORY = 50
--- Characters of a line that a question shows. Only code gets longer.
local MAX_ASKED = 300
--- Runs the steps that are given to it.
local TEST = "testcommand"

--- A question about a line in the words of whoever sends it, in place of the general one.
export type Question = { Title: string, Text: string, ConfirmLabel: string }

local Runner = {}

--- Lines that were run, oldest first. Running one again moves it to the end.
Runner.History = State.value({} :: { string })

--- How often each command has worked, by its name rather than an alias.
Runner.Usage = State.value({} :: { [string]: number })

--- Lines the server hasn't answered yet.
Runner.Pending = State.value(0)

--- What one command should be confirmed for, or nil when it can just run.
local function findRisk(command: Types.CatalogCommand, segment: Types.Segment): string?
	if command.Dangerous and command.Runs then
		-- What its author wrote about it doesn't have to say all of it.
		return `It runs {Steps.List(command.Runs)}.`
	elseif command.Dangerous then
		return command.Description
	elseif command.AsksForGroups then
		for index, arg in command.Args do
			local token = segment.Tokens[index + 1]
			local group = if token and arg.Type == "players" then Groups.Find(token.Value) else nil
			if group then
				return `"{group}" can stand for many players.`
			end
		end
	end
	return nil
end

local function readSegments(input: string): { Types.Segment }
	return Parser.Parse(input, Session.Catalog:get().Interface.Prefix, Session.FindArgs)
end

--- Whether a line ends with code, which is sent exactly as it was typed.
local function hasCode(input: string): boolean
	local segments = readSegments(input)
	local name = segments[#segments].Tokens[1]
	return name ~= nil and Parser.TakesCode(Session.FindArgs(name.Value))
end

--- The commands that a line runs, with those that testcommand tries out in place of it.
local function readRunning(input: string): { Types.Segment }
	local running: { Types.Segment } = {}
	for _, segment in readSegments(input) do
		local name, steps = segment.Tokens[1], segment.Tokens[2]
		if not name or string.lower(name.Value) ~= TEST or not steps then
			table.insert(running, segment)
			continue
		end
		for _, step in Steps.Split(steps.Value, Session.Catalog:get().Interface.Prefix) do
			if not Steps.GetWait(step) then
				table.insert(running, Parser.Parse(step, "", Session.FindArgs)[1])
			end
		end
	end
	return running
end

--- Asks about a line when something in it asks first. Returns whether it may run. Yields.
local function agrees(input: string, from: Vector2?, question: Question?): boolean
	if question then
		return Questions.Ask({
			Title = question.Title,
			Text = question.Text,
			ConfirmLabel = question.ConfirmLabel,
			Danger = true,
			From = from,
		})
	end
	local risks: { [string]: string } = {}
	local names: { string } = {}
	local cautions: { string } = {}
	for _, segment in readRunning(input) do
		local name = segment.Tokens[1]
		local command = if name then Session.FindCommand(name.Value) else nil
		local risk = if command then findRisk(command, segment) else nil
		if command and risk and not risks[command.Name] then
			risks[command.Name] = risk
			table.insert(names, command.Name)
		end
		if command and risk then
			-- The same command can be there again with something else to know about it.
			for _, caution in Cautions.For(command.Name, segment) do
				if not table.find(cautions, caution) then
					table.insert(cautions, caution)
				end
			end
		end
	end

	local first = names[1]
	if not first then
		return true
	end
	local text = if #names == 1
		then risks[first]
		else `This line has {#names} commands that are hard to undo or affect many players.`
	return Questions.Ask({
		Title = `Run {first}?`,
		Text = table.concat({ text, table.unpack(cautions) }, " "),
		Command = if #input > MAX_ASKED then `{Cut(input, MAX_ASKED)}...` else input,
		ConfirmLabel = `Run {if #names == 1 then first else "all"}`,
		Danger = true,
		From = from,
	})
end

local function remember(input: string)
	-- The command bar has one line. Longer code is kept as a run on the Code page.
	if #input > Session.Catalog:get().Interface.MaxInputLength or string.find(input, "\n", 1, true) then
		return
	end
	local history = table.clone(Runner.History:get())
	local earlier = table.find(history, input)
	if earlier then
		table.remove(history, earlier)
	end
	table.insert(history, input)
	if #history > MAX_HISTORY then
		table.remove(history, 1)
	end
	Runner.History:set(history)
end

local function count(results: { Types.CommandResult })
	local usage = table.clone(Runner.Usage:get())
	for _, result in results do
		if result.Ok and result.Command then
			usage[result.Command] = (usage[result.Command] or 0) + 1
		end
	end
	Runner.Usage:set(usage)
end

--- Runs a line of commands. From is the middle of what was pressed on the screen, for a question
--- to grow out of. Yields. Showing the replies is up to the caller: see Runner.Report.
--- Returns nil when there was nothing to run or the player changed their mind. With a question that is
--- asked in any case, and nothing else. OnSend is called once nothing but the server is waited for.
function Runner.Send(
	input: string,
	from: Vector2?,
	question: Question?,
	onSend: (() -> ())?
): { Types.CommandResult }?
	input = string.match(input, "^%s*(.*)$") :: string
	if not hasCode(input) then
		input = string.match(input, "^(.-)%s*$") :: string
	end
	if input == "" or not agrees(input, from, question) then
		return nil
	end
	remember(input)
	if onSend then
		onSend()
	end

	Runner.Pending:set(Runner.Pending:get() + 1)
	local results = Net.Run(input)
	Runner.Pending:set(Runner.Pending:get() - 1)
	count(results)
	return results
end

--- The same question for those who send a line themselves.
Runner.Ask = agrees

--- Shows each reply as a toast, which grows out of the given place on the screen.
Runner.Report = Toasts.Report

--- Runs a line of commands and shows the replies. The same as Send and then Report.
function Runner.Run(input: string, from: Vector2?, question: Question?): { Types.CommandResult }?
	local results = Runner.Send(input, from, question)
	if results then
		Runner.Report(results, from)
	end
	return results
end

return Runner
