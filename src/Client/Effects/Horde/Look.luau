--!strict
--[[
	Colours of what stands for a bot from afar, and the tag over those that are near.
]]

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)

local rgb = Color3.fromRGB

local Look = {
	--- One whose look isn't known yet.
	UNKNOWN = rgb(138, 142, 150),
	--- Clothes whose colours a script can't see: those with a picture on them, and layered ones.
	SHIRT = rgb(82, 92, 112),
	PANTS = rgb(52, 58, 74),
	--- For a body that doesn't say.
	SKIN = rgb(214, 172, 140),
	--- The face of a simple head. It comes with Roblox.
	FACE = "rbxasset://textures/face.png",
}

--- Studs from which the tag can be read, in a crowd and otherwise: a hundred of them over each other say nothing. Then its height, and its width: for each letter, at both ends, at least and at most.
local TAG_CROWDED, TAG_DISTANCE = 25, 70
local TAG_HEIGHT, TAG_LETTER, TAG_SIDES, TAG_LEAST, TAG_WIDEST = 0.75, 0.27, 0.6, 2, 7
--- Studs from the middle of the head to that of the tag.
local TAG_OVER = 1.8

--- The tag, which nobody can take for that of a player: those have no background.
function Look.Tag(text: string, scale: number): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = Disguise.Get("KeystoneBotTag")
	-- About as wide as the text. Wider letters are drawn smaller.
	local width = math.clamp((utf8.len(text) or #text) * TAG_LETTER + TAG_SIDES, TAG_LEAST, TAG_WIDEST)
	gui.Size = UDim2.fromScale(width * scale, TAG_HEIGHT * scale)
	gui.StudsOffsetWorldSpace = Vector3.new(0, TAG_OVER * scale, 0)
	gui.MaxDistance = TAG_DISTANCE
	gui.LightInfluence = 0
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = rgb(14, 22, 34)
	back.BackgroundTransparency = 0.35
	back.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = back
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1 - TAG_SIDES / width * 0.8, 0.7)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.BuilderSansBold
	label.Text = text
	label.TextColor3 = rgb(172, 226, 255)
	label.TextScaled = true
	label.Parent = back
	back.Parent = gui
	return gui
end

--- Sets from how far a tag can be read, by whether there are many bots around.
function Look.SetCrowded(tag: BillboardGui, isCrowded: boolean)
	tag.MaxDistance = if isCrowded then TAG_CROWDED else TAG_DISTANCE
end

return Look
