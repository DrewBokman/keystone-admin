--!strict
--[[
	The air that flies by this player when a gadget is fast: thin streaks around the view, and the sound of it. Only they see and hear
	that. Without streaks when they asked for less motion.

		local air = Air(scope)
		air.Set(0.6, velocity)      -- in every frame, 0 for none
]]

local Workspace = game:GetService("Workspace")

local Lightning = require("@Client/Effects/Lightning/Look")
local Look = require("./Look")
local Make = require("@Client/Effects/Wield/Make")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Scope = require("@Client/Core/Scope")
local Sounds = require("@Client/Sounds")

export type Air = { Set: (share: number, velocity: Vector3) -> () }

--- Studs ahead of the camera where they begin, the size of that place, and how many there are per second at most.
local AHEAD, SIZE, MOST = 26, Vector3.new(44, 26, 6), 46
--- Below that share there are none, and Lengthens is how much longer than wide a streak is, as Squash has it.
local LEAST, LENGTHENS = 0.03, -2.6

return function(scope: Scope.Scope): Air
	local place: BasePart? = nil
	local streaks: ParticleEmitter? = nil
	local sound: Sounds.Loop? = nil
	local own: Scope.Scope? = nil

	local function start(): Scope.Scope
		local made = scope:Child()
		own = made
		local part = Make.Base(made, "KeystoneAir", Workspace)
		part.Size = SIZE
		place = part
		streaks = New(made, "ParticleEmitter", {
			Texture = Lightning.SPOT,
			Color = Look.AIR,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.3, 0.72),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new(0.32),
			Squash = NumberSequence.new(LENGTHENS),
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Lifetime = NumberRange.new(0.25, 0.4),
			Speed = NumberRange.new(60, 80),
			EmissionDirection = Enum.NormalId.Front,
			LightEmission = 0.6,
			LightInfluence = 0.4,
			Rate = 0,
			Parent = part,
		}) :: ParticleEmitter
		sound = Sounds.Loop("AirRushes", { Volume = 0, Fade = 0.05 })
		made:Add(function()
			if sound then
				sound.Stop(0.3)
			end
			place, streaks, sound = nil, nil, nil
		end)
		return made
	end
	return {
		Set = function(share, velocity)
			local much = math.clamp(share, 0, 1)
			if much < LEAST or scope:IsDestroyed() then
				if own then
					own:Destroy()
					own = nil
				end
				return
			end
			if not own then
				start()
			end
			local camera = Workspace.CurrentCamera
			if place and streaks and camera and velocity.Magnitude > 1 then
				local way = velocity.Unit
				-- Against the way that they go, so that they come by on all sides.
				local at = camera.CFrame.Position + way * AHEAD
				place.CFrame = CFrame.lookAt(at, at - way)
				streaks.Rate = if Motion.Reduced:get() then 0 else MOST * much
				streaks.Speed = NumberRange.new(velocity.Magnitude * 0.9, velocity.Magnitude * 1.4)
			end
			if sound then
				sound.Set({ Volume = much, Speed = 0.8 + 0.6 * much }, 0.1)
			end
		end,
	}
end
