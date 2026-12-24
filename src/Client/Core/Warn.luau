--!strict
--- Warns in the output, which every player can open. So with Config.Hidden that only happens in Studio.

local RunService = game:GetService("RunService")

local Disguise = require(script.Parent.Parent.Parent.Shared.Disguise)

return function(text: string)
	if not Disguise.IsOn() or RunService:IsStudio() then
		warn(`[Keystone] {text}`)
	end
end
