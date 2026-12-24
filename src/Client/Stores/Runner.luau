--!strict
--[[
	Runs what the player asked for, from the command bar or the panel, and shows the outcome.

		local results = Runner.Run("kick bob being rude")

	Asks first when a command is marked as dangerous, or as one to ask about for a group. Keeps the history and how often each
	command was used, for this session.
]]

local Client = script.Parent.Parent
local Net = require(script.Parent.Net)
local Parser = require(Client.Parent.Shared.Parser)
local Questions = require(script.Parent.Questions)
local Selectors = require(Client.Parent.Shared.Selectors)
local Session = require(script.Parent.Session)
local State = require(Client.Core.State)
local Toasts = require(script.Parent.Toasts)
local Types = require(Client.Parent.Shared.Types)

--- Lines remembered.
local MAX_HISTORY = 50
--- Characters of a line that a question shows. Only code gets longer.
local MAX_ASKED = 300

local Runner = {}

--- Lines that were run, oldest first. Running one again moves it to the end.
Runner.History = State.value({} :: { string })

--- How often each command has worked, by its name rather than an alias.
Runner.Usage = State.value({} :: { [string]: number })

--- Lines the server hasn't answered yet.
Runner.Pending = State.value(0)

--- Whether a player argument uses a selector that can stand for many people. Naming several is not
--- a surprise to whoever typed the names.
local function findGroup(text: string): string?
	for _, piece in string.split(string.lower(text), ",") do
		local entry = string.match(piece, "^%s*(.-)%s*$") :: string
		for _, selector in Selectors do
			local matches = if selector.Takes
				then string.sub(entry, 1, #selector.Text) == selector.Text
				else entry == selector.Text
			if selector.Many and matches then
				return entry
			end
		end
	end
	return nil
end

--- What one command should be confirmed for, or nil when it can just run.
local function findRisk(command: Types.CatalogCommand, segment: Types.Segment): string?
	if command.Dangerous then
		return command.Description
	elseif command.AsksForGroups then
		for index, arg in command.Args do
			local token = segment.Tokens[index + 1]
			local group = if token and arg.Type == "players" then findGroup(token.Value) else nil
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

local function agrees(input: string, from: Vector2?): boolean
	local risks: { [string]: string } = {}
	local names: { string } = {}
	for _, segment in readSegments(input) do
		local name = segment.Tokens[1]
		local command = if name then Session.FindCommand(name.Value) else nil
		local risk = if command then findRisk(command, segment) else nil
		if command and risk and not risks[command.Name] then
			risks[command.Name] = risk
			table.insert(names, command.Name)
		end
	end

	local first = names[1]
	if not first then
		return true
	end
	return Questions.Ask({
		Title = `Run {first}?`,
		Text = if #names == 1
			then risks[first]
			else `This line has {#names} commands that are hard to undo or affect many players.`,
		Command = if #input > MAX_ASKED then `{string.sub(input, 1, MAX_ASKED)}...` else input,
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
--- Returns nil when there was nothing to run or the player changed their mind.
function Runner.Send(input: string, from: Vector2?): { Types.CommandResult }?
	input = string.match(input, "^%s*(.*)$") :: string
	if not hasCode(input) then
		input = string.match(input, "^(.-)%s*$") :: string
	end
	if input == "" or not agrees(input, from) then
		return nil
	end
	remember(input)

	Runner.Pending:set(Runner.Pending:get() + 1)
	local results = Net.Run(input)
	Runner.Pending:set(Runner.Pending:get() - 1)
	count(results)
	return results
end

--- Shows each reply as a toast, which grows out of the given place on the screen.
function Runner.Report(results: { Types.CommandResult }, from: Vector2?)
	for _, result in results do
		if result.Message then
			Toasts.Show({ Kind = if result.Ok then "success" else "error", Text = result.Message }, from)
		end
	end
end

--- Runs a line of commands and shows the replies. The same as Send and then Report.
function Runner.Run(input: string, from: Vector2?): { Types.CommandResult }?
	local results = Runner.Send(input, from)
	if results then
		Runner.Report(results, from)
	end
	return results
end

return Runner
