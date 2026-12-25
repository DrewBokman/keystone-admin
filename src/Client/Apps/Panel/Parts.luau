--!strict
--- Small pieces that several pages have in their details.

local UserInputService = game:GetService("UserInputService")

local Client = script.Parent.Parent.Parent
local Avatar = require(Client.Components.Avatar)
local Context = require(script.Parent.Context)
local Icon = require(Client.Components.Icon)
local Label = require(Client.Components.Label)
local Interaction = require(Client.Components.Interaction)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Scroller = require(Client.Components.Scroller)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Types = require(Client.Parent.Shared.Types)

type Scope = Scope.Scope

local Parts = {}

--- Kept between a field that is typed in and the edges of its column.
local MARGIN = 12

--- A role from the catalog by its ID, or nil when it isn't known.
function Parts.FindRole(id: string?): Types.CatalogRole?
	for _, role in Session.Catalog:get().Roles do
		if role.Id == id then
			return role
		end
	end
	return nil
end

--- A role's colour, or the theme's when it can't be read.
function Parts.RoleColor(role: Types.CatalogRole?): Color3
	return (role and Theme.hex(role.Color)) or Theme.color("Role"):get()
end

--- Whether an entry of a list contains every word that is searched for, in any order.
function Parts.Matches(text: string, search: string): boolean
	local lowered = string.lower(text)
	for word in string.gmatch(string.lower(search), "%S+") do
		if not string.find(lowered, word, 1, true) then
			return false
		end
	end
	return true
end

--- The scrolling column of details below their header. Keeps the field that is typed in on
--- screen when a keyboard takes part of it.
function Parts.Column(scope: Scope, context: Context.Context, parent: Instance, gap: number?): ScrollingFrame
	local column: ScrollingFrame? = nil
	local function showFocused()
		local box = UserInputService:GetFocusedTextBox()
		if not column or not box or not box:IsDescendantOf(column) then
			return
		end
		local above = column.AbsolutePosition.Y + MARGIN - box.AbsolutePosition.Y
		local below = box.AbsolutePosition.Y
			+ box.AbsoluteSize.Y
			+ MARGIN
			- column.AbsolutePosition.Y
			- column.AbsoluteWindowSize.Y
		if above > 0 then
			column.CanvasPosition -= Vector2.new(0, above)
		elseif below > 0 then
			column.CanvasPosition += Vector2.new(0, below)
		end
	end
	local root = Scroller(scope, {
		Gap = gap or 4,
		Props = {
			Position = State.computed(scope, { context.Top }, function(top)
				return UDim2.fromOffset(0, top)
			end),
			Size = State.computed(scope, { context.Top }, function(top)
				return UDim2.new(1, 0, 1, -top)
			end),
			Changed = { AbsoluteWindowSize = showFocused },
			Parent = parent,
		},
	})
	column = root
	scope:Connect(UserInputService.TextBoxFocused, showFocused)
	return root
end

--- A part of that column. Everything in it is below one another.
function Parts.Section(
	scope: Scope,
	parent: Instance,
	order: number,
	title: string?,
	extra: New.Properties?
): Frame
	local section: Frame = New(scope, "Frame", {
		Name = title or "Section",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		New(scope, "UIPadding", {
			PaddingLeft = UDim.new(0, Context.SIDE),
			PaddingRight = UDim.new(0, Context.SIDE),
			-- Outlines at the edge of a column would be cut off.
			PaddingTop = UDim.new(0, 2),
			PaddingBottom = UDim.new(0, 2),
		}),
		Shape.column(scope, 1.5),
	}, extra)
	if title then
		Label(scope, {
			Text = title,
			Size = "Small",
			Font = "SemiBold",
			Color = "Secondary",
			Props = { Name = "Heading", LayoutOrder = -1, Parent = section },
		})
	end
	return section
end

--- A line with what something is and its value. The value can be selected to copy it if asked.
function Parts.Fact(
	scope: Scope,
	parent: Instance,
	order: number,
	label: string,
	value: State.Can<string>,
	options: { Copy: boolean?, Visible: State.Can<boolean>? }?
): Frame
	local copy = options ~= nil and options.Copy == true
	local visible: State.Can<boolean> = if options and options.Visible ~= nil then options.Visible else true
	return New(scope, "Frame", {
		Name = label,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = visible,
		Parent = parent,
	}, {
		Label(scope, {
			Text = label,
			Color = "Secondary",
			Props = { Name = "Label", AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromScale(0.38, 0) },
		}) :: Instance,
		New(scope, if copy then "TextBox" else "TextLabel", {
			Name = "Value",
			AutomaticSize = Enum.AutomaticSize.Y,
			Position = UDim2.fromScale(0.38, 0),
			Size = UDim2.fromScale(0.62, 0),
			Text = value,
			TextWrapped = true,
			TextColor3 = Theme.color("Text"),
			TextSize = Theme.textSize("Body"),
			FontFace = Theme.font("Regular"),
		}, nil, if copy then { TextEditable = false, Selectable = false } else nil),
	})
end

--- Text on a raised background that can be selected and copied.
function Parts.CopyBox(
	scope: Scope,
	parent: Instance,
	order: number,
	text: State.Can<string>,
	font: string
): TextBox
	return New(scope, "TextBox", {
		Name = "CopyBox",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		MultiLine = true,
		TextEditable = false,
		Selectable = false,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = text,
		TextColor3 = Theme.color("Text"),
		TextSize = Theme.textSize(if font == "Mono" then "Small" else "Body"),
		FontFace = Theme.font(font),
		Parent = parent,
	}, { Shape.corner(scope, "Control"), Shape.padding(scope, 2.5, 3) })
end

--- A sentence with an icon that explains something, such as why there are no actions.
function Parts.Note(
	scope: Scope,
	parent: Instance,
	order: number,
	icon: Icon.Name,
	text: State.Can<string>
): Frame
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
		Shape.row(scope, 2.5, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", { Name = "Mark", LayoutOrder = 1, Size = UDim2.fromOffset(16, 20) }, {
			Icon(scope, { Name = icon, Props = { Position = UDim2.fromOffset(0, 2) } }) :: Instance,
		}),
		New(scope, "Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Label(scope, { Text = text, Wrapped = true, Props = { Name = "Text" } }) :: Instance,
		}),
	})
end

--- What goes in a two line row: a title, a detail under it, and up to two short texts at the right.
export type Lines = {
	Title: State.State<string>,
	Detail: State.State<string>,
	--- Font tokens. Default to "Medium" and "Regular".
	TitleFont: string?,
	DetailFont: (string | State.State<Font>)?,
	--- At the right of the title and of the detail.
	Aside: State.State<string>?,
	Below: State.State<string>?,
	--- A few words in front of the detail about the server that it is from. Nothing when they are empty.
	Server: State.State<string>?,
	--- Colour in front of Below.
	Dot: State.State<Color3?>?,
	--- Pixels from the left, for what is in front of it.
	Left: State.Can<number>?,
	--- Pixels from the right, for what is behind it. Defaults to 12.
	Right: State.Can<number>?,
	Parent: Instance,
}

--- Fills a row with two lines of text.
function Parts.Lines(scope: Scope, options: Lines)
	local left = State.from(options.Left or 12) :: State.State<number>
	local right = State.from(options.Right or 12) :: State.State<number>
	local function line(
		name: string,
		order: number,
		text: State.State<string>,
		size: string?,
		color: string?,
		font: (string | State.State<Font>)?,
		aside: State.State<string>?,
		dot: State.State<Color3?>?,
		server: State.State<string>?
	): Frame
		local children: { Instance } = {
			Shape.row(scope, 1.5),
			Label(scope, {
				Text = text,
				Size = size,
				Color = color,
				Font = font,
				Props = { Name = name, LayoutOrder = 1, Size = UDim2.fromScale(0, 1) },
			}),
		}
		Shape.fill(scope).Parent = children[2]
		if server then
			table.insert(
				children,
				New(scope, "Frame", {
					Name = "Server",
					LayoutOrder = 0,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					Visible = State.computed(scope, { server }, function(words)
						return words ~= ""
					end),
				}, {
					Shape.row(scope, 1),
					Icon(scope, { Name = "Server", Size = 14, Color = Theme.color("Accent") }) :: Instance,
					Label(scope, {
						Text = server,
						Size = size,
						Color = "Accent",
						Props = { Name = "Words", LayoutOrder = 1 },
					}) :: Instance,
				})
			)
		end
		if dot then
			table.insert(
				children,
				New(scope, "Frame", {
					Name = "Dot",
					LayoutOrder = 2,
					Size = UDim2.fromOffset(8, 8),
					BackgroundColor3 = State.computed(
						scope,
						{ dot, Theme.color("Role") },
						function(own, rest)
							return own or rest
						end
					),
					BackgroundTransparency = 0,
					Visible = State.computed(scope, { dot }, function(own)
						return own ~= nil
					end),
				}, { Shape.corner(scope, "Round") })
			)
		end
		if aside then
			table.insert(
				children,
				Label(scope, {
					Text = aside,
					Size = "Small",
					Color = "Secondary",
					Props = { Name = "Aside", LayoutOrder = 3 },
				})
			)
		end
		return New(scope, "Frame", {
			Name = "Line",
			LayoutOrder = order,
			Size = State.computed(scope, { Theme.textSize(size or "Body") }, function(height)
				return UDim2.new(1, 0, 0, height + 3)
			end),
		}, children)
	end
	New(scope, "Frame", {
		Name = "Lines",
		Position = State.computed(scope, { left }, function(pixels)
			return UDim2.fromOffset(pixels, 0)
		end),
		Size = State.computed(scope, { left, right }, function(pixels, behind)
			return UDim2.new(1, -pixels - behind, 1, 0)
		end),
		Parent = options.Parent,
	}, {
		Shape.column(scope, 0.25, { VerticalAlignment = Enum.VerticalAlignment.Center }),
		line("Title", 1, options.Title, nil, nil, options.TitleFont or "Medium", options.Aside, nil),
		line(
			"Detail",
			2,
			options.Detail,
			"Small",
			"Secondary",
			options.DetailFont,
			options.Below,
			options.Dot,
			options.Server
		),
	})
end

--- Height of a row with two lines.
Parts.TwoLines = State.computed(Scope.new(), { Theme.Control }, function(height)
	return height + 16
end)

--- A row that isn't in a virtual list, with a headshot, for a handful of people.
function Parts.PersonRow(
	scope: Scope,
	options: {
		UserId: number,
		Title: string,
		Detail: State.Can<string>,
		OnActivated: (() -> ())?,
		Props: New.Properties?,
	}
): GuiObject
	local onActivated = options.OnActivated
	local root: GuiObject = New(scope, if onActivated then "TextButton" else "Frame", {
		Name = "Person",
		Size = State.computed(scope, { Parts.TwoLines }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		On = if onActivated then { Activated = onActivated } else nil,
	}, nil, options.Props)
	if onActivated then
		(root :: TextButton).SelectionImageObject = Shape.selection(scope, "Control")
		Interaction.wash(scope, root :: TextButton)
	end
	New(scope, "Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), Parent = root }, {
		Shape.row(scope, 2.5),
		if onActivated then Shape.padding(scope, 0, 2) else Shape.padding(scope, 0, 0),
		Avatar(scope, {
			UserId = options.UserId,
			Name = options.Title,
			Side = 32,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		New(scope, "Frame", { Name = "Words", LayoutOrder = 2, Size = UDim2.fromScale(0, 1) }, {
			Shape.fill(scope),
			Shape.column(scope, 0, { VerticalAlignment = Enum.VerticalAlignment.Center }),
			Label(scope, {
				Text = options.Title,
				Font = "Medium",
				Props = {
					Name = "Title",
					LayoutOrder = 1,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
				},
			}) :: Instance,
			Label(scope, {
				Text = options.Detail,
				Size = "Small",
				Color = "Secondary",
				Props = {
					Name = "Detail",
					LayoutOrder = 2,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
				},
			}) :: Instance,
		}),
	})
	return root
end

return Parts
