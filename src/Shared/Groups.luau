--!strict
--- Whether what is typed for players uses a word that can stand for many of them, such as "all" or "%red".

local Selectors = require(script.Parent.Selectors)

local Groups = {}

--- The first such word in a list of players, or nil. Naming several is not a surprise to whoever typed the names.
function Groups.Find(text: string): string?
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

--- Whether an entry of a list of players is such a word, or one that finds somebody by itself, such as "me". An
--- exact username isn't.
function Groups.IsWord(entry: string): boolean
	local lowered = string.lower(entry)
	for _, selector in Selectors do
		local matches = if selector.Takes
			then selector.Takes ~= "player" and string.sub(lowered, 1, #selector.Text) == selector.Text
			else lowered == selector.Text
		if matches then
			return true
		end
	end
	return false
end

return Groups
