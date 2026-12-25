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

	  Water, Foam         the surface out to the horizon, and what drifts on it
	  Wave, Walls         the front of it, and what it does at houses
	  Debris, After       wreckage in the water, and mud when it is gone
	  Air, Sound, Tiers   light, shaking and being under water; what is heard; how much of it a device draws
	  Swim                wading, being swept away, swimming and lying there afterwards. Shared/FloodTumble is how somebody turns,
	                      Carry what moves the character and gives it back, Reel what that looks like from the inside
	  Breath              the air that is left under water, for whoever can drown
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local After = require(script.After)
local Air = require(script.Air)
local Debris = require(script.Debris)
local Foam = require(script.Foam)
local Kit = require(Client.Effects.Disaster.Kit)
local LightningSky = require(Client.Effects.Lightning.Sky)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Swim = require(script.Swim)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.FloodTimeline)
local Vanish = require(Client.Effects.Disaster.Vanish)
local Walls = require(script.Walls)
local Water = require(script.Water)
local Wave = require(script.Wave)

local smooth = Timeline.smooth
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6
--- How high waves are for whoever asked for less motion.
local CALM = 0.35
--- Studs under the ground that the water sinks when somebody stops it.
local SINKS = 2
--- Studs to the side that the camera moves before the long strips follow.
local GRID = 64
--- Studs from the camera at which no waves are drawn any more.
local FAR = 260
--- What is left of it when its pieces begin to fade.
local LATE = 0.3

type Update = (camera: Camera, dt: number) -> ()

local function build(scope: Scope.Scope, params: { [string]: any }, began: number): (Update, Part)
	local flood: Timeline.Flood = {
		Position = params.Position,
		Heading = params.Heading,
		Height = params.Height,
		Seconds = params.Seconds,
		Reach = params.Reach,
		Seed = params.Seed,
	}
	local frame = Timeline.frame(flood)
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneFlood",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = frame,
	})
	local swells = Timeline.swells(flood)
	local speed = Timeline.speed(flood)
	local stage: Stage.Stage
	local function levelOf(since: number): number
		return (Timeline.level(flood, since, stage.T) + SINKS) * stage.Left - SINKS
	end
	stage = (
		{
			Flood = flood,
			Tier = Tiers.All[params.Tier] or Tiers.pick(),
			Deadly = params.Deadly == true,
			Reduced = Motion.Reduced:get(),
			Base = base,
			Pieces = {},
			Frame = frame,
			T = began,
			Eye = Vector3.zero,
			Since = -1,
			Under = 0,
			Level = 0,
			Current = 0,
			Drift = 0,
			Night = 0,
			Strain = 1,
			Left = 1,
			LevelOf = levelOf,
			CurrentAt = function(x: number, z: number): number
				return Timeline.current(flood, Timeline.since(flood, x, z, stage.T), stage.T)
			end,
			StreamAt = function(x: number, z: number): number
				local t = stage.T
				return Timeline.stream(flood, Timeline.since(flood, x, z, t), t) * stage.Left
			end,
			Surface = function(x: number, z: number, count: number): (number, number, number, number)
				local t = stage.T
				local since = Timeline.since(flood, x, z, t)
				if since < 0 then
					return Stage.DRY, 0, 0, since
				end
				-- It joins the wave in front without a step.
				local level = levelOf(since) - 1.5 * (1 - smooth(0.2, 1, since))
				local rough = Timeline.rough(flood, since, t)
					* smooth(-1, 5, level)
					* smooth(0, 1.8, since)
					* (if stage.Reduced then CALM else 1)
				local y, dx, dz = Timeline.wave(swells, x, z, t, count)
				return level + rough * y, rough * dx, rough * dz, since
			end,
			Front = 0,
			Middle = 0,
			Columns = {},
			Height = function(x: number): (number, number)
				local t = stage.T
				local since = math.max(math.min((stage.Front - x) / speed, t - Timeline.WARN), 0)
				local level = (levelOf(since) + SINKS) * Timeline.grown(t) - SINKS
				-- Right behind the wave it is flat, further out as well, so that slabs can go on from there.
				local rough = Timeline.rough(flood, since, t)
					* smooth(-1, 5, level)
					* smooth(0.9, 2.8, since)
					* (1 - smooth(0.6 * FAR, FAR, math.abs(x - stage.Eye.X)))
					* (if stage.Reduced then CALM else 1)
				return level + rough * Timeline.wave(swells, x, stage.Eye.Z, t, 3), level
			end,
			Drawn = function(_: number, _: number): (number, number, number)
				return Stage.DRY, 0, -1
			end,
		} :: any
	) :: Stage.Stage
	local function look(camera: Camera, dt: number)
		local t = Workspace:GetServerTimeNow() - params.At
		local ends: number? = params.Ends
		stage.T = t
		stage.Left = if ends then 1 - smooth(0, Timeline.STOP, params.At + t - ends) else 1
		local eye = frame:PointToObjectSpace(camera.CFrame.Position)
		stage.Eye = eye
		stage.Front = Timeline.front(flood, eye.Z, t)
		stage.Middle = math.round(eye.Z / GRID) * GRID
		local since = Timeline.since(flood, eye.X, eye.Z, t)
		stage.Since = since
		local surface = if since < 0 then Stage.DRY else (stage.Height(eye.X))
		stage.Current = Timeline.current(flood, since, t)
		stage.Level = if since < 0 then Stage.DRY else levelOf(since)
		-- Under the ground of a map with several floors it is not in the water, but in a cellar full of it.
		stage.Under = if eye.Y < surface then surface - eye.Y else 0
		stage.Drift += stage.Current * dt
	end
	local function lookAtSky()
		stage.Night = 1 - smooth(-0.1, 0.3, Lighting:GetSunDirection().Y)
	end
	look(Workspace.CurrentCamera :: Camera, 0)
	lookAtSky()

	local updates: { Update } = {
		-- The water ends in the wave, and everything else lies on it.
		Wave(scope, stage),
		Water(scope, stage),
		Foam(scope, stage),
		Walls(scope, stage),
		Debris(scope, stage),
		After(scope, stage),
		Air(scope, stage),
		Sound(scope, stage, LightningSky.isIndoors),
	}
	Swim(scope, stage)
	base.Parent = Workspace

	local vanish = Vanish(base)
	local frames, measured, count, kept = 0, 0, 0, 1
	local last = os.clock()
	return function(camera, dt)
		frames += 1
		if frames % 30 == 1 then
			lookAtSky()
			stage.Strain = kept * if Kit.isCrowded(base) then BESIDE else 1
		end
		stage.Reduced = stage.Reduced or Motion.Reduced:get()
		local now = os.clock()
		-- A device that turns out to be too slow gets less of it, once.
		if frames > 10 and kept == 1 then
			measured += now - last
			count += 1
			if measured > MEASURE then
				if measured / count > SLOW_FRAME then
					kept = STRAINED
				end
				measured, count = 0, 0
			end
		end
		last = now
		look(camera, dt)
		for _, update in updates do
			update(camera, dt)
		end
		if stage.Left < 1 then
			vanish(stage.Left)
			local clear = 1 - smooth(0, LATE, stage.Left)
			for _, piece in stage.Pieces do
				piece.Transparency = clear
			end
		end
	end,
		base
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local _, _, _, over = Timeline.times(params :: any)
	local update: Update? = nil
	local base: Part? = nil
	-- Built in the first frame. Someone who has just joined can be told twice to start it.
	scope:Connect(RunService.PreRender, function(dt: number)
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
			(run :: Update)(camera, dt)
		end
	end)
	return function()
		scope:Destroy()
	end, function(data: any)
		params.Ends = data.Ends
	end
end
