--!strict
--[[
	Darker edges around a picture, and the lines that help to compose it.

		Vignette(scope, layer, strength)      -- a state from 0 to 1
		Vignette.Grid(scope, layer, isOn)     -- thirds
]]

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Parent.Lens.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

local Vignette = {}

--- How dark an edge gets at most. Corners get darker, since two of them meet there.
local DARKEST = 0.72

--- How clear it is from one side of the screen to the other.
local function edges(strength: number): NumberSequence
	local dark = DARKEST * strength
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1 - dark),
		NumberSequenceKeypoint.new(0.1, 1 - dark * 0.52),
		NumberSequenceKeypoint.new(0.22, 1 - dark * 0.18),
		NumberSequenceKeypoint.new(0.36, 1),
		NumberSequenceKeypoint.new(0.64, 1),
		NumberSequenceKeypoint.new(0.78, 1 - dark * 0.18),
		NumberSequenceKeypoint.new(0.9, 1 - dark * 0.52),
		NumberSequenceKeypoint.new(1, 1 - dark),
	})
end

function Vignette.new(scope: Scope.Scope, layer: ScreenGui, strength: State.State<number>)
	for turn = 0, 1 do
		New(scope, "Frame", {
			Name = "Edges",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Look.Black,
			BackgroundTransparency = 0,
			Visible = State.computed(scope, { strength }, function(value: number)
				return value > 0
			end),
			Parent = layer,
		}, {
			New(scope, "UIGradient", {
				Rotation = turn * 90,
				Transparency = State.computed(scope, { strength }, edges),
			}),
		})
	end
end

function Vignette.Grid(scope: Scope.Scope, layer: ScreenGui, isOn: State.State<boolean>)
	for third = 1, 2 do
		for turn = 0, 1 do
			New(scope, "Frame", {
				Name = "Third",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = if turn == 0
					then UDim2.fromScale(third / 3, 0.5)
					else UDim2.fromScale(0.5, third / 3),
				Size = if turn == 0 then UDim2.new(0, 1, 1, 0) else UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = Look.White,
				BackgroundTransparency = 0.6,
				Visible = isOn,
				ZIndex = 3,
				Parent = layer,
			})
		end
	end
end

return Vignette
