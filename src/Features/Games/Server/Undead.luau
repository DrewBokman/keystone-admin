--!strict
--[[
	What somebody looks like as one of the undead: greenish gray skin, clothes that have been in the ground, and pale eyes that glow in
	the dark. For the bots of ;zombies and for players who were caught. Only colors, nothing of an avatar is taken away.

		Undead.Dress(body, 3)               -- for good, for a body that nobody else needs
		Looks.Change(layer, Undead.Changes(parts, 3, Looks.Original))   -- for a while

		Undead.Turn(player, 3)              -- a player, until Undead.Return, with the way that they hold themselves
		Undead.Return(player)

	The number is any that is the same for the same one. Not everybody gets the same tone.
]]

local Workspace = game:GetService("Workspace")

local Audience = require("@Server/Services/Audience")
local Characters = require("@Server/Characters")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Looks = require("@Features/Looks/Server/Looks")

export type Change = { Instance: Instance, Property: string, Value: any }

local rgb = Color3.fromRGB
--- What skin turns into.
local TONES = { rgb(130, 156, 112), rgb(116, 144, 130), rgb(146, 154, 108), rgb(112, 134, 104) }
--- How much of its own color skin loses, and clothes, and how dark both get.
local SKIN, CLOTHES, DARK = 0.86, 0.5, 0.72
--- How different a part of a body is from the head, by red, green and blue, that isn't skin.
local PAINTED = 0.3
--- What dirt looks like, which clothes turn into.
local DIRT = rgb(112, 112, 88)
--- How much taller than its part the head of an older body is drawn.
local OLD_HEAD = 1.25
local EYES = rgb(226, 255, 150)
local BODY_COLORS =
	{ "HeadColor3", "TorsoColor3", "LeftArmColor3", "RightArmColor3", "LeftLegColor3", "RightLegColor3" }

--- What a player who was turned has.
local EFFECT = "Undead"
--- Everybody who was, for all devices: who, and the server time at which they fell. Client/Effects/Shamble draws how they move.
type Turned = { UserId: number, At: number }
local turned: { Turned } = {}
local audience = Audience.new("Shamble", { Turned = turned }, function()
	return #turned > 0
end)

local Undead = {}

local function lightOf(color: Color3): number
	return color.R * 0.3 + color.G * 0.59 + color.B * 0.11
end

--- Pale people get lighter undead than dark ones, so that they can still be told apart.
local function skin(color: Color3, tone: Color3): Color3
	local light = 0.62 + 0.5 * lightOf(color)
	local goal =
		Color3.new(math.min(tone.R * light, 1), math.min(tone.G * light, 1), math.min(tone.B * light, 1))
	return color:Lerp(goal, SKIN)
end

--- The same for something that is worn. What is white gets dirty, and nothing stays bright.
local function worn(color: Color3): Color3
	local gray = lightOf(color)
	local dull =
		color:Lerp(Color3.new(gray * DIRT.R * 1.9, gray * DIRT.G * 1.9, gray * DIRT.B * 1.9), CLOTHES)
	return Color3.new(dull.R * DARK, dull.G * DARK, dull.B * DARK)
end

--- What has to change on somebody. GetOriginal says what a property is without other effects, or leave it out.
function Undead.Changes(
	parts: Characters.Parts,
	seed: number,
	getOriginal: ((instance: Instance, property: string) -> any)?
): { Change }
	local changes: { Change } = {}
	local tone = TONES[seed % #TONES + 1]
	local function set(instance: Instance, property: string, turn: (color: Color3) -> Color3)
		local now = if getOriginal then getOriginal(instance, property) else (instance :: any)[property]
		table.insert(changes, { Instance = instance, Property = property, Value = turn(now) })
	end
	local head = parts.Character:FindFirstChild("Head")
	local face = if not head or not head:IsA("BasePart")
		then nil
		elseif getOriginal then getOriginal(head, "Color")
		else head.Color
	--- What has a color far from that of the head is painted like clothes, as on bodies that wear none.
	local function toSkin(color: Color3): Color3
		local isPainted = face
			and Vector3.new(color.R - face.R, color.G - face.G, color.B - face.B).Magnitude > PAINTED
		return if isPainted then worn(color) else skin(color, tone)
	end
	--- A picture is multiplied with the color of what shows it, where that has one.
	local function cover(instance: Instance)
		if instance:IsA("SpecialMesh") then
			local now: Vector3 = if getOriginal
				then getOriginal(instance, "VertexColor")
				else instance.VertexColor
			local color = worn(Color3.new(now.X, now.Y, now.Z))
			table.insert(changes, {
				Instance = instance,
				Property = "VertexColor",
				Value = Vector3.new(color.R, color.G, color.B),
			})
		elseif instance:IsA("SurfaceAppearance") then
			set(instance, "Color", worn)
		elseif instance:IsA("Decal") then
			set(instance, "Color3", worn)
		end
	end
	for _, child in parts.Character:GetChildren() do
		if child:IsA("BodyColors") then
			for _, property in BODY_COLORS do
				set(child, property, toSkin)
			end
		elseif child:IsA("Clothing") or child:IsA("ShirtGraphic") then
			set(child, "Color3", worn)
		elseif child:IsA("BasePart") and child ~= parts.Root then
			set(child, "Color", toSkin)
			for _, instance in child:GetChildren() do
				cover(instance)
			end
		elseif child:IsA("Accoutrement") then
			for _, instance in child:GetDescendants() do
				if instance:IsA("BasePart") then
					set(instance, "Color", worn)
				else
					cover(instance)
				end
			end
		end
	end
	return changes
end

--- Makes two glowing eyes that hang on a head, and returns everything that was added for that. They are something worn, of a kind
--- that devices leave away from afar. Nothing without a head.
function Undead.AddEyes(parts: Characters.Parts): { Instance }
	local head = parts.Character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return {}
	end
	-- The head of an older body is a block that is wider than what is drawn, which is a mesh and somewhat taller.
	local mesh = head:FindFirstChildOfClass("SpecialMesh")
	-- A head that is larger for a while enlarges whatever is on it by itself.
	local stretch = if not mesh
		then 1
		elseif mesh.MeshType == Enum.MeshType.Head then Looks.Original(mesh, "Scale").Y
		elseif head.Size.X > head.Size.Z * 1.5 then OLD_HEAD
		else 1
	local tall = head.Size.Y * stretch
	local front = head:FindFirstChild("FaceFrontAttachment")
	local deep = if front and front:IsA("Attachment") then math.abs(front.Position.Z) else tall / 2
	local added: { Instance } = {}
	-- Roblox hangs up what is worn by an attachment that both have. Without one it would put it on top of the head.
	local hook: Attachment
	if front and front:IsA("Attachment") then
		hook = front
	else
		hook = Instance.new("Attachment")
		hook.Name = Disguise.Draw("Hook")
		hook.Parent = head
		table.insert(added, hook)
	end
	for _, side in { -1, 1 } do
		local accessory = Instance.new("Accessory")
		accessory.Name = Disguise.Draw("Eye")
		accessory.AccessoryType = Enum.AccessoryType.Eyelash
		local handle = Instance.new("Part")
		handle.Name = "Handle"
		handle.Shape = Enum.PartType.Ball
		handle.Size = Vector3.one * tall * 0.13
		handle.Color = EYES
		handle.Material = Enum.Material.Neon
		handle.CastShadow = false
		handle.CanCollide = false
		handle.CanTouch = false
		handle.CanQuery = false
		handle.Massless = true
		-- A little sunk in, where the eyes of most faces are.
		local at = CFrame.new(side * tall * 0.17, tall * 0.12, -deep * 0.93)
		handle.CFrame = head.CFrame * at
		local weld = Instance.new("Weld")
		weld.Name = "AccessoryWeld"
		weld.Part0, weld.Part1 = head, handle
		weld.C0 = at
		weld.Parent = handle
		local own = Instance.new("Attachment")
		own.Name = hook.Name
		own.CFrame = at:Inverse() * hook.CFrame
		own.Parent = handle
		handle.Parent = accessory
		accessory.Parent = parts.Character
		table.insert(added, accessory)
	end
	return added
end

--- Turns a body into one of them for good.
function Undead.Dress(parts: Characters.Parts, seed: number)
	for _, change in Undead.Changes(parts, seed) do
		(change.Instance :: any)[change.Property] = change.Value
	end
	Undead.AddEyes(parts)
end

--- Takes somebody out of that list. Returns whether they were in it.
local function forget(userId: number): boolean
	for index, entry in turned do
		if entry.UserId == userId then
			table.remove(turned, index)
			return true
		end
	end
	return false
end

--- Turns a player into one of them until Return, also after they come back to life. Only how they look and hold themselves.
function Undead.Turn(player: Player, seed: number)
	Looks.Start(player, EFFECT, function(parts, layer)
		Looks.Change(layer, Undead.Changes(parts, seed, Looks.Original))
		for _, eye in Undead.AddEyes(parts) do
			table.insert(layer.Added, eye)
		end
	end)
	forget(player.UserId)
	table.insert(turned, { UserId = player.UserId, At = Workspace:GetServerTimeNow() })
	audience.Wake()
	audience.Send({ Turned = turned })
end

--- Makes a player themselves again.
function Undead.Return(player: Player)
	Effects.Stop(player, EFFECT)
	if forget(player.UserId) then
		audience.Send({ Turned = turned })
	end
end

return Undead
