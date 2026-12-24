--!strict
--- Everything about the script in the editor besides its code: name, description, where it runs, its limits.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Choices = require(Client.Components.Choices)
local Code = require(Client.Stores.Code)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local Label = require(Client.Components.Label)
local LimitsForm = require(script.Parent.LimitsForm)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Parser = require(Client.Parent.Shared.Parser)
local Parts = require(script.Parent.Parent.Parts)
local Scope = require(Client.Core.Scope)
local Scroller = require(Client.Components.Scroller)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Words = require(script.Parent.Parent.Words)

type Limits = CodeLimits.Limits

local function trim(text: string): string
	return string.match(text, "^%s*(.-)%s*$") :: string
end

--- A field with a button that is there while its text differs from what is saved.
local function field(
	scope: Scope.Scope,
	parent: Instance,
	order: number,
	options: {
		Saved: string,
		Placeholder: string,
		MaxLength: number,
		Label: string,
		Send: (text: string, from: Vector2) -> (),
	}
)
	local text = State.value(options.Saved)
	local button: TextButton
	local function submit()
		if trim(text:get()) ~= options.Saved then
			task.spawn(options.Send, trim(text:get()), Measure.center(button))
		end
	end
	button = Button(scope, {
		Label = options.Label,
		OnActivated = submit,
		Props = {
			LayoutOrder = 2,
			Visible = State.computed(scope, { text }, function(typed)
				return trim(typed) ~= options.Saved
			end),
		},
	}) :: TextButton
	New(scope, "Frame", {
		Name = options.Label,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, {
		Shape.row(scope, 2),
		New(scope, "Frame", {
			Name = "Field",
			LayoutOrder = 1,
			Size = State.computed(scope, { Theme.Control }, function(height)
				return UDim2.fromOffset(0, height)
			end),
		}, {
			Shape.fill(scope),
			TextField(scope, {
				Text = text,
				Placeholder = options.Placeholder,
				MaxLength = options.MaxLength,
				OnSubmit = submit,
				Props = { Size = UDim2.fromScale(1, 1) },
			}).Root,
		}),
		button,
	})
end

local function buttonRow(scope: Scope.Scope, parent: Instance, order: number, children: { Instance }): Frame
	table.insert(children, Shape.row(scope, 2, { Wraps = true }))
	return New(scope, "Frame", {
		Name = "Buttons",
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = parent,
	}, children)
end

--- Saving that doesn't outlast the server has to be known before someone relies on it.
local function persistenceNote(scope: Scope.Scope, parent: Instance, order: number)
	local overview = Code.Overview.Data:get()
	if overview and not overview.IsPersistent then
		Parts.Note(
			scope,
			parent,
			order,
			"Warning",
			"This server has no DataStores, so saved scripts and limits are gone when it ends."
		)
	end
end

--- What only a saved script has. Built again whenever that changes. SaveAs asks for a name for the code
--- in the editor.
local function savedParts(scope: Scope.Scope, column: Instance, entry: Code.Script, saveAs: () -> ())
	local quoted = Parser.Quote(entry.Name)
	local overview = Code.Overview.Data:get()
	local mayWrite = overview ~= nil and overview.Write

	local main = Parts.Section(scope, column, 1, "Name and description")
	if mayWrite then
		field(scope, main, 1, {
			Saved = entry.Name,
			Placeholder = "Name",
			MaxLength = CodeLimits.MAX_NAME,
			Label = "Rename",
			Send = function(text, from)
				if text ~= "" and Code.Do(`renamescript {quoted} {Parser.Quote(text)}`, from) then
					Code.Renamed(entry.Name, text)
				end
			end,
		})
		field(scope, main, 2, {
			Saved = entry.Description,
			Placeholder = "What it does",
			MaxLength = CodeLimits.MAX_DESCRIPTION,
			Label = "Describe",
			Send = function(text, from)
				Code.Change(
					if text == ""
						then `describescript {quoted}`
						else `describescript {quoted} {Parser.Quote(text)}`,
					from
				)
			end,
		})
	else
		Parts.Fact(scope, main, 1, "Name", entry.Name)
		Parts.Fact(scope, main, 2, "What it does", if entry.Description == "" then "-" else entry.Description)
	end

	local where = Parts.Section(scope, column, 2, "Runs on")
	if mayWrite then
		Choices(scope, {
			Items = {
				{ Id = "server", Label = "The server" },
				{ Id = "client", Label = "The device of who runs it" },
			} :: { Choices.Item },
			Selected = State.value(entry.Where :: string),
			OnSelected = function(id, from)
				if id ~= entry.Where then
					task.spawn(Code.Change, `placescript {quoted} {id}`, from)
				end
			end,
			Props = { LayoutOrder = 1, Parent = where },
		})
	else
		Label(scope, {
			Text = if entry.Where == "server" then "The server" else "The device of who runs it",
			Props = { LayoutOrder = 1, Parent = where },
		})
	end

	local facts = Parts.Section(scope, column, 4, "About")
	persistenceNote(scope, facts, 0)
	Parts.Fact(scope, facts, 1, "Saved by", entry.ByName)
	Parts.Fact(scope, facts, 2, "Saved", Words.exact(entry.At))
	Parts.Fact(scope, facts, 3, "Length", Words.count(entry.Length, "character"))
	Parts.Fact(scope, facts, 4, "Revision, for runscript", string.format("%d", entry.Revision))
	if mayWrite then
		local copy: TextButton
		copy = Button(scope, {
			Label = "Duplicate",
			OnActivated = function()
				local from = Measure.center(copy)
				task.spawn(Code.Change, `copyscript {quoted} {Parser.Quote(Code.FreeName(entry.Name))}`, from)
			end,
			Props = { LayoutOrder = 1 },
		}) :: TextButton
		local save = Button(scope, {
			Label = "Save as",
			OnActivated = saveAs,
			Props = { LayoutOrder = 2 },
		}) :: TextButton
		local delete: TextButton
		delete = Button(scope, {
			Label = "Delete",
			Variant = "danger",
			OnActivated = function()
				local from = Measure.center(delete)
				task.spawn(function()
					local question = {
						Title = `Delete {entry.Name}?`,
						Text = "It is gone for everyone, on every server. This can't be undone.",
						ConfirmLabel = "Delete",
					}
					if Code.Do(`delscript {quoted}`, from, question) then
						Code.Deleted(entry.Name)
					end
				end)
			end,
			Props = { LayoutOrder = 3 },
		}) :: TextButton
		buttonRow(scope, facts, 5, { copy, save, delete })
	end
end

--- The limits of the next run, and keeping them with the script.
local function limitsPart(scope: Scope.Scope, column: Instance, entry: Code.Script?)
	local overview = Code.Overview.Data:get()
	if not overview then
		return
	end
	local section = Parts.Section(scope, column, 3, "Limits")
	Label(scope, {
		Text = "What the next run from the editor may use before it is stopped.",
		Color = "Secondary",
		Wrapped = true,
		Props = { LayoutOrder = 1, Parent = section },
	})
	local isWrong = State.value(false)
	LimitsForm(scope, {
		Limits = State.computed(scope, { Code.Limits, Code.Overview.Data }, function(limits, data): Limits
			return CodeLimits.Clamp(limits or data.Defaults, data.Maximum)
		end),
		Maximum = State.computed(scope, { Code.Overview.Data }, function(data): Limits
			return data.Maximum
		end),
		OnChanged = function(limits)
			Code.Limits:set(limits)
		end,
		Wrong = isWrong,
		Parent = section,
		Order = 2,
	})
	local saved = if entry and entry.Limits then CodeLimits.Format(entry.Limits) else ""
	local current = State.computed(scope, { Code.Limits }, function(limits: Limits?)
		return if limits then CodeLimits.Format(limits) else ""
	end)
	local keep: TextButton? = nil
	if entry and overview.Write then
		keep = Button(scope, {
			Label = "Save with the script",
			Variant = "primary",
			Disabled = isWrong,
			OnActivated = function()
				local from = Measure.center(keep :: TextButton)
				task.spawn(Code.Change, `limitscript {Parser.Quote(entry.Name)} {current:get()}`, from)
			end,
			Props = {
				LayoutOrder = 1,
				Visible = State.computed(scope, { current }, function(text)
					return text ~= saved
				end),
			},
		}) :: TextButton
	end
	buttonRow(scope, section, 3, {
		Button(scope, {
			Label = "Use the defaults",
			OnActivated = function()
				Code.Limits:set(nil)
			end,
			Props = {
				LayoutOrder = 2,
				Visible = State.computed(scope, { current }, function(text)
					return text ~= ""
				end),
			},
		}) :: Instance,
		keep :: any,
	})
end

--- What the editor does by itself, with a pill for each that is lit while it is on.
local function editorPart(scope: Scope.Scope, column: Instance)
	local section = Parts.Section(scope, column, 5, "Editor")
	Label(scope, {
		Text = "What the editor does by itself, until you leave.",
		Color = "Secondary",
		Wrapped = true,
		Props = { LayoutOrder = 1, Parent = section },
	})
	Choices(scope, {
		Items = {
			{ Id = "SuggestWhileTyping", Label = "Suggest while typing" },
			{ Id = "InlineSuggestions", Label = "Suggest after the caret" },
			{ Id = "AutoEnd", Label = "Add end" },
			{ Id = "AutoCloseBrackets", Label = "Close brackets" },
			{ Id = "AutoCloseQuotes", Label = "Close quotes" },
			{ Id = "IndentGuides", Label = "Indent guides" },
		} :: { Choices.Item },
		Several = State.computed(scope, { Code.Editing }, function(editing): { string }
			local chosen = {}
			for name, isOn in editing do
				if isOn then
					table.insert(chosen, name)
				end
			end
			return chosen
		end),
		OnSelected = function(id)
			local changed = table.clone(Code.Editing:get())
			changed[id] = not changed[id]
			Code.Editing:set(changed)
		end,
		Props = { LayoutOrder = 2, Parent = section },
	})
end

return function(scope: Scope.Scope, parent: Frame, saveAs: () -> ())
	local column = Scroller(scope, { Gap = 5, Props = { Parent = parent } })
	--- Only when something that is shown here has changed, so that nobody loses what they are typing.
	local key = State.computed(
		scope,
		{ Code.Scripts.Data, Code.Overview.Data, Code.Name },
		function(_, overview, name)
			local entry = if name ~= "" then Code.Find(name) else nil
			local mayWrite = overview ~= nil and overview.Write
			return if entry
				then `{entry.Name} {entry.Revision} {entry.At} {entry.Description} {entry.Where} `
					.. `{if entry.Limits then CodeLimits.Format(entry.Limits) else ""} {mayWrite}`
				else `{overview ~= nil}`
		end
	)
	local contents = scope:Child()
	scope:Add(key:observe(function()
		contents:Clear()
		local name = Code.Name:get()
		local entry = if name ~= "" then Code.Find(name) else nil
		if entry then
			savedParts(contents, column, entry, saveAs)
		else
			local section = Parts.Section(contents, column, 1)
			Parts.Note(
				contents,
				section,
				1,
				"Info",
				"Once this code is saved it can have a description, and others who may run code see it."
			)
			persistenceNote(contents, section, 2)
		end
		limitsPart(contents, column, entry)
	end))
	editorPart(scope, column)
end
