--!strict
--- Bolts of lightning on people, and a staff that calls them. The lightning of a storm is in Weather, and hurts nobody.

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local CharacterActions = require(Server.Services.CharacterActions)
local Characters = require(Server.Characters)
local Format = require(Server.Format)
local Harm = require(Server.Services.Harm)
local LightningTool = require(Server.Services.LightningTool)
local Readings = require(Server.Services.Readings)
local Registry = require(Server.Registry)
local Strikes = require(Server.Services.Strikes)

type Context = Registry.Context

--- The most damage, as for the damage command.
local MOST_DAMAGE = 1e6
--- What a staff does in the middle: half of the usual health.
local STAFF_DAMAGE = "50"
--- Seconds that somebody waits for a bolt at most, before those of the same command.
local LONGEST = 5
--- Studs below somebody's middle in which a bolt goes on to the ground.
local BELOW = 8

--- A bolt on somebody. Without a damage it defeats them.
local function strike(player: Player, parts: Characters.Parts, damage: number?): Strikes.Order
	local ground = Workspace:Raycast(parts.Root.Position, Vector3.new(0, -BELOW, 0), Readings.SolidParams())
	return {
		Position = if ground then ground.Position else parts.Root.Position,
		Normal = if ground then ground.Normal else nil,
		Who = player,
		Land = function()
			-- They may have died, respawned or left, or got a force field since.
			local now = Characters.Get(player)
			if
				damage == 0
				or not now
				or now.Character ~= parts.Character
				or Harm.IsProtected(player, now)
			then
				return
			end
			now.Humanoid.Health = if damage then now.Humanoid.Health - damage else 0
		end,
	}
end

return {
	{
		Name = "smite",
		Category = "Fun",
		Description = "Strikes players down with lightning. Nobody next to them is harmed.",
		Args = {
			{ Name = "players", Type = "players" },
			{
				Name = "damage",
				Type = "number",
				Description = "Health it takes. Defeats them if left out, 0 is only a show",
				Optional = true,
				Min = 0,
				Max = MOST_DAMAGE,
			},
		},
		Run = function(context: Context, players: { Player }, damage: number?)
			local orders: { Strikes.Order } = {}
			local hurt: { Player } = {}
			local protected: { Player } = {}
			if Strikes.GetWait() > LONGEST then
				context:Fail("There is a lot of lightning already. Try again in a moment.", true)
			end
			local names = CharacterActions.Each(context, players, function(player, parts)
				table.insert(orders, strike(player, parts, damage))
				table.insert(if Harm.IsProtected(player, parts) then protected else hurt, player)
			end)
			Strikes.Call(orders, LONGEST)
			if #protected > 0 and damage ~= 0 then
				context:Reply(
					`{Format.Players(protected)} can't be hurt, because of god mode or a force field.`,
					"warning"
				)
			end
			if damage == 0 or #hurt == 0 then
				return `Struck {names} with lightning that harms nobody.`
			end
			return if damage
				then `Struck {Format.Players(hurt)} with lightning for {Format.Number(damage)} health.`
				else `Struck down {Format.Players(hurt)} with lightning.`
		end,
	},
	{
		Name = LightningTool.COMMAND,
		Aliases = { "zeus" },
		Category = "Fun",
		Description = "Gives players a staff that calls lightning to where they click.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
			{
				Name = "damage",
				Type = "number",
				Description = "Health it takes where it strikes, less around it. 0 is only a show",
				Default = STAFF_DAMAGE,
				Min = 0,
				Max = MOST_DAMAGE,
			},
		},
		Run = function(context: Context, players: { Player }, damage: number)
			local given: { Player } = {}
			for _, player in players do
				if LightningTool.Give(player, context.Executor, damage) then
					table.insert(given, player)
				end
			end
			if #given == 0 then
				context:Fail("The lightning staff could not be given. The players may still be loading.")
			end
			local missed = #players - #given
			local sentence =
				`Gave {Format.Players(given)} a lightning staff. Hold it and click or tap where lightning should strike.`
			local harm = if damage == 0 then "It harms nobody." else "It hurts people who rank below you."
			return `{sentence} {harm}{if missed > 0
				then ` {Format.Count(missed, "player")} could not get it.`
				else ""}`
		end,
	},
	{
		Name = `un{LightningTool.COMMAND}`,
		Aliases = { "unzeus" },
		Category = "Fun",
		Description = "Takes lightning staffs away.",
		Args = {
			{ Name = "players", Type = "players", Default = "me" },
		},
		Run = function(context: Context, players: { Player })
			local taken: { Player } = {}
			for _, player in players do
				if LightningTool.Take(player) then
					table.insert(taken, player)
				end
			end
			if #taken == 0 then
				context:Fail(`There is no lightning staff to take from {Format.Players(players)}.`)
			end
			return `Took the lightning staff from {Format.Players(taken)}.`
		end,
	},
} :: { Registry.Definition }
