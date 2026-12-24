--!strict
--[[
	Steps: what a custom command or a scheduled event does, one after another.

	A step is a line with one command, as somebody would type it, or "wait 5" for a pause in seconds. Written as one
	text they are joined by &&:

		night && wait 3 && announce {player} woke the dragon!

	Placeholders such as {player} stand for what is typed after the name of a custom command. Their name says what
	they take, and a number at the end tells two of a kind apart: {player} and {player2}.

	Placeholders are filled in after a step was taken apart, and every value is quoted again, so whatever somebody types
	stays one value: it can't end the step and start another one.
]]

local Shared = script.Parent.Parent
local Duration = require(Shared.Duration)
local Parser = require(Shared.Parser)
local Types = require(Shared.Types)

type FindArgs = (name: string) -> { Types.ArgSpec }?

--- What a placeholder stands for, by the letters in it.
export type Kind = {
	--- The type of argument it becomes.
	Type: string,
	--- What it takes, in a few words.
	Words: string,
	--- What it is when steps are only tried out.
	Example: string,
}

export type Placeholder = { Name: string, Kind: string }

--- What fills in a placeholder: as a word for a command, and as people read it.
export type Value = { Word: string, Shown: string }

local Steps = {}

--- Commands and pauses. Together they stay well below what a device or the server notices.
Steps.MAX_COMMANDS = 10
--- Characters of one step, and of all of them.
Steps.MAX_LENGTH = 340
Steps.MAX_TOTAL = 2000
--- The longest pause, and all pauses together, in seconds.
Steps.MAX_WAIT = 300
Steps.MAX_WAITING = 600
Steps.MAX_PLACEHOLDERS = 3
--- Seconds that Roblox wants between two texts by the same person.
Steps.TEXT_SECONDS = 60

--- The word that begins a pause. No command can have this name.
Steps.WAIT = "wait"

Steps.KINDS = {
	player = { Type = "player", Words = "one player", Example = "me" },
	players = { Type = "players", Words = "one or more players", Example = "me" },
	text = { Type = "text", Words = "what you want to say", Example = "This is a test" },
	number = { Type = "number", Words = "a number", Example = "10" },
	duration = { Type = "duration", Words = "a length of time, such as 10m", Example = "1m" },
} :: { [string]: Kind }

--- The kinds in the order in which they are offered.
Steps.KIND_ORDER = { "player", "players", "text", "number", "duration" }

--- Which placeholders can stand where an argument of a type is wanted. Any other type takes TEXT.
local FITS: { [string]: { string } } = {
	text = { "player", "players", "text", "number", "duration" },
	player = { "player" },
	players = { "players", "player" },
	user = { "player" },
	number = { "number" },
	integer = { "number" },
	duration = { "duration" },
	boolean = {},
	role = {},
}
local WORDS: { string } = { "text", "number" }

--- One placeholder, with the letters and the number apart.
local PATTERN = "{(%a+)(%d?)}"

local function trim(text: string): string
	return string.match(text, "^%s*(.-)%s*$") :: string
end

--- Takes a text apart into steps. The prefix may stand in front of each. Empty ones are left out.
function Steps.Split(text: string, prefix: string?): { string }
	local steps: { string } = {}
	for _, segment in Parser.Parse(text, "") do
		local first, last = segment.Tokens[1], segment.Tokens[#segment.Tokens]
		if not first then
			continue
		end
		local step = string.sub(text, first.Start, last.Finish)
		if prefix and prefix ~= "" and #step > #prefix and string.sub(step, 1, #prefix) == prefix then
			step = trim(string.sub(step, #prefix + 1))
		end
		table.insert(steps, step)
	end
	return steps
end

--- Writes steps as one text, which Split takes apart again.
function Steps.Join(steps: { string }): string
	return table.concat(steps, ` {Parser.CHAIN} `)
end

--- Seconds that a step waits, or nil when it is a command. Zero for a pause that can't be read.
function Steps.GetWait(step: string): number?
	local word, rest = string.match(step, "^(%a+)%s*(.-)%s*$")
	if not word or string.lower(word) ~= Steps.WAIT then
		return nil
	end
	local plain = string.match(rest :: string, "^(%d+)%s*s?$")
	if plain then
		return tonumber(plain)
	end
	local seconds = Duration.Parse((string.gsub(rest :: string, "%s", "")))
	return if seconds and seconds < math.huge then seconds else 0
end

--- The step that waits so many seconds.
function Steps.Wait(seconds: number): string
	return `{Steps.WAIT} {seconds}`
end

--- The name at the beginning of a step, in lower case.
function Steps.GetName(step: string): string
	local token = Parser.Tokenize(step)[1]
	return if token then string.lower(token.Value) else ""
end

--- Seconds that steps wait in all.
function Steps.GetSeconds(steps: { string }): number
	local seconds = 0
	for _, step in steps do
		seconds += Steps.GetWait(step) or 0
	end
	return seconds
end

--- Names of the commands in steps, each once.
function Steps.GetNames(steps: { string }): { string }
	local names: { string } = {}
	for _, step in steps do
		local name = Steps.GetName(step)
		if not Steps.GetWait(step) and name ~= "" and not table.find(names, name) then
			table.insert(names, name)
		end
	end
	return names
end

--- The placeholders in steps, in the order in which they are typed: as they appear, and the text last, because it
--- takes the rest of the line. Only those that Keystone knows.
function Steps.GetPlaceholders(steps: { string }): { Placeholder }
	local found: { Placeholder } = {}
	local last: { Placeholder } = {}
	local known: { [string]: boolean } = {}
	for _, step in steps do
		for letters, number in string.gmatch(step, PATTERN) do
			local kind = string.lower(letters)
			local name = kind .. number
			if Steps.KINDS[kind] and not known[name] then
				known[name] = true
				table.insert(if kind == "text" then last else found, { Name = name, Kind = kind })
			end
		end
	end
	return table.move(last, 1, #last, #found + 1, found)
end

--- Placeholders for players on whom a step acts. Whoever runs it has to be allowed to do that to them, while others
--- only are looked at or named.
local function findManaged(steps: { string }, findArgs: FindArgs): { [string]: boolean }
	local managed: { [string]: boolean } = {}
	for _, step in steps do
		local args = findArgs(Steps.GetName(step))
		if not args or Steps.GetWait(step) then
			continue
		end
		local tokens = Parser.Tokenize(step)
		for index, spec in args do
			local token = tokens[index + 1]
			local isPlayer = spec.Type == "player" or spec.Type == "players" or spec.Type == "user"
			if token and isPlayer and spec.Scope ~= "any" then
				for letters, number in string.gmatch(token.Value, PATTERN) do
					managed[string.lower(letters) .. number] = true
				end
			end
		end
	end
	return managed
end

--- What a custom command with these steps takes.
function Steps.GetArgs(steps: { string }, findArgs: FindArgs): { Types.ArgSpec }
	local args: { Types.ArgSpec } = {}
	local managed = findManaged(steps, findArgs)
	for index, placeholder in Steps.GetPlaceholders(steps) do
		local kind = Steps.KINDS[placeholder.Kind]
		args[index] = {
			Name = placeholder.Name,
			Type = kind.Type,
			Description = `{string.upper(string.sub(kind.Words, 1, 1))}{string.sub(kind.Words, 2)}`,
			Scope = if (kind.Type == "player" or kind.Type == "players")
					and not managed[placeholder.Name]
				then "any"
				else nil,
			MaxLength = if kind.Type == "text" then 200 else nil,
		}
	end
	return args
end

--- Whether every quote that was opened in a step is closed. One that isn't would swallow the steps after it.
local function isClosed(step: string): boolean
	for _, token in Parser.Tokenize(step) do
		if not token.Closed then
			return false
		end
	end
	return true
end

--- What is wrong with the placeholders in a text, or nil.
local function findBadPlaceholder(text: string): string?
	for found, letters, number in string.gmatch(text, "({(%a[%w_ ]*)(%d?)})") do
		local whole = found :: string
		local kind = string.lower(string.match(letters :: string, "^%a+") or "")
		if not string.match(whole, `^{PATTERN}$`) or not Steps.KINDS[kind] then
			local offers = {}
			for index, name in Steps.KIND_ORDER do
				offers[index] = `\{{name}}`
			end
			return `{whole} is not a placeholder. Use {table.concat(offers, ", ")}.`
		elseif kind == "text" and number ~= "" then
			return "There can only be one {text}, because it takes the rest of the line."
		end
	end
	return nil
end

--- The kinds of placeholders that can stand where a type of argument is wanted, best first.
function Steps.GetFitting(argType: string): { string }
	return FITS[argType] or WORDS
end

--- Whether the placeholders in an argument fit what it takes. Returns what is wrong.
local function checkFit(name: string, spec: Types.ArgSpec, text: string): string?
	local fitting = Steps.GetFitting(spec.Type)
	for letters, number in string.gmatch(text, PATTERN) do
		local kind = string.lower(letters)
		if table.find(fitting, kind) then
			continue
		end
		local shown = `\{{kind}{number}}`
		if #fitting == 0 then
			return `{shown} can't be used for "{spec.Name}" of {name}. Write what it should be.`
		end
		return `{shown} can't be used for "{spec.Name}" of {name}. Use \{{fitting[1]}} there.`
	end
	return nil
end

--- What is wrong with the shape of one step, whoever runs it, or nil. FindArgs gives what a command takes, or nil when
--- there is none with that name.
function Steps.CheckOne(step: string, findArgs: FindArgs): string?
	if utf8.len(step) == nil or string.find(step, "%c") then
		return "This has characters that can't be used."
	elseif #step > Steps.MAX_LENGTH then
		return `A step can be at most {Steps.MAX_LENGTH} characters long.`
	elseif not isClosed(step) then
		return "A quote isn't closed. Add another one, or leave it out."
	elseif #Steps.Split(step) ~= 1 then
		return "Write one command for each step."
	end
	local wait = Steps.GetWait(step)
	if wait then
		if wait < 1 or wait > Steps.MAX_WAIT then
			return `A pause can be from 1 second to {Duration.Format(Steps.MAX_WAIT)} long.`
		end
		return nil
	end

	local segment = Parser.Parse(step, "")[1]
	local name = string.lower(segment.Tokens[1].Value)
	if string.find(name, "{", 1, true) then
		return "Begin with the name of a command, not with a placeholder."
	end
	local problem = findBadPlaceholder(step)
	if problem then
		return problem
	end
	local args = findArgs(name)
	if not args then
		return `There is no command "{name}" you can use here.`
	end
	for index, spec in args do
		local token = segment.Tokens[index + 1]
		if not token then
			if not spec.Optional and spec.Default == nil then
				return `{name} also needs "{spec.Name}". It takes: {Parser.Usage(name, args)}`
			end
			break
		end
		local raw = if spec.Type == "text" then Parser.Rest(step, segment, index + 1) else token.Value
		local misfit = checkFit(name, spec, raw)
		if misfit then
			return misfit
		end
	end
	local last = args[#args]
	if #segment.Tokens - 1 > #args and not (last and last.Type == "text") then
		return `That's more than {name} takes: {Parser.Usage(name, args)}`
	end
	return nil
end

--- What is wrong with steps as a whole or with one of them, and with which. Nil when they are fine.
function Steps.Check(steps: { string }, findArgs: FindArgs): (string?, number?)
	local commands = 0
	for index, step in steps do
		local problem = Steps.CheckOne(step, findArgs)
		if problem then
			return problem, index
		end
		commands += if Steps.GetWait(step) then 0 else 1
	end
	if commands == 0 then
		return "Add at least one command.", nil
	elseif commands > Steps.MAX_COMMANDS then
		return `There can be at most {Steps.MAX_COMMANDS} commands.`, nil
	elseif #steps > Steps.MAX_COMMANDS * 2 then
		return "There are too many pauses. Put some of them together.", nil
	elseif Steps.GetWait(steps[#steps]) then
		return "A pause at the end does nothing. Remove it, or add a command after it.", #steps
	elseif Steps.GetSeconds(steps) > Steps.MAX_WAITING then
		return `All pauses together can be at most {Duration.Format(Steps.MAX_WAITING)}.`, nil
	elseif #Steps.Join(steps) > Steps.MAX_TOTAL then
		return "That's too long. Shorten a few steps.", nil
	elseif #Steps.GetPlaceholders(steps) > Steps.MAX_PLACEHOLDERS then
		return `There can be at most {Steps.MAX_PLACEHOLDERS} different placeholders.`, nil
	end
	return nil, nil
end

--- Whether a text can stand at the end of a line as it is and still be read as the same text.
local function survives(text: string): boolean
	local line = `x {text}`
	local segments = Parser.Parse(line, "")
	return #segments == 1 and #segments[1].Tokens > 1 and Parser.Rest(line, segments[1], 2) == text
end

--- One value as it is written in a line, whatever is in it.
local function write(value: string, isText: boolean): string
	return if isText and survives(value) then value else Parser.Quote(value)
end

--- Fills in the placeholders of a step. Values are by the name of the placeholder. The result always is exactly one
--- command with the arguments that the step had.
function Steps.Fill(step: string, findArgs: FindArgs, values: { [string]: Value }): string
	local segment = Parser.Parse(step, "")[1]
	local tokens = segment.Tokens
	local args = findArgs(tokens[1].Value) or {}
	local function replace(text: string, isText: boolean): string
		-- Once over the text, so a value that looks like a placeholder stays what it is.
		return (
			string.gsub(text, PATTERN, function(letters: string, number: string): any
				local value = values[string.lower(letters) .. number]
				return if value then (if isText then value.Shown else value.Word) else nil
			end)
		)
	end
	local pieces = { Parser.Quote(tokens[1].Value) }
	for index = 2, #tokens do
		local spec = args[index - 1]
		if spec and spec.Type == "text" then
			table.insert(pieces, write(replace(Parser.Rest(step, segment, index), true), true))
			break
		end
		table.insert(pieces, write(replace(tokens[index].Value, false), false))
	end
	return table.concat(pieces, " ")
end

--- "night, storm and music".
function Steps.List(names: { string }): string
	return if #names > 1
		then `{table.concat(names, ", ", 1, #names - 1)} and {names[#names]}`
		else names[1] or "nothing"
end

--- "night, storm and music", with the first few of many.
function Steps.Describe(steps: { string }): string
	local names = Steps.GetNames(steps)
	if #names > 4 then
		return `{names[1]}, {names[2]}, {names[3]} and {#names - 3} more`
	end
	return Steps.List(names)
end

return Steps
