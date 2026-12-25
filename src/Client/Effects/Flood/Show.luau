--!strict
--[[
	Plays something that rolls over the map as one front, for this player, by the shared clock: a flood, a tsunami or an
	avalanche. It keeps what all their parts have to know up to date, see Stage, and calls those in every frame. It draws less on a
	device that is too slow, and lets everything fade when somebody stops it.

		return Show({ Name = "KeystoneFlood", Surge = Timeline.surge, Look = Look, Parts = { Wave, Water, Foam } })

	Params are what the server sent. Ends, the server time at which somebody has stopped it, can also come later, as data.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Surge = require(Client.Parent.Shared.Surge)
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.FloodTimeline)
local Vanish = require(Client.Effects.Disaster.Vanish)

type Params = { [string]: any }
export type Update = (camera: Camera, dt: number) -> ()
--- One part of a show. It builds what it draws, and may return what has to be called in every frame. Those are called in the
--- order in which they are listed.
export type Part = (scope: Scope.Scope, stage: Stage.Stage, params: Params) -> Update?
export type Options = {
	--- Of the part that everything is in.
	Name: string,
	Surge: (params: any) -> Surge.Surge,
	Look: { [string]: any },
	Parts: { Part },
}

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

local function build(scope: Scope.Scope, options: Options, params: Params, began: number): (Update, BasePart)
	local surge = options.Surge(params)
	local frame = surge.Frame
	local base: BasePart = Kit.part(scope, "Part", {
		Name = options.Name,
		Transparency = 1,
		Size = Vector3.one,
		CFrame = frame,
	})
	local swells = surge.Swells
	local stage: Stage.Stage
	--- Studs over the start at which the ground is that it runs on.
	local function groundAt(x: number, z: number): number
		return if surge.Ground then surge.Ground(x, z) else 0
	end
	local function levelOf(x: number, z: number, since: number): number
		-- It sinks into the ground that is there.
		local ground = groundAt(x, z) - SINKS
		return ground + (surge.Level(x, z, since, stage.T) - ground) * stage.Left
	end
	stage = (
		{
			Surge = surge,
			Look = options.Look,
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
			Crest = surge.Crest,
			Over = 0,
			Night = 0,
			Strain = 1,
			Left = 1,
			LevelOf = levelOf,
			CurrentAt = function(x: number, z: number): number
				local t = stage.T
				return surge.Current(x, z, surge.Since(x, z, t), t)
			end,
			StreamAt = function(x: number, z: number): number
				local t = stage.T
				return surge.Stream(x, z, surge.Since(x, z, t), t) * stage.Left
			end,
			Surface = function(x: number, z: number, count: number): (number, number, number, number)
				local t = stage.T
				local since = surge.Since(x, z, t)
				if since < 0 then
					return Stage.DRY, 0, 0, since
				end
				-- It joins the wave in front without a step.
				local level = levelOf(x, z, since) - 1.5 * (1 - smooth(0.2, 1, since))
				local rough = surge.Rough(x, z, since, t)
					* smooth(-1, 5, level - groundAt(x, z))
					* smooth(0, 1.8, since)
					* (if stage.Reduced then CALM else 1)
				local y, dx, dz = Timeline.wave(swells, x, z, t, count)
				return level + rough * y, rough * dx, rough * dz, since
			end,
			Front = 0,
			Middle = 0,
			Columns = {},
			Height = function(x: number): (number, number)
				local t, z = stage.T, stage.Eye.Z
				local since = math.max(surge.Since(x, z, t), 0)
				local ground = groundAt(x, z) - SINKS
				local level = ground + (levelOf(x, z, since) - ground) * surge.Grown(t)
				-- Right behind the wave it is flat, further out as well, so that slabs can go on from there.
				local rough = surge.Rough(x, z, since, t)
					* smooth(-1, 5, level - ground - SINKS)
					* smooth(0.9, 2.8, since)
					* (1 - smooth(0.6 * FAR, FAR, math.abs(x - stage.Eye.X)))
					* (if stage.Reduced then CALM else 1)
				return level + rough * Timeline.wave(swells, x, z, t, 3), level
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
		stage.Front = surge.Front(eye.Z, t)
		stage.Crest = surge.At(eye.X, eye.Z).Crest or surge.Crest
		stage.Middle = math.round(eye.Z / GRID) * GRID
		local since = surge.Since(eye.X, eye.Z, t)
		stage.Since = since
		local surface = if since < 0 then Stage.DRY else (stage.Height(eye.X))
		stage.Current = surge.Current(eye.X, eye.Z, since, t)
		stage.Level = if since < 0 then Stage.DRY else levelOf(eye.X, eye.Z, since)
		-- Under the ground of a map with several floors it is not in the water, but in a cellar full of it.
		stage.Under = if eye.Y < surface then surface - eye.Y else 0
		stage.Drift += stage.Current * dt
	end
	local function lookAtSky()
		stage.Night = 1 - smooth(-0.1, 0.3, Lighting:GetSunDirection().Y)
	end
	look(Workspace.CurrentCamera :: Camera, 0)
	lookAtSky()

	local updates: { Update } = {}
	for _, part in options.Parts do
		table.insert(updates, part(scope, stage, params) :: any)
	end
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

return function(options: Options): (params: Params) -> (() -> (), (data: any) -> ())
	return function(params: Params): (() -> (), (data: any) -> ())
		local scope = Scope.new()
		local over = options.Surge(params).Over
		local update: Update? = nil
		local base: BasePart? = nil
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
					run, base = build(scope, options, params, t)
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
end
