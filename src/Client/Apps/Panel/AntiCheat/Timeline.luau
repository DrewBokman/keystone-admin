--!strict
--[[
	What was found about somebody, the latest first: in words, with the number that was measured beside the one that
	is possible, what was done, and how much of its points is left.

		Timeline(scope, { Details = details, Now = context.Now, Parent = section, Order = 1 })

	New ones make room for themselves at the top. What goes on longer changes in place.
]]

local Client = script.Parent.Parent.Parent.Parent
local Each = require(Client.Core.Each)
local Label = require(Client.Components.Label)
local Meter = require(Client.Components.Meter)
local New = require(Client.Core.New)
local Points = require(script.Parent.Points)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local Words = require(script.Parent.Parent.Words)

export type Options = {
	Details: State.State<Views.Details?>,
	Now: State.State<number>,
	--- How many to show. All of them unless given.
	Max: number?,
	Parent: Instance,
	Order: number,
}

--- What was done about an incident.
local OUTCOMES: { [string]: string } =
	{ back = "Put back", held = "Held in place", refused = "Refused", undone = "Undone" }

--- Width of the line with the dots, and where the dot is on it.
local RAIL = 24
local DOT = 10
local DOT_TOP = 5

local function idOf(event: Views.Event): number
	return event.Id
end

--- What the numbers say that the words don't, such as "2.6 times what is possible". What is allowed is a rule of the
--- game, so going over it isn't called impossible.
local function compare(event: Views.Event): string
	local measured, possible = event.Measured or 0, event.Possible or 0
	if possible <= 0 or measured <= possible then
		return ""
	end
	local ratio = measured / possible
	local times = if ratio >= 10 then tostring(math.floor(ratio)) else string.format("%.1f", ratio)
	local limit = event.Limit or "possible"
	if string.find(event.Text, `%f[%d]{math.round(possible)}%f[%D]`) then
		return `{times} times what is {limit}`
	end
	return `{times} times the {math.round(possible)} {event.Unit or ""} that are {limit}`
end

--- How sure it is, when that isn't as sure as it can be.
local function describeDoubt(event: Views.Event): string
	return if event.Sure < 0.5 then "may be a mistake" elseif event.Sure < 0.9 then "not certain" else ""
end

--- Its points, how many of them are left, and how fast those go.
local function describePoints(event: Views.Event): string
	if not event.Counted then
		return `No points: {event.Why or "nobody knows why"}`
	elseif event.IsCleared then
		return `{Words.count(math.round(event.Points), "point")}, cleared`
	end
	local points, left = math.round(event.Points), math.round(event.Left)
	if left == 0 then
		return `{Words.count(points, "point")}, worn off by now`
	end
	local minutes = math.round(event.HalfLife / 60)
	return if left == points
		then `{Words.count(points, "point")}, half of it for {Words.count(minutes, "minute")}`
		else `{Words.count(points, "point")}, {left} left`
end

local function build(
	scope: Scope.Scope,
	options: Options,
	event: State.State<Views.Event>,
	isLast: State.State<boolean>,
	properties: New.Properties
)
	local function read(get: (event: Views.Event) -> any): State.State<any>
		return State.computed(scope, { event }, get)
	end
	local color = State.computed(
		scope,
		{ event, options.Details, Points.Colors, Theme.color("Faint") },
		function(current: Views.Event, details: Views.Details?, colors, faint)
			return if current.Counted and details
				then Points.ColorOf(details.Families, current.Family, colors)
				else faint
		end
	)
	local name = Label(scope, {
		Text = read(function(current)
			return if current.Times > 1 then `{current.Name}, {current.Times} times` else current.Name
		end),
		Font = "Medium",
		Props = { Name = "Name", LayoutOrder = 1 },
	})
	Shape.fill(scope).Parent = name
	local hasNumbers = read(function(current)
		return current.Measured ~= nil and current.Possible ~= nil
	end)
	New(scope, "Frame", properties, {
		New(scope, "Frame", {
			Name = "Line",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromOffset(DOT / 2, DOT_TOP + DOT + 3),
			-- As high as the words beside it, without making them any higher.
			Size = UDim2.new(0, 2, 1, -DOT - 3),
			BackgroundColor3 = Theme.color("Faint"),
			BackgroundTransparency = 0.4,
			Visible = State.computed(scope, { isLast }, function(is)
				return not is
			end),
		}),
		New(scope, "Frame", {
			Name = "Dot",
			Position = UDim2.fromOffset(0, DOT_TOP),
			Size = UDim2.fromOffset(DOT, DOT),
			BackgroundColor3 = color,
			-- Hollow when it didn't count, so that it doesn't take a colour to see that.
			BackgroundTransparency = read(function(current)
				return if current.Counted then 0 else 1
			end),
		}, {
			Shape.corner(scope, "Round"),
			Shape.stroke(scope, color, "Focus"),
		}),
		New(scope, "Frame", {
			Name = "Words",
			Position = UDim2.fromOffset(RAIL, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.new(1, -RAIL, 0, 0),
		}, {
			Shape.column(scope, 1),
			Shape.padding(scope, 0, 0, 4, 0),
			New(scope, "Frame", {
				Name = "First",
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
			}, {
				Shape.row(scope, 2),
				name,
				Label(scope, {
					Text = State.computed(scope, { event, options.Now }, function(current: Views.Event, now)
						return Words.ago(current.Until, now)
					end),
					Size = "Small",
					Color = "Secondary",
					Props = { Name = "Time", LayoutOrder = 2 },
				}) :: Instance,
			}),
			Label(scope, {
				Text = read(function(current)
					return (string.gsub(current.Text, "^%l", string.upper))
				end),
				Wrapped = true,
				Props = { Name = "Text", LayoutOrder = 2 },
			}) :: Instance,
			New(scope, "Frame", {
				Name = "Numbers",
				LayoutOrder = 3,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Visible = hasNumbers,
			}, {
				Shape.row(scope, 2.5),
				Meter(scope, {
					Content = State.computed(
						scope,
						{ event, color, Theme.color("Secondary") },
						function(current: Views.Event, own, rest): Meter.Content
							local measured, possible = current.Measured or 0, current.Possible or 0
							return {
								Max = math.max(measured, possible, 1),
								Parts = {
									{ Key = "possible", Value = math.min(measured, possible), Color = rest },
									{ Key = "over", Value = math.max(0, measured - possible), Color = own },
								},
							}
						end
					),
					Props = { LayoutOrder = 1, Size = UDim2.new(0.36, 0, 0, 6) },
				}) :: Instance,
				Label(scope, {
					Text = read(compare),
					Size = "Small",
					Color = "Secondary",
					Props = {
						Name = "Ratio",
						LayoutOrder = 2,
						AutomaticSize = Enum.AutomaticSize.Y,
						Size = UDim2.new(0.64, -10, 0, 0),
					},
				}) :: Instance,
			}),
			Label(scope, {
				Text = read(function(current)
					local outcome = current.Outcome
					local pieces = { describePoints(current) }
					if outcome then
						table.insert(pieces, 1, OUTCOMES[outcome] or outcome)
					end
					local doubt = describeDoubt(current)
					if doubt ~= "" then
						table.insert(pieces, doubt)
					end
					return table.concat(pieces, " · ")
				end),
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = { Name = "Points", LayoutOrder = 4 },
			}) :: Instance,
		}),
	})
end

return function(scope: Scope.Scope, options: Options): Frame
	local events = State.computed(
		scope,
		{ options.Details },
		function(details: Views.Details?): { Views.Event }
			local list = if details then details.Timeline else {}
			return if options.Max and #list > options.Max
				then table.move(list, 1, options.Max, 1, {})
				else list
		end
	)
	local root: Frame = New(scope, "Frame", {
		Name = "Timeline",
		LayoutOrder = options.Order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = options.Parent,
	}, { Shape.column(scope, 0) })
	--- What is there at first is just there. What comes later makes room for itself.
	local isStarted = false
	Each(scope, events, idOf, function(entry)
		local own = entry.Scope
		local isLast = State.computed(own, { events }, function(list: { Views.Event })
			return #list == 0 or list[#list].Id == entry.Item:get().Id
		end)
		local properties: New.Properties = {
			Name = "Event",
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}
		if isStarted then
			Reveal(own, {
				Open = State.value(true),
				Build = function(inner, content)
					properties.Parent = content
					build(inner, options, entry.Item, isLast, properties)
				end,
				Props = { LayoutOrder = entry.Index, Parent = root },
			})
		else
			properties.LayoutOrder = entry.Index
			properties.Parent = root
			build(own, options, entry.Item, isLast, properties)
		end
		return nil
	end)
	isStarted = #events:get() > 0
	if not isStarted then
		local waiting = scope:Child()
		waiting:Add(events:onChange(function(list)
			-- The first answer is not news either.
			if #list > 0 then
				isStarted = true
				waiting:Destroy()
			end
		end))
	end
	return root
end
