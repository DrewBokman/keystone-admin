--!strict
--[[
	Plays a volcano for this player. The server sends where, when, how strong, and where its bombs land, holds up whoever
	stands on it, and does what lava does to people. What is seen follows from the shared clock and a seed, so everyone sees
	the same, and whoever joins in the middle sees that moment.

		Position    Vector3, on the ground in the middle
		At          number, server time at which the ground begins to shake
		Strength    1 to 3
		Seed        number
		Bombs       list of { At, Seconds, Place, Size, Seed }, in the order in which they land
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	  Cracks, Cone         the ground that opens, and the mountain that comes out of it
	  Lava, Fountain       streams and the lake in the crater; what is thrown out
	  Column, Storm        dust, steam and ash; lightning in it
	  Sky, Sound, Tiers    light, flakes and shaking; what is heard; how much of it a device draws

	There is no shimmer of hot air: Roblox has nothing that bends the picture, and what imitates it looks like glass.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Column = require(script.Column)
local Cone = require(script.Cone)
local Cracks = require(script.Cracks)
local Fountain = require(script.Fountain)
local Kit = require(Client.Effects.Disaster.Kit)
local Lava = require(script.Lava)
local LightningSky = require(Client.Effects.Lightning.Sky)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Parent.Shared.VolcanoShape)
local Sky = require(script.Sky)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Storm = require(script.Storm)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.VolcanoTimeline)

local smooth = Timeline.smooth
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6
--- Seconds between the moments for which it is worked out beforehand how strongly it erupts.
local STEP = 0.1

type Update = (t: number, camera: Camera) -> ()

--- How strongly it erupts at any time, from a table, since every puff asks for it.
local function newPower(kind: Timeline.Kind, seed: number, bursts: { Timeline.Burst }): (t: number) -> number
	local powers: { number } = {}
	local _, sink = Timeline.times(kind)
	for index = 0, math.ceil(sink / STEP) do
		powers[index + 1] = Timeline.power(kind, seed, bursts, index * STEP)
	end
	return function(t)
		return powers[math.round(t / STEP) + 1] or 0
	end
end

local function build(scope: Scope.Scope, params: { [string]: any }, began: number): (Update, Part)
	local origin: Vector3, seed: number = params.Position, params.Seed
	local kind = Timeline.KINDS[params.Strength]
	local tier = Tiers.All[params.Tier] or Tiers.pick()
	local function holder(name: string, parent: Instance?): Part
		return Kit.part(scope, "Part", {
			Name = name,
			Transparency = 1,
			Size = Vector3.one,
			CFrame = CFrame.new(origin),
			Parent = parent,
		})
	end
	local base = holder("KeystoneVolcano")
	local random = Random.new(seed + 57)
	local heading = random:NextNumber(0, 2 * math.pi)
	local bursts = Timeline.bursts(kind, seed)
	local stage: Stage.Stage = {
		Strength = params.Strength,
		Kind = kind,
		Seed = seed,
		Tier = tier,
		Reduced = Motion.Reduced:get(),
		Base = base,
		Mount = holder("Mount", base),
		Origin = origin,
		At = params.At,
		Shape = Shape.new(kind, seed, { Sectors = tier.Sectors, Rings = tier.Rings }),
		Streams = Timeline.streams(kind, seed),
		Bursts = bursts,
		PowerAt = newPower(kind, seed, bursts),
		Wind = Vector3.new(math.cos(heading), 0, math.sin(heading)),
		Soil = (Kit.ground(origin, Vector3.yAxis)),
		Night = 0,
		Strain = 1,
		Sunk = 0,
		Risen = 0,
		Power = 0,
		Left = 1,
	}
	local function look(t: number)
		local ends: number? = params.Ends
		stage.Left = if ends then 1 - smooth(0, Timeline.STOP, stage.At + t - ends) else 1
		stage.Risen = Timeline.risen(kind, t) * stage.Left
		stage.Sunk = Timeline.sunk(kind, stage.Risen)
		stage.Power = stage.PowerAt(t) * stage.Left
	end
	local function lookAtSky()
		stage.Night = 1 - smooth(-0.1, 0.3, Lighting:GetSunDirection().Y)
	end
	look(began)
	lookAtSky()

	local cone = Cone(scope, stage)
	local updates: { Update } = {
		Lava(scope, stage, cone),
		Column(stage),
		Fountain(scope, stage, params.Bombs),
		Storm(scope, stage, LightningSky.isIndoors),
		Sky(scope, stage, LightningSky.isIndoors),
		Sound(scope, stage, params.Bombs, began, LightningSky.isIndoors),
	}
	if began < Timeline.GROWN then
		table.insert(updates, Cracks(scope, stage))
	end
	base.Parent = Workspace

	local frame, measured, frames, kept = 0, 0, 0, 1
	local last = os.clock()
	return function(t: number, camera: Camera)
		frame += 1
		if frame % 30 == 1 then
			lookAtSky()
			stage.Strain = kept * if Kit.isCrowded(base) then BESIDE else 1
		end
		stage.Reduced = stage.Reduced or Motion.Reduced:get()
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
		look(t)
		cone.Update()
		for _, update in updates do
			update(t, camera)
		end
	end,
		base
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local _, _, over = Timeline.times(Timeline.KINDS[params.Strength])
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
				run, base = build(scope, params, t)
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
