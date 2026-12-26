--!strict
--- What the anti-cheat knows about one person, and what can be done about it.

local ActionGroup = require("@Client/Apps/Panel/ActionGroup")
local Actions = require("@Client/Apps/Panel/Actions")
local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Context = require("@Client/Apps/Panel/Context")
local Counter = require("@Client/Components/Counter")
local Each = require("@Client/Core/Each")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local Label = require("@Client/Components/Label")
local Legend = require("@Client/Components/Legend")
local Meter = require("@Client/Components/Meter")
local New = require("@Client/Core/New")
local Pages = require("@Client/Apps/Panel/Pages")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local People = require("@Client/Stores/People")
local Pieces = require("./Pieces")
local Points = require("./Points")
local Replays = require("@Features/Replays/Client/Panel/Replays")
local Reveal = require("@Client/Components/Reveal")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Sparkline = require("@Client/Components/Sparkline")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Timeline = require("./Timeline")
local Types = require("@Shared/Types")
local Views = require("@Features/AntiCheat/Shared/AntiCheatTypes")
local Words = require("@Client/Apps/Panel/Words")

type Scope = Scope.Scope
type Details = Views.Details
type Script = { Name: string, Text: string }

--- What can be done with somebody here, as far as the viewer may use them: first what helps to be sure, then what
--- helps those who did nothing wrong.
local COMMANDS = { "view", "replay", "trace", "inspect", "allow", "acclear" }
--- What removes them, apart from the others.
local REMOVING = { "kick", "ban" }
--- The one of COMMANDS that is there before "More" on a low screen.
local FIRST = "view"
--- Columns of the picture of the last minutes: as many as the server keeps.
local STEPS = 30
--- A score this low is drawn as low, however little there is.
local LOW = 30
--- What a full score is, for "of 100". More is possible, but says nothing more.
local FULL = 100
--- Points from which a kind of signs says something by itself.
local CLEAR = 10

--- How what is known about a device looks, by its tone.
local DEVICE_LOOKS: { [string]: { Icon: Icon.Name, Color: string } } = {
	good = { Icon = "Check", Color = "Success" },
	neutral = { Icon = "Info", Color = "Secondary" },
	warning = { Icon = "Alert", Color = "Warning" },
}

--- What it all means, in a sentence. It never says more than what was found does.
local function describe(details: Details): string
	local person = details.Person :: Views.Person
	local kinds = 0
	for _, points in person.Families do
		kinds += if points >= CLEAR then 1 else 0
	end
	if details.Exempt then
		return "Nothing is looked at here."
	elseif person.Total == 0 then
		return if #details.Timeline == 0
			then "Nothing was found."
			else "Nothing that counts against them now."
	elseif person.Notice < 1 then
		return "Too little to say anything. It can be a mistake."
	elseif kinds < 2 then
		return "Something isn't right, but it is all of one kind. Watch them before you decide."
	end
	return `Probably cheating: {kinds} different kinds of signs. Watch them to be sure.`
end

--- The clearest of what was found lately, and what was done about it.
local function describeLatest(person: Views.Person, now: number): string
	if not person.Latest or not person.LatestAt then
		return ""
	end
	local parts = {
		`{person.Latest}, {string.gsub(string.lower(Words.ago(person.LatestAt, now)), "^now$", "just now")}`,
	}
	if person.Back > 0 then
		table.insert(parts, `put back {if person.Back == 1 then "once" else `{person.Back} times`}`)
	end
	if person.Held > 0 then
		table.insert(parts, `held {if person.Held == 1 then "once" else `{person.Held} times`}`)
	end
	return `{table.concat(parts, ", ")}.`
end

--- When something happens, going by what is missing for it.
local function describeDistance(distance: Views.Distance?, reached: string, never: string): string
	if not distance then
		return ""
	elseif not distance.IsPossible then
		return never
	elseif #distance.Missing == 0 then
		return reached
	end
	return `Missing: {table.concat(distance.Missing, ", and ")}`
end

--- The score with its meter, and how far it is to a notice and a kick.
local function score(
	scope: Scope,
	parent: Instance,
	order: number,
	details: State.State<Details>,
	now: State.State<number>,
	--- Leaves out what isn't needed at first.
	isShort: State.State<boolean>
)
	local isLong = State.computed(scope, { isShort }, function(short)
		return not short
	end)
	local person = State.computed(scope, { details }, function(data: Details)
		return data.Person :: Views.Person
	end)
	local card = Pieces.Card(scope, parent, order, { Name = "Score" })
	New(scope, "Frame", {
		Name = "Top",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = card,
	}, {
		Shape.row(scope, 3),
		Counter(scope, {
			Text = State.computed(scope, { person }, function(current)
				return tostring(current.Total)
			end),
			Size = "Display",
			Font = "SemiBold",
			Props = { Name = "Total", LayoutOrder = 1 },
		}) :: Instance,
		New(scope, "Frame", { Name = "Words", LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Shape.column(scope, 0),
			Label(scope, {
				Text = State.computed(scope, { person }, function(current: Views.Person)
					return if current.Total > FULL then "Points" else `of {FULL} points`
				end),
				Size = "Small",
				Color = "Secondary",
				Props = {
					LayoutOrder = 1,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
				},
			}) :: Instance,
			Label(scope, {
				Text = State.computed(scope, { person }, function(current: Views.Person)
					return if current.Trend == "up"
						then "Rising"
						elseif current.Trend == "down" then "Falling"
						else "Steady"
				end),
				Size = "Small",
				Color = "Secondary",
				Props = {
					LayoutOrder = 2,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.fromScale(1, 0),
				},
			}) :: Instance,
		}),
		New(scope, "Frame", { Name = "History", LayoutOrder = 3, AutomaticSize = Enum.AutomaticSize.XY }, {
			Shape.column(scope, 0.5),
			Sparkline(scope, {
				Values = State.computed(scope, { person }, function(current: Views.Person)
					return current.History
				end),
				Steps = STEPS,
				Max = LOW,
				Props = { LayoutOrder = 1, Size = UDim2.fromOffset(120, 24) },
			}) :: Instance,
			Label(scope, {
				Text = State.computed(scope, { details }, function(data: Details)
					return `Last {Words.count(math.round(data.HistoryStep * STEPS / 60), "minute")}`
				end),
				Size = "Tiny",
				Color = "Secondary",
				Props = { Name = "Time", LayoutOrder = 2 },
			}) :: Instance,
		}),
	})
	Label(scope, {
		Text = State.computed(scope, { details }, describe),
		Font = "Medium",
		Wrapped = true,
		Props = { Name = "Verdict", LayoutOrder = 2, Parent = card },
	})
	local latest = State.computed(scope, { person, now }, describeLatest)
	Pieces.Text(scope, card, 3, latest, "Secondary", {
		Name = "Latest",
		Visible = State.computed(scope, { latest }, function(text)
			return text ~= ""
		end),
	})

	-- The names of the marks stand over the bar, where they are.
	local content = State.computed(
		scope,
		{ details, Points.Colors },
		function(data: Details, colors): Meter.Content
			return Points.Content(
				data.Person :: Views.Person,
				data.Families,
				colors,
				if data.ToNotice then data.ToNotice.Needed else nil,
				if data.ToRemoval then data.ToRemoval.Needed else nil
			)
		end
	)
	local scale: Frame = New(scope, "Frame", {
		Name = "Scale",
		LayoutOrder = 4,
		Size = UDim2.new(1, 0, 0, 34),
		Parent = card,
	})
	Meter(scope, {
		Content = content,
		Props = {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -4),
			Size = UDim2.new(1, 0, 0, 10),
			Parent = scale,
		},
	})
	Each(
		scope,
		State.computed(scope, { content }, function(current: Meter.Content)
			local marks = {}
			for _, mark in current.Marks or {} do
				table.insert(marks, { Key = mark.Key, At = mark.At, Share = mark.At / current.Max })
			end
			return marks
		end),
		function(mark)
			return mark.Key
		end,
		function(entry)
			Label(entry.Scope, {
				Text = State.computed(entry.Scope, { entry.Item }, function(mark)
					return `{if mark.Key == "notice" then "Notice" else "Kick"} at {mark.At}`
				end),
				Size = "Tiny",
				Color = "Secondary",
				Props = {
					AnchorPoint = Vector2.new(0.5, 0),
					Position = State.computed(entry.Scope, { entry.Item }, function(mark)
						return UDim2.fromScale(math.min(mark.Share, 1), 0)
					end),
					Parent = scale,
				},
			})
			return nil
		end
	)
	Legend(scope, {
		Items = State.computed(
			scope,
			{ details, Points.Colors },
			function(data: Details, colors): { Legend.Item }
				local items: { Legend.Item } = {}
				for _, family in data.Families do
					local points = (data.Person :: Views.Person).Families[family.Id]
					if points then
						table.insert(items, {
							Key = family.Id,
							Label = family.Name,
							Color = Points.ColorOf(data.Families, family.Id, colors),
							Value = tostring(points),
						})
					end
				end
				return items
			end
		),
		Props = {
			LayoutOrder = 5,
			Visible = State.computed(scope, { person }, function(current: Views.Person)
				return next(current.Families) ~= nil
			end),
			Parent = card,
		},
	})
	Parts.Fact(
		scope,
		card,
		6,
		"Staff were told",
		State.computed(scope, { details, now }, function(data: Details, at)
			return if data.ToldAt
				then `Yes, {string.lower(Words.ago(data.ToldAt, at))}`
				else describeDistance(data.ToNotice, "Nobody was here for it", "Not here")
		end),
		{ Visible = isLong }
	)
	Parts.Fact(
		scope,
		card,
		7,
		"Automatic kick",
		State.computed(scope, { details }, function(data: Details)
			local distance = data.ToRemoval
			if not distance or not distance.IsPossible or #distance.Missing == 0 then
				return describeDistance(distance, "Now", "Off in this game")
			end
			return `{math.round(distance.Points)} of {distance.Needed} points. {describeDistance(
				distance,
				"",
				""
			)}`
		end),
		{ Visible = isLong }
	)
	Parts.Fact(
		scope,
		card,
		8,
		"On hold",
		State.computed(scope, { details }, function(data: Details)
			return `{Words.count(math.round(data.Frozen), "point")} from checks that are paused or off`
		end),
		{
			Visible = State.computed(scope, { details }, function(data: Details)
				return data.Frozen >= 1
			end),
		}
	)
end

return function(scope: Scope, context: Context.Context, userId: number, parent: Frame)
	local query = AntiCheat.Details
	local following = scope:Child()
	scope:Add(context.Open:observe(function(isOpen)
		following:Clear()
		if isOpen then
			following:Add(AntiCheat.Follow("Details", userId))
		end
	end))
	--- What is known about this person. Stays when the next answer can't say anything.
	local details = State.computed(scope, { query.Data }, function(data: Details?): Details?
		return if data and data.Person and data.Person.UserId == userId then data else nil
	end)
	--- From the list, which is there before the details are.
	local function findListed(): Views.Person?
		local list = AntiCheat.People.Data:get()
		for _, person in if list then list.People else {} do
			if person.UserId == userId then
				return person
			end
		end
		return nil
	end
	local listed = findListed()
	local known = People.Find(userId)
	local person = State.computed(
		scope,
		{ details, AntiCheat.People.Data },
		function(data: Details?): Views.Person?
			listed = (if data then data.Person else nil) or findListed() or listed
			return listed
		end
	)
	local name = State.computed(scope, { person }, function(current: Views.Person?)
		return if current then current.DisplayName elseif known then known.DisplayName else `User {userId}`
	end)
	Header(scope, context, {
		Title = name,
		Subtitle = State.computed(scope, { person }, function(current: Views.Person?)
			local handle = if current then current.Name elseif known then known.Name else nil
			local text = if handle then `@{handle}` else ""
			return if current and not current.IsHere then `{text} · Left this server` else text
		end),
		Lead = Avatar(scope, { UserId = userId, Name = name, Side = 40 }),
		OnBack = function()
			AntiCheat.Show(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)

	local target = State.computed(
		scope,
		{ person, People.World, Session.Catalog },
		function(current: Views.Person?, world, catalog): Actions.Target
			local here = People.Find(userId)
			local role = Parts.FindRole(if here then here.Role else nil)
			local isMe = world.Me.UserId == userId
			-- The server tells those who may clear a score. For others the role has to do, where it is known.
			local canManage = if catalog.Queries.acoverview and Session.CanUse("acclear")
				then current ~= nil and current.CanManage
				else not role or role.Level < catalog.Role.Level
			return {
				Text = if here then `@{here.Name}` else tostring(userId),
				Label = name:get(),
				Count = 1,
				Here = here ~= nil,
				IsMe = isMe,
				CanManage = canManage or here == nil,
			}
		end
	)
	--- Those of a list that can be used on them.
	local function offer(ids: { string }): State.State<{ Types.CatalogCommand }>
		return State.computed(
			scope,
			{ target, Session.Catalog },
			function(whom: Actions.Target): { Types.CatalogCommand }
				local found = {}
				for _, id in ids do
					local command = Session.FindCommand(id)
					if command and Actions.Applies(command, whom) then
						table.insert(found, command)
					end
				end
				return found
			end
		)
	end
	local commands = offer(COMMANDS)
	--- On a low screen the first is enough until somebody asks for the others, so that what was found is on it too.
	local showsAll = State.value(false)
	local isShort = State.computed(scope, { context.Low, showsAll }, function(isLow, all)
		return isLow and not all
	end)
	local offered = State.computed(
		scope,
		{ commands, isShort },
		function(all: { Types.CatalogCommand }, short): { Types.CatalogCommand }
			return if short and all[1] and all[1].Name == FIRST then { all[1] } else all
		end
	)
	local more = State.computed(
		scope,
		{ commands, offered, context.Low },
		function(all: { any }, some: { any }, isLow): string
			return if #some < #all then "More" elseif isLow and #all > 1 then "Less" else ""
		end
	)

	--- Everything below needs the details, and stays for as long as there are any.
	local hasDetails = State.computed(scope, { details }, function(data)
		return data ~= nil
	end)
	local contents = scope:Child()
	local function fill(own: Scope)
		--- Never nil, for what is still there while the details go away.
		local last = details:get() :: Details
		local current = State.computed(own, { details }, function(data: Details?): Details
			last = data or last
			return last
		end)
		local main = Parts.Section(own, column, 1)
		score(own, main, 1, current, context.Now, isShort)
		-- What removes somebody is on a line of its own, so that nobody presses it instead of the one beside it.
		local acting: Frame = New(own, "Frame", {
			Name = "Acting",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = main,
		}, { Shape.column(own, 2) })
		ActionGroup(own, {
			Name = `anticheat {userId}`,
			Commands = offered,
			Target = target,
			Extra = {
				Label = more,
				OnPressed = function()
					showsAll:set(not showsAll:get())
				end,
			},
			OnRan = function() end,
			Parent = acting,
			Order = 1,
		})
		local removing = offer(REMOVING)
		local apart: Frame = New(own, "Frame", {
			Name = "Removal",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Visible = State.computed(own, { removing, isShort }, function(list: { any }, short)
				return #list > 0 and not short
			end),
			Parent = acting,
		}, { Shape.column(own, 2) })
		ActionGroup(own, {
			Name = `anticheat removal {userId}`,
			Commands = removing,
			Danger = true,
			Target = target,
			OnRan = function() end,
			Parent = apart,
			Order = 1,
		})
		for order, read in
			{
				function(data: Details): string?
					return data.Exempt
				end,
				function(data: Details): string?
					local cleared = data.Cleared
					return if cleared
						then `{cleared.By} cleared their points {string.lower(
							Words.ago(cleared.At, context.Now:get())
						)}. What was found before that is still below.`
						else nil
				end,
				function(data: Details): string?
					local removal = data.LastRemoval
					return if removal
						then `The anti-cheat removed them {string.lower(
							Words.ago(removal.At, context.Now:get())
						)}, with code {removal.Code}.`
						else nil
				end,
			}
		do
			local text = State.computed(own, { current, context.Now }, read)
			Reveal(own, {
				Open = State.computed(own, { text }, function(value)
					return value ~= nil
				end),
				Build = function(inner, content)
					local shown = text:get()
					Parts.Note(
						inner,
						content,
						1,
						"Info",
						State.computed(inner, { text }, function(value): string
							shown = value or shown
							return shown or ""
						end)
					)
				end,
				Props = { LayoutOrder = 2 + order, Parent = main },
			})
		end

		local allowed = State.computed(own, { current }, function(data: Details)
			return data.Allowed
		end)
		local permits = Parts.Section(own, column, 2, "Allowed right now", {
			Visible = State.computed(own, { allowed }, function(list)
				return #list > 0
			end),
		})
		Each(own, allowed, function(text: string)
			-- The time left is part of it, and it isn't another one because of that.
			return (string.gsub(text, "%d+", ""))
		end, function(entry)
			Pieces.Point(entry.Scope, permits, entry.Index, "Clock", "Secondary", entry.Item)
			return nil
		end)

		local replays = State.computed(own, { current }, function(data: Details): { Views.Replay }
			return data.Replays or {}
		end)
		local kept = Parts.Section(own, column, 3, "Replays", {
			Visible = State.computed(own, { replays }, function(list: { any })
				return #list > 0
			end),
		})
		Replays(own, { List = replays, Now = context.Now, Parent = kept, Order = 1 })

		local found = Parts.Section(own, column, 4, "What was found")
		local isEmpty = State.computed(own, { current }, function(data: Details)
			return #data.Timeline == 0
		end)
		Pieces.Text(own, found, 1, "Nothing was found about them in this server.", "Secondary", {
			Visible = isEmpty,
		})
		Timeline(own, { Details = current :: any, Now = context.Now, Parent = found, Order = 2 })

		--- One item or none, by how it looks.
		local devices = State.computed(own, { current }, function(data: Details): { Views.Device }
			return if data.Device then { data.Device } else {}
		end)
		local device = Parts.Section(own, column, 5, "Their device", {
			Visible = State.computed(own, { devices }, function(list)
				return #list > 0
			end),
		})
		Each(own, devices, function(item: Views.Device)
			return item.Tone
		end, function(entry)
			local look = DEVICE_LOOKS[entry.Item:get().Tone]
			Pieces.Point(
				entry.Scope,
				device,
				1,
				look.Icon,
				look.Color,
				State.computed(entry.Scope, { entry.Item }, function(item: Views.Device): string
					return item.Text
				end)
			)
			return nil
		end)
		Each(
			own,
			State.computed(own, { devices }, function(list: { Views.Device }): { Script }
				return if list[1] then list[1].Scripts else {}
			end),
			function(item: Script)
				return item.Name
			end,
			function(entry)
				Parts.Fact(
					entry.Scope,
					device,
					(entry.Index:get() :: number) + 1,
					entry.Item:get().Name,
					State.computed(entry.Scope, { entry.Item }, function(item: Script): string
						return item.Text
					end)
				)
				return nil
			end
		)

		local about = Parts.Section(own, column, 6, "About")
		Parts.Fact(
			own,
			about,
			1,
			"Put back",
			State.computed(own, { person }, function(data: Views.Person?)
				return if data
					then `{Words.count(data.Back, "time")}, held {Words.count(data.Held, "time")}`
					else ""
			end)
		)
		Button(own, {
			Label = "Open their player page",
			OnActivated = function()
				State.batch(function()
					Panel.Go("players")
					Panel.ShowPerson(userId)
				end)
			end,
			Props = {
				Name = "Player",
				LayoutOrder = 2,
				Visible = State.computed(own, { Session.Catalog }, function(catalog)
					return Pages.IsAllowed("players", catalog)
				end),
				Parent = about,
			},
		})
		New(own, "Frame", { Name = "End", LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 1), Parent = column })
	end
	--- Whether there is nothing but replays, of somebody whom another server knows.
	local hasOnlyReplays = State.computed(scope, { query.Data }, function(data: Details?): boolean
		return data ~= nil and data.UserId == userId and data.Problem ~= nil and #(data.Replays or {}) > 0
	end)
	local function fillReplays(own: Scope)
		local top = Parts.Section(own, column, 1)
		Parts.Note(
			own,
			top,
			1,
			"Info",
			"Nothing is known about them in this server, but another one recorded this."
		)
		local kept = Parts.Section(own, column, 2, "Replays")
		Replays(own, {
			List = State.computed(own, { query.Data }, function(data: Details?): { Views.Replay }
				return if data then data.Replays or {} else {}
			end),
			Now = context.Now,
			Parent = kept,
			Order = 1,
		})
	end
	scope:Add(State.computed(scope, { hasDetails, hasOnlyReplays }, function(has, only)
		return if has then "all" elseif only then "replays" else ""
	end):observe(function(shown)
		if shown ~= "" then
			contents:Clear()
			if shown == "all" then
				fill(contents)
			else
				fillReplays(contents)
			end
		end
	end))

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ hasDetails, query.Data, query.Problem, query.Loading },
			function(has, data: Details?, problem, loading): Status.Info?
				if has then
					return nil
				elseif data and data.Problem and #(data.Replays or {}) > 0 then
					return nil
				elseif data and data.Problem then
					return { Icon = "Person", Title = "Nothing is known about them", Text = data.Problem }
				end
				return Status.ofQuery(query, "what is known about them", nil, problem, loading)
			end
		),
		Parent = parent,
	})
end
