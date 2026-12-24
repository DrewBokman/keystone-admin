--!strict
--[[
	A short text, such as a number or a time, whose characters roll over when they change.

		Counter(scope, { Text = count, Size = "Small", Color = "Secondary" })
]]

local Client = script.Parent.Parent
local Each = require(Client.Core.Each)
local Label = require(script.Parent.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Text: State.State<string>,
	--- Names of theme tokens. Default to "Body", "Text" and "Regular".
	Size: string?,
	Color: (string | State.State<Color3>)?,
	Font: string?,
	Props: New.Properties?,
}

return Theme.component("Counter", function(scope: Scope.Scope, options: Options): Frame
	local height = Theme.textSize(options.Size or "Body")
	local root: Frame = New(scope, "Frame", {
		Name = "Counter",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = State.computed(scope, { height }, function(size)
			return UDim2.fromOffset(0, size + 4)
		end),
	}, {
		New(scope, "UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
		}),
	}, options.Props)

	--- Counted from the right, so that 9 turning into 10 rolls the 9 and adds a 1 before it.
	local characters = State.computed(scope, { options.Text }, function(text: string)
		local list = {}
		local total = utf8.len(text) or 0
		for _, code in utf8.codes(text) do
			table.insert(list, { Place = total - #list, Text = utf8.char(code) })
		end
		return list
	end)

	--- What it starts with is just there. Only what comes later rolls in.
	local started = false
	Each(scope, characters, function(character)
		return character.Place
	end, function(entry)
		local current = State.value(entry.Item:get().Text)
		local previous = State.value("")
		local turn = Motion.spring(entry.Scope, if started then 0 else 1, Motion.Glide)
		turn:To(1)
		entry.Scope:Add(entry.Item:onChange(function(character)
			if character.Text ~= current:get() then
				State.batch(function()
					previous:set(current:get())
					current:set(character.Text)
					turn:Jump(0)
				end)
				turn:To(1)
			end
		end))

		local function digit(text: State.State<string>, from: number, properties: New.Properties)
			properties.Position = State.computed(entry.Scope, { turn.Value }, function(value)
				return UDim2.fromScale(0, from + value)
			end)
			return Label(entry.Scope, {
				Text = text,
				Size = options.Size,
				Color = options.Color,
				Font = options.Font,
				Props = properties,
			})
		end
		New(entry.Scope, "Frame", {
			Name = "Digit",
			LayoutOrder = entry.Index,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			ClipsDescendants = true,
			Parent = root,
		}, {
			digit(current, -1, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1) }) :: Instance,
			digit(previous, 0, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1) }) :: Instance,
		})
		return nil
	end)
	started = true
	return root
end)
