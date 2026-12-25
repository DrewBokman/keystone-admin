--!strict
--[[
	Commands for moving in unusual ways.

	Characters are simulated on their player's device, so the movement itself is in
	Client/Effects, and flight in Shared/Flight. The server only grants and takes it away.
]]

local Server = script.Parent.Parent
local CharacterActions = require(Server.Services.CharacterActions)
local Effects = require(Server.Effects)
local Flight = require(Server.Parent.Shared.Flight)
local FlightService = require(Server.Services.Flight)
local Format = require(Server.Format)
local Registry = require(Server.Registry)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context

--- A command that grants a client effect without parameters.
local function grant(
	name: string,
	effect: string,
	noun: string,
	description: string,
	allows: Effects.Allows
): Registry.Definition
	return {
		Name = name,
		Category = "Movement",
		Description = description,
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Effects" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.StartOnClient(player, effect, nil, nil, allows)
			end)
			return `Gave {names} {noun}.`
		end,
	}
end

--- The argument for how fast to fly.
local function flightSpeed(default: string?): Types.ArgSpec
	return {
		Name = "speed",
		Type = "number",
		Description = "Studs per second",
		Default = default,
		Min = Flight.MIN_SPEED,
		Max = Flight.MAX_SPEED,
	}
end

local definitions: { Registry.Definition } = {
	{
		Name = "fly",
		Aliases = { "flight", "flynoclip" },
		Category = "Movement",
		Description = "Lets players fly, by default through everything, at a speed in studs per second. "
			.. "Space goes up and Q goes down.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
			flightSpeed("120"),
			{ Name = "noclip", Type = "boolean", Default = "true" },
		},
		Undo = { "Flight", "Effects" },
		Run = function(context: Context, players: { Player }, speed: number, noclip: boolean)
			local confined: { Player } = {}
			local names = CharacterActions.Each(context, players, function(player)
				if not FlightService.Start(player, context.Executor, speed, noclip) then
					table.insert(confined, player)
				end
			end)
			if #confined > 0 then
				context:Reply(`There is no noclip in jail for {Format.Players(confined)}.`, "warning")
			end
			return `Gave {names} flight at {Format.Number(speed)} studs per second.`
		end,
	},
	CharacterActions.Removal({
		Name = "unfly",
		Aliases = { "ground" },
		Category = "Movement",
		Description = "Ends flight.",
		Effect = "Fly",
		Undo = { "Flight", "Effects" },
		Noun = "flight",
	}),
	{
		Name = "flyspeed",
		Aliases = { "flightspeed" },
		Category = "Movement",
		Description = "Changes the speed of players who are flying, in studs per second.",
		Args = {
			{ Name = "players", Type = "players" },
			flightSpeed(),
		},
		Undo = { "Flight", "Effects" },
		Run = function(context: Context, players: { Player }, speed: number)
			local flying: { Player } = {}
			for _, player in players do
				if FlightService.SetSpeed(player, speed) then
					table.insert(flying, player)
				end
			end
			if #flying == 0 then
				context:Fail(`Flight isn't on for {Format.Players(players)}. Use fly first.`)
			end
			return `Set the flying speed of {Format.Players(flying)} to {Format.Number(speed)} studs per second.`
		end,
	},
	grant(
		"noclip",
		"Noclip",
		"noclip",
		"Lets players walk and fly through things.",
		{ Limits = { Walls = true } }
	),
	CharacterActions.Removal({
		Name = "clip",
		Aliases = { "unnoclip" },
		Category = "Movement",
		Description = "Ends noclip.",
		Effect = "Noclip",
		Noun = "noclip",
	}),
	grant(
		"infinitejump",
		"InfiniteJump",
		"infinite jump",
		"Lets players jump again in the air.",
		{ Limits = { FreeAir = true } }
	),
	CharacterActions.Removal({
		Name = "uninfinitejump",
		Category = "Movement",
		Description = "Ends infinite jump.",
		Effect = "InfiniteJump",
		Noun = "infinite jump",
	}),
	{
		Name = "float",
		Category = "Movement",
		Description = "Lets players walk on air at their current height. E raises it and Q lowers it.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Undo = { "Flight", "Effects" },
		Run = function(context: Context, players: { Player })
			local names = CharacterActions.Each(context, players, function(player)
				Effects.Stop(player, "Fly")
				Effects.StartOnClient(player, "Float", nil, nil, { Limits = { FreeAir = true, Rise = 3 } })
			end)
			return `Gave {names} float.`
		end,
	},
	CharacterActions.Removal({
		Name = "unfloat",
		Category = "Movement",
		Description = "Ends float.",
		Effect = "Float",
		Noun = "float",
	}),
}

return definitions
