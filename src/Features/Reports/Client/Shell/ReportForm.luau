--!strict
--[[
	The form for telling staff about a player: who it is, then what they did, then what came of it. What is filled in
	is kept in Stores/Report.luau.

	It says neither which staff there is nor whether somebody in the list belongs to them.
]]

local Players = game:GetService("Players")

local Avatar = require("@Client/Components/Avatar")
local Button = require("@Client/Components/Button")
local Choices = require("@Client/Components/Choices")
local Device = require("@Client/Core/Device")
local EmptyState = require("@Client/Components/EmptyState")
local Floating = require("@Client/Shell/Floating")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local ReportReasons = require("@Features/Reports/Shared/ReportReasons")
local ReportStore = require("@Features/Reports/Client/Stores/Report")
local Scope = require("@Client/Core/Scope")
local Scroller = require("@Client/Components/Scroller")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Swap = require("@Client/Components/Swap")
local TextField = require("@Client/Components/TextField")
local TextHeight = require("@Client/Core/TextHeight")
local Theme = require("@Client/Theme")
local VirtualList = require("@Client/Components/VirtualList")

export type Options = { Layer: ScreenGui }

type Person = { UserId: number, Name: string, DisplayName: string }
type Page = "who" | "what" | "done"

local ORDER: { [Page]: number } = { who = 1, what = 2, done = 3 }

local WIDTH = 400
local HEADER_HEIGHT = 56
--- Space from the edge of the window to its contents.
local PADDING = 20
local PERSON_HEIGHT = 52
local AVATAR = 36
--- People that fit without scrolling, and the least that the list is high for.
local MAX_PEOPLE, MIN_PEOPLE = 6, 3
local LIST_PADDING = 8
local DONE_HEIGHT = 228
--- On a screen lower than this the button that sends it has to be seen without scrolling, and the question goes.
local LOW = 500
--- What Roblox's own reports are for. This one doesn't reach Roblox.
local ROBLOX_NOTE =
	"This goes to the staff of this game. If they broke Roblox's rules, also use Report in Roblox's menu."

--- Everyone else in the server, by display name. Follows who joins and leaves.
local function watchPeople(scope: Scope.Scope): State.State<{ Person }>
	local people = State.value({} :: { Person })
	local function read(leaving: Player?)
		local list: { Person } = {}
		for _, player in Players:GetPlayers() do
			if player ~= Players.LocalPlayer and player ~= leaving then
				table.insert(list, {
					UserId = player.UserId,
					Name = player.Name,
					DisplayName = player.DisplayName,
				})
			end
		end
		table.sort(list, function(a: Person, b: Person)
			local first, second = string.lower(a.DisplayName), string.lower(b.DisplayName)
			return if first == second then a.UserId < b.UserId else first < second
		end)
		people:set(list)
	end
	scope:Connect(Players.PlayerAdded, function()
		read()
	end)
	scope:Connect(Players.PlayerRemoving, read)
	read()
	return people
end

--- A picture and both names of somebody.
local function personLines(scope: Scope.Scope, person: State.State<Person>, right: number): { Instance }
	return {
		Avatar(scope, {
			UserId = State.computed(scope, { person }, function(who: Person)
				return who.UserId
			end),
			Name = State.computed(scope, { person }, function(who: Person)
				return who.DisplayName
			end),
			Side = AVATAR,
			Props = { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 12, 0.5, 0) },
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { person }, function(who: Person)
				return who.DisplayName
			end),
			Font = "Medium",
			Props = {
				Name = "DisplayName",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, AVATAR + 24, 0.5, 1),
				Size = UDim2.new(1, -AVATAR - 24 - right, 0, 20),
			},
		}) :: Instance,
		Label(scope, {
			Text = State.computed(scope, { person }, function(who: Person)
				return `@{who.Name}`
			end),
			Size = "Small",
			Color = "Secondary",
			Props = {
				Name = "UserName",
				Position = UDim2.new(0, AVATAR + 24, 0.5, 1),
				Size = UDim2.new(1, -AVATAR - 24 - right, 0, 18),
			},
		}) :: Instance,
	}
end

--- The first page: a search and everyone else in the server. Tells how high it would like to be.
local function buildWho(
	scope: Scope.Scope,
	parent: Frame,
	people: State.State<{ Person }>,
	wants: (pixels: number) -> ()
)
	local found = State.computed(
		scope,
		{ people, ReportStore.Search },
		function(list: { Person }, search: string)
			local text = string.lower((string.gsub(search, "^[%s@]+", "")))
			local matching = {}
			for _, person in list do
				if
					string.find(string.lower(person.DisplayName), text, 1, true)
					or string.find(string.lower(person.Name), text, 1, true)
				then
					table.insert(matching, person)
				end
			end
			return matching
		end
	)
	local top = State.computed(scope, { Theme.Control }, function(height)
		return height + 8
	end)
	local field = TextField(scope, {
		Text = ReportStore.Search,
		Placeholder = "Search players",
		Icon = "Search",
		MaxLength = 40,
		OnCancel = ReportStore.Close,
		OnSubmit = function()
			-- Enter takes the only one left.
			local list = found:get()
			if #list == 1 then
				ReportStore.Choose(list[1].UserId)
			end
		end,
		Props = {
			Position = UDim2.fromOffset(PADDING, 0),
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.new(1, -PADDING * 2, 0, height)
			end),
			Parent = parent,
		},
	})
	local area: Frame = New(scope, "Frame", {
		Name = "People",
		Position = State.computed(scope, { top }, function(pixels)
			return UDim2.fromOffset(0, pixels)
		end),
		Size = State.computed(scope, { top }, function(pixels)
			return UDim2.new(1, 0, 1, -pixels)
		end),
		Parent = parent,
	})
	VirtualList(scope, {
		Items = found,
		RowHeight = PERSON_HEIGHT,
		Padding = LIST_PADDING,
		Key = function(person)
			return person.UserId
		end,
		CreateRow = function(rowScope, row)
			for _, part in personLines(rowScope, row.Item :: any, 36) do
				part.Parent = row.Button
			end
			Icon(rowScope, {
				Name = "ChevronRight",
				Color = Theme.color("Faint"),
				Props = {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -12, 0.5, 0),
					Parent = row.Button,
				},
			})
		end,
		OnActivated = function(person)
			ReportStore.Choose(person.UserId)
		end,
		Props = { Parent = area },
	})
	local isAlone = State.computed(scope, { people }, function(list: { Person })
		return #list == 0
	end)
	for _, alone in { true, false } do
		EmptyState(scope, {
			Icon = if alone then "People" else "Search",
			Title = if alone then "Nobody else is here" else "No matches",
			Text = if alone
				then "Players show up here when they join."
				else "Search for a part of their name.",
			Props = {
				Name = if alone then "Alone" else "NoMatches",
				Visible = State.computed(scope, { isAlone, found }, function(nobody, list: { Person })
					return #list == 0 and nobody == alone
				end),
				Parent = area,
			},
		})
	end
	scope:Add(State.computed(scope, { people, top }, function(list: { Person }, above)
		return above + math.clamp(#list, MIN_PEOPLE, MAX_PEOPLE) * PERSON_HEIGHT + LIST_PADDING * 2
	end):observe(wants))
	return field
end

--- The second page: whom it is about, what they did, and the button that sends it.
local function buildWhat(
	scope: Scope.Scope,
	parent: Frame,
	person: State.State<Person>,
	wants: (pixels: number) -> ()
)
	local ready = State.computed(
		scope,
		{ ReportStore.Reason, ReportStore.Words, ReportStore.IsSending },
		function(reason, words, isSending)
			return not isSending and ReportStore.Compose(reason, words) ~= ""
		end
	)
	local items: { Choices.Item } = {}
	for _, reason in ReportReasons.All do
		table.insert(items, { Id = reason.Id, Label = reason.Label })
	end

	local change = Button(scope, {
		Label = "Change",
		Variant = "ghost",
		OnActivated = function()
			ReportStore.Choose(nil)
		end,
		Props = {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -4, 0.5, 0),
		},
	})
	local card: Frame = New(scope, "Frame", {
		Name = "Player",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, PERSON_HEIGHT + 4),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, { Shape.corner(scope, "Control"), change :: Instance })
	for _, part in personLines(scope, person, 92) do
		part.Parent = card
	end

	local problem = Label(scope, {
		Text = State.computed(scope, { ReportStore.Answer }, function(answer: ReportStore.Answer?)
			return if answer and not answer.IsOk then answer.Text else ""
		end),
		Size = "Small",
		Color = "Danger",
		Wrapped = true,
		Props = {
			Name = "Problem",
			LayoutOrder = 5,
			Visible = State.computed(scope, { ReportStore.Answer }, function(answer: ReportStore.Answer?)
				return answer ~= nil and not answer.IsOk
			end),
		},
	})
	local note = Label(scope, {
		Text = ROBLOX_NOTE,
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "Note", LayoutOrder = 7 },
	})
	local column: Frame
	column = New(scope, "Frame", {
		Name = "Column",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Changed = {
			AbsoluteSize = function()
				wants(Measure.size(column).Y)
			end,
		},
	}, {
		Shape.padding(scope, 0, 5, 5, 5),
		Shape.column(scope, 3),
		card,
		Label(scope, {
			Text = "What did they do?",
			Font = "Medium",
			Props = {
				Name = "Question",
				LayoutOrder = 2,
				Visible = State.computed(scope, { Device.Viewport }, function(viewport: Vector2)
					return viewport.Y >= LOW
				end),
			},
		}) :: Instance,
		Choices(scope, {
			Items = items,
			Selected = ReportStore.Reason,
			OnSelected = function(id)
				ReportStore.Reason:set(if ReportStore.Reason:get() == id then "" else id)
			end,
			Props = { LayoutOrder = 3 },
		}) :: Instance,
		TextField(scope, {
			Text = ReportStore.Words,
			Placeholder = "Say more, if you like",
			MaxLength = ReportStore.MAX_WORDS,
			OnCancel = ReportStore.Close,
			OnSubmit = ReportStore.Send,
			Props = { LayoutOrder = 4 },
		}).Root :: Instance,
		problem,
		Button(scope, {
			Label = State.computed(scope, { ReportStore.IsSending }, function(isSending)
				return if isSending then "Sending" else "Send report"
			end),
			Variant = "primary",
			Icon = "Flag",
			Disabled = State.computed(scope, { ready }, function(isReady)
				return not isReady
			end),
			OnActivated = ReportStore.Send,
			Props = { Name = "Send", LayoutOrder = 6, Size = UDim2.new(1, 0, 0, Theme.TOUCH_TARGET) },
		}) :: Instance,
		note,
	})
	TextHeight(scope, problem)
	TextHeight(scope, note)
	Scroller(scope, { Children = { column }, Props = { Parent = parent } })
end

--- The last page: a tick that draws itself, and the answer.
local function buildDone(scope: Scope.Scope, parent: Frame, wants: (pixels: number) -> ())
	local answer = ReportStore.Answer:get()
	local drawn = Motion.spring(scope, 0)
	drawn:To(1, { Speed = 11, Bounce = 0, Delay = 0.16 })
	local grown = Motion.spring(scope, 0.4, Motion.Pop)
	grown:To(1)
	local text = Label(scope, {
		Text = if answer then answer.Text else "",
		Color = "Secondary",
		Wrapped = true,
		Props = {
			Name = "Text",
			LayoutOrder = 3,
			TextXAlignment = Enum.TextXAlignment.Center,
		},
	})
	New(scope, "Frame", {
		Name = "Column",
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	}, {
		Shape.padding(scope, 1, 6, 5, 6),
		Shape.column(scope, 2, { HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		New(scope, "Frame", {
			Name = "Mark",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(56, 56),
			BackgroundColor3 = Theme.color("Success"),
			BackgroundTransparency = 0.84,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UIScale", { Scale = grown.Value }),
			Icon(scope, {
				Name = "Check",
				Size = 28,
				Color = Theme.color("Success"),
				Drawn = drawn.Value,
				Props = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) },
			}) :: Instance,
		}),
		Label(scope, {
			Text = "Report sent",
			Size = "Title",
			Font = "SemiBold",
			Props = { Name = "Title", LayoutOrder = 2 },
		}) :: Instance,
		text,
		New(scope, "Frame", { Name = "Space", LayoutOrder = 4, Size = UDim2.fromOffset(0, 4) }),
		Button(scope, {
			Label = "Done",
			OnActivated = ReportStore.Close,
			Props = { LayoutOrder = 5, Size = UDim2.new(1, 0, 0, Theme.TOUCH_TARGET) },
		}) :: Instance,
	})
	TextHeight(scope, text)
	wants(DONE_HEIGHT)
end

return Theme.component("ReportForm", function(scope: Scope.Scope, options: Options)
	local people = watchPeople(scope)
	--- The one it is about. Stays when they leave, so that what was written isn't lost: the answer says so then.
	local person = State.value({ UserId = 0, Name = "", DisplayName = "" } :: Person)
	scope:Add(ReportStore.Target:observe(function(userId: number?)
		for _, one in people:get() do
			if one.UserId == userId then
				person:set(one)
			end
		end
	end))
	local page = State.computed(
		scope,
		{ ReportStore.Target, ReportStore.Answer, person },
		function(target: number?, answer: ReportStore.Answer?, one: Person): Page
			if answer and answer.IsOk then
				return "done"
			end
			return if target and one.UserId == target then "what" else "who"
		end
	)
	--- What each page would like, by its name.
	local wanted = State.value({} :: { [Page]: number })
	local height = State.computed(scope, { wanted, page }, function(all: { [Page]: number }, name: Page)
		return HEADER_HEIGHT + (all[name] or DONE_HEIGHT)
	end)

	local header: Frame
	local window = Floating(scope, {
		Layer = options.Layer,
		Name = "ReportForm",
		Open = ReportStore.IsOpen,
		Width = WIDTH,
		Height = height,
		From = ReportStore.From,
		BlurRank = 2,
		-- Under the button that opens it.
		Place = function(available: Vector2, size: Vector2): Vector2
			return Vector2.new(available.X - size.X - 12, 12)
		end,
		Focus = function(): GuiObject?
			return header:FindFirstChildWhichIsA("GuiButton", true)
		end,
		OnDismiss = ReportStore.Close,
	})
	local shortcut = ReportStore.Shortcut
	header = New(scope, "Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
		Parent = window.Body,
	}, {
		Shape.padding(scope, 0, 3, 0, 5),
		Shape.row(scope, 2),
		Label(scope, {
			Text = "Report a player",
			Size = "Title",
			Font = "SemiBold",
			Props = { Name = "Title", LayoutOrder = 1, Size = UDim2.fromScale(0, 1) },
		}) :: Instance,
		IconButton(scope, {
			Icon = "Close",
			Label = "Close",
			OnActivated = ReportStore.Close,
			Props = { LayoutOrder = 3 },
		}) :: Instance,
	})
	Shape.fill(scope).Parent = header:FindFirstChild("Title")
	local link: TextButton
	link = Button(scope, {
		Label = State.computed(scope, { shortcut }, function(value: ReportStore.Shortcut?)
			return if value and value.Open > 0 then `See reports ({value.Open})` else "See reports"
		end),
		Variant = "ghost",
		OnActivated = function()
			local value = shortcut:get()
			if value then
				ReportStore.Close()
				value.OnActivated(Measure.center(link))
			end
		end,
		Props = {
			Name = "SeeReports",
			LayoutOrder = 2,
			Visible = State.computed(scope, { shortcut }, function(value)
				return value ~= nil
			end),
			Parent = header,
		},
	})
	window.DragFrom(header)

	Swap(scope, {
		Key = page,
		Axis = "X",
		Direction = function(from: Page, to: Page)
			return if ORDER[to] < ORDER[from] then -1 else 1
		end,
		Build = function(own, name: Page, parent)
			local function wants(pixels: number)
				if wanted:get()[name] ~= pixels then
					local all = table.clone(wanted:get())
					all[name] = pixels
					wanted:set(all)
				end
			end
			if name == "who" then
				local field = buildWho(own, parent, people, wants)
				-- Typing comes first with a keyboard. On a phone it would cover the list.
				if ReportStore.IsOpen:get() and Device.Input:get() == "mouse" then
					own:Add(task.defer(function()
						field.Box:CaptureFocus()
					end))
				end
			elseif name == "what" then
				buildWhat(own, parent, person, wants)
			else
				buildDone(own, parent, wants)
			end
		end,
		Props = {
			Position = UDim2.fromOffset(0, HEADER_HEIGHT),
			Size = UDim2.new(1, 0, 1, -HEADER_HEIGHT),
			Parent = window.Body,
		},
	})
	return options.Layer
end)
