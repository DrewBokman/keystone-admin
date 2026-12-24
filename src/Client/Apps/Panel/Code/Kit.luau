--!strict
--- What the shared code editor needs to look like the rest of Keystone. See Shared/CodeEditor.

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent.Parent
local Device = require(Client.Core.Device)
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
		TextSize = Theme.textSize("Small"),
		SmallSize = Theme.textSize("Tiny"),
		Corner = function(scope: Scope.Scope, object: GuiObject, border: boolean)
			Shape.corner(scope, if border then "Control" else "Chip").Parent = object
			if border then
				Shape.stroke(scope).Parent = object
			end
		end,
		IsCtrlDown = function(): boolean
			return UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
		end,
		PlainGutter = true,
		RowHeight = if Device.Input:get() == "touch" then TOUCH_ROW else nil,
		GetBottom = function(): number
			return layer.AbsoluteSize.Y - Device.coveredBy(Device.KeyboardHeight:get(), layer)
		end,
	}
end

return Kit
