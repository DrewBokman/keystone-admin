--!strict
--[[
	Lets this player walk while the wind of a tornado pulls at them.

	The server puts a constraint on the character that moves it with the wind, and tells how strong it is in an
	attribute. What the player walks is added here, since only this device knows it without a delay.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Client = script.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Scope = require(Client.Core.Scope)

--- What Server/Services/Whirl calls them.
local WIND_NAME, PULL = Disguise.Get("KeystoneWind"), "Pull"
--- What is left of the walking speed.
local WALKING = 0.9

return function(_params: { [string]: any }): () -> ()
	local scope = Scope.new()
	scope:Connect(RunService.PreSimulation, function()
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local attachment = root and root:FindFirstChild(WIND_NAME)
		local pusher = attachment and attachment:FindFirstChildOfClass("LinearVelocity")
		if attachment and pusher and humanoid then
			local pull = attachment:GetAttribute(PULL)
			pusher.VectorVelocity = (if typeof(pull) == "Vector3" then pull else Vector3.zero)
				+ humanoid.MoveDirection * humanoid.WalkSpeed * WALKING
		end
	end)
	return function()
		scope:Destroy()
	end
end
