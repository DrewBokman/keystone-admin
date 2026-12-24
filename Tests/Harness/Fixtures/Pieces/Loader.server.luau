--!strict
-- Gives every player scripts of their own in their PlayerGui, one of them in an Actor.
local Players = game:GetService("Players")

local function give(player: Player)
	local container = Instance.new("ScreenGui")
	container.Name = "Pieces"
	container.ResetOnSpawn = false
	container.Enabled = false
	for _, piece in script.Parent.Pieces:GetChildren() do
		piece:Clone().Parent = container
	end
	container.Parent = player:WaitForChild("PlayerGui")
end

Players.PlayerAdded:Connect(give)
for _, player in Players:GetPlayers() do
	give(player)
end
