--!strict
--- What the shared code editor needs to look like the rest of Keystone. See Shared/CodeEditor.

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local Interaction = require(Client.Components.Interaction)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

local COLORS: { [string]: string } = {
	Background = "Raised",
	Gutter = "Raised",
	Edge = "Line",
	Bar = "Faint",
	Line = "Hover",
	Popup = "Raised",
	PopupEdge = "Line",
	Selected = "Selected",
	Text = "Text",
	Dim = "SyntaxGhost",
	Muted = "Secondary",
	Error = "Danger",
	Warning = "Warning",
	Info = "SyntaxPlayer",
	Keyword = "SyntaxSelector",
	Global = "SyntaxPlayer",
	Call = "Accent",
	String = "Success",
	Number = "SyntaxValue",
	Comment = "SyntaxGhost",
}

--- Seconds without a change of colour before code is painted again. Themes fade into each other.
local SETTLE = 0.3
--- Rows of suggestions that a finger can hit.
local TOUCH_ROW = 40
local BAR = 8
local TOUCH_BAR = 4

--- Ctrl, and the command key of a Mac.
local CONTROL = {
	Enum.KeyCode.LeftControl,
	Enum.KeyCode.RightControl,
	Enum.KeyCode.LeftSuper,
	Enum.KeyCode.RightSuper,
	Enum.KeyCode.LeftMeta,
	Enum.KeyCode.RightMeta,
}

local function isAnyDown(keys: { Enum.KeyCode }): boolean
	for _, key in keys do
		if UserInputService:IsKeyDown(key) then
			return true
		end
	end
	return false
end

local always = Scope.new()
local restyled = State.value(0)
local settle = always:Child()
for _, name in COLORS do
	always:Add(Theme.color(name):onChange(function()
		settle:Clear()
		settle:Delay(SETTLE, function()
			restyled:set(restyled:get() + 1)
		end)
	end))
end

local Kit = {}

--- Layer is what suggestions lie in.
function Kit.new(layer: ScreenGui): any
	return {
		New = New,
		State = State,
		Color = function(name: string)
			return Theme.color(COLORS[name])
		end,
		Restyled = { restyled },
		Mono = { FontFace = Theme.font("Mono") },
		Small = { FontFace = Theme.font("Regular") },
		Bold = { FontFace = Theme.font("SemiBold") },
		TextSize = Theme.textSize("Small"),
		SmallSize = Theme.textSize("Tiny"),
		Corner = function(scope: Scope.Scope, object: GuiObject, edge: string?)
			Shape.corner(scope, if edge then "Control" else "Chip").Parent = object
			if edge then
				Shape.stroke(scope, Theme.color(COLORS[edge])).Parent = object
			end
		end,
		Hover = Interaction.wash,
		IsCtrlDown = function(): boolean
			return isAnyDown(CONTROL)
		end,
		IsShiftDown = function(): boolean
			return isAnyDown({ Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift })
		end,
		PlainGutter = true,
		RowHeight = if Device.Input:get() == "touch" then TOUCH_ROW else nil,
		ScrollBar = if Device.Input:get() == "touch" then TOUCH_BAR else BAR,
		GetBottom = function(): number
			return layer.AbsoluteSize.Y - Device.coveredBy(Device.KeyboardHeight:get(), layer)
		end,
	}
end

return Kit
