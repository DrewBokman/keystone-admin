--!strict
--[[
	What the server has told this client: its role, usable commands, suggestion lists and
	interface settings.

		scope:Add(Session.Catalog:observe(function(catalog) ... end))
		if Session.CanUse("ban") then ... end
]]

local Client = script.Parent.Parent
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

local Session = {}

--- Stands in until the server has answered, so that nothing has to deal with a missing one.
local EMPTY: Types.Catalog = {
	Role = { Id = "", Name = "", Level = 0, Color = "" },
	Roles = {},
	Commands = {},
	Queries = {},
	Lists = {},
	Interface = {
		Prefix = ";",
		CommandBarKey = "Semicolon",
		PanelKey = "F4",
		Theme = "Graphite",
		Blur = false,
		SceneBlur = false,
		MaxInputLength = 500,
		Sounds = { Volume = 0, Level = "off", Replace = {} },
		Shake = { Level = "off", Most = "off", Scale = 0 },
	},
}

--- Replaced as a whole when the player's role, their settings or the commands change.
Session.Catalog = State.value(EMPTY)

local byName: { [string]: Types.CatalogCommand } = {}

function Session.SetCatalog(catalog: Types.Catalog)
	byName = {}
	for _, command in catalog.Commands do
		byName[command.Name] = command
		for _, alias in command.Aliases do
			byName[alias] = command
		end
	end
	Session.Catalog:set(catalog)
end

--- A command this player may use, by name or alias.
function Session.FindCommand(name: string): Types.CatalogCommand?
	return byName[string.lower(name)]
end

--- The arguments of a command by name or alias, for Parser.Parse.
function Session.FindArgs(name: string): { Types.ArgSpec }?
	local command = Session.FindCommand(name)
	return if command then command.Args else nil
end

--- Whether this player may use a command. Only for deciding what to show: the server decides again.
function Session.CanUse(name: string): boolean
	return Session.FindCommand(name) ~= nil
end

return Session
