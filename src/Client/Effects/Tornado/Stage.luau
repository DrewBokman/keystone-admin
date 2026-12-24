--!strict
--- What all parts of the tornado know about the one that is playing, and about this frame.

local Lighting = game:GetService("Lighting")

local Client = script.Parent.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)

local smooth = Timeline.smooth
local LEVEL = Vector3.new(1, 0, 1)
--- Seconds before and after now between which its direction is measured.
local AHEAD = 3
--- What is left of the speed of everything that turns, with less motion.
local CALM = 0.4
--- Seconds in which the funnel appears for someone who comes in the middle.
local APPEAR = 1.5

export type Stage = {
	Kind: Timeline.Kind,
	--- 1 to 5.
	Strength: number,
	Seed: number,
	Points: { Vector3 },
	Tier: Tiers.Tier,
	--- Whether the player asked for less motion.
	Reduced: boolean,
	--- Whether the device turned out to be too slow for its tier.
	Strained: boolean,
	--- An unseen anchored part without rotation, where its way begins. Attachments in it are placed from there.
	Base: Part,
	Origin: Vector3,
	--- Towards the sun or the moon, and from 0 to 1 how much it is night. These follow the time of day.
	Light: Vector3,
	Night: number,
	--- The colour of the ground under its foot, mixed with that of earth. It changes slowly.
	Soil: Color3,
	--- Whether the game has no haze, so that clouds far away are as dark as close by.
	IsHazy: boolean,
	--- Goes up whenever one of these has changed, for what keeps colours made from them.
	SkyKey: number,

	--- How far everything has turned, in seconds at the usual speed. With less motion it goes on slower from there.
	Turned: number,
	--- From 0 to 1 while it appears for someone who comes in the middle.
	Shown: number,
	Began: number,

	--- Of this frame: the time, the foot, and the level direction in which it travels.
	T: number,
	Foot: Vector3,
	Way: Vector3,
	--- From 0 to 1, how far the camera is in the funnel and in the dust around its foot.
	Inside: number,
	Dusty: number,
	--- Whether any of the funnel can be on the screen.
	InView: boolean,
	--- Whether no other show of Keystone fills the screen as well.
	IsAlone: boolean,
	--- The share of their particles that everything gets, and the screens that all of them together would cover so far.
	Share: number,
	Wanted: number,
}

local Stage = {}

--- An anchored part that holds something and touches nothing.
function Stage.part(scope: Scope.Scope, name: string, properties: New.Properties): Part
	return New(scope, "Part", {
		Name = name,
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
	}, nil, properties)
end

--- The middle of the funnel at a height, in the world, and its radius there.
function Stage.axis(stage: Stage, v: number): Vector3
	return stage.Foot + Timeline.axis(stage.Kind, stage.Seed, stage.Way, v, stage.T)
end
function Stage.radius(stage: Stage, v: number): number
	return Timeline.radius(stage.Kind, stage.Seed, v, stage.T)
end

--- Reads the time of day, which commands can change in the middle of it.
function Stage.readSky(stage: Stage)
	stage.IsHazy = Lighting:FindFirstChildOfClass("Atmosphere") ~= nil
	local sun = Lighting:GetSunDirection()
	local light = if sun.Y > -0.05 then sun else Lighting:GetMoonDirection()
	if light:Dot(stage.Light) < 0.999 then
		stage.Light = light
		stage.Night = 1 - smooth(-0.1, 0.3, sun.Y)
		stage.SkyKey += 1
	end
end

--- Begins a frame.
function Stage.update(stage: Stage, t: number, camera: Camera)
	local kind = stage.Kind
	-- From the shared clock in the first frame, so that everyone sees the same.
	local calm = if stage.Reduced then CALM else 1
	stage.Turned += (t - stage.T) * calm
	stage.T = t
	stage.Shown = smooth(0, APPEAR, t - stage.Began)
	stage.Foot = Timeline.foot(stage.Points, kind, t)
	local way = Timeline.foot(stage.Points, kind, t + AHEAD) - Timeline.foot(stage.Points, kind, t - AHEAD)
	way *= LEVEL
	if way.Magnitude > 0.1 then
		stage.Way = way.Unit
	end

	local eye: Vector3 = camera.CFrame.Position
	local above = eye.Y - stage.Foot.Y
	local v = math.clamp(above / kind.Height, 0, 1)
	local across = ((eye - Stage.axis(stage, v)) * LEVEL).Magnitude
	stage.Inside = (1 - smooth(0.85, 1.35, across / math.max(Stage.radius(stage, v), 6)))
		* (1 - smooth(1, 1.15, above / kind.Height))
	stage.Dusty = (1 - smooth(0.5, 1.35, across / (kind.Dust + 12)))
		* (1 - smooth(1, 2.5, above / kind.DustHeight))

	-- As balls along it, against a cone around what the camera sees.
	local view = camera.ViewportSize
	local tall = math.tan(math.rad(camera.FieldOfView) / 2)
	local half = math.atan(tall * math.sqrt(1 + (view.X / math.max(view.Y, 1)) ^ 2))
	local look: Vector3 = camera.CFrame.LookVector
	stage.InView = stage.Inside > 0
	for _, height in { 0, 0.33, 0.66, 1 } do
		local offset = Stage.axis(stage, height) - eye
		local size = 0.2 * kind.Height + 3 * kind.Top
		local distance = math.max(offset.Magnitude, 0.1)
		stage.InView = stage.InView
			or distance < size
			or math.acos(math.clamp(look:Dot(offset / distance), -1, 1))
				< half + math.asin(size / distance)
	end
end

return Stage
