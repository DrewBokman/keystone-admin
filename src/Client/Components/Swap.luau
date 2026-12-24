--!strict
--[[
	Shows one of several contents, and moves from one to the next.

		Swap(scope, {
			Key = page,                       -- a state, e.g. "players"
			Build = function(own, key, parent) ... end,
			Direction = function(from, to) return if isBelow(from, to) then 1 else -1 end,
			Props = { Parent = window.Body },
		})

	The old one leaves first and the new one comes in from the way it lies in, so that their texts
	are never readable over each other. Contents are built when their key comes up and end once they
	have left. Coming back before that turns them around. The first one is just there.
]]

local Client = script.Parent.Parent
local Each = require(Client.Core.Each)
local Fade = require(script.Parent.Fade)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)

export type Options = {
	--- Tells the contents apart. Never nil.
	Key: State.State<any>,
	--- Parents the contents to a frame that fills the space.
	Build: (scope: Scope.Scope, key: any, parent: Frame) -> (),
	--- 1 when the new one lies to the right or below, -1 for the other way. Defaults to 1.
	Direction: ((from: any, to: any) -> number)?,
	--- Which way they move. Defaults to "Y".
	Axis: State.Can<"X" | "Y">?,
	--- How far, in pixels. Defaults to 20.
	Distance: number?,
	Props: New.Properties?,
}

--- The old one is nearly gone when this starts.
local ENTER = Motion.after(0.05, Motion.Fade)

return function(scope: Scope.Scope, options: Options): Frame
	local key = options.Key
	local distance = options.Distance or 20
	local root: Frame = New(scope, "Frame", {
		Name = "Swap",
		Size = UDim2.fromScale(1, 1),
		ClipsDescendants = true,
	}, nil, options.Props)

	local shown = key:get()
	local way = 1
	local started = false
	-- Runs before the contents change, because it is connected first.
	scope:Add(key:onChange(function(new)
		way = if options.Direction then options.Direction(shown, new) else 1
		shown = new
	end))

	local list = State.computed(scope, { key }, function(current): { any }
		return { current }
	end)
	Each(scope, list, function(item)
		return item
	end, function(entry)
		local away = Motion.spring(entry.Scope, if started then way * distance else 0, Motion.Open)
		local opacity = Motion.fade(entry.Scope, if started then 0 else 1)
		local frame: Frame = New(entry.Scope, "Frame", {
			Name = tostring(entry.Item:get()),
			Size = UDim2.fromScale(1, 1),
			Position = State.computed(
				entry.Scope,
				{ away.Value, State.from(options.Axis or "Y") },
				function(pixels, axis)
					return if axis == "X" then UDim2.fromOffset(pixels, 0) else UDim2.fromOffset(0, pixels)
				end
			),
			Interactable = entry.Present,
			Parent = root,
		})
		Fade(entry.Scope, frame, opacity.Value)
		options.Build(entry.Scope, entry.Item:get(), frame)

		entry.Scope:Add(entry.Present:observe(function(present)
			if present then
				away:To(0, Motion.Open)
				opacity:To(1, if opacity.Value:get() == 0 then ENTER else Motion.Fade)
			elseif Motion.Reduced:get() then
				-- Without movement nothing would tell the two apart.
				entry.Remove()
			else
				away:To(-way * distance, Motion.Close)
				opacity:To(0, Motion.Vanish, entry.Remove)
			end
		end))
		return true
	end)
	started = true
	return root
end
