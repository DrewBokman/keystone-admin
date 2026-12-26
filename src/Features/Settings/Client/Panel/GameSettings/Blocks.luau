--!strict
--- Small pieces that the pages about settings are made of.

local Context = require("@Client/Apps/Panel/Context")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local TextHeight = require("@Client/Core/TextHeight")
local Theme = require("@Client/Theme")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")

type Scope = Scope.Scope

local Blocks = {}

--- Contents don't get wider than this, so that a control stays near the text it belongs to.
Blocks.MAX_WIDTH = 640

--- Settings as they are at the moment, for a page that only exists while there are any. Goes by the last ones while
--- the page leaves after they were cleared.
function Blocks.View(scope: Scope): State.State<Values.View>
	local last = GameSettings.View:get() :: Values.View
	return State.computed(scope, { GameSettings.View }, function(view: Values.View?): Values.View
		last = view or last
		return last
	end)
end

--- Something worked out from the settings, and from names that arrive later.
function Blocks.From<T>(
	scope: Scope,
	view: State.State<Values.View>,
	compute: (view: Values.View) -> T
): State.State<T>
	return State.computed(scope, { view, GameSettings.Names }, compute)
end

export type ProseOptions = {
	Size: string?,
	Color: (string | State.State<Color3>)?,
	Font: string?,
	Visible: State.Can<boolean>?,
}

--- Text that wraps and is never cut off.
function Blocks.Prose(
	scope: Scope,
	parent: Instance,
	order: number,
	text: State.Can<string>,
	options: ProseOptions?
): TextLabel
	local given: ProseOptions = options or {}
	local label: TextLabel = Label(scope, {
		Text = text,
		Size = given.Size,
		Color = given.Color or "Secondary",
		Font = given.Font,
		Wrapped = true,
		Props = {
			Name = "Prose",
			LayoutOrder = order,
			Visible = if given.Visible == nil then true else given.Visible,
			Parent = parent,
		},
	})
	TextHeight(scope, label)
	return label
end

--- The header of a page and the scrolling column below it. Sub pages always have a button that goes back.
function Blocks.Page(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	title: State.Can<string>,
	options: {
		Subtitle: State.Can<string>?,
		Back: (() -> ())?,
		IsSub: boolean?,
		Gap: number?,
		Tools: { Instance }?,
	}
): ScrollingFrame
	local back = options.Back
	local lead: GuiObject? = nil
	if back and options.IsSub then
		lead = New(scope, "Frame", {
			Name = "Up",
			Size = UDim2.fromOffset(20, 20),
			Visible = State.computed(scope, { context.Narrow }, function(isNarrow)
				return not isNarrow
			end),
		}, {
			IconButton(scope, {
				Icon = "ChevronLeft",
				Label = "Up",
				OnActivated = back,
				Props = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) },
			}) :: Instance,
		}) :: GuiObject
	end
	Header(scope, context, {
		Title = title,
		Subtitle = options.Subtitle,
		Lead = lead,
		Tools = options.Tools,
		OnBack = back,
		Props = { Parent = parent },
	})
	return Parts.Column(scope, context, parent, options.Gap or 5)
end

--- A part of a page that isn't wider than is good for reading.
function Blocks.Section(scope: Scope, parent: Instance, order: number, title: string?): Frame
	local section = Parts.Section(scope, parent, order, title)
	New(scope, "UISizeConstraint", { MaxSize = Vector2.new(Blocks.MAX_WIDTH, math.huge), Parent = section })
	return section
end

--- Space at the end of a page.
function Blocks.End(scope: Scope, parent: Instance)
	New(scope, "Frame", {
		Name = "End",
		LayoutOrder = 10000,
		Size = UDim2.new(1, 0, 0, 1),
		Parent = parent,
	})
end

--- A thin line between two things.
function Blocks.Divider(scope: Scope, parent: Instance, order: number)
	New(scope, "Frame", {
		Name = "Divider",
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Theme.color("Line"),
		BackgroundTransparency = 0,
		Parent = parent,
	})
end

--- What the server wants to be known about these settings, at the top of a page.
function Blocks.Notes(scope: Scope, parent: Instance, order: number)
	local section = Blocks.Section(scope, parent, order)
	section.Name = "Notes"
	local own = scope:Child()
	local shown: string? = nil
	scope:Add(GameSettings.View:observe(function(view: Values.View?)
		local notes: { string } = {}
		for _, note in if view then view.Snapshot.Notes else {} do
			-- The bar says why nothing can be changed.
			if view and note ~= view.Snapshot.Obstacle then
				table.insert(notes, note)
			end
		end
		local text = table.concat(notes, "\n")
		if text == shown then
			return
		end
		shown = text
		own:Clear()
		section.Visible = #notes > 0
		for index, note in notes do
			Blocks.Note(own, section, index, "Info", note)
		end
	end))
end

--- A sentence with an icon on a raised background.
function Blocks.Note(
	scope: Scope,
	parent: Instance,
	order: number,
	icon: Icon.Name,
	text: State.Can<string>,
	color: string?
): Frame
	local body: Frame = New(scope, "Frame", {
		Name = "Body",
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(26, 0),
		Size = UDim2.new(1, -26, 0, 0),
	})
	Blocks.Prose(scope, body, 1, text, { Color = color or "Text", Size = "Small" })
	return New(scope, "Frame", {
		Name = "Note",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Parent = parent,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 2.5, 3),
		Icon(scope, {
			Name = icon,
			Color = Theme.color(color or "Secondary"),
			Props = { Position = UDim2.fromOffset(0, 1) },
		}) :: Instance,
		body,
	})
end

--- A line that opens something: a dot or icon, a title with a detail below, and something short at the right.
function Blocks.Link(
	scope: Scope,
	parent: Instance,
	order: State.Can<number>,
	options: {
		Name: string,
		Title: State.Can<string>,
		Detail: State.Can<string>?,
		Aside: State.Can<string>?,
		Dot: State.State<Color3>?,
		Icon: Icon.Name?,
		Dimmed: State.Can<boolean>?,
		OnActivated: () -> (),
	}
): TextButton
	local root: TextButton = New(scope, "TextButton", {
		Name = options.Name,
		LayoutOrder = order,
		Size = State.computed(scope, { Parts.TwoLines, Theme.Control }, function(two, one)
			return UDim2.new(1, 0, 0, if options.Detail then two else one)
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = { Activated = options.OnActivated },
		Parent = parent,
	}, { Shape.corner(scope, "Control") })
	Interaction.wash(scope, root)
	local color = State.computed(
		scope,
		{ State.from(options.Dimmed or false), Theme.color("Text"), Theme.color("Faint") },
		function(isDimmed, normal, faint): Color3
			return if isDimmed then faint else normal
		end
	)
	local left = if options.Dot then 26 elseif options.Icon then 32 else 8
	if options.Dot then
		New(scope, "Frame", {
			Name = "Dot",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 8, 0.5, 0),
			Size = UDim2.fromOffset(10, 10),
			BackgroundColor3 = options.Dot,
			BackgroundTransparency = 0,
			Parent = root,
		}, { Shape.corner(scope, "Round") })
	elseif options.Icon then
		Icon(scope, {
			Name = options.Icon,
			Props = { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Parent = root },
		})
	end
	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		Position = UDim2.fromOffset(left, 0),
		Size = UDim2.new(1, -left - 28, 1, 0),
		Parent = root,
	}, { Shape.row(scope, 2) })
	local column: Frame = New(scope, "Frame", {
		Name = "Lines",
		LayoutOrder = 1,
		Size = UDim2.fromScale(0, 1),
		Parent = words,
	}, {
		Shape.fill(scope),
		Shape.column(scope, 0.25, { VerticalAlignment = Enum.VerticalAlignment.Center }),
	})
	--- One line of text, cut off when it is too long.
	local function line(
		name: string,
		place: number,
		text: State.Can<string>,
		size: string,
		paint: any,
		font: string
	)
		Label(scope, {
			Text = text,
			Size = size,
			Color = paint,
			Font = font,
			Props = {
				Name = name,
				LayoutOrder = place,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = column,
			},
		})
	end
	line("Title", 1, options.Title, "Body", color, "Medium")
	if options.Detail then
		line("Detail", 2, options.Detail, "Small", "Secondary", "Regular")
	end
	if options.Aside then
		Label(scope, {
			Text = options.Aside,
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "Aside", LayoutOrder = 2, Parent = words },
		})
	end
	Icon(scope, {
		Name = "ChevronRight",
		Size = 12,
		Props = { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Parent = root },
	})
	return root
end

return Blocks
