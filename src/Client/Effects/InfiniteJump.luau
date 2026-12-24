--!strict
--- Lets the player jump again while in the air.

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent
local LocalCharacter = require(Client.LocalCharacter)

--- Seconds between jumps in the air. JumpRequest fires many times while the key is held.
local INTERVAL = 0.2

return function(_params: { [string]: any }): () -> ()
	return LocalCharacter.Watch(function(parts)
		local humanoid = parts.Humanoid
		local lastJump = 0
		local requested = UserInputService.JumpRequest:Connect(function()
			-- Jumps from the ground happen on their own and count for the interval too.
			local now = os.clock()
			if now - lastJump < INTERVAL then
				return
			end
			lastJump = now
			if humanoid:GetState() == Enum.HumanoidStateType.Freefall then
				humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			end
		end)
		return function()
			requested:Disconnect()
		end
	end)
end
