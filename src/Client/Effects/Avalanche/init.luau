--!strict
--[[
	Plays an avalanche for this player and lets it carry and bury them. The server sends where it runs, how strong it is and how
	high the ground is there, and does what it costs. This draws it by the shared clock, so everyone sees the same one:

	  Blocks   the crack and the slab at the top of a slope, and blocks of snow that tumble along
	  Cloud    the powder that boils over it
	  Wave     the dense snow at its front, which is drawn like the wave of a flood
	  Field    the snow itself, while it runs, while it lies there, and until it has melted
	  Air      the blast of air ahead of it, the white, and what is felt
	  Sound    what is heard

	What it does to this player is what a flood does, from Effects/Flood/Swim, with Buried for when it has stopped.
	Shared/AvalancheTimeline says what is where when, for the server as well.
]]

local Client = script.Parent.Parent
local Flood = Client.Effects.Flood
local Air = require(script.Air)
local Blocks = require(script.Blocks)
local Cloud = require(script.Cloud)
local Field = require(script.Field)
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local LightningSky = require(Client.Effects.Lightning.Sky)
local Look = require(script.Look)
local Show = require(Flood.Show)
local Sound = require(script.Sound)
local Swim = require(Flood.Swim)
local Timeline = require(Client.Parent.Shared.AvalancheTimeline)
local Wave = require(Flood.Wave)

return Show({
	Name = "KeystoneAvalanche",
	Surge = Timeline.surge,
	Look = Look,
	Parts = {
		function(scope, stage, params): Show.Update?
			return Blocks(scope, stage, Timeline.run(params :: any), params.IsSlope == true)
		end,
		function(scope, stage, params): Show.Update?
			local run = Timeline.run(params :: any)
			return Wave(scope, stage, {
				-- It sinks into the snow behind it when that stops.
				Share = function(t)
					return FloodTimeline.smooth(1, 14, run.Speed(t))
				end,
				Rate = 0.7,
				IsLoose = true,
			})
		end,
		function(scope, stage, params): Show.Update?
			return Cloud(scope, stage, Timeline.run(params :: any))
		end,
		function(scope, stage, params): Show.Update?
			return Field(scope, stage, Timeline.run(params :: any))
		end,
		function(scope, stage, params): Show.Update?
			return Air(scope, stage, Timeline.run(params :: any))
		end,
		function(scope, stage, params): Show.Update?
			return Sound(
				scope,
				stage,
				Timeline.run(params :: any),
				params.IsSlope == true,
				LightningSky.isIndoors
			)
		end,
		function(scope, stage): Show.Update?
			Swim(scope, stage)
			return nil
		end,
	},
})
