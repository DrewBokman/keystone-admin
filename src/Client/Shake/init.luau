--!strict
--[[
	Shakes the camera, for everything that does: one shake for all, so that several at once add up to a single movement that
	is never too much. See Kinds for what there is, Mix for how it adds up, and View for how the camera stays right for
	everybody who reads it.

		Shake.Hit("Rocket", { Place = position })          -- once, felt when the sound gets here
		local shake = Shake.Rumble(scope, "Buffet")        -- as long as something goes on
		shake(0.4)                                         -- every frame

	Nobody feels any of it who has turned it off, asked for less motion, wears a headset, or looks through something that
	moves the camera itself, such as freecam. The server decides how much there can be at most, see Services/ScreenShake.
]]

local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent
local Buzz = require(script.Buzz)
local EffectRunner = require(Client.EffectRunner)
local Kinds = require(script.Kinds)
local Mix = require(script.Mix)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local View = require(script.View)

export type Options = {
	--- Where it comes from. Without a place it is the player's own, such as the jerk of a tool in their hands.
	Place: Vector3?,
	--- How strong it is compared with others of its kind.
	Strength: number?,
	--- Other distances than those of its kind, for shows whose size can be chosen.
	Full: number?,
	Reach: number?,
	--- Seconds ago that it happened, for whoever joined late or got the message late. Below 0 it is still to come.
	Since: number?,
	--- What it belongs to. When that ends, it doesn't come any more, or fades at once.
	Owner: Scope.Scope?,
	--- Which way the view is pushed, instead of away from the place.
	Way: Vector3?,
	--- Whether it is felt at once, for shows that work out by themselves when it gets here.
	IsHere: boolean?,
}

--- Effects that move the camera by themselves.
local OWN_CAMERA = { "Freecam", "Replay", "Film", "FilmShow", "Photo" }
--- Seconds that something may take to get here. What takes longer is too far away to be felt anyway.
local LONGEST = 8

local Shake = {}

--- How much of a blow arrives that far away, for something that goes on.
Shake.Falloff = Mix.falloff

local mix = Mix.new()
--- The camera that was shaken last. Another one starts from rest.
local seen: Camera? = nil

--- How much of a shake this player gets, from 0 to 1.
function Shake.GetScale(): number
	local settings = Session.Catalog:get().Interface.Shake
	-- In VR the view has to stay with the head.
	if settings.Scale <= 0 or UserInputService.VREnabled or Motion.Reduced:get() then
		return 0
	end
	for _, name in OWN_CAMERA do
		if EffectRunner.Has(name) then
			return 0
		end
	end
	return math.min(settings.Scale, 1)
end

local function step(dt: number): Mix.Motion
	local scale, camera = Shake.GetScale(), Workspace.CurrentCamera
	if scale <= 0 then
		mix:Clear()
	end
	if camera ~= seen then
		seen = camera
		mix.Last = Mix.STILL
	end
	-- After a long frame it goes on where it was, instead of jumping ahead.
	local motion = mix:Step(math.clamp(dt, 0, 0.1))
	if mix:IsStill() then
		View.Stop()
		return Mix.STILL
	elseif motion == Mix.STILL or scale == 1 then
		return motion
	end
	return { Turn = motion.Turn * scale, Shift = motion.Shift * scale }
end

--- A blow that is here now.
local function strike(kind: Kinds.Hit, options: Options, age: number)
	local camera, scale = Workspace.CurrentCamera, Shake.GetScale()
	local owner = options.Owner
	if not camera or scale <= 0 or (owner and owner:IsDestroyed()) then
		return
	end
	local strength = kind.Strength * (options.Strength or 1)
	local way = options.Way
	local place = options.Place
	if place then
		local from = camera.CFrame.Position - place
		strength *= Mix.falloff(from.Magnitude, options.Full or kind.Full, options.Reach or kind.Reach)
		way = way or if from.Magnitude > 0.1 then from.Unit else nil
	end
	if strength ~= strength or strength <= 0 then
		return
	end
	-- Without a direction it is a jerk back.
	local push = if way then camera.CFrame:VectorToObjectSpace(way) else Vector3.zAxis
	mix:Hit(Kinds.Feels[kind.Feel], math.min(strength, 1), push, age, owner and function()
		return not (owner :: Scope.Scope):IsDestroyed()
	end)
	if not mix:IsStill() then
		View.Start(step)
	end
	if age < 0.2 then
		Buzz(strength * scale)
	end
end

--- A single blow. It is felt once it has come from its place to the camera, as strong as it still is there.
function Shake.Hit(name: string, options: Options?)
	local kind = Kinds.Hits[name]
	assert(kind, `There is no shake called "{name}"`)
	local settings: Options = options or {}
	local camera = Workspace.CurrentCamera
	if not camera or Shake.GetScale() <= 0 then
		return
	end
	local away = if settings.Place then (settings.Place - camera.CFrame.Position).Magnitude else 0
	local wait = -(settings.Since or 0) + if settings.IsHere then 0 else away / kind.Speed
	-- Who runs towards it could get within reach meanwhile, so that is only looked at when it is here.
	if wait <= 0 then
		strike(kind, settings, -wait)
	elseif wait < LONGEST then
		task.delay(wait, strike, kind, settings, 0)
	end
end

--- Something that goes on until its scope ends. Call what it returns every frame with how strong it is right now, from 0
--- to 1. It follows gently, and costs nothing at 0.
function Shake.Rumble(scope: Scope.Scope, name: string): (strength: number) -> ()
	local rumble = Kinds.Rumbles[name]
	assert(rumble, `There is no rumble called "{name}"`)
	local hum: Mix.Hum? = nil
	scope:Add(function()
		if hum then
			hum.Goal = 0
		end
	end)
	return function(strength: number)
		if scope:IsDestroyed() then
			return
		end
		local goal = if strength ~= strength then 0 else math.clamp(strength, 0, 1)
		if hum and mix.Hums[hum] then
			hum.Goal, hum.Untold = goal, 0
		elseif goal > 0.01 and Shake.GetScale() > 0 then
			hum = mix:Hum(rumble, goal)
			View.Start(step)
		end
	end
end

--- Handles a message from the server that something shakes, such as an explosion. Of several in one moment each counts,
--- since together they are never more than one can be.
function Shake.Receive(message: any)
	if type(message) ~= "table" or not Kinds.Hits[message.Name] or type(message.Places) ~= "table" then
		return
	end
	local since = math.clamp(Workspace:GetServerTimeNow() - (tonumber(message.At) or 0), 0, 5)
	for _, place in message.Places :: { any } do
		if typeof(place) == "Vector3" then
			Shake.Hit(message.Name, { Place = place :: Vector3, Since = since })
		end
	end
end

return Shake
