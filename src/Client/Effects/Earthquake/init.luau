--!strict
--[[
	Plays an earthquake for this player. The server sends where, when and how strong, and does what happens to people and to
	loose things. What is seen follows from the shared clock and a seed, so everyone is shaken by the same jolts, each when
	it gets to them, and whoever joins in the middle sees that moment with the cracks that are there already.

		Position    Vector3, on the ground in the middle
		At          number, server time at which it begins
		Strength    1 to 9
		Heading     number, the angle at which the large crack runs through the middle
		Seed        number
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	  Fissure, Crack      where the ground cracks, and what a crack looks like
	  Dust, Survey        what is knocked out of ground, walls and ceilings; how those are found
	  Rubble              stones that hop, and pieces that break off walls
	  Sky, Sound, Tiers   shaking, haze and lights; what is heard; how much of it a device draws

	Nothing of the map is moved, not even on this device.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Dust = require(script.Dust)
local Fissure = require(script.Fissure)
local Kit = require(Client.Effects.Disaster.Kit)
local LightningSky = require(Client.Effects.Lightning.Sky)
local Motion = require(Client.Theme.Motion)
local Rubble = require(script.Rubble)
local Scope = require(Client.Core.Scope)
local Sky = require(script.Sky)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)
local Vanish = require(Client.Effects.Disaster.Vanish)

local smooth = Timeline.smooth
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6

type Update = (t: number, camera: Camera) -> ()

local function build(scope: Scope.Scope, params: { [string]: any }): (Update, Part)
	local origin: Vector3, seed: number, strength: number = params.Position, params.Seed, params.Strength
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneEarthquake",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(origin),
	})
	local shocks = Timeline.shocks(strength, seed)
	local still, closes = Timeline.times(strength, shocks)
	local drift = Random.new(seed + 3):NextNumber(0, 2 * math.pi)
	local stage: Stage.Stage = {
		Strength = strength,
		Kind = Timeline.KINDS[strength],
		Seed = seed,
		Tier = Tiers.All[params.Tier] or Tiers.pick(),
		Reduced = Motion.Reduced:get(),
		Base = base,
		Origin = origin,
		Heading = params.Heading,
		At = params.At,
		Shocks = shocks,
		Jolts = Timeline.jolts(shocks),
		Still = still,
		Closes = closes,
		Wind = Vector3.new(math.cos(drift), 0, math.sin(drift)) * 3.2,
		Night = 0,
		IsInside = LightningSky.isIndoors(),
		Strain = 1,
		Tremble = 0,
		Roll = 0,
		Left = 1,
	}
	local function lookAtSky()
		stage.Night = 1 - smooth(-0.1, 0.3, Lighting:GetSunDirection().Y)
	end
	lookAtSky()

	--- What is heard and felt, which ends first when it is stopped.
	local live = scope:Child()
	local dust = Dust(scope, stage)
	local updates: { Update } = {
		Fissure(scope, stage, dust),
		dust.Update,
		Rubble(scope, stage, dust),
		Sky(scope, live, stage),
		Sound(live, stage, dust),
	}
	local vanish = Vanish(base)
	base.Parent = Workspace

	local frame, measured, frames, kept = 0, 0, 0, 1
	local last = os.clock()
	return function(t: number, camera: Camera)
		frame += 1
		if frame % 30 == 1 then
			lookAtSky()
			stage.Strain = kept * if Kit.isCrowded(base) then BESIDE else 1
		end
		if frame % 10 == 5 then
			stage.IsInside = LightningSky.isIndoors()
		end
		local now = os.clock()
		-- A device that turns out to be too slow gets less of it, once.
		if frame > 10 and kept == 1 then
			measured += now - last
			frames += 1
			if measured > MEASURE then
				if measured / frames > SLOW_FRAME then
					kept = STRAINED
				end
				measured, frames = 0, 0
			end
		end
		last = now
		local ends: number? = params.Ends
		stage.Left = if ends then 1 - smooth(0, Timeline.STOP, stage.At + t - ends) else 1
		if stage.Left < 1 then
			live:Destroy()
		end
		local away = ((camera.CFrame.Position - origin) * Kit.LEVEL).Magnitude
		stage.Tremble, stage.Roll = Timeline.shaking(stage.Kind, shocks, t, away)
		for _, update in updates do
			update(t, camera)
		end
		if stage.Left < 1 then
			vanish(stage.Left)
		end
	end,
		base
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local _, _, over = Timeline.times(params.Strength, Timeline.shocks(params.Strength, params.Seed))
	local update: Update? = nil
	local base: Part? = nil
	-- Built in the first frame. Someone who has just joined can be told twice to start it.
	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		local now = Workspace:GetServerTimeNow()
		local t = now - params.At
		local isStopped = params.Ends and now > params.Ends + Timeline.STOP
		-- The game may have emptied the Workspace, for a new map for example.
		if t > over or isStopped or (base and base.Parent ~= Workspace) then
			scope:Destroy()
		elseif camera then
			local run = update
			if not run then
				run, base = build(scope, params)
				update = run
			end
			(run :: Update)(t, camera)
		end
	end)
	return function()
		scope:Destroy()
	end, function(data: any)
		params.Ends = data.Ends
	end
end
