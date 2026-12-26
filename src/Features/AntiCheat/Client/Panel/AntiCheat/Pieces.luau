--!strict
--- Small pieces that the details on this page share.

local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Context = require("@Client/Apps/Panel/Context")
local Device = require("@Client/Core/Device")
local Icon = require("@Client/Components/Icon")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local New = require("@Client/Core/New")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")

type Scope = Scope.Scope

local Pieces = {}

--- A raised card. Everything in it is below one another.
function Pieces.Card(scope: Scope, parent: Instance, order: State.Can<number>, extra: New.Properties?): Frame
	return New(scope, "Frame", {
		Name = "Card",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Parent = parent,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 3, 3.5),
		Shape.column(scope, 2),
	}, extra)
end

--- Text that wraps, for a card or a section.
function Pieces.Text(
	scope: Scope,
	parent: Instance,
	order: number,
	text: State.Can<string>,
	color: string?,
	extra: New.Properties?
): TextLabel
	local properties: New.Properties = { LayoutOrder = order, Parent = parent }
	for name, value in extra or {} do
		properties[name] = value
	end
	return Label(scope, {
		Text = text,
		Color = color,
		Size = if color == "Secondary" then "Small" else nil,
		Wrapped = true,
		Props = properties,
	})
end

--- A line with an icon in front of a text that wraps.
function Pieces.Point(
	scope: Scope,
	parent: Instance,
	order: State.Can<number>,
	icon: Icon.Name,
	color: string,
	text: State.Can<string>
): Frame
	return New(scope, "Frame", {
		Name = "Point",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Shape.row(scope, 2.5, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", { Name = "Mark", LayoutOrder = 1, Size = UDim2.fromOffset(16, 20) }, {
			Icon(scope, {
				Name = icon,
				Color = Theme.color(color),
				Props = { Position = UDim2.fromOffset(0, 2) },
			}) :: Instance,
		}),
		New(scope, "Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Label(scope, { Text = text, Wrapped = true, Props = { Name = "Text" } }) :: Instance,
		}),
	})
end

--- A row of buttons that wraps.
function Pieces.Buttons(
	scope: Scope,
	parent: Instance,
	order: number,
	buttons: { Instance },
	extra: New.Properties?
): Frame
	local row: Frame = New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, buttons, extra)
	Shape.row(scope, 2, { Wraps = true }).Parent = row
	return row
end

--- Runs a line of commands that changes something about the anti-cheat, and shows what became of it.
function Pieces.Run(line: string, from: Vector2?)
	task.spawn(function()
		if Runner.Run(line, from) then
			AntiCheat.Refresh()
		end
	end)
end

--- Whether this player may use a command, for buttons that would run it.
function Pieces.CanUse(scope: Scope, name: string): State.State<boolean>
	return State.computed(scope, { Session.Catalog }, function()
		return Session.CanUse(name)
	end)
end

--- Where the search field of a list goes. On a low screen the headline is at the left of it.
function Pieces.Search(scope: Scope, context: Context.Context, parent: Instance): New.Properties
	local props = ListPage.Field(scope, context, parent)
	local isShared = State.computed(scope, { context.Low, Device.KeyboardHeight }, function(isLow, keyboard)
		return isLow and keyboard == 0
	end)
	props.Position = State.computed(scope, { isShared }, function(shared)
		return if shared then UDim2.new(0.5, 4, 0, 0) else UDim2.fromOffset(12, 0)
	end)
	props.Size = State.computed(scope, { isShared, Theme.Control }, function(shared, height)
		return if shared then UDim2.new(0.5, -16, 0, height) else UDim2.new(1, -24, 0, height)
	end)
	return props
end

return Pieces
