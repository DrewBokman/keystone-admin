--!strict
--[[
	What a list or page shows instead of its contents: nothing here yet, loading, something
	went wrong, or no access. The text says what to do about it.

		EmptyState(scope, {
			Icon = "Warning",
			Title = "Couldn't load the ban list",
			Text = "The server didn't answer.",
			Action = { Label = "Try again", OnActivated = reload },
		})
		EmptyState(scope, { Loading = true, Title = "Loading bans" })

	Centred in the space it is given. Fills its parent unless Props has a Size.
]]

local Client = script.Parent.Parent
local Button = require(script.Parent.Button)
local Icon = require(script.Parent.Icon)
local Label = require(script.Parent.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local Spinner = require(script.Parent.Spinner)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Title: State.Can<string>,
	Text: State.Can<string>?,
	Icon: Icon.Name?,
	--- Shows a spinner instead of an icon.
	Loading: boolean?,
	Action: { Label: string, OnActivated: () -> () }?,
	Props: New.Properties?,
}

local MAX_WIDTH = 300

return Theme.component("EmptyState", function(scope: Scope.Scope, options: Options): Frame
	local children: { Instance } = {
		Shape.padding(scope, 4, 6),
		Shape.column(scope, 1, {
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}),
	}
	local function add(child: any)
		table.insert(children, child)
	end
	local function limit(): UISizeConstraint
		return New(scope, "UISizeConstraint", { MaxSize = Vector2.new(MAX_WIDTH, math.huge) })
	end

	if options.Loading or options.Icon then
		local mark: Instance = if options.Loading
			then Spinner(scope, { Side = 20, Props = { Position = UDim2.fromOffset(6, 0) } })
			else Icon(scope, {
				Name = options.Icon :: Icon.Name,
				Size = 24,
				Props = { Position = UDim2.fromOffset(4, 0) },
			})
		add(New(scope, "Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(32, 32) }, { mark }))
	end

	local title = Label(scope, {
		Text = options.Title,
		Font = "Medium",
		Color = if options.Loading then "Secondary" else "Text",
		Wrapped = true,
		Props = { Name = "Title", LayoutOrder = 2, TextXAlignment = Enum.TextXAlignment.Center },
	})
	limit().Parent = title
	add(title)
	if options.Text then
		local text = Label(scope, {
			Text = options.Text,
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Text", LayoutOrder = 3, TextXAlignment = Enum.TextXAlignment.Center },
		})
		limit().Parent = text
		add(text)
	end
	local action = options.Action
	if action then
		add(New(scope, "Frame", { LayoutOrder = 4, AutomaticSize = Enum.AutomaticSize.XY }, {
			Shape.padding(scope, 3, 0, 0, 0),
			Button(scope, { Label = action.Label, OnActivated = action.OnActivated }) :: Instance,
		}))
	end
	return New(scope, "Frame", {
		Name = "EmptyState",
		Size = UDim2.fromScale(1, 1),
	}, children, options.Props)
end)
