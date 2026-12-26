--!strict
--[[
	Which commands can be used on someone, and how to write them. Only text comes out of here: the
	server reads it and decides for itself.

		local offer = Actions.Offer(catalog.Commands, target)
		Actions.Compose(command, { [1] = target.Text, [3] = "being rude" })
			--> 'ban @Bob perm "being rude"'
]]

local Client = script.Parent.Parent.Parent
local Parser = require(Client.Parent.Shared.Parser)
local Types = require(Client.Parent.Shared.Types)

type Command = Types.CatalogCommand

--- One person or several that commands are about.
export type Target = {
	--- How it is written in a command: "@Bob", "@Bob,@Ann", or a user ID for someone who left.
	Text: string,
	--- "Bob" or "3 players".
	Label: string,
	Count: number,
	--- Everyone in it is in this server.
	Here: boolean,
	IsMe: boolean,
	--- Their role is below that of the player.
	CanManage: boolean,
	--- What the server said about them. Nil while it isn't known.
	Muted: boolean?,
	Jailed: boolean?,
	Banned: boolean?,
	Warned: boolean?,
}

export type Offer = {
	--- The most used ones, in a fixed order.
	Quick: { Command },
	--- Everything else by category, sorted by name.
	Groups: { { Category: string, Commands: { Command } } },
}

local Actions = {}

--- Shown first, in this order.
local QUICK =
	{ "goto", "bring", "view", "replay", "warn", "mute", "unmute", "jail", "unjail", "kick", "ban", "unban" }
--- What the buttons of commands say.
local VERBS: { [string]: string } = {
	["goto"] = "Go to",
	bring = "Bring",
	view = "View",
	warn = "Warn",
	mute = "Mute",
	unmute = "Unmute",
	jail = "Jail",
	unjail = "Release",
	kick = "Kick",
	ban = "Ban",
	unban = "Unban",
	setrole = "Set role",
	temprole = "Set role",
	removerole = "Take role away",
	allow = "Allow for a while",
	acclear = "Clear score",
	replay = "Replay",
}

--- Commands that the server refuses to use on oneself.
local NOT_ON_ME: { [string]: boolean } = {
	["goto"] = true,
	bring = true,
	view = true,
	track = true,
	warn = true,
	unwarn = true,
	mute = true,
	unmute = true,
	jail = true,
	unjail = true,
	kick = true,
	ban = true,
	unban = true,
	setrole = true,
	temprole = true,
	removerole = true,
	allow = true,
	acclear = true,
	report = true,
}

--- Commands that only do something in one state of a player, which is a field of the target.
local NEEDS: { [string]: { Field: string, Value: boolean } } = {
	mute = { Field = "Muted", Value = false },
	unmute = { Field = "Muted", Value = true },
	jail = { Field = "Jailed", Value = false },
	unjail = { Field = "Jailed", Value = true },
	ban = { Field = "Banned", Value = false },
	unban = { Field = "Banned", Value = true },
	unwarn = { Field = "Warned", Value = true },
}

--- What a section of its own is for, see NotesSection.
local ELSEWHERE: { [string]: boolean } =
	{ note = true, notes = true, unnote = true, pinnote = true, unpinnote = true }

local PEOPLE_TYPES: { [string]: boolean } = { players = true, player = true, user = true }

--- Whether a command starts with who it is about.
local function isAboutPeople(command: Command): boolean
	local first = command.Args[1]
	return first ~= nil and PEOPLE_TYPES[first.Type] == true
end

--- Whether there is anything to do on the players page: a command about someone that isn't one of
--- the harmless ones everyone has.
function Actions.CanActOnAnyone(commands: { Command }): boolean
	for _, command in commands do
		local first = command.Args[1]
		if isAboutPeople(command) and ((first.Scope or "manage") == "manage" or VERBS[command.Name]) then
			return true
		end
	end
	return false
end

--- Whether using a command on someone can work, as far as is known here.
function Actions.Applies(command: Command, target: Target): boolean
	if not isAboutPeople(command) then
		return false
	end
	local first = command.Args[1]
	if first.Type == "user" then
		if target.Count > 1 then
			return false
		end
	elseif not target.Here or (first.Type == "player" and target.Count > 1) then
		return false
	end
	if (first.Scope or "manage") == "manage" and not target.CanManage then
		return false
	end
	if target.IsMe and NOT_ON_ME[command.Name] then
		return false
	end
	if command.Name == "unban" and target.Here then
		return false
	end
	local needs = NEEDS[command.Name]
	if needs then
		local value = (target :: any)[needs.Field]
		return value == nil or value == needs.Value
	end
	return true
end

--- "unfly" is sorted right after "fly" instead of among everything that begins with "un".
local function sortKey(command: Command, names: { [string]: boolean }): string
	local rest = string.match(command.Name, "^un(.+)$")
	return if rest and names[rest] then `{rest} 2` else command.Name
end

--- Everything that can be done with someone.
function Actions.Offer(commands: { Command }, target: Target): Offer
	local byName: { [string]: Command } = {}
	local names: { [string]: boolean } = {}
	for _, command in commands do
		names[command.Name] = true
		if Actions.Applies(command, target) and not ELSEWHERE[command.Name] then
			byName[command.Name] = command
		end
	end

	local quick: { Command } = {}
	for _, name in QUICK do
		local command = byName[name]
		local needs = NEEDS[name]
		-- Of a pair, the one that starts something is shown until more is known.
		local isGuess = needs and needs.Value and (target :: any)[needs.Field] == nil
		if command and not isGuess then
			table.insert(quick, command)
			byName[name] = nil
		end
	end

	local byCategory: { [string]: { Command } } = {}
	local groups: { { Category: string, Commands: { Command } } } = {}
	for _, command in byName do
		local group = byCategory[command.Category]
		if not group then
			group = {}
			byCategory[command.Category] = group
			table.insert(groups, { Category = command.Category, Commands = group })
		end
		table.insert(group, command)
	end
	for _, group in byCategory do
		table.sort(group, function(a: Command, b: Command)
			return sortKey(a, names) < sortKey(b, names)
		end)
	end
	table.sort(groups, function(a: any, b: any)
		return a.Category < b.Category
	end)
	return { Quick = quick, Groups = groups }
end

--- What a button for a command says: "Go to" for goto, otherwise the name with a capital.
function Actions.Verb(command: Command): string
	return VERBS[command.Name] or (string.gsub(command.Name, "^%l", string.upper))
end

--- Whether a command can take more than who it is about.
function Actions.AsksForMore(command: Command): boolean
	return #command.Args > 1
end

--- Writes a command with the given arguments, by position. Those left out at the end stay out, and
--- those in between get their default.
function Actions.Compose(command: Command, values: { [number]: string }): string
	local last = 0
	for index in command.Args do
		if (values[index] or "") ~= "" then
			last = index
		end
	end
	local words = { command.Name }
	for index = 1, last do
		local value = values[index] or ""
		if value == "" then
			value = command.Args[index].Default or ""
		end
		if command.Args[index].Type == "code" then
			table.insert(words, value)
			continue
		end
		-- Quoting keeps a reason with "&&" in it from becoming a second command.
		table.insert(words, Parser.Quote(value))
	end
	return table.concat(words, " ")
end

return Actions
