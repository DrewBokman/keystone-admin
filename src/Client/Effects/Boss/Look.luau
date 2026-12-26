--!strict
--[[
	Colors of a boss fight in the world. Nothing else in this folder names one, and what is on the screen has those of the theme.

	Whatever is about to hit has WARN, and nothing else does. What people should hit has WEAK, which is far from it for everybody,
	also for those who don't see red or green.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)

local rgb = Color3.fromRGB

local Look = {}

--- A mark on the ground, when it is about to hit, and in the moment that it does.
Look.WARN, Look.SOON, Look.NOW = rgb(255, 96, 40), rgb(255, 40, 32), rgb(255, 236, 200)
--- Its eyes and the cracks in it by phase, and its beam.
Look.EYES = { rgb(255, 92, 40), rgb(255, 48, 40), rgb(255, 36, 72) }
Look.BEAM, Look.BEAM_CORE = rgb(255, 60, 40), rgb(255, 230, 200)
--- A spot that it doesn't like to be hit at.
Look.WEAK, Look.WEAK_CORE = rgb(64, 224, 255), rgb(224, 252, 255)
--- The light that breaks out of it in the end.
Look.LIGHT = rgb(255, 238, 196)
--- What rises from it, by phase, and its shadow before it lands.
Look.AURA = { rgb(38, 28, 46), rgb(52, 24, 34), rgb(74, 20, 26) }
Look.SHADOW = rgb(10, 8, 14)
--- Dust, and what it tends to be like whatever the ground is.
Look.DUST, Look.EARTH = rgb(206, 194, 170), rgb(124, 98, 72)
--- A ring in the ground, and the air that its voice moves.
Look.RING, Look.VOICE = rgb(255, 170, 90), rgb(240, 232, 226)
--- Shots of the blaster.
Look.SHOT, Look.SHOT_CORE = rgb(80, 214, 255), rgb(232, 250, 255)
--- What it bursts to.
Look.CONFETTI = {
	rgb(235, 95, 95),
	rgb(245, 200, 80),
	rgb(100, 200, 120),
	rgb(90, 160, 240),
	rgb(190, 120, 230),
	rgb(255, 255, 255),
}
Look.EMBERS = Kit.EMBERS
--- What the picture is tinted with: nothing, while it comes, and in the last phase.
Look.WHITE, Look.GLOOM, Look.RAGE = Color3.new(1, 1, 1), rgb(222, 212, 236), rgb(255, 224, 214)

return Look
