--!strict
--- The keys that work in the command bar, in a quiet row at the bottom. Only those that do
--- something at the moment. Which key accepts or runs is said where that happens.

local Client = script.Parent.Parent.Parent
local Device = require(Client.Core.Device)
local KeyHint = require(Client.Components.KeyHint)
local Line = require(script.Parent.Line)
local New = require(Client.Core.New)
local Runner = require(Client.Stores.Runner)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = { Line: Line.Line, HasRows: State.State<boolean>, Props: New.Properties? }

return function(scope: Scope.Scope, options: Options): Frame
	local line = options.Line
	local isPad = State.computed(scope, { Device.Input }, function(input)
		return input == "gamepad"
	end)
	local function key(mouse: string, gamepad: string): State.State<string>
		return State.computed(scope, { isPad }, function(pad)
			return if pad then gamepad else mouse
		end)
	end
	local isEmpty = State.computed(scope, { line.Content }, function(content: Line.Content)
		return content.Text == ""
	end)

	return New(scope, "Frame", { Name = "Hints" }, {
		New(scope, "Frame", {
			Name = "Divider",
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Theme.color("Line"),
			BackgroundTransparency = 0,
		}),
		New(scope, "Frame", { Name = "Keys", Size = UDim2.fromScale(1, 1) }, {
			Shape.padding(scope, 0, 4),
			Shape.row(scope, 4),
			KeyHint(scope, {
				Key = key("Arrows", "A"),
				Label = "Choose",
				Props = { LayoutOrder = 1, Visible = options.HasRows },
			}) :: Instance,
			KeyHint(scope, {
				Key = "Up",
				Label = "Earlier commands",
				Props = {
					LayoutOrder = 2,
					Visible = State.computed(
						scope,
						{ isEmpty, isPad, Runner.History },
						function(empty, pad, history: { string })
							return empty and not pad and #history > 0
						end
					),
				},
			}) :: Instance,
			KeyHint(scope, {
				Key = "Ctrl Enter",
				Label = "Run and stay here",
				Props = {
					LayoutOrder = 3,
					Visible = State.computed(scope, { line.Completion, isPad }, function(completion, pad)
						return completion.Ready and not pad
					end),
				},
			}) :: Instance,
			KeyHint(scope, {
				Key = key("Esc", "B"),
				Label = "Close",
				Props = { LayoutOrder = 4, Visible = true },
			}) :: Instance,
		}),
	}, options.Props)
end
