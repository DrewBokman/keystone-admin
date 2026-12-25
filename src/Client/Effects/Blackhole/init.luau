--!strict
--[[
	Plays a black hole for this player. The server sends where, when and for how long, and does what happens to people and
	to loose things. What is seen follows from the shared clock and a seed, so everyone sees the same, and whoever joins in
	the middle sees that moment.

		Position    Vector3, on the ground below the middle
		At          number, server time at which it appears
		Seconds     number, how long it stays
		Scale       number, up to 1
		Seed        number
		Ends        number?, server time at which somebody has stopped it. It can also come later, as data
		Tier        string?, for tests: "low", "medium" or "high"

	Data can also be Eaten, a character that gets into it, with the server time At. See Stretch.

	  Lens                how light bends around it
	  Core, Disk          the black, its ring of light and the stars; the disk of gas
	  Arms, Debris        dust and gas that rise from the ground, and what is torn along
	  Stretch             people who get too close
	  Sky, Flash, Sound   gloom, shaking and lamps; its end; what is heard

	Nothing of the map is moved or changed on this device.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Arms = require(script.Arms)
local Core = require(script.Core)
local Debris = require(script.Debris)
local Disk = require(script.Disk)
local Flash = require(script.Flash)
local Kit = require(Client.Effects.Disaster.Kit)
local LightningSky = require(Client.Effects.Lightning.Sky)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)
local Sky = require(script.Sky)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Stretch = require(script.Stretch)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.BlackholeTimeline)
local Vanish = require(Client.Effects.Disaster.Vanish)

local smooth = Timeline.smooth
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then and next to
--- another large show.
local SLOW_FRAME, MEASURE, STRAINED, BESIDE = 1 / 28, 1.5, 0.55, 0.6
--- The disk is always seen from a little above, as light from its far side comes over the top anyway. So many degrees, how
--- much more or less that is from other sides, and how much it sways, and how often.
local TILT, SIDES, SWAYS, SWAY = 14, 5, 1.6, 0.35
--- Degrees that it leans to one side, which also differs from side to side.
local LEANS = 13

type Update = (camera: Camera) -> ()

--- How the camera sees it: where the middle is, X to its right and Z towards it. It leans a little.
local function face(stage: Stage.Stage, camera: Camera): CFrame
	local eye = camera.CFrame.Position - stage.Middle
	local toward = if eye.Magnitude > 0.1 then eye.Unit else -camera.CFrame.LookVector
	-- Right below it the world has no up any more, so it is that of the camera.
	local up = Vector3.yAxis - toward * toward.Y
	local own = camera.CFrame.UpVector
	up += (own - toward * own:Dot(toward)) * (1 - smooth(0.1, 0.35, up.Magnitude))
	local right = up:Cross(toward).Unit
	local side = math.atan2(eye.Z, eye.X)
	local lean = math.rad(LEANS) * math.sin(side + stage.Seed) + math.rad(SWAYS) * math.sin(0.23 * stage.T)
	return CFrame.fromMatrix(stage.Middle, right, toward:Cross(right), toward) * CFrame.Angles(0, 0, lean)
end

local function build(scope: Scope.Scope, params: { [string]: any }): (Update, Part, Stretch.Stretch)
	local origin: Vector3, seed: number, scale: number = params.Position, params.Seed, params.Scale
	local base: Part = Kit.part(scope, "Part", {
		Name = "KeystoneBlackhole",
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(origin),
	})
	local middle = Timeline.middle(origin, scale)
	local stage: Stage.Stage = {
		Seed = seed,
		Seconds = params.Seconds,
		Scale = scale,
		Tier = Tiers.All[params.Tier] or Tiers.pick(),
		Reduced = Motion.Reduced:get(),
		Base = base,
		Origin = origin,
		Middle = middle,
		Lens = Kit.part(scope, "Part", {
			Name = "Lens",
			Transparency = 1,
			Size = Vector3.one,
			CFrame = CFrame.new(middle),
			Parent = base,
		}),
		At = params.At,
		T = 0,
		Radius = 0,
		Glow = 0,
		Pull = 0,
		Turned = 0,
		Tilt = 0,
		Distance = 10,
		Night = 0,
		IsInside = LightningSky.isIndoors(),
		Burst = 0,
		Dark = 0,
		After = 0,
		Strain = 1,
		Left = 1,
	}
	local function lookAtSky()
		stage.Night = 1 - smooth(-0.1, 0.3, Lighting:GetSunDirection().Y)
	end
	lookAtSky()

	--- What is heard and felt, which ends first when it is stopped.
	local live = scope:Child()
	local stretch = Stretch(scope, stage)
	local updates: { Update } = {
		Core(scope, stage),
		Disk(scope, stage),
		Arms(scope, stage),
		Debris(scope, stage),
		stretch.Update,
		Flash(scope, live, stage),
		Sky(scope, live, stage),
		Sound(live, stage),
	}
	local vanish = Vanish(base)
	base.Parent = Workspace

	local frame, measured, frames, kept = 0, 0, 0, 1
	local last = os.clock()
	return function(camera)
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

		local t = Workspace:GetServerTimeNow() - params.At
		local ends: number? = params.Ends
		stage.T = t
		stage.Left = if ends then 1 - smooth(0, Timeline.STOP, params.At + t - ends) else 1
		stage.Radius = Timeline.RADIUS * scale * Timeline.size(t, stage.Seconds)
		stage.Glow = Timeline.glow(t, stage.Seconds)
		stage.Pull = Timeline.pull(t, stage.Seconds) * stage.Left
		stage.Turned = Timeline.turned(t, stage.Seconds)
		local eye = camera.CFrame.Position - middle
		stage.Distance = eye.Magnitude / math.max(stage.Radius, 0.1)
		stage.Tilt = math.rad(
			TILT + SIDES * math.sin(2 * math.atan2(eye.Z, eye.X) + seed) + SWAYS * math.sin(SWAY * t)
		)
		stage.Lens.CFrame = face(stage, camera)
		if stage.Left < 1 then
			live:Destroy()
		end
		for _, update in updates do
			update(camera)
		end
		if stage.Left < 1 then
			vanish(stage.Left)
		end
	end,
		base,
		stretch
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local _, _, over = Timeline.times(params.Seconds)
	local update: Update? = nil
	local base: Part? = nil
	local stretch: Stretch.Stretch? = nil
	--- Who got to it and isn't drawn yet.
	local early: { any } = {}
	-- Built in the first frame. Someone who has just joined can be told twice to start it.
	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		local now = Workspace:GetServerTimeNow()
		local isStopped = params.Ends and now > params.Ends + Timeline.STOP
		-- The game may have emptied the Workspace, for a new map for example.
		if now - params.At > over or isStopped or (base and base.Parent ~= Workspace) then
			scope:Destroy()
		elseif camera then
			local run = update
			if not run then
				run, base, stretch = build(scope, params)
				update = run
			end
			(run :: Update)(camera)
			for _, data in early do
				(stretch :: Stretch.Stretch).Add(data.Eaten, data.At - params.At)
			end
			table.clear(early)
		end
	end)
	return function()
		scope:Destroy()
	end, function(data: any)
		if data.Ends then
			params.Ends = data.Ends
		elseif data.Eaten then
			-- Nil when this device doesn't have them.
			table.insert(early, data)
		end
	end
end
