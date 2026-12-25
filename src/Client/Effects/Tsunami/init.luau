--!strict
--[[
	Plays a tsunami for this player and lets it carry them. The server sends from where, when and how strong, and does what it
	costs. This draws it by the shared clock, so everyone sees the same wave at the same place:

	  Drawback   the sea that draws back, and the line on the horizon
	  Herald     the siren
	  Wall       the wave until it breaks: a hollow wall with a white lip, and spray that the wind tears off it
	  Wave       what is left of it on land: white water that tumbles through the streets

	Everything else is the same water as in a flood, from Effects/Flood in other colors, with the same swimming and the same
	breath: the surface, foam, walls that it splits at, wreckage, mud, light, sound, and what it does to this player.

	Shared/TsunamiTimeline says what is where when, for the server as well.
]]

local Client = script.Parent.Parent
local Flood = Client.Effects.Flood
local After = require(Flood.After)
local Air = require(Flood.Air)
local Debris = require(Flood.Debris)
local Drawback = require(script.Drawback)
local Foam = require(Flood.Foam)
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local Herald = require(script.Herald)
local LightningSky = require(Client.Effects.Lightning.Sky)
local Look = require(script.Look)
local Show = require(Flood.Show)
local Sound = require(Flood.Sound)
local Swim = require(Flood.Swim)
local Timeline = require(Client.Parent.Shared.TsunamiTimeline)
local Wall = require(script.Wall)
local Walls = require(Flood.Walls)
local Water = require(Flood.Water)
local Wave = require(Flood.Wave)

--- Studs before and after the place where it breaks between which white water takes over from the wall.
local TAKES = { From = -26, To = 34 }
--- What the white water is made for, as a part of the way from its height in the middle to that of the wall.
local MADE = 0.2

return Show({
	Name = "KeystoneTsunami",
	Surge = Timeline.surge,
	Look = Look,
	Parts = {
		Drawback,
		Herald,
		Wall,
		-- The water ends in the wave, and everything else lies on it.
		function(scope, stage, params): Show.Update?
			local run = Timeline.run(params :: any)
			local low = stage.Surge.At(0, 0).Crest :: number
			return Wave(scope, stage, {
				Crest = low + MADE * (stage.Surge.Crest - low),
				Share = function(t)
					return FloodTimeline.smooth(TAKES.From, TAKES.To, run.At(t) - Timeline.BREAKS)
				end,
				-- It is there at the same time as the wall, so weak devices get less of each.
				Rate = if stage.Tier.Name == "low" then 0.6 else 1,
			})
		end,
		Water,
		Foam,
		Walls,
		Debris,
		After,
		Air,
		function(scope, stage): Show.Update?
			return Sound(scope, stage, LightningSky.isIndoors)
		end,
		function(scope, stage): Show.Update?
			Swim(scope, stage)
			return nil
		end,
	},
})
