--!strict
--[[
	Plays a tornado for this player. The server sends its way, its strength and when it began, and decides what it
	does to people. What is seen follows from the shared clock and a seed, so everyone sees the same, and whoever joins
	in the middle sees that moment.

		Points      { Vector3 }, on the ground: where its foot is, for equal steps of time (Timeline.foot)
		At          number, server time at which the sky begins to darken
		Strength    number, 1 to 5
		Seed        number
		Tier        string?, for tests: "low", "medium" or "high"

	  Timeline (Shared)      what happens when, and where the funnel is, for the server as well
	  Stage                  the state of this frame, and helpers
	  Funnel, Tube, Bands    the funnel: ribbons along it, and streaked arcs that run around it
	  Cloud, Dust, Ring      what it hangs from and what it stirs up, as turning rings of particles
	  Debris                 what flies in it
	  Sky, Sound             darkness and shaking, and what is heard
	  Look, Tiers, Budget    colours and textures; how much a device draws; how much of the screen that may cover
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Bands = require(script.Bands)
local Budget = require(script.Budget)
local Cloud = require(script.Cloud)
local Debris = require(script.Debris)
local Dust = require(script.Dust)
local Funnel = require(script.Funnel)
local Motion = require(Client.Theme.Motion)
local Look = require(script.Look)
local Scope = require(Client.Core.Scope)
local Sky = require(script.Sky)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

--- Average seconds per frame that are too slow, and how long to measure.
local SLOW_FRAME = 1 / 28
local MEASURE_SECONDS = 1.5
--- From this many studs away it is small on the screen, so the lowest tier is enough.
local FAR = 900
--- Frames between looks at the time of day.
local SKY_FRAMES = 30

type Update = (t: number, camera: Camera) -> ()

--- Creates everything and returns what has to run every frame, and the part that holds it.
local function build(
	scope: Scope.Scope,
	params: { [string]: any },
	eye: Vector3,
	began: number
): (Update, Part)
	local origin: Vector3 = params.Points[1]
	local usual = if (eye - origin).Magnitude > FAR then Tiers.All.low else Tiers.pick()
	local base = Stage.part(scope, "KeystoneTornado", { Size = Vector3.one, CFrame = CFrame.new(origin) })
	local stage: Stage.Stage = {
		Kind = Timeline.KINDS[params.Strength],
		Strength = params.Strength,
		Seed = params.Seed,
		Points = params.Points,
		Tier = Tiers.All[params.Tier] or usual,
		Reduced = Motion.Reduced:get(),
		Strained = false,
		Base = base,
		Origin = origin,
		Light = Vector3.zero,
		Night = 0,
		Soil = Look.DIRT,
		IsHazy = true,
		SkyKey = 0,
		Turned = 0,
		Shown = 0,
		Began = began,
		T = 0,
		Foot = Timeline.foot(params.Points, Timeline.KINDS[params.Strength], began),
		Way = Vector3.xAxis,
		Inside = 0,
		Dusty = 0,
		InView = true,
		IsAlone = true,
		Share = 1,
		Wanted = 0,
	}
	Look.readGround(stage)
	Stage.readSky(stage)
	Budget.lookAround(stage)
	local sky = Sky(scope, stage)
	local cloud = Cloud(scope, stage)
	local funnel = Funnel(scope, stage)
	local bands = Bands(scope, stage)
	local dust = Dust(scope, stage)
	local debris = Debris(scope, stage)
	local sound = Sound(scope, stage)
	base.Parent = Workspace

	local frame = 0
	local measured, frames = 0, 0
	local last = os.clock()
	return function(t, camera)
		frame += 1
		if frame % SKY_FRAMES == 0 then
			Look.readGround(stage)
			Stage.readSky(stage)
			Budget.lookAround(stage)
		end
		-- Someone who asks for less motion in the middle of it gets that at once.
		stage.Reduced = stage.Reduced or Motion.Reduced:get()
		-- A device that turns out to be too slow gets less of it, for good.
		local now = os.clock()
		if frame > 10 and not stage.Strained then
			measured += now - last
			frames += 1
			if measured > MEASURE_SECONDS then
				stage.Strained = measured / frames > SLOW_FRAME
				measured, frames = 0, 0
			end
		end
		last = now

		Stage.update(stage, t, camera)
		sky(camera)
		cloud(camera)
		funnel(camera)
		bands(camera)
		dust(camera)
		debris(camera)
		sound()
		Budget.share(stage)
	end,
		base
end

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local _, _, over = Timeline.times(Timeline.KINDS[params.Strength])
	local update: Update? = nil
	local base: Part? = nil
	-- Built in the first frame. Someone who has just joined can be told twice to start it.
	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		-- A clock that isn't quite the server's can be a moment early.
		local t = math.max(Workspace:GetServerTimeNow() - params.At, 0)
		-- The game may have emptied the Workspace, for a new map for example.
		if t > over or (base and base.Parent ~= Workspace) then
			scope:Destroy()
		elseif camera then
			local run = update
			if not run then
				run, base = build(scope, params, camera.CFrame.Position, t)
				update = run
			end
			(run :: Update)(t, camera)
		end
	end)
	return function()
		scope:Destroy()
	end
end
