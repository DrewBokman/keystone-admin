--!nonstrict
--- What the shared code editor needs to look like the rest of Dex. See Shared/CodeEditor.

local Dex = script:FindFirstAncestor("main_NewDex") :: any

local Corner = require(Dex.Components.Corner)
local Input = require(Dex.Core.Input)
local New = require(Dex.Core.New)
local State = require(Dex.Core.State)
local Theme = require(Dex.Theme)

local COLORS = {
	Background = "Field",
	Gutter = "Surface",
	Edge = "BorderSubtle",
	Bar = "Border",
	Line = "Hover",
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

return {
	New = New,
	State = State,
	Color = function(name: string)
		return Theme.color(COLORS[name])
	end,
	Restyled = { Theme.Mode },
	Mono = { Font = Enum.Font.Code },
	Small = { Font = Theme.Font },
	TextSize = State.value(Theme.Text.Body),
	SmallSize = State.value(Theme.Text.Small),
	Corner = function(scope, object: GuiObject, border: boolean)
		Corner(scope, object, if border then "Medium" else "Small", if border then "BorderSubtle" else nil)
	end,
	IsCtrlDown = Input.isCtrlDown,
}
