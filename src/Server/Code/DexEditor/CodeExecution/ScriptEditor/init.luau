--!nonstrict
local Dex = script:FindFirstAncestor("main_NewDex") :: any
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Shared = (game:GetService("ReplicatedStorage") :: any).Keystone.Shared

local Assist = require(Shared.Luau.Assist)
local Button = require(Dex.Components.Button)
local CodeEditor = require(Shared.CodeEditor)
local Completion = require(Shared.Luau.Completion)
local Confirm = require(script.Parent.Confirm)
local Corner = require(Dex.Components.Corner)
local Dialog = require(Dex.Components.Dialog)
local Draft = require(script.Draft)
local Format = require(Shared.Luau.Format)
local Highlighter = require(Shared.Luau.Highlighter)
local IconButton = require(Dex.Components.IconButton)
local Input = require(Dex.Core.Input)
local Kit = require(script.Parent.Kit)
local Label = require(Dex.Components.Label)
local Layout = require(script.Layout)
local Menu = require(Dex.Components.Menu)
local New = require(Dex.Core.New)
local Rows = require(script.Rows)
local SegmentedControl = require(Dex.Components.SegmentedControl)
local Settings = require(Dex.Stores.Settings)
local State = require(Dex.Core.State)
local TextField = require(Dex.Components.TextField)
local Theme = require(Dex.Theme)
local VirtualList = require(Dex.Components.VirtualList)

local LINT_DELAY = 0.15 -- Seconds without typing before the code is linted
local CHECK_DELAY = 0.8 -- Seconds without typing before the server compiles the code
local NEW_SCRIPT = 'print("Hello world!")\n'
local LIST_TOP = 38 -- Where the saved scripts start in the sidebar, below its search field
local LOAD_FAILURE = 88 -- Height of why the saved scripts couldn't be loaded (3 lines), with a Retry button

--[[
	Builds the script editor in content. context has Scripts, Executor, CodeAssist, View (where code runs), Open
	(a State of whether the window is open), Overlay, ShowConsole(), Incoming (a State: set it to { Code } to open
	code as a new script), AddUnloadCheck(check) and AddSettingsListener(listener).
]]
return function(scope, content: Frame, context)
	local scripts, executor, assist = context.Scripts, context.Executor, context.CodeAssist
	local view = context.View

	-- Name and Revision are nil if it was never saved. Saved is the code as it was opened or last saved: the code
	-- is unsaved while it differs.
	local current = State.value({ Name = nil, Revision = nil, Saved = NEW_SCRIPT })
	local code = State.value(NEW_SCRIPT)
	-- Another table for each script that is opened, where the editor keeps its undo history
	local document = State.value({})
	local dirty = State.computed(scope, { current, code }, function(script, source)
		return script.Saved ~= source
	end)
	local lintProblems, compileProblem = State.value({}), State.value(nil)
	local problems = State.computed(scope, { lintProblems, compileProblem }, function(found, compiled)
		if not compiled then
			return found
		end
		local all = table.clone(found)
		table.insert(all, 1, compiled)
		table.sort(all, function(a, b)
			return a.Start < b.Start
		end)
		return all
	end)
	-- Why code last failed to run, shown in the status bar until the code changes
	local runFailure = State.value(nil)
	local caret = State.value("Ln 1, Col 1")
	local busy = State.value(false)
	local filter = State.value("")
	-- Whether the saved scripts are beside the code. If not, listOpen is whether they're open over it.
	local sideBySide, listOpen = State.value(true), State.value(false)

	scope:Add(context.Open:observe(function(open)
		if open then
			task.spawn(scripts.Load, scripts)
		end
	end))

	local lintScope = scope:Child()
	-- The globals the code assigns, from the last lint, so completion can suggest those assigned further down
	local lastGlobals = nil
	scope:Add(code:observe(function(source)
		compileProblem:set(nil)
		runFailure:set(nil)
		lintScope:Clear()
		lintScope:Add(task.delay(LINT_DELAY, function()
			local found, info = assist:Lint(source)
			lintProblems:set(found)
			lastGlobals = info and info.Globals
		end))
		lintScope:Add(task.delay(CHECK_DELAY, function()
			local compiled = assist:CheckSyntax(source, "ScriptEditor")
			if code:get() == source then
				compileProblem:set(compiled)
			end
		end))
	end))
	scope:Add(view:onChange(function()
		runFailure:set(nil)
	end))

	local function whenDiscarded(onDiscarded)
		if not dirty:get() then
			onDiscarded()
			return
		end
		local name = current:get().Name or "the new script"
		Dialog(scope, context.Overlay, {
			Title = "Discard changes?",
			Message = `The changes to {name} haven't been saved.`,
			SubmitText = "Discard",
			OnSubmit = function()
				onDiscarded()
				return nil
			end,
		})
	end

	local function open(name, source, revision)
		source = Highlighter.normalize(source)
		current:set({ Name = name, Revision = revision, Saved = source })
		document:set({})
		code:set(source)
	end

	local function report(title, problem)
		if problem and not scope:IsDestroyed() then
			Dialog(scope, context.Overlay, { Title = title, Message = problem })
		end
	end

	-- Yields. Others may have changed it since the list was loaded.
	local function read(name)
		local saved, problem = scripts:Read(name)
		report("Couldn't open script", problem)
		return if scope:IsDestroyed() then nil else saved
	end

	-- Asks for a name if it doesn't have one
	local function save(askName: boolean?)
		local name = current:get().Name
		local function store(chosen)
			busy:set(true)
			local edited, source = current:get(), code:get()
			local isSame = edited.Name ~= nil and string.lower(chosen) == string.lower(edited.Name)
			local revision = if isSame then edited.Revision else nil
			local problem = scripts:Save(chosen, source, revision)
			busy:set(false)
			if problem then
				return problem
			end
			-- They might have opened another script
			if current:get() == edited then
				if revision then
					revision += 1
				else
					-- Only the server knows the first one. If this isn't what was just saved, 0 has the
					-- next save refused instead of replacing it.
					local saved = scripts:Read(chosen)
					revision = if saved and Highlighter.normalize(saved.Source) == source
						then saved.Revision
						else 0
				end
				current:set({ Name = chosen, Revision = revision, Saved = source })
			end
			return nil
		end
		if name and not askName then
			task.spawn(function()
				report("Couldn't save script", store(name))
			end)
			return
		end
		Dialog(scope, context.Overlay, {
			Title = if name then "Save as" else "Save script",
			Message = "Everyone who may run code in this experience can see and run it.",
			Fields = { { Key = "Name", Label = "Name", Placeholder = "My script", Default = name } },
			SubmitText = "Save",
			OnSubmit = function(values)
				local chosen = string.match(values.Name or "", "^%s*(.-)%s*$")
				if chosen == "" then
					return "Give the script a name."
				elseif chosen ~= name and scripts:Get(chosen) then
					return "A script with that name already exists."
				end
				return store(chosen)
			end,
		})
	end

	local function rename()
		local name = current:get().Name
		if not name then
			save(true)
			return
		end
		Dialog(scope, context.Overlay, {
			Title = "Rename script",
			Fields = { { Key = "Name", Label = "Name", Default = name } },
			SubmitText = "Rename",
			OnSubmit = function(values)
				local chosen = string.match(values.Name or "", "^%s*(.-)%s*$")
				if chosen == "" then
					return "Give the script a name."
				elseif chosen == name then
					return nil
				end
				local edited = current:get()
				local problem = scripts:Rename(name, chosen)
				if problem then
					return problem
				end
				if current:get() == edited then
					current:set({ Name = chosen, Revision = edited.Revision, Saved = edited.Saved })
				end
				return nil
			end,
		})
	end

	local function delete()
		local name = current:get().Name
		if not name then
			whenDiscarded(function()
				open(nil, NEW_SCRIPT)
			end)
			return
		end
		Dialog(scope, context.Overlay, {
			Title = `Delete {name}?`,
			Message = "It is deleted for everyone. This can't be undone.",
			SubmitText = "Delete",
			OnSubmit = function()
				local edited = current:get()
				local problem = scripts:Delete(name)
				if problem then
					return problem
				end
				-- Keep the code open as a new script
				if current:get() == edited then
					current:set({ Name = nil, Saved = "" })
				end
				return nil
			end,
		})
	end

	--- Hears why what ran failed. The status bar says it, and when it is the code being edited, the problem is shown
	--- at its line.
	local function whenFailed(where: string, name: string?, source: string)
		return function(reason: string, line: number?)
			if scope:IsDestroyed() then
				return
			end
			local isEdited = code:get() == source
			local problem = if line
				then Assist.problemAt(source, line, reason)
				else Assist.failedRunProblem(source, reason)
			if isEdited and problem then
				problem.FromCompiler = nil
				compileProblem:set(problem)
			end
			local what = if isEdited or not name then "code" else `"{name}"`
			local at = if line then ` at line {line}` else ""
			runFailure:set(`Running {what} on the {string.lower(where)} failed{at}: {reason}`)
		end
	end

	--- Asks to run a saved script as it was saved, where the console's switch says.
	local function runSaved(name)
		local where = view:get()
		task.spawn(function()
			local saved = read(name)
			if saved then
				Confirm(scope, context, saved.Source, where, function()
					context.ShowConsole()
					runFailure:set(nil)
					local onFailed = whenFailed(where, saved.Name, Highlighter.normalize(saved.Source))
					task.spawn(executor.RunSaved, executor, saved.Name, where, saved.Revision, onFailed)
				end)
			end
		end)
	end

	--- Asks to run the code being edited there, then runs it and opens the console.
	local function run()
		local source, name, where = code:get(), current:get().Name, view:get()
		if string.match(source, "^%s*$") then
			return
		end
		Confirm(scope, context, source, where, function()
			context.ShowConsole()
			runFailure:set(nil)
			local label = if name then `"{name}"` else "the script editor's code"
			task.spawn(executor.Run, executor, source, where, label, whenFailed(where, name, source))
		end)
	end

	scope:Add(context.Incoming:onChange(function(request)
		if request then
			whenDiscarded(function()
				open(nil, request.Code)
				current:set({ Name = nil, Saved = "" })
			end)
		end
	end))

	-- Unsaved code waits for the copy of Dex that replaces this one, such as when Dex is given again, unless the
	-- player unloads it and knows.
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local isOver, isDiscarded = false, false
	scope:Add(function()
		isOver = true
		local edited, source = current:get(), code:get()
		if edited.Saved ~= source and not isDiscarded then
			Draft.put(playerGui, {
				Code = source,
				Name = edited.Name,
				Revision = edited.Revision,
				Saved = edited.Saved,
			})
		end
	end)
	-- and this copy opens what the copy before it left
	local function takeDraft()
		local draft = if isOver then nil else Draft.take(playerGui)
		if draft then
			whenDiscarded(function()
				current:set({ Name = draft.Name, Revision = draft.Revision, Saved = draft.Saved })
				document:set({})
				code:set(draft.Code)
			end)
		end
	end
	scope:Connect(playerGui:GetAttributeChangedSignal(Draft.ATTRIBUTE), takeDraft)
	takeDraft()
	context.AddUnloadCheck(function(isSure: boolean?): string?
		isDiscarded = isSure == true
		if not dirty:get() then
			return nil
		end
		return `The changes to {current:get().Name or "the new script"} haven't been saved.`
	end)

	-- The saved scripts: beside the code in a wide editor, or over it when the Scripts button opens them.
	-- Beside it they're on the window's own background with a divider, over it they're on a panel styled
	-- like a menu's. It's a button so that clicks on it don't reach the code below.
	-- Hidden from beside the code; the Scripts button shows it again. It starts hidden, and shows by itself
	-- once there are saved scripts, until it's hidden or shown by hand.
	local sidebarHidden = State.value(true)
	local sidebarChosen = false
	local sidebarWidth = nil -- How wide it was resized to, or nil
	local wide = false -- There's room for it beside the code
	local relayout -- Defined below
	local sidebar = New(scope, "TextButton", {
		Name = "Sidebar",
		Size = UDim2.new(0, Layout.SIDEBAR, 1, 0),
		Visible = State.computed(scope, { sideBySide, listOpen }, function(beside, isOpen)
			return beside or isOpen
		end),
		ZIndex = 3,
		Parent = content,
	})
	local panel = New(scope, "Frame", {
		Name = "Panel",
		BackgroundColor3 = Theme.color("SurfaceRaised"),
		BackgroundTransparency = 0,
		Size = UDim2.fromScale(1, 1),
		Visible = State.computed(scope, { sideBySide }, function(beside)
			return not beside
		end),
		ZIndex = 0,
		Parent = sidebar,
	})
	Corner(scope, panel, "Large", "Border")
	-- Closes the saved scripts when they're open over the code and the code is clicked
	local scrim = New(scope, "TextButton", {
		Name = "Scrim",
		Visible = State.computed(scope, { sideBySide, listOpen }, function(beside, isOpen)
			return not beside and isOpen
		end),
		ZIndex = 2,
		Parent = content,
		On = {
			Activated = function()
				listOpen:set(false)
			end,
		},
	})
	local divider = New(scope, "Frame", {
		Name = "Divider",
		BackgroundColor3 = Theme.color("BorderSubtle"),
		BackgroundTransparency = 0,
		Position = UDim2.new(1, -1, 0, 0),
		Size = UDim2.new(0, 1, 1, 0),
		Visible = sideBySide,
		Parent = sidebar,
	})
	-- Dragging the list's edge beside the code resizes it. The divider shows where while hovered.
	local grip = New(scope, "TextButton", {
		Name = "ResizeGrip",
		Position = UDim2.new(1, -4, 0, 0),
		Size = UDim2.new(0, 8, 1, 0),
		Visible = sideBySide,
		ZIndex = 4,
		Parent = sidebar,
	})
	local gripHovered, resizing = State.value(false), State.value(false)
	scope:Add(State.computed(scope, { gripHovered, resizing, Theme.Mode }, function(hovered, isResizing)
		return Theme.color(if hovered or isResizing then "Accent" else "BorderSubtle"):get()
	end):observe(function(color)
		divider.BackgroundColor3 = color
	end))
	scope:Connect(grip.MouseEnter, function()
		gripHovered:set(true)
	end)
	scope:Connect(grip.MouseLeave, function()
		gripHovered:set(false)
	end)
	scope:Connect(grip.InputBegan, function(input)
		if not Input.isPrimary(input) then
			return
		end
		local start = sidebar.AbsoluteSize.X
		resizing:set(true)
		Input.drag(scope, input, function(_, delta)
			sidebarWidth = start + delta.X
			relayout()
		end, function()
			resizing:set(false)
		end)
	end)
	local search = TextField(scope, {
		Clearable = true,
		Placeholder = "Saved scripts",
		Text = filter,
		Props = { Name = "Search", Position = UDim2.fromOffset(8, 7), Parent = sidebar },
	})
	-- Beside the code, there's a button to hide the list too. TextField takes plain values only.
	scope:Add(sideBySide:observe(function(beside)
		local buttons = if beside then 2 * Theme.Control + 8 else Theme.Control + 4
		search.Size = UDim2.new(1, -16 - buttons, 0, Theme.Control)
	end))
	IconButton(scope, {
		OnActivated = function()
			sidebarChosen = true
			sidebarHidden:set(true)
			relayout()
		end,
		Props = {
			Name = "HideButton",
			Position = UDim2.new(1, -8 - 2 * Theme.Control - 4, 0, 7),
			Text = "‹",
			TextSize = Theme.Text.Title,
			Visible = sideBySide,
			Parent = sidebar,
		},
	})
	IconButton(scope, {
		OnActivated = function()
			listOpen:set(false)
			whenDiscarded(function()
				open(nil, NEW_SCRIPT)
			end)
		end,
		Props = {
			Name = "NewButton",
			Position = UDim2.new(1, -8 - Theme.Control, 0, 7),
			Text = "+",
			TextSize = Theme.Text.Title,
			Parent = sidebar,
		},
	})
	scope:Add(scripts.List:observe(function(list)
		if not sidebarChosen and sidebarHidden:get() ~= (#list == 0) then
			sidebarHidden:set(#list == 0)
			if relayout then
				relayout()
			end
		end
	end))
	local shown = State.computed(scope, { scripts.List, filter }, function(list, query)
		local needle = string.lower(query)
		local result = {}
		for _, entry in list do
			if needle == "" or string.find(string.lower(entry.Name), needle, 1, true) then
				table.insert(result, entry)
			end
		end
		return result
	end)
	local listArea = New(scope, "Frame", {
		Name = "ListArea",
		Position = UDim2.fromOffset(4, LIST_TOP),
		Size = UDim2.new(1, -8, 1, -LIST_TOP - 4),
		Parent = sidebar,
	})
	-- Why the saved scripts couldn't be loaded, above any saved since, with a way to try again
	local loadFailure = New(scope, "Frame", {
		Name = "LoadFailure",
		Size = UDim2.new(1, 0, 0, LOAD_FAILURE),
		Visible = State.computed(scope, { scripts.Failed }, function(problem)
			return problem ~= nil
		end),
		Parent = listArea,
	})
	Label(scope, {
		Name = "LoadFailureMessage",
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 0, 48),
		Text = State.computed(scope, { scripts.Failed }, function(problem)
			return if problem then `Couldn't load saved scripts: {problem}` else ""
		end),
		TextColor3 = Theme.color("Danger"),
		TextSize = Theme.Text.Small,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = loadFailure,
	})
	Button(scope, {
		OnActivated = function()
			task.spawn(scripts.Load, scripts)
		end,
		Props = {
			Name = "RetryButton",
			Position = UDim2.fromOffset(4, 56),
			Size = UDim2.fromOffset(64, Theme.Control),
			Text = "Retry",
			Parent = loadFailure,
		},
	})
	local listTop = State.computed(scope, { scripts.Failed }, function(problem)
		return if problem then LOAD_FAILURE else 0
	end)
	local listHolder = New(scope, "Frame", {
		Name = "ListHolder",
		Position = State.computed(scope, { listTop }, function(top)
			return UDim2.fromOffset(0, top)
		end),
		Size = State.computed(scope, { listTop }, function(top)
			return UDim2.new(1, 0, 1, -top)
		end),
		Parent = listArea,
	})
	VirtualList(scope, {
		Items = shown,
		RowHeight = 26,
		Equal = function(a, b)
			return a.Name == b.Name and a.Revision == b.Revision
		end,
		CreateRow = function(rowScope, item, container)
			Rows.Script(rowScope, item, container, {
				Current = current,
				OnOpened = function(entry)
					listOpen:set(false)
					if entry.Name ~= current:get().Name then
						whenDiscarded(function()
							task.spawn(function()
								local saved = read(entry.Name)
								if saved then
									open(saved.Name, saved.Source, saved.Revision)
								end
							end)
						end)
					end
				end,
				OnRun = function(entry)
					runSaved(entry.Name)
				end,
			})
		end,
		Props = { Name = "ScriptList", Size = UDim2.fromScale(1, 1), Parent = listHolder },
	})
	Label(scope, {
		Name = "EmptyListMessage",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 0, 40),
		Text = State.computed(
			scope,
			{ scripts.Loaded, scripts.Failed, scripts.List },
			function(loaded, failed, list)
				if failed or #list > 0 then
					return ""
				end
				return if loaded then "Saved scripts appear here." else "Loading..."
			end
		),
		TextColor3 = Theme.color("TextDisabled"),
		TextSize = Theme.Text.Small,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = listArea,
	})

	local main = New(scope, "Frame", { Name = "Main", Size = UDim2.fromScale(1, 1), Parent = content })
	local toolbar = New(scope, "Frame", {
		Name = "Toolbar",
		Position = UDim2.fromOffset(Layout.PADDING, Layout.TOP),
		Size = UDim2.new(1, -2 * Layout.PADDING, 0, Theme.Control),
		Parent = main,
	})
	-- By their names in Layout. relayout places them, and hides those it doesn't place.
	local items = {}
	--- A toolbar button, which relayout places
	local function tool(name: string, text: string, onActivated: () -> ())
		return IconButton(
			scope,
			{ OnActivated = onActivated, Props = { Name = name, Text = text, Parent = toolbar } }
		)
	end
	items.Scripts = IconButton(scope, {
		Active = listOpen,
		OnActivated = function()
			if wide then
				-- Back beside the code
				sidebarChosen = true
				sidebarHidden:set(false)
				relayout()
			else
				listOpen:set(not listOpen:get())
			end
		end,
		Props = { Name = "ScriptsButton", Text = "Scripts", Parent = toolbar },
	})
	items.Title = Label(scope, {
		Name = "Title",
		Font = Theme.FontBold,
		Text = State.computed(scope, { current, dirty }, function(script, isDirty)
			return `{script.Name or "New script"}{if isDirty then " •" else ""}`
		end),
		Parent = toolbar,
	})
	items.Save = tool("SaveButton", "Save", function()
		save(false)
	end)
	scope:Add(busy:observe(function(isBusy)
		items.Save.Text = if isBusy then "..." else "Save"
	end))
	items.SaveAs = tool("SaveAsButton", "Save as", function()
		save(true)
	end)
	items.Rename = tool("RenameButton", "Rename", rename)
	items.Delete = tool("DeleteButton", "Delete", delete)
	-- Beautify indents the code by its blocks, Minify puts it on one line without comments. Ctrl+Z undoes
	-- either. Code with an unfinished string or comment is left alone, and the status bar says why.
	local editor -- Made below the toolbar
	local function reformat(how)
		local formatted, problem = how(code:get())
		if formatted then
			editor.Replace(formatted)
		else
			runFailure:set(problem)
		end
	end
	items.Beautify = tool("BeautifyButton", "Beautify", function()
		reformat(Format.beautify)
	end)
	items.Minify = tool("MinifyButton", "Minify", function()
		reformat(Format.minify)
	end)
	-- Save as, Rename and Delete, when there isn't room for their buttons, and undo and redo for who has no keyboard
	items.More = tool("MoreButton", "…", function()
		local button = items.More
		local choices = {
			{
				Text = "Undo",
				Shortcut = "Ctrl+Z",
				Disabled = not editor.CanUndo:get(),
				OnActivated = editor.Undo,
			},
			{
				Text = "Redo",
				Shortcut = "Ctrl+Y",
				Disabled = not editor.CanRedo:get(),
				OnActivated = editor.Redo,
			},
			{ Divider = true },
			{
				Text = "Save as",
				OnActivated = function()
					save(true)
				end,
			},
			{ Text = "Rename", OnActivated = rename },
			{ Text = "Delete", OnActivated = delete },
		}
		-- When there's no room for their buttons
		if not items.Beautify.Visible then
			table.insert(choices, {
				Text = "Beautify",
				OnActivated = function()
					reformat(Format.beautify)
				end,
			})
			table.insert(choices, {
				Text = "Minify",
				OnActivated = function()
					reformat(Format.minify)
				end,
			})
		end
		Menu.open(scope, context.Overlay, {
			Items = choices,
			Position = button.AbsolutePosition + Vector2.new(0, button.AbsoluteSize.Y + 4),
			FlipHeight = button.AbsoluteSize.Y + 8,
			Width = 160,
		})
	end)
	items.Switch = SegmentedControl(scope, {
		Choices = { "Client", "Server" },
		Value = view,
		OnSelected = function(name)
			view:set(name)
		end,
		Props = { Name = "ViewSwitch", Parent = toolbar },
	})
	items.Run = Button(scope, {
		Variant = "Primary",
		OnActivated = function()
			run()
		end,
		Props = { Name = "RunButton", Text = "▶ Run", Parent = toolbar },
	})

	editor = CodeEditor(scope, Kit, {
		Text = code,
		Document = document,
		Diagnostics = problems,
		Overlay = context.Overlay,
		Complete = function(source, cursor, explicit)
			return assist:Complete(source, cursor, explicit, lastGlobals)
		end,
		OnAccept = function(item)
			Completion.remember(item.Label)
		end,
		Settings = Settings.ScriptEditor,
		OnCaret = function(line, column)
			caret:set(`Ln {line}, Col {column}`)
		end,
		OnSave = function()
			save(false)
		end,
		OnRun = function()
			run()
		end,
		Props = { Parent = main },
	})
	context.AddSettingsListener(editor.Refresh)

	local problemsArea = New(scope, "Frame", {
		Name = "Problems",
		BackgroundColor3 = Theme.color("Field"),
		BackgroundTransparency = 0,
		Parent = main,
	})
	Corner(scope, problemsArea, "Medium")
	VirtualList(scope, {
		Items = problems,
		RowHeight = 20,
		CreateRow = function(rowScope, item, container)
			Rows.Problem(rowScope, item, container, {
				OnSelected = function(problem)
					editor.GoTo(problem.Line, problem.Column)
				end,
			})
		end,
		Props = {
			Name = "ProblemList",
			Position = UDim2.fromOffset(0, 2),
			Size = UDim2.new(1, 0, 1, -4),
			Parent = problemsArea,
		},
	})
	Label(scope, {
		Name = "NoProblems",
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 0, 18),
		Text = "No problems found",
		TextColor3 = Theme.color("TextDisabled"),
		TextSize = Theme.Text.Small,
		Visible = State.computed(scope, { problems }, function(found)
			return #found == 0
		end),
		Parent = problemsArea,
	})

	local status = New(scope, "Frame", {
		Name = "StatusBar",
		Position = UDim2.new(0, 10, 1, -Layout.STATUS),
		Size = UDim2.new(1, -20, 0, Layout.STATUS),
		Parent = main,
	})
	-- Why code didn't run, or else how many problems it has
	Label(scope, {
		Name = "Summary",
		Size = State.computed(scope, { runFailure }, function(failure)
			return if failure then UDim2.fromScale(1, 1) else UDim2.fromScale(0.6, 1)
		end),
		Text = State.computed(scope, { problems, runFailure }, function(found, failure)
			if failure then
				return failure
			end
			local counts = { Error = 0, Warning = 0, Info = 0 }
			for _, problem in found do
				counts[problem.Severity] += 1
			end
			return `Errors: {counts.Error}  Warnings: {counts.Warning}  Notes: {counts.Info}`
		end),
		TextColor3 = State.computed(scope, { runFailure, Theme.Mode }, function(failure)
			return Theme.color(if failure then "Danger" else "TextDisabled"):get()
		end),
		TextSize = Theme.Text.Small,
		Parent = status,
	})
	Label(scope, {
		Name = "CaretPosition",
		Font = Enum.Font.Code,
		Position = UDim2.fromScale(0.6, 0),
		Size = UDim2.fromScale(0.4, 1),
		Text = caret,
		TextColor3 = Theme.color("TextMuted"),
		TextSize = Theme.Text.Small,
		TextXAlignment = Enum.TextXAlignment.Right,
		Visible = State.computed(scope, { runFailure }, function(failure)
			return failure == nil
		end),
		Parent = status,
	})

	-- The window shrinks with a UIScale while it opens and closes, which shrinks AbsoluteSize too
	local windowScale = content.Parent and content.Parent:FindFirstChildOfClass("UIScale")

	-- Places everything for the size of the window, as it is when it's fully open: see Layout
	relayout = function()
		local scale = if windowScale and windowScale.Scale > 0 then windowScale.Scale else 1
		local size = content.AbsoluteSize / scale
		local layout = Layout.arrange(size.X, size.Y, true, {
			Width = sidebarWidth,
			Hidden = sidebarHidden:get(),
			HasMenu = UserInputService.TouchEnabled,
		})
		wide = layout.Wide
		sideBySide:set(layout.SideBySide)
		if layout.SideBySide then
			listOpen:set(false)
		end
		-- Over the code, the saved scripts open below the toolbar, so its Scripts button can close them
		local top = if layout.SideBySide then 0 else Layout.TOP + layout.ToolbarHeight + Layout.GAP
		local inset = if layout.SideBySide then 0 else Layout.OVERLAY_INSET
		sidebar.Position = UDim2.fromOffset(inset, top)
		sidebar.Size = UDim2.new(0, layout.SidebarWidth, 1, -top - inset)
		scrim.Position = UDim2.fromOffset(0, top)
		scrim.Size = UDim2.new(1, 0, 1, -top)
		main.Position = UDim2.fromOffset(layout.MainX, 0)
		main.Size = UDim2.new(1, -layout.MainX, 1, 0)
		toolbar.Size = UDim2.new(1, -2 * Layout.PADDING, 0, layout.ToolbarHeight)
		for name, item in items do
			local place = layout.Places[name]
			item.Visible = place ~= nil
			if place then
				item.Position = UDim2.fromOffset(place.X, place.Y)
				item.Size = UDim2.fromOffset(place.Width, Theme.Control)
			end
		end
		editor.Container.Position = UDim2.fromOffset(Layout.PADDING, layout.CodeTop)
		editor.Container.Size = UDim2.new(1, -2 * Layout.PADDING, 0, layout.CodeHeight)
		problemsArea.Visible = layout.Problems > 0
		problemsArea.Position =
			UDim2.fromOffset(Layout.PADDING, layout.CodeTop + layout.CodeHeight + Layout.GAP)
		problemsArea.Size = UDim2.new(1, -2 * Layout.PADDING, 0, layout.Problems)
	end
	scope:Connect(content:GetPropertyChangedSignal("AbsoluteSize"), relayout)
	relayout()
end
