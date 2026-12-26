--!strict
--[[
	What players reported about each other: who, how often and in which words, what the anti-cheat knows about them,
	and what can be done. Stores/Reports.luau has the data.

	Reports of this server and those that other servers call for are in one list. For the others there is a way to go
	there, and one back.

	Staff take a report so that no two of them do the same, look for themselves, and close it with what came of it.
]]

local ActionGroup = require("@Client/Apps/Panel/ActionGroup")
local Actions = require("@Client/Apps/Panel/Actions")
local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Choices = require("@Client/Components/Choices")
local Context = require("@Client/Apps/Panel/Context")
local Each = require("@Client/Core/Each")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local ListSearch = require("@Client/Apps/Panel/ListSearch")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local NotesSection = require("@Features/Notes/Client/Panel/NotesSection")
local Pages = require("@Client/Apps/Panel/Pages")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local People = require("@Client/Stores/People")
local Replays = require("@Features/Replays/Client/Panel/Replays")
local ReportStore = require("@Features/Reports/Client/Stores/Reports")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")
local Types = require("@Shared/Types")
local Views = require("@Features/AntiCheat/Shared/AntiCheatTypes")
local VirtualList = require("@Client/Components/VirtualList")
local Words = require("@Client/Apps/Panel/Words")

type Report = ReportStore.Report

--- What helps to be sure, and what can be done after that, as far as the viewer may use them.
local LOOKING = { "view", "trace", "freeze", "unfreeze", "replay", "goto" }
local ACTING = { "warn", "mute", "jail", "kick" }
local REMOVING = { "ban" }
--- Characters of the name of a place in the list.
local MAX_PLACE = 16

--- What can come of a report, by its name in the command that closes it.
local RESULTS: { Choices.Item } = {
	{ Id = "handled", Label = "Dealt with it" },
	{ Id = "nothing", Label = "Nothing wrong" },
	{ Id = "unclear", Label = "Can't tell" },
}
local CLOSED_AS: { [string]: string } = {
	handled = "Dealt with",
	nothing = "Nothing wrong",
	unclear = "Can't tell",
}

local function idOf(report: Report): number
	return report.Id
end

local function latestOf(report: Report): string
	local latest = report.Reasons[1]
	return if latest then latest.Text else ""
end

--- Runs a line of commands, and has the list come again even if nothing changed.
local function run(line: string, from: Vector2?)
	task.spawn(function()
		Runner.Run(line, from)
	end)
end

--- A line with somebody's words and who said them.
local function saying(
	scope: Scope.Scope,
	parent: Instance,
	order: State.Can<number>,
	now: State.State<number>,
	item: any
)
	New(scope, "Frame", {
		Name = "Saying",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
		Parent = parent,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 2.5, 3),
		Shape.column(scope, 0.5),
		Label(scope, {
			Text = item.Text,
			Wrapped = true,
			Props = { Name = "Text", LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { now }, function(at)
				return `{item.Name} · {Words.ago(item.At, at)}`
			end),
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "By", LayoutOrder = 2 },
		}) :: Instance,
	})
end

--- The start of the name of a place, so that there is room for what was said.
local function shorten(name: string): string
	local cut = utf8.offset(name, MAX_PLACE + 1)
	return if cut then `{string.sub(name, 1, cut - 1)}...` else name
end

--- What is known about the server that a report is from, with the ways to go there and to see something from here.
local function whereabouts(scope: Scope.Scope, column: Instance, report: State.State<Report>)
	local id = report:get().Id
	local home = State.computed(scope, { report }, function(current: Report)
		return if current.Closed or current.IsHere then nil else current.Elsewhere
	end)
	--- What they would leave behind, which is asked once before they go.
	local busy = State.computed(
		scope,
		{ ReportStore.List.Data, report },
		function(data, current: Report): string?
			local claim = current.Claim
			return if claim and claim.IsMe or not data then nil else data.Busy
		end
	)
	local section = Parts.Section(scope, column, 2, "Their server", {
		Visible = State.computed(scope, { home }, function(value)
			return value ~= nil
		end),
	})
	Parts.Note(
		scope,
		section,
		1,
		"Server",
		State.computed(scope, { home, busy }, function(value, leaving: string?): string
			if not value then
				return ""
			end
			local place = if value.Place
				then `{value.Place}, another place of this game`
				else "Another server"
			if value.State == "closed" then
				return `{place}. It has closed since. Join finds them if they are in another one.`
			elseif value.State == "left" then
				return `{place}. They have left it since. Join finds them if they are in another one.`
			elseif not value.CanJoin then
				return `{place}. It is reserved, and Roblox lets nobody in from outside.`
			end
			local players = `{place}, with {Words.count(value.Players, "player")}.`
			return if leaving
				then `{players} You {leaving}. That stays behind when you go.`
				else `{players} The report is yours while you are on your way.`
		end)
	)
	local row: Frame = New(scope, "Frame", {
		Name = "Ways",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = section,
	}, { Shape.padding(scope, 1, 0, 0), Shape.row(scope, 2, { Wraps = true }) })
	local join: TextButton
	join = Button(scope, {
		Label = State.computed(scope, { busy }, function(leaving)
			return if leaving then "Join anyway" else "Join"
		end),
		Variant = "primary",
		OnActivated = function()
			run(`joinreport {id}{if busy:get() then " now" else ""}`, Measure.center(join))
		end,
		Props = {
			Name = "Join",
			LayoutOrder = 1,
			Visible = State.computed(
				scope,
				{ home, report, Session.Catalog },
				function(value, current: Report): boolean
					local claim = current.Claim
					return value ~= nil
						and value.CanJoin
						and Session.CanUse("joinreport")
						and (claim == nil or claim.IsMe or claim.CanTake)
				end
			),
			Parent = row,
		},
	}) :: TextButton
	local ask: TextButton
	ask = Button(scope, {
		Label = "Ask for a replay",
		Icon = "Replay",
		OnActivated = function()
			run(`replay {report:get().UserId}`, Measure.center(ask))
		end,
		Props = {
			Name = "Ask",
			LayoutOrder = 2,
			Visible = State.computed(scope, { home, Session.Catalog }, function(value): boolean
				return value ~= nil and Session.CanUse("replay")
			end),
			Parent = row,
		},
	}) :: TextButton
end

local function details(scope: Scope.Scope, context: Context.Context, id: number, parent: Frame)
	local function find(): Report?
		local data = ReportStore.List.Data:get()
		for _, report in if data then data.Reports else {} do
			if report.Id == id then
				return report
			end
		end
		return nil
	end
	local first = find()
	if not first then
		return
	end
	--- Never nil, for what is still there while the details go away.
	local last: Report = first
	local report = State.computed(scope, { ReportStore.List.Data }, function(): Report
		last = find() or last
		return last
	end)
	local function read<T>(get: (current: Report) -> T): State.State<T>
		return State.computed(scope, { report }, get)
	end
	local isOpen = read(function(current): boolean
		return current.Closed == nil
	end)

	Header(scope, context, {
		Title = first.DisplayName,
		Subtitle = read(function(current)
			local home = current.Elsewhere
			if home and not current.IsHere then
				return `@{current.Name} · {ReportStore.DescribeServer(current)}`
			end
			return if current.IsHere then `@{current.Name}` else `@{current.Name} · Left this server`
		end),
		Lead = Avatar(scope, { UserId = first.UserId, Name = first.DisplayName, Side = 40 }),
		OnBack = function()
			ReportStore.Shown:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	-- Who looks at it, or what came of it.
	local top = Parts.Section(scope, column, 1)
	Parts.Note(
		scope,
		top,
		1,
		"Eye",
		State.computed(scope, { report, context.Now }, function(current: Report, now): string
			local closed, claim = current.Closed, current.Claim
			if closed then
				return `{CLOSED_AS[closed.Outcome] or "Closed"}. {closed.Name} closed this report {string.lower(
					Words.ago(closed.At, now)
				)}.`
			elseif claim then
				return if claim.IsMe
					then (if claim.IsComing then "You are on your way there." else "You are looking at this.")
					elseif claim.IsComing then `{claim.Name} is on the way.`
					elseif claim.IsAway then `{claim.Name} is looking at this in another server.`
					else `{claim.Name} is looking at this.`
			end
			return "Nobody is looking at this yet."
		end)
	)
	local claimRow: Frame = New(scope, "Frame", {
		Name = "Claim",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = top,
	}, { Shape.padding(scope, 1, 0, 0), Shape.row(scope, 2, { Wraps = true }) })
	local take: TextButton
	take = Button(scope, {
		Label = read(function(current)
			local claim = current.Claim
			return if not claim then "I'm on it" elseif claim.IsMe then "Leave it to others" else "Take over"
		end),
		-- Where they are in another server, Join is what to do first.
		Variant = if first.Elsewhere and not first.IsHere then "secondary" else "primary",
		OnActivated = function()
			local claim = report:get().Claim
			run(`{if claim and claim.IsMe then "dropreport" else "takereport"} {id}`, Measure.center(take))
		end,
		Props = {
			Name = "Take",
			LayoutOrder = 1,
			Visible = read(function(current): boolean
				return current.Closed == nil and (current.Claim == nil or current.Claim.CanTake)
			end),
			Parent = claimRow,
		},
	}) :: TextButton
	local reopen: TextButton
	reopen = Button(scope, {
		Label = "Open again",
		OnActivated = function()
			run(`reopenreport {id}`, Measure.center(reopen))
		end,
		Props = {
			Name = "Reopen",
			LayoutOrder = 2,
			Visible = read(function(current): boolean
				return current.Closed ~= nil
			end),
			Parent = claimRow,
		},
	}) :: TextButton

	-- With only one column the list, which has that button too, is a page away.
	local back: TextButton
	back = Button(scope, {
		Label = "Back to your server",
		OnActivated = function()
			run("lastserver", Measure.center(back))
		end,
		Props = {
			Name = "Back",
			LayoutOrder = 3,
			Visible = State.computed(
				scope,
				{ ReportStore.List.Data, context.Narrow, Session.Catalog },
				function(data, isNarrow): boolean
					return if isNarrow and data and data.Back then Session.CanUse("lastserver") else false
				end
			),
			Parent = claimRow,
		},
	}) :: TextButton

	whereabouts(scope, column, report)

	local said = Parts.Section(scope, column, 3, "What players say")
	Each(
		scope,
		read(function(current): { any }
			return current.Reasons
		end),
		function(item)
			return item.Id
		end,
		function(entry)
			saying(entry.Scope, said, entry.Index, context.Now, entry.Item:get())
			return nil
		end
	)
	Label(scope, {
		Text = read(function(current)
			return `{Words.count(current.Count, "player")} reported them. That alone proves nothing.`
		end),
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Count", LayoutOrder = 1000, Parent = said },
	})

	-- What others know about them already comes before looking for oneself.
	NotesSection(scope, context, first.UserId, column, 4)

	-- The server only tells of players whose role is below that of the viewer.
	local target = State.computed(scope, { report, People.World }, function(current: Report): Actions.Target
		local here = People.Find(current.UserId)
		return {
			Text = if here then `@{here.Name}` else tostring(current.UserId),
			Label = current.DisplayName,
			Count = 1,
			Here = here ~= nil,
			IsMe = false,
			CanManage = true,
		}
	end)
	local function offer(ids: { string }): State.State<{ Types.CatalogCommand }>
		return State.computed(
			scope,
			{ target, Session.Catalog },
			function(whom: Actions.Target): { Types.CatalogCommand }
				local found = {}
				for _, name in ids do
					if name == "replay" and not whom.Here then
						-- The section about their server has that.
						continue
					end
					local command = Session.FindCommand(name)
					if command and Actions.Applies(command, whom) then
						table.insert(found, command)
					end
				end
				return found
			end
		)
	end
	--- A section with buttons for some commands, which isn't there when none of them can be used.
	local function group(
		order: number,
		title: string,
		lists: { { Commands: State.State<{ any }>, Danger: boolean? } }
	): Frame
		local sources: { any } = {}
		for _, list in lists do
			table.insert(sources, list.Commands)
		end
		local section = Parts.Section(scope, column, order, title, {
			Visible = State.computed(scope, sources, function(...)
				for _, list in { ... } :: { { any } } do
					if #list > 0 then
						return true
					end
				end
				return false
			end),
		})
		for index, list in lists do
			ActionGroup(scope, {
				Name = `report {id} {title} {index}`,
				Commands = list.Commands,
				Danger = list.Danger,
				Target = target,
				OnRan = function() end,
				Parent = section,
				Order = index,
			})
		end
		return section
	end
	group(5, "Look for yourself", { { Commands = offer(LOOKING) } })

	local replays = read(function(current): { Views.Replay }
		return current.Replays or {}
	end)
	local kept = Parts.Section(scope, column, 6, "Replays", {
		Visible = State.computed(scope, { replays }, function(list: { any })
			return #list > 0
		end),
	})
	Replays(scope, { List = replays, Now = context.Now, Parent = kept, Order = 1 })

	local findings = Parts.Section(scope, column, 7, "What the anti-cheat found", {
		Visible = read(function(current): boolean
			return current.Points ~= nil
		end),
	})
	Label(scope, {
		Text = read(function(current)
			local points = current.Points or 0
			return if #current.Findings == 0 and points == 0
				then "Nothing. That doesn't mean that the players are wrong."
				else `{Words.count(points, "point")} now`
		end),
		Font = "Medium",
		Wrapped = true,
		Props = { Name = "Points", LayoutOrder = 1, Parent = findings },
	})
	Each(
		scope,
		read(function(current): { any }
			return current.Findings
		end),
		function(item)
			return item.Id
		end,
		function(entry)
			local own = entry.Scope
			local row: Frame = New(own, "Frame", {
				Name = "Finding",
				LayoutOrder = State.computed(own, { entry.Index }, function(index)
					return 1 + index
				end),
				Size = State.computed(own, { Parts.TwoLines }, function(height)
					return UDim2.new(1, 0, 0, height)
				end),
				BackgroundColor3 = Theme.color("Raised"),
				BackgroundTransparency = 0,
				Parent = findings,
			}, {
				Shape.corner(own, "Control"),
				Icon(own, {
					Name = "Alert",
					Color = Theme.color(if entry.Item:get().Counted then "Warning" else "Secondary"),
					Props = { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 14, 0.5, 0) },
				}) :: Instance,
			})
			Parts.Lines(own, {
				Title = State.computed(own, { entry.Item }, function(item)
					return if item.Times > 1 then `{item.Name}, {item.Times} times` else item.Name
				end),
				Detail = State.computed(own, { entry.Item }, function(item)
					return item.Text
				end),
				Aside = State.computed(own, { entry.Item, context.Now }, function(item, now)
					return Words.ago(item.At, now)
				end),
				Left = 44,
				Parent = row,
			})
			return nil
		end
	)
	Button(scope, {
		Label = "See everything that was found",
		OnActivated = function()
			AntiCheat.Open(first.UserId)
		end,
		Props = {
			Name = "Why",
			LayoutOrder = 20,
			Visible = State.computed(scope, { report, Session.Catalog }, function(current: Report): boolean
				return AntiCheat.IsAllowed() and #current.Findings > 0
			end),
			Parent = findings,
		},
	})

	group(8, "Do something about it", {
		{ Commands = offer(ACTING) },
		{ Commands = offer(REMOVING), Danger = true },
	})

	local closing = Parts.Section(scope, column, 9, "Close this report", { Visible = isOpen })
	Choices(scope, {
		Items = RESULTS,
		Selected = State.value(""),
		OnSelected = function(result, from)
			run(`closereport {id} {result}`, from)
		end,
		Props = { LayoutOrder = 1, Parent = closing },
	})
	Label(scope, {
		Text = "Whoever sent it is thanked, but isn't told what came of it.",
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Note", LayoutOrder = 2, Parent = closing },
	})

	local about = Parts.Section(scope, column, 10, "About")
	Parts.Fact(scope, about, 1, "Report", `Number {id}`)
	Parts.Fact(scope, about, 2, "First sent", Words.exact(first.From))
	Parts.Fact(scope, about, 3, "User ID", tostring(first.UserId), { Copy = true })
	if Pages.IsAllowed("players", Session.Catalog:get()) then
		New(scope, "Frame", {
			Name = "Links",
			LayoutOrder = 4,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = about,
		}, {
			Shape.padding(scope, 1, 0, 0),
			Button(scope, {
				Label = "Open their player page",
				OnActivated = function()
					State.batch(function()
						Panel.Go("players")
						Panel.ShowPerson(first.UserId)
					end)
				end,
				Props = { Name = "Player" },
			}) :: Instance,
		})
	end
	New(scope, "Frame", { Name = "End", LayoutOrder = 11, Size = UDim2.new(1, 0, 0, 1), Parent = column })
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local query = ReportStore.List
	local search = ReportStore.Search
	local shown = ReportStore.Shown
	local reports = State.computed(
		scope,
		{ query.Data, search, ReportStore.IsDone },
		function(data, text: string, isDone): { Report }
			local list = {}
			for _, report: Report in if data then data.Reports else {} do
				local words = `{report.DisplayName} {report.Name} {report.UserId}`
				for _, reason in report.Reasons do
					words ..= ` {reason.Text}`
				end
				if (report.Closed ~= nil) == isDone and Parts.Matches(words, text) then
					table.insert(list, report)
				end
			end
			return list
		end
	)
	local following = scope:Child()
	scope:Add(context.Open:observe(function(isWindowOpen)
		following:Clear()
		if isWindowOpen then
			following:Add(ReportStore.Follow())
		end
	end))
	-- One that is gone from the server isn't shown any more. One that was closed is, so that it can be opened again.
	scope:Add(query.Data:onChange(function(data)
		local id = shown:get()
		if id and data and not ListPage.IndexOf(data.Reports, id, idOf) then
			shown:set(nil)
		end
	end))

	local list = Split(scope, context, {
		-- Built once it is there: a notice can lead to one before the list has come.
		Key = State.computed(scope, { shown, query.Data }, function(id, data)
			return if id and data and ListPage.IndexOf(data.Reports, id, idOf) then id else nil
		end),
		Build = function(own, id, content)
			details(own, context, id, content)
		end,
		Placeholder = {
			Icon = "Flag",
			Title = "Select a report",
			Text = "See what players say about somebody, and look for yourself.",
		},
		Direction = function(from, to)
			local before = ListPage.IndexOf(reports:get(), from, idOf) or 0
			local after = ListPage.IndexOf(reports:get(), to, idOf) or 0
			return if after < before then -1 else 1
		end,
		OnBack = function()
			shown:set(nil)
		end,
		Parent = parent,
	})

	Header(scope, context, {
		Title = "Reports",
		Count = State.computed(scope, { query.Data }, function(data)
			return if data and data.Open > 0 then tostring(data.Open) else ""
		end),
		UnderClose = context.Narrow,
		Props = { Parent = list },
	})
	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search by name or reason",
		OnMove = function(step)
			local report = ListPage.Neighbour(reports:get(), shown:get(), idOf, step)
			if report and not context.Narrow:get() then
				shown:set(report.Id)
			end
		end,
		OnSubmit = function()
			local first = reports:get()[1]
			if first and not shown:get() then
				shown:set(first.Id)
			end
		end,
		Props = ListPage.Field(scope, context, list),
	})
	Tabs(scope, {
		Items = { { Id = "open", Label = "Open" }, { Id = "done", Label = "Done" } },
		Selected = State.computed(scope, { ReportStore.IsDone }, function(isDone)
			return if isDone then "done" else "open"
		end),
		OnSelected = function(id)
			ReportStore.IsDone:set(id == "done")
		end,
		Stretch = true,
		Props = ListPage.Field(scope, context, list, 1),
	})

	-- The way back for whoever came here because of a report, and what found no room in the list.
	local hasBack = State.computed(scope, { query.Data }, function(data): boolean
		return data ~= nil and data.Back == true and Session.CanUse("lastserver")
	end)
	local rest = State.computed(scope, { query.Data, ReportStore.IsDone }, function(data, isDone): string
		local count = if data and not isDone then data.More or 0 else 0
		return if count == 0 then "" else `{Words.count(count, "more report")} in other servers`
	end)

	local hasFooter = State.computed(scope, { hasBack, rest }, function(back, text): boolean
		return back or text ~= ""
	end)
	local footer: Frame = New(scope, "Frame", {
		Name = "Footer",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, -24, 0, height)
		end),
		Visible = hasFooter,
		Parent = list,
	}, {
		Shape.row(scope, 2),
		New(scope, "Frame", { Name = "Space", LayoutOrder = 1, Size = UDim2.fromScale(0, 1) }, {
			Shape.fill(scope),
			Label(scope, {
				Text = rest,
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "Rest", Size = UDim2.fromScale(1, 1) },
			}) :: Instance,
		}),
	})
	local back: TextButton
	back = Button(scope, {
		Label = "Back to your server",
		OnActivated = function()
			run("lastserver", Measure.center(back))
		end,
		Props = { Name = "Back", LayoutOrder = 2, Visible = hasBack, Parent = footer },
	}) :: TextButton

	local area = ListPage.Area(scope, context, list, { Fields = 2, Footer = hasFooter })
	local view = VirtualList(scope, {
		Items = reports,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = idOf,
		Selected = State.computed(scope, { reports, shown }, function(items, id)
			return ListPage.IndexOf(items, id, idOf)
		end),
		CreateRow = function(own, row)
			local item = row.Item
			local name = State.computed(own, { item }, function(report: Report)
				return report.DisplayName
			end)
			Avatar(own, {
				UserId = State.computed(own, { item }, function(report: Report)
					return report.UserId
				end),
				Name = name,
				Side = 32,
				Props = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 10, 0.5, 0),
					Parent = row.Button,
				},
			})
			Parts.Lines(own, {
				Title = name,
				Detail = State.computed(own, { item }, latestOf),
				Server = State.computed(own, { item }, function(report: Report)
					local home = report.Elsewhere
					if not home or report.Closed or report.IsHere then
						return ""
					elseif home.State then
						return if home.State == "closed" then "Closed" else "Left"
					end
					return if home.Place then shorten(home.Place) else Words.count(home.Players, "player")
				end),
				Aside = State.computed(own, { item, context.Now }, function(report: Report, now)
					return Words.ago(report.Until, now)
				end),
				Below = State.computed(own, { item }, function(report: Report)
					local closed, claim = report.Closed, report.Claim
					if closed then
						return CLOSED_AS[closed.Outcome] or ""
					elseif claim then
						return if claim.IsMe
							then "You are on it"
							elseif claim.IsComing then `{claim.Name} is on the way`
							else `{claim.Name} is on it`
					end
					return if report.Count > 1 then `{report.Count} players` else ""
				end),
				Dot = State.computed(
					own,
					{ item, Theme.color("Danger"), Theme.color("Warning") },
					function(report: Report, danger, warning): Color3?
						-- Whom nobody looks at yet, and more so the more players say it.
						if report.Closed or report.Claim or report.Count < 2 then
							return nil
						end
						return if report.Count >= 5 then danger else warning
					end
				),
				Left = 52,
				Parent = row.Button,
			})
		end,
		OnActivated = function(report: Report)
			shown:set(report.Id)
		end,
		Props = { Parent = area },
	})
	view.Cascade()

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading, reports, search, ReportStore.IsDone },
			function(data, problem, loading, items: { Report }, text, isDone): Status.Info?
				local waiting = Status.ofQuery(query, "the reports", data, problem, loading)
				if waiting or #items > 0 then
					return waiting
				elseif text ~= "" then
					return {
						Icon = "Search",
						Title = `No report matches "{text}"`,
						Text = "Search by name, user ID or reason.",
					}
				elseif isDone then
					return {
						Icon = "Check",
						Title = "Nothing closed yet",
						Text = "Reports go here once somebody closes them.",
					}
				end
				return {
					Icon = "Check",
					Title = "No open reports",
					Text = "When players report somebody, it shows up here. Reports are kept while this server runs, and "
						.. "those that nobody took also reach staff in other servers.",
				}
			end
		),
		RowHeight = 48,
		Headshots = true,
		Parent = area,
	})
end
