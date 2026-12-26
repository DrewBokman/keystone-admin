--!strict
--- What was run, said, who came and went, and what the anti-cheat found.

local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Button = require("@Client/Components/Button")
local Context = require("@Client/Apps/Panel/Context")
local Each = require("@Client/Core/Each")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local ListSearch = require("@Client/Apps/Panel/ListSearch")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local Net = require("@Client/Stores/Net")
local New = require("@Client/Core/New")
local Pages = require("@Client/Apps/Panel/Pages")
local Panel = require("@Client/Stores/Panel")
local Parts = require("@Client/Apps/Panel/Parts")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local Split = require("@Client/Apps/Panel/Split")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Tabs = require("@Client/Components/Tabs")
local Theme = require("@Client/Theme")
local Toasts = require("@Client/Stores/Toasts")
local Undo = require("@Features/Undo/Client/Stores/Undo")
local VirtualList = require("@Client/Components/VirtualList")
local Windows = require("@Client/Stores/Windows")
local Words = require("@Client/Apps/Panel/Words")

--- As the "logs" query gives them, with a key that is still the same after the next refresh.
type Entry = {
	Key: string,
	Time: number,
	UserId: number,
	Name: string,
	Text: string,
	Ok: boolean?,
	CutId: number?,
	Missing: number?,
	Ran: string?,
	Note: string?,
	Undo: (number | boolean)?,
}

type Kind = { Label: string, Icon: Icon.Name, Title: string, Text: string }

local KINDS: { [string]: Kind } = {
	commands = {
		Label = "Commands",
		Icon = "Prompt",
		Title = "No commands yet",
		Text = "Commands that anyone runs show up here.",
	},
	chat = {
		Label = "Chat",
		Icon = "List",
		Title = "No messages yet",
		Text = "What players say shows up here.",
	},
	joins = {
		Label = "Joins",
		Icon = "People",
		Title = "Nobody came or went yet",
		Text = "Players who join and leave show up here.",
	},
	anticheat = {
		Label = "Anti-cheat",
		Icon = "Shield",
		Title = "Nothing was found yet",
		Text = "What the anti-cheat finds and does shows up here.",
	},
}

--- Instead of an empty chat log, when Roblox keeps the text of chat to itself.
local NO_TEXT = {
	Icon = "List",
	Title = "Roblox no longer tells games what people say",
	Text = "Give moderators read-only chat in Roblox's settings to follow along.",
}

local function keyOf(entry: Entry): string
	return entry.Key
end

--- Pixels between the button for undoing and the end of its row.
local UNDO_MARGIN = 6
--- Its arrow goes round once.
local UNDO_TURN: Motion.Preset = { Speed = 9, Bounce = 0.2 }

--- What "undo" takes to put back what an entry did, or nil when there is nothing to undo or it is undone.
local function undoable(entry: Entry, done: { [number]: boolean }): number?
	local id = entry.Undo
	return if type(id) == "number" and not done[id] then id else nil
end

local function isUndone(entry: Entry, done: { [number]: boolean }): boolean
	local id = entry.Undo
	return id == true or (type(id) == "number" and done[id] == true)
end

--- A button that undoes an entry of the player's own. Gone once there is nothing left to undo.
local function undoButton(
	scope: Scope.Scope,
	entry: State.State<any>,
	variant: Button.Variant,
	props: New.Properties
): Frame
	local isBusy = State.value(false)
	local turn = Motion.spring(scope, 0, UNDO_TURN)
	local button: TextButton
	button = Button(scope, {
		Label = "Undo",
		Icon = "Undo",
		Variant = variant,
		Turn = turn.Value,
		Disabled = isBusy,
		OnActivated = function()
			local id = undoable(entry:get(), Undo.Done:get())
			if not id then
				return
			end
			isBusy:set(true)
			turn:To(turn:Target() - 360)
			task.spawn(function()
				local result = Undo.Run(id)
				Toasts.Report({ result }, Measure.center(button))
				if not scope:IsDestroyed() then
					isBusy:set(false)
				end
			end)
		end,
		Props = { Name = "Undo" },
	}) :: TextButton
	return New(scope, "Frame", {
		Name = "UndoPlace",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.fromOffset(0, height)
		end),
		Visible = State.computed(scope, { entry, Undo.Done }, function(item: Entry, done)
			return undoable(item, done) ~= nil
		end),
	}, { button }, props)
end

--- Gives every entry a key. The same thing may have happened twice in one second.
local function read(entries: { any }): { Entry }
	local seen: { [string]: number } = {}
	local result: { Entry } = {}
	-- From the oldest, as newer ones come in at the top.
	for index = #entries, 1, -1 do
		local entry = entries[index]
		local key = `{entry.Time} {entry.UserId} {entry.Text}`
		seen[key] = (seen[key] or 0) + 1
		local copy = table.clone(entry)
		copy.Key = `{key} {seen[key]}`
		result[index] = copy
	end
	return result
end

local function details(scope: Scope.Scope, context: Context.Context, entry: Entry, parent: Frame)
	local isCommand = entry.Ok ~= nil
	Header(scope, context, {
		Title = entry.Name,
		Subtitle = State.computed(scope, { context.Now }, function(now)
			return Words.ago(entry.Time, now)
		end),
		OnBack = function()
			Panel.LogEntry:set(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local main = Parts.Section(scope, column, 1)
	local text = State.value(entry.Text)
	Parts.CopyBox(scope, main, 1, text, if isCommand then "Mono" else "Regular")
	local missing = State.value(if entry.CutId then 0 else entry.Missing or 0)
	Label(scope, {
		Text = State.computed(scope, { missing }, function(count)
			return `The log didn't keep {Words.count(count, "more character")}.`
		end),
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = {
			Name = "Missing",
			LayoutOrder = 2,
			Visible = State.computed(scope, { missing }, function(count)
				return count > 0
			end),
			Parent = main,
		},
	})
	if entry.Note then
		Parts.Note(scope, main, 3, "Warning", entry.Note)
	end
	if entry.CutId then
		-- The list only has the beginning of code.
		task.spawn(function()
			local ok, answer = Net.Query("logentry", { Id = entry.CutId })
			if ok and answer.Text and not scope:IsDestroyed() then
				text:set(answer.Text)
				missing:set(answer.Missing or 0)
			end
		end)
	end

	local tools: { Instance } = { Shape.row(scope, 2, { Wraps = true }) }
	if Pages.IsAllowed("players", Session.Catalog:get()) then
		table.insert(
			tools,
			Button(scope, {
				Label = "Show player",
				OnActivated = function()
					State.batch(function()
						Panel.Go("players")
						Panel.ShowPerson(entry.UserId)
					end)
				end,
				Props = { LayoutOrder = 1 },
			}) :: Instance
		)
	end
	if Panel.LogKind:get() == "anticheat" and AntiCheat.IsAllowed() then
		table.insert(
			tools,
			Button(scope, {
				Label = "Why",
				OnActivated = function()
					AntiCheat.Open(entry.UserId)
				end,
				Props = { Name = "Why", LayoutOrder = 0 },
			}) :: Instance
		)
	end
	-- The bar has one line, and long code belongs in the editor.
	if isCommand and not entry.CutId and not string.find(entry.Text, "\n", 1, true) then
		local edit: TextButton
		edit = Button(scope, {
			Label = "Open in the command bar",
			OnActivated = function()
				Windows.OpenBar(entry.Text, Measure.center(edit))
			end,
			Props = { Name = "Edit", LayoutOrder = 2 },
		}) :: TextButton
		table.insert(tools, edit)
	end
	if entry.Undo then
		table.insert(tools, undoButton(scope, State.value(entry), "secondary", { LayoutOrder = -1 }))
	end
	if #tools > 1 then
		New(scope, "Frame", {
			Name = "Tools",
			LayoutOrder = 4,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = main,
		}, tools)
	end

	local facts = Parts.Section(scope, column, 2, "About")
	Parts.Fact(scope, facts, 1, "Time", Words.exact(entry.Time))
	if isCommand then
		Parts.Fact(
			scope,
			facts,
			2,
			"Result",
			State.computed(scope, { Undo.Done }, function(done)
				return if not entry.Ok
					then "It didn't work"
					elseif isUndone(entry, done) then "It worked, and you undid it"
					else "It worked"
			end)
		)
	end
	if entry.Ran then
		Parts.Fact(scope, facts, 3, "Ran", entry.Ran)
	end
	Parts.Fact(scope, facts, 4, "User ID", tostring(entry.UserId), { Copy = true })
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame)
	local query = Panel.Logs
	local search = Panel.Search.logs
	local kind = Panel.LogKind
	--- The answer, if it is about the log that is open now.
	local data = State.computed(scope, { query.Data, kind }, function(answer, wanted)
		return if answer and answer.Kind == wanted then answer else nil
	end)
	local entries = State.computed(scope, { data }, function(answer): { Entry }
		return if answer then read(answer.Entries) else {}
	end)
	--- The logs this player may read. Only the server knows them.
	local kinds = State.computed(scope, { query.Data }, function(answer): { string }
		return if answer then answer.Kinds else {}
	end)
	local function load()
		query.Load({ Kind = kind:get(), Search = search:get() })
	end
	scope:Add(context.Open:observe(function(isOpen)
		if isOpen then
			load()
		end
	end))
	scope:Add(kind:onChange(load))
	scope:Add(search:onChange(function(text)
		query.LoadSoon({ Kind = kind:get(), Search = text })
	end))

	local list = Split(scope, context, {
		Key = State.computed(scope, { Panel.LogEntry }, function(entry)
			return if entry then entry.Key else nil
		end),
		Build = function(own, _, content)
			local entry = Panel.LogEntry:get()
			if entry then
				details(own, context, entry, content)
			end
		end,
		Placeholder = {
			Icon = "List",
			Title = "Select an entry",
			Text = "See all of it, when it was, and copy it.",
		},
		Direction = function(from, to)
			local before = ListPage.IndexOf(entries:get(), from, keyOf) or 0
			local after = ListPage.IndexOf(entries:get(), to, keyOf) or 0
			return if after < before then -1 else 1
		end,
		OnBack = function()
			Panel.LogEntry:set(nil)
		end,
		ListWidth = 360,
		Parent = parent,
	})
	Header(scope, context, {
		Title = "Logs",
		UnderClose = context.Narrow,
		Tools = {
			Button(scope, {
				Label = State.computed(scope, { query.Loading }, function(loading)
					return if loading then "Loading" else "Refresh"
				end),
				Variant = "ghost",
				Disabled = query.Loading,
				OnActivated = load,
				Props = { Name = "Refresh" },
			}) :: Instance,
		},
		Props = { Parent = list },
	})

	-- Tabs don't change once they are made, so there is one set per list of logs.
	Each(
		scope,
		State.computed(scope, { kinds }, function(names): { string }
			return if #names > 1 then { table.concat(names, " ") } else {}
		end),
		function(names)
			return names
		end,
		function(entry)
			local items = {}
			for _, name in string.split(entry.Item:get(), " ") do
				local known = KINDS[name]
				table.insert(items, { Id = name, Label = if known then known.Label else name })
			end
			Tabs(entry.Scope, {
				Items = items,
				Selected = kind,
				OnSelected = function(id)
					State.batch(function()
						Panel.LogEntry:set(nil)
						kind:set(id)
					end)
				end,
				-- More than three take the room that their names need.
				Stretch = #items <= 3,
				Props = ListPage.Field(entry.Scope, context, list),
			})
			return nil
		end
	)
	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search names and text",
		OnMove = function(step)
			local entry = ListPage.Neighbour(
				entries:get(),
				if Panel.LogEntry:get() then Panel.LogEntry:get().Key else nil,
				keyOf,
				step
			)
			if entry and not context.Narrow:get() then
				Panel.LogEntry:set(entry)
			end
		end,
		Props = ListPage.Field(scope, context, list, 1),
	})

	local area = ListPage.Area(scope, context, list, { Fields = 2 })
	-- All rows leave room for the button while one of them has it, so that the times stay below each other.
	local undoWidth = State.value(0)
	local right = State.computed(
		scope,
		{ entries, Undo.Done, undoWidth },
		function(items: { Entry }, done, width): number
			for _, entry in items do
				if undoable(entry, done) then
					return width + 2 * UNDO_MARGIN
				end
			end
			return 12
		end
	)
	local view = VirtualList(scope, {
		Items = entries,
		RowHeight = Parts.TwoLines,
		Padding = 6,
		Key = keyOf,
		Selected = State.computed(scope, { entries, Panel.LogEntry }, function(items, entry)
			return if entry then ListPage.IndexOf(items, entry.Key, keyOf) else nil
		end),
		CreateRow = function(own, row)
			local item = row.Item
			local isPointedAt = State.computed(
				own,
				{ Interaction.watch(own, row.Button).State },
				function(state)
					return state ~= "rest"
				end
			)
			local place = undoButton(own, item, "ghost", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -UNDO_MARGIN, 0.5, 0),
				Parent = row.Button,
			})
			local function measure()
				local width = math.ceil(Measure.size(place).X)
				if place.Visible and width > 0 then
					undoWidth:set(width)
				end
			end
			own:Connect(place:GetPropertyChangedSignal("AbsoluteSize"), measure)
			own:Connect(place:GetPropertyChangedSignal("Visible"), measure)
			measure()
			Parts.Lines(own, {
				Right = right,
				Title = State.computed(own, { item }, function(entry: Entry)
					return entry.Name
				end),
				Detail = State.computed(own, { item }, function(entry: Entry)
					-- Code has lines, and a row shows one.
					return (string.gsub(entry.Text, "%s+", " "))
				end),
				DetailFont = State.computed(
					own,
					{ item, Theme.font("Mono"), Theme.font("Regular") },
					function(entry: Entry, mono, regular): Font
						return if entry.Ok ~= nil then mono else regular
					end
				),
				Aside = State.computed(
					own,
					{ item, context.Now, isPointedAt },
					function(entry: Entry, now, pointed)
						return if pointed then Words.exact(entry.Time) else Words.ago(entry.Time, now)
					end
				),
				Below = State.computed(own, { item, Undo.Done }, function(entry: Entry, done)
					return if entry.Ok == false
						then "Failed"
						elseif isUndone(entry, done) then "Undone"
						else ""
				end),
				Dot = State.computed(own, { item, Theme.color("Danger") }, function(entry: Entry, danger)
					return if entry.Ok == false then danger else nil
				end),
				Parent = row.Button,
			})
		end,
		OnActivated = function(entry: Entry)
			Panel.LogEntry:set(entry)
		end,
		Props = { Parent = area },
	})
	view.Cascade()
	scope:Add(kind:onChange(function()
		view.ScrollToTop()
	end))

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ data, query.Problem, query.Loading, search },
			function(answer, problem, loading, text): Status.Info?
				local waiting = Status.ofQuery(query, "the logs", answer, problem, loading)
				if waiting or #answer.Entries > 0 then
					return waiting
				elseif not table.find(answer.Kinds, answer.Kind) then
					return {
						Icon = "Key",
						Title = "Your role can't read this log",
						Text = "Ask someone who manages roles here.",
					}
				elseif text ~= "" and not answer.NoText then
					return {
						Icon = "Search",
						Title = `Nothing matches "{text}"`,
						Text = "Try part of a name or of what was written.",
					}
				end
				return (if answer.NoText then NO_TEXT else KINDS[answer.Kind]) :: any
			end
		),
		Parent = area,
	})
end
