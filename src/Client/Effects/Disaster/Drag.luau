--!strict
--[[
	Lets this player walk while something large pulls at them, such as the wind of a tornado.

	The server puts a constraint on the character that moves it, in an attachment with a name, and tells how strong the pull
	is in an attribute. What the player walks is added here, since only this device knows it without a delay.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)

--- What the server calls the attribute.
local PULL = "Pull"
--- What is left of the walking speed.
local WALKING = 0.9

--- The attachment is in the root part. With onlyWalking nobody is moved who stands still. Returns what ends it.
return function(attachmentName: string, onlyWalking: boolean?): () -> ()
	local scope = Scope.new()
	scope:Connect(RunService.PreSimulation, function()
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local attachment = root and root:FindFirstChild(attachmentName)
		local pusher = attachment and attachment:FindFirstChildOfClass("LinearVelocity")
		if attachment and pusher and humanoid then
			local pull = attachment:GetAttribute(PULL)
			if onlyWalking then
				-- Off, not at rest: something that they stand on could be moving.
				pusher.Enabled = typeof(pull) == "Vector3" and humanoid.MoveDirection.Magnitude > 0.1
			end
			pusher.VectorVelocity = (if typeof(pull) == "Vector3" then pull else Vector3.zero)
				+ humanoid.MoveDirection * humanoid.WalkSpeed * WALKING
		end
	end)
	return function()
		scope:Destroy()
	end
end
