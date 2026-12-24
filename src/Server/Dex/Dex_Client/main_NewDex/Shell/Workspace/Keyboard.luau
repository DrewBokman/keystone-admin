--!nonstrict
-- Keeps the floating window that someone types in above the on-screen keyboard, and puts it back afterwards

local UserInputService = game:GetService("UserInputService")

local Types = require(script.Parent.Types)

-- Seconds the keyboard has to be gone: it also goes away for a moment when a text box takes the focus back
local GRACE = 0.15

local Keyboard = {}

--- The height that the keyboard covers at the bottom of the screen for a window: 0 unless it was raised
function Keyboard.covered(window: Types.Window): number
	return if window.Lowered then UserInputService.OnScreenKeyboardSize.Y else 0
end

--- Raises and lowers the windows of a Workspace, which places them. Lowered is where a raised window was.
function Keyboard.watch(scope, workspace: any, windows: { Types.Window })
	local function raise()
		local box = UserInputService:GetFocusedTextBox()
		for _, window in windows do
			local floats = window.Open:get() and not window.Docked:get() and window.FloatPosition
			if box and floats and box:IsDescendantOf(window.Frame) then
				window.Lowered = window.Lowered or window.FloatPosition
				workspace:Fit(window, window.Lowered)
			end
		end
	end
	local function lower()
		for _, window in windows do
			local position = window.Lowered
			window.Lowered = nil
			if position and window.Open:get() and not window.Docked:get() then
				workspace:Fit(window, position)
			end
		end
	end
	local function read()
		if UserInputService.OnScreenKeyboardVisible then
			raise()
			return
		end
		task.delay(GRACE, function()
			if not scope:IsDestroyed() and not UserInputService.OnScreenKeyboardVisible then
				lower()
			end
		end)
	end
	for _, property in { "OnScreenKeyboardVisible", "OnScreenKeyboardSize" } do
		scope:Connect(UserInputService:GetPropertyChangedSignal(property), read)
	end
	scope:Connect(UserInputService.TextBoxFocused, read)
end

return Keyboard
