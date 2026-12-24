--!nonstrict
--- What the shared code editor needs to look like the rest of Dex. See Shared/CodeEditor.

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Dex = script:FindFirstAncestor("main_NewDex") :: any

local Corner = require(Dex.Components.Corner)
local Input = require(Dex.Core.Input)
local Interaction = require(Dex.Components.Interaction)
local New = require(Dex.Core.New)
local Scope = require(Dex.Core.Scope)
local State = require(Dex.Core.State)
local Theme = require(Dex.Theme)

local COLORS = {
	Background = "Field",
	Gutter = "Surface",
	Edge = "BorderSubtle",
	Bar = "Border",
	Popup = "SurfaceRaised",
	PopupEdge = "Border",
	Selected = "Selected",
	Text = "Text",
	Dim = "TextDisabled",
	Muted = "TextMuted",
	Error = "Danger",
	Warning = "Warning",
	Info = "Info",
	Keyword = "CodeKeyword",
	Global = "CodeGlobal",
	Call = "CodeCall",
	String = "CodeString",
	Number = "CodeNumber",
	Comment = "CodeComment",
}

--- Rows of suggestions that a finger can hit.
local TOUCH_ROW = 40
local BAR = 8
local TOUCH_BAR = 4
local isTouch = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

local always = Scope.new()
--- The line that the caret is on. In the light theme what is hovered is too close to the background to see.
local line = State.computed(
	always,
	{ Theme.Mode, Theme.color("Hover"), Theme.color("Press") },
	function(mode, hover, press)
		return if mode == "Light" then press else hover
	end
)

return {
	New = New,
	State = State,
	Color = function(name: string)
		return if name == "Line" then line else Theme.color(COLORS[name])
	end,
	LineTransparency = State.computed(always, { Theme.Mode }, function(mode)
		return if mode == "Light" then 0.3 else 0.5
	end),
	Restyled = { Theme.Mode },
	Mono = { Font = Enum.Font.Code },
	Small = { Font = Theme.Font },
	Bold = { Font = Theme.FontBold },
	TextSize = State.value(Theme.Text.Body),
	SmallSize = State.value(Theme.Text.Small),
	Corner = function(scope, object: GuiObject, edge: string?)
		Corner(scope, object, if edge then "Medium" else "Small", if edge then COLORS[edge] else nil)
	end,
	Hover = Interaction,
	IsCtrlDown = Input.isCtrlDown,
	IsShiftDown = Input.isShiftDown,
	RowHeight = if isTouch then TOUCH_ROW else nil,
	ScrollBar = if isTouch then TOUCH_BAR else BAR,
	GetBottom = function(): number
		local camera = Workspace.CurrentCamera
		local keyboard = if UserInputService.OnScreenKeyboardVisible
			then UserInputService.OnScreenKeyboardSize.Y
			else 0
		return if camera then camera.ViewportSize.Y - GuiService:GetGuiInset().Y - keyboard else math.huge
	end,
}
