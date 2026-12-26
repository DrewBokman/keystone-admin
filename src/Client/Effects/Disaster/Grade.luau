--!strict
--[[
	What a show does to the whole picture, for this player only.

		local grade = Grade(scope)
		grade(camera, 0, 0.1, -0.3, tint)     -- every frame: brightness, contrast, saturation, tint

	It sits in the camera, where commands about light don't look, and is made anew when the game replaces that. Fullbright
	promises to show everything, so it is off meanwhile.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Grade = (
	camera: Camera,
	brightness: number,
	contrast: number,
	saturation: number,
	tint: Color3
) -> ()

return function(scope: Scope.Scope): Grade
	local own = scope:Child()
	local effect: ColorCorrectionEffect
	local seenBy: Camera? = nil
	return function(camera, brightness, contrast, saturation, tint)
		if seenBy ~= camera then
			seenBy = camera
			own:Clear()
			effect = New(own, "ColorCorrectionEffect", { Name = "KeystoneGrade", Parent = camera })
		end
		effect.Enabled = not EffectRunner.Has("Fullbright")
		effect.Brightness = brightness
		effect.Contrast = contrast
		effect.Saturation = saturation
		effect.TintColor = tint
	end
end
