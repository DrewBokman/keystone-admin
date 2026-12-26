--!strict
--- How Keystone looks and moves for this player.

local UserInputService = game:GetService("UserInputService")

local CapeStyle = require("@Features/Capes/Client/Stores/CapeStyle")
local Checkbox = require("@Client/Components/Checkbox")
local Context = require("@Client/Apps/Panel/Context")
local Device = require("@Client/Core/Device")
local Header = require("@Client/Apps/Panel/Header")
local Interaction = require("@Client/Components/Interaction")
local KeyHint = require("@Client/Components/KeyHint")
local Label = require("@Client/Components/Label")
local Library = require("@Client/Theme/Library")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")

type Scope = Scope.Scope

--- Contents don't get wider than this, so that they stay together on a wide window.
local MAX_WIDTH = 560
local CARD = Vector2.new(152, 96)

local SIZES: { Tabs.Item & { Scale: number } } = {
	{ Id = "small", Label = "Small", Scale = 0.9 },
	{ Id = "medium", Label = "Standard", Scale = 1 },
	{ Id = "large", Label = "Large", Scale = 1.15 },
	{ Id = "largest", Label = "Largest", Scale = 1.3 },
}

--- Corners of a theme that may not be active, which Shape can't make.
local function round(scope: Scope, pixels: number): UICorner
	local radius = UDim.new(0, pixels)
	return New(scope, "UICorner", { CornerRadius = radius })
end

--- A small window drawn with the colours, corners and fonts of a theme that may not be active.
local function preview(scope: Scope, tokens: Theme.Tokens, parent: Instance)
	local colors, radii = tokens.Colors, tokens.Radii
	local function bar(x: number, y: number, width: number, height: number, color: Color3, radius: number)
		New(scope, "Frame", {
			Name = "Shape",
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(width, height),
			BackgroundColor3 = color,
			BackgroundTransparency = 0,
			Parent = parent,
		}, { round(scope, radius) })
	end
	New(scope, "TextLabel", {
		Name = "Sample",
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.fromOffset(60, 20),
		Text = "Aa",
		FontFace = tokens.Fonts.SemiBold,
		TextSize = tokens.TextSizes.Body,
		TextColor3 = colors.Text,
		Parent = parent,
	})
	bar(118, 14, 22, 12, colors.Accent, math.min(radii.Chip, 6))
	bar(12, 38, 128, 20, colors.Raised, math.min(radii.Control, 10))
	bar(20, 45, 44, 6, colors.Text, 3)
	bar(20, 68, 70, 6, colors.Secondary, 3)
	bar(20, 80, 48, 6, colors.Line, 3)
end

local function card(
	scope: Scope,
	parent: Instance,
	order: number,
	entry: { Id: string, Name: string },
	wanted: State.State<string>
)
	local theme = Library.load(entry.Id)
	local isCurrent = State.computed(scope, { Theme.Current }, function(current)
		return current == entry.Id
	end)
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = entry.Id,
		LayoutOrder = order,
		Size = State.computed(scope, { Theme.textSize("Body") }, function(size)
			return UDim2.fromOffset(CARD.X, CARD.Y + size + 16)
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				if isCurrent:get() or wanted:get() ~= "" then
					return
				end
				wanted:set(entry.Id)
				task.spawn(function()
					Runner.Run(`theme {entry.Id}`, Measure.center(root))
					wanted:set("")
				end)
			end,
		},
		Parent = parent,
	})
	local interaction = Interaction.watch(scope, root)
	local line = State.computed(
		scope,
		{ isCurrent, interaction.State, Theme.color("Accent"), Theme.color("Secondary"), Theme.color("Line") },
		function(current, state, accent, lit, rest)
			return if current then accent elseif state ~= "rest" then lit else rest
		end
	)
	local picture: Frame = New(scope, "Frame", {
		Name = "Picture",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, CARD.Y / 2),
		Size = UDim2.fromOffset(CARD.X, CARD.Y),
		BackgroundColor3 = theme.Tokens.Colors.Base,
		BackgroundTransparency = 0,
		Parent = root,
	}, {
		round(scope, math.min(theme.Tokens.Radii.Surface, 16)),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover), "Focus"),
		New(scope, "UIScale", { Scale = interaction.Scale }),
	})
	preview(scope, theme.Tokens, picture)
	New(scope, "Frame", {
		Name = "Name",
		Position = UDim2.fromOffset(0, CARD.Y + 8),
		Size = UDim2.new(1, 0, 1, -CARD.Y - 8),
		Parent = root,
	}, {
		Shape.row(scope, 2),
		Checkbox(scope, { Checked = isCurrent, Props = { LayoutOrder = 1 } }) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { wanted }, function(id)
				return if id == entry.Id then "Switching" else entry.Name
			end),
			Font = "Medium",
			Props = { LayoutOrder = 2 },
		}) :: Instance,
	})
end

--- A setting with a title, what it does, and its values.
local function setting(
	scope: Scope,
	parent: Instance,
	order: number,
	title: string,
	text: State.Can<string>
): Frame
	local section = Parts.Section(scope, parent, order)
	Label(scope, {
		Text = title,
		Font = "SemiBold",
		Props = { Name = "Title", LayoutOrder = 1, Parent = section },
	})
	Label(scope, {
		Text = text,
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Text", LayoutOrder = 2, Parent = section },
	})
	New(scope, "UISizeConstraint", { MaxSize = Vector2.new(MAX_WIDTH, math.huge), Parent = section })
	return section
end

--- It is a page of its own, or one of those in GameSettings, which has another title and a way back.
return function(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	options: { Title: string, OnBack: () -> () }?
)
	Header(scope, context, {
		Title = if options then options.Title else "Settings",
		OnBack = if options then options.OnBack else nil,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 8)

	local themes = Library.list()
	if Session.CanUse("theme") and #themes > 1 then
		local section = setting(scope, column, 1, "Theme", "Saved for you in this experience.")
		local cards: Frame = New(scope, "Frame", {
			Name = "Cards",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, {
			Shape.row(scope, 4, { Wraps = true, VerticalAlignment = Enum.VerticalAlignment.Top }),
		})
		-- The outlines of the cards need a little room above them.
		New(scope, "Frame", {
			Name = "CardArea",
			LayoutOrder = 3,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = section,
		}, { Shape.padding(scope, 1, 0, 0), cards })
		local wanted = State.value("")
		for index, entry in themes do
			card(scope, cards, index, entry, wanted)
		end
	end

	local animations = setting(
		scope,
		column,
		2,
		"Animations",
		State.computed(scope, { Device.ReducedMotion }, function(asked)
			return if asked
				then "Reduced, because that is on in your Roblox settings."
				else "Reduced only fades, without movement. Lasts until you leave."
		end)
	)
	Tabs(scope, {
		Items = { { Id = "full", Label = "Full" }, { Id = "reduced", Label = "Reduced" } },
		Selected = Motion.Animations :: any,
		OnSelected = function(id)
			Motion.Animations:set(if id == "reduced" then "reduced" else "full")
		end,
		Props = {
			LayoutOrder = 3,
			Visible = State.computed(scope, { Device.ReducedMotion }, function(asked)
				return not asked
			end),
			Parent = animations,
		},
	})

	if Session.CanUse("capes") then
		-- Neither is marked while the style only follows the graphics quality, so that either can be chosen.
		local both = { CapeStyle.IsChosen, CapeStyle.Current }
		local capes = setting(
			scope,
			column,
			3,
			"Capes",
			State.computed(scope, both, function(isChosen, style)
				return if isChosen
					then "Simple costs your device less. Saved for you. How detailed they are follows your graphics quality."
					else `They follow your graphics quality until you choose. Now they are {style}.`
			end)
		)
		Tabs(scope, {
			Items = { { Id = "smooth", Label = "Smooth" }, { Id = "simple", Label = "Simple" } },
			Selected = State.computed(scope, both, function(isChosen, style)
				return if isChosen then style else ""
			end),
			OnSelected = function(id)
				task.spawn(function()
					Runner.Run(`capes {id}`, Measure.center(capes))
				end)
			end,
			Props = { LayoutOrder = 3, Parent = capes },
		})
	end

	local size = setting(scope, column, 4, "Size", "How large text and buttons are. Lasts until you leave.")
	Tabs(scope, {
		Items = SIZES :: any,
		Selected = State.computed(scope, { Theme.Scale }, function(scale)
			for _, entry in SIZES do
				if entry.Scale == scale then
					return entry.Id
				end
			end
			return ""
		end),
		OnSelected = function(id)
			for _, entry in SIZES do
				if entry.Id == id then
					Theme.Scale:set(entry.Scale)
				end
			end
		end,
		Props = { LayoutOrder = 3, Parent = size },
	})

	if Session.CanUse("sounds") then
		local sounds =
			setting(scope, column, 5, "Sounds", "How loud the sounds of commands are. Saved for you.")
		Tabs(scope, {
			Items = {
				{ Id = "off", Label = "Off" },
				{ Id = "quiet", Label = "Quiet" },
				{ Id = "full", Label = "Full" },
			},
			Selected = State.computed(scope, { Session.Catalog }, function(catalog)
				return catalog.Interface.Sounds.Level
			end),
			OnSelected = function(id)
				task.spawn(function()
					Runner.Run(`sounds {id}`, Measure.center(sounds))
				end)
			end,
			Props = { LayoutOrder = 3, Parent = sounds },
		})
	end

	if Session.CanUse("screenshake") then
		local shake = setting(
			scope,
			column,
			6,
			"Screen shake",
			State.computed(scope, { Session.Catalog, Motion.Reduced }, function(catalog, isReduced)
				return if isReduced
					then "Off while animations are reduced."
					elseif
						catalog.Interface.Shake.Most == "low"
					then "For explosions, thunder and disasters. This experience allows low at most. Saved for you."
					else "For explosions, thunder and disasters. Saved for you."
			end)
		)
		local items = { { Id = "off", Label = "Off" }, { Id = "low", Label = "Low" } }
		if Session.Catalog:get().Interface.Shake.Most ~= "low" then
			table.insert(items, { Id = "normal", Label = "Normal" })
		end
		Tabs(scope, {
			Items = items,
			Selected = State.computed(scope, { Session.Catalog }, function(catalog)
				local settings = catalog.Interface.Shake
				return if settings.Level == "off"
					then "off"
					elseif settings.Most == "low" then "low"
					else settings.Level
			end),
			OnSelected = function(id)
				task.spawn(function()
					Runner.Run(`screenshake {id}`, Measure.center(shake))
				end)
			end,
			Props = { LayoutOrder = 3, Parent = shake },
		})
	end

	local keys = setting(scope, column, 7, "Keys", "What opens and closes things.")
	keys.Visible = Device.Input:get() == "mouse"
	scope:Add(Device.Input:onChange(function(input)
		keys.Visible = input == "mouse"
	end))
	local interface = Session.Catalog:get().Interface
	--- What is printed on a key: ";" rather than "Semicolon".
	local function printed(name: string): string
		local key = Enum.KeyCode:FromName(name)
		local text = if key then UserInputService:GetStringForKeyCode(key) else ""
		return if text ~= "" then text else name
	end
	local hints = {
		{ printed(interface.CommandBarKey), "Open the command bar" },
		{ printed(interface.PanelKey), "Open or close this panel" },
		{ "Ctrl Z", "Undo your last command" },
		{ "Ctrl F", "Search the page" },
		{ "Ctrl Click", "Pick several players" },
		{ "Esc", "Close" },
	}
	if not interface.UndoShortcut then
		table.remove(hints, 3)
	end
	for index, hint in hints do
		KeyHint(scope, {
			Key = hint[1],
			Label = hint[2],
			Props = { LayoutOrder = 2 + index, Parent = keys },
		})
	end
	New(scope, "Frame", {
		Name = "End",
		LayoutOrder = 9,
		Size = UDim2.new(1, 0, 0, 1),
		Parent = column,
	})
end
