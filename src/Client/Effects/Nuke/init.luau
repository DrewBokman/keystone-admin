--!strict
--[[
	Plays a nuke for this player. The server sends where, when and how large, and decides every consequence.
	What is seen follows from the shared clock and a seed, so everyone sees the same, and whoever joins in the
	middle sees that moment.

		Position    Vector3, on the ground
		At          number, server time of the detonation
		Radius      number, largest radius of the fireball in studs
		Seed        number
		Heading     number, radians: where the bomb flies to, and the wind blows
		Siren       string?, a sound to hear before it
		Tier        string?, for tests: "low", "medium" or "high"

	  Timeline (Shared)   what happens when, for the server as well
	  Bomb                the model and its way down
	  Cloud, Puffs, Body  fireball, cap, stem and ground dust: where, what of, and the solid inside
	  Shock               core, front, dome, sparks, scorch mark
	  Sky, Sound          light, haze, ash and shaking; what is heard
	  Look, Tiers         colours and textures; how much of it a device draws
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Body = require(script.Body)
local Bomb = require(script.Bomb)
local Cloud = require(script.Cloud)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Puffs = require(script.Puffs)
local Scope = require(Client.Core.Scope)
local Shock = require(script.Shock)
local Sky = require(script.Sky)
local Sound = require(script.Sound)
local Stage = require(script.Stage)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.NukeTimeline)

--- Length of the bomb: this, and this much of the radius.
local BOMB_LENGTH, BOMB_GROWTH = 6, 0.36
--- Average seconds per frame that are too slow, how long to measure, and what is kept of the particles then.
local SLOW_FRAME = 1 / 28
local MEASURE_SECONDS = 1.5
local STRAIN = 0.55
--- From this many radii away it is small on the screen, so the lowest tier is enough.
local FAR = 30

type Update = (t: number, camera: Camera) -> ()

--- Creates everything and returns what has to run every frame, and the part that holds it.
local function build(
	scope: Scope.Scope,
	params: { [string]: any },
	began: number,
	eye: Vector3
): (Update, Part)
	local R: number, origin: Vector3 = params.Radius, params.Position
	local usual = if (eye - origin).Magnitude > FAR * R then Tiers.All.low else Tiers.pick()
	local heading = Vector3.new(math.cos(params.Heading), 0, math.sin(params.Heading))
	local base: Part = New(scope, "Part", {
		Name = "KeystoneNuke",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.new(origin),
	})
	local stage: Stage.Stage = {
		Radius = R,
		Seed = params.Seed,
		Tier = Tiers.All[params.Tier] or usual,
		Reduced = Motion.Reduced:get(),
		Base = base,
		Origin = origin,
		Downwind = heading,
		Light = Vector3.yAxis,
		Night = 0,
		Strain = 1,
	}
	--- Commands can change the time of day in the middle of it.
	local function lookAtSky()
		local sun = Lighting:GetSunDirection()
		stage.Light = if sun.Y > -0.05 then sun else Lighting:GetMoonDirection()
		stage.Night = 1 - Timeline.smooth(-0.1, 0.3, sun.Y)
	end
	lookAtSky()

	local bomb: Bomb.Bomb? = nil
	if began < 0 then
		bomb = Bomb.build(scope, {
			Length = BOMB_LENGTH + BOMB_GROWTH * R,
			Seed = params.Seed,
			Detail = stage.Tier.BombDetail,
			Parent = base,
			Trails = not stage.Reduced,
		})
	end
	local puffs = Puffs.new(stage)
	Cloud.build(stage, function(options, pose)
		puffs:Add(options, pose)
	end)
	local streaks = Cloud.streaks(stage)
	local body = Body(scope, stage)
	local shock = Shock(scope, stage, began)
	local sky = Sky(scope, stage)
	local sound = Sound(scope, stage, params.Siren)
	base.Parent = Workspace

	local frame = 0
	local measured, frames = 0, 0
	local last = os.clock()
	return function(t: number, camera: Camera)
		frame += 1
		if frame % 30 == 0 then
			lookAtSky()
		end
		-- Someone who asks for less motion in the middle of it gets that at once.
		stage.Reduced = stage.Reduced or Motion.Reduced:get()
		-- A device that turns out to be too slow gets less of it, once.
		local now = os.clock()
		if frame > 10 and stage.Strain == 1 then
			measured += now - last
			frames += 1
			if measured > MEASURE_SECONDS then
				if measured / frames > SLOW_FRAME then
					stage.Strain = STRAIN
				end
				measured, frames = 0, 0
			end
		end
		last = now

		if bomb then
			if t < 0 then
				-- It appears high up, at the start of its way.
				bomb.Place(CFrame.new(origin) * Bomb.path(t, R, heading), t > Timeline.BOMB)
			else
				bomb.Hide()
				bomb = nil
			end
		end
		puffs:Update(t, camera)
		streaks(t)
		body(t, camera)
		shock(t, camera)
		sky(t, camera)
		sound(t, camera)
	end,
		base
end

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local function clock(): number
		return Workspace:GetServerTimeNow() - params.At
	end
	local update: Update? = nil
	local base: Part? = nil
	-- Built in the first frame. Someone who has just joined can be told twice to start it.
	scope:Connect(RunService.PreRender, function()
		local camera = Workspace.CurrentCamera
		local t = clock()
		-- The game may have emptied the Workspace, for a new map for example.
		if t > Timeline.END or (base and base.Parent ~= Workspace) then
			scope:Destroy()
		elseif camera then
			local run = update
			if not run then
				run, base = build(scope, params, t, camera.CFrame.Position)
				update = run
			end
			(run :: Update)(t, camera)
		end
	end)
	return function()
		scope:Destroy()
	end
end
