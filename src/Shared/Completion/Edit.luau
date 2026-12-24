--!strict
--- Finds the word around the caret and rewrites parts of it, taking care of quotes.

local CompletionTypes = require(script.Parent.Types)
local Parser = require(script.Parent.Parent.Parser)
local Types = require(script.Parent.Parent.Types)

type Suggestion = CompletionTypes.Suggestion
type Word = CompletionTypes.Word

local Edit = {}

--- What replaces a part of a word. The fields are those of a Suggestion.
export type Replacement = { Insert: string, ReplaceStart: number, ReplaceFinish: number, Caret: number? }

--- An empty word at the caret, for typing something new there.
function Edit.NewWord(caret: number): Word
	return {
		Start = caret,
		Finish = caret - 1,
		Value = "",
		Offset = 0,
		Quoted = false,
		Open = false,
		Caret = caret,
	}
end

--- The word made of a token that the caret is in or next to.
function Edit.ReadWord(text: string, token: Types.Token, caret: number): Word
	local before = Parser.Tokenize(string.sub(text, 1, caret - 1), token.Start)[1]
	local typed = if before then before.Value else ""
	if not token.Closed then
		-- Without a closing quote the token swallows the rest of the line, which was not meant
		-- to be part of this word. Only what is before the caret certainly is.
		return {
			Start = token.Start,
			Finish = caret - 1,
			Value = typed,
			Offset = #typed,
			Quoted = true,
			Open = true,
			Caret = caret,
		}
	end
	return {
		Start = token.Start,
		Finish = token.Finish,
		Value = token.Value,
		Offset = math.min(#typed, #token.Value),
		Quoted = token.Quoted,
		Open = false,
		Caret = caret,
	}
end

--- Replaces the bytes from first to last of a word's value, adding quotes when it needs them.
--- With keepOpen the user goes on typing directly after the new part.
function Edit.Replace(word: Word, first: number, last: number, new: string, keepOpen: boolean): Replacement
	--- For a part that can stand in the text as it is.
	local function replaceDirectly(): Replacement
		return {
			Insert = new,
			ReplaceStart = word.Start + first - 1,
			ReplaceFinish = word.Start + last - 1,
			-- The rest of the word follows, such as other entries of a list.
			Caret = if last < #word.Value then #new else nil,
		}
	end
	-- Nearly every username. Skips the rest, which adds up with hundreds of players.
	if not word.Quoted and string.find(new, "^[%w_]+$") then
		return replaceDirectly()
	end

	local before = string.sub(word.Value, 1, first - 1)
	local after = string.sub(word.Value, last + 1)
	local value = before .. new .. after
	local quoted = Parser.Quote(value)
	if not word.Quoted and quoted == value then
		return replaceDirectly()
	end

	local insert = quoted
	local caret: number? = nil
	if quoted ~= value then
		if keepOpen and after == "" and (word.Open or not word.Quoted) then
			insert = string.sub(quoted, 1, -2)
		elseif keepOpen or after ~= "" then
			-- The space makes sure that this part is quoted as well. It and the quote don't count.
			caret = #Parser.Quote(`{before}{new} `) - 2
		end
	elseif after ~= "" then
		caret = #before + #new
	end
	return { Insert = insert, ReplaceStart = word.Start, ReplaceFinish = word.Finish, Caret = caret }
end

--- Puts a suggestion into the text. Returns the new text and the position of the caret.
function Edit.Apply(text: string, suggestion: Suggestion): (string, number)
	local before = string.sub(text, 1, suggestion.ReplaceStart - 1) .. suggestion.Insert
	local after = string.sub(text, suggestion.ReplaceFinish + 1)

	if suggestion.Caret then
		return before .. after, #before - #suggestion.Insert + suggestion.Caret + 1
	end
	if suggestion.KeepOpen then
		return before .. after, #before + 1
	end

	if string.find(after, "^%s*$") then
		if suggestion.Continues then
			if after == "" then
				after = " "
			end
			return before .. after, #before + 2
		end
	elseif not string.find(after, "^%s") then
		-- Something else starts right here, such as a word the caret was in front of.
		after = " " .. after
	end
	return before .. after, #before + 1
end

return Edit
