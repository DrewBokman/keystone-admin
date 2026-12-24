--!strict
--!native
--[[
	Matches what someone typed against a name.

	Results fall into classes, best first. Callers compare classes before anything else, so a
	guess never comes before a name that really contains the text.
]]

local Fuzzy = {}

Fuzzy.EXACT = 1
Fuzzy.PREFIX = 2
--- At the start of a later word: "builder" in "BobTheBuilder".
Fuzzy.WORD = 3
Fuzzy.CONTAINS = 4
--- One letter missing, added, wrong or swapped with its neighbour.
Fuzzy.TYPO = 5
--- The same letters in order, with others between them.
Fuzzy.SUBSEQUENCE = 6

--- A name prepared for matching.
export type Key = {
	Lower: string,
	--- Where later words start.
	Starts: { number },
}

--- 1 for lower case letters, 2 for upper case, 3 for digits, 4 for other characters, 0 for the rest.
local function kindOf(byte: number): number
	if byte >= 97 and byte <= 122 then
		return 1
	elseif byte >= 65 and byte <= 90 then
		return 2
	elseif byte >= 48 and byte <= 57 then
		return 3
	elseif byte >= 128 then
		return 4
	end
	return 0
end

--- Prepares a name. Worth keeping, since the same names are matched on every key press.
function Fuzzy.Prepare(text: string): Key
	local starts = {}
	local previous = if text == "" then 0 else kindOf(string.byte(text, 1))
	for index = 2, #text do
		local kind = kindOf(string.byte(text, index))
		-- "Bob" is one word although it changes from upper to lower case.
		if kind ~= 0 and kind ~= previous and not (previous == 2 and kind == 1) then
			table.insert(starts, index)
		end
		previous = kind
	end
	return { Lower = string.lower(text), Starts = starts }
end

--- Finds text as typed. Returns its class and where it starts. The text has to be lower case.
function Fuzzy.Match(key: Key, typed: string): (number?, number)
	local lower = key.Lower
	local at = string.find(lower, typed, 1, true)
	if not at then
		return nil, 0
	end
	if at == 1 then
		return if #lower == #typed then Fuzzy.EXACT else Fuzzy.PREFIX, 1
	end
	for _, start in key.Starts do
		if start >= at and string.sub(lower, start, start + #typed - 1) == typed then
			return Fuzzy.WORD, start
		end
	end
	-- A single letter is inside nearly everything.
	if #typed < 2 then
		return nil, 0
	end
	return Fuzzy.CONTAINS, at
end

--- The positions covered by a match that starts at the given one.
function Fuzzy.Positions(start: number, length: number): { number }
	local positions = {}
	for index = start, start + length - 1 do
		table.insert(positions, index)
	end
	return positions
end

--- Whether typed is one mistake away from the beginning of a name.
local function matchTypo(lower: string, typed: string): { number }?
	local length = #typed
	if length < 3 then
		return nil
	end

	local at = 1
	while at <= length and string.byte(lower, at) == string.byte(typed, at) do
		at += 1
	end
	if at > length then
		return nil
	end

	local function restMatches(typedFrom: number, lowerFrom: number): boolean
		local count = length - typedFrom + 1
		return string.sub(typed, typedFrom) == string.sub(lower, lowerFrom, lowerFrom + count - 1)
	end

	local covered: number? = nil
	if
		at < length
		and string.byte(typed, at) == string.byte(lower, at + 1)
		and string.byte(typed, at + 1) == string.byte(lower, at)
		and restMatches(at + 2, at + 2)
	then
		covered = length
	elseif at == 1 then
		-- A wrong first letter with nothing else to go on fits too many names.
		return nil
	elseif restMatches(at, at + 1) then
		covered = length + 1
	elseif at < length or length >= 4 then
		if restMatches(at + 1, at + 1) and at < length then
			covered = length
		elseif restMatches(at + 1, at) then
			covered = length - 1
		end
	end

	return if covered then Fuzzy.Positions(1, math.min(covered, #lower)) else nil
end

local function matchSubsequence(lower: string, typed: string): { number }?
	if #typed < 2 or string.byte(lower, 1) ~= string.byte(typed, 1) then
		return nil
	end
	local positions = {}
	local from = 1
	for index = 1, #typed do
		local at = string.find(lower, string.sub(typed, index, index), from, true)
		if not at then
			return nil
		end
		table.insert(positions, at)
		from = at + 1
	end
	return positions
end

--- Guesses, for text that Match doesn't find. Returns the class, the positions and how far off
--- it is within that class, lower being closer.
function Fuzzy.Guess(key: Key, typed: string): (number?, { number }, number)
	-- Working on single bytes would split other characters.
	if string.find(typed, "[\128-\255]") then
		return nil, {}, 0
	end
	local typo = matchTypo(key.Lower, typed)
	if typo then
		return Fuzzy.TYPO, typo, math.abs(#key.Lower - #typed)
	end
	local scattered = matchSubsequence(key.Lower, typed)
	if scattered then
		return Fuzzy.SUBSEQUENCE, scattered, scattered[#scattered] - #typed
	end
	return nil, {}, 0
end

return Fuzzy
