--!strict
--- Lets the character pass through everything. It still stands on the ground while walking.

local RunService = game:GetService("RunService")

local Client = script.Parent.Parent
local LocalCharacter = require(Client.LocalCharacter)

return function(_params: { [string]: any }): () -> ()
	return LocalCharacter.Watch(function(parts)
		local bodyParts: { [BasePart]: boolean } = {}
		--- Parts that collided before, so that only those do again afterwards.
		local solid: { [BasePart]: boolean } = {}

		local function add(instance: Instance)
			if instance:IsA("BasePart") then
				bodyParts[instance] = true
			end
		end
		local function remove(instance: Instance)
			if instance:IsA("BasePart") then
				bodyParts[instance] = nil
				if solid[instance] then
					solid[instance] = nil
					instance.CanCollide = true
				end
			end
		end

		for _, instance in parts.Character:GetDescendants() do
			add(instance)
		end
		local added = parts.Character.DescendantAdded:Connect(add)
		local removing = parts.Character.DescendantRemoving:Connect(remove)

		-- Humanoids make the head and torso collide again before every physics step.
		local stepping = RunService.PreSimulation:Connect(function()
			for part in bodyParts do
				if part.CanCollide then
					solid[part] = true
					part.CanCollide = false
				end
			end
		end)

		return function()
			stepping:Disconnect()
			added:Disconnect()
			removing:Disconnect()
			for part in solid do
				part.CanCollide = true
			end
		end
	end)
end
