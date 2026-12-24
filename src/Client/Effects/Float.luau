--!strict
--- Puts invisible ground under the character, so it can walk on air. E raises it, Q lowers it.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local LocalCharacter = require(Client.LocalCharacter)
local MoveInput = require(Client.MoveInput)

--- Wide enough that a fast character doesn't run off it between two physics steps.
local PLATFORM_SIZE = Vector3.new(24, 1, 24)
--- Studs per second when raising or lowering.
local LIFT_SPEED = 20

local UP = { Enum.KeyCode.E, Enum.KeyCode.ButtonY }
local DOWN = { Enum.KeyCode.Q, Enum.KeyCode.ButtonB }

--- Distance from the centre of the root part to the ground while standing.
local function standingHeight(parts: LocalCharacter.Parts): number
	local height = parts.Root.Size.Y / 2 + parts.Humanoid.HipHeight
	-- R6 characters stand on their legs, on top of the hip height.
	local leg = parts.Character:FindFirstChild("Left Leg")
	if parts.Humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg:IsA("BasePart") then
		height += leg.Size.Y
	end
	return height
end

return function(_params: { [string]: any }): () -> ()
	return LocalCharacter.Watch(function(parts)
		local root = parts.Root
		local top = root.Position.Y - standingHeight(parts)

		-- Only this device has it, which is enough because it also simulates the character.
		local platform = Instance.new("Part")
		platform.Name = Disguise.Get("KeystoneFloat")
		platform.Anchored = true
		platform.Transparency = 1
		platform.Size = PLATFORM_SIZE

		local function place()
			platform.CFrame = CFrame.new(root.Position.X, top - PLATFORM_SIZE.Y / 2, root.Position.Z)
		end
		place()
		platform.Parent = Workspace

		local stepping = RunService.PreSimulation:Connect(function(delta: number)
			if not MoveInput.IsTaken() then
				top += MoveInput.GetAxis(UP, DOWN) * LIFT_SPEED * delta
			end
			place()
		end)

		return function()
			stepping:Disconnect()
			platform:Destroy()
		end
	end)
end
