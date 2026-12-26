--!strict
--- The numbers of one member of staff, or of all of them together, with what they don't say.

local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Context = require("@Client/Apps/Panel/Context")
local Counter = require("@Client/Components/Counter")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local Label = require("@Client/Components/Label")
local Legend = require("@Client/Components/Legend")
local Meter = require("@Client/Components/Meter")
local New = require("@Client/Core/New")
local Pages = require("@Client/Apps/Panel/Pages")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Sparkline = require("@Client/Components/Sparkline")
local StaffStats = require("@Features/StaffStats/Client/Stores/StaffStats")
local State = require("@Client/Core/State")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")
local Values = require("./Values")

type Scope = Scope.Scope
type Summary = StaffStats.Summary
type Data = StaffStats.Data

--- What came of reports, with the colour of each.
local RESULTS = {
	{ Id = "Handled", Label = "Dealt with", Color = "Series1" },
	{ Id = "Nothing", Label = "Nothing wrong", Color = "Series4" },
	{ Id = "Unclear", Label = "Can't tell", Color = "Series6" },
}

--- What is done to players, from the lightest to the heaviest.
local ACTIONS = {
	{ Id = "Warnings", Label = "Warnings" },
	{ Id = "Mutes", Label = "Mutes" },
	{ Id = "Kicks", Label = "Kicks" },
	{ Id = "Bans", Label = "Bans" },
}

--- What the numbers can't say, and how they come about.
local LIMITS = {
	"They say how much was done, not how well. A quick answer can be a careless one.",
	"Somebody who is on when it is quiet has less to do. Few reports don't mean that they are lazy.",
	"Times begin with the first report about a player, or when the person joined the server if that was later.",
	"In one server, the same thing to the same player counts once a day, and so do reports about them by the same people. What was undone doesn't count.",
	"Talk to somebody before you decide anything because of this page.",
}

local Details = {}

--- Stands where one person has a headshot.
function Details.TeamMark(scope: Scope, side: number, props: New.Properties?): Frame
	return New(scope, "Frame", {
		Name = "Team",
		Size = UDim2.fromOffset(side, side),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Round"),
		Icon(scope, {
			Name = "People",
			Size = side / 2,
			Props = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) },
		}) :: Instance,
	}, props)
end

--- A raised card in a row of cards that are equally wide, with something large and what it is.
local function tile(
	scope: Scope,
	order: number,
	value: State.State<string>,
	label: string,
	below: State.State<string>?
)
	return New(scope, "Frame", {
		Name = label,
		LayoutOrder = order,
		Size = UDim2.fromScale(0.3, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 3, 3.5),
		Shape.column(scope, 0.5),
		Shape.fill(scope),
		Counter(scope, {
			Text = value,
			Size = "Display",
			Font = "SemiBold",
			Props = { Name = "Value", LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = label,
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "Label", LayoutOrder = 2 },
		}) :: Instance,
		if below
			then Label(scope, {
				Text = below,
				Size = "Small",
				Color = "Secondary",
				Wrapped = true,
				Props = {
					Name = "Below",
					LayoutOrder = 3,
					Visible = State.computed(scope, { below }, function(text)
						return text ~= ""
					end),
				},
			}) :: Instance
			else New(scope, "Folder", {}),
	})
end

local function tiles(scope: Scope, parent: Instance, order: number, list: { Instance })
	New(scope, "Frame", {
		Name = "Tiles",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, { Shape.row(scope, 2, { VerticalAlignment = Enum.VerticalAlignment.Top }), table.unpack(list) })
end

local function text(scope: Scope, parent: Instance, order: number, words: State.Can<string>, name: string)
	Label(scope, {
		Text = words,
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = name, LayoutOrder = order, Parent = parent },
	})
end

--- A name, a bar and a number, for things that are compared with one another.
local function bar(
	scope: Scope,
	parent: Instance,
	order: number,
	label: string,
	value: State.State<number>,
	most: State.State<number>
)
	New(scope, "Frame", {
		Name = label,
		LayoutOrder = order,
		Size = State.computed(scope, { Theme.textSize("Body") }, function(size)
			return UDim2.new(1, 0, 0, size + 10)
		end),
		Parent = parent,
	}, {
		Label(scope, { Text = label, Props = { Name = "Label", Size = UDim2.fromScale(0.3, 1) } }) :: Instance,
		Meter(scope, {
			Content = State.computed(
				scope,
				{ value, most, Theme.color("Series1") },
				function(own, highest, color): Meter.Content
					return {
						Max = math.max(1, highest),
						-- Even the smallest part can be seen, so nothing has none.
						Parts = if own > 0 then { { Key = "value", Value = own, Color = color } } else {},
					}
				end
			),
			Props = {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0.3, 0.5),
				Size = UDim2.new(0.7, -48, 0, 8),
			},
		}) :: Instance,
		Counter(scope, {
			Text = State.computed(scope, { value }, tostring),
			Font = "SemiBold",
			Props = { Name = "Value", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5) },
		}) :: Instance,
	})
end

--- The tabs for 7 or 30 days, which the list has as well.
function Details.RangeTabs(scope: Scope, props: New.Properties)
	Tabs(scope, {
		Items = { { Id = "Week", Label = "7 days" }, { Id = "Month", Label = "30 days" } },
		Selected = StaffStats.Range,
		OnSelected = function(id)
			StaffStats.Range:set(id)
		end,
		Stretch = true,
		Props = props,
	})
end

--- Builds them for a user ID, or for StaffStats.TEAM. HasList says whether the list of everybody is next to it or behind it.
function Details.Create(
	scope: Scope,
	context: Context.Context,
	userId: number,
	parent: Frame,
	hasList: boolean
)
	local isTeam = userId == StaffStats.TEAM
	local range = StaffStats.Range
	local function find(data: Data?): any
		if data and isTeam then
			return data.Team
		end
		for _, person in if data then data.People else {} do
			if person.UserId == userId then
				return person
			end
		end
		return nil
	end
	--- Stays readable while it leaves.
	local last = find(StaffStats.List.Data:get())
	local numbers = State.computed(scope, { StaffStats.List.Data }, function(data: Data?)
		last = find(data) or last
		return last
	end)
	if not last then
		return
	end
	local summary = State.computed(scope, { numbers, range }, function(own, days): Summary
		return Values.Of(own, days)
	end)
	--- That of everybody, to compare with.
	local team = State.computed(scope, { StaffStats.List.Data, range }, function(data: Data?, days): Summary?
		return if data
				and data.SeesAll
				and not isTeam
				and #data.People > 1
			then Values.Of(data.Team, days)
			else nil
	end)
	local function read(get: (own: Summary) -> string): State.State<string>
		return State.computed(scope, { summary }, get)
	end
	local function readNumber(id: string): State.State<number>
		return State.computed(scope, { summary }, function(own)
			return (own :: any)[id]
		end)
	end
	local length = State.computed(scope, { range }, function(days)
		return if days == "Month" then 30 else 7
	end)

	Header(scope, context, {
		Title = if isTeam then "Everybody" elseif last.IsMe and not hasList then "Your numbers" else last.Name,
		Subtitle = if isTeam
			then (if last.IsAll then "All of your staff together" else "You and the staff below you")
			elseif not last.Role then "Not on your staff any more"
			elseif last.IsMe and hasList then `{last.Role.Name} · You`
			else last.Role.Name,
		Lead = if isTeam
			then Details.TeamMark(scope, 40)
			else Avatar(scope, { UserId = userId, Name = last.Name, Side = 40 }),
		OnBack = if hasList
			then function()
				StaffStats.Shown:set(nil)
			end
			else nil,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	local problem = State.computed(scope, { StaffStats.List.Data }, function(data: Data?)
		return if data then data.Problem or "" else ""
	end)
	local missing = Parts.Section(scope, column, 0, nil, {
		Name = "Missing",
		Visible = State.computed(scope, { problem }, function(words)
			return words ~= ""
		end),
	})
	Parts.Note(scope, missing, 1, "Warning", problem)

	local choice = Parts.Section(scope, column, 1, nil, {
		Name = "Range",
		-- Next to the list there is one already.
		Visible = State.computed(scope, { context.Narrow }, function(isNarrow)
			return isNarrow or not hasList
		end),
	})
	Details.RangeTabs(scope, { LayoutOrder = 1, Parent = choice })

	local reports = Parts.Section(scope, column, 2, "Reports")
	tiles(scope, reports, 1, {
		tile(scope, 1, State.computed(scope, { readNumber("Taken") }, tostring), "Taken"),
		tile(scope, 2, State.computed(scope, { readNumber("Closed") }, tostring), "Closed"),
		tile(scope, 3, State.computed(scope, { readNumber("Reopened") }, tostring), "Opened again"),
	})
	--- A median with that of everybody.
	local function time(order: number, id: string, label: string): Instance
		return tile(
			scope,
			order,
			read(function(own)
				return Values.Time((own :: any)[id])
			end),
			label,
			State.computed(scope, { team }, function(all: Summary?)
				local seconds = if all then (all :: any)[id] else nil
				return if seconds then `Everybody: {Values.Time(seconds)}` else ""
			end)
		)
	end
	tiles(scope, reports, 2, {
		time(1, "TakeTime", "Until taken, usually"),
		time(2, "CloseTime", "Until closed, usually"),
	})

	local results = Parts.Section(scope, column, 3, "What came of them", {
		Visible = State.computed(scope, { summary }, function(own)
			return own.Closed > 0
		end),
	})
	local colors: { State.State<any> } = { summary }
	for _, result in RESULTS do
		table.insert(colors, Theme.color(result.Color))
	end
	Meter(scope, {
		Content = State.computed(scope, colors, function(own: Summary, ...): Meter.Content
			local parts = {}
			for index, result in RESULTS do
				local value = (own :: any)[result.Id]
				if value > 0 then
					table.insert(parts, { Key = result.Id, Value = value, Color = (select(index, ...)) })
				end
			end
			return { Max = math.max(1, own.Handled + own.Nothing + own.Unclear), Parts = parts }
		end),
		Props = { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 8), Parent = results },
	})
	Legend(scope, {
		Items = State.computed(scope, colors, function(own: Summary, ...): { Legend.Item }
			local items: { Legend.Item } = {}
			for index, result in RESULTS do
				table.insert(items, {
					Key = result.Id,
					Label = result.Label,
					Color = (select(index, ...)),
					Value = tostring((own :: any)[result.Id]),
				})
			end
			return items
		end),
		Props = { LayoutOrder = 2, Parent = results },
	})

	local actions = Parts.Section(scope, column, 4, "Done to players")
	local most = State.computed(scope, { summary }, function(own)
		local highest = 0
		for _, action in ACTIONS do
			highest = math.max(highest, (own :: any)[action.Id])
		end
		return highest
	end)
	for index, action in ACTIONS do
		bar(scope, actions, index, action.Label, readNumber(action.Id), most)
	end

	local days = Parts.Section(scope, column, 5, "Day by day")
	for _, count in { 7, 30 } do
		-- The number of columns can't change, so there is one chart for each.
		Sparkline(scope, {
			Values = State.computed(scope, { numbers }, function(own): { number }
				return own.PerDay
			end),
			Steps = count,
			Max = 4,
			Props = {
				Name = `Last {count}`,
				LayoutOrder = 1,
				Size = UDim2.new(1, 0, 0, 56),
				Visible = State.computed(scope, { length }, function(current)
					return current == count
				end),
				Parent = days,
			},
		})
	end
	New(scope, "Frame", {
		Name = "Axis",
		LayoutOrder = 2,
		Size = State.computed(scope, { Theme.textSize("Small") }, function(size)
			return UDim2.new(1, 0, 0, size + 4)
		end),
		Parent = days,
	}, {
		Label(scope, {
			Text = State.computed(scope, { length }, function(count)
				return `{count - 1} days ago`
			end),
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "From", Size = UDim2.fromScale(0.5, 1) },
		}) :: Instance,
		Label(scope, {
			Text = "Today",
			Size = "Small",
			Color = "Secondary",
			Props = {
				Name = "Until",
				Position = UDim2.fromScale(0.5, 0),
				Size = UDim2.fromScale(0.5, 1),
				TextXAlignment = Enum.TextXAlignment.Right,
			},
		}) :: Instance,
	})
	text(
		scope,
		days,
		3,
		State.computed(scope, { summary, length, numbers }, function(own, count, all)
			local there = if isTeam
				then "Somebody was there"
				elseif last.IsMe then "You were there"
				else "There"
			local peak = 0
			for index = #all.PerDay - count + 1, #all.PerDay do
				peak = math.max(peak, all.PerDay[index] or 0)
			end
			local highest = if peak > 0 then `, {peak} at most` else ""
			return `Reports closed, warnings, mutes, kicks and bans on each day{highest}. {there} on {own.Active} of {count} days.`
		end),
		"Active"
	)

	local limits = Parts.Section(scope, column, 6, "What these numbers don't say")
	for index, line in LIMITS do
		text(scope, limits, index, line, `Limit {index}`)
	end
	if not isTeam and Pages.IsAllowed("players", Session.Catalog:get()) then
		local links = Parts.Section(scope, column, 7, nil, { Name = "Links" })
		Button(scope, {
			Label = "Open their player page",
			OnActivated = function()
				State.batch(function()
					Panel.Go("players")
					Panel.ShowPerson(userId)
				end)
			end,
			Props = { Name = "Player", Visible = not last.IsMe, Parent = links },
		})
	end
	New(scope, "Frame", { Name = "End", LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 1), Parent = column })
end

return Details
