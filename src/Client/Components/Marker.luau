--!strict
--[[
	The highlight behind whatever is selected in a list, row of tabs or sidebar. It glides to
	the next place, and stretches on the way: the edge in front leaves first.

		local range = State.value(nil :: Marker.Range?)
		Marker(scope, { Range = range, Axis = "Y", Props = { Size = UDim2.new(1, -16, 0, 0), ... } })
		range:set({ Start = 72, Size = 36 })

	Range is where it goes along the axis, in pixels of its parent. With nil it fades out. The
	Position and Size in Props are for the other axis.
]]

local Client = script.Parent.Parent
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Range = {
	Start: number,
	Size: number,
	--- Skips the animation, for changes that aren't a new selection.
	Instantly: boolean?,
}

export type Options = {
	Range: State.State<Range?>,
	Axis: "X" | "Y",
	--- Radius token. Defaults to "Control".
	Radius: string?,
	Props: New.Properties?,
}

--- The edge at the back arrives later than the one in front.
local FRONT: Motion.Preset = { Speed = 38, Bounce = 0.12 }
local BACK: Motion.Preset = { Speed = 25, Bounce = 0.06 }

return Theme.component("Marker", function(scope: Scope.Scope, options: Options): Frame
	local first = options.Range:get()
	local start = Motion.spring(scope, if first then first.Start else 0)
	local finish = Motion.spring(scope, if first then first.Start + first.Size else 0)
	local opacity = Motion.fade(scope, if first then 1 else 0)
	local isX = options.Axis == "X"

	local given = options.Props or {}
	local position = given.Position or UDim2.new()
	local size = given.Size or UDim2.fromScale(1, 1)
	local props = table.clone(given)
	props.Position, props.Size = nil, nil

	scope:Add(options.Range:onChange(function(range)
		if not range then
			opacity:To(0)
			return
		end
		local from, to = range.Start, range.Start + range.Size
		if range.Instantly or opacity:Target() == 0 then
			-- With nothing marked before there is nowhere to glide from.
			start:Jump(from)
			finish:Jump(to)
		else
			local forward = from > start:Target()
			start:To(from, if forward then BACK else FRONT)
			finish:To(to, if forward then FRONT else BACK)
		end
		opacity:To(1)
	end))

	return New(scope, "Frame", {
		Name = "Marker",
		BackgroundColor3 = Theme.color("Selected"),
		BackgroundTransparency = State.computed(scope, { opacity.Value }, function(value)
			return 1 - value
		end),
		Position = State.computed(scope, { start.Value }, function(from)
			local along = UDim.new(0, from)
			return if isX then UDim2.new(along, position.Y) else UDim2.new(position.X, along)
		end),
		Size = State.computed(scope, { start.Value, finish.Value }, function(from, to)
			local along = UDim.new(0, math.max(to - from, 0))
			return if isX then UDim2.new(along, size.Y) else UDim2.new(size.X, along)
		end),
	}, { Shape.corner(scope, options.Radius or "Control") }, props)
end)
