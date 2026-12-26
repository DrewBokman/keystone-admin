--!strict
--- Words for players that mean something when nobody runs the command, as in a scheduled event: "all" does, "me" and
--- "nearest" don't.

local Alone = {}

local WORDS = { all = true, random = true, staff = true, nonstaff = true, alive = true, dead = true }
--- Beginnings after which something has to follow.
local BEGINNINGS = { ["%"] = true, ["#"] = true, ["role:"] = true, ["newer:"] = true }

--- The first entry of a list that needs somebody who is there, or nil.
function Alone.FindOther(text: string): string?
	for _, piece in string.split(string.lower(text), ",") do
		local entry = string.gsub(string.match(piece, "^%s*(.-)%s*$") :: string, "^%-", "")
		local isFine = entry == ""
			or WORDS[entry]
			or string.match(entry, "^%%.")
			or string.match(entry, "^#%d+$")
			or string.match(entry, "^role:.")
			or string.match(entry, "^newer:%d")
		if not isFine then
			return entry
		end
	end
	return nil
end

--- Whether a word can be used or be the beginning of one that can.
function Alone.Fits(word: string): boolean
	return BEGINNINGS[string.lower(word)] == true or Alone.FindOther(word) == nil
end

return Alone
