--!strict
--- What is saved in the game, and what was changed when and by whom. Everything here can be taken back.

local Client = script.Parent.Parent.Parent.Parent
local Blocks = require(script.Parent.Blocks)
local Button = require(Client.Components.Button)
local Context = require(script.Parent.Parent.Context)
local EmptyState = require(Client.Components.EmptyState)
local GameSettings = require(Client.Stores.GameSettings)
local Pieces = require(script.Parent.Parent.AntiCheat.Pieces)
local Say = require(script.Parent.Say)
local Scope = require(Client.Core.Scope)
local SettingsTypes = require(Client.Parent.Shared.SettingsTypes)
local State = require(Client.Core.State)
local Values = require(Client.Stores.GameSettings.Values)
local Words = require(script.Parent.Parent.Words)

type Scope = Scope.Scope
type Entry = { Path: string, In: SettingsTypes.Where }

--- Changes that are shown at once, and values of each before the rest is counted.
local MAX_SHOWN = 20
local MAX_ITEMS = 6

--- Everything that is saved at one level.
local function listSaved(view: Values.View, where: "all" | "place"): { Entry }
	local id = if where == "all" then "all" else view.Snapshot.Place.Id
	local list: { Entry } = {}
	for path, value in view.Snapshot.Values do
		if if where == "all" then value.All else value.Place then
			table.insert(list, { Path = path, In = id })
		end
	end
	for _, role in view.Snapshot.Roles do
		if (if where == "all" then role.Seen.All else role.Seen.Place) > 0 then
			table.insert(list, { Path = `Roles.{role.Id}.Exists`, In = id })
		end
	end
	return list
end

local function count(amount: number): string
	return if amount == 1 then "1 setting" else `{amount} settings`
end

--- A line that says how much is saved somewhere, with a button that takes it all back.
local function savedCard(
	scope: Scope,
	parent: Instance,
	order: number,
	text: string,
	label: string,
	run: () -> ()
)
	local card = Pieces.Card(scope, parent, order)
	Blocks.Prose(scope, card, 1, text, { Color = "Text", Size = "Body" })
	local view = GameSettings.View:get()
	Button(scope, {
		Label = label,
		Disabled = view == nil or not GameSettings.CanPutBack(view),
		OnActivated = run,
		Props = { LayoutOrder = 2, Parent = card },
	})
end

--- Whether something was saved for the same settings after a change.
local function isOutdated(view: Values.View, past: SettingsTypes.Past): boolean
	for _, item in past.Items do
		local seen = Values.SeenOf(view, item.Path)
		local latest = if item.In == "all"
			then seen.All
			elseif item.In == view.Snapshot.Place.Id then seen.Place
			else 0
		if latest > past.Rev then
			return true
		end
	end
	return false
end

local function pastCard(
	scope: Scope,
	view: Values.View,
	parent: Instance,
	order: number,
	past: SettingsTypes.Past,
	now: number
)
	local card = Pieces.Card(scope, parent, order)
	local levels: { [string]: boolean } = {}
	local canUndo, isForeign, isLong = false, true, false
	for _, item in past.Items do
		levels[Say.Where(view, item.In)] = true
		if item.In == "all" or item.In == view.Snapshot.Place.Id then
			isForeign = false
			canUndo = canUndo or not item.IsLong
			isLong = isLong or item.IsLong == true
		end
	end
	local names: { string } = {}
	for name in levels do
		table.insert(names, name)
	end
	table.sort(names)
	Blocks.Prose(
		scope,
		card,
		1,
		`{Say.Who(past.By)}, {string.lower(Words.ago(past.At, now))}`,
		{ Color = "Text", Font = "SemiBold", Size = "Body" }
	)
	Blocks.Prose(scope, card, 2, table.concat(names, ", "), { Size = "Small" })
	for index, item in past.Items do
		if index > MAX_ITEMS then
			Blocks.Prose(scope, card, 3 + index, `And {#past.Items - MAX_ITEMS} more`, { Size = "Small" })
			break
		end
		local text = string.gsub(Say.Path(view, item.Path), ": ", ", ")
		if item.IsLong then
			text ..= ": too long to keep, so it can't be undone"
		elseif string.match(item.Path, "%.Exists$") then
			text ..= if item.New == nil
				then ": put back"
				elseif item.New.V == true then ": new"
				else ": deleted"
		else
			local old = if item.Old then Say.Value(view, item.Path, item.Old.V) else nil
			local new = if item.New then Say.Value(view, item.Path, item.New.V) else "put back"
			text ..= if old then `: {new}, before {old}` else `: {new}`
		end
		Blocks.Prose(scope, card, 3 + index, text, { Color = "Text", Size = "Small" })
	end
	if isForeign then
		Blocks.Prose(
			scope,
			card,
			20,
			`Saved in {names[1] or "another place"}. Undo it there.`,
			{ Size = "Small" }
		)
	elseif canUndo then
		if isOutdated(view, past) then
			Blocks.Prose(
				scope,
				card,
				20,
				"Changed again since. Putting it back also undoes that.",
				{ Size = "Small" }
			)
		end
		Button(scope, {
			Label = if order == 1 then "Undo" else "Put back as it was before",
			-- What was there before is a value again, which a safe start doesn't take.
			Disabled = not GameSettings.CanChange(view),
			OnActivated = function()
				GameSettings.Revert(past)
				GameSettings.OpenReview()
			end,
			Props = { LayoutOrder = 21, Parent = card },
		})
	end
end

return function(
	scope: Scope,
	context: Context.Context,
	parent: Frame,
	view: State.State<Values.View>,
	back: () -> ()
)
	local column = Blocks.Page(scope, context, parent, "History", { Back = back })
	local own = scope:Child()
	local shown: string? = nil

	local function show()
		local current = view:get()
		own:Clear()
		Blocks.Notes(own, column, 1)
		local saved = Blocks.Section(own, column, 2, "Saved in the game")
		Blocks.Prose(
			own,
			saved,
			0,
			"What is saved here wins over Config.luau. All of this is shown to you before it happens.",
			{
				Size = "Small",
			}
		)
		local order, name = 0, Say.ThisPlace(current)
		for _, where in { "place", "all" } :: { "place" | "all" } do
			local list = listSaved(current, where)
			if #list > 0 then
				order += 1
				savedCard(
					own,
					saved,
					order,
					if where == "place"
						then `{count(#list)} saved for this place{if name then `, {name}` else ""}.`
						else `{count(#list)} saved for all places.`,
					if #list == 1 then "Put it back" else `Put back all {#list}`,
					function()
						GameSettings.PutBackAll(list)
						GameSettings.OpenReview()
					end
				)
			end
		end
		if order == 0 then
			Blocks.Note(own, saved, 1, "Info", "Nothing. Everything is the way Config.luau has it.")
		end
		local others: { string } = {}
		for where in current.Snapshot.Others do
			table.insert(others, where)
		end
		table.sort(others)
		if #others > 0 then
			local names: { string } = {}
			for index, where in others do
				names[index] =
					`{Say.Where(current, where)} has {count(current.Snapshot.Others[where])} of its own.`
			end
			Blocks.Note(
				own,
				saved,
				50,
				"Server",
				`{table.concat(names, " ")} They count there before those for all places, and are changed from there.`
			)
		end
		if #current.Snapshot.Unused > 0 then
			local unused = Blocks.Section(own, column, 3, "Saved, but not used")
			for index, entry in current.Snapshot.Unused do
				savedCard(
					own,
					unused,
					index,
					`{entry.Path}: {entry.Text} {Say.Where(current, entry.In)}.`,
					"Remove",
					function()
						GameSettings.PutBackAll({ { Path = entry.Path, In = entry.In } })
						GameSettings.OpenReview()
					end
				)
			end
		end
		local changes = Blocks.Section(own, column, 4, "Changes")
		if #current.Snapshot.Past == 0 then
			EmptyState(own, {
				Icon = "Clock",
				Title = "Nothing was changed yet",
				Text = "Every change that is saved here is listed, with a button that undoes it.",
				Props = { Size = UDim2.new(1, 0, 0, 160), Parent = changes },
			})
		end
		local now = context.Now:get()
		for index, past in current.Snapshot.Past do
			if index > MAX_SHOWN then
				break
			end
			pastCard(own, current, changes, index, past, now)
		end
	end
	--- What it goes by doesn't change with drafts.
	scope:Add(State.computed(scope, { view, GameSettings.Names }, function(current: Values.View, names)
		return { Stamp = current.Snapshot, Names = names }
	end):observe(function(current)
		local key = `{tostring(current.Stamp)} {tostring(current.Names)}`
		if key ~= shown and GameSettings.Page:get() == "history" then
			shown = key
			show()
		end
	end))
	Blocks.End(scope, column)
end
