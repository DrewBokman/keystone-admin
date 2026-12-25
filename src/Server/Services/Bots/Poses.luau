--!strict
--[[
	The animations of a bot's avatar, and the body that it gets while something holds it.

	Devices play everything else and turn heads, see Client/Effects/Horde. The script that every character has for that needs a
	player. What it would play is in it, though, also when somebody wears an animation pack, so Poses.Read takes that out of it
	before it is destroyed.
]]

local Server = script.Parent.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)

--- IDs of animations by what Roblox's own script calls them.
export type Set = { [string]: { string } }

local Poses = {}

--- What Roblox's scripts play for avatars without a pack. Every experience may.
local USUAL: { [string]: { R15: { number }, R6: { number } } } = {
	idle = { R15 = { 507766388, 507766666 }, R6 = { 180435571, 180435792 } },
	walk = { R15 = { 507777826 }, R6 = { 180426354 } },
	run = { R15 = { 507767714 }, R6 = { 180426354 } },
	jump = { R15 = { 507765000 }, R6 = { 125750702 } },
	fall = { R15 = { 507767968 }, R6 = { 180436148 } },
	climb = { R15 = { 507765644 }, R6 = { 180436334 } },
	sit = { R15 = { 507768133 }, R6 = { 178130996 } },
	wave = { R15 = { 507770239 }, R6 = { 128777973 } },
	point = { R15 = { 507770453 }, R6 = { 128853357 } },
	cheer = { R15 = { 507770677 }, R6 = { 129423030 } },
	laugh = { R15 = { 507770818 }, R6 = { 129423131 } },
	dance = { R15 = { 507771019 }, R6 = { 182435998 } },
	dance2 = { R15 = { 507776043 }, R6 = { 182436842 } },
	dance3 = { R15 = { 507777268 }, R6 = { 182436935 } },
}
--- Studs from which the tag can be read, its height, and its width: for each letter, at both ends, and at most. The same as in
--- Client/Effects/Horde.
local TAG_DISTANCE, TAG_HEIGHT, TAG_LETTER, TAG_SIDES, TAG_WIDEST = 70, 0.75, 0.27, 0.6, 7

--- Takes the animations out of the script of a character.
function Poses.Read(container: Instance, into: Set)
	for _, folder in container:GetChildren() do
		if not USUAL[folder.Name] then
			continue
		end
		local ids: { string } = {}
		for _, animation in folder:GetChildren() do
			if animation:IsA("Animation") and animation.AnimationId ~= "" then
				table.insert(ids, animation.AnimationId)
			end
		end
		if #ids > 0 then
			into[folder.Name] = ids
		end
	end
end

--- Everything that a bot can do, with the usual animations for what its avatar has none of its own for.
function Poses.Complete(set: Set, isR15: boolean): Set
	local all: Set = {}
	for name, usual in USUAL do
		local ids: { string } = {}
		for index, id in if isR15 then usual.R15 else usual.R6 do
			ids[index] = `rbxassetid://{id}`
		end
		all[name] = set[name] or ids
	end
	return all
end

--- Lets a body that is in the world play one of them, and returns the track.
function Poses.Play(parts: Characters.Parts, set: Set, name: string): AnimationTrack
	local animator = parts.Humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = parts.Humanoid
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = set[name][1]
	local track = (animator :: Animator):LoadAnimation(animation)
	animation:Destroy()
	track.Looped = true
	track.Priority = Enum.AnimationPriority.Movement
	track:Play(0)
	return track
end

--- The tag, which nobody can take for that of a player: those have no background.
function Poses.Tag(parts: Characters.Parts, text: string, scale: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = Disguise.Get("KeystoneBotTag")
	local head = parts.Character:FindFirstChild("Head")
	gui.Adornee = if head and head:IsA("BasePart") then head else parts.Root
	-- About as wide as the text. Wider letters are drawn smaller.
	local width = math.clamp((utf8.len(text) or #text) * TAG_LETTER + TAG_SIDES, 2, TAG_WIDEST)
	gui.Size = UDim2.fromScale(width * scale, TAG_HEIGHT * scale)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 1.8 * scale, 0)
	gui.MaxDistance = TAG_DISTANCE
	gui.LightInfluence = 0
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(14, 22, 34)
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
	label.TextColor3 = Color3.fromRGB(172, 226, 255)
	label.TextScaled = true
	label.Parent = back
	back.Parent = gui
	gui.Parent = parts.Character
end

return Poses
