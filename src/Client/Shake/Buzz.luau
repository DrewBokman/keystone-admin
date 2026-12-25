--!strict
--[[
	A short vibration of the phone or gamepad along with a strong blow. How strong it may be is up to the player's own
	settings in Roblox, and whoever turned the shaking off gets none.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Warn = require(Client.Core.Warn)

--- Strength from which on there is one, its strongest, and seconds until there can be another.
local FROM, MOST, BREAK = 0.3, 0.5, 0.5
--- Seconds that it lasts, and until the effect is taken away.
local SECONDS, GONE = 0.22, 1

local last = -math.huge
local hasFailed = false

--- A vibration for a blow that is this strong, where 1 is the strongest.
return function(strength: number)
	local now = os.clock()
	if strength < FROM or now - last < BREAK or hasFailed then
		return
	end
	last = now
	local much = math.min(strength, 1) * MOST
	local scope = Scope.new()
	scope:Delay(GONE, function()
		scope:Destroy()
	end)
	-- Devices that can't do it ignore it. Where Roblox doesn't have it at all, nothing is lost.
	local ok, problem = pcall(function()
		local effect: HapticEffect = New(scope, "HapticEffect", {
			Name = "KeystoneBuzz",
			Type = Enum.HapticEffectType.Custom,
			Parent = Workspace,
		})
		effect:SetWaveformKeys({
			FloatCurveKey.new(0, much, Enum.KeyInterpolationMode.Linear),
			FloatCurveKey.new(SECONDS * 300, much * 0.5, Enum.KeyInterpolationMode.Linear),
			FloatCurveKey.new(SECONDS * 1000, 0, Enum.KeyInterpolationMode.Linear),
		})
		effect:Play()
	end)
	if not ok then
		hasFailed = true
		Warn(`This device can't vibrate along with a shake: {problem}`)
	end
end
