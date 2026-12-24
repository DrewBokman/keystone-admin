--!strict
--- Lets an effect run on this player's character and on every one they get after it.

local Players = game:GetService("Players")

export type Parts = { Character: Model, Humanoid: Humanoid, Root: BasePart }

--- Seconds to wait for a new character's parts to arrive.
local LOAD_TIMEOUT = 15

local LocalCharacter = {}

--- Calls attach with the current character and again after each respawn. What attach returns
--- is called when that character dies or is replaced, or when Watch's own result is called.
function LocalCharacter.Watch(attach: (parts: Parts) -> () -> ()): () -> ()
	local player = Players.LocalPlayer
	local stopped = false
	local detach: (() -> ())? = nil
	local died: RBXScriptConnection? = nil

	local function clear()
		if died then
			died:Disconnect()
			died = nil
		end
		local current = detach
		detach = nil
		if current then
			current()
		end
	end

	local function onCharacter(character: Model)
		clear()
		local root = character:WaitForChild("HumanoidRootPart", LOAD_TIMEOUT)
		local humanoid = character:WaitForChild("Humanoid", LOAD_TIMEOUT)
		if stopped or detach or player.Character ~= character then
			return
		end
		if not humanoid or not humanoid:IsA("Humanoid") or not root or not root:IsA("BasePart") then
			return
		end
		if humanoid.Health > 0 then
			detach = attach({ Character = character, Humanoid = humanoid, Root = root })
			died = humanoid.Died:Connect(clear)
		end
	end

	local added = player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end

	return function()
		stopped = true
		added:Disconnect()
		clear()
	end
end

return LocalCharacter
