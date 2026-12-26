--!strict
--[[
	Stars of our own for a sky that a show makes dark, since the game's are behind it, and many games have none.

		local stars = Stars(scope, parent, count)
		stars(eye, 0.8)     -- every frame, with how clearly they are seen
]]

local Client = script.Parent.Parent.Parent
local Kit = require(script.Parent.Kit)
local Scope = require(Client.Core.Scope)

--- Studs across the ball on which they are, how large they are, and for how many seconds each shines.
local ACROSS, SIZE, SHINES = 1060, 2.1, NumberRange.new(9, 17)
local COLOR = Color3.fromRGB(232, 238, 255)

return function(scope: Scope.Scope, parent: Instance, count: number): (eye: Vector3, clear: number) -> ()
	local ball: Part = Kit.part(scope, "Part", {
		Name = "Stars",
		Shape = Enum.PartType.Ball,
		Transparency = 1,
		Size = Vector3.one * ACROSS,
		Parent = parent,
	})
	local stars = Kit.emitter(scope, {
		Texture = Kit.GLOW,
		Shape = Enum.ParticleEmitterShape.Sphere,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		Speed = NumberRange.new(0.001),
		LockedToPart = true,
		LightEmission = 1,
		LightInfluence = 0,
		Lifetime = SHINES,
		Size = Kit.numbers({ 0, SIZE, 1, SIZE }, 1, 0.55),
		Color = Kit.color(COLOR),
		Transparency = Kit.fade({ 0, 0, 0.15, 1, 0.4, 0.75, 0.6, 1, 0.85, 0.8, 1, 0 }),
		LocalTransparencyModifier = 1,
		-- Half of them are below the horizon.
		Rate = 2 * count / ((SHINES.Min + SHINES.Max) / 2),
		Enabled = false,
		Parent = ball,
	})
	local isOn = false
	return function(eye, clear)
		ball.CFrame = CFrame.new(eye)
		if (clear > 0) ~= isOn then
			isOn = clear > 0
			stars.Enabled = isOn
			if isOn then
				stars:Emit(2 * count)
			end
		end
		if isOn then
			stars.LocalTransparencyModifier = 1 - clear
		end
	end
end
