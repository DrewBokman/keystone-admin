--!strict
--!native
--- Suggests commands by name, alias, likely misspelling and description.

local CompletionTypes = require(script.Parent.Types)
local Fuzzy = require(script.Parent.Parent.Fuzzy)
local Types = require(script.Parent.Parent.Types)

type CatalogCommand = Types.CatalogCommand
type Suggestion = CompletionTypes.Suggestion
type Usage = { [string]: number }

--- A command prepared for matching.
type Entry = {
	Command: CatalogCommand,
	Name: Fuzzy.Key,
	Aliases: { { Text: string, Key: Fuzzy.Key } },
	--- Words of the name, aliases, category and description, without filler.
	Words: { string },
}

type Prepared = { Entries: { Entry }, ByName: { [string]: CatalogCommand } }

type Match = {
	Command: CatalogCommand,
	Rank: number,
	--- How far off a guess is, lower being closer.
	Distance: number,
	Matches: { number },
	Alias: string?,
}

local Commands = {}

--- Rank of commands found by their description. Those named by one of the words come just before.
--- Other ranks are twice the class from Fuzzy, plus one for an alias.
local DESCRIBED = 100

--- Most commands shown under "Recent".
local MAX_RECENT = 5

--- Shown first to someone who hasn't used any command yet. Those missing from the catalog are
--- left out.
local COMMON = { "kick", "ban", "mute", "warn", "goto", "bring", "heal", "fly", "announce", "help" }

--- Words that say nothing about which command is meant.
local FILLER: { [string]: boolean } = {}
for _, word in
	string.split(
		"a an and are be by for from get give how i in into is it its let me my of on or please so "
			.. "that the their them they this to want who with you your make player players",
		" "
	)
do
	FILLER[word] = true
end

local cache: { [Types.Catalog]: Prepared } = setmetatable({}, { __mode = "k" }) :: any

--- The words of a text that carry meaning, in lower case.
local function readWords(text: string): { string }
	local words = {}
	for word in string.gmatch(string.lower(text), "[%w\128-\255]+") do
		if not FILLER[word] then
			table.insert(words, word)
		end
	end
	return words
end

local function prepare(catalog: Types.Catalog): Prepared
	local existing = cache[catalog]
	if existing then
		return existing
	end

	local entries: { Entry } = {}
	local byName = {}
	for _, command in catalog.Commands do
		local aliases = {}
		for _, alias in command.Aliases do
			table.insert(aliases, { Text = alias, Key = Fuzzy.Prepare(alias) })
			byName[string.lower(alias)] = command
		end
		local searchable = `{command.Name} {table.concat(command.Aliases, " ")} {command.Description}`
		table.insert(entries, {
			Command = command,
			Name = Fuzzy.Prepare(command.Name),
			Aliases = aliases,
			Words = readWords(searchable),
		})
	end
	for _, command in catalog.Commands do
		byName[string.lower(command.Name)] = command
	end
	table.sort(entries, function(a: Entry, b: Entry)
		return a.Command.Name < b.Command.Name
	end)

	local prepared = { Entries = entries, ByName = byName }
	cache[catalog] = prepared
	return prepared
end

--- The best way to match one command, or nil. Guesses are only made when asked for.
local function matchEntry(entry: Entry, typed: string, guess: boolean): Match?
	local best: Match? = nil

	local function consider(rank: number, distance: number, matches: { number }, alias: string?)
		if not best or rank < best.Rank or (rank == best.Rank and distance < best.Distance) then
			best = {
				Command = entry.Command,
				Rank = rank,
				Distance = distance,
				Matches = matches,
				Alias = alias,
			}
		end
	end

	local function try(key: Fuzzy.Key, alias: string?)
		local class, start = Fuzzy.Match(key, typed)
		local distance = 0
		local matches: { number }? = nil
		if not class and guess then
			class, matches, distance = Fuzzy.Guess(key, typed)
		end
		if class then
			consider(
				class * 2 + (if alias then 1 else 0),
				distance,
				if alias then {} else matches or Fuzzy.Positions(start, #typed),
				alias
			)
		end
	end

	try(entry.Name)
	for _, alias in entry.Aliases do
		try(alias.Key, alias.Text)
	end
	return best
end

local ENDINGS: { [string]: boolean } =
	{ s = true, es = true, d = true, ed = true, ing = true, er = true, ers = true }

--- Whether a typed word is the beginning of another, or is it with an ending as in "flying".
local function sameWord(typed: string, word: string): boolean
	return string.sub(word, 1, #typed) == typed
		or (
			#word >= 3
			and string.sub(typed, 1, #word) == word
			and ENDINGS[string.sub(typed, #word + 1)] == true
		)
end

--- Commands whose name or description mentions the most of the given words.
local function searchDescriptions(entries: { Entry }, typed: string): { Match }
	local wanted = {}
	for _, word in readWords(typed) do
		if #word >= 3 then
			table.insert(wanted, word)
		end
	end

	local found: { Match } = {}
	local most = 1
	for _, entry in entries do
		local count = 0
		local named = false
		for _, typedWord in wanted do
			for _, word in entry.Words do
				if sameWord(typedWord, word) then
					count += 1
					break
				end
			end
			named = named or typedWord == entry.Name.Lower
		end
		if count > most then
			most = count
			table.clear(found)
		end
		if count == most then
			table.insert(found, {
				Command = entry.Command,
				Rank = if named then DESCRIBED - 1 else DESCRIBED,
				Distance = 0,
				Matches = {},
			})
		end
	end
	return found
end

local function sortMatches(matches: { Match }, usage: Usage)
	table.sort(matches, function(a: Match, b: Match)
		if a.Rank ~= b.Rank then
			return a.Rank < b.Rank
		end
		local usageA, usageB = usage[a.Command.Name] or 0, usage[b.Command.Name] or 0
		if usageA ~= usageB then
			return usageA > usageB
		end
		if a.Distance ~= b.Distance then
			return a.Distance < b.Distance
		end
		return a.Command.Name < b.Command.Name
	end)
end

--- Everything, for when nothing has been typed: recent, then common, then by category.
local function browse(entries: { Entry }, usage: Usage): { { Command: CatalogCommand, Group: string } }
	local listed: { { Command: CatalogCommand, Group: string } } = {}
	local seen: { [CatalogCommand]: boolean } = {}
	local function add(command: CatalogCommand, group: string)
		if not seen[command] then
			seen[command] = true
			table.insert(listed, { Command = command, Group = group })
		end
	end

	local used: { CatalogCommand } = {}
	local byName: { [string]: CatalogCommand } = {}
	local rest: { CatalogCommand } = {}
	for _, entry in entries do
		local command = entry.Command
		byName[command.Name] = command
		table.insert(rest, command)
		if (usage[command.Name] or 0) > 0 then
			table.insert(used, command)
		end
	end

	table.sort(used, function(a: CatalogCommand, b: CatalogCommand)
		if usage[a.Name] ~= usage[b.Name] then
			return usage[a.Name] > usage[b.Name]
		end
		return a.Name < b.Name
	end)
	for index = 1, math.min(#used, MAX_RECENT) do
		add(used[index], "Recent")
	end
	for _, name in COMMON do
		if byName[name] then
			add(byName[name], "Common")
		end
	end

	table.sort(rest, function(a: CatalogCommand, b: CatalogCommand)
		if a.Category ~= b.Category then
			return a.Category < b.Category
		end
		return a.Name < b.Name
	end)
	for _, command in rest do
		add(command, command.Category)
	end
	return listed
end

--- A command by name or alias.
function Commands.Find(catalog: Types.Catalog, name: string): CatalogCommand?
	return prepare(catalog).ByName[string.lower(name)]
end

--- What names a command.
type Named = { Name: string, Aliases: { string } }

--- Whether a name was typed with one mistake: a letter too many, too few or wrong, or two swapped.
local function isMistyped(name: string, typed: string): boolean
	local all = #name
	-- Fuzzy takes a wrong or missing last letter for the beginning of something longer.
	if all >= 4 and (#typed == all or #typed == all - 1) then
		if string.sub(typed, 1, all - 1) == string.sub(name, 1, all - 1) then
			return true
		end
	end
	local class, covered = Fuzzy.Guess(Fuzzy.Prepare(name), typed)
	return class == Fuzzy.TYPO and #covered == all
end

--- The command whose name or alias is one typing mistake away, or nil. The result is only a guess, so it
--- must never be run without asking.
function Commands.Closest<T>(commands: { T & Named }, typed: string): T?
	local lowered = string.lower(typed)
	local best: (T & Named)? = nil
	local least = math.huge
	for _, command in commands do
		local function consider(name: string, penalty: number)
			local rank = math.abs(#name - #lowered) * 2 + penalty
			-- One mistake changes the length by one at most.
			if
				math.abs(#name - #lowered) <= 1
				and rank < least
				and name ~= lowered
				and isMistyped(name, lowered)
			then
				best, least = command, rank
			end
		end
		consider(command.Name, 0)
		for _, alias in command.Aliases do
			consider(alias, 1)
		end
	end
	return best
end

--- The answer to a name that isn't a command. Only give it commands that the player may use, since it
--- may name one of them.
function Commands.Unknown<T>(commands: { T & Named }, typed: string): string
	local closest: Named? = Commands.Closest(commands, typed) :: any
	local guess = if closest then ` Did you mean {closest.Name}?` else ""
	return `There is no command "{typed}" you can use.{guess}`
end

--- A suggestion that is still missing the position it goes to.
local function toSuggestion(command: CatalogCommand, detail: string?, matches: { number }?): Suggestion
	return {
		Label = command.Name,
		Detail = detail or command.Description,
		Kind = "command",
		Insert = command.Name,
		ReplaceStart = 1,
		ReplaceFinish = 0,
		Matches = matches or {},
		Dangerous = command.Dangerous,
		KeepOpen = false,
		Continues = #command.Args > 0,
	}
end

--- The command that was probably meant by a misspelled name, as a suggestion for that name.
function Commands.Correct(catalog: Types.Catalog, typed: string): Suggestion?
	local command = Commands.Closest(catalog.Commands, typed)
	return if command then toSuggestion(command) else nil
end

--- Commands that fit a phrase such as "make fly". Positions are left for the caller to fill in.
function Commands.Search(catalog: Types.Catalog, phrase: string, usage: Usage): { Suggestion }
	local matches = searchDescriptions(prepare(catalog).Entries, phrase)
	sortMatches(matches, usage)
	local suggestions = {}
	for _, match in matches do
		table.insert(suggestions, toSuggestion(match.Command))
	end
	return suggestions
end

--- Suggestions for a command name. Positions are left for the caller to fill in.
--- The second result says whether any of them really contains what was typed.
function Commands.Suggest(catalog: Types.Catalog, typed: string, usage: Usage): ({ Suggestion }, boolean)
	local entries = prepare(catalog).Entries
	local lowered = string.lower(typed)
	local suggestions: { Suggestion } = {}

	if lowered == "" then
		for _, item in browse(entries, usage) do
			local suggestion = toSuggestion(item.Command)
			suggestion.Group = item.Group
			table.insert(suggestions, suggestion)
		end
		return suggestions, true
	end

	local matches: { Match } = {}
	local closest = math.huge
	for _, entry in entries do
		local match = matchEntry(entry, lowered, false)
		if match then
			closest = math.min(closest, match.Rank)
			table.insert(matches, match)
		end
	end
	local isReal = #matches > 0

	-- Once something starts with the text it is probably spelled right, so guesses would only
	-- be in the way.
	if closest >= Fuzzy.WORD * 2 then
		local known: { [CatalogCommand]: boolean } = {}
		for _, match in matches do
			known[match.Command] = true
		end
		local typos, scattered = {}, {}
		for _, entry in entries do
			local match = if known[entry.Command] then nil else matchEntry(entry, lowered, true)
			if match then
				table.insert(if match.Rank < Fuzzy.SUBSEQUENCE * 2 then typos else scattered, match)
			end
		end
		if #matches == 0 and #typos == 0 then
			local guessed: { [CatalogCommand]: boolean } = {}
			for _, match in scattered do
				guessed[match.Command] = true
			end
			matches = scattered
			for _, match in searchDescriptions(entries, lowered) do
				if not guessed[match.Command] then
					table.insert(matches, match)
				end
			end
		else
			table.move(typos, 1, #typos, #matches + 1, matches)
		end
	end

	sortMatches(matches, usage)
	for _, match in matches do
		local detail = if match.Alias then `Also called {match.Alias}. {match.Command.Description}` else nil
		table.insert(suggestions, toSuggestion(match.Command, detail, match.Matches))
	end
	return suggestions, isReal
end

return Commands
