--!strict
--- Every check with what it looks for and where it stands, by the kind of signs it finds.

local AntiCheat = require("@Features/AntiCheat/Client/Stores/AntiCheat")
local Context = require("@Client/Apps/Panel/Context")
local Each = require("@Client/Core/Each")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local ListPage = require("@Client/Apps/Panel/ListPage")
local ListSearch = require("@Client/Apps/Panel/ListSearch")
local Meter = require("@Client/Components/Meter")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Parts = require("@Client/Apps/Panel/Parts")
local Pieces = require("./Pieces")
local Scope = require("@Client/Core/Scope")
local Scroller = require("@Client/Components/Scroller")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Status = require("@Client/Apps/Panel/Status")
local Theme = require("@Client/Theme")
local Views = require("@Features/AntiCheat/Shared/AntiCheatTypes")

type Scope = Scope.Scope
type Check = Views.Check
type Group = { Family: Views.Family, Checks: { Check } }

--- Colour tokens for how a check is doing.
local TONES: { [string]: string } = { good = "Success", busy = "Accent", warning = "Warning", off = "Faint" }

local Checks = {}

--- The colour for how a check is doing.
function Checks.ToneColor(scope: Scope, check: State.State<Check>): State.State<Color3>
	local order = { "good", "busy", "warning", "off" }
	local colors: { any } = { check }
	for _, tone in order do
		table.insert(colors, Theme.color(TONES[tone]))
	end
	return State.computed(scope, colors, function(current: Check, ...)
		return (select(table.find(order, current.Tone) or #order, ...))
	end)
end

local function idOf(check: Check): string
	return check.Id
end

--- Everything that matches a search, by family and in the order the server gives.
local function group(overview: Views.Overview?, search: string): { Group }
	local groups: { Group } = {}
	if not overview then
		return groups
	end
	for _, family in overview.Families do
		local found: { Check } = {}
		for _, check in overview.Checks do
			local text = `{check.Name} {check.About} {check.State} {family.Name}`
			if check.Family == family.Id and Parts.Matches(text, search) then
				table.insert(found, check)
			end
		end
		if #found > 0 then
			table.insert(groups, { Family = family, Checks = found })
		end
	end
	return groups
end

local function row(scope: Scope, parent: Instance, order: State.State<number>, check: State.State<Check>)
	local id = check:get().Id
	local isSelected = State.computed(scope, { AntiCheat.Shown }, function(shown)
		return shown ~= nil and shown.Kind == "check" and shown.Id == id
	end)
	local root: TextButton = New(scope, "TextButton", {
		Name = id,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				AntiCheat.Show({ Kind = "check", Id = id })
			end,
		},
		Parent = parent,
	}, { Shape.corner(scope, "Control") })
	local interaction = Interaction.watch(scope, root)
	local fill = State.computed(
		scope,
		{ isSelected, Theme.color("Selected"), Theme.color("Hover") },
		function(selected, marked, hover)
			return if selected then marked else hover
		end
	)
	scope:Add(Motion.follow(scope, fill, Motion.Hover):observe(function(color)
		root.BackgroundColor3 = color
	end))
	local opacity = Motion.follow(
		scope,
		State.computed(scope, { isSelected, interaction.State }, function(selected, state)
			return if selected or state ~= "rest" then 0 else 1
		end),
		Motion.Hover
	)
	scope:Add(opacity:observe(function(value)
		root.BackgroundTransparency = math.clamp(value, 0, 1)
	end))

	local name = Label(scope, {
		Text = State.computed(scope, { check }, function(current)
			return current.Name
		end),
		Font = "Medium",
		Props = { Name = "Name", LayoutOrder = 1 },
	})
	Shape.fill(scope).Parent = name
	New(scope, "Frame", {
		Name = "Contents",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	}, {
		Shape.padding(scope, 2, 2.5),
		Shape.column(scope, 0.5),
		New(scope, "Frame", {
			Name = "Line",
			LayoutOrder = 1,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
		}, {
			Shape.row(scope, 1.5),
			name,
			New(scope, "Frame", {
				Name = "Dot",
				LayoutOrder = 2,
				Size = UDim2.fromOffset(8, 8),
				BackgroundColor3 = Motion.follow(scope, Checks.ToneColor(scope, check), Motion.Fade),
				BackgroundTransparency = 0,
			}, { Shape.corner(scope, "Round") }),
			Label(scope, {
				Text = State.computed(scope, { check }, function(current)
					return current.State
				end),
				Size = "Small",
				Color = "Secondary",
				Props = { Name = "State", LayoutOrder = 3 },
			}) :: Instance,
		}),
		Label(scope, {
			Text = State.computed(scope, { check }, function(current)
				return current.About
			end),
			Size = "Small",
			Color = "Secondary",
			Wrapped = true,
			Props = { Name = "About", LayoutOrder = 2 },
		}) :: Instance,
		New(scope, "Frame", {
			Name = "Progress",
			LayoutOrder = 3,
			Size = UDim2.new(1, 0, 0, 9),
			Visible = State.computed(scope, { check }, function(current)
				return current.Tone == "busy" and current.Progress ~= nil
			end),
		}, {
			Meter(scope, {
				Content = State.computed(scope, { check, Theme.color("Accent") }, Checks.Progress),
				Props = { Position = UDim2.fromOffset(0, 4), Size = UDim2.new(1, 0, 0, 4) },
			}) :: Instance,
		}),
	})
end

--- How far a check is with learning, as a meter.
function Checks.Progress(check: Check, color: Color3): Meter.Content
	return { Max = 1, Parts = { { Key = "", Value = check.Progress or 0, Color = color } } }
end

--- Fills the parent with the list.
function Checks.Create(scope: Scope, context: Context.Context, parent: Frame)
	local query = AntiCheat.Overview
	local search = AntiCheat.Search.checks
	local groups = State.computed(scope, { query.Data, search }, group)
	--- In the order they are listed, for the arrow keys.
	local function list(): { Check }
		local all = {}
		for _, current in groups:get() do
			table.move(current.Checks, 1, #current.Checks, #all + 1, all)
		end
		return all
	end
	local function show(check: Check?)
		if check then
			AntiCheat.Show({ Kind = "check", Id = check.Id })
		end
	end
	ListSearch(scope, context, {
		Text = search,
		Placeholder = "Search checks",
		OnMove = function(step)
			local shown = AntiCheat.Shown:get()
			if not context.Narrow:get() then
				local current = if shown and shown.Kind == "check" then shown.Id else nil
				show(ListPage.Neighbour(list(), current, idOf, step))
			end
		end,
		OnSubmit = function()
			show(list()[1])
		end,
		Props = Pieces.Search(scope, context, parent),
	})
	local area = ListPage.Area(scope, context, parent)
	local column = Scroller(scope, {
		Gap = 2,
		Padding = 1.5,
		Props = { Parent = area },
	})
	Each(scope, groups, function(current: Group)
		return current.Family.Id
	end, function(entry)
		local own = entry.Scope
		local section: Frame = New(own, "Frame", {
			Name = entry.Item:get().Family.Id,
			LayoutOrder = entry.Index,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			Parent = column,
		}, {
			Shape.column(own, 0),
			New(own, "Frame", { Name = "Heading", LayoutOrder = -1, Size = UDim2.new(1, 0, 0, 28) }, {
				Shape.padding(own, 0, 2.5),
				Label(own, {
					Text = entry.Item:get().Family.Name,
					Size = "Small",
					Font = "SemiBold",
					Color = "Secondary",
					Props = { Size = UDim2.fromScale(1, 1) },
				}) :: Instance,
			}),
		})
		Each(
			own,
			State.computed(own, { entry.Item }, function(current: Group)
				return current.Checks
			end),
			idOf,
			function(check)
				row(check.Scope, section, check.Index, check.Item)
				return nil
			end
		)
		return nil
	end)

	Status.Create(scope, {
		Info = State.computed(
			scope,
			{ query.Data, query.Problem, query.Loading, groups, search },
			function(data, problem, loading, found, text): Status.Info?
				local waiting = Status.ofQuery(query, "the checks", data, problem, loading)
				if waiting or #found > 0 then
					return waiting
				elseif not data.IsOn then
					return {
						Icon = "Shield",
						Title = "The anti-cheat is turned off",
						Text = "Set Enabled to true in Config.AntiCheat to use it.",
					}
				end
				return {
					Icon = "Search",
					Title = `No check matches "{text}"`,
					Text = "Search by name or by what it looks for, such as walls or flying.",
				}
			end
		),
		Parent = area,
	})
end

return Checks
