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

	API.Guard checks requests, hits, prompts and touches before your scripts act on them, and API.AntiCheat is for
	telling the anti-cheat about your game. docs/ANTICHEAT.md shows how to use both.

	This can't be required from the client.
]]

local AntiCheat = require("@Features/AntiCheat/Server/AntiCheat/ForScripts")
local Arguments = require("@Server/Arguments")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Dex = require("@Server/Dex")
local Dispatcher = require("@Server/Dispatcher")
local Effects = require("@Server/Effects")
local Filter = require("@Server/Filter")
local Guard = require("@Features/AntiCheat/Server/AntiCheat/Guard")
local Permissions = require("@Server/Permissions")
local Registry = require("@Server/Registry")
local Types = require("@Shared/Types")

local API = {}

--- Rules for remotes, prompts, clicks, touches, hits and hazards. Works whether or not the anti-cheat is on.
API.Guard = Guard

--- Tells the anti-cheat what is normal, and tells you what it found.
API.AntiCheat = AntiCheat

--- Fires when a player gets one of Keystone's effects and when it ends: the player, its name, such as "Fly", and
--- whether they have it now.
API.EffectChanged = Effects.Changed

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
--- another anti-cheat from acting on staff; Keystone's own knows. It can't be faked by the client.
function API.HasEffect(player: Player, name: string): boolean
	return Effects.Has(player, name)
end

--- Runs handler(player, body) for each body that ;clone, ;bot and others make to look like somebody, before anybody sees it. It isn't
--- in the world yet. Change its looks, or tag it so your scripts know what it is. Player is nil for one that looks like nobody. A body
--- with six parts is copied as it stands, with what your game has dressed it in, but without tags and attributes. Others are
--- made from the HumanoidDescription. The handler must not wait, and must leave the Humanoid and the HumanoidRootPart in there.
function API.OnCopy(handler: (player: Player?, body: Model) -> ())
	Copies.OnBuilt(handler)
end

--- Moves a player's character, for example through a portal. Takes them out of their seat and cancels their
--- momentum. Returns false when they have no living character. Moving a flying player in another way only
--- works over long distances: anything under 14 studs plus 0.6 times their speed in studs per second looks
--- like being pushed, and flight brings them back.
function API.Teleport(player: Player, destination: CFrame): boolean
	return Characters.Teleport(player, destination)
end

--- Filters text that a player typed before you show it to others. Everything goes through here that people
--- write for others outside of chat, because Roblox wants a minute between two such texts by the same person
--- and limits text in the whole game otherwise. The minute is shared with Keystone's own commands.
--- Returns the text to show, or nil and a sentence for the author. Yields.
function API.SubmitText(player: Player, text: string): (string?, string?)
	return Filter.Submit(player, text)
end

--- Shows a call in Dex's Remote Spy that it can't see by itself: those of RemoteFunctions, and events that the
--- server sends. The direction is "ToServer" or "ToClient", the method is such as "FireAllClients", and the player
--- is who sent or got it, if it was one. Arguments, and what an invoke returned, come from table.pack.
--- Costs almost nothing while nobody watches.
function API.LogRemote(
	remote: Instance,
	direction: string,
	method: string,
	player: Player?,
	arguments: { [any]: any }?,
	returned: { [any]: any }?
)
	-- Checked every time, or a mistake would only show while somebody watches.
	assert(typeof(remote) == "Instance", "LogRemote needs a remote.")
	assert(player == nil or (typeof(player) == "Instance" and player:IsA("Player")), "That is not a player.")
	Dex.Spy:Log(remote, direction, method, player, arguments, returned)
end

--- Sets the OnServerInvoke of a RemoteFunction, so that Dex's Remote Spy shows its calls, what they returned and
--- the errors they raised. Don't use it for one that API.Guard.Remote checks: that sets it as well, and only the
--- last one counts. Call API.LogRemote in its handler instead.
function API.WrapInvoke(remote: RemoteFunction, handler: (player: Player, ...any) -> ...any)
	Dex.Spy:WrapInvoke(remote, handler)
end

--- Runs a line of commands as a player, with that player's permissions.
function API.Run(player: Player, input: string): { Types.CommandResult }
	return Dispatcher.Execute(player, input)
end

return API
