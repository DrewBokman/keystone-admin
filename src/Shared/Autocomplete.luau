--!strict
--[[
	Command completion: given what is typed and where the caret is, says what can come next.

	Pure functions of their input, without Instances or services. The interface shows the result
	and nothing else depends on it: the server reads the line again and decides for itself.
]]

local Commands = require(script.Parent.Completion.Commands)
local CompletionTypes = require(script.Parent.Completion.Types)
local Edit = require(script.Parent.Completion.Edit)
local Parser = require(script.Parent.Parser)
local Pieces = require(script.Parent.Pieces)
local Types = require(script.Parent.Types)
local Values = require(script.Parent.Completion.Values)

export type Person = CompletionTypes.Person
export type World = CompletionTypes.World
export type Pin = CompletionTypes.Pin
export type Request = CompletionTypes.Request
export type SuggestionKind = CompletionTypes.SuggestionKind
export type Suggestion = CompletionTypes.Suggestion
export type SpanKind = CompletionTypes.SpanKind
export type Span = CompletionTypes.Span
export type Outcome = CompletionTypes.Outcome
export type Completion = CompletionTypes.Completion

--- What the caret is on.
type Position = {
	Segment: Types.Segment,
	SegmentIndex: number,
	--- Which word of the segment, counting the command as 1. One past the last for a new word.
	WordIndex: number,
	--- The token the caret is in, or nil between words.
	Token: Types.Token?,
	--- The caret touches the "&&" before it, so a space has to come first.
	NeedsSpace: boolean,
}

--- What there is to say about one command of the line.
type Reading = { Command: Types.CatalogCommand?, Problem: string?, Outcome: Outcome? }

--- Adds a span, and one for the gap before it.
type AddSpan = (first: number, last: number, kind: SpanKind) -> ()

local Autocomplete = {}

--- Turns TextBox.CursorPosition into a position in the text that does not split a character.
local function readCaret(text: string, cursor: number): number
	-- Also true for nan.
	if not (cursor >= 1 and cursor <= #text) then
		return if cursor == 0 then 1 else #text + 1
	end
	local caret = math.floor(cursor)
	while caret > 1 and string.find(text, "^[\128-\191]", caret) do
		caret -= 1
	end
	return caret
end

--- Finds what the caret is on. Returns nil in the middle of an "&&".
local function locate(segments: { Types.Segment }, caret: number): Position?
	for index, segment in segments do
		if caret < segment.Start then
			return nil
		elseif caret > segment.Finish + 1 then
			continue
		end

		local position: Position = {
			Segment = segment,
			SegmentIndex = index,
			WordIndex = #segment.Tokens + 1,
			Token = nil,
			NeedsSpace = index > 1 and caret == segment.Start,
		}
		for tokenIndex, token in segment.Tokens do
			-- In front of an argument something new can be typed. In front of the command it
			-- can only be about that command.
			if caret <= token.Start and tokenIndex > 1 then
				position.WordIndex = tokenIndex
				break
			elseif caret <= token.Finish + 1 then
				position.WordIndex = tokenIndex
				position.Token = token
				break
			end
		end
		return position
	end
	return nil
end

--- The argument that a word of the segment belongs to. A text argument takes all the rest.
local function argumentAt(command: Types.CatalogCommand, wordIndex: number): number?
	local index = wordIndex - 1
	local count = #command.Args
	if index >= 1 and index <= count then
		return index
	elseif index > count and count > 0 and command.Args[count].Type == "text" then
		return count
	end
	return nil
end

--- Where the caret is in an argument that is made of pieces, or nil when it isn't in one.
local function pieceAt(
	text: string,
	position: Position,
	command: Types.CatalogCommand,
	caret: number
): (Pieces.Place?, Types.ArgSpec?)
	local index = argumentAt(command, position.WordIndex)
	local spec = if index then command.Args[index] else nil
	if not index or not spec or not spec.Pieces then
		return nil, nil
	end
	local first = position.Segment.Tokens[index + 1]
	local start = if first then math.min(first.Start, caret) else caret
	return Pieces.Find(spec, text, start, math.max(position.Segment.Finish, caret - 1), caret), spec
end

--- The argument in front of code that was left out, when the only word typed so far could still
--- become it: "b" of "runclient b" may be meant for Bob.
local function skippedArgument(
	command: Types.CatalogCommand,
	tokens: { Types.Token },
	argIndex: number
): Types.ArgSpec?
	local skipped, code = tokens[argIndex], tokens[argIndex + 1]
	if command.Args[argIndex].Type ~= "code" or argIndex < 2 or not skipped or not code then
		return nil
	end
	local isWord = string.match(code.Raw, "^[@%w_]+$") ~= nil
	return if skipped.Raw == "" and isWord then command.Args[argIndex - 1] else nil
end

--- Moves suggestions that replace a whole command name to where they belong.
local function placeCommands(suggestions: { Suggestion }, first: number, last: number, needsSpace: boolean)
	for _, suggestion in suggestions do
		suggestion.ReplaceStart = first
		suggestion.ReplaceFinish = last
		if needsSpace then
			suggestion.Insert = ` {suggestion.Insert}`
		end
	end
end

--- Pinned lines, for when nothing was typed yet.
local function suggestPins(pins: { Pin }): { Suggestion }
	local suggestions: { Suggestion } = {}
	for index, pin in pins do
		suggestions[index] = {
			Label = pin.Line,
			Detail = pin.Detail,
			Kind = "pin",
			Insert = pin.Line,
			ReplaceStart = 1,
			ReplaceFinish = 0,
			Matches = {},
			Dangerous = pin.Dangerous,
			KeepOpen = false,
			Continues = not pin.Runs,
			Group = "Pinned",
			Runs = pin.Runs,
		}
	end
	return suggestions
end

local function pinnedLines(pins: { Pin }): { string }
	local lines: { string } = {}
	for index, pin in pins do
		lines[index] = pin.Line
	end
	return lines
end

--- Suggestions at the caret. The second result says whether the word there can still become
--- valid by typing on.
local function suggest(
	request: Request,
	position: Position,
	command: Types.CatalogCommand?,
	caret: number
): ({ Suggestion }, boolean)
	local text = request.Text
	local tokens = position.Segment.Tokens
	local usage = request.Usage or {}
	local word = if position.Token then Edit.ReadWord(text, position.Token, caret) else Edit.NewWord(caret)

	if position.WordIndex == 1 then
		if position.NeedsSpace and #tokens > 0 then
			return {}, false
		end
		local typed = string.sub(word.Value, 1, word.Offset)
		local suggestions, isReal = Commands.Suggest(request.Catalog, typed, usage)
		if #tokens == 0 and position.SegmentIndex == 1 and request.Pins then
			local pins = suggestPins(request.Pins)
			-- A command that is pinned itself is there already.
			for index = #suggestions, 1, -1 do
				if table.find(pinnedLines(request.Pins), suggestions[index].Label) then
					table.remove(suggestions, index)
				end
			end
			suggestions = table.move(suggestions, 1, #suggestions, #pins + 1, pins)
		end
		placeCommands(suggestions, word.Start, word.Finish, position.NeedsSpace)
		return suggestions, isReal
	end

	if not command then
		-- The first word is not a command, so it is misspelled or this is a description of what is wanted.
		local first = tokens[1]
		local suggestions = Commands.Search(request.Catalog, string.sub(text, first.Start, caret - 1), usage)
		placeCommands(suggestions, first.Start, math.max(word.Finish, caret - 1), false)
		local corrected = Commands.Correct(request.Catalog, first.Value)
		if corrected then
			placeCommands({ corrected }, first.Start, first.Finish, false)
			-- What was typed after it stays, and so does the caret.
			corrected.Caret = #corrected.Insert + caret - first.Finish - 1
			for index, suggestion in suggestions do
				if suggestion.Label == corrected.Label then
					table.remove(suggestions, index)
					break
				end
			end
			table.insert(suggestions, 1, corrected)
		end
		return suggestions, false
	end

	local argIndex = argumentAt(command, position.WordIndex)
	if not argIndex then
		return {}, false
	end
	local piece, whole = pieceAt(text, position, command, caret)
	if piece and whole then
		local place = { Word = word, Catalog = request.Catalog, World = request.World, Continues = false }
		local hasSpace = string.find(string.sub(text, 1, caret - 1), "%s$") ~= nil
		return Values.SuggestPiece(place, whole, piece, hasSpace), true
	end
	local skipped = skippedArgument(command, tokens, argIndex)
	if skipped then
		local found = Values.Suggest(
			{ Word = word, Catalog = request.Catalog, World = request.World, Continues = true },
			skipped
		)
		if #found > 0 and found[1].Kind ~= "hint" then
			return found, true
		end
	end
	local suggestions = Values.Suggest({
		Word = word,
		Catalog = request.Catalog,
		World = request.World,
		Continues = argIndex < #command.Args,
	}, command.Args[argIndex])
	return suggestions, #suggestions > 0 and suggestions[1].Kind ~= "hint"
end

--- Colours one argument. The part the caret is in counts as text while it can become valid.
local function addArgument(
	addSpan: AddSpan,
	token: Types.Token,
	parts: { Span }?,
	kind: SpanKind,
	pendingCaret: number?
)
	local function add(first: number, last: number, partKind: SpanKind)
		local isPending = pendingCaret and pendingCaret >= first and pendingCaret <= last + 1
		addSpan(first, last, if partKind == "invalid" and isPending then "text" else partKind)
	end

	if parts and not token.Quoted then
		for _, part in parts do
			add(token.Start + part.Start - 1, token.Start + part.Finish - 1, part.Kind)
		end
		return
	end
	-- Escapes move things around inside quotes, so a quoted list gets a single colour.
	for index, part in parts or {} do
		if part.Kind == "invalid" or index == 1 then
			kind = part.Kind
		end
	end
	add(token.Start, token.Finish, kind)
end

local PLAYER_TYPES: { [string]: boolean } = { players = true, player = true, user = true }

--- Reads one command the way Dispatcher does and colours it.
local function readSegment(
	request: Request,
	segment: Types.Segment,
	addSpan: AddSpan,
	pendingToken: Types.Token?,
	caret: number
): Reading
	local tokens = segment.Tokens
	local nameToken = tokens[1]
	if not nameToken then
		return {}
	end

	local command = Commands.Find(request.Catalog, nameToken.Value)
	if not command then
		local isPending = pendingToken == nameToken
		addSpan(nameToken.Start, nameToken.Finish, if isPending then "text" else "unknown")
		if #tokens > 1 then
			addSpan(tokens[2].Start, tokens[#tokens].Finish, "text")
		end
		return {
			Problem = if isPending
				then "Finish typing the command."
				else Commands.Unknown(request.Catalog.Commands, nameToken.Value),
		}
	end
	addSpan(nameToken.Start, nameToken.Finish, "command")

	local problem: string? = nil
	--- Only the first problem is kept.
	local function report(reason: string?)
		problem = if problem then problem else reason
	end
	local missing: { string } = {}
	local people: { Person }? = nil
	local vague: string? = nil
	local values: { { Name: string, Text: string } } = {}

	for index, spec in command.Args do
		local token = tokens[index + 1]
		local takesRest = spec.Type == "text" or spec.Type == "code" or spec.Type == "steps"
		local raw: string? = nil
		if token then
			raw = if spec.Type == "text" then Parser.Rest(request.Text, segment, index + 1) else token.Value
		end
		if raw == nil or raw == "" then
			raw = spec.Default
		end
		if not raw then
			if not spec.Optional then
				table.insert(missing, spec.Name)
			end
			if token then
				addSpan(token.Start, token.Finish, "text")
			end
			continue
		end

		local check = Values.Check(request.Catalog, request.World, spec, raw)
		report(check.Problem)
		if check.People and not people then
			people = check.People
			vague = check.Vague
		elseif not check.Problem then
			table.insert(values, { Name = spec.Name, Text = check.Text })
		end

		if token and spec.Pieces and (not check.Problem or check.IsUnfinished) then
			local at = string.find(request.Text, Pieces.SEPARATOR, token.Start, true)
			while at and at <= tokens[#tokens].Finish do
				addSpan(at, at, "chain")
				at = string.find(request.Text, Pieces.SEPARATOR, at + 1, true)
			end
		elseif token and takesRest then
			addSpan(token.Start, tokens[#tokens].Finish, if check.Problem then "invalid" else "text")
		elseif token and token.Raw ~= "" then
			local kind: SpanKind = "value"
			if check.Problem then
				kind = "invalid"
			elseif spec.Type == "string" then
				kind = "text"
			elseif PLAYER_TYPES[spec.Type] then
				kind = if string.lower(token.Value) == "me" then "selector" else "player"
			end
			addArgument(addSpan, token, check.Parts, kind, if token == pendingToken then caret else nil)
		end
	end

	if #missing > 0 then
		report(`Still needs {table.concat(missing, " and ")}.`)
	end
	if #tokens > 1 and not argumentAt(command, #tokens) then
		local firstExtra = tokens[#command.Args + 2]
		addSpan(firstExtra.Start, tokens[#tokens].Finish, "invalid")
		report(`That's more than {command.Name} takes. Usage: {Parser.Usage(command.Name, command.Args)}`)
	end

	return {
		Command = command,
		Problem = problem,
		Outcome = { Command = command, People = people or {}, Values = values, Vague = vague },
	}
end

--- Collects spans, filling everything in between with "text".
local function newSpans(length: number): (AddSpan, () -> { Span })
	local spans: { Span } = {}
	local covered = 0

	local function push(first: number, last: number, kind: SpanKind)
		if last < first then
			return
		end
		local previous = spans[#spans]
		if previous and previous.Kind == kind and kind == "text" then
			previous.Finish = last
		else
			table.insert(spans, { Start = first, Finish = last, Kind = kind })
		end
		covered = last
	end

	local function addSpan(first: number, last: number, kind: SpanKind)
		push(covered + 1, first - 1, "text")
		push(first, last, kind)
	end
	local function finish(): { Span }
		push(covered + 1, length, "text")
		return spans
	end
	return addSpan, finish
end

--- What the best suggestion adds after the typed part, or nil if it changes that part.
local function remainder(typed: string, suggestion: Suggestion?): string?
	if not suggestion or suggestion.Kind == "hint" then
		return nil
	end
	local insert = suggestion.Insert
	if string.sub(insert, 1, 1) == '"' then
		insert = Parser.Tokenize(insert)[1].Value
	end
	if string.lower(string.sub(insert, 1, #typed)) == string.lower(typed) then
		return string.sub(insert, #typed + 1)
	end
	return nil
end

--- The dim text after a caret at the end of the line.
local function describeRest(
	request: Request,
	position: Position,
	command: Types.CatalogCommand?,
	caret: number,
	best: Suggestion?
): string?
	local text = request.Text
	local token = position.Token
	local word = if token then Edit.ReadWord(text, token, caret) else Edit.NewWord(caret)
	local rest = ""
	if token and best then
		local typed = if best.ReplaceStart == word.Start
			then word.Value
			else string.sub(word.Value, best.ReplaceStart - word.Start + 1)
		rest = remainder(typed, best) or ""
	end

	local piece, whole = nil, nil
	if command and position.WordIndex > 1 then
		piece, whole = pieceAt(text, position, command, caret)
	end
	if piece and whole and (piece.IsFilled or piece.Index > 1) then
		local names = {}
		local _, last = Pieces.Range(whole, piece.Index)
		for index = if piece.IsFilled then piece.Index + 1 else piece.Index, last do
			table.insert(names, `[{(whole.Pieces :: { Types.ArgSpec })[index].Name}]`)
		end
		if #names == 0 then
			return nil
		end
		local hasSpace = string.find(text, "%s$") ~= nil
		return (if hasSpace then "" else " ")
			.. (if piece.IsFilled then `{Pieces.SEPARATOR} ` else "")
			.. table.concat(names, ` {Pieces.SEPARATOR} `)
	end

	local args: { Types.ArgSpec }
	if position.WordIndex == 1 then
		if not token then
			return nil
		end
		if rest ~= "" and best then
			command = Commands.Find(request.Catalog, best.Label)
		end
		if not command then
			return nil
		end
		args = command.Args
	else
		local argIndex = command and argumentAt(command, position.WordIndex)
		if not command or not argIndex then
			return nil
		end
		-- The argument that is being typed explains itself.
		args = table.move(command.Args, if token then argIndex + 1 else argIndex, #command.Args, 1, {})
	end

	local placeholders = Parser.Usage("", args)
	if not token then
		placeholders = string.sub(placeholders, 2)
	end
	local ghost = rest .. placeholders
	return if ghost ~= "" then ghost else nil
end

--- Something about the whole line that the server would refuse.
local function checkLine(request: Request, segments: { Types.Segment }): string?
	local text = request.Text
	local length, limits = #text, request.Catalog.Interface
	local last = segments[#segments]
	local command = if last.Tokens[1] then Commands.Find(request.Catalog, last.Tokens[1].Value) else nil
	if command and Parser.TakesCode(command.Args) and #last.Tokens > #command.Args then
		local code = last.Tokens[#last.Tokens]
		length -= #code.Value
		if #code.Value > (limits.MaxCodeLength or 0) then
			return `Code can't be longer than {limits.MaxCodeLength or 0} characters.`
		end
	end
	if length > limits.MaxInputLength then
		return "That command is too long."
	elseif not utf8.len(text) or string.find(text, "[\0-\8\11-\31\127]") then
		return "That command contains characters that can't be used."
	end
	return nil
end

--- Works out suggestions, colouring and problems for a line of input.
function Autocomplete.Complete(request: Request): Completion
	local text = request.Text
	local segments = Parser.Parse(text, request.Catalog.Interface.Prefix, function(name)
		local command = Commands.Find(request.Catalog, name)
		return if command then command.Args else nil
	end)
	local caret = math.max(readCaret(text, request.Cursor), segments[1].Start)
	local position = locate(segments, caret)

	local suggestions: { Suggestion } = {}
	local pendingToken: Types.Token? = nil
	local argIndex: number? = nil
	local ghost: string? = nil
	local pieces: { { Index: number, Spec: Types.ArgSpec } }? = nil
	local pieceIndex: number? = nil
	if position then
		local nameToken = position.Segment.Tokens[1]
		local command = if nameToken then Commands.Find(request.Catalog, nameToken.Value) else nil
		local canBecomeValid: boolean
		suggestions, canBecomeValid = suggest(request, position, command, caret)
		if canBecomeValid then
			pendingToken = position.Token
		end
		if command and position.WordIndex > 1 then
			argIndex = argumentAt(command, position.WordIndex)
			local piece, whole = pieceAt(text, position, command, caret)
			if piece and whole then
				local list = {}
				local first, last = Pieces.Range(whole, piece.Index)
				for index = first, last do
					table.insert(list, { Index = index, Spec = (whole.Pieces :: { Types.ArgSpec })[index] })
				end
				pieces, pieceIndex = list, piece.Index
			end
		end
		if caret == #text + 1 then
			ghost = describeRest(request, position, command, caret, suggestions[1])
		end
	end

	local addSpan, finishSpans = newSpans(#text)
	if segments[1].Start > 1 then
		addSpan(string.find(text, "%S") :: number, segments[1].Start - 1, "prefix")
	end

	local problem = checkLine(request, segments)
	local current: Reading = {}
	local isEmpty = true
	for index, segment in segments do
		if index > 1 then
			addSpan(segment.Start - #Parser.CHAIN, segment.Start - 1, "chain")
		end
		local reading = readSegment(request, segment, addSpan, pendingToken, caret)
		problem = if problem then problem else reading.Problem
		isEmpty = isEmpty and #segment.Tokens == 0
		if position and position.SegmentIndex == index then
			current = reading
		end
	end
	if isEmpty and not problem then
		problem = "Type a command first."
	end

	return {
		Suggestions = suggestions,
		Ghost = ghost,
		Spans = finishSpans(),
		Command = current.Command,
		ArgIndex = argIndex,
		Pieces = pieces,
		PieceIndex = pieceIndex,
		Problem = problem,
		Ready = problem == nil,
		Outcome = current.Outcome,
	}
end

--- Accepts a suggestion from the same text. Returns the new text and the position of the caret.
---
--- One space is added when another argument can follow, and none otherwise. Everything after the
--- completed word stays as it is.
function Autocomplete.Apply(text: string, suggestion: Suggestion): (string, number)
	return Edit.Apply(text, suggestion)
end

return Autocomplete
