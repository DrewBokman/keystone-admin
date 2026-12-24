--!strict
--[[
	Puts a line of commands into words: what it will do, or what is still missing. Pure.

		Kick  (Bob) (Ann)  reason: being rude
		Ban   (Bob)        Still needs duration.
]]

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)

export type Meaning = {
	--- "none" has nothing to say. "note" is calm: the player is probably still typing.
	Kind: "none" | "outcome" | "note" | "problem",
	--- The command, as the first word of the sentence.
	Lead: string,
	--- Who it is for, before the rest.
	People: { Autocomplete.Person },
	Rest: string,
}

export type Request = {
	Text: string,
	Completion: Autocomplete.Completion,
	--- The player pressed Enter on it as it is.
	Tried: boolean,
	--- Whether there is any command that the player may use.
	HasCommands: boolean,
	--- What the server answered to it.
	Failure: string?,
}

local Meaning = {}

local function startLower(text: string): string
	return string.lower(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

local function startUpper(text: string): string
	return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

local function say(kind: "none" | "note" | "problem", text: string): Meaning
	return { Kind = kind :: any, Lead = "", People = {}, Rest = text }
end

--- Everything about the outcome that isn't a person, e.g. "reason: being rude, duration: 7 days".
local function describeValues(outcome: Autocomplete.Outcome): string
	local parts = {}
	if outcome.Vague then
		table.insert(parts, startLower(outcome.Vague))
	end
	for _, value in outcome.Values do
		table.insert(parts, `{value.Name}: {value.Text}`)
	end
	return table.concat(parts, ", ")
end

function Meaning.Read(request: Request): Meaning
	local completion = request.Completion
	if request.Failure then
		return say("problem", request.Failure)
	elseif request.Tried then
		return say("problem", completion.Problem or "")
	elseif not request.HasCommands then
		return say("note", "Your role has no commands.")
	elseif not string.find(request.Text, "%S") then
		return say("none", "")
	end

	local best = completion.Suggestions[1]
	--- There is a completion for what is being typed, so it isn't wrong yet.
	local isTyping = best ~= nil and best.Kind ~= "hint" and not completion.Ready
	local command, outcome = completion.Command, completion.Outcome
	if not command or not outcome then
		return if isTyping then say("none", "") else say("note", completion.Problem or "")
	end

	local rest: string
	if completion.Ready then
		rest = describeValues(outcome)
	elseif not completion.ArgIndex then
		-- Still at the name, or past the end.
		rest = if #outcome.People == 0 and isTyping then "" else completion.Problem or ""
	else
		rest = if isTyping then describeValues(outcome) else completion.Problem or ""
	end
	if rest == "" and #outcome.People == 0 then
		rest = command.Description
	end
	return {
		Kind = if completion.Ready then "outcome" else "note",
		Lead = startUpper(command.Name),
		People = outcome.People,
		Rest = rest,
	}
end

return Meaning
