--!strict
--[[
	For other server scripts in your experience.

		local Keystone = require(game.ServerScriptService.Keystone.API)

		if Keystone.HasPermission(player, "world.gravity") then ... end

		Keystone.AddCommand({
			Name = "coins",
			Category = "Economy",
			Description = "Gives coins.",
			Args = {
				{ Name = "players", Type = "players" },
				{ Name = "amount", Type = "integer", Min = 1, Max = 10000 },
			},
			Run = function(context, players, amount)
				...
				return "Done."
			end,
		})

	This can't be required from the client.
]]

local Server = script.Parent.Server
local Arguments = require(Server.Arguments)
local Characters = require(Server.Characters)
local Dispatcher = require(Server.Dispatcher)
local Effects = require(Server.Effects)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Types = require(script.Parent.Shared.Types)

local API = {}

--- Adds a command. Its permission is "<category>.<name>" unless you give another.
function API.AddCommand(definition: Registry.Definition)
	Registry.Register(definition)
end

--- Adds an argument type that AddCommand can refer to. Add it before the command.
function API.AddArgumentType(name: string, argType: Arguments.ArgType)
	Arguments.Define(name, argType)
end

--- The ID and level of a player's role. Waits for it to load if they just joined.
function API.GetRole(player: Player): (string, number)
	local role = Permissions.AwaitRole(player)
	return role.Id, role.Level
end

--- Whether a player's role grants a permission. Waits for the role to load if they just joined.
function API.HasPermission(player: Player, permission: string): boolean
	return Permissions.RoleHas(Permissions.AwaitRole(player), string.lower(permission))
end

--- Whether Keystone has given a player an effect such as "Fly" or "Noclip". Use this to keep
--- an anti-cheat from acting on staff. It can't be faked by the client.
function API.HasEffect(player: Player, name: string): boolean
	return Effects.Has(player, name)
end

--- Moves a player's character, for example through a portal. Takes them out of their seat and cancels their
--- momentum. Returns false when they have no living character. Moving a flying player in another way only
--- works over long distances: anything under 14 studs plus 0.6 times their speed in studs per second looks
--- like being pushed, and flight brings them back.
function API.Teleport(player: Player, destination: CFrame): boolean
	return Characters.Teleport(player, destination)
end

--- Runs a line of commands as a player, with that player's permissions.
function API.Run(player: Player, input: string): { Types.CommandResult }
	return Dispatcher.Execute(player, input)
end

return API
