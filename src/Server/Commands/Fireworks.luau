--!strict
--- A show of fireworks for everyone in the server. See Services/Fireworks.

local Lighting = game:GetService("Lighting")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Fireworks = require(Server.Services.Fireworks)
local Registry = require(Server.Registry)
local Show = require(Server.Parent.Shared.FireworksShow)
local Viewer = require(Server.Services.Viewer)

type Context = Registry.Context

--- Height of the sun from which on it is day.
local DAWN = 0.08

return Registry.AllowUnattended({
	{
		Name = "fireworks",
		Category = "Fun",
		Description = "Shows fireworks in the sky, for everyone to see.",
		Args = {
			{
				Name = "target",
				Type = "player",
				Description = "In front of whom. Nobody means in front of you",
				Optional = true,
			},
			{
				Name = "length",
				Type = "option",
				Options = Show.LENGTH_NAMES,
				Description = "About 35, 60 or 95 seconds",
				Default = "medium",
			},
			{
				Name = "style",
				Type = "option",
				Options = Show.STYLES,
				Description = "What bursts: a mix, or only one kind",
				Default = "classic",
			},
		},
		Undo = { "Fireworks" },
		Run = function(context: Context, target: Player?, length: string, style: string)
			if Fireworks.IsOn() then
				context:Fail(
					"There are fireworks already. Wait until they are over, or use stopfireworks.",
					true
				)
			end
			local viewer = target or Viewer.Of(context.Executor)
			local isOther = viewer ~= context.Executor
			-- They would show everybody where to look. Only those who may find them get this far, since a target has to
			-- be below the role of whoever runs this.
			if isOther and Effects.Has(viewer, "Invisible") then
				context:Fail(`{viewer.DisplayName} is invisible.`, true)
			end
			local parts = Characters.Get(viewer)
			if not parts then
				context:Fail(Viewer.Missing(context.Executor, viewer), true)
			end
			local seconds = Fireworks.Start(parts :: Characters.Parts, length, style)
			local answer = `Fireworks start in front of {if isOther then viewer.DisplayName else "you"}.`
			answer ..= ` They last about {math.round(seconds / 5) * 5} seconds.`
			return if Lighting:GetSunDirection().Y > DAWN
				then `{answer} They look best at night, which "time 0" makes it.`
				else answer
		end,
	},
	{
		Name = "stopfireworks",
		Aliases = { "unfireworks" },
		Category = "Fun",
		Description = "Ends the fireworks, which fade within a moment.",
		Undo = { Never = "A show that was ended can't go on." },
		Run = function(context: Context)
			if not Fireworks.IsOn() then
				context:Nothing("There are no fireworks to stop.")
			end
			Fireworks.Stop()
			return "Stopped the fireworks."
		end,
	},
} :: { Registry.Definition })
