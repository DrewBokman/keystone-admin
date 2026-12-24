--!strict
--- Who stands out, the highest score first. Rows move to their new place when that changes.

local Client = script.Parent.Parent.Parent.Parent
local AntiCheat = require(Client.Stores.AntiCheat)
local Avatar = require(Client.Components.Avatar)
local Button = require(Client.Components.Button)
local Context = require(script.Parent.Parent.Context)
local Counter = require(Client.Components.Counter)
local Headline = require(script.Parent.Headline)
local Label = require(Client.Components.Label)
local Legend = require(Client.Components.Legend)
local ListPage = require(script.Parent.Parent.ListPage)
local ListSearch = require(script.Parent.Parent.ListSearch)
local Meter = require(Client.Components.Meter)
local New = require(Client.Core.New)
local Parts = require(script.Parent.Parent.Parts)
local Pieces = require(script.Parent.Pieces)
local Points = require(script.Parent.Points)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local Status = require(script.Parent.Parent.Status)
local Theme = require(Client.Theme)
local Views = require(Client.Parent.Shared.AntiCheatTypes)
local VirtualList = require(Client.Components.VirtualList)
local Words = require(script.Parent.Parent.Words)

type Person = Views.Person

--- Room for the meter below the two lines of a row.
local METER_ROOM = 18
local LEGEND = 22
local FACE = 36
--- Where everything but the face starts.
local LEFT = 12 + FACE + 12

local function keyOf(person: Person): number
	return person.UserId
end

--- What is said about somebody beside their name, when there is something to say.
local function describeState(person: Person, now: number): string
	if not person.IsHere then
		return "Left"
	elseif person.AllowedUntil and person.AllowedUntil > now then
		return "Allowed"
	elseif person.Trend == "up" then
		return "Rising"
	end
	return ""
end

local function describeTime(person: Person, now: number): string
	return if person.LatestAt then Words.ago(person.LatestAt, now) else ""
end

--- Fills a row. It is used for others later, so everything follows row.Item.
local function fill(scope: Scope.Scope, context: Context.Context, row: VirtualList.Row<Person>)
	local item = row.Item
	New(scope, "Frame", {
		Name = "Face",
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.fromOffset(FACE, FACE),
		Parent = row.Button,
	}, {
		Avatar(scope, {
			UserId = State.computed(scope, { item }, keyOf),
			Name = State.computed(scope, { item }, function(person: Person)
				return person.DisplayName
			end),
			Side = FACE,
		}) :: Instance,
	})
	--- A line with a text that takes the room that is left, and something at its end.
	local function line(order: number, text: Instance, aside: Instance, last: Instance?): Frame
		Shape.fill(scope).Parent = text
		return New(scope, "Frame", {
			Name = "Line",
			LayoutOrder = order,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, { Shape.row(scope, 2), text, aside, last :: Instance })
	end
	New(scope, "Frame", {
		Name = "Lines",
		Position = UDim2.fromOffset(LEFT, 0),
		Size = UDim2.new(1, -LEFT - 12, 1, -METER_ROOM),
		Parent = row.Button,
	}, {
		Shape.column(scope, 0.25, { VerticalAlignment = Enum.VerticalAlignment.Center }),
		line(
			1,
			Label(scope, {
				Text = State.computed(scope, { item }, function(person: Person)
					return person.DisplayName
				end),
				Font = "Medium",
				Props = { Name = "Title", LayoutOrder = 1 },
			}) :: Instance,
			Label(scope, {
				Text = State.computed(scope, { item, context.Now }, describeState),
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "State", LayoutOrder = 2 },
			}) :: Instance,
			Counter(scope, {
				Text = State.computed(scope, { item }, function(person: Person)
					return tostring(person.Total)
				end),
				Font = "SemiBold",
				Props = { Name = "Total", LayoutOrder = 3 },
			}) :: Instance
		),
		line(
			2,
			Label(scope, {
				Text = State.computed(scope, { item }, function(person: Person)
					return person.Latest or "Nothing was found"
				end),
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "Latest", LayoutOrder = 1 },
			}) :: Instance,
			Label(scope, {
				Text = State.computed(scope, { item, context.Now }, describeTime),
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "Time", LayoutOrder = 2 },
			}) :: Instance
		),
	})
	Meter(scope, {
		Content = State.computed(
			scope,
			{ item, AntiCheat.People.Data, Points.Colors },
			function(person: Person, data: Views.People?, colors): Meter.Content
				return if data
					then Points.Content(person, data.Families, colors, data.NoticeAt, data.KickAt)
					else Points.Content(person, {}, colors, nil, nil)
			end
		),
		Props = {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, LEFT, 1, -12),
			Size = UDim2.new(1, -LEFT - 12, 0, 6),
			Parent = row.Button,
		},
	})
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local query = AntiCheat.People
	--- The same numbers as beside the list. The two come at different times, and the details more often.
	local details = AntiCheat.Details.Data
	local search = AntiCheat.Search.people
	local people = State.computed(
		scope,
		{ query.Data, search, details },
		function(data: Views.People?, text, about: Views.Details?): { Person }
			local latest = if about then about.Person else nil
			local found = {}
			for _, person in if data then data.People else {} do
				if latest and latest.UserId == person.UserId then
					person = latest
				end
				if
					text == ""
					or Parts.Matches(`{person.DisplayName} {person.Name} {person.Latest or ""}`, text)
				then
					table.insert(found, person)
				end
			end
			return found
		end
	)
	local selected = State.computed(scope, { AntiCheat.Shown }, function(shown): number?
		return if shown and shown.Kind == "person" then shown.Id else nil
	end)
	local function show(person: Person?)
		if person then
			AntiCheat.Show({ Kind = "person", Id = person.UserId })
		end
	end

	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search names and findings",
		OnMove = function(step)
			if not context.Narrow:get() then
				show(ListPage.Neighbour(people:get(), selected:get(), keyOf, step))
			end
		end,
		OnSubmit = function()
			show(people:get()[1])
		end,
		Props = Pieces.Search(scope, context, parent),
	})
	--- How many more there are, or that they can be left out again.
	local more = State.computed(
		scope,
		{ query.Data, AntiCheat.Everyone },
		function(data: Views.People?, everyone): string
			if everyone then
				return "Only show who stands out"
			elseif data and data.Others > 0 then
				return `Show {data.Others} more with few points`
			end
			return ""
		end
	)
	local hasMore = State.computed(scope, { more }, function(text)
		return text ~= ""
	end)
	local hasLegend = State.computed(scope, { people }, function(list)
		return #list > 0
	end)
	--- The legend is above the rows. On a low screen it shares the last line with the button.
	local legendTop = State.computed(scope, { context.Low }, function(isLow)
		return if isLow then 0 else LEGEND
	end)
	local area = ListPage.Area(scope, context, parent, {
		Footer = State.computed(
			scope,
			{ hasMore, hasLegend, context.Low },
			function(isLong, isColored, isLow)
				return isLong or (isLow and isColored)
			end
		),
	})
	Legend(scope, {
		Items = State.computed(
			scope,
			{ people, query.Data, Points.Colors },
			function(list: { Person }, data: Views.People?, colors)
				return Points.Used(list, if data then data.Families else {}, colors)
			end
		),
		Props = {
			AutomaticSize = Enum.AutomaticSize.None,
			Position = State.computed(scope, { context.Low, Theme.Control }, function(isLow, control)
				return if isLow
					then UDim2.new(0, 16, 1, -(control + 16 + LEGEND) / 2)
					else UDim2.fromOffset(16, control + 8)
			end),
			Size = UDim2.new(1, -32, 0, LEGEND),
			ClipsDescendants = true,
			Visible = hasLegend,
			Parent = parent,
		},
	})
	local view = VirtualList(scope, {
		Items = people,
		RowHeight = State.computed(scope, { Parts.TwoLines }, function(height)
			return height + METER_ROOM
		end),
		Padding = 6,
		Key = keyOf,
		Selected = State.computed(scope, { people, selected }, function(list, userId)
			return ListPage.IndexOf(list, userId, keyOf)
		end),
		CreateRow = function(own, row)
			fill(own, context, row)
		end,
		OnActivated = show,
		Props = {
			Position = State.computed(scope, { legendTop }, function(height)
				return UDim2.fromOffset(0, height)
			end),
			Size = State.computed(scope, { legendTop }, function(height)
				return UDim2.new(1, 0, 1, -height)
			end),
			Parent = area,
		},
	})
	view.Cascade()
	scope:Add(search:onChange(function()
		view.ScrollToTop()
	end))
	New(scope, "Frame", {
		Name = "Footer",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height + 16)
		end),
		Visible = hasMore,
		Parent = parent,
	}, {
		Shape.row(scope, 0, {
			HorizontalAlignment = State.computed(scope, { context.Low }, function(isLow)
				return if isLow then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Center
			end),
		}),
		Button(scope, {
			Label = more,
			Variant = "ghost",
			OnActivated = function()
				AntiCheat.SetEveryone(not AntiCheat.Everyone:get())
			end,
			Props = { Name = "More" },
		}) :: Instance,
	})

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading, people, search, AntiCheat.Overview.Data },
			function(data, problem, loading, list, text, overview: Views.Overview?): Status.Info?
				local waiting = Status.ofQuery(query, "who stands out", data, problem, loading)
				if waiting or #list > 0 then
					return waiting
				elseif not data.IsOn then
					return {
						Icon = "Shield",
						Title = "Nobody is watched",
						Text = "Not while the anti-cheat is turned off.",
					}
				elseif text ~= "" then
					return {
						Icon = "Search",
						Title = `Nobody matches "{text}"`,
						Text = "Search by name or by what was found, such as speed.",
					}
				elseif overview and Headline.IsMostlyPaused(overview) then
					return {
						Icon = "Warning",
						Title = "Little is looked at right now",
						Text = "Most checks are paused, because they went off for many players at once. Until they act "
							.. "again, nobody new shows up here.",
					}
				elseif overview and overview.Learning > overview.Acting then
					return {
						Icon = "Check",
						Title = "Nobody here",
						Text = "Most checks are still learning what is normal in this game. They only watch until then.",
					}
				end
				return {
					Icon = "Check",
					Title = "Nobody here",
					Text = "Players show up here with what was found about them.",
				}
			end
		),
		Parent = area,
	})
end
