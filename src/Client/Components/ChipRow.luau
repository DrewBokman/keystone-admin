--!strict
--[[
	Chips next to one another that pop in and out, and push their neighbours along.

		ChipRow(scope, {
			Items = people,     -- State of { { Key = 2, Label = "Bob", UserId = 2 }, ... }
			Max = 6,            -- the rest are counted in a last chip: "+34"
		})

	Doesn't wrap. As wide as its chips unless Props gives it a Size.
]]

local Client = script.Parent.Parent
local Chip = require(script.Parent.Chip)
local Each = require(Client.Core.Each)
local Fade = require(script.Parent.Fade)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Item = {
	--- Tells it apart from the others.
	Key: any,
	Label: string,
	UserId: number?,
	Dot: Color3?,
}

export type Options = {
	Items: State.State<{ Item }>,
	--- Defaults to 6.
	Max: number?,
	Props: New.Properties?,
}

local HEIGHT = 24
local GAP = 6
local REST = "+"

return Theme.component("ChipRow", function(scope: Scope.Scope, options: Options): Frame
	local max = options.Max or 6
	local root: Frame = New(scope, "Frame", {
		Name = "Chips",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
	}, {
		New(scope, "UIListLayout", { FillDirection = Enum.FillDirection.Horizontal }),
	}, options.Props)

	local shown = State.computed(scope, { options.Items }, function(items: { Item }): { Item }
		if #items <= max then
			return items
		end
		local some = table.move(items, 1, max, 1, {})
		table.insert(some, { Key = REST, Label = `+{#items - max}` })
		return some
	end)

	Each(scope, shown, function(item: Item)
		return item.Key
	end, function(entry)
		local first = entry.Item:get()
		local label = State.computed(entry.Scope, { entry.Item }, function(item: Item)
			return item.Label
		end)
		local size = Motion.spring(entry.Scope, 0, Motion.Pop)
		local room = Motion.spring(entry.Scope, 0, Motion.Size)
		local opacity = Motion.fade(entry.Scope, 0)
		local width = State.value(0)

		local chip: Frame
		chip = Chip(entry.Scope, {
			Label = label,
			UserId = first.UserId,
			Dot = first.Dot,
			Props = {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = State.computed(entry.Scope, { width, room.Value }, function(full, open)
					return UDim2.new(0, full / 2 * open, 0.5, 0)
				end),
				Changed = {
					AbsoluteSize = function()
						width:set(Measure.size(chip).X)
					end,
				},
			},
		})
		New(entry.Scope, "UIScale", {
			-- No larger than its place, so that it never lies over what comes after it.
			Scale = State.computed(
				entry.Scope,
				{ size.Value, width, room.Value },
				function(value, full, open)
					local most = if full > 0 then (full + GAP) * open / full else 0
					return math.max(0.01, math.min(0.5 + value / 2, most))
				end
			),
			Parent = chip,
		})
		-- Holds the chip's place in the row, which opens and closes at its own pace.
		New(entry.Scope, "Frame", {
			Name = "Place",
			LayoutOrder = entry.Index,
			Size = State.computed(entry.Scope, { width, room.Value }, function(full, open)
				return UDim2.new(0, (full + GAP) * open, 1, 0)
			end),
			Parent = root,
		}, { chip })
		width:set(Measure.size(chip).X)
		Fade(entry.Scope, chip, opacity.Value)

		entry.Scope:Add(entry.Present:observe(function(present)
			if present then
				size:To(1, Motion.Pop)
				room:To(1)
				opacity:To(1)
			else
				size:To(0, Motion.Close)
				opacity:To(0, { Speed = 50, Bounce = 0 })
				room:To(0, nil, entry.Remove)
			end
		end))
		return true
	end)
	return root
end)
