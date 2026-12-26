--!strict
--[[
	The two kinds of bodies that Roblox has: R15 with fifteen parts, and the older R6 with six. Whatever Keystone makes has to be of the
	kind that the people of the experience have.

		Bodies.Kind()                -- for somebody who is nobody in particular
		Bodies.IsOld(humanoid)       -- whether somebody has six parts
		Bodies.CopyOld(parts)        -- another one of somebody with six parts, as they look without any effects
		Bodies.Dress(parts, copy)    -- makes somebody with six parts look like such a copy again
		Bodies.ScaleTo(model, 2)     -- the size of somebody, for whoever changes that

	Somebody's copy always keeps their own kind, also where players can choose. For newer bodies Roblox knows everything itself, in their
	HumanoidDescription. For older ones it often knows nothing, since the experience has dressed them, so they are copied part by part.
]]

local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")

local Characters = require("../Characters")
local Invisible = require("./Invisible")
local Signal = require("@Shared/Signal")

--- What effects have done to somebody: what isn't theirs, and by instance what properties are without the effects.
export type Worn = {
	Added: { [Instance]: boolean },
	Originals: { [Instance]: { [string]: any } },
}

local OLD, NEW = Enum.HumanoidRigType.R6, Enum.HumanoidRigType.R15

local Bodies = {
	--- What the parts of an R6 body are called, apart from the root.
	OLD_LIMBS = { "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" },
	--- What parts of something are called on a copy that the experience has joined to somebody as a model of its own.
	PIECE = "Piece",
	--- Fires with a humanoid that Dress has just changed, so that effects on its looks are put on again.
	Dressed = Signal.new() :: Signal.Signal<Humanoid>,
}

--- The most parts of something that scripts of the experience have put on somebody, such as armor. Anything larger isn't something to
--- wear, and stays away as a whole.
local MOST_PIECES = 40

--- Seconds to wait at most for Roblox to dress somebody who has just come to life.
local DRESSING = 3

--- The colors of a body, by the property of BodyColors that Roblox takes them from.
local COLORS: { [string]: string } = {
	HeadColor3 = "Head",
	TorsoColor3 = "Torso",
	LeftArmColor3 = "Left Arm",
	RightArmColor3 = "Right Arm",
	LeftLegColor3 = "Left Leg",
	RightLegColor3 = "Right Leg",
}

--- What everybody had when somebody was last here.
local last: Enum.HumanoidRigType? = nil

--- Whoever changes how people look, and whoever stretches them.
local explainers: { (character: Model, worn: Worn) -> () } = {}
local looseners: { (character: Model) -> (() -> ())? } = {}

--- Characters that have been waited for once. Roblox never says of some that they are dressed.
local awaited: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

--- Things on people that don't belong to their looks.
local skipped: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

--- Lets something that changes how people look say what it has changed, whenever somebody is copied.
function Bodies.Explain(explain: (character: Model, worn: Worn) -> ())
	table.insert(explainers, explain)
end

--- Says of something that is put on somebody for a while that copies of them don't have it.
function Bodies.Skip(instance: Instance)
	skipped[instance] = true
end

--- Lets something that has stretched a body take that back around every change of its size. Loosen does that and returns what puts it
--- on again, or nil when there is nothing. Roblox remembers what a body was like at first, and goes back to that.
function Bodies.BeforeScaling(loosen: (character: Model) -> (() -> ())?)
	table.insert(looseners, loosen)
end

--- Runs something that changes the size of somebody, or builds their body anew.
function Bodies.Unstretched(character: Model, change: () -> ())
	local tighten: { () -> () } = {}
	for _, loosen in looseners do
		local back = loosen(character)
		if back then
			table.insert(tighten, back)
		end
	end
	local ok, problem = pcall(change)
	for _, back in tighten do
		back()
	end
	if not ok then
		error(problem, 0)
	end
end

--- Scales somebody around where they are. 1 is the size that they came in.
function Bodies.ScaleTo(character: Model, scale: number)
	Bodies.Unstretched(character, function()
		character:ScaleTo(scale)
	end)
end

--- Whether somebody has six parts.
function Bodies.IsOld(humanoid: Humanoid): boolean
	return humanoid.RigType == OLD
end

--[[
	The kind of body that belongs into this experience: what most of those have who are here. Roblox doesn't let scripts read the setting
	itself. While nobody has a character it is that of the experience's own StarterCharacter, or what people had before.
]]
function Bodies.Kind(): Enum.HumanoidRigType
	local old, new = 0, 0
	for _, player in Players:GetPlayers() do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			if Bodies.IsOld(humanoid) then
				old += 1
			else
				new += 1
			end
		end
	end
	if old + new > 0 then
		last = if old > new then OLD else NEW
		return last :: Enum.HumanoidRigType
	end
	local starter = StarterPlayer:FindFirstChild("StarterCharacter")
	local humanoid = starter and starter:FindFirstChildOfClass("Humanoid")
	return if humanoid then humanoid.RigType else last or NEW
end

------------------------------------------------------------------------------------- copying six parts

--- One end of a joint and what is on the other one, seen from there.
type Link = { To: BasePart, At: CFrame, Joint: Instance }

--- Both parts of whatever joins two, and where the second is from the first while nothing is moved.
local function endsOf(joint: Instance): (BasePart?, BasePart?, CFrame)
	if joint:IsA("JointInstance") then
		return joint.Part0, joint.Part1, joint.C0 * joint.C1:Inverse()
	elseif joint:IsA("WeldConstraint") then
		local first, second = joint.Part0, joint.Part1
		return first,
			second,
			if first and second then first.CFrame:ToObjectSpace(second.CFrame) else CFrame.identity
	elseif joint:IsA("AnimationConstraint") or joint:IsA("RigidConstraint") then
		local first, second = joint.Attachment0, joint.Attachment1
		if first and second then
			return first:FindFirstAncestorWhichIsA("BasePart"),
				second:FindFirstAncestorWhichIsA("BasePart"),
				first.CFrame * second.CFrame:Inverse()
		end
	end
	return nil, nil, CFrame.identity
end

--- Whether something in a part of the body belongs to how it looks or holds together.
local function isBody(instance: Instance): boolean
	return instance:IsA("DataModelMesh")
		or instance:IsA("Decal")
		or instance:IsA("SurfaceAppearance")
		or instance:IsA("Attachment")
		or instance:IsA("JointInstance")
		or instance:IsA("WeldConstraint")
		or instance:IsA("AnimationConstraint")
		or instance:IsA("BallSocketConstraint")
		or instance:IsA("RigidConstraint")
		or instance:IsA("FaceControls")
		or instance:IsA("BaseWrap")
end

local function isClothes(instance: Instance): boolean
	return instance:IsA("Clothing")
		or instance:IsA("ShirtGraphic")
		or instance:IsA("CharacterMesh")
		or instance:IsA("BodyColors")
end

--- By instance of a model the one that Clone made of it.
local function pair(own: Instance, copy: Instance, into: { [Instance]: Instance })
	into[own] = copy
	local copies = copy:GetChildren()
	local index = 0
	for _, child in own:GetChildren() do
		-- Clone leaves out the others.
		if child.Archivable then
			index += 1
			local twin = copies[index]
			if twin and twin.ClassName == child.ClassName then
				pair(child, twin, into)
			end
		end
	end
end

--- Takes everything back on a fresh copy that effects have changed on whom it was made of.
local function clean(character: Model, model: Model)
	local worn: Worn = { Added = {}, Originals = Invisible.Originals(character) }
	for _, explain in explainers do
		explain(character, worn)
	end
	local twins: { [Instance]: Instance } = {}
	pair(character, model, twins)
	for instance, originals in worn.Originals do
		local parent = originals.Parent
		if parent and not twins[instance] and twins[parent] then
			-- An effect has taken it out.
			local twin = instance:Clone()
			if twin then
				twin.Parent = twins[parent]
				twins[instance] = twin
			end
		end
	end
	-- BodyColors first, because Roblox colors the parts of the body after them at once.
	for _, isColors in { true, false } do
		for instance, originals in worn.Originals do
			local twin: any = twins[instance]
			for property, value in if twin and instance:IsA("BodyColors") == isColors then originals else {} do
				if property ~= "Parent" then
					twin[property] = value
				end
			end
		end
	end
	for instance, twin in twins do
		if worn.Added[instance] or skipped[instance] then
			twin:Destroy()
		end
	end
end

--- Takes away what isn't part of how somebody looks, such as tools, scripts, effects and whatever hangs on them.
local function strip(model: Model)
	local function bare(part: BasePart)
		for _, instance in part:GetChildren() do
			if not isBody(instance) then
				instance:Destroy()
			elseif instance:IsA("Attachment") then
				instance:ClearAllChildren()
			end
		end
	end
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") then
			bare(child)
		elseif child:IsA("Model") and not child:IsA("BackpackItem") then
			-- Such as armor, which many experiences weld on in a model of its own. Whoever draws a body looks for parts right in it.
			local pieces: { BasePart } = {}
			for _, instance in child:GetDescendants() do
				if instance:IsA("BasePart") then
					table.insert(pieces, instance)
				end
			end
			for _, piece in if #pieces <= MOST_PIECES then pieces else {} do
				piece.Name = Bodies.PIECE
				piece.Parent = model
			end
			for _, piece in pieces do
				bare(piece)
			end
			child:Destroy()
		elseif not child:IsA("Accoutrement") and not isClothes(child) then
			child:Destroy()
		end
	end
end

--- Puts every part to where the joints hold it while nothing is moved, and takes away what isn't joined to the body, as well as joints
--- that lead nowhere. Returns by part whether it is held. With keepsAll, limbs that aren't joined stay as well, where they are.
local function straighten(model: Model, root: BasePart, keepsAll: boolean?): { [BasePart]: boolean }
	local links: { [BasePart]: { Link } } = {}
	for _, joint in model:GetDescendants() do
		local isJoint = joint:IsA("JointInstance") or joint:IsA("WeldConstraint") or joint:IsA("Constraint")
		if not isJoint then
			continue
		end
		local first, second, at = endsOf(joint)
		if first and second and first:IsDescendantOf(model) and second:IsDescendantOf(model) then
			links[first], links[second] = links[first] or {}, links[second] or {}
			table.insert(links[first], { To = second, At = at, Joint = joint })
			table.insert(links[second], { To = first, At = at:Inverse(), Joint = joint })
			if joint:IsA("Motor6D") or joint:IsA("AnimationConstraint") then
				-- Experiences that let people fall down limply turn these off for that time.
				joint.Enabled = true
			end
		elseif not joint:IsA("BallSocketConstraint") then
			joint:Destroy()
		end
	end
	local head = model:FindFirstChild("Head")
	-- What is worn without a joint of its own, by where it is from the head.
	local loose: { [BasePart]: CFrame } = {}
	for _, child in model:GetChildren() do
		local handle = if child:IsA("Accoutrement") then child:FindFirstChild("Handle") else nil
		if handle and handle:IsA("BasePart") and not links[handle] and head and head:IsA("BasePart") then
			loose[handle] = head.CFrame:ToObjectSpace(handle.CFrame)
		end
	end
	local held: { [BasePart]: boolean } = {}
	local function hold(first: BasePart)
		held[first] = true
		local waiting = { first }
		while #waiting > 0 do
			local part = table.remove(waiting) :: BasePart
			for _, link in links[part] or {} do
				if not held[link.To] then
					held[link.To] = true
					link.To.CFrame = part.CFrame * link.At
					table.insert(waiting, link.To)
				end
			end
		end
	end
	hold(root)
	for _, name in if keepsAll then Bodies.OLD_LIMBS else {} do
		local limb = model:FindFirstChild(name)
		if limb and limb:IsA("BasePart") and not held[limb] then
			hold(limb)
		end
	end
	for handle, at in loose do
		held[handle] = true
		handle.CFrame = (head :: BasePart).CFrame * at
	end
	for _, instance in model:GetDescendants() do
		if instance:IsA("BasePart") and not held[instance] then
			instance:Destroy()
		end
	end
	return held
end

--- Roblox colors a body again whenever it gets BodyColors or a Humanoid. Scripts of the experience may have colored it differently
--- since, such as for a team, so the BodyColors of a copy say what can be seen.
local function keepColors(model: Model)
	local colors = model:FindFirstChildOfClass("BodyColors")
	for property, name in if colors then COLORS else {} do
		local limb = model:FindFirstChild(name)
		if limb and limb:IsA("BasePart") then
			(colors :: any)[property] = limb.Color
		end
	end
end

--- Takes away what scripts of the experience may tell people by, so that they don't take a copy for one.
local function unmark(model: Model)
	local all = model:GetDescendants()
	table.insert(all, model)
	for _, instance in all do
		for _, tag in instance:GetTags() do
			instance:RemoveTag(tag)
		end
		for name in instance:GetAttributes() do
			instance:SetAttribute(name, nil)
		end
	end
end

--- Waits until Roblox has dressed somebody who has just come to life, so that nobody is copied who isn't done yet. Yields then.
function Bodies.Await(character: Model)
	local player = Players:GetPlayerFromCharacter(character)
	if
		not player
		or awaited[character]
		or not player.CanLoadCharacterAppearance
		or StarterPlayer:FindFirstChild("StarterCharacter")
	then
		-- The experience does that itself.
		return
	end
	local deadline = os.clock() + DRESSING
	while player.Character == character and not player:HasAppearanceLoaded() and os.clock() < deadline do
		task.wait()
	end
	awaited[character] = true
end

--[[
	Makes another one of somebody with six parts, straight from the body that they have. So it has whatever the experience has dressed them
	in, which a HumanoidDescription doesn't know, and it doesn't take Roblox's answer. It isn't in the world, stands upright, and has a
	new Humanoid without any scripts. Nil when the body isn't whole, such as after death. A copy that is only for Dress can be made of
	it even then.
]]
function Bodies.CopyOld(parts: Characters.Parts, isForDress: boolean?): Characters.Parts?
	local character = parts.Character
	-- Clone returns nil for whatever isn't archivable, as the characters of players aren't.
	local wasArchivable = character.Archivable
	character.Archivable = true
	local model = character:Clone()
	character.Archivable = wasArchivable

	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil
	end
	clean(character, model)
	local old = model:FindFirstChildOfClass("Humanoid")
	local hipHeight = if old then old.HipHeight else 0
	strip(model)
	keepColors(model)
	if not isForDress then
		unmark(model)
	end
	model.PrimaryPart = root
	local held = straighten(model, root, isForDress)
	for _, name in Bodies.OLD_LIMBS do
		local part = model:FindFirstChild(name)
		-- Somebody without an arm has copies without one, unless it is only not joined to them right now.
		local isMissing = part == nil
			and (name == "Torso" or name == "Head" or character:FindFirstChild(name) ~= nil)
		if isMissing then
			model:Destroy()
			return nil
		end
	end
	for part in held do
		-- They may be frozen right now.
		part.Anchored = false
		part.AssemblyLinearVelocity, part.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
	end
	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = OLD
	humanoid.HipHeight = hipHeight
	-- Scripts of the experience may have given them joints of another kind, for which Roblox doesn't look.
	humanoid.RequiresNeck = false
	humanoid.Parent = model
	return { Character = model, Humanoid = humanoid, Root = root }
end

------------------------------------------------------------------------------------- dressing six parts

--- Whether something in a part of the body is only there to be seen.
local function isSkin(instance: Instance): boolean
	return instance:IsA("DataModelMesh") or instance:IsA("Decal") or instance:IsA("SurfaceAppearance")
end

--- Whether something in a character is worn, apart from what is in the parts of the body.
local function isWorn(instance: Instance): boolean
	return isClothes(instance) or instance:IsA("Accoutrement")
end

--- Lets the joints of something that is worn lead to the body that it gets on.
local function rejoin(accessory: Instance, from: Model, to: Model)
	local function twin(part: BasePart?): any
		local own = if part and part.Parent == from then to:FindFirstChild(part.Name) else nil
		return if own and own:IsA("BasePart") then own else part
	end
	for _, joint in accessory:GetDescendants() do
		if joint:IsA("JointInstance") or joint:IsA("WeldConstraint") then
			joint.Part0, joint.Part1 = twin(joint.Part0), twin(joint.Part1)
		end
	end
end

--- Puts something on somebody that has been cut out of a copy of them, where it was. Roblox joins it to them itself when it finds a
--- place for it, and must not find the old joint then.
local function wear(parts: Characters.Parts, accessory: Accoutrement)
	local handle = accessory:FindFirstChild("Handle")
	local old = if handle then handle:FindFirstChild("AccessoryWeld") else nil
	if old then
		old.Parent = nil
	end
	parts.Humanoid:AddAccessory(accessory :: any)
	if not handle or not old or not old:IsA("Weld") then
		return
	end
	local new = handle:FindFirstChild("AccessoryWeld")
	if not new then
		old.Parent = handle
		return
	elseif new:IsA("Weld") and new.Part0 == old.Part0 and new.Part1 == old.Part1 then
		-- The experience may have moved it.
		new.C0, new.C1 = old.C0, old.C1
	end
	old:Destroy()
end

--[[
	Makes somebody with six parts look like a copy that CopyOld made of them, down to clothes, face, colors and accessories, and leaves the
	copy as it is. Whatever they wear now is gone. Both have to have the same size, and the shape of the body isn't changed.
]]
function Bodies.Dress(parts: Characters.Parts, copy: Characters.Parts)
	local character, model = parts.Character, copy.Character
	for _, child in character:GetChildren() do
		if isWorn(child) then
			child:Destroy()
		end
	end
	for _, name in Bodies.OLD_LIMBS do
		local limb, like = character:FindFirstChild(name), model:FindFirstChild(name)
		if not limb or not like or not limb:IsA("BasePart") or not like:IsA("BasePart") then
			continue
		end
		for _, child in limb:GetChildren() do
			if isSkin(child) then
				child:Destroy()
			end
		end
		for _, child in like:GetChildren() do
			if isSkin(child) then
				child:Clone().Parent = limb
			end
		end
		limb.Material = like.Material
		if limb:IsA("MeshPart") and like:IsA("MeshPart") then
			limb.TextureID = like.TextureID
		end
	end
	for _, child in model:GetChildren() do
		if not isWorn(child) then
			continue
		end
		local own = child:Clone()
		if own:IsA("Accoutrement") then
			local handle, was = own:FindFirstChild("Handle"), copy.Root
			if handle and handle:IsA("BasePart") then
				handle.CFrame = parts.Root.CFrame * was.CFrame:ToObjectSpace(handle.CFrame)
			end
			rejoin(own, model, character)
			wear(parts, own)
		else
			own.Parent = character
		end
	end
	-- Last, because BodyColors have just colored them.
	for _, name in COLORS do
		local limb, like = character:FindFirstChild(name), model:FindFirstChild(name)
		if limb and like and limb:IsA("BasePart") and like:IsA("BasePart") then
			limb.Color = like.Color
		end
	end
	Bodies.Dressed:Fire(parts.Humanoid)
end

return Bodies
