--!strict
--[[
	The command grammar. The server parses with this before running anything, and the
	client uses the same code to highlight and complete input, so both always agree.

		;kick bob "being rude" && announce Bob has left

	* Words are separated by whitespace. Double quotes group words; \" is a literal quote.
	  Any kind of quote ends a quoted word, so curly ones inside need a backslash too.
	* && starts another command when it stands alone outside quotes.
	* A trailing "text" argument takes the rest of the segment as typed.
	* A trailing "code" or "steps" argument takes everything up to the end of the input, && and all.
]]

local Types = require(script.Parent.Types)

type Token = Types.Token
type Segment = Types.Segment

local Parser = {}

Parser.CHAIN = "&&"

--- How many pieces of a text the usage of a command names, see Shared/Pieces.
local USAGE_PIECES = 3

--- Quote characters. Phone keyboards insert the curly ones.
local QUOTES = { '"', "“", "”" }

local function quoteAt(text: string, index: number): string?
	for _, quote in QUOTES do
		if string.sub(text, index, index + #quote - 1) == quote then
			return quote
		end
	end
	return nil
end

--- Splits text into words, starting at the given byte.
function Parser.Tokenize(text: string, from: number?): { Token }
	local tokens: { Token } = {}
	local index = from or 1
	local length = #text

	while index <= length do
		local wordStart = string.find(text, "%S", index)
		if not wordStart then
			break
		end
		index = wordStart

		local opening = quoteAt(text, index)
		local pieces: { string } = {}
		local closed = true

		if opening then
			closed = false
			index += #opening
			while index <= length do
				local character = string.sub(text, index, index)
				local closing = quoteAt(text, index)
				local escaped: string? = nil
				if character == "\\" then
					escaped = if string.sub(text, index + 1, index + 1) == "\\"
						then "\\"
						else quoteAt(text, index + 1)
				end
				if escaped then
					table.insert(pieces, escaped)
					index += 1 + #escaped
				elseif closing then
					index += #closing
					closed = true
					break
				else
					table.insert(pieces, character)
					index += 1
				end
			end
		else
			local wordFinish = string.find(text, "%s", index)
			local last = if wordFinish then wordFinish - 1 else length
			table.insert(pieces, string.sub(text, index, last))
			index = last + 1
		end

		table.insert(tokens, {
			Raw = string.sub(text, wordStart, index - 1),
			Value = table.concat(pieces),
			Start = wordStart,
			Finish = index - 1,
			Quoted = opening ~= nil,
			Closed = closed,
		})
	end

	return tokens
end

--- Words that code can start with, and that are never meant as a player.
local CODE_WORDS: { [string]: boolean } = {}
for _, word in
	string.split(
		"and break do else elseif end false for function if in local nil not or repeat return then true until while "
			.. "continue export type const print warn error assert pcall require game workspace script task math string "
			.. "table player character connect own Instance Vector3 CFrame Color3 Enum",
		" "
	)
do
	CODE_WORDS[word] = true
end

--- Whether the word in front of code says who it is for, when it may be left out. Decided from the text
--- alone: "bob print(1)" is for Bob, whether he exists or not, while in "local x = 1" and "x = 1" all of
--- it is code. An @ in front of a name always makes it one.
local function namesPlayers(text: string, token: Token): boolean
	local after = string.match(text, "^%s+(%S.*)", token.Finish + 1)
	if not after then
		return false -- There would be no code left
	elseif string.sub(token.Raw, 1, 1) == "@" then
		return true
	elseif CODE_WORDS[token.Raw] or string.find(token.Raw, "[%(%[{;=]") then
		return false
	end
	local isComment = string.sub(after, 1, 2) == "--"
	return isComment
		or not (
			string.find(after, "^[=%+%-%*/%%%^%.,:%(%[{\"'`<>~;]")
			or string.find(after, "^and%f[%W]")
			or string.find(after, "^or%f[%W]")
		)
end

--- Makes the last token of a segment out of everything that is left, for a command that takes code or steps.
local function takeCode(text: string, segment: Segment, args: { Types.ArgSpec })
	local tokens = segment.Tokens
	local position = (tokens[1] :: Token).Finish + 1
	for index = 1, #args - 1 do
		local token = Parser.Tokenize(string.sub(text, 1, position + 2000), position)[1]
		if not token then
			break
		elseif args[index].Default and not namesPlayers(text, token) then
			token = {
				Raw = "",
				Value = "",
				Start = position,
				Finish = position - 1,
				Quoted = false,
				Closed = true,
			}
		end
		table.insert(tokens, token)
		position = token.Finish + 1
	end
	segment.Finish = #text
	if #tokens == #args and string.find(text, "%S", position) then
		-- One space or line break is what separates it. The rest belongs to the code.
		local code = string.sub(text, position + 1)
		table.insert(
			tokens,
			{ Raw = code, Value = code, Start = position + 1, Finish = #text, Quoted = false, Closed = true }
		)
	end
end

--- Whether a command takes code, which is always its last argument.
function Parser.TakesCode(args: { Types.ArgSpec }?): boolean
	local last = args and args[#args]
	return last ~= nil and last.Type == "code"
end

--- Whether a command takes everything up to the end of the line: code, or the steps of another command.
function Parser.TakesAll(args: { Types.ArgSpec }?): boolean
	local last = args and args[#args]
	return last ~= nil and (last.Type == "code" or last.Type == "steps")
end

--- Splits a line into command segments. A leading prefix is skipped when present.
--- Empty segments are kept so autocomplete can offer commands right after "&&".
--- `findArgs` gives the arguments of a command by name, to know which ones take everything.
function Parser.Parse(
	text: string,
	prefix: string?,
	findArgs: ((name: string) -> { Types.ArgSpec }?)?
): { Segment }
	local first = 1
	if prefix and prefix ~= "" then
		local contentStart = string.find(text, "%S") or 1
		if string.sub(text, contentStart, contentStart + #prefix - 1) == prefix then
			first = contentStart + #prefix
		end
	end

	local segments: { Segment } = {}
	local current: Segment = { Start = first, Finish = #text, Tokens = {} }

	for _, token in Parser.Tokenize(text, first) do
		local args = if findArgs
				and #current.Tokens == 0
				and token.Raw ~= Parser.CHAIN
			then findArgs(token.Value)
			else nil
		if args and Parser.TakesAll(args) then
			table.insert(current.Tokens, token)
			takeCode(text, current, args)
			break
		elseif token.Raw == Parser.CHAIN then
			current.Finish = token.Start - 1
			table.insert(segments, current)
			current = { Start = token.Finish + 1, Finish = #text, Tokens = {} }
		else
			table.insert(current.Tokens, token)
		end
	end
	table.insert(segments, current)

	return segments
end

--- The value of a "text" argument that begins at the given token: everything up to the end of
--- the segment. A lone quoted word is unwrapped, otherwise quotes are kept as typed.
function Parser.Rest(text: string, segment: Segment, tokenIndex: number): string
	local token = segment.Tokens[tokenIndex]
	if not token then
		return ""
	end
	if token.Quoted and tokenIndex == #segment.Tokens then
		return token.Value
	end
	local rest = string.sub(text, token.Start, segment.Finish)
	return (string.gsub(rest, "%s+$", ""))
end

--- Quotes a value if it would not survive tokenizing as a single word.
function Parser.Quote(value: string): string
	local needsQuotes = value == "" or value == Parser.CHAIN or string.find(value, "%s") or quoteAt(value, 1)
	if not needsQuotes then
		return value
	end
	local escaped = string.gsub(value, "\\", "\\\\")
	for _, quote in QUOTES do
		escaped = string.gsub(escaped, quote, `\\{quote}`)
	end
	return `"{escaped}"`
end

--- "<player> [reason]" style usage text for one command.
function Parser.Usage(name: string, args: { Types.ArgSpec }): string
	local parts = { name }
	for _, arg in args do
		if arg.Pieces then
			local names = {}
			for index, piece in arg.Pieces do
				if index > USAGE_PIECES then
					table.insert(names, "...")
					break
				end
				table.insert(names, if piece.Optional then `[{piece.Name}]` else `<{piece.Name}>`)
			end
			table.insert(parts, table.concat(names, " | "))
			continue
		end
		table.insert(parts, if arg.Optional or arg.Default then `[{arg.Name}]` else `<{arg.Name}>`)
	end
	return table.concat(parts, " ")
end

return Parser
