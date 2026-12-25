--!strict
--[[
	The two commands of a tool that Keystone hands out: the one that gives it, and the one that takes it away again. All of
	them answer the same way.
]]

local Server = script.Parent.Parent
local Format = require(Server.Format)
local Network = require(Server.Network)
local Registry = require(Server.Registry)

type Context = Registry.Context

export type Options = {
	--- The name of the command that gives it, and what else can be typed for each of the two.
	Command: string,
	Aliases: { string },
	UndoAliases: { string },
	--- What it is called in answers, without an article.
	Noun: string,
	Description: string,
	Give: (player: Player, giver: Player, power: number) -> boolean,
	Take: (player: Player) -> boolean,
	--- What can be chosen for it, if anything. The number is what the tool gets as its power.
	Argument: { [string]: any }?,
	--- How it is used and what it does, after "Gave Bob a freeze ray."
	Explain: (power: number) -> string,
	--- Whether whoever gets one from somebody else is told where it is.
	Tells: boolean?,
}

local ToolCommands = {}

function ToolCommands.New(options: Options): (Registry.Definition, Registry.Definition)
	local noun = options.Noun
	local args: { any } = { { Name = "players", Type = "players", Default = "me" } }
	if options.Argument then
		table.insert(args, options.Argument)
	end
	local give: any = {
		Name = options.Command,
		Aliases = options.Aliases,
		Category = "Fun",
		Description = options.Description,
		Args = args,
		Undo = { "PowerTools" },
		Run = function(context: Context, players: { Player }, chosen: number?)
			local power = chosen or 0
			local given: { Player } = {}
			for _, player in players do
				if options.Give(player, context.Executor, power) then
					table.insert(given, player)
					if options.Tells and player ~= context.Executor then
						Network.Toast(player, `You got a {noun}. It is in your backpack.`)
					end
				end
			end
			if #given == 0 then
				context:Fail(`The {noun} could not be given. The players may still be loading.`)
			end
			local missed = #players - #given
			return `Gave {Format.Players(given)} a {noun}. {options.Explain(power)}{if missed > 0
				then ` {Format.Count(missed, "player")} could not get it.`
				else ""}`
		end,
	}
	local take: any = {
		Name = `un{options.Command}`,
		Aliases = options.UndoAliases,
		Category = "Fun",
		Description = `Takes {noun}s away.`,
		Unattended = true,
		Args = { { Name = "players", Type = "players", Default = "me" } },
		Undo = { "PowerTools" },
		Run = function(context: Context, players: { Player })
			local taken: { Player } = {}
			for _, player in players do
				if options.Take(player) then
					table.insert(taken, player)
				end
			end
			if #taken == 0 then
				context:Nothing(`There is no {noun} to take from {Format.Players(players)}.`)
			end
			return `Took the {noun} from {Format.Players(taken)}.`
		end,
	}
	return give, take
end

return ToolCommands
