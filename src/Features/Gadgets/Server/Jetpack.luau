--!strict
--[[
	The jetpack: something that somebody wears on their back until it is taken away, and that carries them up while they hold jump.

	Their own device flies them, see Client/Effects/Jetpack, since that simulates their character. How fast, how high and how long
	is in Shared/Jetpack, and the anti-cheat is told exactly that and nothing more: whoever wears one and flies faster, higher or
	longer than its fuel lasts is still found. Everybody else's device draws the flames and the smoke for itself, see
	Client/Effects/Jets.

	Whoever loses it in the air comes down unharmed.
]]

local Workspace = game:GetService("Workspace")

local Audience = require("@Server/Services/Audience")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Flying = require("@Features/Gadgets/Shared/Jetpack")
local Footing = require("./Footing")
local Settings = require("@Server/Settings")
local ToolModel = require("@Server/Services/ToolModel")

local EFFECT = Flying.EFFECT

local Jetpack = {}

local SHELL, DARK, STEEL, TRIM, GLOW, STRAP =
	Color3.fromRGB(222, 72, 52),
	Color3.fromRGB(46, 50, 58),
	Color3.fromRGB(168, 176, 188),
	Color3.fromRGB(246, 240, 226),
	Color3.fromRGB(96, 214, 255),
	Color3.fromRGB(38, 34, 34)

local audience = Audience.new("Jets", {})
--- The seconds of fuel of everybody who wears one.
local worn: { [Player]: number } = {}

--- Two tanks with round ends and nozzles, a frame between them with a light, and straps around the chest.
local function build(torso: BasePart, scale: number): Model
	local model, add = ToolModel.Worn(Disguise.Get("KeystoneJetpack"), torso)
	local name = Disguise.Get("KeystoneJetPart")
	local metal, plastic = Enum.Material.Metal, Enum.Material.SmoothPlastic
	local cylinder, ball = Enum.PartType.Cylinder, Enum.PartType.Ball
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	local function piece(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		called: string?
	): Part
		return add(called or name, {
			Size = size * scale,
			CFrame = CFrame.new(at.Position * scale) * at.Rotation,
			Color = color,
			Material = material,
			Shape = shape,
		})
	end
	-- From the middle of the back, whose +Z is behind.
	local back = torso.Size.Z / 2 / scale
	piece(Vector3.new(0.7, 1.25, 0.3), CFrame.new(0, 0.1, back + 0.18), DARK, plastic)
	piece(Vector3.new(0.5, 0.5, 0.12), CFrame.new(0, 0.2, 0.18), STEEL, metal)
	piece(
		Vector3.new(0.1, 0.3, 0.3),
		CFrame.new(0, 0.2, 0.22) * CFrame.Angles(0, math.pi / 2, 0),
		GLOW,
		Enum.Material.Neon,
		cylinder
	)
	for _, side in { -1, 1 } do
		local x = side * 0.52
		piece(Vector3.new(1.3, 0.66, 0.66), CFrame.new(x, 0, 0.16) * upright, SHELL, plastic, cylinder)
		piece(Vector3.new(0.66, 0.66, 0.66), CFrame.new(x, 0.65, 0.16), SHELL, plastic, ball)
		piece(Vector3.new(0.12, 0.7, 0.7), CFrame.new(x, 0.42, 0.16) * upright, TRIM, plastic, cylinder)
		piece(Vector3.new(0.12, 0.7, 0.7), CFrame.new(x, -0.5, 0.16) * upright, STEEL, metal, cylinder)
		piece(Vector3.new(0.22, 0.44, 0.44), CFrame.new(x, -0.74, 0.16) * upright, DARK, metal, cylinder)
		-- Devices let the fire come out of these.
		piece(
			Vector3.new(0.24, 0.6, 0.6),
			CFrame.new(x, -0.95, 0.16) * upright,
			STEEL,
			metal,
			cylinder,
			Disguise.Get("KeystoneNozzle")
		)
		piece(
			Vector3.new(0.05, 0.5, 0.42),
			CFrame.new(side * 0.88, -0.35, 0.2) * CFrame.Angles(0, 0, side * 0.25),
			DARK,
			plastic
		)
		-- Straps over the shoulders and down the chest.
		local wide = math.min(torso.Size.X / scale / 2 - 0.25, 0.62)
		local deep = torso.Size.Z / scale
		piece(
			Vector3.new(0.18, 0.08, deep + 0.3),
			CFrame.new(side * wide, torso.Size.Y / 2 / scale - 0.06, -back - 0.18),
			STRAP,
			plastic
		)
		piece(
			Vector3.new(0.18, torso.Size.Y / scale * 0.72, 0.08),
			CFrame.new(side * wide, 0.12, -deep - 0.2),
			STRAP,
			plastic
		)
	end
	local deep, broad = torso.Size.Z / scale, torso.Size.X / scale
	piece(Vector3.new(math.min(broad, 1.5), 0.16, 0.08), CFrame.new(0, 0.05, -deep - 0.21), STRAP, plastic)
	piece(Vector3.new(0.3, 0.24, 0.06), CFrame.new(0, 0.05, -deep - 0.27), STEEL, metal)
	return model
end

local function allows(fuel: number): Effects.Allows
	return { Limits = Flying.Limits(fuel, Workspace.Gravity) :: any }
end

--- Gives somebody a jetpack. Returns false when they have left.
function Jetpack.Give(player: Player): boolean
	local fuel = Settings.Gadgets.JetpackFuel
	local isStarted = Effects.StartOnBoth(player, EFFECT, function(parts)
		worn[player] = fuel
		Footing.Watch(player, EFFECT)
		audience.Hold(player)
		local torso = parts.Character:FindFirstChild("UpperTorso") or parts.Character:FindFirstChild("Torso")
		local model: Model? = nil
		if torso and torso:IsA("BasePart") then
			model = build(torso, parts.Character:GetScale())
			model.Parent = parts.Character
		end
		return function()
			worn[player] = nil
			Footing.LetDown(player)
			Footing.Forget(player, EFFECT)
			audience.Release(player)
			if model then
				model:Destroy()
			end
		end
	end, { Fuel = fuel }, allows(fuel))
	return isStarted
end

--- Takes it away. Returns false when they have none.
function Jetpack.Take(player: Player): boolean
	return Effects.Stop(player, EFFECT)
end

-- With another gravity it lifts otherwise.
Workspace:GetPropertyChangedSignal("Gravity"):Connect(function()
	for player, fuel in worn do
		Effects.SetAllows(player, EFFECT, allows(fuel))
	end
end)

return Jetpack
