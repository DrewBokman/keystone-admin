--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Menu = {}

function Menu.start(push: RemoteEvent, request: RemoteFunction)
	local screen = Instance.new("ScreenGui")
	screen.Name = "Menu"
	screen.ResetOnSpawn = false

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 40)
	panel.Size = UDim2.fromOffset(300, 200)
	panel.BackgroundColor3 = Color3.fromRGB(20, 30, 40)
	panel.Parent = screen

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = panel

	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.Size = UDim2.new(1, 0, 0, 30)
	input.Text = ""
	input.ClearTextOnFocus = false
	input.Parent = panel

	local button = Instance.new("TextButton")
	button.Name = "Greet"
	button.Size = UDim2.new(1, 0, 0, 30)
	button.LayoutOrder = 1
	button.Text = "Greet"
	button.Parent = panel

	local result = Instance.new("TextLabel")
	result.Name = "Result"
	result.Size = UDim2.fromScale(1, 0)
	result.AutomaticSize = Enum.AutomaticSize.Y
	result.LayoutOrder = 2
	result.TextWrapped = true
	result.TextSize = 14
	result.FontFace = Font.fromEnum(Enum.Font.BuilderSans)
	result.Text = ""
	result.Parent = panel

	screen.Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui")

	push.OnClientEvent:Connect(function(kind, data)
		result.Text = `{kind} {data.limit}`
	end)
	button.Activated:Connect(function()
		result.Text = request:InvokeServer("greet")
	end)
	button.MouseEnter:Connect(function()
		TweenService:Create(button, TweenInfo.new(0.2), { BackgroundTransparency = 0.5 }):Play()
	end)
	input.FocusLost:Connect(function(submitted)
		if submitted then
			result.Text = `submitted {input.Text}`
			input.Text = ""
		end
	end)
	UserInputService.InputBegan:Connect(function(object, processed)
		if object.KeyCode == Enum.KeyCode.M and not processed then
			screen.Enabled = not screen.Enabled
		end
	end)
end

return Menu
