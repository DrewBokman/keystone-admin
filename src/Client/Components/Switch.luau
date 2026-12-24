--!strict
--[[
	Turns something on or off.

		Switch(scope, {
			On = isEnabled,           -- a state of the caller, which decides
			Label = "Anti-cheat",
			OnChanged = function(on) isEnabled:set(on) end,
		})

	It is as high as other controls, so that a finger finds it. The track itself is smaller.
]]

local Client = script.Parent.Parent
local Interaction = require(script.Parent.Interaction)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	On: State.State<boolean>,
	--- What it turns on. Names the instance.
	Label: string,
	--- Dims it and ignores presses.
	Disabled: State.Can<boolean>?,
	OnChanged: (on: boolean) -> (),
	Props: New.Properties?,
}

local TRACK = Vector2.new(42, 24)
--- Of the knob, and how much wider it is while it is held.
local KNOB = 16
local HELD = 4
local INSET = 4

return Theme.component("Switch", function(scope: Scope.Scope, options: Options): TextButton
	local on = options.On
	local disabled = State.from(options.Disabled or false) :: State.State<boolean>
	local root: TextButton = New(scope, "TextButton", {
		Name = options.Label,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(TRACK.X, height)
		end),
		Interactable = State.computed(scope, { disabled }, function(off)
			return not off
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				options.OnChanged(not on:get())
			end,
		},
	}, nil, options.Props)
	local interaction = Interaction.watch(scope, root)

	local filled = State.computed(scope, { on }, function(isOn)
		return if isOn then 1 else 0
	end)
	local slide = Motion.follow(scope, filled, Motion.Pop)
	local held = Motion.follow(
		scope,
		State.computed(scope, { interaction.State }, function(state): number
			return if state == "pressed" then HELD else 0
		end),
		Motion.Press
	)
	local track = State.computed(scope, {
		on,
		disabled,
		interaction.State,
		Theme.color("Accent"),
		Theme.color("Hover"),
		Theme.color("Pressed"),
	}, function(isOn, off, state, accent: Color3, rest: Color3, lit: Color3): Color3
		if isOn then
			return if off then accent:Lerp(rest, 0.6) else accent
		end
		return if state == "rest" or off then rest else lit
	end)
	local line = State.computed(
		scope,
		{ on, disabled, Theme.color("Accent"), Theme.color("Secondary"), Theme.color("Line") },
		function(isOn, off, accent, rest, faint): Color3
			return if off then faint elseif isOn then accent else rest
		end
	)
	local knob = State.computed(
		scope,
		{ on, disabled, Theme.color("Base"), Theme.color("Secondary"), Theme.color("Faint") },
		function(isOn, off, base, rest, faint): Color3
			return if isOn then base elseif off then faint else rest
		end
	)
	New(scope, "Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(TRACK.X, TRACK.Y),
		BackgroundColor3 = Motion.follow(scope, track, Motion.Hover),
		BackgroundTransparency = 0,
		Parent = root,
	}, {
		Shape.corner(scope, "Round"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		New(scope, "Frame", {
			Name = "Knob",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = State.computed(scope, { slide, held }, function(at, wider)
				local first = INSET + (KNOB + wider) / 2
				return UDim2.new(0, first + (TRACK.X - first * 2) * at, 0.5, 0)
			end),
			Size = State.computed(scope, { held }, function(wider)
				return UDim2.fromOffset(KNOB + wider, KNOB)
			end),
			BackgroundColor3 = Motion.follow(scope, knob, Motion.Hover),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
	})
	return root
end)
