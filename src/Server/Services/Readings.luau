--!strict
--- Measures characters on the server, where players can't change the result.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Characters = require(script.Parent.Parent.Characters)

--- Studs to look for ground below a character.
local GROUND_DISTANCE = 2000

--- Sizes of parts that don't say what theirs was before scaling.
local USUAL_SIZES: { [string]: Vector3 } = {
	HumanoidRootPart = Vector3.new(2, 2, 1),
}
local USUAL_R6_SIZES: { [string]: Vector3 } = {
	HumanoidRootPart = Vector3.new(2, 2, 1),
	Head = Vector3.new(2, 1, 1),
	Torso = Vector3.new(2, 2, 1),
	["Left Arm"] = Vector3.new(1, 2, 1),
	["Right Arm"] = Vector3.new(1, 2, 1),
	["Left Leg"] = Vector3.new(1, 2, 1),
	["Right Leg"] = Vector3.new(1, 2, 1),
}
--- How much further than the rest of the body a part has to be scaled up to count as enlarged.
--- Avatars differ in their proportions, but not by this much.
local ENLARGED = 1.6
--- Parts needed before their median says how large the whole character is.
local ENOUGH_PARTS = 5
--- Seconds for which the list of characters that rays pass through is used again.
local SOLID_SECONDS = 0.05

export type PartSize = { Size: Vector3, Enlarged: boolean }

local Readings = {}

local solidParams: RaycastParams? = nil
local solidSince = -math.huge

--- For rays that only hit what characters can stand on or run into. Shared by everyone who asks at
--- about the same time, so don't change it, and ask again for later rays.
function Readings.SolidParams(): RaycastParams
	if solidParams and os.clock() - solidSince < SOLID_SECONDS then
		return solidParams
	end
	local characters: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characters
	params.RespectCanCollide = true
	solidParams, solidSince = params, os.clock()
	return params
end

--- Studs from the middle of a character to the ground that it stands on.
function Readings.StandingHeight(parts: Characters.Parts): number
	local standing = parts.Root.Size.Y / 2 + parts.Humanoid.HipHeight
	-- R6 characters stand on their legs, on top of the hip height.
	local leg = parts.Character:FindFirstChild("Left Leg")
	if parts.Humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg:IsA("BasePart") then
		standing += leg.Size.Y
	end
	return standing
end

--- Studs between the feet and the ground, or nil with nothing below.
function Readings.HeightOverGround(parts: Characters.Parts, params: RaycastParams): number?
	local hit = Workspace:Raycast(parts.Root.Position, Vector3.new(0, -GROUND_DISTANCE, 0), params)
	if not hit then
		return nil
	end
	return math.max(0, parts.Root.Position.Y - hit.Position.Y - Readings.StandingHeight(parts))
end

--- The largest ratio between two sizes along any axis.
local function growth(size: Vector3, usual: Vector3): number
	return math.max(size.X / usual.X, size.Y / usual.Y, size.Z / usual.Z)
end

--- The size of every body part, and whether it is much larger than fits the rest of the body.
function Readings.BodySizes(player: Player): { [string]: PartSize }
	local sizes: { [string]: PartSize } = {}
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return sizes
	end

	local usualSizes = if humanoid.RigType == Enum.HumanoidRigType.R6 then USUAL_R6_SIZES else USUAL_SIZES
	local ratios: { [string]: number } = {}
	local sorted: { number } = {}
	for _, part in character:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		local name, size = part.Name, part.Size
		if sizes[name] then
			continue
		end
		sizes[name] = { Size = size, Enlarged = false }
		-- Roblox keeps the size before scaling in the part.
		local original = part:FindFirstChild("OriginalSize")
		local usual = if original and original:IsA("Vector3Value") then original.Value else usualSizes[name]
		if usual and usual.X > 0 and usual.Y > 0 and usual.Z > 0 then
			ratios[name] = growth(size, usual)
			table.insert(sorted, ratios[name])
		end
	end

	table.sort(sorted)
	local whole = if #sorted >= ENOUGH_PARTS then sorted[math.ceil(#sorted / 2)] else character:GetScale()
	for name, ratio in ratios do
		sizes[name].Enlarged = ratio > whole * ENLARGED
	end
	return sizes
end

return Readings
