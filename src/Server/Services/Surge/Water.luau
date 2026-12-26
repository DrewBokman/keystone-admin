--!strict
--[[
	What a flood, a tsunami or an avalanche does to people and to clones and bots, on the side of the server: it finds the ground
	that it stands on, tells bots to run, and lets WaterPeople and WaterCopies do the rest, a small step at a time.

	MOVES PLAYERS. The water is only there on their own devices, where characters are simulated, and those let it carry them,
	see Client/Effects/Surge/Swim. An anti-cheat has to know that whoever is in the water, or jumps out of it, has no
	ground below them and is carried along by the current. Keystone's own is told by WaterPeople.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Characters = require("@Server/Characters")
local Dangers = require("../Dangers")
local Ground = require("../Ground")
local Timeline = require("@Shared/Surge/FloodTimeline")
local WaterCopies = require("./WaterCopies")
local WaterPeople = require("./WaterPeople")
local Waters = require("./Waters")

export type Options = WaterPeople.Options
--- The same for a flood, which is told by what devices get of it.
export type FloodOptions = { Flood: Timeline.Flood, Deadly: boolean, Owner: Player, Level: number }
export type Water = {
	--- Does everything that is due so many seconds after the beginning. Call it every TICK seconds.
	Step: (self: Water, t: number) -> (),
	--- Lets go of everybody. People who still swim come down unharmed and are put back if there is nothing below them.
	Stop: (self: Water) -> (),
}

local Water = {
	--- Seconds between two steps.
	TICK = 0.1,
}

local LEVEL = Vector3.new(1, 0, 1)
--- Rings around the middle in studs, and places on each, where the ground is looked for. Of all heights that are found the
--- water stands on one of the lower ones, so that it doesn't matter who is on a roof.
local RINGS, SIDES, LOW = { 45, 110, 200 }, 8, 0.25
--- Studs behind the wave, and seconds ahead of it, in which bots are in danger. People hear it come as well.
local BEHIND, AHEAD = 900, 4.5

--- Height of the ground that a flood around a place stands on, or nil where there is none.
function Water.FindGround(middle: Vector3): number?
	local heights: { number } = {}
	local function look(place: Vector3)
		local ground = Ground.Find(place)
		if ground then
			table.insert(heights, ground.Y)
		end
	end
	look(middle)
	for _, out in RINGS do
		for side = 1, SIDES do
			local angle = side / SIDES * 2 * math.pi + out
			look(middle + Vector3.new(math.cos(angle), 0, math.sin(angle)) * out)
		end
	end
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if parts then
			look(parts.Root.Position)
		end
	end
	if #heights == 0 then
		return nil
	end
	table.sort(heights)
	return heights[math.max(1, math.floor(#heights * LOW))]
end

--- Studs from a place to whoever is farthest from it.
function Water.Spread(middle: Vector3): number
	local spread = 0
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if parts then
			local away = ((parts.Root.Position - middle) * LEVEL).Magnitude
			-- Not a number is never larger.
			spread = if away > spread then away else spread
		end
	end
	return spread
end

--- For anything that rolls over the map.
function Water.Over(options: Options): Water
	local surge = options.Surge
	local people = WaterPeople.new(options)
	local swarm = WaterCopies.new({ Surge = surge, Deadly = options.Deadly, Level = options.Level })
	local before = 0

	local water: Water = {
		Step = function(_, t)
			local dt = math.clamp(t - before, 0, 1)
			before = t
			if t > surge.Gone + 1 then
				Waters.Remove(surge)
			else
				Waters.Add(surge, Workspace:GetServerTimeNow() - t)
			end
			local comes, wide = surge.Front(0, t), surge.Wide
			if wide then
				-- Those who are beside it are safe, and the others run there. It is as high as the ground is below it.
				if t < surge.Ebb and surge.Speed(t) > 0 then
					local ground = surge.Ground
					local function on(x: number): Vector3
						local along = math.min(x, surge.Ends)
						return surge.Frame * Vector3.new(along, if ground then ground(along, 0) else 0, 0)
					end
					local place = on(comes)
					local way = on(comes + AHEAD * surge.Speed(t)) - place
					Dangers.Note(surge.Name, place, wide, 3 * Water.TICK, way)
				end
			elseif comes < surge.Ends + 120 and (t < surge.Warn or surge.Speed(t) > 0) then
				-- Half of a plane, as far as a ball can be one.
				Dangers.Note(
					surge.Name,
					surge.Frame * Vector3.new(comes - BEHIND, 0, 0),
					BEHIND + AHEAD * surge.Speed(t),
					3 * Water.TICK
				)
			end
			for _, player in Players:GetPlayers() do
				local parts = Characters.Get(player)
				if parts and parts.Humanoid.Health > 0 then
					people.Look(player, parts, t, dt)
				end
			end
			if t > surge.Gone + 1 then
				swarm.Drop()
			elseif t >= surge.Warn then
				swarm.Step(t)
			end
		end,
		Stop = function()
			Dangers.Forget(surge.Name)
			Waters.Remove(surge)
			swarm.Drop()
			for _, player in Players:GetPlayers() do
				local parts = Characters.Get(player)
				if parts then
					people.Drop(player, parts)
				end
			end
		end,
	}
	return water
end

function Water.new(options: FloodOptions): Water
	return Water.Over({
		Surge = Timeline.surge(options.Flood),
		Deadly = options.Deadly,
		Owner = options.Owner,
		Level = options.Level,
	})
end

return Water
