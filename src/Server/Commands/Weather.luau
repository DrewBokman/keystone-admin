--!strict
--[[
	Weather for everyone, until clearweather.

	Each device draws the weather around its own camera, so it costs the same with any number of
	players and stays out of buildings. What it looks like is decided here. It only adds to the
	picture and changes nothing in Lighting, so it goes together with the time, fog and light that
	other commands set, and restorelighting leaves it alone.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Effects = require(Server.Effects)
local Registry = require(Server.Registry)

type Context = Registry.Context

--- How Client/Effects/Weather.luau draws it.
type Weather = {
	Color: ColorSequence,
	Transparency: number,
	--- Drops or flakes per second. Devices can lower it.
	Rate: number,
	--- Studs per second, and seconds until they are gone.
	Speed: number,
	Lifetime: number,
	--- In studs, and how much longer than wide they are.
	Size: number,
	Stretch: number,
	--- How far they stray from the way down, and how far that is tilted by wind, in degrees.
	Spread: number,
	Wind: number,
	--- Added to brightness and saturation.
	Brightness: number,
	Saturation: number,
	--- Lightning far away: how much brighter it gets, slowly, and the seconds between.
	Glow: number?,
	GlowPause: NumberRange?,
}

local EFFECT = "Weather"

local RAIN: Weather = {
	Color = ColorSequence.new(Color3.fromRGB(190, 205, 225)),
	Transparency = 0.45,
	Rate = 220,
	Speed = 65,
	Lifetime = 0.8,
	Size = 0.35,
	Stretch = 2.5,
	Spread = 2,
	Wind = 4,
	Brightness = -0.04,
	Saturation = -0.15,
}

local SNOW: Weather = {
	Color = ColorSequence.new(Color3.fromRGB(250, 252, 255)),
	Transparency = 0.1,
	Rate = 70,
	Speed = 8,
	Lifetime = 5,
	Size = 0.3,
	Stretch = 0,
	Spread = 20,
	Wind = 8,
	Brightness = 0,
	Saturation = -0.1,
}

local STORM: Weather = {
	Color = RAIN.Color,
	Transparency = 0.4,
	Rate = 350,
	Speed = 85,
	Lifetime = 0.7,
	Size = 0.4,
	Stretch = 3,
	Spread = 3,
	Wind = 22,
	Brightness = -0.09,
	Saturation = -0.3,
	Glow = 0.07,
	GlowPause = NumberRange.new(9, 20),
}

local current: Weather? = nil

local function show(player: Player, weather: Weather)
	-- Without an attribute, since it is nothing that a player has.
	Effects.StartOnClient(player, EFFECT, weather :: any, true)
end

Players.PlayerAdded:Connect(function(player)
	if current then
		show(player, current)
	end
end)

--- A command that changes the weather.
local function change(name: string, weather: Weather, description: string, reply: string): Registry.Definition
	return {
		Name = name,
		Category = "World",
		Description = description,
		Run = function(context: Context)
			if current == weather then
				context:Fail(
					`There is {if name == "storm" then "a storm" else name} already. Use clearweather to end it.`
				)
			end
			current = weather
			for _, player in Players:GetPlayers() do
				show(player, weather)
			end
			return reply
		end,
	}
end

return {
	change("rain", RAIN, "Makes it rain for everyone, until clearweather.", "It is raining."),
	change("snow", SNOW, "Makes it snow for everyone, until clearweather.", "It is snowing."),
	change(
		"storm",
		STORM,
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
