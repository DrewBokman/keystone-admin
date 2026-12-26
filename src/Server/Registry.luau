--!strict
--[[
	Every command, looked up by name or alias.

	The module Server/Commands of a feature returns a list of definitions:

		{
			Name = "heal",
			Aliases = { "hp" },
			Category = "Character",          -- also the permission: "character.heal"
			Description = "Restores health.",
			Args = {
				{ Name = "players", Type = "players", Default = "me" },
			},
			Undo = { "Health" },              -- what it changes, so that it can be put back
			Run = function(context, players)
				...
				return `Healed {Format.Players(players)}.`
			end,
		}

	Run receives parsed, validated arguments. It returns the message to show on success, and
	calls context:Fail("reason") when it can't do what was asked. Every command has to say something for Undo, also when
	nothing can be undone, see Features/Undo/Server/Undo.

	Settings can turn a command off, or change its permission and cooldown, while the server runs. One that is off is
	as unknown as one that doesn't exist.
]]

local Arguments = require("./Arguments")
local Completion = require("@Shared/Completion/Commands")
local Log = require("./Log")
local Parser = require("@Shared/Parser")
local Permissions = require("./Permissions")
local Settings = require("./Settings")
local Signal = require("@Shared/Signal")
local Types = require("@Shared/Types")

export type Context = {
	--- Who is running the command.
	Executor: Player,
	--- Whether it was typed in chat, where nothing asks for confirmation.
	FromChat: boolean,
	--- What was typed for each argument, or its default. By position.
	Typed: { [number]: string },
	--- Stops the command and shows the reason. Never returns. With isFree the cooldown doesn't start, for
	--- commands that have done nothing yet, not even something that costs time.
	Fail: (self: Context, reason: string, isFree: boolean?) -> never,
	--- Like Fail, when everything is the way the command would leave it already, such as no music to stop. Whoever typed
	--- it is told, while the steps of a custom command or an event go on.
	Nothing: (self: Context, reason: string) -> never,
	--- Set by commands that run code: the IDs of what they started, for whoever shows the output.
	Runs: { number }?,
	--- What the command log has about this command, if it takes or runs code.
	Entry: Log.Entry?,
	--- What everything that it does is undone with, see Features/Undo/Server/Undo. Only to be passed on.
	Step: any?,
	--- What the log should say about it, set by the command.
	Note: string?,
	--- Shows an extra message to the executor.
	Reply: (self: Context, text: string, kind: Types.MessageKind?) -> (),
}

--- What undoing a command puts back. Features/Undo/Server/Undo explains it.
export type Undo = "nothing" | "steps" | { string } | {
	--- The names of the states that it changes, when that isn't all there is to say.
	States: { string }?,
	--- Why nothing can be put back, as a sentence. Then it changes no states.
	Never: string?,
	--- What doesn't come back although the rest does, as a sentence.
	But: string?,
	--- For "Body": it can reach anybody and not only the players that it names, and those that it names are about to get
	--- another character.
	ForEveryone: boolean?,
	IsReplaced: boolean?,
}

export type Definition = {
	Name: string,
	Aliases: { string }?,
	Category: string,
	Description: string,
	Args: { Types.ArgSpec }?,
	--- Defaults to "<category>.<name>" in lower case.
	Permission: string?,
	--- Seconds between uses, per player.
	Cooldown: number?,
	--- Hard to undo or affects many people, so the interface asks first.
	Dangerous: boolean?,
	--- Fine for the players someone names, but the interface asks first when a selector such as
	--- "all" says who it is for.
	AsksForGroups: boolean?,
	--- Also works without anybody present, so a scheduled event may run it. The executor can then be a stand-in, which
	--- has no character, device or team, see StandIn.
	Unattended: boolean?,
	--- Takes text that others read and that Roblox wants a minute between, see Filter.Submit.
	WritesText: boolean?,
	--- Made in the game out of other commands, see Features/Automation/Server/CustomCommands.
	IsCustom: boolean?,
	--- For those, the names of all commands that it runs.
	Runs: { string }?,
	--- Runs code that isn't typed after it, so it is logged like one that takes code.
	RunsCode: boolean?,
	--- Not even that it was used is in a log or in the Remote Spy, since that alone would tell somebody about it.
	IsDiscreet: boolean?,
	--- For commands that only exist while something else is on. Registry.Update makes it look again.
	IsOn: (() -> boolean)?,
	--- What it changes. Commands without it can't be undone.
	Undo: Undo?,
	Run: (context: Context, ...any) -> string?,
}

export type Command = {
	Name: string,
	Aliases: { string },
	Category: string,
	Description: string,
	Args: { Types.ArgSpec },
	Permission: string,
	Cooldown: number,
	Dangerous: boolean,
	AsksForGroups: boolean,
	--- Takes code or runs some, so it is logged before it starts.
	HasCode: boolean,
	--- Made in the game. The names of other commands win over its name.
	IsCustom: boolean,
	--- Whether it exists now.
	IsOn: boolean,
	Definition: Definition,
	Run: (context: Context, ...any) -> string?,
}

local Registry = {}

--- Fires when commands were added, turned on or off, or changed.
Registry.Changed = Signal.new() :: Signal.Signal<>

--- Every command that was registered, in that order. Some may be off.
local registered: { Command } = {}
--- Those that are on, by name and alias.
local lookup: { [string]: Command } = {}
--- Every command that is on, sorted by name, and those of each role by its ID. Made when asked for, until something
--- changes.
local sorted: { Command }? = nil
--- Goes up when the list of registered commands changes.
local version = 0
local availableByRole: { [string]: { Command } } = {}

local function checkArgs(name: string, args: { Types.ArgSpec })
	local sawOptional = false
	for index, arg in args do
		assert(Arguments.Get(arg.Type), `{name}: argument "{arg.Name}" has unknown type "{arg.Type}"`)
		local takesRest = arg.Type == "text" or arg.Type == "code" or arg.Type == "steps"
		assert(not takesRest or index == #args, `{name}: a text argument has to be the last one`)
		local canSkip = arg.Optional == true or arg.Default ~= nil
		-- Parser finds out whether a word in front of code was left out.
		assert(
			canSkip or not sawOptional or arg.Type == "code",
			`{name}: required argument "{arg.Name}" follows an optional one`
		)
		sawOptional = sawOptional or canSkip
	end
end

--- What a command needs without any settings.
function Registry.GetOwnPermission(command: Command): string
	local definition = command.Definition
	return string.lower(definition.Permission or `{definition.Category}.{command.Name}`)
end

--- Goes by the settings for a command.
local function configure(command: Command)
	local override = Settings.Commands[command.Name]
	local definition = command.Definition
	command.Permission = if override and override.Permission
		then override.Permission
		else Registry.GetOwnPermission(command)
	command.Cooldown = if override and override.Cooldown then override.Cooldown else definition.Cooldown or 0
	command.IsOn = not (override and override.Disabled) and (definition.IsOn == nil or definition.IsOn())
end

--- Names of a command, its own first.
local function getNames(command: Command): { string }
	return { command.Name, table.unpack(command.Aliases) }
end

local function forgetLists()
	sorted = nil
	table.clear(availableByRole)
end

--- Turns off custom commands that have one of these names, for a command of the game that comes later.
local function pushAside(names: { string })
	for _, name in names do
		local other = lookup[name]
		if other and other.IsCustom then
			warn(
				`[Keystone] The custom command {other.Name} is off, because the game adds one with that name.`
			)
			other.IsOn = false
			for _, own in getNames(other) do
				lookup[own] = nil
			end
		end
	end
end

local function add(definition: Definition)
	local name = string.lower(definition.Name)
	assert(string.match(name, "^[%w_]+$"), `"{definition.Name}" is not a usable command name`)

	local args = definition.Args or {}
	checkArgs(name, args)

	local command: Command = {
		Name = name,
		Aliases = {},
		Category = definition.Category,
		Description = definition.Description,
		Args = args,
		Permission = "",
		Cooldown = 0,
		Dangerous = definition.Dangerous == true,
		AsksForGroups = definition.AsksForGroups == true,
		IsCustom = definition.IsCustom == true,
		HasCode = definition.RunsCode == true or (args[#args] ~= nil and args[#args].Type == "code"),
		IsOn = true,
		Definition = definition,
		Run = definition.Run,
	}
	for _, alias in definition.Aliases or {} do
		table.insert(command.Aliases, string.lower(alias))
	end
	configure(command)

	if command.IsOn then
		if not command.IsCustom then
			pushAside(getNames(command))
		end
		assert(not lookup[name], `The command name "{name}" is already used`)
		for _, alias in command.Aliases do
			assert(not lookup[alias], `{name}: the alias "{alias}" is already used`)
		end
		for _, own in getNames(command) do
			lookup[own] = command
		end
	end
	table.insert(registered, command)
	version += 1
	forgetLists()
end

--- Adds a command. Errors on mistakes in the definition, so they surface at startup. The name of one that is off can be
--- used again, by another script for example.
function Registry.Register(definition: Definition)
	add(definition)
	Registry.Changed:Fire()
end

--- Puts these custom commands in the place of all that there were. One whose name is taken is left out.
function Registry.SetCustom(definitions: { Definition })
	for index = #registered, 1, -1 do
		local command = registered[index]
		if command.IsCustom then
			table.remove(registered, index)
			for _, name in getNames(command) do
				if lookup[name] == command then
					lookup[name] = nil
				end
			end
		end
	end
	version += 1
	forgetLists()
	for _, definition in definitions do
		local ok, problem = pcall(add, definition)
		if not ok then
			warn(`[Keystone] The custom command {definition.Name} was left out: {problem}`)
		end
	end
	Registry.Changed:Fire()
end

--- Whether a name belongs to a command that wasn't made in the game, even one that is off.
function Registry.IsTaken(name: string): boolean
	local lowered = string.lower(name)
	for _, command in registered do
		if not command.IsCustom and table.find(getNames(command), lowered) then
			return true
		end
	end
	return false
end

--- Marks commands of a file as working without anybody present, except those that are named.
function Registry.AllowUnattended(definitions: { Definition }, except: { string }?): { Definition }
	for _, definition in definitions do
		if not except or not table.find(except, definition.Name) then
			definition.Unattended = true
		end
	end
	return definitions
end

--- A number that changes whenever commands were added or removed.
function Registry.GetVersion(): number
	return version
end

--- Goes by the settings of now, and looks which commands are on.
function Registry.Update()
	table.clear(lookup)
	-- Those that are on keep their names, if another one was given the same while this one was off.
	local order: { Command } = {}
	for _, isFirst in { true, false } do
		for _, command in registered do
			if command.IsOn == isFirst then
				table.insert(order, command)
			end
		end
	end
	for _, command in order do
		configure(command)
		local taken: string? = nil
		for _, name in getNames(command) do
			taken = taken or (if lookup[name] then name else nil)
		end
		if not command.IsOn then
			continue
		elseif taken then
			command.IsOn = false
			warn(
				`[Keystone] The command {command.Name} stays off, because another one uses the name "{taken}".`
			)
			continue
		end
		for _, name in getNames(command) do
			lookup[name] = command
		end
	end
	forgetLists()
	Registry.Changed:Fire()
end

--- Every command there is, also those that are off, in no order.
function Registry.GetRegistered(): { Command }
	return registered
end

--- Finds a command by name or alias.
function Registry.Find(name: string): Command?
	return lookup[string.lower(name)]
end

--- The arguments of a command by name or alias, for Parser.Parse.
function Registry.FindArgs(name: string): { Types.ArgSpec }?
	local command = Registry.Find(name)
	return if command then command.Args else nil
end

--- Whether a command takes words that somebody made up, which others may only read once they are filtered.
function Registry.HasFreeText(command: Command): boolean
	for _, arg in command.Args do
		if arg.Type == "text" or arg.Type == "string" or arg.Type == "code" or arg.Type == "steps" then
			return true
		end
	end
	return false
end

--- Whether a name or alias is that of a command which no log mentions, also while it is off.
function Registry.IsDiscreet(name: string): boolean
	local lowered = string.lower(name)
	for _, command in registered do
		if
			command.Definition.IsDiscreet
			and (command.Name == lowered or table.find(command.Aliases, lowered))
		then
			return true
		end
	end
	return false
end

--- Whether a name that is no command was probably meant to be one that no log mentions: with one mistake in it, or without
--- the space behind it. What follows it is as private.
function Registry.IsDiscreetTypo(name: string): boolean
	local lowered = string.lower(name)
	if Registry.Find(lowered) then
		return false
	end
	local discreet: { Command } = {}
	for _, command in registered do
		if command.Definition.IsDiscreet then
			table.insert(discreet, command)
			if string.sub(lowered, 1, #command.Name) == command.Name then
				return true
			end
		end
	end
	return Completion.Closest(discreet, lowered) ~= nil
end

--- Whether any command in a line is one that no log mentions, or was probably meant to be.
function Registry.HasDiscreet(line: string): boolean
	for _, segment in Parser.Parse(line, Settings.Interface.Prefix, Registry.FindArgs) do
		local first = segment.Tokens[1]
		if first and (Registry.IsDiscreet(first.Value) or Registry.IsDiscreetTypo(first.Value)) then
			return true
		end
	end
	return false
end

--- Every command that is on, sorted by name. The list is shared, so don't change it.
function Registry.GetAll(): { Command }
	if sorted then
		return sorted
	end
	local all: { Command } = {}
	for _, command in registered do
		if command.IsOn then
			table.insert(all, command)
		end
	end
	table.sort(all, function(a: Command, b: Command)
		return a.Name < b.Name
	end)
	sorted = all
	return all
end

--- Commands a role may use, sorted by name. The list is shared, so don't change it.
function Registry.GetAvailable(role: Permissions.Role): { Command }
	local known = availableByRole[role.Id]
	if known then
		return known
	end
	local available: { Command } = {}
	for _, command in Registry.GetAll() do
		if Permissions.RoleHas(role, command.Permission) then
			table.insert(available, command)
		end
	end
	availableByRole[role.Id] = available
	return available
end

--- The parts of a command a client may see.
function Registry.Describe(command: Command): Types.CatalogCommand
	return {
		Name = command.Name,
		Aliases = command.Aliases,
		Category = command.Category,
		Description = command.Description,
		Args = command.Args,
		Dangerous = command.Dangerous,
		AsksForGroups = command.AsksForGroups,
		Runs = command.Definition.Runs,
	}
end

Settings.Follow({ "Commands" }, Registry.Update)
Settings.Follow({ "Roles" }, forgetLists)

return Registry
