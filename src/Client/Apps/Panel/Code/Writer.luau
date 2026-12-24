--!strict
--- Writing code: where it runs, the editor with what is wrong in it, and the output below.

local Client = script.Parent.Parent.Parent.Parent
local Button = require(Client.Components.Button)
local Choices = require(Client.Components.Choices)
local Code = require(Client.Stores.Code)
local CodeEditor = require(Client.Parent.Shared.CodeEditor)
local CodeLimits = require(Client.Parent.Shared.CodeLimits)
local Context = require(script.Parent.Parent.Context)
local Device = require(Client.Core.Device)
local IconButton = require(Client.Components.IconButton)
local Interaction = require(Client.Components.Interaction)
local Kit = require(script.Parent.Kit)
local Label = require(Client.Components.Label)
local Measure = require(Client.Core.Measure)
local New = require(Client.Core.New)
local Output = require(script.Parent.Output)
local PlayerPicker = require(script.Parent.Players)
local Reveal = require(Client.Components.Reveal)
local Scope = require(Client.Core.Scope)
local Session = require(Client.Stores.Session)
local Shape = require(Client.Components.Shape)
local State = require(Client.Core.State)
local TextField = require(Client.Components.TextField)
local Theme = require(Client.Theme)
local Words = require(script.Parent.Parent.Words)

type Diagnostic = {
	Severity: "Error" | "Warning" | "Info",
	Message: string,
	Line: number,
	Column: number,
	FromCompiler: boolean?,
}

--- Seconds without another key press before the code is looked at: here, and by the server.
local LINT_DELAY = 0.2
local CHECK_DELAY = 0.8
--- Space at the sides. The editor has its own background, so it can be wider than text.
local SIDE = 3
--- Part of the view that the output takes, and its smallest height in pixels.
local OUTPUT_PART = 0.28
local OUTPUT_LEAST = 120
--- In a view this low, such as that of a phone held sideways, there is room for the code or for the
--- output, but not for both.
local LOW_VIEW = 320

--- Finds what is wrong in the code while it is written.
local function watchProblems(scope: Scope.Scope): State.State<{ Diagnostic }>
	local assistant = Code.Assistant()
	local linted = State.value({} :: { Diagnostic })
	local compiled = State.value(nil :: Diagnostic?)
	local waiting = scope:Child()
	scope:Add(Code.Text:observe(function(source)
		waiting:Clear()
		compiled:set(nil)
		waiting:Delay(LINT_DELAY, function()
			linted:set((assistant:Lint(source)))
		end)
		waiting:Delay(CHECK_DELAY, function()
			-- Asking yields, and by then this wait may be over.
			task.spawn(function()
				local found = assistant:CheckSyntax(source, "Code page")
				if not scope:IsDestroyed() and Code.Text:get() == source then
					compiled:set(found)
				end
			end)
		end)
	end))
	return State.computed(scope, { linted, compiled }, function(found, mistake)
		if not mistake then
			return found
		end
		local all = { mistake }
		for _, entry in found do
			if entry.Severity ~= "Error" then
				table.insert(all, entry)
			end
		end
		return all
	end)
end

--- The first error, or else the first warning.
local function worst(problems: { Diagnostic }): Diagnostic?
	local found: Diagnostic? = nil
	for _, problem in problems do
		if problem.Severity == "Error" then
			return problem
		elseif not found and problem.Severity == "Warning" then
			found = problem
		end
	end
	return found
end

--- Characters that code can have. The server says that, and refuses more.
local function maxLength(): number
	return Session.Catalog:get().Interface.MaxCodeLength or math.huge
end

local function isTooLong(length: number): boolean
	return length > maxLength()
end

--- What limits are called in one or two words.
local function nameOf(limits: CodeLimits.Limits?): string
	local current, maximum = Code.GetLimits(limits)
	if not current or not maximum then
		return "Limits"
	end
	local preset = CodeLimits.PresetOf(current, maximum)
	return `Limits: {if preset then preset.Label else "your own"}`
end

return function(scope: Scope.Scope, context: Context.Context, parent: Frame, naming: State.State<boolean>)
	--- Room is short while someone types on a screen, so only what is needed for that stays.
	local isTyping = State.computed(scope, { Device.KeyboardHeight }, function(keyboard)
		return keyboard > 0
	end)
	local room = State.value(Measure.size(parent).Y)
	scope:Connect(parent:GetPropertyChangedSignal("AbsoluteSize"), function()
		room:set(Measure.size(parent).Y)
	end)
	local hasOutput = State.computed(scope, { Code.Status, isTyping }, function(status, typing)
		return status ~= "" and not typing
	end)
	local hasCode = State.computed(scope, { hasOutput, room }, function(output, height)
		return not output or height >= LOW_VIEW
	end)
	local hasTop = State.computed(scope, { context.Top }, function(top)
		return top > 0
	end)
	local column: Frame = New(scope, "Frame", {
		Name = "Writer",
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	}, { Shape.column(scope, 0), Shape.padding(scope, 0, SIDE) })

	-- Where it runs, and the button for that.
	local places = State.computed(scope, { Code.Overview.Data }, function(overview): { Choices.Item }
		local result = {}
		if not overview or overview.Server then
			table.insert(result, { Id = "server", Label = "Server" })
		end
		if not overview or overview.Clients then
			table.insert(result, { Id = "me", Label = "My device" })
			table.insert(result, { Id = "players", Label = "Players" })
		end
		return result
	end)
	scope:Add(places:observe(function(items)
		for _, item in items do
			if item.Id == Code.Where:get() then
				return
			end
		end
		if items[1] then
			Code.Where:set(items[1].Id)
		end
	end))
	local isActive = State.computed(scope, { Code.Active }, function(active)
		return #active > 0
	end)
	local function runButton(own: Scope.Scope, stops: boolean): Instance
		local button: TextButton
		button = Button(own, {
			Label = if stops
				then "Stop"
				else State.computed(own, { Code.Starting }, function(starting)
					return if starting then "Starting" else "Run"
				end),
			Icon = if stops then "Stop" else "Play",
			Variant = if stops then "danger" else "primary",
			Disabled = if stops
				then false
				else State.computed(own, { Code.Starting, Code.Text }, function(starting, text)
					return starting or string.match(text, "^%s*$") ~= nil
				end),
			OnActivated = function()
				local from = Measure.center(button)
				task.spawn(if stops then Code.StopActive else Code.Start, from)
			end,
			Props = {
				Name = if stops then "Stop" else "Run",
				LayoutOrder = 2,
				-- One at a time: there isn't room for both on a phone.
				Visible = State.computed(own, { isActive }, function(active)
					return active == stops
				end),
			},
		}) :: TextButton
		return button
	end
	New(scope, "Frame", {
		Name = "Toolbar",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Visible = hasTop,
		Parent = column,
	}, {
		Shape.row(scope, 2, { VerticalAlignment = Enum.VerticalAlignment.Top }),
		New(scope, "Frame", { Name = "Where", LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
			Shape.fill(scope),
			Choices(scope, {
				Items = places,
				Selected = Code.Where,
				OnSelected = function(id)
					Code.Where:set(id)
				end,
			}) :: Instance,
		}),
		runButton(scope, true),
		runButton(scope, false),
	})
	Reveal(scope, {
		Open = State.computed(scope, { Code.Where, hasTop, naming }, function(where, top, isNaming)
			-- One thing at a time, or little is left of the code.
			return where == "players" and top and not isNaming
		end),
		Build = PlayerPicker,
		Props = { Name = "Players", LayoutOrder = 2, Parent = column },
	})

	-- A name for code that has none yet.
	Reveal(scope, {
		Open = naming,
		Build = function(own, content)
			local name = State.value("")
			local save: TextButton
			local function submit()
				local text = string.match(name:get(), "^%s*(.-)%s*$") :: string
				if text ~= "" then
					task.spawn(function()
						if Code.Save(text, Measure.center(save)) then
							naming:set(false)
						end
					end)
				end
			end
			save = Button(own, {
				Label = "Save",
				Variant = "primary",
				Disabled = State.computed(own, { name }, function(text)
					return string.match(text, "^%s*$") ~= nil
				end),
				OnActivated = submit,
				Props = { LayoutOrder = 2 },
			}) :: TextButton
			local field = TextField(own, {
				Text = name,
				Placeholder = "Name for the script",
				MaxLength = CodeLimits.MAX_NAME,
				OnSubmit = submit,
				OnCancel = function()
					naming:set(false)
				end,
				Props = { Size = UDim2.fromScale(1, 1) },
			})
			New(own, "Frame", {
				Name = "Naming",
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = content,
			}, {
				Shape.row(own, 2),
				Shape.padding(own, 2, 0.25, 0.25),
				New(own, "Frame", {
					Name = "Name",
					LayoutOrder = 1,
					Size = State.computed(own, { Theme.Control }, function(height)
						return UDim2.fromOffset(0, height)
					end),
				}, { Shape.fill(own), field.Root }),
				save,
			})
			own:Delay(0, function()
				field.Box:CaptureFocus()
			end)
		end,
		Props = { Name = "Name", LayoutOrder = 3, Parent = column },
	})

	local mayWrite = State.computed(scope, { Code.Overview.Data }, function(overview)
		return overview ~= nil and overview.Write
	end)
	-- Someone else saved the same script, or it is gone.
	local newer = State.computed(
		scope,
		{ Code.Scripts.Data, Code.Name, Code.Revision },
		function(_, name, revision): Code.Script?
			local entry = if name ~= "" then Code.Find(name) else nil
			return if entry and entry.Revision > revision then entry else nil
		end
	)
	Reveal(scope, {
		Open = State.computed(scope, { newer, Code.IsGone, naming }, function(entry, gone, isNaming)
			return (entry ~= nil or gone) and not isNaming
		end),
		Build = function(own, content)
			New(own, "Frame", {
				Name = "Newer",
				AutomaticSize = Enum.AutomaticSize.Y,
				Size = UDim2.fromScale(1, 0),
				Parent = content,
			}, {
				Shape.row(own, 2),
				Shape.padding(own, 2, 0, 0),
				New(own, "Frame", { LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.Y }, {
					Shape.fill(own),
					Label(own, {
						Text = State.computed(own, { newer, Code.IsGone }, function(entry, gone)
							if gone then
								return "This script was renamed or deleted since you opened it. "
									.. "Yours is only here until you save it under a name."
							end
							return `{if entry then entry.ByName else "Someone"} saved this since you opened it. `
								.. "Load it again, or save yours under another name."
						end),
						Size = "Small",
						Color = "Warning",
						Wrapped = true,
					}) :: Instance,
				}),
				Button(own, {
					Label = "Load again",
					OnActivated = function()
						task.spawn(Code.Reload, nil)
					end,
					Props = {
						LayoutOrder = 2,
						Visible = State.computed(own, { Code.IsGone }, function(gone)
							return not gone
						end),
					},
				}) :: Instance,
				Button(own, {
					Label = "Save as",
					OnActivated = function()
						naming:set(true)
					end,
					Props = { LayoutOrder = 3, Visible = mayWrite },
				}) :: Instance,
			})
		end,
		Props = { Name = "Conflict", LayoutOrder = 4, Parent = column },
	})
	New(scope, "Frame", { LayoutOrder = 5, Size = UDim2.new(1, 0, 0, 8), Parent = column })

	-- The code.
	local problems = watchProblems(scope)
	local caret = State.value("Line 1")
	local editor: any = CodeEditor(scope, Kit.new(context.Layer), {
		Text = Code.Text,
		Diagnostics = problems,
		Overlay = context.Layer,
		Placeholder = `print("Hello")`,
		Complete = function(source: string, cursor: number, explicit: boolean?)
			return Code.Assistant():Complete(source, cursor, explicit)
		end,
		OnCaret = function(line: number, position: number)
			caret:set(`Line {line}, {position}`)
		end,
		OnSave = function()
			if not mayWrite:get() then
				return
			elseif Code.Name:get() == "" or Code.IsGone:get() then
				naming:set(true)
			else
				task.spawn(Code.Save, nil, nil)
			end
		end,
		OnRun = function()
			task.spawn(Code.Start, nil)
		end,
		Props = { LayoutOrder = 6, Size = UDim2.fromScale(1, 0), Parent = column },
	})
	Shape.fill(scope).Parent = editor.Container
	scope:Add(hasCode:observe(function(has)
		editor.Container.Visible = has
	end))

	local function goTo(line: number)
		if not hasCode:get() then
			Code.CloseOutput()
		end
		editor.GoTo(line)
	end

	-- What is wrong, the limits and where the caret is.
	local shown = State.computed(scope, { problems }, worst)
	local count = State.computed(scope, { problems }, function(all)
		local errors, warnings = 0, 0
		for _, problem in all do
			errors += if problem.Severity == "Error" then 1 else 0
			warnings += if problem.Severity == "Warning" then 1 else 0
		end
		return errors + warnings
	end)
	local problemButton: TextButton = New(scope, "TextButton", {
		Name = "Problem",
		LayoutOrder = 1,
		Size = UDim2.fromScale(0, 1),
		SelectionImageObject = Shape.selection(scope, "Chip"),
		Interactable = State.computed(scope, { shown }, function(problem)
			return problem ~= nil
		end),
		On = {
			Activated = function()
				local problem = shown:get()
				if problem then
					editor.GoTo(problem.Line, problem.Column)
				end
			end,
		},
	}, {
		Shape.fill(scope),
		Label(scope, {
			Text = State.computed(scope, { shown, count, Code.Text }, function(problem, many, text)
				if isTooLong(#text) then
					return `{Words.count(#text - maxLength(), "character")} too long`
				elseif not problem then
					return if text == ""
						then ""
						elseif #text > CodeLimits.MAX_CHECKED then "Too long to check and colour"
						elseif #text > CodeLimits.MAX_HIGHLIGHTED then "No problems found, too long to colour"
						else "No problems found"
				end
				local more = if many > 1 then ` ({many - 1} more)` else ""
				return `Line {problem.Line}: {problem.Message}{more}`
			end),
			Size = "Small",
			Color = State.computed(
				scope,
				{ shown, Code.Text, Theme.color("Danger"), Theme.color("Warning"), Theme.color("Secondary") },
				function(problem, text, danger, warning, rest): Color3
					if isTooLong(#text) then
						return danger
					end
					return if not problem then rest elseif problem.Severity == "Error" then danger else warning
				end
			),
			Props = { Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0) },
		}) :: Instance,
	})
	Interaction.wash(scope, problemButton)
	New(scope, "Frame", {
		Name = "Status",
		LayoutOrder = 7,
		Size = State.computed(scope, { Theme.Control }, function(height)
			return UDim2.new(1, 0, 0, height)
		end),
		Visible = State.computed(scope, { hasTop, hasCode }, function(top, code)
			return top and code
		end),
		Parent = column,
	}, {
		Shape.row(scope, 2),
		problemButton,
		Label(scope, {
			Text = caret,
			Size = "Small",
			Color = "Secondary",
			Props = { Name = "Caret", LayoutOrder = 2 },
		}) :: Instance,
		Button(scope, {
			Label = State.computed(scope, { Code.Limits, Code.Overview.Data }, function(limits)
				return nameOf(limits)
			end),
			Variant = "ghost",
			OnActivated = function()
				Code.View:set("details")
			end,
			Props = { Name = "Limits", LayoutOrder = 3 },
		}) :: Instance,
	})

	-- What came of running it.
	Reveal(scope, {
		Open = hasOutput,
		Build = function(own, content)
			local body: Frame = New(own, "Frame", {
				Name = "Body",
				LayoutOrder = 2,
				BackgroundColor3 = Theme.color("Raised"),
				BackgroundTransparency = 0,
				Size = State.computed(own, { room, Theme.Control }, function(height, control)
					local part = math.max(OUTPUT_LEAST, height * OUTPUT_PART)
					if height < LOW_VIEW then
						-- All that the toolbar and the heading leave
						part = height - control * 2 - 28
					end
					return UDim2.new(1, 0, 0, math.max(40, math.floor(part)))
				end),
			}, { Shape.corner(own, "Control"), Shape.stroke(own) })
			Shape.column(own, 0).Parent = content
			Shape.padding(own, 0, 0.25, 3, 0.25).Parent = content
			New(own, "Frame", {
				Name = "Heading",
				LayoutOrder = 1,
				Size = State.computed(own, { Theme.Control }, function(height)
					return UDim2.new(1, 0, 0, height)
				end),
				Parent = content,
			}, {
				Shape.row(own, 2),
				Label(
					own,
					{ Text = "Output", Font = "SemiBold", Size = "Small", Props = { LayoutOrder = 1 } }
				) :: Instance,
				Label(own, {
					Text = Code.Status,
					Size = "Small",
					Color = "Secondary",
					Props = { Name = "State", LayoutOrder = 2, Size = UDim2.fromScale(0, 1) },
				}) :: Instance,
				IconButton(own, {
					Icon = "Close",
					Label = "Close the output",
					OnActivated = Code.CloseOutput,
					Props = { LayoutOrder = 3 },
				}) :: Instance,
			})
			local heading = content:FindFirstChild("Heading") :: Frame
			Shape.fill(own).Parent = heading:FindFirstChild("State")
			Output(own, { Lines = Code.Output, OnLine = goTo, Props = { Parent = body } })
			Label(own, {
				Text = "Nothing has been printed yet.",
				Size = "Small",
				Color = "Secondary",
				Props = {
					Position = UDim2.fromOffset(12, 10),
					Visible = State.computed(own, { Code.Output }, function(lines)
						return #lines == 0
					end),
					Parent = body,
				},
			})
			body.Parent = content
		end,
		Props = { Name = "Result", LayoutOrder = 8, Parent = column },
	})
	New(scope, "Frame", { LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 4), Parent = column })
end
