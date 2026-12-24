--!strict
--[[
	A column of anything that scrolls when it doesn't fit. For long uniform lists use VirtualList.

		Scroller(scope, { Gap = 2, Padding = 4, Children = { ... }, Props = { Parent = page } })
]]

local Client = script.Parent.Parent
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local Theme = require(Client.Theme)

export type Options = {
	--- Between children and around them, in steps of 4 pixels. The scroll bar sits inside it.
	Gap: number?,
	Padding: number?,
	Children: { Instance }?,
	Props: New.Properties?,
}

--- Fills its parent unless Props has a Size.
return Theme.component("Scroller", function(scope: Scope.Scope, options: Options): ScrollingFrame
	local padding = options.Padding or 0
	local root: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "Scroller",
		Size = UDim2.fromScale(1, 1),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarImageColor3 = Theme.color("Faint"),
	}, options.Children, options.Props)
	Shape.padding(scope, padding, padding).Parent = root
	Shape.column(scope, options.Gap or 0).Parent = root
	return root
end)
