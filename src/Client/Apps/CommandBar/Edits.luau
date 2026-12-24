--!strict
--[[
	Changes to a line of commands that are more than typing a character. Pure functions of the
	text and the caret, which is the byte it is in front of, as in TextBox.CursorPosition.
]]

local Keystone = script.Parent.Parent.Parent.Parent
local Autocomplete = require(Keystone.Shared.Autocomplete)
local Parser = require(Keystone.Shared.Parser)
local Types = require(Keystone.Shared.Types)

local Edits = {}

--- Where the character that a byte belongs to starts.
local function characterAt(text: string, byte: number): number
	while byte > 1 and string.find(text, "^[\128-\191]", byte) do
		byte -= 1
	end
	return byte
end

--- Turns what a text box holds after an edit into a line of commands: without tabs and line
--- breaks, and within the limit. The caret is behind what was typed or pasted.
function Edits.Clean(raw: string, before: string, caret: number, limit: number): (string, number)
	local text = raw
	local tab = string.find(raw, "\t", 1, true)
	if tab and #raw == #before + 1 then
		-- The Tab key, which completes. In pasted text a tab separates words.
		text = string.sub(raw, 1, tab - 1) .. string.sub(raw, tab + 1)
		if caret > tab then
			caret -= 1
		end
	end
	text = string.gsub(text, "[\t\r\n]", " ")

	if #text > limit then
		-- What was added goes, rather than the end of what was there.
		local from = characterAt(text, math.max(1, caret - (#text - limit)))
		text = string.sub(text, 1, from - 1) .. string.sub(text, caret)
		text = string.sub(text, 1, characterAt(text, limit + 1) - 1)
		caret = math.min(from, #text + 1)
	end
	return text, caret
end

--- Puts a word at the caret, in place of the one that is there. Only up to a comma in a list.
function Edits.PutWord(text: string, caret: number, word: string, continues: boolean): (string, number)
	local first, last = caret, caret - 1
	while first > 1 and not string.find(text, "^[%s,]", first - 1) do
		first -= 1
	end
	while last < #text and not string.find(text, "^[%s,]", last + 1) do
		last += 1
	end
	return Autocomplete.Apply(text, {
		Label = word,
		Kind = "selector",
		Insert = word,
		ReplaceStart = first,
		ReplaceFinish = last,
		Matches = {},
		KeepOpen = false,
		Continues = continues,
	})
end

--- Adds a comma to the list that ends before the caret, without the space that completing adds.
function Edits.PutComma(text: string, caret: number): (string, number)
	local before = string.gsub(string.sub(text, 1, caret - 1), "%s+$", "")
	return `{before},{string.sub(text, caret)}`, #before + 2
end

--- Starts another command after the line.
function Edits.PutChain(text: string): (string, number)
	local new = `{string.gsub(text, "%s+$", "")} {Parser.CHAIN} `
	return new, #new + 1
end

--- For Parser.Parse, to know which commands take code.
type FindArgs = (name: string) -> { Types.ArgSpec }?

--- The commands of a line, without empty ones.
local function commandsOf(text: string, prefix: string, findArgs: FindArgs?): { number }
	local starts = {}
	for _, segment in Parser.Parse(text, prefix, findArgs) do
		if segment.Tokens[1] then
			table.insert(starts, segment.Tokens[1].Start)
		end
	end
	return starts
end

--- How many commands a line has.
function Edits.Count(text: string, prefix: string, findArgs: FindArgs?): number
	return #commandsOf(text, prefix, findArgs)
end

--- What is left of a line after its first commands have run.
function Edits.Without(text: string, prefix: string, count: number, findArgs: FindArgs?): string
	local start = commandsOf(text, prefix, findArgs)[count + 1]
	return if start then string.sub(text, start) else ""
end

return Edits
