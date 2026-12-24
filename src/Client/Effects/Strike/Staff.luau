--!strict
--- The orb of a staff that calls a bolt: it is bright until the bolt falls, dark right after it, and slowly charges
--- again. So its holder sees when the next one can be called. Only this device changes it, so nothing is sent.

local TweenService = game:GetService("TweenService")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Look = require(Client.Effects.Lightning.Look)
local Scope = require(Client.Core.Scope)

--- Brightness of its light before the bolt, and after it.
local BRIGHT, SPENT = 2.4, 0.1

--- What the orbs were like before any of this, because the next bolt can come before one has charged.
local usual: { [Instance]: { Color: Color3, Brightness: number } } = setmetatable({}, { __mode = "k" }) :: any

--- With the seconds until the bolt falls, and until the staff has charged. Calm leaves out the bright part.
return function(scope: Scope.Scope, holder: Player, falls: number, charged: number, isCalm: boolean)
	local character = holder.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local orb = tool and tool:FindFirstChild(Disguise.Get("KeystoneOrb"))
	local light = orb and orb:FindFirstChildOfClass("PointLight")
	if not orb or not orb:IsA("BasePart") or not light then
		return
	end
	local before = usual[orb] or { Color = orb.Color, Brightness = light.Brightness }
	usual[orb] = before

	local function turn(seconds: number, color: Color3, brightness: number)
		local info = TweenInfo.new(math.max(seconds, 0), Enum.EasingStyle.Linear)
		TweenService:Create(orb, info, { Color = color }):Play()
		TweenService:Create(light, info, { Brightness = brightness }):Play()
	end
	if not isCalm then
		turn(falls, before.Color, BRIGHT)
	end
	scope:Delay(math.max(falls, 0), function()
		orb.Color, light.Brightness = Look.SPENT, SPENT
		turn(charged - math.max(falls, 0), before.Color, before.Brightness)
	end)
end
