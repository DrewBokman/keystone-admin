--!strict
--[[
	Shows in the world who is it, infected, frozen, a seeker or a zombie: an outline and a word over their head. Only those who play
	see it, and nothing about the character itself changes. Zombies see the living the same way, so that they find the last ones.

	In hide and seek walls cover it, and the names over the heads of those who hide are gone, since Roblox would show them.
	Nobody is told where somebody hides.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- Roles that everybody has to recognise.
local MARKED: { [string]: boolean } =
	{ it = true, infected = true, frozen = true, seeker = true, zombie = true }
--- Seconds between two looks for new characters.
local INTERVAL = 0.4
--- Outlines at a time. Roblox stops drawing them at some point, and the experience may have its own.
local MOST = 40

type Mark = { Scope: Scope.Scope, Role: string, Character: Model, Head: Instance? }

--- What the word is over. With streaming it is only there while they are close, and another one after that.
local function headOf(character: Model): Instance?
	return character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
end

return function(scope: Scope.Scope, view: State.State<GameTypes.View>, userId: number)
	local folder = New(scope, "Folder", { Name = "KeystoneRoles", Parent = Workspace })
	local marks: { [number]: Mark } = {}
	--- Humanoids whose names are hidden on this device, with what they had.
	local nameless: { [Humanoid]: Enum.HumanoidDisplayDistanceType } = {}

	local function mark(row: GameTypes.Row, character: Model)
		local own = scope:Child()
		local role = Say.Role(row)
		local isHiding = view:get().Kind == "hideandseek"
		New(own, "Highlight", {
			Name = "KeystoneOutline",
			Adornee = character,
			DepthMode = if isHiding
				then Enum.HighlightDepthMode.Occluded
				else Enum.HighlightDepthMode.AlwaysOnTop,
			FillColor = Theme.color(role.Color),
			OutlineColor = Theme.color(role.Color),
			FillTransparency = 0.8,
			OutlineTransparency = 0,
			Parent = folder,
		})
		local head = headOf(character)
		New(own, "BillboardGui", {
			Name = "KeystoneRole",
			Adornee = head,
			AlwaysOnTop = not isHiding,
			Size = UDim2.fromOffset(90, 24),
			-- Over the name.
			StudsOffsetWorldSpace = Vector3.new(0, 3.4, 0),
			ResetOnSpawn = false,
			Parent = folder,
		}, {
			New(own, "Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0, 1),
				BackgroundTransparency = 0,
				BackgroundColor3 = Theme.color(role.Color),
			}, {
				Shape.corner(own, "Round"),
				Shape.padding(own, 0, 2.5),
				Label(own, {
					Text = role.Label,
					Size = "Small",
					Font = "SemiBold",
					Color = "OnDanger",
					Props = { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1) },
				}) :: Instance,
			}),
		})
		marks[row.UserId] = { Scope = own, Role = row.Role, Character = character, Head = head }
	end

	local function hideName(character: Model)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid and not nameless[humanoid] then
			nameless[humanoid] = humanoid.DisplayDistanceType
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
	end
	local function showName(humanoid: Humanoid)
		local before = nameless[humanoid]
		nameless[humanoid] = nil
		if before and humanoid.DisplayDistanceType == Enum.HumanoidDisplayDistanceType.None then
			humanoid.DisplayDistanceType = before
		end
	end

	local function look()
		local now = view:get()
		local wanted: { [number]: { Row: GameTypes.Row, Character: Model } } = {}
		local hidden: { [Humanoid]: boolean } = {}
		local count = 0
		local isZombie = false
		for _, row in now.Rows do
			isZombie = isZombie or row.UserId == userId and row.Role == "zombie"
		end
		for _, row in if now.Phase == "over" then {} else now.Rows do
			local player = if row.UserId ~= userId then Players:GetPlayerByUserId(row.UserId) else nil
			local character = player and player.Character
			if not character then
				continue
			elseif (MARKED[row.Role] or isZombie and row.Role == "alive") and count < MOST then
				count += 1
				wanted[row.UserId] = { Row = row, Character = character }
			elseif row.Role == "hider" then
				hideName(character)
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					hidden[humanoid] = true
				end
			end
		end
		for humanoid in table.clone(nameless) do
			if not hidden[humanoid] then
				showName(humanoid)
			end
		end
		for id, has in table.clone(marks) do
			local want = wanted[id]
			if
				not want
				or want.Row.Role ~= has.Role
				or want.Character ~= has.Character
				or headOf(has.Character) ~= has.Head
			then
				marks[id] = nil
				has.Scope:Destroy()
			end
		end
		for id, want in wanted do
			if not marks[id] then
				mark(want.Row, want.Character)
			end
		end
	end
	scope:Add(function()
		for humanoid in table.clone(nameless) do
			showName(humanoid)
		end
	end)
	scope:Add(view:observe(look))
	scope:Add(task.spawn(function()
		while true do
			task.wait(INTERVAL)
			look()
		end
	end))
end
