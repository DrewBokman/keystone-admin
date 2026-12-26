--!strict
--- What saving the changes does, as the server worked it out: where they go, who gains or loses what, and each value
--- before and after. Nothing is saved from here: the bar below has the button for that.

local Blocks = require("./Blocks")
local Button = require("@Client/Components/Button")
local Checkbox = require("@Client/Components/Checkbox")
local Context = require("@Client/Apps/Panel/Context")
local EmptyState = require("@Client/Components/EmptyState")
local GameSettings = require("@Features/Settings/Client/Stores/GameSettings")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Interaction = require("@Client/Components/Interaction")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local Motion = require("@Client/Theme/Motion")
local New = require("@Client/Core/New")
local Pieces = require("@Features/AntiCheat/Client/Panel/AntiCheat/Pieces")
local Say = require("./Say")
local Scope = require("@Client/Core/Scope")
local SettingsTypes = require("@Shared/SettingsTypes")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local Theme = require("@Client/Theme")
local TickRow = require("./TickRow")
local Values = require("@Features/Settings/Client/Stores/GameSettings/Values")

type Scope = Scope.Scope
type Review = SettingsTypes.Review

local Pages = {}

--- Icons and colours of what follows from a change.
local KINDS: { [string]: { Icon: Icon.Name, Color: string } } = {
	danger = { Icon = "Warning", Color = "Danger" },
	gain = { Icon = "Plus", Color = "Success" },
	lose = { Icon = "Minus", Color = "Warning" },
	note = { Icon = "Info", Color = "Secondary" },
}

local AGAIN = "Something is in the way"

--- Which page of the settings has a path on it.
function Pages.PageOf(view: Values.View, path: string): string
	local family, id = Values.Split(path)
	if family == "Roles" then
		return `roles/{id}`
	elseif family == "Commands" then
		return `commands/{id}`
	end
	return Values.GroupOf(view, path)
end

--- One of the two places that changes can be saved for. Both cards are as high as the one with more text, which
--- heights is for.
local function targetCard(
	scope: Scope,
	parent: Instance,
	order: number,
	id: "place" | "all",
	title: string,
	text: State.Can<string>,
	heights: State.State<{ number }>
)
	local isChosen = State.computed(scope, { GameSettings.To }, function(to)
		return to == id
	end)
	local root: TextButton = New(scope, "TextButton", {
		Name = id,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = if id == "place" then UDim2.new() else UDim2.new(0.5, 4, 0, 0),
		Size = UDim2.new(0.5, -4, 0, 0),
		SelectionImageObject = Shape.selection(scope, "Control"),
		On = {
			Activated = function()
				GameSettings.SaveFor(id)
			end,
		},
		Parent = parent,
	})
	local interaction = Interaction.watch(scope, root)
	local fill = State.computed(scope, {
		isChosen,
		interaction.State,
		Theme.color("Selected"),
		Theme.color("Raised"),
		Theme.color("Hover"),
	}, function(chosen, state, selected, rest, hover): Color3
		return if chosen then selected elseif state == "rest" then rest else hover
	end)
	local line = State.computed(
		scope,
		{ isChosen, Theme.color("Accent"), Theme.color("Line") },
		function(chosen, accent, rest): Color3
			return if chosen then accent else rest
		end
	)
	local words: Frame
	words = New(scope, "Frame", {
		Name = "Words",
		AutomaticSize = Enum.AutomaticSize.Y,
		Changed = {
			AbsoluteSize = function()
				local all = table.clone(heights:get())
				all[order] = Measure.size(words).Y
				heights:set(all)
			end,
		},
		Position = UDim2.fromOffset(32, 0),
		Size = UDim2.new(1, -32, 0, 0),
	}, { Shape.column(scope, 0.5) })
	Blocks.Prose(scope, words, 1, title, { Color = "Text", Font = "SemiBold", Size = "Body" })
	Blocks.Prose(scope, words, 2, text, { Size = "Small" })
	New(scope, "Frame", {
		Name = "Face",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Motion.follow(scope, fill, Motion.Hover),
		BackgroundTransparency = 0,
		Parent = root,
	}, {
		Shape.corner(scope, "Control"),
		Shape.stroke(scope, Motion.follow(scope, line, Motion.Hover)),
		Shape.padding(scope, 3, 3),
		New(scope, "UISizeConstraint", {
			MinSize = State.computed(scope, { heights }, function(all)
				return Vector2.new(0, math.max(all[1] or 0, all[2] or 0) + 24)
			end),
		}),
		Checkbox(scope, { Checked = isChosen, Round = true }) :: Instance,
		words,
	})
end

--- A sentence with an icon, and the commands that it is about.
local function lineOf(scope: Scope, parent: Instance, order: number, line: SettingsTypes.Line)
	local kind = KINDS[line.Kind]
	local body: Frame = New(scope, "Frame", {
		Name = "Body",
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(26, 0),
		Size = UDim2.new(1, -26, 0, 0),
	}, { Shape.column(scope, 0.5) })
	Blocks.Prose(scope, body, 1, line.Text, { Color = "Text", Size = "Body" })
	if line.Names and #line.Names > 0 then
		local names = table.concat(line.Names, ", ")
		Blocks.Prose(
			scope,
			body,
			2,
			if line.More then `{names} and {line.More} more` else names,
			{ Size = "Small" }
		)
	end
	New(scope, "Frame", {
		Name = "Line",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Icon(scope, {
			Name = kind.Icon,
			Color = Theme.color(kind.Color),
			Props = { Position = UDim2.fromOffset(0, 2) },
		}) :: Instance,
		body,
	})
end

--- A value before or after, with that word in front.
local function valueLine(
	scope: Scope,
	parent: Instance,
	order: number,
	word: string,
	text: string,
	isNew: boolean
)
	local body: Frame = New(scope, "Frame", {
		Name = "Text",
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(56, 0),
		Size = UDim2.new(1, -56, 0, 0),
	})
	Blocks.Prose(scope, body, 1, text, {
		Color = if isNew then "Text" else "Secondary",
		Font = if isNew then "Medium" else "Regular",
		Size = "Body",
	})
	New(scope, "Frame", {
		Name = word,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Label(scope, {
			Text = word,
			Size = "Small",
			Color = "Secondary",
			Props = { Position = UDim2.fromOffset(0, 1) },
		}) :: Instance,
		body,
	})
end

type Entry = {
	Path: string,
	In: string,
	Old: SettingsTypes.Box?,
	New: SettingsTypes.Box?,
	Why: string?,
	Note: string?,
	When: string?,
}

local function changeCard(scope: Scope, view: Values.View, parent: Instance, order: number, change: Entry)
	local card = Pieces.Card(scope, parent, order)
	local isAsked = not change.Why
	local isFixed = view.Drafts[Values.KeyOf(change.Path, change.In)] ~= nil
	local head: Frame = New(scope, "Frame", {
		Name = "Head",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = card,
	})
	local title: Frame = New(scope, "Frame", {
		Name = "Title",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, -32, 0, 0),
		Parent = head,
	})
	Blocks.Prose(
		scope,
		title,
		1,
		Say.Path(view, change.Path),
		{ Color = "Text", Font = "SemiBold", Size = "Body" }
	)
	if isAsked then
		IconButton(scope, {
			Icon = "Close",
			IconSize = 12,
			Label = "Leave out",
			OnActivated = function()
				GameSettings.Undo(change.Path)
			end,
			Props = {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 8, 0, 11),
				Parent = head,
			},
		})
	end
	local reading = Values.Read(view, change.Path)
	local isExists = string.match(change.Path, "%.Exists$") ~= nil
	if isExists then
		Blocks.Prose(
			scope,
			card,
			2,
			if change.New and change.New.V == true
				then "This role is new."
				elseif change.New then "This role is deleted."
				else "What was saved about whether this role exists is removed.",
			{ Color = "Text", Size = "Body" }
		)
	else
		local old = if isFixed or not isAsked
			then (if change.Old then Say.Value(view, change.Path, change.Old.V) else "Nothing saved")
			else Say.Value(view, change.Path, reading.Now)
		local new
		if change.New then
			new = Say.Value(view, change.Path, change.New.V)
		else
			-- What counts once the level has nothing any more.
			local below = "What is below counts again"
			if change.In == view.Snapshot.Place.Id or change.In == "all" then
				below = `{Say.Value(view, change.Path, reading.Value)}, from {Say.Level(
					reading.Back or "config"
				)}`
			end
			new = if isAsked then below else "Removed"
		end
		if isAsked and not isFixed and change.In == "all" and new == old then
			new = `{new}, in all places`
		end
		valueLine(scope, card, 2, "Now", old, false)
		valueLine(scope, card, 3, "Then", new, true)
	end
	local notes: { string } = {}
	if isFixed or not isAsked then
		table.insert(notes, `{Say.Where(view, change.In)}.`)
	end
	for _, text in { change.Why or "", change.Note or "", change.When or "" } do
		if text ~= "" then
			table.insert(notes, text)
		end
	end
	if #notes > 0 then
		Blocks.Prose(scope, card, 4, table.concat(notes, " "), { Size = "Small" })
	end
end

--- Why the changes can't be saved, with a way to the setting that it is about.
local function problemCard(
	scope: Scope,
	view: Values.View,
	parent: Instance,
	order: number,
	path: string?,
	text: string
)
	local card = Pieces.Card(scope, parent, order)
	local line: SettingsTypes.Line = { Kind = "danger", Text = text }
	lineOf(scope, card, 1, line)
	if path then
		Button(scope, {
			Label = `Go to {Say.Path(view, path)}`,
			OnActivated = function()
				GameSettings.Show(Pages.PageOf(view, path), path)
			end,
			Props = { LayoutOrder = 2, Parent = card },
		})
	end
end

--- Somebody else saved something for a setting that is part of this.
local function conflictCard(
	scope: Scope,
	view: Values.View,
	parent: Instance,
	order: number,
	conflict: { Path: string, In: string, Cell: SettingsTypes.Cell? }
)
	local card = Pieces.Card(scope, parent, order)
	local cell = conflict.Cell
	Blocks.Prose(
		scope,
		card,
		1,
		Say.Path(view, conflict.Path),
		{ Color = "Text", Font = "SemiBold", Size = "Body" }
	)
	Blocks.Prose(
		scope,
		card,
		2,
		if cell
			then `{Say.Who(cell.By)} saved {Say.Value(view, conflict.Path, cell.V)} for this while you were changing it.`
			else "Somebody put this back while you were changing it.",
		{ Color = "Text", Size = "Body" }
	)
	New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = 3,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = card,
	}, {
		Shape.row(scope, 2, { Wraps = true }),
		Button(scope, {
			Label = "Take theirs",
			OnActivated = function()
				GameSettings.Undo(conflict.Path)
			end,
			Props = { LayoutOrder = 1 },
		}) :: Instance,
		Button(scope, {
			Label = "Keep mine",
			Variant = "ghost",
			OnActivated = function()
				GameSettings.KeepMine(conflict.Path)
			end,
			Props = { LayoutOrder = 2 },
		}) :: Instance,
	})
end

local function build(scope: Scope, view: Values.View, review: Review, column: Instance)
	if #review.Problems > 0 then
		local section = Blocks.Section(scope, column, 2, AGAIN)
		for index, problem in review.Problems do
			problemCard(scope, view, section, index, problem.Path, problem.Text)
		end
	end
	if #review.Conflicts > 0 then
		local section = Blocks.Section(scope, column, 3, "Changed by somebody else")
		for index, conflict in review.Conflicts do
			conflictCard(scope, view, section, index, conflict)
		end
	end
	if #review.Keeps > 0 then
		local section = Blocks.Section(scope, column, 5, "Places with values of their own")
		for index, keep in review.Keeps do
			local names: { string } = {}
			for number, path in keep.Paths do
				names[number] = Say.Path(view, path)
			end
			TickRow(scope, {
				Name = keep.Place,
				Title = `Use the new ones in {Say.Where(view, keep.Place)} too`,
				Detail = `It keeps its own for: {table.concat(names, ", ")}`,
				Checked = State.computed(scope, { GameSettings.Others }, function(others)
					return others[keep.Place] == true
				end),
				OnActivated = function()
					GameSettings.ToggleOther(keep.Place)
				end,
				Order = index,
				Parent = section,
			})
		end
	end
	if #review.Lines > 0 then
		local section = Blocks.Section(scope, column, 6, "What this does")
		local card = Pieces.Card(scope, section, 1)
		for index, line in review.Lines do
			lineOf(scope, card, index, line)
		end
	end
	local free: { Entry }, fixed: { Entry } = {}, {}
	for _, change in review.Changes do
		local isFixed = view.Drafts[Values.KeyOf(change.Path, change.In)] ~= nil
		table.insert(if isFixed then fixed else free, change)
	end
	for index, group in { { Title = "Changes", List = free }, { Title = "Put back", List = fixed } } do
		if #group.List > 0 then
			local section = Blocks.Section(scope, column, 6 + index, group.Title)
			for number, change in group.List do
				changeCard(scope, view, section, number, change)
			end
		end
	end
	if #review.Changes == 0 and #review.Problems == 0 and #review.Conflicts == 0 then
		local section = Blocks.Section(scope, column, 7)
		Blocks.Note(
			scope,
			section,
			1,
			"Info",
			if GameSettings.To:get() == "place"
				then "This place has all of this already. Choose all places to have it everywhere."
				else "This is all saved like that already, so there is nothing to do."
		)
	end
end

function Pages.Build(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	back: () -> ()
)
	local column = Blocks.Page(scope, context, parent, "Review and save", { Back = back, IsSub = true })
	Blocks.Notes(scope, column, 1)

	local target = Blocks.Section(scope, column, 4, "Save for")
	local cards: Frame = New(scope, "Frame", {
		Name = "Targets",
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = target,
	})
	local heights: State.State<{ number }> = State.value({})
	local place = Say.ThisPlace(view:get()) or "this one"
	targetCard(scope, cards, 1, "place", "This place", `Only {place}, in all of its servers.`, heights)
	targetCard(scope, cards, 2, "all", "All places", "Every place of this experience.", heights)

	--- Whether there is a change that goes where one chooses. What is put back has its own level.
	local function follow()
		if GameSettings.Page:get() ~= "review" then
			return
		end
		local hasFree = false
		for _, draft in view:get().Drafts do
			hasFree = hasFree or draft.In == nil
		end
		target.Visible = hasFree
	end
	scope:Add(view:observe(follow))

	local own = scope:Child()
	local shown: Review? = nil
	local function show()
		-- It stays as it is while the page leaves after saving.
		if GameSettings.Page:get() ~= "review" then
			return
		end
		local review, problem = GameSettings.Review:get(), GameSettings.ReviewProblem:get()
		own:Clear()
		shown = review
		if problem then
			EmptyState(own, {
				Icon = "Warning",
				Title = "Couldn't work out what this does",
				Text = problem,
				Action = { Label = "Try again", OnActivated = GameSettings.AskAgain },
				Props = { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 220), Parent = column },
			})
		elseif review then
			build(own, view:get(), review, column)
		else
			EmptyState(own, {
				Loading = true,
				Title = "Working out what this does",
				Props = { LayoutOrder = 5, Size = UDim2.new(1, 0, 0, 160), Parent = column },
			})
		end
	end
	show()
	scope:Add(GameSettings.Review:onChange(show))
	scope:Add(GameSettings.ReviewProblem:onChange(show))
	scope:Add(GameSettings.Names:onChange(function()
		if shown then
			show()
		end
	end))
	-- Dimmed while it is saved, when nothing in it can be pressed either.
	scope:Add(GameSettings.Progress:observe(function(progress)
		column.Interactable = progress.Kind ~= "saving"
	end))
	Blocks.End(scope, column)
end

return Pages
