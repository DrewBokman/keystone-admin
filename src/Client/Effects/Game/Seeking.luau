--!strict
--[[
	What a seeker has: clicks that find people, and the hints about where somebody hides.

	A click is only sent when somebody is about there and close enough. Whether that finds them is up to the server.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Aim = require(Client.Effects.Wield.Aim)
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Make = require(Client.Effects.Wield.Make)
local Motion = require(Client.Theme.Motion)
local Net = require(Client.Stores.Net)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- Studs next to a click in which somebody may be meant.
local NEXT_TO = 3.5
--- Seconds that a hint stays, and the radius and the height of its light.
local HINT_SECONDS, HINT_RADIUS, HINT_HEIGHT = 7, 20, 60

--- Whether somebody else is about where a ray goes, within reach.
local function isNearSomebody(ray: Ray): boolean
	local own = (Players.LocalPlayer :: Player).Character
	local root = own and own:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	for _, player in Players:GetPlayers() do
		local other = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if player ~= Players.LocalPlayer and other and other:IsA("BasePart") then
			local isClose = (other.Position - root.Position).Magnitude <= GameTypes.FIND_REACH + 2
			if isClose and ray:Distance(other.Position) <= NEXT_TO then
				return true
			end
		end
	end
	return false
end

--- Returns what shows hints.
return function(scope: Scope.Scope, canFind: State.State<boolean>): (places: { Vector3 }) -> ()
	local aim = Aim(scope)
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, isProcessed: boolean)
		local kind = input.UserInputType
		local isClick = kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.ButtonR2
		if isProcessed or not isClick or not canFind:get() then
			return
		end
		-- After Aim has noted where the finger is.
		task.defer(function()
			local ray = if canFind:get() and not scope:IsDestroyed() then aim() else nil
			if ray and isNearSomebody(ray) then
				Net.UseTool("find", { Origin = ray.Origin, Direction = ray.Direction.Unit })
			end
		end)
	end)

	return function(places)
		local own = scope:Child()
		local folder = New(own, "Folder", { Name = "KeystoneHints", Parent = Workspace })
		local opacity = Motion.fade(own, 0, { Speed = 8, Bounce = 0 })
		opacity:To(1)
		for _, place in places do
			local turned = CFrame.Angles(0, 0, math.pi / 2)
			for _, look in
				{
					{ Size = Vector3.new(0.3, 2 * HINT_RADIUS, 2 * HINT_RADIUS), Clear = 0.75, Up = -2.6 },
					{ Size = Vector3.new(HINT_HEIGHT, 1.6, 1.6), Clear = 0.45, Up = HINT_HEIGHT / 2 - 3 },
				}
			do
				Make.Part(own, {
					Name = "Hint",
					Shape = Enum.PartType.Cylinder,
					Material = Enum.Material.Neon,
					Color = Theme.color("Warning"),
					Size = look.Size,
					CFrame = CFrame.new(place + Vector3.new(0, look.Up, 0)) * turned,
					Transparency = State.computed(own, { opacity.Value }, function(value)
						return 1 - (1 - look.Clear) * value
					end),
					Parent = folder,
				})
			end
		end
		own:Delay(HINT_SECONDS, function()
			opacity:To(0)
			own:Delay(1, function()
				own:Destroy()
			end)
		end)
	end
end
