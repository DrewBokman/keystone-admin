--!strict
--[[
	What the player is using, as states: how they give input, how large the screen is, and what
	they asked Roblox for in its accessibility settings.
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Scope = require(script.Parent.Scope)
local State = require(script.Parent.State)

export type Input = "mouse" | "touch" | "gamepad"

--- A screen narrower or lower than this is a phone, whichever way it is held.
local COMPACT = 500

--- Lives as long as the client.
local scope = Scope.new()

local INPUTS: { [Enum.PreferredInput]: Input } = {
	[Enum.PreferredInput.Touch] = "touch",
	[Enum.PreferredInput.Gamepad] = "gamepad",
}

--- A state that follows a property of a service.
local function follow<T>(service: Instance, property: string, read: () -> T): State.State<T>
	local state = State.value(read())
	scope:Connect(service:GetPropertyChangedSignal(property :: any), function()
		state:set(read())
	end)
	return state
end

local Device = {}

--- What the player last used. Changes when they pick up something else. Typing on the on-screen
--- keyboard is still touch.
Device.Input = follow(UserInputService, "PreferredInput", function(): Input
	local input = INPUTS[UserInputService.PreferredInput]
	return input or if UserInputService.OnScreenKeyboardVisible then "touch" else "mouse"
end)

--- Size of the whole screen.
Device.Viewport = State.value(Vector2.new(1280, 720))

local cameraScope = scope:Child()
local function watchCamera()
	cameraScope:Clear()
	local camera = Workspace.CurrentCamera
	if camera then
		local function read()
			Device.Viewport:set(camera.ViewportSize)
		end
		cameraScope:Connect(camera:GetPropertyChangedSignal("ViewportSize"), read)
		read()
	end
end
scope:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), watchCamera)
watchCamera()

--- Whether the screen is as small as a phone's.
Device.Compact = State.computed(scope, { Device.Viewport }, function(size: Vector2)
	return math.min(size.X, size.Y) < COMPACT
end)

Device.ReducedMotion = follow(GuiService, "ReducedMotionEnabled", function()
	return GuiService.ReducedMotionEnabled
end)

--- Multiply the transparency of surfaces by this. 0 when the player wants them opaque.
Device.Transparency = follow(GuiService, "PreferredTransparency", function()
	return GuiService.PreferredTransparency
end)

local TEXT_SCALES = {
	[Enum.PreferredTextSize.Medium] = 1,
	[Enum.PreferredTextSize.Large] = 1.1,
	[Enum.PreferredTextSize.Larger] = 1.2,
	[Enum.PreferredTextSize.Largest] = 1.3,
}

--- Multiply text sizes by this.
Device.TextScale = follow(GuiService, "PreferredTextSize", function(): number
	return TEXT_SCALES[GuiService.PreferredTextSize] or 1
end)

--- Whether the window of the game is the one in use. Roblox may draw it less often while it isn't.
Device.Focused = State.value(true)
scope:Connect(UserInputService.WindowFocused, function()
	Device.Focused:set(true)
end)
scope:Connect(UserInputService.WindowFocusReleased, function()
	Device.Focused:set(false)
end)

--- The graphics quality that the player picked, from 1 to 10. 0 when Roblox picks it for them, which it does without
--- telling scripts what it is, and when it can't be read.
Device.Quality = State.value(0)

--- Whether the player picked the lowest graphics quality. Not known when Roblox picks it for them.
Device.LowQuality = State.value(false)

-- These settings aren't documented for scripts, so do without them if that ever fails.
pcall(function()
	local settings = UserSettings():GetService("UserGameSettings")
	local function read()
		local ok, level = pcall(function(): number
			return math.clamp(settings.SavedQualityLevel.Value, 0, 10)
		end)
		Device.Quality:set(if ok then level else 0)
		Device.LowQuality:set(ok and level == 1)
	end
	scope:Connect(settings:GetPropertyChangedSignal("SavedQualityLevel"), read)
	read()
end)

--- Height of the on-screen keyboard measured from the bottom of the screen, or 0 without one.
Device.KeyboardHeight = State.value(0)

--- The keyboard also goes away for a moment when a button is pressed or Return is typed in a text
--- box that takes it back right after. Windows shouldn't drop and jump up again.
local KEYBOARD_GRACE = 0.15

local keyboardScope = scope:Child()
local function readKeyboard()
	keyboardScope:Clear()
	if UserInputService.OnScreenKeyboardVisible then
		Device.KeyboardHeight:set(UserInputService.OnScreenKeyboardSize.Y)
	elseif Device.KeyboardHeight:get() > 0 then
		keyboardScope:Delay(KEYBOARD_GRACE, function()
			Device.KeyboardHeight:set(0)
		end)
	end
end
for _, property in { "OnScreenKeyboardVisible", "OnScreenKeyboardSize" } do
	scope:Connect(UserInputService:GetPropertyChangedSignal(property :: any), readKeyboard)
end
readKeyboard()

--- How many pixels at the bottom of a layer are under the on-screen keyboard.
function Device.coveredBy(keyboard: number, layer: LayerCollector): number
	if keyboard == 0 then
		return 0
	end
	-- AbsolutePosition starts below the top bar, the keyboard is measured from the whole screen.
	local bottom = layer.AbsolutePosition.Y + layer.AbsoluteSize.Y + GuiService:GetGuiInset().Y
	return math.clamp(bottom - (Device.Viewport:get().Y - keyboard), 0, layer.AbsoluteSize.Y)
end

return Device
