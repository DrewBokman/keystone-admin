--!strict
--[[
	What is heard: gusts that rise with the storm, the roar of the funnel, and close by the sand that flies in it.
	Strong ones shake the ground, sound deeper, and break boards and metal in the distance.

	The recordings are those of the group Tornado in Shared/SoundList, which Config.Sounds can replace.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

--- By strength: times what the list says, 0 for none.
local HOWL = { 0.6, 0.7, 0.8, 0.9, 1 }
local ROAR = { 0.3, 0.45, 0.65, 0.85, 1 }
local RUMBLE = { 0, 0, 0.4, 0.75, 1 }
local GRIT = { 0.6, 0.8, 1, 1, 1 }
--- Strong ones sound deeper.
local SPEEDS = { 1.15, 1.05, 0.95, 0.85, 0.75 }
--- Its pitch sways by this part, slowly.
local SWAY = 0.05
--- How dull it gets far away.
local MUFFLE = 0.85

--- Seconds between two crashes, and from which strength there are any.
local CRASHES = NumberRange.new(2.5, 7)
local CRASHES_FROM = 3
--- The part of its full power that it needs for them.
local CRASHES_POWER = 0.7

type Voice = {
	Loop: Sounds.Loop,
	Volume: number,
	Speed: number,
	--- Whether it belongs to the funnel and not to the whole storm.
	IsNear: boolean,
}

--- Returns what has to be called every frame.
return function(scope: Scope.Scope, stage: Stage.Stage): () -> ()
	local kind, strength = stage.Kind, stage.Strength
	local random = Random.new()
	--- Within this it is as loud as it gets.
	local reach = kind.Dust + 60
	local voices: { Voice } = {}
	local function add(
		name: string,
		volume: number,
		speed: number,
		isNear: boolean,
		near: number?,
		far: number?
	)
		if volume <= 0 then
			return
		end
		local loop = Sounds.Loop(name, {
			Place = stage.Foot,
			Volume = 0,
			Speed = speed,
			Near = near,
			Far = far,
			Fade = 0,
			-- Whoever comes in the middle doesn't hear it from its beginning.
			Since = math.max(0, stage.T),
		})
		scope:Add(loop.Stop)
		table.insert(voices, { Loop = loop, Volume = volume, Speed = speed, IsNear = isNear })
	end
	local speed = SPEEDS[strength]
	add("TornadoHowl", HOWL[strength], speed, false, reach, 10 * reach)
	add("TornadoRoar", ROAR[strength], speed, true, reach, 7 * reach)
	add("TornadoRumble", RUMBLE[strength], speed, true, reach, 4 * reach)
	add("TornadoGrit", GRIT[strength], 1, true, kind.Dust, kind.Dust + 60)
	local hasCrashes = strength >= CRASHES_FROM
	if hasCrashes then
		scope:Add(Sounds.Preload({ "TornadoBoards", "TornadoMetal" }))
	end
	local nextCrash = stage.T + random:NextNumber(CRASHES.Min, CRASHES.Max)

	return function()
		local t = stage.T
		local camera = workspace.CurrentCamera
		local distance = if camera then (camera.CFrame.Position - stage.Foot).Magnitude else 0
		local muffle = MUFFLE * Timeline.smooth(reach, 7 * reach, distance)
		local power, cover = Timeline.power(kind, t), Timeline.cover(kind, t)
		local sway = 1 + SWAY * 2 * math.noise(stage.Seed, t * 0.4)
		for _, voice in voices do
			voice.Loop.Move(stage.Foot)
			voice.Loop.Set({
				Volume = voice.Volume * (if voice.IsNear then power else cover),
				Speed = voice.Speed * sway,
				Muffle = muffle,
			})
		end
		if hasCrashes and t >= nextCrash then
			nextCrash = t + random:NextNumber(CRASHES.Min, CRASHES.Max)
			if power > CRASHES_POWER then
				local angle = random:NextNumber(0, 2 * math.pi)
				local place = stage.Foot + Vector3.new(math.cos(angle), 0.1, math.sin(angle)) * kind.Dust
				Sounds.Play(if random:NextNumber() < 0.6 then "TornadoBoards" else "TornadoMetal", {
					Place = place,
					Travels = true,
					Volume = random:NextNumber(0.5, 1),
					Muffle = muffle,
					Near = 0.4 * reach,
					Far = 4 * reach,
				})
			end
		end
	end
end
