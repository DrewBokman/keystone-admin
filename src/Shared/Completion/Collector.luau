--!strict
--!native
--[[
	Gathers suggestions for one word and puts them in order.

	Suggestions are ordered by class of match, then by kind, then by how far off a guess is, and
	otherwise stay in the order they were added in.
]]

local CompletionTypes = require(script.Parent.Types)
local Edit = require(script.Parent.Edit)
local Fuzzy = require(script.Parent.Parent.Fuzzy)

type Suggestion = CompletionTypes.Suggestion

--- What to show for a suggestion. The rest of its fields follow from where it goes.
export type Look = {
	Label: string,
	Detail: string?,
	Kind: CompletionTypes.SuggestionKind,
	Matches: { number },
	UserId: number?,
	Color: string?,
	KeepOpen: boolean?,
}

export type Collector = {
	--- Compares a prepared name with lower case text. Returns the class, the positions to
	--- emphasise moved by the offset, and how far off the match is. Don't change the positions.
	Match: (key: Fuzzy.Key, text: string, offset: number?) -> (number?, { number }, number),
	--- Adds a suggestion that puts new text in place of the part being completed.
	--- Something that is already there is not added again.
	Add: (rank: number, new: string, look: Look) -> (),
	--- Runs a function that matches and adds. When nothing begins with what was typed, it is
	--- run again with Match also accepting likely mistakes.
	Search: (search: () -> ()) -> (),
	Finish: () -> { Suggestion },
}

local Collector = {}

--- Combines a class of match with the caller's order of kinds, from 0 to 9.
function Collector.Rank(class: number, kind: number, distance: number?): number
	return class * 10 + kind + math.min(distance or 0, 999) / 1000
end

--- A collector for suggestions that replace the bytes from first to last of the word's value.
function Collector.new(place: CompletionTypes.Place, first: number, last: number): Collector
	local buckets: { [number]: { Suggestion } } = {}
	local added: { [string]: boolean } = {}
	local closest = math.huge
	local isGuessing = false
	--- Most matches start in the same few places, so they share their positions.
	local positionsAt: { [number]: { number } } = {}
	local self = {} :: any

	function self.Match(key: Fuzzy.Key, text: string, offset: number?): (number?, { number }, number)
		if not isGuessing then
			local class, start = Fuzzy.Match(key, text)
			if not class then
				return nil, {}, 0
			end
			if class < closest then
				closest = class
			end
			local from = start + (offset or 0)
			local positions = positionsAt[from]
			if not positions then
				positions = Fuzzy.Positions(from, #text)
				positionsAt[from] = positions
			end
			return class, positions, 0
		end

		local class, positions, distance = Fuzzy.Guess(key, text)
		if not class or (class == Fuzzy.SUBSEQUENCE and closest < math.huge) then
			return nil, {}, 0
		end
		if offset then
			for index, position in positions do
				positions[index] = position + offset
			end
		end
		return class, positions, distance
	end

	function self.Add(rank: number, new: string, look: Look)
		if added[new] then
			return
		end
		added[new] = true

		local keepOpen = look.KeepOpen == true
		local edit = Edit.Replace(place.Word, first, last, new, keepOpen)
		local suggestion: Suggestion = {
			Label = look.Label,
			Detail = look.Detail,
			Kind = look.Kind,
			Insert = edit.Insert,
			ReplaceStart = edit.ReplaceStart,
			ReplaceFinish = edit.ReplaceFinish,
			Matches = look.Matches,
			UserId = look.UserId,
			Color = look.Color,
			KeepOpen = keepOpen,
			Continues = place.Continues and not keepOpen,
			Caret = edit.Caret,
		}
		local bucket = buckets[rank]
		if bucket then
			table.insert(bucket, suggestion)
		else
			buckets[rank] = { suggestion }
		end
	end

	function self.Search(search: () -> ())
		search()
		if closest > Fuzzy.PREFIX then
			isGuessing = true
			search()
			isGuessing = false
		end
	end

	function self.Finish(): { Suggestion }
		local ranks: { number } = {}
		for rank in buckets do
			table.insert(ranks, rank)
		end
		table.sort(ranks)
		local suggestions: { Suggestion } = {}
		for _, rank in ranks do
			table.move(buckets[rank], 1, #buckets[rank], #suggestions + 1, suggestions)
		end
		return suggestions
	end

	return self
end

return Collector
