--!strict
--- Where the player aims with a tool, as a ray from the camera: through the mouse, through where the screen was last touched,
--- or with a gamepad through the middle of the screen.

local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Scope = require(Client.Core.Scope)

--- With true a touch screen aims with its middle as well, for tools that are aimed by looking around.
export type Read = (atMiddle: boolean?) -> Ray?

return function(scope: Scope.Scope): Read
	--- Where the screen was last touched, apart from buttons and sticks.
	local touched: Vector2? = nil
	scope:Connect(UserInputService.InputBegan, function(input: InputObject, isProcessed: boolean)
		if input.UserInputType == Enum.UserInputType.Touch and not isProcessed then
			touched = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
	return function(atMiddle)
		local camera = Workspace.CurrentCamera
		if not camera then
			return nil
		end
		local input = Device.Input:get()
		if input == "touch" and touched and not atMiddle then
			return camera:ScreenPointToRay(touched.X, touched.Y)
		elseif input == "mouse" then
			local point = UserInputService:GetMouseLocation()
			return camera:ViewportPointToRay(point.X, point.Y)
		end
		local middle = camera.ViewportSize / 2
		return camera:ViewportPointToRay(middle.X, middle.Y)
	end
end
