--!strict
--[[
	Makes the moment stand still on this device. The server and everybody else go on, so nothing here touches what they see.

		local freeze = Freeze(scope, { Parent = folder, Most = 40 })
		freeze.SetOthers(false)          -- without anybody else
		freeze.SetNames(true)            -- names above heads
		freeze.Pose("wave", 0.5)         -- one's own character, halfway through waving
		freeze.Face(position)            -- turns it to look there

	Of every character a copy is made that stands as they stand now. The real one can't be seen here until this ends.
	Sparks, smoke and fire stop where they are. What goes on: shows of commands, vehicles and other loose things, water,
	clouds, and what scripts of the experience move.

	Whoever can't be seen isn't copied, and stays as they are: staff who hide never get into a picture.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Keep = require(script.Parent.Parent.Lens.Keep)
local New = require(Client.Core.New)
local Poses = require(script.Parent.Poses)
local Scope = require(Client.Core.Scope)
local Unseen = require(script.Parent.Parent.Lens.Unseen)

export type Options = {
	Parent: Instance,
	--- Characters that are copied at most, the nearest first. The others go on.
	Most: number,
}

export type Freeze = {
	--- Where one's own character stood, or nil without one.
	Own: CFrame?,
	SetOthers: (areShown: boolean) -> (),
	SetNames: (areShown: boolean) -> (),
	--- "" is as they stood. Share is how far into the pose, from 0 to 1.
	Pose: (name: string, share: number) -> (),
	Face: (toward: Vector3) -> (),
	--- What rays should leave out, since the real ones are still there.
	GetHidden: () -> { Instance },
}

--- What would do something, make a sound or say something in a copy.
local ALIVE: { [string]: boolean } = {
	Script = true,
	LocalScript = true,
	ModuleScript = true,
	Sound = true,
	BillboardGui = true,
	SurfaceGui = true,
	ForceField = true,
	ProximityPrompt = true,
	ClickDetector = true,
	Highlight = true,
	ParticleEmitter = true,
	Trail = true,
}
--- The classes that move by themselves, with the property that stops them.
local MOVING: { [string]: string } = {
	ParticleEmitter = "TimeScale",
	Smoke = "TimeScale",
	Fire = "TimeScale",
	Sparkles = "TimeScale",
	Beam = "TextureSpeed",
}
--- Of those at most.
local MOST_EFFECTS = 1500
--- Studs from the camera beyond which nobody is copied.
local FAR = 600
--- Instances that the bots of commands can consist of to be copied. Copying more would take too long.
local MOST_OF_BOTS = 8000
--- The tag of what has a cape in it.
local CAPE = Disguise.Get("KeystoneCape")

type Found = { Character: Model, Distance: number }
type Body = {
	Copy: Model,
	--- What is over the head of a player, unless the experience shows no names.
	Name: string?,
}

--- Calls a function with everything in a character and what it became in the copy.
local function pair(real: Instance, made: Instance, use: (real: Instance, made: Instance) -> ())
	use(real, made)
	local from: { Instance } = {}
	for _, child in real:GetChildren() do
		-- Nothing else is copied.
		if child.Archivable then
			table.insert(from, child)
		end
	end
	local to = made:GetChildren()
	if #from == #to then
		for index, child in from do
			if child.ClassName == to[index].ClassName then
				pair(child, to[index], use)
			end
		end
	end
end

--- A copy of a character, or of a folder with many, that nothing in the experience knows and that does nothing. IsLoose
--- keeps its joints, so that it can be posed.
local function copy(source: Instance, isLoose: boolean): Instance?
	local wasArchivable = source.Archivable
	source.Archivable = true
	local ok, made = pcall(source.Clone, source)
	source.Archivable = wasArchivable
	if not ok or not made then
		return nil
	end
	pair(source, made, function(real, item)
		if real:IsA("Bone") and item:IsA("Bone") then
			-- Where animations have put them isn't part of a copy.
			item.Transform = real.Transform
		elseif real:IsA("BasePart") and item:IsA("BasePart") and not isLoose then
			item.CFrame = real.CFrame
		end
		if CollectionService:HasTag(real, CAPE) and real:FindFirstChildWhichIsA("MeshPart") then
			-- A smooth cape has its mesh over the strips that others see.
			for _, strip in item:GetChildren() do
				if strip:IsA("BasePart") and not strip:IsA("MeshPart") then
					strip.Transparency = 1
				end
			end
		end
	end)
	made.Name = "Copy"
	local all = made:GetDescendants()
	table.insert(all, made)
	for _, item in all do
		for _, tag in CollectionService:GetTags(item) do
			CollectionService:RemoveTag(item, tag)
		end
		local holds = item:IsA("JointInstance") or item:IsA("Constraint") or item:IsA("WeldConstraint")
		if ALIVE[item.ClassName] or (holds and not isLoose) then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored = not isLoose or item.Name == "HumanoidRootPart"
			item.CanCollide, item.CanTouch, item.CanQuery = false, false, true
			item.LocalTransparencyModifier = 0
			item.AssemblyLinearVelocity = Vector3.zero
			item.AssemblyAngularVelocity = Vector3.zero
		elseif item:IsA("Humanoid") then
			item.EvaluateStateMachine = false
			item.RequiresNeck = false
			item.BreakJointsOnDeath = false
			item.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			item.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		end
	end
	return made
end

return function(scope: Scope.Scope, options: Options): Freeze
	local own = Players.LocalPlayer :: Player
	local keep = Keep.new(scope)
	local bodies: { Body } = {}
	--- What can't be seen of the real ones, and how clear it would be otherwise.
	local hidden: { [Instance]: number } = {}
	local reals: { Instance } = {}

	--- Names and signs that belong to somebody.
	local function unname(item: Instance)
		if item:IsA("Humanoid") then
			keep.Hold(
				item,
				"DisplayDistanceType",
				Enum.HumanoidDisplayDistanceType.None,
				Unseen.Settle(item, "DisplayDistanceType", Enum.HumanoidDisplayDistanceType.None)
			)
		elseif
			item:IsA("BillboardGui")
			or item:IsA("SurfaceGui")
			or item:IsA("Highlight")
			or item:IsA("Trail")
		then
			keep.Hold(item, "Enabled", false, Unseen.Settle(item, "Enabled", false))
		elseif item:IsA("ForceField") then
			keep.Hold(item, "Visible", false, Unseen.Settle(item, "Visible", false))
		end
	end
	local function conceal(item: Instance)
		if item:IsA("BasePart") or item:IsA("Decal") then
			if hidden[item] == nil then
				hidden[item] = item.LocalTransparencyModifier
				item.LocalTransparencyModifier = 1
			end
		elseif item:IsA("Light") or item:IsA("Beam") then
			-- The copy has them as well.
			keep.Hold(item, "Enabled", false, Unseen.Settle(item, "Enabled", false))
		else
			unname(item)
		end
	end
	--- Takes somebody off this screen, or only their name.
	local function hide(character: Instance, onlyName: boolean?)
		local use = if onlyName then unname else conceal
		if not onlyName then
			table.insert(reals, character)
		end
		for _, item in character:GetDescendants() do
			use(item)
		end
		scope:Connect(character.DescendantAdded, use)
		scope:Connect(character.DescendantRemoving, function(item: Instance)
			local usual = hidden[item]
			if usual ~= nil then
				hidden[item] = nil
				(item :: any).LocalTransparencyModifier = usual
			end
		end)
	end
	scope:Add(function()
		for item, usual in hidden do
			(item :: any).LocalTransparencyModifier = usual
		end
	end)

	-- One look through the world for all of it, which can be large.
	local eye = Workspace.CurrentCamera.CFrame.Position
	local found: { Found } = {}
	local effects = 0
	local bots = Workspace:FindFirstChild(Disguise.Get("KeystoneBots"))
	for _, item in Workspace:GetDescendants() do
		local class = item.ClassName
		if MOVING[class] then
			if effects < MOST_EFFECTS then
				effects += 1
				keep.Hold(item, MOVING[class], 0)
			end
		elseif class == "Humanoid" and not (bots and item:IsDescendantOf(bots)) then
			local character = item.Parent
			if character and character:IsA("Model") and not Unseen.Is(character) then
				local distance = (character:GetPivot().Position - eye).Magnitude
				if distance <= FAR then
					table.insert(found, { Character = character, Distance = distance })
				end
			end
		end
	end
	local ownCharacter = own.Character
	table.sort(found, function(a: Found, b: Found)
		local isOwn = a.Character == ownCharacter
		if isOwn ~= (b.Character == ownCharacter) then
			return isOwn
		end
		return a.Distance < b.Distance
	end)

	local others: Model = New(scope, "Model", { Name = "Others", Parent = options.Parent })
	local ownCopy: Model? = nil
	--- Those of which there is a copy, or whose name is hidden at least.
	local done: { [Instance]: boolean } = {}
	for index = 1, math.min(#found, options.Most) do
		local character = found[index].Character
		local player = Players:GetPlayerFromCharacter(character)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local name: string? = nil
		if player and humanoid and humanoid.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
			-- The experience can call them something else.
			name = if humanoid.DisplayName ~= "" then humanoid.DisplayName else player.DisplayName
		end
		local made = copy(character, false) :: Model?
		if made then
			scope:Add(made)
			hide(character)
			done[character] = true
			if character == ownCharacter then
				ownCopy = made
				made.Parent = options.Parent
			else
				made.Parent = others
			end
			table.insert(bodies, { Copy = made, Name = name })
		end
	end
	if bots and #bots:GetDescendants() <= MOST_OF_BOTS then
		local made = copy(bots, false)
		if made then
			scope:Add(made)
			hide(bots)
			made.Parent = others
		end
	end

	-- Whoever comes back or joins wasn't there in that moment, and those who go on have no name in the picture.
	local function onPlayer(player: Player)
		local character = player.Character
		if character and not done[character] then
			hide(character, true)
		end
		scope:Connect(player.CharacterAdded, function(new: Model)
			if player ~= own then
				hide(new)
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	scope:Connect(Players.PlayerAdded, onPlayer)
	local bubbles = TextChatService:FindFirstChildOfClass("BubbleChatConfiguration")
	if bubbles then
		keep.Hold(bubbles, "Enabled", false)
	end
	-- The camera script shows one's own again and again, and others change it too.
	scope:Connect(RunService.PreRender, function()
		for item in hidden do
			local target = item :: any
			local now = target.LocalTransparencyModifier
			if now ~= 1 then
				hidden[item] = now
				target.LocalTransparencyModifier = 1
			end
		end
	end)

	local freeze = {} :: Freeze
	local ownRoot = ownCharacter and ownCharacter:FindFirstChild("HumanoidRootPart")
	freeze.Own = if ownRoot and ownRoot:IsA("BasePart") then ownRoot.CFrame else nil

	function freeze.SetOthers(areShown)
		others.Parent = if areShown then options.Parent else nil
	end
	function freeze.SetNames(areShown)
		for _, body in bodies do
			local humanoid = body.Copy:FindFirstChildOfClass("Humanoid")
			if humanoid and body.Name then
				humanoid.DisplayName = body.Name
				-- By how far it is from the camera, wherever one's own character is.
				humanoid.DisplayDistanceType = if areShown
					then Enum.HumanoidDisplayDistanceType.Subject
					else Enum.HumanoidDisplayDistanceType.None
				humanoid.NameDisplayDistance = 200
			end
		end
	end
	function freeze.GetHidden()
		return reals
	end

	--- A second copy of one's own character, which is made for the first pose.
	local posing: { Model: Model, Poses: Poses.Poses }? = nil
	local heading: CFrame? = nil
	local current, currentShare = "", 0
	local function turn(model: Model)
		if heading then
			model:PivotTo(heading)
		end
	end
	function freeze.Pose(name, share)
		local still = ownCopy
		if not still or not ownCharacter then
			return
		end
		current, currentShare = name, share
		if name ~= "" and not posing then
			local made = copy(ownCharacter :: Model, true) :: Model?
			if not made then
				return
			end
			scope:Add(made)
			local place = freeze.Own
			local root = made:FindFirstChild("HumanoidRootPart")
			if place and root and root:IsA("BasePart") then
				root.CFrame = place
			end
			made.Parent = options.Parent
			posing = { Model = made, Poses = Poses.new(scope, made) }
		end
		if posing then
			posing.Model.Parent = if name ~= "" then options.Parent else nil
			still.Parent = if name ~= "" then nil else options.Parent
			if name ~= "" then
				turn(posing.Model)
				posing.Poses.Show(name, share)
			end
		end
	end
	function freeze.Face(toward)
		local place, still = freeze.Own, ownCopy
		if not place or not still then
			return
		end
		local flat = Vector3.new(toward.X - place.X, 0, toward.Z - place.Z)
		if flat.Magnitude < 0.5 then
			return
		end
		-- The pivot of a character is its root.
		heading = CFrame.lookAlong(place.Position, flat)
		turn(still)
		if posing then
			turn(posing.Model)
			posing.Poses.Show(current, currentShare)
		end
	end
	return freeze
end
