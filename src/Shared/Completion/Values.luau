--!strict
--[[
	Suggests and reads arguments that are not about players: numbers, times, choices and text.

	The rules follow Server/Arguments.luau. Types the client doesn't know, such as ones added by
	other scripts, are accepted as typed and left for the server to judge.
]]

local Collector = require(script.Parent.Collector)
local Commands = require(script.Parent.Commands)
local CompletionTypes = require(script.Parent.Types)
local Duration = require(script.Parent.Parent.Duration)
local Fuzzy = require(script.Parent.Parent.Fuzzy)
local People = require(script.Parent.People)
local Pieces = require(script.Parent.Parent.Pieces)
local Types = require(script.Parent.Parent.Types)

type ArgSpec = Types.ArgSpec
type Check = CompletionTypes.Check
type Place = CompletionTypes.Place
type Suggestion = CompletionTypes.Suggestion

--- One value of a list. Other words that mean the same can be typed to find it.
type Choice = {
	Value: string,
	Key: Fuzzy.Key,
	Detail: string?,
	Color: string?,
	Also: { Fuzzy.Key },
}

local Values = {}

local function newChoice(value: string, also: { string }?): Choice
	local keys = {}
	for _, other in also or {} do
		table.insert(keys, Fuzzy.Prepare(other))
	end
	return { Value = value, Key = Fuzzy.Prepare(value), Also = keys }
end

local BOOLEANS = { newChoice("on", { "yes", "true" }), newChoice("off", { "no", "false" }) }

--- Choices by the table of values they were made from.
local choicesOf: { [{ string }]: { Choice } } = setmetatable({}, { __mode = "k" }) :: any

--- Offered before anything is typed.
local COMMON_DURATIONS = { "10m", "30m", "1h", "1d", "7d", "30d", "perm" }

--- Units a number can be continued with, largest first.
local UNITS = {
	{ Short = "d", Long = "days", Seconds = 86400 },
	{ Short = "h", Long = "hours", Seconds = 3600 },
	{ Short = "m", Long = "minutes", Seconds = 60 },
	{ Short = "s", Long = "seconds", Seconds = 1 },
}

--- Joins sentences, each with one full stop.
local function sentences(...: string?): string?
	local parts = {}
	for index = 1, select("#", ...) do
		local part = select(index, ...)
		if part and part ~= "" then
			table.insert(parts, if string.find(part, "%.$") then part else `{part}.`)
		end
	end
	return if #parts > 0 then table.concat(parts, " ") else nil
end

--- A line that explains what to type. Accepting it leaves the text as it is.
local function hint(place: Place, label: string, detail: string?, color: string?): Suggestion
	local caret = place.Word.Caret
	return {
		Label = label,
		Detail = detail,
		Kind = "hint",
		Insert = "",
		ReplaceStart = caret,
		ReplaceFinish = caret - 1,
		Matches = {},
		Color = color,
		KeepOpen = true,
		Continues = false,
	}
end

--- What happens when an argument is left out.
local function describeSkipping(spec: ArgSpec): string?
	if spec.Default then
		return `{spec.Default} if left out`
	end
	return if spec.Optional then "Can be left out" else nil
end

local function describeRange(spec: ArgSpec): string
	local kind = if spec.Type == "integer" then "Whole number" else "Number"
	if spec.Min and spec.Max then
		return `{kind} from {spec.Min} to {spec.Max}`
	elseif spec.Min then
		return `{kind}, {spec.Min} or higher`
	elseif spec.Max then
		return `{kind}, up to {spec.Max}`
	end
	return kind
end

local function describeLength(spec: ArgSpec): string
	local kind = if spec.Type == "text" then "Text" else "Text, in quotes if it has spaces"
	return if spec.MaxLength then `{kind}. Up to {spec.MaxLength} characters` else kind
end

local function typedText(place: Place): string
	return string.lower(string.sub(place.Word.Value, 1, place.Word.Offset))
end

local function suggestChoices(
	place: Place,
	spec: ArgSpec,
	kind: CompletionTypes.SuggestionKind,
	choices: { Choice }
): { Suggestion }
	local typed = typedText(place)
	local default = if spec.Default then string.lower(spec.Default) else nil
	local collector = Collector.new(place, 1, #place.Word.Value)
	collector.Search(function()
		for _, choice in choices do
			local class, positions, distance = collector.Match(choice.Key, typed)
			local alsoKind = 0
			for _, other in choice.Also do
				if not class then
					class, positions, distance = collector.Match(other, typed)
					positions, alsoKind = {}, 1
				end
			end
			if class then
				local isDefault = string.lower(choice.Value) == default
				collector.Add(Collector.Rank(class, alsoKind, distance), choice.Value, {
					Label = choice.Value,
					Detail = choice.Detail or if isDefault then "Used if left out" else nil,
					Kind = kind,
					Matches = positions,
					Color = choice.Color,
				})
			end
		end
	end)
	return collector.Finish()
end

--- Describes a length of time, for example "7 days".
local function describeDuration(seconds: number): string
	return if seconds == Duration.PERMANENT then "Never ends" else Duration.Format(seconds)
end

local function suggestDurations(place: Place, spec: ArgSpec): { Suggestion }
	local typed = typedText(place)
	local candidates: { string } = {}

	--- What is typed up to the last number, that number, and the letters after it.
	local before, number, letters = string.match(typed, "^(%w-)(%d+)(%a*)$")
	if typed == "" then
		candidates = COMMON_DURATIONS
	elseif before and number and letters then
		-- Units only get smaller, as in "1d12h30m".
		local smallest = math.huge
		for _, unit in UNITS do
			if string.find(before, unit.Short, 1, true) then
				smallest = unit.Seconds
			end
		end
		if letters ~= "" and Duration.Parse(typed) then
			table.insert(candidates, typed)
		end
		local units = {}
		for _, unit in UNITS do
			if unit.Seconds == 1 and letters == "" and smallest ~= 60 then
				-- Seconds are only likely right after minutes.
				continue
			end
			if
				unit.Seconds < smallest and (letters == "" or string.sub(unit.Long, 1, #letters) == letters)
			then
				table.insert(units, `{before}{number}{unit.Short}`)
			end
		end
		if letters == "" then
			-- Smallest first, because the server takes a bare number as minutes.
			for index = #units, 1, -1 do
				table.insert(candidates, units[index])
			end
		elseif #candidates == 0 then
			candidates = units
		end
		if before == "" and letters == "" then
			table.insert(candidates, "perm")
		end
	elseif Duration.Parse(typed) then
		table.insert(candidates, typed)
	elseif string.sub("permanent", 1, #typed) == typed or string.sub("forever", 1, #typed) == typed then
		table.insert(candidates, "perm")
	end

	local collector = Collector.new(place, 1, #place.Word.Value)
	for index, candidate in candidates do
		local seconds = Duration.Parse(candidate)
		if seconds and seconds >= (spec.Min or 0) and seconds <= (spec.Max or math.huge) then
			local isPrefix = string.sub(candidate, 1, #typed) == typed
			collector.Add(index, candidate, {
				Label = candidate,
				Detail = describeDuration(seconds),
				Kind = "value",
				Matches = if isPrefix then Fuzzy.Positions(1, #typed) else {},
			})
		end
	end
	return collector.Finish()
end

--- A hex colour out of "#RRGGBB" or "255,128,0".
local function readColor(text: string): string?
	local hex = string.match(text, "^#?(%x%x%x%x%x%x)$")
	if hex then
		return `#{string.upper(hex)}`
	end
	local red, green, blue = string.match(text, "^(%d+)%s*,%s*(%d+)%s*,%s*(%d+)$")
	local r, g, b = tonumber(red), tonumber(green), tonumber(blue)
	if r and g and b and r <= 255 and g <= 255 and b <= 255 then
		return string.format("#%02X%02X%02X", r, g, b)
	end
	return nil
end

--- Prepares a list of values. Kept for as long as the list, since tools can number hundreds.
local function readChoices(catalog: Types.Catalog, list: { string }, isRoles: boolean): { Choice }
	local choices = choicesOf[list]
	if choices then
		return choices
	end
	choices = {}
	for _, value in list do
		local choice = newChoice(value)
		local role = if isRoles then People.FindRole(catalog, value) else nil
		if role then
			choice.Detail = role.Name
			choice.Color = role.Color
		end
		table.insert(choices, choice)
	end
	choicesOf[list] = choices
	return choices
end

--- Prepares what an argument can be, with its other spellings and a few words about each. Kept like lists.
local function readOptions(spec: ArgSpec): { Choice }
	local options = spec.Options or {}
	local choices = choicesOf[options]
	if choices then
		return choices
	end
	local spellings: { [string]: { string } } = {}
	for other, option in spec.Also or {} do
		spellings[option] = spellings[option] or {}
		table.insert(spellings[option], other)
	end
	choices = {}
	for _, option in options do
		local choice = newChoice(option, spellings[option])
		choice.Detail = spec.Words and spec.Words[option]
		table.insert(choices, choice)
	end
	choicesOf[options] = choices
	return choices
end

local function suggestCommands(place: Place): { Suggestion }
	local word = place.Word
	local suggestions = Commands.Suggest(place.Catalog, typedText(place), {})
	for _, suggestion in suggestions do
		suggestion.ReplaceStart = word.Start
		suggestion.ReplaceFinish = word.Finish
		suggestion.Continues = place.Continues
		suggestion.Group = nil
	end
	return suggestions
end

--- Suggestions for the argument the caret is in.
function Values.Suggest(place: Place, spec: ArgSpec): { Suggestion }
	local kind = spec.Type
	if kind == "players" or kind == "player" then
		local suggestions = People.Suggest(place, spec)
		if spec.Options then
			-- People come first, since there can be somebody with that name.
			for _, suggestion in suggestChoices(place, spec, "option", readOptions(spec)) do
				table.insert(suggestions, suggestion)
			end
		end
		return suggestions
	elseif kind == "team" then
		return People.SuggestTeams(place)
	elseif kind == "boolean" then
		return suggestChoices(place, spec, "option", BOOLEANS)
	elseif kind == "option" then
		return suggestChoices(place, spec, "option", readOptions(spec))
	elseif kind == "duration" then
		return suggestDurations(place, spec)
	elseif kind == "command" then
		return suggestCommands(place)
	elseif kind == "user" then
		local suggestions = People.SuggestUsers(place, spec)
		if #suggestions == 0 and typedText(place) ~= "" then
			local check = People.CheckUser(place.Catalog, place.World, spec, place.Word.Value)
			if not check.Problem then
				return { hint(place, check.Text, "The server looks them up") }
			end
		end
		return suggestions
	elseif kind == "number" or kind == "integer" then
		return { hint(place, describeRange(spec), sentences(spec.Description, describeSkipping(spec))) }
	end

	local list = place.Catalog.Lists[kind]
	if list and #list == 0 then
		return { hint(place, `There is no {kind} to choose yet`, describeSkipping(spec)) }
	elseif list then
		local choices = readChoices(place.Catalog, list, kind == "role")
		local suggestions = suggestChoices(place, spec, "value", choices)
		if #suggestions > 0 or kind ~= "color" then
			return suggestions
		end
		local color = readColor(place.Word.Value)
		return { hint(place, color or "A color name, #RRGGBB or 255,128,0", nil, color) }
	end

	local isText = kind == "text" or kind == "string"
	return {
		hint(
			place,
			if isText then spec.Description or describeLength(spec) else spec.Description or spec.Name,
			sentences(
				if isText and spec.Description then describeLength(spec) else nil,
				describeSkipping(spec)
			)
		),
	}
end

--- Suggests what comes in a text that is made of pieces: the next one, as soon as there is something in this one.
function Values.SuggestPiece(place: Place, spec: ArgSpec, at: Pieces.Place, hasSpace: boolean): { Suggestion }
	local specs = spec.Pieces :: { ArgSpec }
	local piece = specs[at.Index]
	if not piece then
		return { hint(place, `That's more than {#specs - 1} after the {specs[1].Name}`) }
	elseif at.CanGoOn then
		local caret, following = place.Word.Caret, specs[at.Index + 1]
		return {
			{
				Label = `Add {following.Name}`,
				Detail = `Puts a {Pieces.SEPARATOR} here`,
				Kind = "value",
				Insert = if hasSpace then `{Pieces.SEPARATOR} ` else ` {Pieces.SEPARATOR} `,
				ReplaceStart = caret,
				ReplaceFinish = math.max(at.Finish, caret - 1),
				Matches = {},
				KeepOpen = true,
				Continues = false,
			},
		}
	end
	return { hint(place, piece.Description or piece.Name) }
end

--- Reads a plain decimal number like the server, without nan, inf and hexadecimal.
local function readNumber(text: string): number?
	return if string.match(text, "^[%+%-]?%d*%.?%d*$") then tonumber(text) else nil
end

local function checkNumber(spec: ArgSpec, text: string): string?
	local value = readNumber(text)
	local advice = if spec.Advice then ` {spec.Advice}` else ""
	if not value then
		return `{spec.Name} needs a number, not "{text}".{advice}`
	elseif spec.Min and value < spec.Min then
		return `{spec.Name} can't be lower than {spec.Min}.`
	elseif spec.Max and value > spec.Max then
		return `{spec.Name} can't be higher than {spec.Max}.{advice}`
	elseif spec.Type == "integer" and value % 1 ~= 0 then
		return `{spec.Name} needs a whole number.`
	end
	return nil
end

local function checkDuration(spec: ArgSpec, text: string): Check
	local seconds = Duration.Parse(text)
	local problem: string? = nil
	if not seconds then
		problem = `{spec.Name} needs a length of time such as 30m, 12h, 7d or perm.`
	elseif spec.Min and seconds < spec.Min then
		problem = `{spec.Name} can't be shorter than {Duration.Format(spec.Min)}.`
	elseif spec.Max and seconds > spec.Max then
		problem = `{spec.Name} can't be longer than {Duration.Format(spec.Max)}.`
	end
	return { Problem = problem, Text = if seconds then Duration.Format(seconds) else text }
end

--- The option that is meant: the whole of one, or a beginning that fits only one.
local function checkOption(spec: ArgSpec, text: string): Check
	local lowered = string.lower(text)
	if spec.Also and spec.Also[lowered] then
		return { Text = spec.Also[lowered] }
	end
	local partial: { string } = {}
	for _, option in spec.Options or {} do
		if string.lower(option) == lowered then
			return { Text = option }
		elseif string.sub(string.lower(option), 1, #lowered) == lowered then
			table.insert(partial, option)
		end
	end
	if #partial == 1 then
		return { Text = partial[1] }
	end
	local options = table.concat(spec.Options or {}, ", ")
	return { Problem = `{spec.Name} needs to be one of: {options}.`, Text = text }
end

--- What an argument means and whether the server will accept it, as far as a client can tell.
function Values.Check(
	catalog: Types.Catalog,
	world: CompletionTypes.World,
	spec: ArgSpec,
	text: string
): Check
	local kind = spec.Type
	if kind == "players" or kind == "player" then
		for _, option in spec.Options or {} do
			if string.lower(option) == string.lower(text) then
				return { Text = option }
			end
		end
		return People.Check(catalog, world, spec, text)
	elseif kind == "user" then
		return People.CheckUser(catalog, world, spec, text)
	elseif kind == "team" then
		return People.CheckTeam(world, text)
	elseif kind == "option" then
		return checkOption(spec, text)
	elseif kind == "duration" then
		return checkDuration(spec, text)
	elseif kind == "number" or kind == "integer" then
		return { Problem = checkNumber(spec, text), Text = text }
	elseif kind == "boolean" then
		local lowered = string.lower(text)
		for _, choice in BOOLEANS do
			if choice.Value == lowered then
				return { Text = choice.Value }
			end
			for _, other in choice.Also do
				if other.Lower == lowered then
					return { Text = choice.Value }
				end
			end
		end
		return { Problem = `{spec.Name} needs to be on or off.`, Text = text }
	elseif kind == "role" then
		local role = People.FindRole(catalog, text)
		return {
			Problem = if role then nil else `There is no role called "{text}".`,
			Text = if role then role.Name else text,
		}
	elseif kind == "command" then
		local command = Commands.Find(catalog, text)
		return {
			Problem = if command then nil else `There is no command "{text}" you can use.`,
			Text = if command then command.Name else text,
		}
	elseif kind == "text" or kind == "string" then
		local limit = spec.MaxLength or 200
		local isTooLong = (utf8.len(text) or math.huge) > limit
		if spec.Pieces and not isTooLong then
			local problem, isUnfinished = Pieces.Check(spec, text)
			return { Problem = problem, IsUnfinished = isUnfinished, Text = text }
		end
		return {
			Problem = if isTooLong then `{spec.Name} can be at most {limit} characters long.` else nil,
			Text = text,
		}
	elseif kind == "color" then
		local isListed = false
		for _, name in catalog.Lists.color or {} do
			isListed = isListed or string.lower(name) == string.lower(text)
		end
		local isKnown = isListed or readColor(text) ~= nil
		return {
			Problem = if isKnown then nil else `{spec.Name} needs a color name, #RRGGBB or 255,128,0.`,
			Text = text,
		}
	end
	return { Text = text }
end

return Values
