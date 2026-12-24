--!strict
--[[
	What code printed and answered, oldest first, in a list that stays at its end. Errors have their line,
	and pressing them goes there.

	All of it is plain text. Some of it comes from other people's devices.
]]

local Client = script.Parent.Parent.Parent.Parent
local Code = require(Client.Stores.Code)
local Each = require(Client.Core.Each)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Scroller = require(Client.Components.Scroller)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Lines: State.State<{ Code.Line }>,
	--- Goes to a line of the code. Errors can't be pressed without it.
	OnLine: ((line: number) -> ())?,
	--- As high as its lines, instead of scrolling within its size.
	Fit: boolean?,
	Props: New.Properties?,
}

local COLORS: { [string]: string } =
	{ error = "Danger", warn = "Warning", result = "Accent", note = "Secondary" }
--- What a line starts with, so that its kind doesn't depend on its colour.
local MARKS: { [string]: string } = { error = "Error", warn = "Warning", result = "Result" }

local function row(scope: Scope.Scope, options: Options, line: Code.Line, order: number): GuiObject
	local onLine = options.OnLine
	local target = if onLine then line.Line else nil
	local color = COLORS[line.Kind] or "Text"
	local mark = MARKS[line.Kind]
	if mark and line.Line then
		mark = `Line {line.Line}`
	end
	if line.From then
		mark = if mark then `{line.From}, {string.lower(mark)}` else line.From
	end
	local root: GuiObject = New(scope, if target then "TextButton" else "Frame", {
		Name = line.Kind,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		On = if target and onLine
			then {
				Activated = function()
					onLine(target)
				end,
			}
			else nil,
	})
	if target then
		(root :: TextButton).SelectionImageObject = Shape.selection(scope, "Chip")
		Interaction.wash(scope, root :: TextButton)
	end
	-- What a button adds to itself isn't part of the row.
	New(scope, "Frame", {
		Name = "Row",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	}, {
		Shape.padding(scope, 0.75, 2),
		Shape.row(scope, 2, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		Label(scope, {
			Text = mark or "",
			Size = "Small",
			Font = "Medium",
			Color = color,
			Props = { Name = "Mark", LayoutOrder = 1, Visible = mark ~= nil },
		}) :: Instance,
		New(scope, "Frame", { Name = "Text", LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Label(scope, {
				Text = line.Text,
				Size = "Small",
				Font = "Mono",
				Color = if line.Kind == "result" then "Text" else color,
				Wrapped = true,
			}) :: Instance,
		}),
	})
	return root
end

return function(scope: Scope.Scope, options: Options): GuiObject
	local root: GuiObject
	if options.Fit then
		root = New(scope, "Frame", {
			Name = "Output",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			BackgroundColor3 = Theme.color("Raised"),
			BackgroundTransparency = 0,
		}, {
			Shape.corner(scope, "Control"),
			Shape.padding(scope, 1.5, 1),
			Shape.column(scope, 0),
		}, options.Props)
	else
		local scroller: ScrollingFrame
		--- Whoever scrolled up to read something isn't pulled away from it.
		local isAtEnd = true
		scroller = Scroller(scope, {
			Padding = 1,
			Props = {
				Name = "Output",
				Changed = {
					CanvasPosition = function()
						local rest = scroller.AbsoluteCanvasSize.Y
							- scroller.AbsoluteWindowSize.Y
							- scroller.CanvasPosition.Y
						isAtEnd = rest < 24
					end,
					AbsoluteCanvasSize = function()
						if isAtEnd then
							local rest = scroller.AbsoluteCanvasSize.Y - scroller.AbsoluteWindowSize.Y
							scroller.CanvasPosition = Vector2.new(0, math.max(0, rest))
						end
					end,
				},
			},
		}) :: ScrollingFrame
		for name, value in options.Props or {} :: any do
			(scroller :: any)[name] = value
		end
		root = scroller
	end
	Each(scope, options.Lines, function(line: Code.Line)
		return line.Id
	end, function(entry)
		row(entry.Scope, options, entry.Item:get(), entry.Item:get().Id).Parent = root
		return nil
	end)
	return root
end
