--!strict
--[[
	Makes the character slide: it takes a moment to get going, to turn and to stop.

	Only what the player wants is delayed, before Roblox's humanoid acts on it. The character
	therefore never goes faster than it can walk.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local LocalCharacter = require(Client.LocalCharacter)
local MoveInput = require(Client.MoveInput)

local RENDER_STEP = "KeystoneSlippery"
--- How quickly the character follows. Most of the way takes about 1.5 divided by this, in seconds.
local GRIP = 1.4
--- Slower than this part of the full speed, it stands still.
local STILL = 0.05

--- What the player wants, as a direction in the world and at most 1 long.
local function readWish(): Vector3
	local move = MoveInput.GetMove()
	local right = Workspace.CurrentCamera.CFrame.RightVector * Vector3.new(1, 0, 1)
	if right.Magnitude < 1e-3 then
		return Vector3.zero
	end
	right = right.Unit
	return right * move.X + Vector3.new(-right.Z, 0, right.X) * move.Z
end

return function(_params: { [string]: any }): () -> ()
	return LocalCharacter.Watch(function(parts)
		local humanoid = parts.Humanoid
		local sliding = Vector3.zero

		local function stop()
			if sliding ~= Vector3.zero then
				sliding = Vector3.zero
				humanoid:Move(sliding)
			end
		end

		-- Right after Roblox's control scripts, which tell the humanoid where to go every frame.
		RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Input.Value + 1, function(delta: number)
			if humanoid.PlatformStand or humanoid.SeatPart or MoveInput.IsTaken() then
				stop()
				return
			end
			local wish = readWish()
			sliding = sliding:Lerp(wish, 1 - math.exp(-GRIP * delta))
			if wish == Vector3.zero and sliding.Magnitude < STILL then
				-- Saying nothing at all leaves alone who walks somewhere by itself, as in a conga line.
				stop()
			else
				humanoid:Move(sliding)
			end
		end)

		return function()
			RunService:UnbindFromRenderStep(RENDER_STEP)
			stop()
		end
	end)
end
