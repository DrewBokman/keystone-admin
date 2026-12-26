--!strict
--[[
	What the soldiers of ;army look like: whoever they are, in a uniform in the color of their side, with a wooden shield in that color
	and a toy sword, or with a banner instead of one. Everything is made of plain parts.

		Soldier.Dress(body, Color3.fromRGB(226, 72, 72), false)
]]

local Bodies = require("@Server/Services/Bodies")
local Characters = require("@Server/Characters")
local Disguise = require("@Shared/Disguise")

local Soldier = {}

local rgb = Color3.fromRGB
local METAL, GOLD, WOOD, DARK = rgb(214, 220, 230), rgb(224, 176, 76), rgb(126, 88, 54), rgb(38, 40, 48)
--- Body parts under the shirt and under the trousers, on both kinds of bodies.
local SHIRT = {
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"RightUpperArm",
	"LeftLowerArm",
	"RightLowerArm",
	"Torso",
	"Left Arm",
	"Right Arm",
}
local TROUSERS = {
	"LeftUpperLeg",
	"RightUpperLeg",
	"LeftLowerLeg",
	"RightLowerLeg",
	"LeftFoot",
	"RightFoot",
	"Left Leg",
	"Right Leg",
}
--- What somebody may keep on: the rest would be over the uniform.
local KEEPS: { [Enum.AccessoryType]: boolean } = {
	[Enum.AccessoryType.Hair] = true,
	[Enum.AccessoryType.Hat] = true,
	[Enum.AccessoryType.Face] = true,
	[Enum.AccessoryType.Eyebrow] = true,
	[Enum.AccessoryType.Eyelash] = true,
	[Enum.AccessoryType.Unknown] = true,
}

--- Fastens a part to a body part, as something worn, which every device knows how to draw.
local function add(
	body: Characters.Parts,
	to: BasePart,
	size: Vector3,
	at: CFrame,
	color: Color3,
	material: Enum.Material
)
	local accessory = Instance.new("Accessory")
	accessory.Name = Disguise.Draw("Gear")
	accessory.AccessoryType = Enum.AccessoryType.Waist
	local scale = body.Character:GetScale()
	local place = CFrame.new(at.Position * scale) * at.Rotation
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = size * scale
	handle.Color = color
	handle.Material = material
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	handle.CanCollide = false
	handle.CanTouch = false
	handle.CanQuery = false
	handle.Massless = true
	handle.CFrame = to.CFrame * place
	local weld = Instance.new("Weld")
	weld.Name = "AccessoryWeld"
	weld.Part0, weld.Part1 = to, handle
	weld.C0 = place
	weld.Parent = handle
	-- Roblox hangs up what is worn by an attachment that both have, and puts it on the head when there is none.
	local hook, own = Instance.new("Attachment"), Instance.new("Attachment")
	hook.Name = Disguise.Draw("Hook")
	hook.CFrame = place
	hook.Parent = to
	own.Name = hook.Name
	own.Parent = handle
	handle.Parent = accessory
	accessory.Parent = body.Character
end

local function find(body: Characters.Parts, ...: string): BasePart?
	for _, name in { ... } do
		local part = body.Character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return nil
end

--- Puts somebody into the uniform of a side, for good.
function Soldier.Dress(body: Characters.Parts, color: Color3, isBanner: boolean)
	local character = body.Character
	local legs = color:Lerp(DARK, 0.72)
	for _, child in character:GetChildren() do
		if
			child:IsA("Clothing")
			or child:IsA("ShirtGraphic")
			or child:IsA("Accessory") and not KEEPS[child.AccessoryType]
			-- Armor and the like of the experience, see Services/Bodies.
			or child.Name == Bodies.PIECE
		then
			child:Destroy()
		elseif child:IsA("CharacterMesh") then
			-- The shape stays, without what is painted on it.
			child.BaseTextureId, child.OverlayTextureId = 0, 0
		elseif child:IsA("BodyColors") then
			child.TorsoColor3 = color
			child.LeftLegColor3, child.RightLegColor3 = legs, legs
			if Bodies.IsOld(body.Humanoid) then
				-- Newer bodies have hands, which the sleeves leave free.
				child.LeftArmColor3, child.RightArmColor3 = color, color
			end
		end
	end
	for _, names in { SHIRT, TROUSERS } do
		for _, name in names do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				part.Color = if names == SHIRT then color else legs
			end
		end
	end
	local material = Enum.Material
	local chest = find(body, "UpperTorso", "Torso")
	if chest then
		-- A belt, and a light stripe over the chest that tells front from back.
		local size = chest.Size / character:GetScale()
		local waist = find(body, "LowerTorso") or chest
		local low = if waist == chest then -size.Y / 2 + 0.2 else 0
		add(
			body,
			waist,
			Vector3.new(size.X + 0.08, 0.26, size.Z + 0.12),
			CFrame.new(0, low, 0),
			WOOD,
			material.SmoothPlastic
		)
		add(
			body,
			chest,
			Vector3.new(0.34, size.Y * 0.96, 0.06),
			CFrame.new(0, 0, -size.Z / 2 - 0.03),
			color:Lerp(Color3.new(1, 1, 1), 0.7),
			material.SmoothPlastic
		)
	end
	-- What is in a hand points away from the arm, so it stands up when the arm is stretched out.
	local hand = find(body, "RightHand", "Right Arm")
	if hand then
		local grip = if hand.Name == "RightHand" then CFrame.new(0, -0.1, 0) else CFrame.new(0, -0.85, 0)
		if isBanner then
			add(body, hand, Vector3.new(0.18, 0.18, 8.6), grip * CFrame.new(0, 0, -2.9), WOOD, material.Wood)
			add(
				body,
				hand,
				Vector3.new(2.7, 0.1, 3.4),
				grip * CFrame.new(1.45, 0, -5.3),
				color,
				material.Fabric
			)
			add(
				body,
				hand,
				Vector3.new(2.7, 0.12, 0.5),
				grip * CFrame.new(1.45, 0, -5.3),
				color:Lerp(Color3.new(1, 1, 1), 0.7),
				material.Fabric
			)
			add(
				body,
				hand,
				Vector3.new(0.4, 0.4, 0.4),
				grip * CFrame.new(0, 0, -7.35),
				GOLD,
				material.SmoothPlastic
			)
		else
			add(
				body,
				hand,
				Vector3.new(0.1, 0.34, 2.7),
				grip * CFrame.new(0, 0, -1.8),
				METAL,
				material.SmoothPlastic
			)
			add(
				body,
				hand,
				Vector3.new(0.24, 1.1, 0.22),
				grip * CFrame.new(0, 0, -0.42),
				GOLD,
				material.SmoothPlastic
			)
			add(body, hand, Vector3.new(0.2, 0.2, 0.9), grip, WOOD, material.SmoothPlastic)
		end
	end
	local arm = find(body, "LeftLowerArm", "Left Arm")
	if arm then
		local at = if arm.Name == "LeftLowerArm" then 0 else -0.45
		local aside = -arm.Size.X / character:GetScale() / 2 - 0.12
		add(
			body,
			arm,
			Vector3.new(0.18, 2.1, 1.7),
			CFrame.new(aside, at, 0),
			color:Lerp(DARK, 0.25),
			material.Wood
		)
		add(
			body,
			arm,
			Vector3.new(0.26, 0.6, 0.6),
			CFrame.new(aside - 0.05, at, 0),
			GOLD,
			material.SmoothPlastic
		)
	end
end

return Soldier
