--!strict
--[[
	Plays a flood for this player and lets it carry them. The server sends where, when and how high, and does what the water
	does to bots and to the health of people. Everything that is seen follows from the shared clock and a seed, so
	everyone sees the same waves, and whoever joins in the middle sees that moment. It is only drawn around the camera, so the
	size of the map doesn't matter.

		Position    Vector3, on the ground in the middle
		Heading     number, the way that the wave takes, as an angle around Y
		Height      number, studs over the ground
		Seconds     number for which the water is high
		Reach       number, studs from the middle at which the wave begins
		At          number, server time at which it begins to rumble
		Seed        number
		Deadly      boolean, whether it hurts people. The server decides whom
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	Its parts are in Client/Effects/Surge, since a tsunami and an avalanche are made of them as well:

	  Water, Foam         the surface out to the horizon, and what drifts on it
	  Wave, Walls         the front of it, and what it does at houses
	  Debris, After       wreckage in the water, and mud when it is gone
	  Air, Sound, Tiers   light, shaking and being under water; what is heard; how much of it a device draws
	  Show, Stage         what plays it by the clock, for a tsunami and an avalanche as well, and what all parts know
	  Swim                wading, being swept away, swimming and lying there afterwards. Shared/Surge/FloodTumble is how
	                      somebody turns, Carry what moves the character and gives it back, Reel what that looks like
	                      from the inside
	  Breath              the air that is left under water, for whoever can drown
]]

local After = require("@Client/Effects/Surge/After")
local Air = require("@Client/Effects/Surge/Air")
local Debris = require("@Client/Effects/Surge/Debris")
local Foam = require("@Client/Effects/Surge/Foam")
local LightningSky = require("@Client/Effects/Lightning/Sky")
local Look = require("@Client/Effects/Surge/Look")
local Show = require("@Client/Effects/Surge/Show")
local Sound = require("@Client/Effects/Surge/Sound")
local Swim = require("@Client/Effects/Surge/Swim")
local Timeline = require("@Shared/Surge/FloodTimeline")
local Walls = require("@Client/Effects/Surge/Walls")
local Water = require("@Client/Effects/Surge/Water")
local Wave = require("@Client/Effects/Surge/Wave")

return Show({
	Name = "KeystoneFlood",
	Surge = Timeline.surge,
	Look = Look :: any,
	Parts = {
		-- The water ends in the wave, and everything else lies on it.
		function(scope, stage): Show.Update?
			return Wave(scope, stage)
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
