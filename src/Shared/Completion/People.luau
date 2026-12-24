--!strict
--!native
--[[
	Suggests and reads arguments that name players.

	What a list like "bob,%red,-me" means is decided by Server/Targets.luau. This follows the
	same rules as far as a client can, and says so in words where it can't.
]]

local Collector = require(script.Parent.Collector)
local CompletionTypes = require(script.Parent.Types)
local Fuzzy = require(script.Parent.Parent.Fuzzy)
local Selectors = require(script.Parent.Parent.Selectors)
local Types = require(script.Parent.Parent.Types)

type ArgSpec = Types.ArgSpec
type Check = CompletionTypes.Check
type Person = CompletionTypes.Person
type Place = CompletionTypes.Place
type Suggestion = CompletionTypes.Suggestion
type World = CompletionTypes.World

--- Someone prepared for matching.
type Entry = {
	Person: Person,
	Id: string,
	Name: Fuzzy.Key,
	Display: Fuzzy.Key,
	--- "Display name @username", or just the name when both are the same.
	Label: string,
	--- Where the username starts in Label, minus one.
	NameOffset: number,
}

type TeamEntry = { Name: string, Color: string?, Key: Fuzzy.Key, Members: number }

type Prepared = {
	Entries: { Entry },
	Everyone: { Person },
	Teams: { TeamEntry },
	--- Results of findPerson by text.
	Found: { [string]: { Person: Person?, Problem: string? } },
}

--- What one entry of a list stands for. Everything is nil when Problem is set.
type Meaning = {
	People: { Person }?,
	--- The person was named directly, so not being allowed to act on them is a mistake.
	Direct: boolean?,
	Vague: string?,
	Problem: string?,
	Kind: "player" | "selector",
}

local People = {}

-- Order within the same class of match.
local KIND_SELECTOR = 0
local KIND_NAME = 1
local KIND_DISPLAY = 2
local KIND_TEAM = 3
local KIND_ROLE = 4
local KIND_LAST = 5

--- Puts people the user can't act on after everything else.
local BLOCKED = 1000
--- Added to the rank of a selector, team or role that isn't typed in full, which puts it behind the people
--- who match. Taking the first suggestion must never hit a group when someone was meant.
local GROUP = 100

--- Values offered for selectors that take a number.
local NUMBERS: { [string]: { number } } = {
	["radius:"] = { 10, 25, 50, 100 },
	["newer:"] = { 1, 7, 30 },
	["#"] = { 1, 2, 3, 5 },
}

--- Selectors a client can work out. Everything else is described instead.
local KNOWN: { [string]: (person: Person, me: Person, level: number) -> boolean } = {
	me = function(person, me)
		return person.UserId == me.UserId
	end,
	all = function()
		return true
	end,
	others = function(person, me)
		return person.UserId ~= me.UserId
	end,
	team = function(person, me)
		return person.Team == me.Team
	end,
	enemies = function(person, me)
		return person.Team ~= me.Team
	end,
	staff = function(_, _, level)
		return level > 0
	end,
	nonstaff = function(_, _, level)
		return level <= 0
	end,
}

--- Selectors that are a whole word on their own.
local WORDS: { [string]: Selectors.Selector } = {}
local wordKeys: { [string]: Fuzzy.Key } = {}
for _, selector in Selectors do
	if not selector.Takes then
		WORDS[selector.Text] = selector
	end
	wordKeys[selector.Text] = Fuzzy.Prepare(selector.Text)
end

local worlds: { [World]: Prepared } = setmetatable({}, { __mode = "k" }) :: any
local roleMaps: { [Types.Catalog]: { [string]: Types.CatalogRole } } = setmetatable({}, { __mode = "k" }) :: any

local function trim(text: string): string
	return string.match(text, "^%s*(.-)%s*$") :: string
end

local function prepare(world: World): Prepared
	local existing = worlds[world]
	if existing then
		return existing
	end

	local everyone = table.clone(world.People)
	local includesMe = false
	for _, person in everyone do
		includesMe = includesMe or person.UserId == world.Me.UserId
	end
	if not includesMe then
		table.insert(everyone, world.Me)
	end

	local entries: { Entry } = {}
	local members: { [string]: number } = {}
	for _, person in everyone do
		local same = person.DisplayName == person.Name
		table.insert(entries, {
			Person = person,
			Id = tostring(person.UserId),
			Name = Fuzzy.Prepare(person.Name),
			Display = Fuzzy.Prepare(person.DisplayName),
			Label = if same then person.Name else `{person.DisplayName} @{person.Name}`,
			NameOffset = if same then 0 else #person.DisplayName + 2,
		})
		if person.Team then
			members[person.Team] = (members[person.Team] or 0) + 1
		end
	end
	table.sort(entries, function(a: Entry, b: Entry)
		if a.Display.Lower ~= b.Display.Lower then
			return a.Display.Lower < b.Display.Lower
		elseif a.Name.Lower ~= b.Name.Lower then
			return a.Name.Lower < b.Name.Lower
		end
		return a.Person.UserId < b.Person.UserId
	end)

	local teams: { TeamEntry } = {}
	for _, team in world.Teams do
		table.insert(teams, {
			Name = team.Name,
			Color = team.Color,
			Key = Fuzzy.Prepare(team.Name),
			Members = members[team.Name] or 0,
		})
	end

	local prepared = { Entries = entries, Everyone = everyone, Teams = teams, Found = {} }
	worlds[world] = prepared
	return prepared
end

--- A role by its ID.
function People.FindRole(catalog: Types.Catalog, id: string): Types.CatalogRole?
	local roles = roleMaps[catalog]
	if not roles then
		roles = {}
		for _, role in catalog.Roles do
			roles[string.lower(role.Id)] = role
		end
		roleMaps[catalog] = roles
	end
	return roles[id] or roles[string.lower(id)]
end

local function levelOf(catalog: Types.Catalog, person: Person): number
	local role = if person.Role then People.FindRole(catalog, person.Role) else nil
	return if role then role.Level else 0
end

--- Whether the server will refuse to let the user act on someone.
--- Someone whose role isn't known yet is left for the server to decide.
local function isBlocked(place: { Catalog: Types.Catalog, World: World }, person: Person): boolean
	return person.UserId ~= place.World.Me.UserId
		and person.Role ~= nil
		and levelOf(place.Catalog, person) >= place.Catalog.Role.Level
end

local function listNames(names: { string }): string
	return table.concat(names, ", ", 1, math.min(#names, 4))
end

--- Finds one team the way the server does: by name, or by a beginning that fits only one.
local function findTeam(prepared: Prepared, text: string): (TeamEntry?, string?)
	local lowered = string.lower(text)
	local found: { TeamEntry } = {}
	for _, team in prepared.Teams do
		if team.Key.Lower == lowered then
			return team, nil
		end
		if lowered ~= "" and string.sub(team.Key.Lower, 1, #lowered) == lowered then
			table.insert(found, team)
		end
	end
	if #found == 1 then
		return found[1], nil
	elseif #found > 1 then
		local names = {}
		for _, team in found do
			table.insert(names, team.Name)
		end
		return nil, `"{text}" could be {listNames(names)}. Type more of the name.`
	end
	return nil, `No team starts with "{text}".`
end

--- Finds one player the way the server does. The second result explains why there is none.
local function findPerson(prepared: Prepared, text: string): (Person?, string?)
	local lowered = string.lower(text)
	local known = prepared.Found[lowered]
	if known then
		return known.Person, known.Problem
	end

	local exact: { Person } = {}
	local partial: { Person } = {}
	local length = #lowered
	for _, entry in prepared.Entries do
		local name, display = entry.Name.Lower, entry.Display.Lower
		if name == lowered then
			exact = { entry.Person }
			break
		elseif display == lowered then
			table.insert(exact, entry.Person)
		elseif
			length > 0
			and (string.sub(name, 1, length) == lowered or string.sub(display, 1, length) == lowered)
		then
			table.insert(partial, entry.Person)
		end
	end

	local found = if #exact > 0 then exact else partial
	local result: { Person: Person?, Problem: string? } = {}
	if #found == 1 then
		result.Person = found[1]
	elseif #found > 1 then
		local names = {}
		for _, person in found do
			table.insert(names, `@{person.Name}`)
		end
		result.Problem = `"{text}" could be {listNames(names)}. Type more of the name.`
	else
		result.Problem = `No player here is called "{text}".`
	end
	prepared.Found[lowered] = result
	return result.Person, result.Problem
end

--- A selector such as "radius:25" in words, or nil when the number makes no sense for it.
local function describeNumber(selector: Selectors.Selector, text: string): string?
	local value = tonumber(text)
	if not value or value ~= value or value < 0 then
		return nil
	end
	if selector.Text == "radius:" then
		return `Players within {text} studs of you`
	elseif selector.Text == "newer:" then
		return if value == 1 then "Accounts less than a day old" else `Accounts younger than {text} days`
	elseif value < 1 or value % 1 ~= 0 then
		return nil
	end
	return if value == 1 then "One random player" else `{text} random players`
end

--- The selector with a value that an entry starts with, such as "%" or "role:".
local function findPrefix(entry: string): Selectors.Selector?
	local lowered = string.lower(entry)
	for _, selector in Selectors do
		if selector.Takes and string.sub(lowered, 1, #selector.Text) == selector.Text then
			return selector
		end
	end
	return nil
end

--- What has to follow a selector that takes a value.
local NOUNS = { player = "username", team = "team", role = "role", number = "number" }

--- What one entry of a list means, without a leading "-".
local function readEntry(catalog: Types.Catalog, world: World, entry: string): Meaning
	local prepared = prepare(world)

	local function filter(predicate: (person: Person) -> boolean): Meaning
		local people = {}
		for _, person in prepared.Everyone do
			if predicate(person) then
				table.insert(people, person)
			end
		end
		return { Kind = "selector", People = people }
	end

	local word = WORDS[string.lower(entry)]
	if word then
		local known = KNOWN[word.Text]
		if not known then
			return { Kind = "selector", Vague = word.Description }
		end
		local meaning = filter(function(person)
			return known(person, world.Me, levelOf(catalog, person))
		end)
		meaning.Direct = word.Text == "me"
		return meaning
	end

	local selector = findPrefix(entry)
	local rest = if selector then string.sub(entry, #selector.Text + 1) else ""
	if selector and rest == "" and selector.Takes ~= "list" then
		return {
			Kind = "selector",
			Problem = `Type a {NOUNS[selector.Takes :: string]} after "{selector.Text}".`,
		}
	elseif selector and selector.Takes == "player" then
		local lowered = string.lower(rest)
		for _, candidate in prepared.Entries do
			if candidate.Name.Lower == lowered then
				return { Kind = "player", People = { candidate.Person }, Direct = true }
			end
		end
		return { Kind = "player", Problem = `No player here has the username "{rest}".` }
	elseif selector and selector.Takes == "team" then
		local team, problem = findTeam(prepared, rest)
		if not team then
			return { Kind = "selector", Problem = problem }
		end
		return filter(function(person)
			return person.Team == team.Name
		end)
	elseif selector and selector.Takes == "role" then
		local role = People.FindRole(catalog, rest)
		if not role then
			return { Kind = "selector", Problem = `There is no role called "{rest}".` }
		end
		return filter(function(person)
			-- Like the server, count someone whose role isn't known yet as having the default one.
			return if person.Role then People.FindRole(catalog, person.Role) == role else role.Level == 0
		end)
	elseif selector and selector.Takes == "number" then
		local vague = describeNumber(selector, rest)
		if not vague then
			local example = (NUMBERS[selector.Text] or { 3 })[3] or 3
			return {
				Kind = "selector",
				Problem = `"{entry}" needs a number, like {selector.Text}{example}.`,
			}
		end
		return { Kind = "selector", Vague = vague }
	end

	local person, problem = findPerson(prepared, entry)
	return {
		Kind = "player",
		People = if person then { person } else nil,
		Direct = true,
		Problem = problem,
	}
end

local function lowerFirst(text: string): string
	return string.lower(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

--- "Alice, Bob and 3 others"
local function describePeople(people: { Person }): string
	local names = {}
	for index = 1, math.min(#people, 3) do
		table.insert(names, people[index].DisplayName)
	end
	local more = #people - #names
	if more > 0 then
		return `{table.concat(names, ", ")} and {more} {if more == 1 then "other" else "others"}`
	elseif #names > 1 then
		return `{table.concat(names, ", ", 1, #names - 1)} and {names[#names]}`
	end
	return names[1] or ""
end

--- Reads a "players" or "player" argument.
function People.Check(catalog: Types.Catalog, world: World, spec: ArgSpec, text: string): Check
	local parts: { CompletionTypes.Span } = {}
	local included: { Person } = {}
	local isIncluded: { [number]: boolean } = {}
	local isExcluded: { [number]: boolean } = {}
	local named: { [number]: boolean } = {}
	local vague: { string } = {}
	local exceptions: { string } = {}
	local problem: string? = nil
	local onlyExclusions = true

	local position = 1
	for _, piece in string.split(text, ",") do
		local pieceStart = position
		position += #piece + 1
		local entry = trim(piece)
		if entry == "" then
			continue
		end
		local entryStart = pieceStart + (string.find(piece, "%S") :: number) - 1
		local excluding = string.sub(entry, 1, 1) == "-"
		if not excluding then
			onlyExclusions = false
		end

		local meaning = if entry == "-"
			then { Kind = "selector", Problem = 'Type a name after "-".' } :: Meaning
			else readEntry(catalog, world, if excluding then string.sub(entry, 2) else entry)
		table.insert(parts, {
			Start = entryStart,
			Finish = entryStart + #entry - 1,
			Kind = (if meaning.Problem then "invalid" else meaning.Kind) :: CompletionTypes.SpanKind,
		})
		problem = problem or meaning.Problem
		if meaning.Vague then
			table.insert(if excluding then exceptions else vague, meaning.Vague)
		end
		for _, person in meaning.People or {} do
			local id = person.UserId
			if excluding then
				isExcluded[id] = true
				continue
			end
			if meaning.Direct then
				named[id] = true
			end
			if not isIncluded[id] then
				isIncluded[id] = true
				table.insert(included, person)
			end
		end
	end

	-- "-bob" alone means everyone but Bob.
	if onlyExclusions and (next(isExcluded) or #exceptions > 0) then
		included = prepare(world).Everyone
	end

	local people = {}
	local skipped = 0
	for _, person in included do
		if isExcluded[person.UserId] then
			continue
		end
		if
			(spec.Scope or "manage") == "manage" and isBlocked({ Catalog = catalog, World = world }, person)
		then
			if named[person.UserId] then
				local role = People.FindRole(catalog, person.Role :: string)
				local roleName = if role then role.Name else "their role"
				problem = problem
					or `You can't do that to {person.DisplayName}: {roleName} is not below your role.`
			end
			skipped += 1
			continue
		end
		table.insert(people, person)
	end

	local description: string? = if #vague > 0 then table.concat(vague, ", ") else nil
	if #exceptions > 0 then
		for index, exception in exceptions do
			exceptions[index] = lowerFirst(exception)
		end
		description =
			`{if description then `{description}, except` else "Except"} {table.concat(exceptions, ", ")}`
	end

	if not problem and #vague == 0 then
		if #people == 0 then
			problem = if skipped > 0
				then "Everyone that matches has the same role as you or a higher one."
				else `Nobody matches "{text}".`
		elseif spec.Type == "player" and #people > 1 and #exceptions == 0 then
			problem = `{spec.Name} takes one player, but "{text}" matches {#people}.`
		end
	end

	local described = describePeople(people)
	if description then
		described = if described == "" then description else `{described}, {lowerFirst(description)}`
	end
	return { Problem = problem, Text = described, People = people, Vague = description, Parts = parts }
end

--- Reads a "user" argument, which also accepts people who aren't in the server.
function People.CheckUser(catalog: Types.Catalog, world: World, spec: ArgSpec, text: string): Check
	local name, marks = string.gsub(text, "^@", "")
	local isExact = marks > 0
	local isId = not isExact and string.find(name, "^%d+$") ~= nil

	local person: Person? = nil
	local problem: string? = nil
	if isExact or isId then
		for _, entry in prepare(world).Entries do
			if (if isId then entry.Id else entry.Name.Lower) == string.lower(name) then
				person = entry.Person
				break
			end
		end
	elseif string.lower(name) == "me" then
		person = world.Me
	else
		person, problem = findPerson(prepare(world), name)
		if problem and not string.find(problem, "could be", 1, true) then
			problem = nil
		end
	end
	if not person and not problem and not (string.find(name, "^[%w_]+$") and #name <= 20) then
		problem = `There is no user called "{text}".`
	end

	if person then
		if
			(spec.Scope or "manage") == "manage" and isBlocked({ Catalog = catalog, World = world }, person)
		then
			local role = People.FindRole(catalog, person.Role :: string)
			problem = `They are {if role then role.Name else "staff"}, which is not below your role.`
		end
		return { Problem = problem, Text = person.DisplayName, People = { person } }
	end
	local description = if isId then `User ID {name}` else `{name}, who isn't in this server`
	return { Problem = problem, Text = description, People = {}, Vague = description }
end

--- What to say about someone in the list.
local function describePerson(place: Place, person: Person, blocked: boolean): (string?, string?)
	if person.UserId == place.World.Me.UserId then
		return "You", nil
	end
	local role = if person.Role then People.FindRole(place.Catalog, person.Role) else nil
	local color = if role and role.Level > 0 then role.Color else nil
	if blocked then
		return "Same role or higher", color
	end
	local roleName = if color and role then role.Name else nil
	if roleName and person.Team then
		return `{roleName}, {person.Team}`, color
	end
	return roleName or person.Team, color
end

--- The part of a list the caret is in, and the entries around it.
type ListEntry = {
	First: number,
	Last: number,
	--- What is typed before the caret, without the "-".
	Typed: string,
	Excluding: boolean,
	--- Lower case entries and people that are already listed the same way.
	ListedText: { [string]: boolean },
	ListedPeople: { [number]: boolean },
}

local function readList(place: Place): ListEntry
	local word = place.Word
	local value = word.Value
	local first, last = 1, #value
	local current: { First: number, Last: number }? = nil
	local others: { string } = {}

	while true do
		local comma = string.find(value, ",", first, true)
		last = if comma then comma - 1 else #value
		if not current and word.Offset <= last then
			current = { First = first, Last = last }
		else
			table.insert(others, trim(string.sub(value, first, last)))
		end
		if not comma then
			break
		end
		first = comma + 1
	end

	local entry = current :: { First: number, Last: number }
	first = entry.First
	while first <= word.Offset and string.find(value, "^%s", first) do
		first += 1
	end
	local excluding = first <= word.Offset and string.sub(value, first, first) == "-"
	if excluding then
		first += 1
	end

	local listedText: { [string]: boolean } = {}
	local listedPeople: { [number]: boolean } = {}
	for _, other in others do
		if other == "" or (string.sub(other, 1, 1) == "-") ~= excluding then
			continue
		end
		local text = if excluding then string.sub(other, 2) else other
		listedText[string.lower(text)] = true
		local meaning = readEntry(place.Catalog, place.World, text)
		if meaning.Direct then
			for _, person in meaning.People or {} do
				listedPeople[person.UserId] = true
			end
		end
	end

	return {
		First = first,
		Last = entry.Last,
		Typed = string.lower(string.sub(value, first, word.Offset)),
		Excluding = excluding,
		ListedText = listedText,
		ListedPeople = listedPeople,
	}
end

--- Team name that can stand in a list. A comma would end the entry, so only the part before it
--- is used when that is enough to tell which team is meant.
local function listableTeamName(prepared: Prepared, team: TeamEntry): string?
	local name = string.match(team.Name, "^[^,]*") :: string
	return if findTeam(prepared, trim(name)) == team then name else nil
end

type PeopleSearch = {
	--- Lower case text to look for.
	Text: string,
	--- Only look at usernames, as after "@".
	UsernameOnly: boolean,
	--- Mark people the user can't act on.
	ChecksScope: boolean,
	--- People to leave out, by user ID.
	Listed: { [number]: boolean },
	--- What stands for someone in the text.
	Insert: (entry: Entry) -> string,
}

local function searchPeople(collector: Collector.Collector, place: Place, search: PeopleSearch)
	local text = search.Text
	for _, entry in prepare(place.World).Entries do
		local person = entry.Person
		local kind = KIND_NAME
		local class, positions, distance = collector.Match(entry.Name, text, entry.NameOffset)
		if not search.UsernameOnly and class ~= Fuzzy.EXACT and entry.NameOffset ~= 0 then
			local otherClass, otherPositions, otherDistance = collector.Match(entry.Display, text)
			-- When both fit equally well, the display name is what people see first.
			if otherClass and (not class or otherClass <= class) then
				kind = KIND_DISPLAY
				class, positions, distance = otherClass, otherPositions, otherDistance
			end
		end
		if not class and entry.Id == text then
			class = Fuzzy.EXACT
		elseif not class and #text >= 3 and string.sub(entry.Id, 1, #text) == text then
			class = Fuzzy.PREFIX
		end
		if not class or (search.Listed[person.UserId] and class ~= Fuzzy.EXACT) then
			continue
		end

		local blocked = search.ChecksScope and isBlocked(place, person)
		local rank = Collector.Rank(class, if text == "" then KIND_NAME else kind, distance)
		-- Someone named in full stays first. A longer name in that place would invite picking
		-- the wrong person.
		if blocked and class ~= Fuzzy.EXACT then
			rank += BLOCKED
		end
		local detail, color = describePerson(place, person, blocked)
		collector.Add(rank, search.Insert(entry), {
			Label = entry.Label,
			Detail = detail,
			Kind = "player",
			Matches = positions,
			UserId = person.UserId,
			Color = color,
		})
	end
end

local function countPlayers(count: number): string
	return `{count} {if count == 1 then "player" else "players"}`
end

--- Suggestions for a "players" or "player" argument.
function People.Suggest(place: Place, spec: ArgSpec): { Suggestion }
	local many = spec.Type == "players"
	local prepared = prepare(place.World)
	local list = readList(place)
	local typed = list.Typed
	if not many and (list.Excluding or list.First > 1) then
		return {}
	end
	local collector = Collector.new(place, list.First, list.Last)

	local function rankGroup(class: number, kind: number, distance: number?): number
		local isPartial = typed ~= "" and class ~= Fuzzy.EXACT
		return Collector.Rank(class, kind, distance) + (if isPartial then GROUP else 0)
	end

	local function suggestWords()
		for _, selector in Selectors do
			local text = selector.Text
			local needsTeams = selector.Takes == "team" or text == "team" or text == "enemies"
			if
				(selector.Many and not many)
				or list.ListedText[text]
				or (selector.Takes == "list" and list.Excluding)
				or (needsTeams and #prepared.Teams == 0)
			then
				continue
			end
			local class, positions, distance = collector.Match(wordKeys[text], typed)
			if class then
				-- Without anything typed, the ones that need a value come after the people.
				local kind = if typed == "" and selector.Takes then KIND_LAST else KIND_SELECTOR
				local rank = if text == "me"
					then Collector.Rank(class, kind, distance)
					else rankGroup(class, kind, distance)
				collector.Add(rank, text, {
					Label = text,
					Detail = selector.Description,
					Kind = "selector",
					Matches = positions,
					KeepOpen = selector.Takes ~= nil,
				})
			end
		end
	end

	local function suggestPeople(text: string, usernameOnly: boolean)
		searchPeople(collector, place, {
			Text = text,
			UsernameOnly = usernameOnly,
			ChecksScope = not list.Excluding and (spec.Scope or "manage") == "manage",
			Listed = list.ListedPeople,
			Insert = function(entry)
				-- A name such as "all" would be read as the selector.
				local needsMark = usernameOnly or WORDS[entry.Name.Lower] ~= nil
				return if needsMark then `@{entry.Person.Name}` else entry.Person.Name
			end,
		})
	end

	local function suggestTeams(text: string)
		for _, team in prepared.Teams do
			local class, positions, distance = collector.Match(team.Key, text, 1)
			local name = if class then listableTeamName(prepared, team) else nil
			if class and name and not list.ListedText[string.lower(`%{name}`)] then
				collector.Add(rankGroup(class, KIND_TEAM, distance), `%{name}`, {
					Label = `%{team.Name}`,
					Detail = `{countPlayers(team.Members)} on this team`,
					Kind = "team",
					Matches = positions,
					Color = team.Color,
				})
			end
		end
	end

	local function suggestRoles(text: string)
		for _, role in place.Catalog.Roles do
			local insert = `role:{string.lower(role.Id)}`
			local class, positions, distance = collector.Match(Fuzzy.Prepare(role.Id), text, #"role:")
			if not class then
				class, positions, distance = collector.Match(Fuzzy.Prepare(role.Name), text)
				positions = {}
			end
			if class and not list.ListedText[insert] then
				collector.Add(rankGroup(class, KIND_ROLE, distance), insert, {
					Label = insert,
					Detail = `Everyone with the {role.Name} role`,
					Kind = "selector",
					Matches = positions,
					Color = role.Color,
				})
			end
		end
	end

	local function suggestNumbers(selector: Selectors.Selector, text: string)
		local values = if text == "" then NUMBERS[selector.Text] or {} else { text }
		for index, value in values :: { any } do
			local insert = `{selector.Text}{value}`
			local description = describeNumber(selector, tostring(value))
			if description then
				collector.Add(index, insert, {
					Label = insert,
					Detail = description,
					Kind = "selector",
					Matches = Fuzzy.Positions(1, #typed),
				})
			end
		end
	end

	--- "everyone" and "closest" are not selectors, but descriptions of selectors contain them.
	local function suggestDescribed()
		for _, selector in Selectors do
			if (many or not selector.Many) and not selector.Takes and not list.ListedText[selector.Text] then
				local class = Fuzzy.Match(Fuzzy.Prepare(selector.Description), typed)
				if class and class <= Fuzzy.WORD then
					collector.Add(1, selector.Text, {
						Label = selector.Text,
						Detail = selector.Description,
						Kind = "selector",
						Matches = {},
					})
				end
			end
		end
	end

	local selector = findPrefix(typed)
	if not selector then
		collector.Search(function()
			suggestWords()
			suggestPeople(typed, false)
			-- "%" and "role:" stand for these until there is something to look for.
			if many and typed ~= "" then
				suggestTeams(typed)
				suggestRoles(typed)
			end
		end)
		local suggestions = collector.Finish()
		if #suggestions == 0 and #typed >= 3 then
			suggestDescribed()
			suggestions = collector.Finish()
		end
		return suggestions
	end

	local rest = string.sub(typed, #selector.Text + 1)
	if selector.Many and not many then
		return {}
	elseif selector.Takes == "number" then
		suggestNumbers(selector, rest)
	else
		collector.Search(function()
			if selector.Takes == "player" then
				suggestPeople(rest, true)
			elseif selector.Takes == "team" then
				suggestTeams(rest)
			elseif selector.Takes == "role" then
				suggestRoles(rest)
			end
		end)
	end
	return collector.Finish()
end

--- Suggestions for a "user" argument: people who are here, by name or ID.
function People.SuggestUsers(place: Place, spec: ArgSpec): { Suggestion }
	local word = place.Word
	local typed = string.lower(string.sub(word.Value, 1, word.Offset))
	local name, marks = string.gsub(typed, "^@", "")
	local usernameOnly = marks > 0
	local collector = Collector.new(place, 1, #word.Value)

	collector.Search(function()
		local class, positions = collector.Match(wordKeys.me, typed)
		if class and class <= Fuzzy.PREFIX then
			collector.Add(Collector.Rank(class, KIND_SELECTOR), "me", {
				Label = "me",
				Detail = WORDS.me.Description,
				Kind = "selector",
				Matches = positions,
			})
		end
		searchPeople(collector, place, {
			Text = name,
			UsernameOnly = usernameOnly,
			ChecksScope = (spec.Scope or "manage") == "manage",
			Listed = {},
			Insert = function(entry)
				if not usernameOnly and entry.Id == name then
					return entry.Id
				end
				-- Names made of digits would be read as IDs, and "me" as the user.
				local lowered = entry.Name.Lower
				local needsMark = usernameOnly or lowered == "me" or string.find(lowered, "^%d+$") ~= nil
				return if needsMark then `@{entry.Person.Name}` else entry.Person.Name
			end,
		})
	end)
	return collector.Finish()
end

--- Suggestions for a "team" argument.
function People.SuggestTeams(place: Place): { Suggestion }
	local word = place.Word
	local typed = string.lower(string.sub(word.Value, 1, word.Offset))
	local collector = Collector.new(place, 1, #word.Value)
	collector.Search(function()
		for _, team in prepare(place.World).Teams do
			local class, positions, distance = collector.Match(team.Key, typed)
			if class then
				collector.Add(Collector.Rank(class, KIND_TEAM, distance), team.Name, {
					Label = team.Name,
					Detail = countPlayers(team.Members),
					Kind = "team",
					Matches = positions,
					Color = team.Color,
				})
			end
		end
	end)
	return collector.Finish()
end

--- Reads a "team" argument.
function People.CheckTeam(world: World, text: string): Check
	local team, problem = findTeam(prepare(world), text)
	return { Problem = problem, Text = if team then team.Name else text }
end

return People
