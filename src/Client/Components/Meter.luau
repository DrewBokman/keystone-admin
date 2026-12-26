--!strict
--[[
	A bar that fills up, in one part or several that lie end to end, with marks where something happens.

		Meter(scope, {
			Content = State.computed(scope, { person }, function(current): Meter.Content
				return {
					Id = current.UserId,
					Max = 100,
					Parts = { { Key = "speed", Value = 27, Color = blue }, { Key = "reach", Value = 7, Color = orange } },
					Marks = { { Key = "notice", At = 30 } },
				}
			end),
			Props = { Size = UDim2.new(1, 0, 0, 6), Parent = row },
		})

	Everything glides to where it belongs, except when the Id changes: then it is about something else and is just
	there. Colours alone say nothing to some people, so put a Legend or a label beside a meter with several parts.
]]

local Client = script.Parent.Parent
local Each = require(Client.Core.Each)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(script.Parent.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Part = { Key: any, Value: number, Color: Color3 }

--- Stands a little higher than the bar, and is brighter once the bar has reached it.
export type Mark = { Key: any, At: number }

export type Content = {
	--- Tells what it is about apart from the next thing, in rows that are used again.
	Id: any?,
	--- The value of a full bar. Parts that add up to more share the bar.
	Max: number,
	Parts: { Part },
	Marks: { Mark }?,
}

export type Options = {
	Content: State.State<Content>,
	--- Give it a Size. The height is that of the bar.
	Props: New.Properties?,
}

--- Where a part or a mark is, from 0 to 1.
type Place = { Key: any, Id: any, From: number, Size: number, Color: Color3? }

--- Between two parts, in pixels.
local GAP = 2
--- A part with any value at all can be seen.
local LEAST = 3
local MARK_WIDTH = 2
--- How far a mark sticks out on both sides.
local MARK_OUT = 3
local GLIDE: Motion.Preset = { Speed = 9, Bounce = 0 }

local function keyOf(place: Place): any
	return place.Key
end

--- What the whole length stands for.
local function getFull(content: Content): number
	local sum = 0
	for _, part in content.Parts do
		sum += part.Value
	end
	return math.max(content.Max, sum)
end

--- A place that is followed: gliding while it is about the same thing.
local function follow(scope: Scope.Scope, item: State.State<Place>, isNew: boolean): State.State<Vector2>
	local first = item:get()
	local spring = Motion.spring(scope, Vector2.new(first.From, if isNew then 0 else first.Size), GLIDE)
	spring:To(Vector2.new(first.From, first.Size))
	local id = first.Id
	scope:Add(item:onChange(function(place)
		local target = Vector2.new(place.From, place.Size)
		if place.Id == id then
			spring:To(target)
		else
			id = place.Id
			spring:Jump(target)
		end
	end))
	return spring.Value
end

return Theme.component("Meter", function(scope: Scope.Scope, options: Options): Frame
	local content = options.Content
	local places = State.computed(scope, { content }, function(current: Content): { Place }
		local full = getFull(current)
		local list: { Place } = {}
		local from = 0
		for _, part in current.Parts do
			local size = part.Value / full
			table.insert(
				list,
				{ Key = part.Key, Id = current.Id, From = from, Size = size, Color = part.Color }
			)
			from += size
		end
		return list
	end)
	local marks = State.computed(scope, { content }, function(current: Content): { Place }
		local full = getFull(current)
		local list: { Place } = {}
		for _, mark in current.Marks or {} do
			table.insert(
				list,
				{ Key = mark.Key, Id = current.Id, From = math.min(mark.At / full, 1), Size = 0 }
			)
		end
		return list
	end)
	local filled = State.computed(scope, { places }, function(list: { Place })
		local last = list[#list]
		return if last then last.From + last.Size else 0
	end)

	local root: Frame = New(scope, "Frame", { Name = "Meter" }, {
		New(scope, "Frame", {
			Name = "Track",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Theme.color("Line"),
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") }),
	}, options.Props)

	local shown = content:get().Id
	local isStarted = false
	Each(scope, places, keyOf, function(entry)
		local own = entry.Scope
		-- A part that is new for the same thing grows, the ones of something else are there at once.
		local value = follow(own, entry.Item, isStarted and entry.Item:get().Id == shown)
		New(own, "Frame", {
			Name = "Part",
			ZIndex = 2,
			Position = State.computed(own, { value }, function(place)
				return UDim2.fromScale(place.X, 0)
			end),
			Size = State.computed(own, { value }, function(place)
				-- What reaches the end has nothing behind it to stay away from.
				local hasGap = place.Y > 0 and place.X + place.Y < 0.999
				return UDim2.new(place.Y, if hasGap then -GAP else 0, 1, 0)
			end),
			BackgroundColor3 = State.computed(own, { entry.Item }, function(place: Place)
				return place.Color
			end),
			BackgroundTransparency = 0,
			Parent = root,
		}, {
			Shape.corner(own, "Round"),
			New(own, "UISizeConstraint", { MinSize = Vector2.new(LEAST, 0) }),
		})
		return nil
	end)
	scope:Add(content:onChange(function(current: Content)
		shown = current.Id
	end))
	isStarted = true

	Each(scope, marks, keyOf, function(entry)
		local own = entry.Scope
		New(own, "Frame", {
			Name = "Mark",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = State.computed(own, { entry.Item }, function(place: Place)
				return UDim2.fromScale(place.From, 0.5)
			end),
			Size = UDim2.new(0, MARK_WIDTH, 1, MARK_OUT * 2),
			ZIndex = 3,
			BackgroundColor3 = State.computed(
				own,
				{ entry.Item, filled, Theme.color("Text"), Theme.color("Secondary") },
				function(place: Place, value, lit, rest)
					return if value >= place.From then lit else rest
				end
			),
			BackgroundTransparency = 0,
			Parent = root,
		})
		return nil
	end)
	return root
end)
