--!strict
--[[
	What the colours of a Meter stand for, as dots with a name, and a value where there is one. Goes on to the next
	line when it doesn't fit.

		Legend(scope, {
			Items = items,      -- a state of { { Key = "speed", Label = "Movement", Color = blue, Value = "27" }, ... }
			Props = { LayoutOrder = 3, Parent = card },
		})
]]

local Client = script.Parent.Parent
local Counter = require(script.Parent.Counter)
local Each = require(Client.Core.Each)
local Label = require(script.Parent.Label)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Item = { Key: any, Label: string, Color: Color3, Value: string? }

export type Options = {
	Items: State.State<{ Item }>,
	Props: New.Properties?,
}

--- As wide as its parent and as high as its lines, unless Props has a Size.
return Theme.component("Legend", function(scope: Scope.Scope, options: Options): Frame
	local root: Frame = New(scope, "Frame", {
		Name = "Legend",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
	}, { Shape.row(scope, 3, { Wraps = true }) }, options.Props)
	Each(scope, options.Items, function(item: Item)
		return item.Key
	end, function(entry)
		local own = entry.Scope
		local hasValue = entry.Item:get().Value ~= nil
		New(own, "Frame", {
			Name = "Item",
			LayoutOrder = entry.Index,
			AutomaticSize = Enum.AutomaticSize.XY,
			Parent = root,
		}, {
			Shape.row(own, 1.5),
			New(own, "Frame", {
				Name = "Dot",
				LayoutOrder = 1,
				Size = UDim2.fromOffset(8, 8),
				BackgroundColor3 = State.computed(own, { entry.Item }, function(item: Item)
					return item.Color
				end),
				BackgroundTransparency = 0,
			}, { Shape.corner(own, "Round") }),
			Label(own, {
				Text = State.computed(own, { entry.Item }, function(item: Item)
					return item.Label
				end),
				Size = "Small",
				Color = "Secondary",
				Props = { LayoutOrder = 2 },
			}) :: Instance,
			if hasValue
				then Counter(own, {
					Text = State.computed(own, { entry.Item }, function(item: Item)
						return item.Value or ""
					end),
					Size = "Small",
					Font = "SemiBold",
					Props = { LayoutOrder = 3 },
				}) :: Instance
				else New(own, "Folder", {}),
		})
		return nil
	end)
	return root
end)
