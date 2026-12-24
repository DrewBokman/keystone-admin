--!strict
--[[
	Every command, looked up by name or alias.

	A command file in Server/Commands returns a list of definitions:

		{
			Name = "heal",
			Aliases = { "hp" },
			Category = "Character",          -- also the permission: "character.heal"
			Description = "Restores health.",
			Args = {
				{ Name = "players", Type = "players", Default = "me" },
			},
			Run = function(context, players)
				...
				return `Healed {Format.Players(players)}.`
			end,
		}

	Run receives parsed, validated arguments. It returns the message to show on success, and
	calls context:Fail("reason") when it can't do what was asked.
]]

local Keystone = script.Parent.Parent
local Arguments = require(script.Parent.Arguments)
local Log = require(script.Parent.Log)
local Permissions = require(script.Parent.Permissions)
local Settings = require(script.Parent.Settings)
local Signal = require(Keystone.Shared.Signal)
local Types = require(Keystone.Shared.Types)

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
	--- Set by commands that run code: the IDs of what they started, for whoever shows the output.
	Runs: { number }?,
	--- What the command log has about this command, if it takes or runs code.
	Entry: Log.Entry?,
	--- Shows an extra message to the executor.
	Reply: (self: Context, text: string, kind: Types.MessageKind?) -> (),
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
	--- Runs code that isn't typed after it, so it is logged like one that takes code.
	RunsCode: boolean?,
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
	Run: (context: Context, ...any) -> string?,
}

local Registry = {}

--- Fires when commands are added after startup.
Registry.Changed = Signal.new() :: Signal.Signal<>

local commands: { [string]: Command } = {}
local lookup: { [string]: Command } = {}
--- Every command sorted by name, and those of each role by its ID. Made when asked for, until a command is added.
local sorted: { Command }? = nil
local availableByRole: { [string]: { Command } } = {}

local function checkArgs(name: string, args: { Types.ArgSpec })
	local sawOptional = false
	for index, arg in args do
		assert(Arguments.Get(arg.Type), `{name}: argument "{arg.Name}" has unknown type "{arg.Type}"`)
		local takesRest = arg.Type == "text" or arg.Type == "code"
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

--- Adds a command. Errors on mistakes in the definition, so they surface at startup.
function Registry.Register(definition: Definition)
	local name = string.lower(definition.Name)
	assert(string.match(name, "^[%w_]+$"), `"{definition.Name}" is not a usable command name`)

	local override = Settings.Commands[name]
	if override and override.Disabled then
		return
	end

	local args = definition.Args or {}
	checkArgs(name, args)

	local command: Command = {
		Name = name,
		Aliases = {},
		Category = definition.Category,
		Description = definition.Description,
		Args = args,
		Permission = if override and override.Permission
			then override.Permission
			else string.lower(definition.Permission or `{definition.Category}.{name}`),
		Cooldown = if override and override.Cooldown then override.Cooldown else definition.Cooldown or 0,
		Dangerous = definition.Dangerous == true,
		AsksForGroups = definition.AsksForGroups == true,
		HasCode = definition.RunsCode == true or (args[#args] ~= nil and args[#args].Type == "code"),
		Run = definition.Run,
	}

	assert(not lookup[name], `The command name "{name}" is already used`)
	lookup[name] = command
	commands[name] = command
	sorted = nil
	table.clear(availableByRole)
	for _, alias in definition.Aliases or {} do
		local lowered = string.lower(alias)
		assert(not lookup[lowered], `{name}: the alias "{lowered}" is already used`)
		lookup[lowered] = command
		table.insert(command.Aliases, lowered)
	end

	Registry.Changed:Fire()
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

--- Every command, sorted by name. The list is shared, so don't change it.
function Registry.GetAll(): { Command }
	if sorted then
		return sorted
	end
	local all: { Command } = {}
	for _, command in commands do
		table.insert(all, command)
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
	}
end

return Registry
