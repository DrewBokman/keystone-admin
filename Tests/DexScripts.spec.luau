--[[
	The parts of the script editor in Dex and of the editor's text handling that don't need Roblox: where typed
	line breaks are, indenting, undo, the preview before code runs, where the parts of the window go, saved
	scripts, what is written to the console, and unsaved code that a new copy of Dex takes over.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Harness = require("./Harness")
local test = Harness.test

local EXTENSION = "src/Features/Code/Server/Code/DexEditor/CodeExecution/"

--- Runs a module on its own, with these globals added.
local function load(path: string, globals: { [string]: any }?): any
	local environment: { [string]: any } = { task = task, typeof = typeof }
	for name, value in globals or {} do
		environment[name] = value
	end
	return luau.load(fs.readFile(path), { debugName = path, environment = environment :: any })()
end

local CodeText = load("src/Shared/CodeEditor/Text.luau")
local Layout = load(`{EXTENSION}ScriptEditor/Layout.luau`)
local Draft = load(`{EXTENSION}ScriptEditor/Draft.luau`)
local State = load("src/Server/Dex/Dex_Client/main_NewDex/Core/State.luau")

--- What the server answers to each action, and what it was asked.
local handlers: { [string]: (...any) -> (boolean, any) } = {}
local invoked: { { any } } = {}
--- Tells the script editor what a run does.
local tell: (update: any) -> ()
local Server = {
	invoke = function(action: string, ...: any): (boolean, any)
		table.insert(invoked, { action, ... })
		return handlers[action](...)
	end,
	listen = function(_, _, callback)
		tell = callback
	end,
}
--- Loads a store of the extension. Requires return what they name.
local function store(name: string): any
	return load(`{EXTENSION}Stores/{name}.luau`, {
		Enum = {
			MessageType = {
				MessageOutput = "Output",
				MessageInfo = "Info",
				MessageWarning = "Warning",
				MessageError = "Error",
			},
		},
		os = os,
		script = {
			FindFirstAncestor = function()
				return { Stores = { Server = Server }, Core = { State = State } }
			end,
		},
		require = function(module)
			return module
		end,
	})
end
local Scripts, Executor = store("Scripts"), store("Executor")

test("typed line breaks, and the indentation after a line", function()
	-- A line break typed at the end of a line that isn't the last one: the next character is a line break too, so
	-- comparing the texts finds it one character late, and the caret has to say where it is
	do
		local old, new = "if x then\nend", "if x then\n\nend"
		local _, inserted, at = CodeText.difference(old, new)
		assert(inserted == "\n" and at == 11, "the comparison alone is a character late")
		-- The box has moved the caret past the new line break
		assert(CodeText.newlineAt(new, 11, 10, at) == 10, "after the caret moved")
		-- The text changed but the caret hasn't moved yet
		assert(CodeText.newlineAt(new, 10, 10, at) == 10, "before the caret moved")
		local _, _, lineStart = CodeText.locate(new, 10)
		assert(string.sub(new, lineStart, 9) == "if x then", "the line Enter was pressed on")

		-- At the start of a line, after another line break
		new = "abc\n\ndef"
		assert(CodeText.newlineAt(new, 6, 5, 5) == 5, "start of a line, after the caret moved")
		assert(CodeText.newlineAt(new, 5, 5, 5) == 5, "start of a line, before the caret moved")
		assert(CodeText.newlineAt("ab\ncd", 3, 3, 3) == 3, "in the middle of a line")
		assert(CodeText.newlineAt("abc", 2, 2, 7) == 7, "no line break next to the caret")
	end

	-- Accepting a suggestion with Enter replaces the word up to where Enter was pressed, and keeps the line break
	do
		local old = "local p = game:GetSer\nprint(p)"
		local new = "local p = game:GetSer\n\nprint(p)"
		local at = CodeText.newlineAt(new, 23, 22, select(3, CodeText.difference(old, new)))
		local accepted = string.sub(old, 1, 15) .. "GetService" .. string.sub(old, at)
		assert(accepted == "local p = game:GetService\nprint(p)", accepted)
	end

	-- Indentation after a line
	assert(CodeText.indentAfter("if x then") == "    ", "after then")
	assert(CodeText.indentAfter("    for i = 1, 3 do") == "        ", "after do, keeping the indentation")
	assert(CodeText.indentAfter("    local f = function(a, b)") == "        ", "after function()")
	assert(CodeText.indentAfter("    print(1)") == "    ", "keeps the indentation")
	assert(CodeText.indentAfter("") == "", "nothing")
end)

test("a selection of lines is indented and outdented", function()
	-- Lines that a selection touches
	do
		local source = "aa\nbb\ncc\ndd"
		local start, finish = CodeText.lineRange(source, 5, 8)
		assert(start == 4 and finish == 9, `two lines ({start}, {finish})`)
		start, finish = CodeText.lineRange(source, 8, 5)
		assert(start == 4 and finish == 9, "either order")
		-- Ending at the start of a line leaves that line out
		start, finish = CodeText.lineRange(source, 4, 10)
		assert(start == 4 and finish == 9, `whole lines ({start}, {finish})`)
		start, finish = CodeText.lineRange(source, 11, 11)
		assert(start == 10 and finish == 12, "a caret on the last line")
	end

	-- Indenting and outdenting lines
	do
		local changed, first = CodeText.indentLines("a\n\n  b")
		assert(changed == "    a\n\n      b" and first == 4, changed)
		changed, first = CodeText.indentLines("      a\n  b\nc", true)
		assert(changed == "  a\nb\nc" and first == -4, changed)
		changed, first = CodeText.indentLines("x", true)
		assert(changed == "x" and first == 0, "nothing to outdent")
	end
end)

test("undo and redo take back a word at a time, within limits", function()
	-- Undo and redo
	do
		local history = CodeText.history()
		-- Typing a word is one step
		history:Record("", 1, { Kind = "Type", At = 1 })
		history:Record("a", 2, { Kind = "Type", At = 2 })
		history:Record("ab", 3, { Kind = "Type", At = 3 })
		-- A space is a step of its own, and starts the next word
		history:Record("abc", 4)
		history:Record("abc ", 5, { Kind = "Type", At = 5 })
		local text, caret = history:Undo("abc d", 6)
		assert(text == "abc " and caret == 5, `undo the second word ({text})`)
		text, caret = history:Undo("abc ", 5)
		assert(text == "abc" and caret == 4, "undo the space")
		text, caret = history:Undo("abc", 4)
		assert(text == "" and caret == 1, "undo the first word")
		assert(history:Undo("", 1) == nil, "nothing left to undo")
		text = history:Redo("", 1)
		assert(text == "abc", "redo the first word")
		text = history:Redo("abc", 4)
		assert(text == "abc ", "redo the space")
		-- A new edit forgets what was undone
		history:Record("abc ", 5)
		assert(history:Redo("abc x", 6) == nil, "nothing to redo after an edit")

		-- Erasing with Backspace is one step
		history = CodeText.history()
		history:Record("hello", 6, { Kind = "Erase", At = 5 })
		history:Record("hell", 5, { Kind = "Erase", At = 4 })
		history:Record("hel", 4, { Kind = "Erase", At = 3 })
		assert(history:Undo("he", 3) == "hello", "one Backspace step")

		-- Steps that didn't change anything are skipped
		history = CodeText.history()
		history:Record("a", 2)
		history:Record("ab", 3)
		assert(history:Undo("ab", 3) == "a", "skips a step that matches the text now")

		-- Limits
		history = CodeText.history(3)
		for index = 1, 10 do
			history:Record(string.rep("x", index), index)
		end
		local count = 0
		while history:Undo("now", 1) do
			count += 1
		end
		assert(count == 3, `keeps 3 steps ({count})`)
		history = CodeText.history(100, 10)
		history:Record("12345678", 1)
		history:Record("abcdefgh", 1)
		assert(history:Undo("now", 1) == "abcdefgh" and history:Undo("abcdefgh", 1) == nil, "keeps 10 bytes")
		history:Record("a", 1)
		history:Clear()
		assert(history:Undo("b", 1) == nil, "cleared")
	end
end)

test("the preview before code runs hides nothing", function()
	-- The preview before code runs keeps every line, so code can't look like part of a comment
	do
		local source = "for _, p in game.Players:GetPlayers() do\n    -- don't kick:\n    p:Kick()\nend"
		local shown, lines = CodeText.preview(source)
		assert(shown == source and lines == 4, shown)

		-- A carriage return ends a comment for Luau too, so it's a line break
		shown, lines = CodeText.preview("-- note\rgame:Shutdown()")
		assert(shown == "-- note\ngame:Shutdown()" and lines == 2, shown)
		shown = CodeText.preview("a()\r\nb()")
		assert(shown == "a()\nb()", "Windows line breaks")

		-- Long gaps, deep indentation and many blank lines are shortened
		shown = CodeText.preview(`print(1){string.rep(" ", 300)}evil()`)
		assert(shown == "print(1)    evil()", shown)
		shown = CodeText.preview(`x(){string.rep("\n", 50)}y()`)
		assert(shown == "x()\n\ny()", shown)
		shown = CodeText.preview(`do\n{string.rep(" ", 200)}evil()\nend`)
		assert(shown == `do\n{string.rep(" ", 16)}evil()\nend`, shown)
		shown = CodeText.preview("\tx()")
		assert(shown == "    x()", "tabs")

		-- Characters that hide or reorder text are shown
		shown = CodeText.preview("a()\0b()")
		assert(shown == "a()\\0b()", shown)
		shown = CodeText.preview("-- \u{202E} x\u{200B}y")
		assert(shown == "-- \\u{202E} x\\u{200B}y", shown)
		-- Other spaces aren't shortened like ASCII ones, and a line separator might look like a line break
		shown = CodeText.preview(`s = "{string.rep("\u{3000}", 3)}\u{00A0}" -- a\u{2028}b()`)
		assert(shown == 's = "\\u{3000}\\u{3000}\\u{3000}\\u{00A0}" -- a\\u{2028}b()', shown)
		assert(CodeText.preview("print('héllo ☃')") == "print('héllo ☃')", "other characters stay")
		assert(
			CodeText.preview("print('–—…€')") == "print('–—…€')",
			"punctuation next to the escaped ones stays"
		)

		-- Very long code is cut at a line, and says so
		local long = string.rep("print(1)\n", 5000)
		shown, lines = CodeText.preview(long)
		assert(lines == 5001, "counts the lines")
		assert(#shown < 21000, "cut")
		assert(string.find(shown, "print%(1%)\n%[The rest of the code isn't shown here%]$"), "cut at a line")
	end
end)

test("the parts of the script editor fit at every size", function()
	local ORDER = {
		"Scripts",
		"Title",
		"Save",
		"SaveAs",
		"Rename",
		"Delete",
		"More",
		"Beautify",
		"Minify",
		"Switch",
		"Run",
	}

	-- The width the toolbar has in content of this width
	local function toolbarWidth(width: number, layout): number
		return width - layout.MainX - 2 * Layout.PADDING
	end

	-- The names of the items on the row at y, left to right
	local function row(layout, y: number): { string }
		local names = {}
		for _, name in ORDER do
			local place = layout.Places[name]
			if place and place.Y == y then
				table.insert(names, name)
			end
		end
		table.sort(names, function(a, b)
			return layout.Places[a].X < layout.Places[b].X
		end)
		return names
	end

	-- Every rule that holds at any size
	local function check(width: number, height: number, hasSwitch: boolean)
		local layout = Layout.arrange(width, height, hasSwitch)
		local places = layout.Places
		local where = `{width}x{height}{if hasSwitch then " with the switch" else ""}`
		local available = toolbarWidth(width, layout)

		assert(places.Save and places.Run and places.Title, `Save, Run and the name are shown at {where}`)
		assert((places.Switch ~= nil) == hasSwitch, `the switch is only shown when there is one at {where}`)
		assert(
			(places.Scripts ~= nil) == not layout.SideBySide,
			`the Scripts button opens the list over the code at {where}`
		)
		assert(
			(places.More ~= nil) == (places.SaveAs == nil),
			`Save as is a button or in the menu at {where}`
		)
		assert(
			(places.Beautify ~= nil) == (places.Minify ~= nil),
			`Beautify and Minify go together at {where}`
		)
		assert(places.Beautify or places.More, `Beautify is a button or in the menu at {where}`)
		assert(
			(places.SaveAs ~= nil) == (places.Rename ~= nil)
				and (places.Rename ~= nil) == (places.Delete ~= nil),
			where
		)
		assert(
			layout.SideBySide == (width >= Layout.SIDE_BY_SIDE),
			`the list is beside wide code only at {where}`
		)
		assert(
			layout.SideBySide or layout.SidebarWidth + 2 * Layout.OVERLAY_INSET <= width,
			`the list over the code stays inside the window at {where}`
		)

		local rows = 0
		for y = 0, layout.ToolbarHeight - 1 do
			local names = row(layout, y)
			if #names == 0 then
				continue
			end
			rows += 1
			for index, name in names do
				local place = places[name]
				assert(place.Width >= 0, `{name} has a width at {where}`)
				assert(
					place.X >= 0 and place.X + place.Width <= available + 0.001,
					`{name} is in the toolbar at {where}`
				)
				local before = names[index - 1]
				if before then
					assert(
						places[before].X + places[before].Width < place.X,
						`{before} and {name} don't overlap at {where}`
					)
				end
			end
			-- Every row ends at the right edge
			local last = places[names[#names]]
			assert(math.abs(last.X + last.Width - available) < 0.001, `a row ends at the right at {where}`)
		end
		assert(
			layout.ToolbarHeight == rows * Layout.CONTROL + (rows - 1) * Layout.ROW_GAP,
			`toolbar height at {where}`
		)

		-- Top to bottom: toolbar, code, problems, status bar, and they never overlap
		assert(
			layout.CodeTop >= Layout.TOP + layout.ToolbarHeight,
			`the code is below the toolbar at {where}`
		)
		assert(layout.CodeHeight >= 0, `the code has no negative height at {where}`)
		local bottom = layout.CodeTop + layout.CodeHeight + Layout.GAP
		if layout.Problems > 0 then
			bottom += layout.Problems + Layout.GAP
		end
		local roomy = height >= layout.CodeTop + Layout.GAP + Layout.STATUS
		assert(
			not roomy or bottom + Layout.STATUS <= height + 0.001,
			`the problems stay above the status bar at {where}`
		)
		assert(
			layout.Problems == 0 or layout.CodeHeight >= Layout.MIN_SHORT_CODE,
			`the problems give way to the code at {where}`
		)
		return layout
	end

	for width = 220, 1600, 7 do
		for _, height in { 60, 120, 160, 200, 260, 300, 489, 900 } do
			check(width, height, true)
			check(width, height, false)
		end
	end

	-- The default floating window: the list beside the code, every button in one row
	local wide = check(820, 489, true)
	assert(wide.SideBySide and wide.MainX == Layout.SIDEBAR, "the list is beside the code")
	assert(#row(wide, 0) == 7 and wide.ToolbarHeight == Layout.CONTROL, "one row with every button")
	assert(wide.Problems == Layout.PROBLEMS, "the whole problems list")
	assert(wide.CodeTop == 38 and wide.CodeHeight == 489 - 164, "the code has the same room as before")

	-- Docked on the right of a 1366 pixel screen: Save as, Rename and Delete go in the menu, and the switch
	-- and Run get a row of their own, still in view
	local docked = check(340, 300, true)
	assert(
		not docked.SideBySide and docked.SidebarWidth == Layout.OVERLAY_SIDEBAR,
		"the list opens over the code"
	)
	assert(
		table.concat(row(docked, 0), " ") == "Scripts Title Save More",
		`first row: {table.concat(row(docked, 0), " ")}`
	)
	local second = Layout.CONTROL + Layout.ROW_GAP
	assert(table.concat(row(docked, second), " ") == "Switch Run", "the switch and Run on the second row")
	assert(docked.Places.Title.Width >= Layout.MIN_TITLE, "the name keeps its room")
	assert(docked.Places.Switch.Width == 120, "the switch keeps its width")

	-- Without the switch (portable Dex), one row is enough there
	local portable = check(340, 300, false)
	assert(table.concat(row(portable, 0), " ") == "Scripts Title Save More Run", "one row without the switch")

	-- At the narrowest a window gets, nothing is cut off
	for _, hasSwitch in { true, false } do
		local narrow = check(220, 300, hasSwitch)
		assert(narrow.Places.Run.X + narrow.Places.Run.Width <= 220 - 2 * Layout.PADDING, "Run fits")
	end

	-- Short windows: the problems shrink to one line, then go, before the code gets too small
	assert(check(820, 240, true).Problems == Layout.PROBLEM_LINE, "one line of problems in a short window")
	assert(check(820, 120, true).Problems == 0, "no problems list in a very short window")
	assert(check(820, 160, true).CodeHeight >= Layout.MIN_SHORT_CODE, "the code keeps its room")

	-- The console opens where it covers as little of the editor as it can
	local function covered(x: number, y: number, area, width: number, height: number): number
		local across = math.min(x + width, area.X + area.Width) - math.max(x, area.X)
		local down = math.min(y + height, area.Y + area.Height) - math.max(y, area.Y)
		return math.max(0, across) * math.max(0, down)
	end
	do
		-- A large screen has room beside the editor, on its left first
		local editor = { X = 870, Y = 460, Width = 820, Height = 520 }
		local x, y = Layout.beside(editor, 720, 420, 2560, 1440)
		assert(covered(x, y, editor, 720, 420) == 0, "beside the editor when there's room")
		assert(x + 720 <= editor.X and y == editor.Y, "on its left")

		-- A smaller one doesn't: the least of it is covered, its left (the saved scripts) before its right (Run)
		editor = { X = 550, Y = 280, Width = 820, Height = 520 }
		x, y = Layout.beside(editor, 720, 420, 1920, 1080)
		assert(covered(x, y, editor, 720, 420) == 170 * 420, `covers as little as it can: {x}, {y}`)
		assert(x == 0, "on the left")

		-- A docked editor on the right
		editor = { X = 1026, Y = 0, Width = 340, Height = 768 }
		x, y = Layout.beside(editor, 720, 420, 1366, 768)
		assert(covered(x, y, editor, 720, 420) == 0 and x >= 0, "beside a docked editor")

		-- Always on the screen, even when it's larger than the screen
		x, y = Layout.beside({ X = 0, Y = 0, Width = 600, Height = 300 }, 720, 420, 667, 375)
		assert(x == 0 and y == 0, "on a small screen")
	end

	-- The saved scripts list beside the code can be hidden, which gives the code its room and puts the Scripts
	-- button back, and resized, within limits
	do
		-- With a menu for who has no keyboard, also where there is room for every button
		local touch = Layout.arrange(1200, 500, true, { HasMenu = true })
		assert(touch.Places.More and not touch.Places.SaveAs and touch.Places.Beautify)
		assert(not Layout.arrange(1200, 500, true).Places.More)
		local shown = Layout.arrange(900, 500, false)
		local hidden = Layout.arrange(900, 500, false, { Hidden = true })
		assert(shown.SideBySide and shown.Wide and shown.MainX == Layout.SIDEBAR, "beside the code at first")
		assert(
			not hidden.SideBySide and hidden.Wide and hidden.MainX == 0,
			"hidden, the code starts at the edge"
		)
		assert(
			hidden.Places.Scripts ~= nil and shown.Places.Scripts == nil,
			"the Scripts button shows it again"
		)

		local resized = Layout.arrange(900, 500, false, { Width = 260 })
		assert(resized.SidebarWidth == 260 and resized.MainX == 260, "resized")
		assert(
			Layout.arrange(900, 500, false, { Width = 20 }).SidebarWidth == Layout.MIN_SIDEBAR,
			"not too narrow"
		)
		local widest = Layout.arrange(900, 500, false, { Width = 2000 })
		assert(widest.SidebarWidth == 900 - Layout.MIN_MAIN, "the code keeps its room")
		assert(
			Layout.arrange(500, 500, false, { Width = 260 }).SidebarWidth == Layout.OVERLAY_SIDEBAR,
			"over the code, the usual width"
		)
	end
end)

test("saved scripts are loaded for everyone who asks, and failures say why", function()
	local scripts = Scripts.new()
	local count = 0
	handlers.ListScripts = function()
		count += 1
		local name = `Script {count}`
		task.wait(0.05)
		return true, { { Name = name, Revision = 1 } }
	end
	local results = {}
	for index = 1, 3 do
		task.spawn(function()
			results[index] = if scripts:Load() == nil then scripts.List:get()[1].Name else "failed"
		end)
	end
	assert(#results == 0, "callers wait for the load")
	task.wait(0.2)
	assert(count == 2, "one more request for all who came while it was loading")
	assert(results[1] and results[2] == "Script 2" and results[3] == "Script 2", "they get a list as new")
	assert(scripts:Get("script 2") and not scripts:Get("script 1"))

	handlers.ListScripts = function()
		return false, "You may not run code."
	end
	assert(scripts:Load() == "You may not run code." and scripts.Failed:get() == "You may not run code.")
	assert(#scripts.List:get() == 1, "what was there stays")
	handlers.ListScripts = function()
		return true, {}
	end
	assert(
		scripts:Load() == nil and scripts.Failed:get() == nil and scripts.Loaded:get(),
		"loading again works"
	)

	local saved
	handlers.SaveScript = function(...)
		saved = { ... }
		return true, true
	end
	assert(scripts:Save("Mine", "print(1)", 3) == nil)
	assert(saved[1] == "Mine" and saved[2] == "print(1)" and saved[3] == 3, "with the revision it replaces")
	handlers.SaveScript = function()
		return false, "There is a script with that name."
	end
	assert(scripts:Save("Mine", "x") == "There is a script with that name.", "the server's refusal")
end)

test("runs write to the console of where they ran, and tell what went wrong", function()
	local logged, failures = {}, {}
	local executor = Executor.new(nil, function(context, message, kind)
		table.insert(logged, `{context} {kind}: {message}`)
	end)
	local function onFailed(reason, line)
		table.insert(failures, { reason, line })
	end
	handlers.Loadstring = function()
		return true, { Message = "Line 1: Expected identifier" }
	end
	executor:Run("local = 1", "Server", nil, onFailed)
	assert(logged[1] == "Server Info: > local = 1", logged[1])
	assert(logged[2] == "Server Error: Line 1: Expected identifier", logged[2])
	assert(failures[1][1] == "Line 1: Expected identifier" and failures[1][2] == nil)

	-- An error while it runs, which the server tells of before it answers
	handlers.LoadstringClient = function()
		tell({
			Id = 7,
			State = "finished",
			Over = true,
			Omitted = 0,
			Lines = { { Kind = "error", Text = "boom", Line = 2 } },
		})
		return true, { Runs = { 7 } }
	end
	executor:Run("\nerror('boom')", "Client", '"Saved"', onFailed)
	assert(logged[3] == 'Client Info: > Running "Saved" on the client', logged[3])
	assert(logged[4] == "Client Error: Line 2: boom", logged[4])
	assert(failures[2][1] == "boom" and failures[2][2] == 2 and #logged == 4)

	executor:Run("print(1)", "Client")
	assert(executor:Browse(1) == "print(1)" and executor:Browse(1) == "local = 1", "unnamed runs are kept")
	assert(executor:Browse(1) == nil and executor:Browse(-1) == "print(1)" and executor:Browse(-1) == "")

	for index = 1, 60 do
		executor:Run(`print({index})`, "Client")
	end
	local count = 0
	while executor:Browse(1) do
		count += 1
	end
	assert(count == 50, `the last 50 are kept, not {count}`)
end)

test("a failed run that names a line is a problem there", function()
	local Assist = load("src/Shared/Luau/Assist.luau", {
		game = {
			GetService = function()
				return {}
			end,
		},
		script = { Parent = {} },
		setmetatable = setmetatable,
		require = function()
			return {}
		end,
	})
	local source = "local a = 1\n  local = 2\nprint(a)"
	local problem = Assist.failedRunProblem(source, "Line 2: Expected identifier, got '='")
	assert(problem and problem.Line == 2 and problem.Column == 3, "at the line's first character")
	assert(string.sub(source, problem.Start, problem.Finish) == "local = 2", "covering the line")
	assert(
		problem.Message == "Expected identifier, got '='" and problem.Severity == "Error",
		"with the message"
	)
	assert(problem.FromCompiler, "from the compiler")
	assert(Assist.failedRunProblem(source, "It was refused.") == nil, "other reasons have none")
	assert(Assist.failedRunProblem(source, "You don't have permission to run code.") == nil, "no line")
	local past = Assist.problemAt(source, 9, "Expected 'end'")
	assert(
		past.Line == 3 and string.sub(source, past.Start, past.Finish) == "print(a)",
		"past the end is the last line"
	)
end)

test("unsaved code waits for the next copy of Dex, which takes it once", function()
	local attributes = {}
	local gui = {
		GetAttribute = function(_, name: string)
			return attributes[name]
		end,
		SetAttribute = function(_, name: string, value)
			attributes[name] = value
		end,
	}
	assert(Draft.take(gui) == nil, "nothing to take at first")
	assert(Draft.put(gui, { Code = "print(2)", Name = "Mine", Saved = "print(1)", Revision = 4 }))
	local draft = Draft.take(gui)
	assert(
		draft.Code == "print(2)"
			and draft.Name == "Mine"
			and draft.Saved == "print(1)"
			and draft.Revision == 4
	)
	assert(Draft.take(gui) == nil and next(attributes) == nil, "only once")

	assert(Draft.put(gui, { Code = "new()" }), "a script that was never saved")
	draft = Draft.take(gui)
	assert(draft.Code == "new()" and draft.Name == nil and draft.Saved == nil and draft.Revision == nil)

	function gui.SetAttribute()
		error("Attribute is too long")
	end
	assert(Draft.put(gui, { Code = "x" }) == false, "code that can't be kept raises nothing")
end)

Harness.finish()
