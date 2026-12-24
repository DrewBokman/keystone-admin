--!strict
--[[
	A text argument that is made of several, with | between them, such as the question and the options of a poll:

		;poll Which map? | Desert | Forest

	The server splits it with this, and the interface shows every piece as if it were an argument of its own.
]]

local Types = require(script.Parent.Types)

type ArgSpec = Types.ArgSpec

--- Where the caret is in such an argument.
export type Place = {
	--- Which piece it is, and the bytes of the line that belong to it. Finish is Start - 1 when it is empty.
	Index: number,
	Start: number,
	Finish: number,
	--- Something is written in it.
	IsFilled: boolean,
	--- Another piece can be started at the caret.
	CanGoOn: boolean,
}

local Pieces = {}

Pieces.SEPARATOR = "|"

--- How many are listed at once.
local MOST_LISTED = 4
--- How many are listed before anything is typed.
local LISTED_FIRST = 3

--- A piece without the space and the quotes around it.
local function clean(piece: string): string
	local text = string.match(piece, "^%s*(.-)%s*$") :: string
	local inside = string.match(text, '^"([^"]*)"$')
	return if inside then string.match(inside, "^%s*(.-)%s*$") :: string else text
end

--- The pieces of a text, without empty ones.
function Pieces.Split(text: string): { string }
	local pieces: { string } = {}
	for _, piece in string.split(text, Pieces.SEPARATOR) do
		local cleaned = clean(piece)
		if cleaned ~= "" then
			table.insert(pieces, cleaned)
		end
	end
	return pieces
end

--- What is wrong with a text, or nil. The second result says that something is only missing yet.
function Pieces.Check(spec: ArgSpec, text: string): (string?, boolean)
	local specs = spec.Pieces or {}
	local pieces = Pieces.Split(text)
	local least = spec.LeastPieces or 1
	if #pieces == 0 then
		return `Still needs {specs[1].Name}.`, true
	elseif #pieces > #specs then
		return `There can be at most {#specs - 1} after the {specs[1].Name}.`, false
	end
	for index, piece in pieces do
		local limit = specs[index].MaxLength
		if limit and (utf8.len(piece) or math.huge) > limit then
			return `{specs[index].Name} can be at most {limit} characters long.`, false
		end
	end
	if #pieces > 1 and #pieces < least then
		return `Still needs {specs[#pieces + 1].Name}.`, true
	end
	return nil, false
end

--- Finds the piece that the caret is in. First and last are the bytes of the whole argument in the line.
function Pieces.Find(spec: ArgSpec, text: string, first: number, last: number, caret: number): Place
	local index, start, finish = 1, first, last
	while true do
		local at = string.find(text, Pieces.SEPARATOR, start, true)
		if not at or at > last then
			break
		elseif at >= caret then
			finish = at - 1
			break
		end
		index += 1
		start = at + 1
	end
	local isFilled = string.find(string.sub(text, start, finish), "%S") ~= nil
	return {
		Index = index,
		Start = start,
		Finish = finish,
		IsFilled = isFilled,
		CanGoOn = isFilled and finish == last and index < #(spec.Pieces or {}) and not string.find(
			string.sub(text, caret, finish),
			"%S"
		),
	}
end

--- The first and last piece to list while one of them is typed: with the one after it, and never too many.
function Pieces.Range(spec: ArgSpec, index: number): (number, number)
	local last = math.min(math.max(LISTED_FIRST, index + 1), #(spec.Pieces or {}))
	return math.max(1, last - MOST_LISTED + 1), last
end

return Pieces
