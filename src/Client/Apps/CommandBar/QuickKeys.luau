--!strict
--[[
	Buttons for what is tedious to type on a phone or with a gamepad: completing, the usual
	groups of players, commas and "&&". Those that make no sense where the caret is are dimmed
	rather than gone, so that every key stays where the thumb expects it. Where only the last ones
	do, the row moves over to them.
]]

local Client = script.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Line = require(script.Parent.Line)
local Measure = require(Client.Core.Measure)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Options = {
	Line: Line.Line,
	--- There is something to run.
	CanRun: State.State<boolean>,
	OnRun: () -> (),
	--- A key other than Run was pressed.
	OnPressed: () -> (),
	Props: New.Properties?,
}

export type QuickKeys = {
	Root: Frame,
	Run: GuiObject,
}

--- Space that the run button takes from the others, which scroll.
local RUN_WIDTH = 72
local GAP = 6

return function(scope: Scope.Scope, options: Options): QuickKeys
	local line = options.Line
	local keys: ScrollingFrame = New(scope, "ScrollingFrame", {
		Name = "Keys",
		Size = UDim2.new(1, -RUN_WIDTH - GAP, 1, 0),
		ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
	}, { Shape.row(scope, GAP / Theme.STEP) })

	local count = 0
	local function add(label: string, offer: string, press: () -> ())
		count += 1
		Button(scope, {
			Label = label,
			Disabled = State.computed(scope, { line.Offers }, function(offers: any): boolean
				return not offers[offer]
			end),
			OnActivated = function()
				press()
				options.OnPressed()
			end,
			Props = { Name = label, LayoutOrder = count, Parent = keys },
		})
	end
	add("Complete", "Complete", function()
		line.Accept()
	end)
	add("me", "Person", function()
		line.PutWord("me")
	end)
	add("all", "People", function()
		line.PutWord("all")
	end)
	add("others", "People", function()
		line.PutWord("others")
	end)
	add(",", "Comma", line.PutComma)
	add("&&", "Chain", line.PutChain)

	--- 0 is at the first keys and 1 at the last. Stays where the player puts it until the next move.
	local shift = Motion.spring(scope, 0, Motion.Glide)
	scope:Add(shift.Value:onChange(function(value)
		local furthest = keys.AbsoluteCanvasSize.X - keys.AbsoluteSize.X
		keys.CanvasPosition = Vector2.new(math.max(0, furthest * value) / Measure.scale(keys), 0)
	end))
	scope:Add(line.Offers:onChange(function(offers: Line.Offers)
		if offers.Person or offers.Complete then
			shift:To(0)
		elseif offers.Comma or offers.Chain then
			shift:To(1)
		end
	end))

	local run = Button(scope, {
		Label = "Run",
		Variant = "primary",
		Disabled = State.computed(scope, { options.CanRun }, function(can)
			return not can
		end),
		OnActivated = options.OnRun,
		Props = {
			Name = "Run",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.fromOffset(RUN_WIDTH, height)
			end),
		},
	})
	return {
		Root = New(scope, "Frame", { Name = "QuickKeys" }, { keys, run :: Instance }, options.Props),
		Run = run,
	}
end
