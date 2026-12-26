--!strict
--[[
	What a sandstorm does to people: whoever walks against the wind is slower, and whoever walks with it is faster. Nobody is
	lifted, moved while they stand still, or hurt.

	It is an effect with the name "Gale", see Services/Gust. Left alone are people who sit, are anchored or in the air, whom
	something else of Keystone's moves or holds, and those behind a wall. Whoever has a wall next to them and a roof doesn't feel
	anything.
]]

local Players = game:GetService("Players")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Gust = require(script.Parent.Gust)
local Lift = require(script.Parent.Lift)
local Readings = require(script.Parent.Readings)
local Timeline = require(Server.Parent.Shared.SandstormTimeline)

local Sand = {}

--- Seconds between two looks.
Sand.TICK = 0.25

local EFFECT = "Gale"
--- Other winds and pulls, which are stronger, and what lets somebody go where the wind can't.
local OTHERS = { "Wind", "Whirl", "Tide", "Blast", "Devour", "Noclip", "Stagger", "Float" }
--- The wind is felt from this thickness of the dust on.
local LEAST = 0.15
--- What gets through a wall without a roof, or a roof without a wall.
local BEHIND_WALL, UNDER_ROOF = 0, 0.6
--- Studs over the ground up to which somebody stands or jumps.
local NEAR_GROUND = 14

--- The wind of each strength, as something that blows.
local gales: { Gust.Kind } = {}
for strength, kind in Timeline.KINDS do
	gales[strength] = {
		Effect = EFFECT,
		Name = Disguise.Get("KeystoneGale"),
		Allows = function(walkSpeed: number): Effects.Allows
			return { Limits = { Speed = kind.Push + Gust.WALKING * walkSpeed + 6 }, Tail = 2 }
		end,
	}
end

local function isLeftAlone(player: Player, parts: Characters.Parts): boolean
	if parts.Humanoid.SeatPart or parts.Root.Anchored or not Lift.IsFree(player) then
		return true
	end
	for _, name in OTHERS do
		if Effects.Has(player, name) then
			return true
		end
	end
	local height = Readings.HeightOverGround(parts, Readings.SolidParams())
	return height == nil or height > NEAR_GROUND
end

--- How much of the wind gets to a place, from 0 to 1.
function Sand.Exposed(place: Vector3, heading: Vector3): number
	local hasWall, hasRoof = Gust.Shelter(place, -heading, 0)
	return if hasWall then BEHIND_WALL elseif hasRoof then UNDER_ROOF else 1
end

--- Looks at everyone, so many seconds after it was called. Left is what is left of it once somebody has stopped it.
function Sand.Look(storm: Timeline.Storm, t: number, left: number)
	local kind = Timeline.KINDS[storm.Strength]
	local gust = Timeline.gust(storm.Seed, t)
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		local density = if parts then Timeline.density(storm, parts.Root.Position, t) * left else 0
		local amount = 0
		if parts and density > LEAST and not isLeftAlone(player, parts) then
			amount = density * gust * Sand.Exposed(parts.Root.Position, storm.Heading)
		end
		if parts and amount > 0 then
			Gust.Blow(player, parts, gales[storm.Strength], storm.Heading * kind.Push * amount)
		else
			Effects.Stop(player, EFFECT)
		end
	end
end

--- Nobody feels the wind any more.
function Sand.Calm()
	for _, player in Players:GetPlayers() do
		Effects.Stop(player, EFFECT)
	end
end

return Sand
