--!strict
--- Finds the tool of one kind that the player has in their hand, also after they get another character. It is told by a part
--- that only such tools have. The scope that goes with it ends when the tool is put away.

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Scope = require(Client.Core.Scope)

return function(scope: Scope.Scope, marker: string, onHeld: (held: Scope.Scope, tool: Tool) -> ())
	local player = Players.LocalPlayer :: Player
	--- For the character that the player has now.
	local own = scope:Child()

	local function follow(character: Model)
		own:Clear()
		local held: { [Instance]: Scope.Scope } = {}
		local function look(child: Instance)
			if child:IsA("Tool") and not held[child] and child:FindFirstChild(Disguise.Get(marker)) then
				held[child] = own:Child()
				onHeld(held[child], child)
			end
		end
		own:Connect(character.ChildAdded, look)
		own:Connect(character.ChildRemoved, function(child)
			if held[child] then
				held[child]:Destroy()
				held[child] = nil
			end
		end)
		for _, child in character:GetChildren() do
			look(child)
		end
	end
	scope:Connect(player.CharacterAdded, follow)
	if player.Character then
		follow(player.Character)
	end
end
