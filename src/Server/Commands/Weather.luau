--!strict
--[[
	Weather for everyone, until clearweather.

	Each device draws the weather around its own camera, so it costs the same with any number of
	players and stays out of buildings. Client/Effects/Weather decides what it looks like. It only adds to the
	picture and changes nothing in Lighting, so it goes together with the time, fog and light that
	other commands set, and restorelighting leaves it alone.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Registry = require(Server.Registry)

type Context = Registry.Context

local EFFECT = "Weather"

--- One of those in Client/Effects/Weather/Kinds.luau, or nil without weather.
local current: string? = nil

local function show(player: Player, kind: string)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, { Kind = kind }, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

--- A command that changes the weather.
local function change(name: string, kind: string, description: string, reply: string): Registry.Definition
	return {
		Name = name,
		Category = "World",
		Description = description,
		Run = function(context: Context)
			if current == kind then
				context:Fail(
					`There is {if name == "storm" then "a storm" else name} already. Use clearweather to end it.`
				)
			end
			current = kind
			for _, player in Players:GetPlayers() do
				show(player, kind)
			end
			return reply
		end,
	}
end

return {
	change("rain", "Rain", "Makes it rain for everyone, until clearweather.", "It is raining."),
	change("snow", "Snow", "Makes it snow for everyone, until clearweather.", "It is snowing."),
	change(
		"storm",
		"Storm",
		"Brings heavy rain with wind and a distant glow, until clearweather.",
		"A storm has come up."
	),
	{
		Name = "clearweather",
		Category = "World",
		Description = "Ends rain, snow and storms.",
		Run = function(context: Context)
			if not current then
				context:Fail("There is no rain, snow or storm.")
			end
			current = nil
			for _, player in Players:GetPlayers() do
				Effects.Stop(player, EFFECT)
			end
			return "The weather has cleared up."
		end,
	},
} :: { Registry.Definition }
