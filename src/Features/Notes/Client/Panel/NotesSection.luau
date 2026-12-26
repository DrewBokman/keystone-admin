--!strict
--[[
	The private notes of staff about somebody, in the details of a player, a ban and a report: reading, writing, pinning
	and removing them.

	It isn't there for people whom the player may not have notes about, and it doesn't say that there is anything to miss.
]]

local Actions = require("@Client/Apps/Panel/Actions")
local Context = require("@Client/Apps/Panel/Context")
local Each = require("@Client/Core/Each")
local Icon = require("@Client/Components/Icon")
local IconButton = require("@Client/Components/IconButton")
local Label = require("@Client/Components/Label")
local Measure = require("@Client/Core/Measure")
local New = require("@Client/Core/New")
local Notes = require("@Features/Notes/Client/Stores/Notes")
local Parts = require("@Client/Apps/Panel/Parts")
local Runner = require("@Client/Stores/Runner")
local Scope = require("@Client/Core/Scope")
local Session = require("@Client/Stores/Session")
local Shape = require("@Client/Components/Shape")
local State = require("@Client/Core/State")
local TextField = require("@Client/Components/TextField")
local Theme = require("@Client/Theme")
local Words = require("@Client/Apps/Panel/Words")

type Scope = Scope.Scope
type Note = Notes.Note

return function(scope: Scope, context: Context.Context, userId: number, parent: Instance, order: number)
	local query = Notes.About
	local isWanted = State.computed(scope, { context.Open, Session.Catalog }, function(isOpen, catalog)
		return isOpen and catalog.Queries.notes == true
	end)
	scope:Add(isWanted:observe(function(wanted)
		if wanted then
			Notes.Load(userId)
		end
	end))

	--- The last answer, if it is about this person.
	local about = State.computed(scope, { query.Data, Session.Catalog }, function(data, catalog)
		return if data and data.UserId == userId and catalog.Queries.notes == true then data else nil
	end)
	local list = State.computed(scope, { about }, function(data): { Note }
		return if data then data.Notes else {}
	end)
	local section = Parts.Section(scope, parent, order, "Notes from staff", {
		Visible = State.computed(scope, { about }, function(data)
			return data ~= nil and not data.IsClosed
		end),
	})

	--- Runs one of the commands about notes with whom they are about, and shows what there is then.
	local isBusy = State.value(false)
	local function run(name: string, value: string, from: GuiObject, onDone: (() -> ())?)
		local command = Session.FindCommand(name)
		if not command or isBusy:get() then
			return
		end
		isBusy:set(true)
		local at = Measure.center(from)
		task.spawn(function()
			local results = Runner.Run(Actions.Compose(command, { tostring(userId), value }), at)
			isBusy:set(false)
			local last = if results then results[#results] else nil
			if last and last.Ok and onDone then
				onDone()
			end
			if not scope:IsDestroyed() then
				Notes.Load(userId)
			end
		end)
	end

	Label(scope, {
		Text = State.computed(scope, { about }, function(data)
			return if data and data.Problem
				then data.Problem
				else "Seen in every server, by staff above them. Never by them."
		end),
		Size = "Small",
		Color = "Secondary",
		Wrapped = true,
		Props = { Name = "About", LayoutOrder = 0, Parent = section },
	})

	Each(scope, list, function(note: Note)
		return note.Number
	end, function(entry)
		local own = entry.Scope
		local item = entry.Item
		local isPinned = State.computed(own, { item }, function(note: Note)
			return note.Pinned
		end)
		local canChange = item:get().CanChange
		local tools: Frame = New(own, "Frame", {
			Name = "Tools",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.XY,
			Visible = canChange,
		}, { Shape.row(own, 0) })
		if canChange then
			-- An icon can't change, so there is one for each.
			for _, pinned in { false, true } do
				local button: TextButton
				button = IconButton(own, {
					Icon = if pinned then "Pinned" else "Pin",
					Label = if pinned then "Unpin" else "Pin",
					Color = if pinned then "Accent" else nil,
					LitColor = if pinned then "Accent" else nil,
					OnActivated = function()
						run(if pinned then "unpinnote" else "pinnote", tostring(item:get().Number), button)
					end,
					Props = {
						LayoutOrder = 1,
						Visible = State.computed(own, { isPinned }, function(current)
							return current == pinned
						end),
						Parent = tools,
					},
				}) :: TextButton
			end
			local remove: TextButton
			remove = IconButton(own, {
				Icon = "Trash",
				Label = "Remove",
				LitColor = "Danger",
				OnActivated = function()
					run("unnote", tostring(item:get().Number), remove)
				end,
				Props = { LayoutOrder = 2, Parent = tools },
			}) :: TextButton
		end
		New(own, "Frame", {
			Name = "Note",
			LayoutOrder = State.computed(own, { entry.Index }, function(index)
				return index
			end),
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			BackgroundColor3 = Theme.color("Raised"),
			BackgroundTransparency = 0,
			Parent = section,
		}, {
			Shape.corner(own, "Control"),
			Shape.padding(own, 1.5, if canChange then 1 else 3, 1.5, 3),
			Shape.row(own, 2),
			New(own, "Frame", { Name = "Words", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
				Shape.fill(own),
				Shape.padding(own, 1, 0),
				Shape.column(own, 0.5),
				Label(own, {
					Text = State.computed(own, { item }, function(note: Note)
						return note.Text
					end),
					Wrapped = true,
					Props = { Name = "Text", LayoutOrder = 1 },
				}) :: Instance,
				Label(own, {
					Text = State.computed(own, { item, context.Now }, function(note: Note, now)
						return `{if note.Pinned then "Shown when they join. " else ""}By {note.ByName}, {string.lower(
							Words.ago(note.At, now)
						)}`
					end),
					Size = "Small",
					Color = "Secondary",
					Wrapped = true,
					Props = { Name = "From", LayoutOrder = 2 },
				}) :: Instance,
			}),
			-- Who can't take it off sees that it is pinned as well.
			New(own, "Frame", {
				Name = "Mark",
				LayoutOrder = 3,
				Size = UDim2.fromOffset(16, 16),
				Visible = State.computed(own, { isPinned }, function(current): boolean
					return current and not canChange
				end),
			}, { Icon(own, { Name = "Pinned", Color = Theme.color("Accent") }) :: Instance }),
			tools,
		})
		return nil
	end)

	local text = Notes.Draft(userId)
	local save: TextButton
	local function submit()
		local typed = string.match(text:get(), "^%s*(.-)%s*$") :: string
		if typed ~= "" then
			run("note", typed, save, function()
				text:set("")
			end)
		end
	end
	save = IconButton(scope, { Icon = "Plus", Label = "Save note", OnActivated = submit }) :: TextButton
	TextField(scope, {
		Text = text,
		Placeholder = "Write a note for your team",
		MaxLength = Notes.MAX_LENGTH,
		End = save,
		OnSubmit = submit,
		Props = {
			LayoutOrder = 1000,
			Visible = State.computed(scope, { Session.Catalog }, function(): boolean
				return Session.CanUse("note")
			end),
			Parent = section,
		},
	})
end
