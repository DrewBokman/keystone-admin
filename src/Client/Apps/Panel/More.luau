--!strict
--- The pages that have no tab of their own on a phone, with what each is for.

local Client = script.Parent.Parent.Parent
local Context = require(script.Parent.Context)
local Header = require(script.Parent.Header)
local Icon = require(Client.Components.Icon)
local Interaction = require(Client.Components.Interaction)
local Label = require(Client.Components.Label)
local New = require(Client.Core.New)
local Pages = require(script.Parent.Pages)
local Panel = require(Client.Stores.Panel)
local Parts = require(script.Parent.Parts)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)

local function row(scope: Scope.Scope, page: Pages.Page, order: number, parent: Instance)
	local root: TextButton = New(scope, "TextButton", {
		Name = page.Id,
		LayoutOrder = order,
		Size = State.computed(scope, { Parts.TwoLines }, function(height)
			return UDim2.new(1, 0, 0, height + 4)
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				Panel.Go(page.Id)
			end,
		},
		Parent = parent,
	}, { Shape.corner(scope, "Control") })
	Interaction.wash(scope, root)
	--- A line of text as wide as the room for it.
	local function line(text: string, place: number, size: string, color: string, font: string): Instance
		return Label(scope, {
			Text = text,
			Size = size,
			Color = color,
			Font = font,
			Props = {
				LayoutOrder = place,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
			},
		}) :: Instance
	end
	New(scope, "Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), Parent = root }, {
		Shape.padding(scope, 0, 3),
		Shape.row(scope, 3.5),
		Icon(scope, { Name = page.Icon, Size = 20, Props = { LayoutOrder = 1 } }) :: Instance,
		New(scope, "Frame", { Name = "Words", LayoutOrder = 2, Size = UDim2.fromScale(0, 1) }, {
			Shape.fill(scope),
			Shape.column(scope, 0, { VerticalAlignment = Enum.VerticalAlignment.Center }),
			line(page.Label, 1, "Body", "Text", "Medium"),
			line(page.About, 2, "Small", "Secondary", "Regular"),
		}),
		Icon(scope, { Name = "ChevronRight", Size = 12, Props = { LayoutOrder = 3 } }) :: Instance,
	})
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	Header(scope, context, { Title = "More", Props = { Parent = parent } })
	local list: Frame = New(scope, "Frame", {
		Name = "Pages",
		Position = State.computed(scope, { context.Top }, function(top)
			return UDim2.fromOffset(0, top)
		end),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, { Shape.padding(scope, 0, 1), Shape.column(scope, 0) })
	local own = scope:Child()
	scope:Add(State.computed(scope, { Session.Catalog, context.Tabs }, function(catalog, fits): { Pages.Page }
		return (select(2, Pages.ToTabs(Pages.Allowed(catalog), fits)))
	end):observe(function(rest)
		own:Clear()
		for index, page in rest do
			row(own, page, index, list)
		end
	end))
end
