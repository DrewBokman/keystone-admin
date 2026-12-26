--!strict
--[[
	The body of the giant of ;boss, on the server.

	It is made of the avatar of a player, and there are two of it. The look is what devices copy and draw, see Client/Effects/Boss. It
	lies where all of them can get it, and never moves. In the world the server only has boxes that nobody sees, a few times a second
	where the limbs are: they collide with nothing, but rays and touches find them. So a sword or a gun of the experience hits it
	like any other body with a Humanoid, and TakeHits says how much.

	Where the limbs are at a moment is worked out by Shared/BossTimeline, here as on every device.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local BossBody = require("@Features/Boss/Shared/BossBody")
local Bodies = require("@Server/Services/Bodies")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Disguise = require("@Shared/Disguise")
local Network = require("@Server/Network")
local Timeline = require("@Features/Boss/Shared/BossTimeline")

--- An avatar that can become a giant.
export type Avatar = { Parts: Characters.Parts, Skeleton: BossBody.Skeleton }

--- Where a body was at some moment.
export type Past = { Stand: CFrame, Places: { [string]: CFrame } }

export type Body = {
	Skeleton: BossBody.Skeleton,
	Size: number,
	--- What devices find the look by: the name of the folder that it is in, its own, and how many instances it has.
	Folder: string,
	Look: string,
	Count: number,
	--- Where it is now: the ground between its feet, and every part from there.
	Stand: CFrame,
	Places: { [string]: CFrame },
	--- Works out where it is so many seconds after an act began. Spot is what its beam hits.
	Update: (self: Body, act: Timeline.Act, t: number, spot: Vector3?) -> (),
	--- Puts the boxes to where it is.
	Move: (self: Body) -> (),
	--- How it stood so many seconds after an act began, for what somebody saw a moment ago. It is good until the next call.
	Past: (self: Body, act: Timeline.Act, t: number, spot: Vector3?) -> Past,
	--- Which part a ray hits and after how many studs, and where a weak spot is.
	Cast: (self: Body, past: Past, from: Vector3, way: Vector3, grow: number) -> (string?, number),
	WeakPlace: (self: Body, past: Past, index: number) -> Vector3,
	Eyes: (self: Body) -> Vector3,
	--- What tools of the experience have done to it since the last call, and who did when they say so.
	TakeHits: (self: Body) -> (number, Player?),
	--- Takes the boxes away, which ends that anything can hit it.
	Fade: (self: Body) -> (),
	Destroy: (self: Body) -> (),
}

local OLD, NEW = Enum.HumanoidRigType.R6, Enum.HumanoidRigType.R15
--- The limbs that have a box, the largest first. The others of a body with fifteen parts are too small to matter.
local BOXES = {
	"UpperTorso",
	"LowerTorso",
	"Head",
	"LeftUpperArm",
	"LeftLowerArm",
	"RightUpperArm",
	"RightLowerArm",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}
local OLD_BOXES = { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }
--- Health of the boxes, more than anything takes in one blow.
local HEALTH = 1e6
--- How transparent a part is at least that nobody sees.
local SEEN = 0.9
--- What skin and clothes turn into, and how much of their own colors stays.
local SHADE, KEEPS = Color3.fromRGB(58, 34, 54), 0.7

local BossAvatar = {}

--- Makes everything on it darker, as if it stood in a shadow of its own.
local function darken(model: Model)
	local function shade(color: Color3): Color3
		return SHADE:Lerp(color, KEEPS)
	end
	-- Roblox colors a body after its BodyColors as soon as those change. What its parts have been before counts.
	local colors: { [BasePart]: Color3 } = {}
	local list = model:GetDescendants()
	for _, instance in list do
		if instance:IsA("BasePart") then
			colors[instance] = shade(instance.Color)
		end
	end
	for _, instance in list do
		if instance:IsA("SurfaceAppearance") then
			instance.Color = shade(instance.Color)
		elseif instance:IsA("Clothing") or instance:IsA("ShirtGraphic") or instance:IsA("Decal") then
			(instance :: any).Color3 = shade((instance :: any).Color3)
		elseif instance:IsA("SpecialMesh") then
			local color = instance.VertexColor
			local dark = shade(Color3.new(color.X, color.Y, color.Z))
			instance.VertexColor = Vector3.new(dark.R, dark.G, dark.B)
		elseif instance:IsA("BodyColors") then
			for _, limb in { "Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
				local property = `{limb}Color3`
				(instance :: any)[property] = shade((instance :: any)[property])
			end
		end
	end
	for part, color in colors do
		part.Color = color
	end
end

--- What can become a giant of a body. Nil, and the body is gone, when it isn't whole.
local function take(parts: Characters.Parts?): Avatar?
	local skeleton = if parts then BossBody.Read(parts.Character) else nil
	if parts and skeleton then
		return { Parts = parts, Skeleton = skeleton }
	elseif parts then
		parts.Character:Destroy()
	end
	return nil
end

--- Whether anything of a body can be seen apart from what it wears. A script of the experience may have made them invisible, and nobody
--- could get out of the way of a giant like that.
local function isSeen(model: Model): boolean
	for _, part in model:GetDescendants() do
		if
			part:IsA("BasePart")
			and part.Name ~= "HumanoidRootPart"
			and part.Transparency < SEEN
			and not part:FindFirstAncestorWhichIsA("Accoutrement")
		then
			return true
		end
	end
	return false
end

--- The avatar of somebody who is here as they look now, or that of any user, with as many parts as people have in this experience.
--- Yields. Nil when Roblox doesn't give it out.
function BossAvatar.Load(player: Player?, userId: number): Avatar?
	local own = if player then Characters.Get(player) else nil
	local kind = Bodies.Kind()
	if own and kind == OLD and Bodies.IsOld(own.Humanoid) then
		-- As the experience has dressed them, which nobody else knows.
		local avatar = take(Copies.Build(own))
		if avatar and isSeen(avatar.Parts.Character) then
			return avatar
		elseif avatar then
			avatar.Parts.Character:Destroy()
		end
	end
	return take(Copies.BuildFrom(function()
		if own and own.Humanoid.RigType == NEW then
			return own.Humanoid:GetAppliedDescription()
		end
		-- What Roblox says about a body with six parts is often blank, but it knows the avatar of the user.
		local ok, description = pcall(Players.GetHumanoidDescriptionFromUserIdAsync, Players, userId)
		if ok then
			return description
		elseif own then
			return own.Humanoid:GetAppliedDescription()
		end
		error(description, 0)
	end, kind, 1))
end

--- The boxes, in a model that scripts take for a character.
local function makeBoxes(skeleton: BossBody.Skeleton): (Model, Humanoid, { BasePart }, { string })
	local model = Instance.new("Model")
	model.Name = Disguise.Get("KeystoneGiant")
	local boxes: { BasePart }, names: { string } = {}, {}
	for _, name in if skeleton.Old then OLD_BOXES else BOXES do
		if not skeleton.Sizes[name] then
			-- An avatar can lack an arm or a leg.
			continue
		end
		local box = Instance.new("Part")
		box.Name = name
		box.Size = skeleton.Sizes[name]
		box.Transparency = 1
		box.Anchored = true
		box.CanCollide = false
		box.CastShadow = false
		box.Massless = true
		box.Parent = model
		table.insert(boxes, box)
		table.insert(names, name)
	end
	local root = boxes[1]:Clone()
	root.Name = "HumanoidRootPart"
	root.Parent = model
	table.insert(boxes, root)
	table.insert(names, names[1])
	model.PrimaryPart = root
	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth, humanoid.Health = HEALTH, HEALTH
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.EvaluateStateMachine = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid.Parent = model
	return model, humanoid, boxes, names
end

local function enter(hull: Model)
	hull.Parent = Workspace
end

--- Grows an avatar to so many studs and puts it into the world, where nobody sees it until devices draw it.
function BossAvatar.Raise(avatar: Avatar, tall: number): Body
	local model = avatar.Parts.Character
	-- A copy of somebody has the size already that they have.
	model:ScaleTo(model:GetScale() * tall / avatar.Skeleton.Height)
	darken(model)
	local skeleton = BossBody.Read(model) :: BossBody.Skeleton
	model.Name = Disguise.Draw("Body")
	model.Archivable = true
	model:PivotTo(CFrame.identity)
	local folder = Instance.new("Folder")
	folder.Name = Disguise.Get("KeystoneGiant")
	model.Parent = folder
	folder.Parent = Network.GetFolder()

	local hull: Model?, humanoid, boxes, names = makeBoxes(skeleton)
	local pose = BossBody.Pose()
	local past: Past = { Stand = CFrame.identity, Places = {} }
	--- Who tools of the experience say has hit it.
	local function findOwner(): Player?
		local tag = humanoid:FindFirstChild("creator")
		local owner = if tag and tag:IsA("ObjectValue") then tag.Value else nil
		return if owner and owner:IsA("Player") then owner else nil
	end

	local body = {
		Skeleton = skeleton,
		Size = tall / Timeline.USUAL,
		Folder = folder.Name,
		Look = model.Name,
		Count = #model:GetDescendants(),
		Stand = CFrame.identity,
		Places = {} :: { [string]: CFrame },
	} :: any
	function body.Update(self: Body, act: Timeline.Act, t: number, spot: Vector3?)
		self.Stand = Timeline.Frame(act, t, self.Size)
		Timeline.Pose(act, t, act.At + t, skeleton.Leg, self.Size, spot, pose)
		BossBody.Place(skeleton, pose, self.Places)
	end
	function body.Move(self: Body)
		if not hull then
			return
		elseif humanoid.Parent ~= hull or not hull.Parent and not pcall(enter, hull) then
			-- Something of the experience has destroyed them, as many do with whatever touches the edge of a map.
			hull:Destroy()
			hull, humanoid, boxes, names = makeBoxes(skeleton)
			enter(hull :: Model)
		end
		local frames: { CFrame } = {}
		for index, name in names do
			frames[index] = self.Stand * self.Places[name]
		end
		Workspace:BulkMoveTo(boxes, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
	function body.Past(self: Body, act: Timeline.Act, t: number, spot: Vector3?): Past
		past.Stand = Timeline.Frame(act, t, self.Size)
		Timeline.Pose(act, t, act.At + t, skeleton.Leg, self.Size, spot, pose)
		BossBody.Place(skeleton, pose, past.Places)
		return past
	end
	function body.Cast(_: Body, at: Past, from: Vector3, way: Vector3, grow: number): (string?, number)
		return BossBody.Cast(skeleton, at.Places, at.Stand, from, way, grow)
	end
	function body.WeakPlace(_: Body, at: Past, index: number): Vector3
		return at.Stand * Timeline.Weak(index, skeleton, at.Places)
	end
	function body.Eyes(self: Body): Vector3
		return self.Stand * Timeline.Eyes(skeleton, self.Places)
	end
	function body.TakeHits(_: Body): (number, Player?)
		local lost = HEALTH - humanoid.Health
		if not hull or not (lost > 0.1) then
			return 0, nil
		end
		humanoid.MaxHealth, humanoid.Health = HEALTH, HEALTH
		return lost, findOwner()
	end
	function body.Fade(_: Body)
		if hull then
			hull:Destroy()
			hull = nil
		end
	end
	function body.Destroy(self: Body)
		self:Fade()
		folder:Destroy()
	end
	return body
end

return BossAvatar
