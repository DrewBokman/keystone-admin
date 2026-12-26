--!strict
--- How it went today, what waits for an answer, and what can be better about the setup.

local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Button = require("@Client/Components/Button")
local Checkbox = require("@Client/Components/Checkbox")
local Context = require("@Client/Apps/Panel/Context")
local Counter = require("@Client/Components/Counter")
local Each = require("@Client/Core/Each")
local Header = require("@Client/Apps/Panel/Header")
local Icon = require("@Client/Components/Icon")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Meter = require("@Client/Components/Meter")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Pieces = require("./Pieces")
local Question = require("./Question")
local Reveal = require("@Client/Components/Reveal")
local Scope = require("@Client/Core/Scope")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Theme = require("@Client/Theme")
local Views = require("@Features/AntiCheat/Shared/AntiCheatTypes")
local Words = require("@Client/Apps/Panel/Words")

type Scope = Scope.Scope
type Check = Views.Check

type Kind = { Kind: string, Title: string, Icon: Icon.Name, Color: string }

--- How each kind of finding in the setup report looks, in the order they are shown. The first is what needs doing.
local KINDS: { Kind } = {
	{ Kind = "problem", Title = "To do", Icon = "Alert", Color = "Warning" },
	{ Kind = "note", Title = "Worth knowing", Icon = "Info", Color = "Secondary" },
	{ Kind = "ok", Title = "Fine", Icon = "Check", Color = "Success" },
}

--- So many suspended checks get a card of their own. More share one.
local MAX_SUSPENDED = 2

local function idOf(check: Check): string
	return check.Id
end

--- One number of today with what it counts.
local function tile(scope: Scope, order: number, value: State.State<number>, label: string): Frame
	local card = New(scope, "Frame", {
		Name = label,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1 / 3, 0),
		BackgroundColor3 = Theme.color("Raised"),
		BackgroundTransparency = 0,
	}, {
		Shape.corner(scope, "Control"),
		Shape.padding(scope, 3, 3.5),
		Shape.column(scope, 0.5),
		Shape.fill(scope),
		Counter(scope, {
			Text = State.computed(scope, { value }, tostring),
			Size = "Display",
			Font = "SemiBold",
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		Label(scope, {
			Text = label,
			Size = "Small",
			Color = "Secondary",
			Props = {
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
			},
		}) :: Instance,
	})
	return card
end

--- A check that was suspended, and the way to let it act again.
local function suspended(scope: Scope, parent: Instance, order: State.Can<number>, check: State.State<Check>)
	local card = Pieces.Card(scope, parent, order, { Name = "Suspended" })
	Label(scope, {
		Text = State.computed(scope, { check }, function(current)
			return `"{current.Name}" is paused`
		end),
		Font = "SemiBold",
		Props = { LayoutOrder = 1, Parent = card },
	})
	Pieces.Text(
		scope,
		card,
		2,
		State.computed(scope, { check }, function(current): string
			return current.Detail or ""
		end)
	)
	local canUse = Pieces.CanUse(scope, "acmode")
	local button: TextButton
	button = Button(scope, {
		Label = "Let it act again",
		OnActivated = function()
			Pieces.Run(`acmode {check:get().Id} on`, Measure.center(button))
		end,
		Props = {
			LayoutOrder = 3,
			Visible = canUse,
			Parent = card,
		},
	}) :: TextButton
	Pieces.Text(
		scope,
		card,
		4,
		"Only if they were all cheating. Otherwise it is best left alone.",
		"Secondary",
		{
			Name = "Follows",
			Visible = canUse,
		}
	)
end

--- One line of a checkbox, for being told or not.
local function alerts(scope: Scope, parent: Instance, order: number, overview: State.State<Views.Overview?>)
	local isOn = State.computed(scope, { overview }, function(data: Views.Overview?)
		return data ~= nil and data.Alerts == true
	end)
	local root: TextButton
	root = New(scope, "TextButton", {
		Name = "Alerts",
		LayoutOrder = order,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = State.computed(scope, { overview }, function(data: Views.Overview?)
			return data ~= nil and data.Alerts ~= nil
		end),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				Pieces.Run(`acalerts {if isOn:get() then "off" else "on"}`, Measure.center(root))
			end,
		},
		Parent = parent,
	})
	Interaction.wash(scope, root)
	New(scope, "Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), Parent = root }, {
		Shape.row(scope, 2.5),
		Checkbox(scope, { Checked = isOn, Props = { LayoutOrder = 1 } }) :: Instance,
		Label(scope, {
			Text = "Tell me when it finds something",
			Props = { LayoutOrder = 2 },
		}) :: Instance,
	})
end

return function(scope: Scope, context: Context.Context, parent: Frame)
	local query = AntiCheat.Overview
	local overview = query.Data
	Header(scope, context, {
		Title = "Overview",
		Subtitle = "This server, in the last 24 hours",
		OnBack = function()
			AntiCheat.Show(nil)
		end,
		Props = { Parent = parent },
	})
	local column = Parts.Column(scope, context, parent, 5)
	local isReady = State.computed(scope, { overview }, function(data: Views.Overview?)
		return data ~= nil and data.IsOn
	end)
	column.Visible = isReady:get()
	scope:Add(isReady:onChange(function(ready)
		column.Visible = ready
	end))
	--- A number of the overview.
	local function read(get: (data: Views.Overview) -> any, default: any): State.State<any>
		return State.computed(scope, { overview }, function(data: Views.Overview?)
			local value = if data then get(data) else nil
			return if value == nil then default else value
		end)
	end
	--- The checks for which something is true.
	local function select(matches: (check: Check) -> boolean): State.State<{ Check }>
		return State.computed(scope, { overview }, function(data: Views.Overview?)
			local found = {}
			for _, check in if data then data.Checks else {} do
				if matches(check) then
					table.insert(found, check)
				end
			end
			return found
		end)
	end
	local function isFilled(list: State.State<{ any }>): State.State<boolean>
		return State.computed(scope, { list }, function(items)
			return #items > 0
		end)
	end

	local today = Parts.Section(scope, column, 1)
	New(scope, "Frame", {
		Name = "Today",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = today,
	}, {
		Shape.row(scope, 2),
		tile(
			scope,
			1,
			read(function(data)
				return data.IncidentsToday
			end, 0),
			"Incidents"
		),
		tile(
			scope,
			2,
			read(function(data)
				return data.NoticesToday
			end, 0),
			"Notices"
		),
		tile(
			scope,
			3,
			read(function(data)
				return data.RemovedToday
			end, 0),
			"Removed"
		),
	})

	--- A button that goes to the list of checks.
	local function openChecks(label: string): Instance
		return Button(scope, {
			Label = label,
			OnActivated = function()
				State.batch(function()
					AntiCheat.Tab:set("checks")
					if context.Narrow:get() then
						AntiCheat.Show(nil)
					end
				end)
			end,
			Props = { Name = "Checks" },
		}) :: Instance
	end

	local questions = select(function(check)
		return check.Question ~= nil
	end)
	local asked = Parts.Section(scope, column, 2, "Waiting for an answer", { Visible = isFilled(questions) })
	Each(scope, questions, idOf, function(entry)
		Question(entry.Scope, asked, entry.Index, entry.Item)
		return nil
	end)

	local stopped = select(function(check)
		return check.IsSuspended
	end)
	local held = Parts.Section(scope, column, 3, "Paused", { Visible = isFilled(stopped) })
	--- Many at once say the same, so they share one card.
	local areMany = State.computed(scope, { stopped }, function(list: { Check })
		return #list > MAX_SUSPENDED
	end)
	local shared = Pieces.Card(scope, held, 0, { Name = "Many", Visible = areMany })
	Label(scope, {
		Text = State.computed(scope, { stopped }, function(list: { Check })
			return `{#list} checks are paused`
		end),
		Font = "SemiBold",
		Props = { LayoutOrder = 1, Parent = shared },
	})
	Pieces.Text(
		scope,
		shared,
		2,
		State.computed(scope, { stopped }, function(list: { Check })
			local names = {}
			for _, check in list do
				table.insert(names, check.Name)
			end
			return `{table.concat(names, ", ")}. Many players at once are more likely a mistake than cheating. `
				.. "Each check says when it acts again."
		end)
	)
	Pieces.Buttons(scope, shared, 3, { openChecks("See the checks") })
	local few = State.computed(scope, { stopped, areMany }, function(list: { Check }, many): { Check }
		return if many then {} else list
	end)
	Each(scope, few, idOf, function(entry)
		suspended(entry.Scope, held, entry.Index, entry.Item)
		return nil
	end)

	local learning = read(function(data)
		return data.Learning
	end, 0)
	local teach = Parts.Section(scope, column, 4, "Learning", {
		Visible = State.computed(scope, { learning }, function(count)
			return count > 0
		end),
	})
	Pieces.Text(
		scope,
		teach,
		1,
		State.computed(scope, { learning }, function(count)
			return `{Words.count(count, "check")} still learn{if count == 1 then "s" else ""} what is normal in this `
				.. "game. They only watch until then."
		end)
	)
	Meter(scope, {
		Content = State.computed(
			scope,
			{ overview, Theme.color("Accent") },
			function(data: Views.Overview?, color): Meter.Content
				local sum, count = 0, 0
				for _, check in if data then data.Checks else {} do
					if check.Tone == "busy" then
						sum += check.Progress or 0
						count += 1
					end
				end
				return {
					Max = 1,
					Parts = { { Key = "", Value = if count > 0 then sum / count else 0, Color = color } },
				}
			end
		),
		Props = { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 6), Parent = teach },
	})
	Pieces.Buttons(scope, teach, 3, { openChecks("See how far each is") })

	local devices = State.computed(scope, { overview }, function(data: Views.Overview?)
		return if data then data.Devices else nil
	end)
	--- Something about the devices, for as long as there is anything.
	local function ofDevices(get: (data: Views.Devices) -> any, default: any): State.State<any>
		return State.computed(scope, { devices }, function(data: Views.Devices?)
			return if data then get(data) else default
		end)
	end
	local asking = Parts.Section(scope, column, 5, "Players' devices", {
		Visible = ofDevices(function()
			return true
		end, false),
	})
	Pieces.Text(
		scope,
		asking,
		1,
		State.computed(scope, { devices }, function(data: Views.Devices?): string
			return if data then data.Text else ""
		end)
	)
	Pieces.Text(
		scope,
		asking,
		2,
		"Small scripts there show that Keystone still runs. What they find is a hint, and never enough for a kick by "
			.. "score.",
		"Secondary"
	)
	local switch: TextButton
	switch = Button(scope, {
		Label = ofDevices(function(data)
			return if data.IsOn then "Turn them off here" else "Turn them on here"
		end, ""),
		OnActivated = function()
			local current = devices:get()
			if current then
				Pieces.Run(`acmode client {if current.IsOn then "off" else "on"}`, Measure.center(switch))
			end
		end,
		Props = {
			Name = "Client",
			LayoutOrder = 3,
			Visible = ofDevices(function(data)
				return data.CanSwitch
			end, false),
			Parent = asking,
		},
	}) :: TextButton

	alerts(scope, Parts.Section(scope, column, 6), 1, overview)

	local notes = read(function(data)
		return data.Notes
	end, {})
	local setup = read(function(data)
		return data.Setup
	end, {})
	local canConfigure = read(function(data)
		return data.CanConfigure
	end, false)
	local report = Parts.Section(scope, column, 7, "Setup report", {
		Visible = State.computed(scope, { canConfigure, notes }, function(can, list)
			return can or #list > 0
		end),
	})
	Pieces.Text(scope, report, 1, "Looking at how the game is set up", "Secondary", {
		Visible = State.computed(scope, { setup, canConfigure }, function(list, can)
			return can and #list == 0
		end),
	})
	--- Whether what isn't a problem is listed too.
	local showsMore = State.value(false)
	--- Whether a finding is about something with a section of its own. The report is older than what those say, so it is
	--- left out even when the section is gone.
	local function isShownAbove(finding: Views.Finding): boolean
		local id = finding.Id or ""
		return id == "learning"
			or string.find(id, "^question ") ~= nil
			or string.find(id, "^suspended ") ~= nil
	end
	--- What there is to do is always there. The rest is for those who want to know.
	local hasMore = State.computed(
		scope,
		{ setup, notes },
		function(list: { Views.Finding }, extra: { string })
			if #extra > 0 then
				return true
			end
			for _, finding in list do
				if finding.Kind ~= "problem" and not isShownAbove(finding) then
					return true
				end
			end
			return false
		end
	)
	local hasProblem = State.computed(scope, { setup }, function(list: { Views.Finding })
		for _, finding in list do
			if finding.Kind == "problem" and not isShownAbove(finding) then
				return true
			end
		end
		return false
	end)
	Pieces.Text(scope, report, 2, "Nothing to do.", "Secondary", {
		Name = "Nothing",
		Visible = State.computed(scope, { setup, hasProblem }, function(list, has)
			return #list > 0 and not has
		end),
	})
	--- A card with the findings of one kind.
	local function list(own: Scope, content: Instance, place: number, kind: Kind)
		local texts = State.computed(
			own,
			{ setup, notes },
			function(all: { Views.Finding }, extra: { string })
				local found: { string } = {}
				for _, finding in all do
					if finding.Kind == kind.Kind and not isShownAbove(finding) then
						table.insert(found, finding.Text)
					end
				end
				if kind.Kind == "note" then
					table.move(extra, 1, #extra, #found + 1, found)
				end
				return found
			end
		)
		local card = Pieces.Card(own, content, place, {
			Name = kind.Title,
			Visible = State.computed(own, { texts }, function(found)
				return #found > 0
			end),
		})
		Label(own, {
			Text = kind.Title,
			Font = "SemiBold",
			Props = { LayoutOrder = 0, Parent = card },
		})
		Each(own, texts, function(text: string)
			return text
		end, function(entry)
			Pieces.Point(entry.Scope, card, entry.Index, kind.Icon, kind.Color, entry.Item)
			return nil
		end)
	end
	list(scope, report, 3, KINDS[1])
	Pieces.Buttons(scope, report, 4, {
		Button(scope, {
			Label = State.computed(scope, { showsMore }, function(isOpen)
				return if isOpen then "Hide the rest" else "Show the rest"
			end),
			OnActivated = function()
				showsMore:set(not showsMore:get())
			end,
			Props = { Name = "Rest" },
		}) :: Instance,
	}, { Visible = hasMore })
	Reveal(scope, {
		Open = State.computed(scope, { showsMore, hasMore }, function(isOpen, has)
			return isOpen and has
		end),
		Build = function(own, content)
			Shape.column(own, 2).Parent = content
			for place = 2, #KINDS do
				list(own, content, place, KINDS[place])
			end
		end,
		Props = { LayoutOrder = 5, Parent = report },
	})
	New(scope, "Frame", { Name = "End", LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 1), Parent = column })

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ overview, query.Problem, query.Loading },
			function(data, problem, loading): Status.Info?
				local waiting = Status.ofQuery(query, "the overview", data, problem, loading)
				if waiting or data.IsOn then
					return waiting
				end
				return {
					Icon = "Shield",
					Title = "The anti-cheat is turned off",
					Text = "Set Enabled to true in Config.AntiCheat to use it.",
				}
			end
		),
		Parent = parent,
	})
end
