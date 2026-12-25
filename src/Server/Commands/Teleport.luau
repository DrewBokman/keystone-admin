--!strict
--- Commands that move players around this server and to other places.

local MarketplaceService = game:GetService("MarketplaceService")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local CharacterActions = require(Server.Services.CharacterActions)
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Filter = require(Server.Filter)
local Format = require(Server.Format)
local Network = require(Server.Network)
local Registry = require(Server.Registry)
local Travel = require(Server.Services.Travel)
local Visibility = require(Server.Services.Visibility)
local Warps = require(Server.Services.Warps)

type Context = Registry.Context

--- Coordinates past this lose so much precision that characters break.
local COORDINATE_LIMIT = 100000
local PLACE_ASSET_TYPE = 9

local function describePosition(position: Vector3): string
	return `{Format.Number(position.X)} {Format.Number(position.Y)} {Format.Number(position.Z)}`
end

local function requireParts(context: Context, player: Player): Characters.Parts
	local parts = Characters.Get(player)
	if not parts then
		local who = if player == context.Executor
			then "You don't have"
			else `{player.DisplayName} doesn't have`
		context:Fail(`{who} a living character right now.`)
	end
	return parts :: Characters.Parts
end

--- A sentence about the players that had no character, or an empty string.
local function describeMissing(missing: { Player }): string
	if #missing == 0 then
		return ""
	end
	local verb = if #missing == 1 then "doesn't" else "don't"
	return `{Format.Players(missing)} {verb} have a living character right now.`
end

--- The reply for a move, such as "Brought Bob." Fails when nobody could be moved.
local function describe(
	context: Context,
	outcome: Travel.Outcome,
	sentence: (moved: string) -> string
): string
	local missing = describeMissing(outcome.Missing)
	if #outcome.Moved == 0 then
		context:Fail(missing)
	end
	local done = sentence(Format.Players(outcome.Moved))
	return if missing ~= "" then `{done} {missing}` else done
end

--- Moves people next to a player, who is left out of the group.
local function sendToPlayer(context: Context, players: { Player }, destination: Player): Travel.Outcome
	local travellers = {}
	for _, player in players do
		if player ~= destination then
			table.insert(travellers, player)
		end
	end
	if #travellers == 0 then
		context:Fail("Nobody can be teleported to themselves. Choose someone else.")
	end

	if not Visibility.CanFind(context.Executor, destination) then
		context:Fail(`Nobody can be taken to {destination.DisplayName} right now.`)
	end
	requireParts(context, destination)
	local outcome = Travel.Send(travellers, function()
		local parts = Characters.Get(destination)
		return if parts then parts.Root.CFrame else nil
	end, true)
	if not outcome then
		context:Fail(`{destination.DisplayName} doesn't have a living character any more.`)
	end
	return outcome :: Travel.Outcome
end

--- Moves people to a fixed point.
local function sendToPoint(context: Context, players: { Player }, point: CFrame): Travel.Outcome
	if point.Y <= Workspace.FallenPartsDestroyHeight then
		context:Fail(
			`That is at or below {Format.Number(Workspace.FallenPartsDestroyHeight)}, where falling characters die.`
		)
	end
	return Travel.Send(players, function()
		return point
	end, false) :: Travel.Outcome
end

local function coordinate(name: string, description: string)
	return {
		Name = name,
		Type = "number",
		Description = description,
		Min = -COORDINATE_LIMIT,
		Max = COORDINATE_LIMIT,
	}
end

return {
	{
		Name = "goto",
		Aliases = { "to" },
		Category = "Teleport",
		Description = "Takes you to a player.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
		},
		Undo = { "Body" },
		Run = function(context: Context, player: Player)
			if player == context.Executor then
				context:Fail("You are already where you are. Choose someone else.")
			end
			return describe(context, sendToPlayer(context, { context.Executor }, player), function()
				return `You are now with {player.DisplayName}.`
			end)
		end,
	},
	{
		Name = "bring",
		Category = "Teleport",
		Description = "Brings players to you.",
		Args = {
			{ Name = "players", Type = "players" },
		},
		Undo = { "Body" },
		Run = function(context: Context, players: { Player })
			return describe(context, sendToPlayer(context, players, context.Executor), function(moved)
				return `Brought {moved}.`
			end)
		end,
	},
	{
		Name = "send",
		Aliases = { "tp", "teleport" },
		Category = "Teleport",
		Description = "Sends players to another player.",
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "destination", Type = "player", Scope = "any" },
		},
		Undo = { "Body" },
		Run = function(context: Context, players: { Player }, destination: Player)
			return describe(context, sendToPlayer(context, players, destination), function(moved)
				return `Sent {moved} to {destination.DisplayName}.`
			end)
		end,
	},
	{
		Name = "return",
		Aliases = { "back" },
		Category = "Teleport",
		Description = "Puts players back where they were before their last teleport.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Body" },
		Run = function(context: Context, players: { Player })
			local outcome, unmoved = Travel.GoBack(players)
			if #unmoved == #players then
				context:Fail(`There is no earlier position for {Format.Players(players)}.`)
			end
			return describe(context, outcome, function(moved)
				return `Returned {moved}.`
			end)
		end,
	},
	{
		Name = "position",
		Aliases = { "pos" },
		Category = "Teleport",
		Description = "Takes you to coordinates.",
		Args = {
			coordinate("x", "East and west"),
			coordinate("y", "Height"),
			coordinate("z", "North and south"),
		},
		Undo = { "Body" },
		Run = function(context: Context, x: number, y: number, z: number)
			local parts = requireParts(context, context.Executor)
			local point = parts.Root.CFrame.Rotation + Vector3.new(x, y, z)
			return describe(context, sendToPoint(context, { context.Executor }, point), function()
				return `You are now at {describePosition(point.Position)}.`
			end)
		end,
	},
	{
		Name = "offset",
		Category = "Teleport",
		Description = "Moves you by a number of studs in the direction you face.",
		Args = {
			coordinate("right", "Studs to your right, or left if negative"),
			coordinate("up", "Studs up, or down if negative"),
			coordinate("forward", "Studs ahead, or back if negative"),
		},
		Undo = { "Body" },
		Run = function(context: Context, right: number, up: number, forward: number)
			local parts = requireParts(context, context.Executor)
			local point = parts.Root.CFrame * CFrame.new(right, up, -forward)
			return describe(context, sendToPoint(context, { context.Executor }, point), function()
				return `You are now at {describePosition(point.Position)}.`
			end)
		end,
	},
	{
		Name = "coords",
		Aliases = { "coordinates" },
		Category = "Teleport",
		Description = "Shows a player's coordinates, ready to use with position.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any", Default = "me" },
		},
		Undo = "nothing",
		Run = function(context: Context, player: Player)
			if not Visibility.CanFind(context.Executor, player) then
				context:Fail(`You can't see where {player.DisplayName} is right now.`)
			end
			local parts = requireParts(context, player)
			local who = if player == context.Executor then "You are" else `{player.DisplayName} is`
			return `{who} at {describePosition(parts.Root.Position)}.`
		end,
	},
	{
		Name = "warp",
		Category = "Teleport",
		Description = "Takes players to a warp.",
		Args = {
			{ Name = "warp", Type = "warp" },
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Body" },
		Run = function(context: Context, warp: Warps.Warp, players: { Player })
			return describe(context, sendToPoint(context, players, warp.CFrame), function(moved)
				return `Took {moved} to {Warps.Label(context.Executor, warp)}.`
			end)
		end,
	},
	{
		Name = "warps",
		Category = "Teleport",
		Description = "Lists every warp.",
		Undo = "nothing",
		Run = function(context: Context)
			local rows = {}
			for _, warp in Warps.GetAll() do
				table.insert(rows, {
					Label = Warps.Label(context.Executor, warp),
					Detail = describePosition(warp.CFrame.Position),
				})
			end
			Network.ShowList(context.Executor, {
				Title = "Warps",
				Rows = rows,
				Empty = "There are no warps yet. Stand somewhere and use setwarp to add one.",
			})
			return nil
		end,
	},
	{
		Name = "setwarp",
		Category = "Teleport",
		WritesText = true,
		Description = "Saves where you stand as a warp, for every server of this place.",
		Args = {
			{ Name = "name", Type = "string", MaxLength = 30 },
		},
		Undo = { "Warps" },
		Run = function(context: Context, name: string)
			local cframe = requireParts(context, context.Executor).Root.CFrame
			local trimmed = string.match(name, "^%s*(.-)%s*$") :: string
			if trimmed == "" then
				context:Fail("Give the warp a name.")
			end
			local existing = Warps.Find(trimmed)
			if existing and existing.Configured and string.lower(existing.Name) == string.lower(trimmed) then
				context:Fail(`{existing.Name} is set in Config.luau. Choose another name.`)
			end
			-- Moving a warp shows nobody a new text.
			if existing and existing.Name == trimmed then
				local moved, reason = Warps.Set(trimmed, cframe)
				if not moved then
					context:Fail(reason :: string)
				end
				return `Moved {Warps.Label(context.Executor, existing)} to this spot.`
			end
			-- Anyone who may use warps sees the names.
			local filtered, problem = Filter.Submit(context.Executor, trimmed)
			if not filtered then
				context:Fail(problem :: string)
			end
			local ok = false
			if filtered == trimmed then
				ok, problem = Warps.Set(trimmed, cframe)
			else
				problem = "The text filter does not allow that name. Choose another one."
			end
			if not ok then
				Filter.TakeBack(context.Executor)
				context:Fail(problem :: string)
			end
			return `Saved this spot as {trimmed}.`
		end,
	},
	{
		Name = "removewarp",
		Aliases = { "delwarp" },
		Category = "Teleport",
		Description = "Deletes a warp made with setwarp.",
		Args = {
			{ Name = "warp", Type = "warp" },
		},
		Undo = { "Warps" },
		Run = function(context: Context, warp: Warps.Warp)
			local ok, problem = Warps.Remove(warp)
			if not ok then
				context:Fail(problem :: string)
			end
			return `Deleted the warp {Warps.Label(context.Executor, warp)}.`
		end,
	},
	{
		Name = "spawnpoint",
		Category = "Teleport",
		Description = "Makes players respawn where they are standing now.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			local set, missing = {}, {}
			for _, player in players do
				local parts = Characters.Get(player)
				if not parts then
					table.insert(missing, player)
					continue
				end
				local spot = parts.Root.CFrame
				Effects.Start(player, "SpawnPoint", function(current)
					if current.Character == parts.Character then
						return nil
					end
					-- Roblox may still be about to put the new character on a spawn location.
					task.defer(Characters.Teleport, player, spot, "kept" :: "kept")
					return nil
				end)
				table.insert(set, player)
			end
			return describe(context, { Moved = set, Missing = missing }, function(moved)
				return `{moved} will respawn here.`
			end)
		end,
	},
	CharacterActions.Removal({
		Name = "unspawnpoint",
		Category = "Teleport",
		Description = "Makes players respawn at the usual spawns again.",
		Effect = "SpawnPoint",
		Noun = "spawn point",
	}),
	{
		Name = "place",
		Category = "Teleport",
		Description = "Moves players to another place, by its ID.",
		Dangerous = true,
		Args = {
			{ Name = "players", Type = "players" },
			{ Name = "placeId", Type = "integer", Description = "The number in the place's link", Min = 1 },
		},
		Undo = { Never = "They are in another place now. They have to come back by themselves." },
		Run = function(context: Context, players: { Player }, placeId: number)
			-- The lookup can fail while teleporting works, so only a clear answer counts.
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfoAsync(placeId, Enum.InfoType.Asset)
			end)
			if ok and info.AssetTypeId ~= PLACE_ASSET_TYPE then
				context:Fail(`{placeId} is not a place. Use the number in the link of the experience.`)
			end

			local sent, problem = Travel.ToPlace(context.Executor, players, placeId)
			if not sent then
				context:Fail(problem :: string)
			end
			return `Sending {Format.Players(players)} to {if ok then info.Name else `place {placeId}`}.`
		end,
	},
}
