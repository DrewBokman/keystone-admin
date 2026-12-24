--!strict
--[[
	The strip at the top of a list or of details. The window can be dragged by it.

		Header(scope, context, { Title = "Players", Count = count, Tools = { button } })
		Header(scope, context, { Title = name, Subtitle = username, Lead = avatar, OnBack = close })

	Whichever column is at the right leaves room for the close button of the window.
]]

local Client = script.Parent.Parent.Parent
local Context = require(script.Parent.Context)
local Counter = require(Client.Components.Counter)
local IconButton = require(Client.Components.IconButton)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Title: State.Can<string>,
	--- A font token, or a font that can change. Defaults to "SemiBold".
	Font: (string | State.State<Font>)?,
	Subtitle: State.Can<string>?,
	--- A number next to the title.
	Count: State.State<string>?,
	--- In front of the title, such as a headshot.
	Lead: GuiObject?,
	--- Buttons at the right.
	Tools: { Instance }?,
	--- Shows a button that goes back while there is one column.
	OnBack: (() -> ())?,
	--- Whether the close button of the window is over the right end. Defaults to true.
	UnderClose: State.Can<boolean>?,
	Props: New.Properties?,
}

return function(scope: Scope.Scope, context: Context.Context, options: Options): Frame
	local underClose = State.from(if options.UnderClose == nil then true else options.UnderClose)

	local words: Frame = New(scope, "Frame", {
		Name = "Words",
		LayoutOrder = 3,
		Size = UDim2.fromScale(0, 1),
	}, {
		Shape.fill(scope),
		Shape.column(scope, 0, { VerticalAlignment = Enum.VerticalAlignment.Center }),
	})
	local title: Frame = New(scope, "Frame", {
		Name = "Line",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = words,
	}, { Shape.row(scope, 2) })
	local label = Label(scope, {
		Text = options.Title,
		Size = "Title",
		Font = options.Font or "SemiBold",
		Props = { Name = "Title", LayoutOrder = 1, Parent = title },
	})
	New(scope, "UIFlexItem", { FlexMode = Enum.UIFlexMode.Shrink, Parent = label })
	if options.Count then
		Counter(scope, {
			Text = options.Count,
			Color = "Secondary",
			Props = { LayoutOrder = 2, Parent = title },
		})
	end
	if options.Subtitle then
		Label(scope, {
			Text = options.Subtitle,
			Size = "Small",
			Color = "Secondary",
			Props = {
				Name = "Subtitle",
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = words,
			},
		})
	end

	local children: { Instance } = {
		New(scope, "UIPadding", {
			PaddingLeft = UDim.new(0, Context.SIDE),
			PaddingRight = State.computed(scope, { underClose, Theme.Control }, function(isUnder, side)
				return UDim.new(0, if isUnder then side + 16 else 12)
			end),
		}),
		Shape.row(scope, 2.5),
		words,
	}
	local onBack = options.OnBack
	if onBack then
		-- The icon lines up with the edge of the contents below, not the button around it.
		table.insert(
			children,
			New(scope, "Frame", {
				Name = "Back",
				LayoutOrder = 1,
				Size = UDim2.fromOffset(20, 20),
				Visible = context.Narrow,
			}, {
				IconButton(scope, {
					Icon = "ChevronLeft",
					Label = "Back",
					IconSize = 20,
					OnActivated = onBack,
					Props = {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						Size = UDim2.fromOffset(Theme.TOUCH_TARGET, Theme.TOUCH_TARGET),
					},
				}) :: Instance,
			})
		)
	end
	if options.Lead then
		options.Lead.LayoutOrder = 2
		table.insert(children, options.Lead)
	end
	for index, tool in options.Tools or {} do
		(tool :: GuiObject).LayoutOrder = 3 + index
		table.insert(children, tool)
	end
	local root: Frame = New(scope, "Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, Context.HEADER),
		Visible = State.computed(scope, { context.Top }, function(top)
			return top > 0
		end),
	}, children, options.Props)
	context.DragFrom(root)
	return root
end
