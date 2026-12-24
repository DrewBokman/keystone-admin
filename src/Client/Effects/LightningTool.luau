--!strict
--[[
	Tells the server where the player aims with their lightning staff, when they click, tap or pull the trigger. What comes
	of it is decided there, see Server/Services/LightningTool.

	Params: Cooldown, the seconds that the staff takes to charge. The server knows better when that is over. Here it only
	saves requests that would be refused.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Net = require(Client.Stores.Net)
local Scope = require(Client.Core.Scope)

--- Seconds until the next try after one that was refused.
local AGAIN = 0.3

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	--- For the character that the player has now.
	local own = scope:Child()
	local player = Players.LocalPlayer :: Player
	--- Where the screen was last touched, apart from buttons and sticks.
	local touched: Vector2? = nil
	local readyAt = 0

	--- From the camera through what the player points at. A gamepad aims with the middle of the screen.
	local function aim(): Ray?
		local camera = Workspace.CurrentCamera
		if not camera then
			return nil
		end
		local input = Device.Input:get()
		if input == "touch" and touched then
			return camera:ScreenPointToRay(touched.X, touched.Y)
		elseif input == "mouse" then
			local point = UserInputService:GetMouseLocation()
			return camera:ViewportPointToRay(point.X, point.Y)
		end
		local middle = camera.ViewportSize / 2
		return camera:ViewportPointToRay(middle.X, middle.Y)
	end

	local function strike()
		local ray = aim()
		if not ray or os.clock() < readyAt then
			return
		end
		readyAt = os.clock() + params.Cooldown
		if not Net.Strike(ray.Origin, ray.Direction) then
			readyAt = os.clock() + AGAIN
		end
	end

	local function follow(character: Model)
		own:Clear()
		local known: { [Instance]: boolean } = {}
		local function look(child: Instance)
			if
				child:IsA("Tool")
				and not known[child]
				and child:FindFirstChild(Disguise.Get("KeystoneOrb"))
			then
				known[child] = true
				own:Connect(child.Activated, function()
					-- The touch behind it may only be told right after.
					task.defer(strike)
				end)
			end
		end
		own:Connect(character.ChildAdded, look)
		for _, child in character:GetChildren() do
			look(child)
		end
	end

	scope:Connect(UserInputService.InputBegan, function(input: InputObject, isProcessed: boolean)
		if input.UserInputType == Enum.UserInputType.Touch and not isProcessed then
			touched = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
	scope:Connect(player.CharacterAdded, follow)
	if player.Character then
		follow(player.Character)
	end
	return function()
		scope:Destroy()
	end
end
