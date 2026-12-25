--!strict
--[[
	Whether somebody may save steps, and what is special about them.

	A person can only save steps with commands they may use themselves. So nobody can put something into a custom command
	that they couldn't do, and wait for somebody with a higher role to run it. The rights are checked again for whoever
	runs it, each time.
]]

local Server = script.Parent.Parent
local Keystone = Server.Parent
local Alone = require(Keystone.Shared.Automation.Alone)
local Arguments = require(Server.Arguments)
local Dispatcher = require(Server.Dispatcher)
local Filter = require(Server.Filter)
local Groups = require(Keystone.Shared.Groups)
local Parser = require(Keystone.Shared.Parser)
local Registry = require(Server.Registry)
local Steps = require(Keystone.Shared.Automation.Steps)
local Types = require(Keystone.Shared.Types)

local Checks = {}

--- The category of commands made in the game.
Checks.CUSTOM = "Custom"

--- Commands that can't be a step, by name and by category, with the end of a sentence that says why.
local RIGHTS = "changes who may do what, so it has to be run on its own"
local OWN_USE = "only changes something for the person who runs it"
local NOT_STEPS: { [string]: string } = {
	setrole = RIGHTS,
	temprole = RIGHTS,
	removerole = RIGHTS,
	eraseuser = "can't be undone, so it has to be run on its own",
}
local NOT_CATEGORIES: { [string]: string } = {
	Automation = "is about custom commands and events itself",
	Shortcuts = OWN_USE,
	Developer = "is for developers, so it has to be run on its own",
}

--- Types whose fixed values are read when steps are saved, so that a mistake shows right away. What they mean doesn't
--- depend on who is here.
local READ_NOW = {
	text = true,
	string = true,
	number = true,
	integer = true,
	boolean = true,
	option = true,
	duration = true,
	color = true,
	warp = true,
	tool = true,
	team = true,
	role = true,
}

--- What a step takes, for those who read it on the server. Custom commands are included.
function Checks.FindArgs(name: string): { Types.ArgSpec }?
	return Registry.FindArgs(name)
end

--- Why a command can't be a step, as a sentence, or nil. In a custom command there can't be another one, so nothing can
--- go around in circles.
function Checks.WhyNotStep(command: Registry.Command, isEvent: boolean): string?
	if command.IsCustom or command.Category == Checks.CUSTOM then
		if isEvent and command.IsCustom then
			return nil
		end
		return `{command.Name} is a custom command. One can't run another, so add its steps instead.`
	end
	local reason = if command.HasCode
		then "runs code, so it has to be run on its own"
		elseif
			command.Definition.IsDiscreet
		then "is private, but steps are in the log, so it has to be run on its own"
		else NOT_STEPS[command.Name] or NOT_CATEGORIES[command.Category]
	return if reason then `{command.Name} {reason}.` else nil
end

--- Names of the commands that somebody can put into steps, for the interface to suggest. An event has fewer of them.
function Checks.GetUsable(author: Player, isEvent: boolean): { string }
	local names: { string } = {}
	for _, command in Registry.GetAll() do
		local canRun = not isEvent or command.IsCustom or command.Definition.Unattended
		if
			canRun
			and not Checks.WhyNotStep(command, isEvent)
			and not Dispatcher.WhyNot(author, command.Name)
		then
			table.insert(names, command.Name)
		end
	end
	return names
end

--- Calls visit with every argument that a step has typed, and stops at the first thing it returns.
local function eachArgument(
	step: string,
	command: Registry.Command,
	visit: (spec: Types.ArgSpec, raw: string?) -> string?
): string?
	local segment = Parser.Parse(step, "")[1]
	for index, spec in command.Args do
		local token = segment.Tokens[index + 1]
		local raw = if not token
			then nil
			elseif spec.Type == "text" then Parser.Rest(step, segment, index + 1)
			else token.Value
		local problem = visit(spec, raw)
		if problem then
			return problem
		end
	end
	return nil
end

--- What is wrong with fixed values, such as a warp that doesn't exist. Yields.
local function checkValues(author: Player, step: string, command: Registry.Command): string?
	return eachArgument(step, command, function(spec, raw)
		if not raw or raw == "" or not READ_NOW[spec.Type] or string.find(raw, "{%a+%d?}") then
			return nil
		end
		local argType = Arguments.Get(spec.Type) :: Arguments.ArgType
		local ok, problem = argType.Parse(author, raw, spec)
		return if ok then nil else tostring(problem)
	end)
end

--- Checks steps that somebody wants to save. Returns what is wrong and with which step, or nil. Yields.
function Checks.Steps(author: Player, steps: { string }, isEvent: boolean): (string?, number?)
	local problem, position = Steps.Check(steps, function(name)
		return if Dispatcher.WhyNot(author, name) then nil else Registry.FindArgs(name)
	end)
	if problem then
		return problem, position
	end
	local lastText: string? = nil
	local seconds = 0
	for index, step in steps do
		local wait = Steps.GetWait(step)
		if wait then
			seconds += wait
			continue
		end
		local command = Registry.Find(Steps.GetName(step)) :: Registry.Command
		local reason = Checks.WhyNotStep(command, isEvent) or checkValues(author, step, command)
		if reason then
			return reason, index
		end
		if command.Definition.WritesText and not isEvent then
			if lastText and seconds < Steps.TEXT_SECONDS then
				local both = if lastText == command.Name
					then `{lastText} is there twice`
					else `{lastText} and {command.Name} both show a text to others`
				return `{both}, and Roblox wants a minute between two texts. Put a pause of 60 seconds in between.`,
					index
			end
			lastText, seconds = command.Name, 0
		end
	end
	return nil, nil
end

--- Whether Roblox's filter lets the words in steps through, since others with the right to change them read them, and
--- they are said to everyone later. Returns what is wrong. Yields.
function Checks.WhyNotText(author: Player, steps: { string }): string?
	local texts: { string }, positions: { number } = {}, {}
	for index, step in steps do
		local command = if Steps.GetWait(step) then nil else Registry.Find(Steps.GetName(step))
		if command and Registry.HasFreeText(command) then
			table.insert(texts, step)
			table.insert(positions, index)
		end
	end
	if #texts == 0 then
		return nil
	end
	local whole = table.concat(texts, "\n")
	local shown, reason = Filter.ForBroadcast(author, whole)
	if not shown then
		return reason
	elseif shown == whole then
		return nil
	end
	for index, text in texts do
		if Filter.ForBroadcast(author, text) ~= text then
			return `Step {positions[index]}: Roblox's text filter doesn't allow these words. Change them.`
		end
	end
	return "Roblox's text filter doesn't allow these words together. Change them."
end

--- Whether a word is one that an argument for a player takes instead of a person, such as a side of the map.
local function isOption(spec: Types.ArgSpec, raw: string): boolean
	for _, option in spec.Options or {} do
		if string.lower(option) == string.lower(raw) then
			return true
		end
	end
	return false
end

--- Calls visit with each player who is named in a step, and not chosen by a word such as "all" or typed for a
--- placeholder. Only where a command acts on them. Stops at the first thing it returns.
local function eachNamed(
	step: string,
	command: Registry.Command,
	visit: (spec: Types.ArgSpec, name: string) -> string?
): string?
	return eachArgument(step, command, function(spec, raw)
		local isPlayer = spec.Type == "player" or spec.Type == "players" or spec.Type == "user"
		if not raw or not isPlayer or spec.Scope == "any" or isOption(spec, raw) then
			return nil
		end
		for _, piece in if spec.Type == "user" then { raw } else string.split(raw, ",") do
			local name = string.match(piece, "^%s*(.-)%s*$") :: string
			if name ~= "" and not string.find(name, "{%a+%d?}") and not Groups.IsWord(name) then
				local found = visit(spec, name)
				if found then
					return found
				end
			end
		end
		return nil
	end)
end

--- Whether a step names somebody that it acts on.
function Checks.HasNamed(step: string, command: Registry.Command): boolean
	return eachNamed(step, command, function(_, name)
		return name
	end) ~= nil
end

--- The first person named in a step who can be found and on whom somebody can't act, or nil. Yields.
function Checks.FindOutOfReach(author: Player, step: string, command: Registry.Command): string?
	return eachNamed(step, command, function(spec, name)
		local argType = Arguments.Get(spec.Type) :: Arguments.ArgType
		local anyone = table.clone(spec)
		anyone.Scope = "any"
		local isFound = argType.Parse(author, name, anyone)
		return if isFound and not argType.Parse(author, name, spec) then name else nil
	end)
end

--- Replaces custom commands among the steps of an event by their own steps. What isn't there any more stays, so that
--- it is noticed when it is run.
function Checks.Unfold(steps: { string }, getSteps: (name: string) -> { string }?): { string }
	local all: { string } = {}
	for _, step in steps do
		local own = if Steps.GetWait(step) then nil else getSteps(Steps.GetName(step))
		if own then
			table.move(own, 1, #own, #all + 1, all)
		else
			table.insert(all, step)
		end
	end
	return all
end

--- Whether players can be chosen with these words while nobody runs the command. Returns why not.
local function checkWho(text: string): string?
	local entry = Alone.FindOther(text)
	return if entry
		then `"{entry}" needs somebody who is there. Use words such as all, random, alive or %team.`
		else nil
end

--- What keeps unfolded steps from running without anybody present, or nil.
function Checks.WhyNotAlone(steps: { string }): string?
	if #steps > Steps.MAX_COMMANDS * 4 or Steps.GetSeconds(steps) > Steps.MAX_WAITING then
		return "Together with the custom commands in it that's too much for one event. Take some of them out."
	end
	for _, step in steps do
		if Steps.GetWait(step) then
			continue
		end
		local name = Steps.GetName(step)
		local command = Registry.Find(name)
		if not command then
			return `There is no command "{name}" any more.`
		elseif #Steps.GetPlaceholders({ step }) > 0 then
			return `Nobody is there to fill in {string.match(step, "{%a+%d?}")}. Write what it should be.`
		elseif name == "broadcast" then
			return "Every server runs the event, so everyone would see a broadcast many times. Use announce."
		elseif not command.Definition.Unattended then
			return `{command.Name} needs somebody who runs it, so an event can't do it.`
		end
		local problem = eachArgument(step, command, function(spec, raw)
			local isPlayer = spec.Type == "player" or spec.Type == "players"
			if spec.Type == "user" and raw and string.lower(raw) == "me" then
				return checkWho(raw)
			elseif not isPlayer or (raw and isOption(spec, raw)) then
				return nil
			elseif not raw or raw == "" then
				return if spec.Default and checkWho(spec.Default)
					then `Say for whom {command.Name} is, such as "{command.Name} all".`
					else nil
			end
			return checkWho(raw)
		end)
		if problem then
			return problem
		end
	end
	return nil
end

--- The command among steps that the interface asks about before it runs, or nil. The second result says whether it only
--- does so when a word such as "all" is given for {players}.
function Checks.FindRisk(steps: { string }): (string?, boolean)
	local asksForGroups = false
	for _, step in steps do
		local command = if Steps.GetWait(step) then nil else Registry.Find(Steps.GetName(step))
		if not command then
			continue
		elseif command.Dangerous then
			return command.Name, false
		elseif command.AsksForGroups then
			local group = eachArgument(step, command, function(spec, raw)
				if spec.Type ~= "players" or not raw then
					return nil
				end
				asksForGroups = asksForGroups or string.find(raw, "{players%d?}") ~= nil
				return Groups.Find(raw)
			end)
			if group then
				return command.Name, false
			end
		end
	end
	return nil, asksForGroups
end

return Checks
