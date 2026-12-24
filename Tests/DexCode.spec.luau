--[[
	Code in Dex: the script editor and the console's line for code, with the editor they share with the Code page.
	The editor by itself is in Tests/CodeEditor.spec.luau.
]]

local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
local Key = Enum.KeyCode

--- A client with Dex open, whose owner is player 1. platform is "touch" for a phone.
local function open(size: any?, platform: string?)
	local world = Harness.new({
		guessDefaults = true,
		configure = function(config)
			config.CodeExecution.Enabled = true
			for _, role in config.Roles do
				if role.Id == "owner" then
					role.Members.Users = { 1 }
				end
			end
		end,
	})
	world:bootServer()
	local player = world:addPlayer({ Name = "Olive", UserId = 1 })
	local client = world:bootClient(player, { viewport = size, platform = platform })
	world:run(1)
	local session: any = { World = world, Client = client }
	session.Command = function(line: string)
		world:run(1)
		local answer = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", line)
		local last = answer.Results[#answer.Results]
		assert(last.Ok, `"{line}" failed: {last.Message}`)
	end
	session.OpenDex = function()
		session.Command("dex")
		world:run(3)
	end
	--- What is on the screen with this text, or nil.
	session.Find = function(text: string, isPart: boolean?): any
		for _, object in client:gui():GetDescendants() do
			if
				(object:IsA("TextLabel") or object:IsA("TextButton"))
				and (object.Text == text or isPart and string.find(object.Text, text, 1, true))
				and client:isVisible(object)
			then
				return object
			end
		end
		return nil
	end
	session.Press = function(text: string)
		local object = session.Find(text) or error(`nothing on the screen says "{text}"`, 2)
		client:click(object.AbsolutePosition + Vector2.new(4, 6))
		world:run(0.6)
	end
	--- The visible one of the objects with a name, or nil.
	session.Part = function(name: string, where: any?): any
		for _, object in (where or client:gui()):GetDescendants() do
			if object.Name == name and object:IsA("GuiObject") and client:isVisible(object) then
				return object
			end
		end
		return nil
	end
	--- Focuses a box that the menu of Dex may lie over, with the caret at the end.
	session.Focus = function(box)
		client:run(function()
			box:CaptureFocus()
		end)
		client:placeCaret(box, #box.Text + 1)
	end
	--- Opens a window of Dex from its menu, and closes the menu, which would cover it.
	session.OpenWindow = function(name: string)
		if not session.Find(name) then
			session.Press("Dex")
		end
		session.Press(name)
		if session.Find("Unload Dex") then
			session.Press("Dex")
		end
	end
	session.OpenEditor = function(): any
		session.OpenWindow("Script Editor")
		local box = session.Part("Code", session.Part("CodeEditor"))
		client:run(function()
			box.Text = ""
		end)
		session.Focus(box)
		world:run(0.1)
		return box
	end
	session.Close = function()
		world:assertNoErrors({ allowWarnings = true })
		world:shutdown()
	end
	session.OpenDex()
	return session
end

--- The caret is drawn where the text is, and the box draws none itself.
local function checkCaret(session, box, where)
	local client = session.Client
	assert(client:drawnCaret(box) == nil, "the box draws none")
	local caret = assert(session.Part("Caret", where), "a caret is drawn")
	local place = client:caretPlace(box, box.CursorPosition).Position
	assert(
		math.abs(caret.AbsolutePosition.X + 1 - place.X) <= 1
			and math.abs(caret.AbsolutePosition.Y - place.Y) <= 1,
		`the caret is at {caret.AbsolutePosition}, and its character at {place}`
	)
end

local function plain(label): string
	return (string.gsub(label.Text, "<[^>]+>", ""))
end

test("the script editor suggests real members, and lays code out", function()
	local session = open()
	local client, world = session.Client, session.World
	local box = session.OpenEditor()
	local editor = box:FindFirstAncestor("CodeEditor")
	client:type(box, "local a = workspace:GetChil")
	world:run(0.2)
	checkCaret(session, box, editor)
	assert(session.Find("GetChildren"), "the list")
	assert(
		plain(session.Part("Highlighted", editor)) == "local a = workspace:GetChildren",
		"the rest of the word"
	)
	client:tapKey(Key.Tab)
	world:run(0.2)
	assert(box.Text == "local a = workspace:GetChildren()", box.Text)
	client:placeCaret(box, #box.Text + 1)
	client:type(box, "\nif a then b(a) end")
	world:run(1)
	client:pressKey(Key.LeftShift)
	client:tapKey(Key.Home)
	client:releaseKey(Key.LeftShift)
	world:run(0.1)
	assert(session.Part("Selection", editor), "the selection is drawn")
	checkCaret(session, box, editor)

	client:run(function()
		box.Text = "if a then\nb(a)\nend"
	end)
	world:run(0.1)
	local before = box.Text
	session.Press("Beautify")
	assert(string.find(box.Text, "if a then\n    b(a)\nend", 1, true), box.Text)
	session.Focus(box)
	client:pressKey(Key.LeftControl)
	client:tapKey(Key.Z)
	client:releaseKey(Key.LeftControl)
	world:run(0.1)
	assert(box.Text == before, box.Text)
	session.Press("Minify")
	assert(#box.Text < #before and not string.find(box.Text, "\n"), box.Text)
	session.Close()
end)

test("what the editor does by itself has switches in Dex's settings", function()
	local session = open()
	local client, world = session.Client, session.World
	local box = session.OpenEditor()
	client:type(box, "(")
	assert(box.Text == "()", box.Text)
	session.OpenWindow("Settings")
	local label = nil
	for _, object in client:gui():GetDescendants() do
		if object:IsA("TextLabel") and object.Text == "Close brackets" then
			label = object
		end
	end
	local list = label:FindFirstAncestorWhichIsA("ScrollingFrame")
	client:run(function()
		list.CanvasPosition = Vector2.new(0, 10000)
	end)
	world:run(0.1)
	client:hover(label)
	world:run(0.2)
	assert(not session.Find("Typing an opening bracket adds the closing one."))
	world:run(0.4)
	local tip = assert(session.Find("Typing an opening bracket adds the closing one."), "what it does").Parent
	local bottom = list.AbsolutePosition.Y + list.AbsoluteSize.Y
	assert(
		tip.AbsolutePosition.Y + tip.AbsoluteSize.Y <= label.AbsolutePosition.Y
			or tip.AbsolutePosition.Y >= label.AbsolutePosition.Y + label.AbsoluteSize.Y
	)
	assert(tip.AbsolutePosition.Y + tip.AbsoluteSize.Y <= bottom, "within the window")
	client:hover()
	world:run(0.1)
	assert(not session.Find("Typing an opening bracket adds the closing one."))
	client:click(label.Parent:FindFirstChild("HitArea", true))
	world:run(0.3)
	client:run(function()
		box.Text = ""
	end)
	world:run(0.1)
	session.Focus(box)
	client:type(box, "(")
	assert(box.Text == "(", box.Text)
	session.Close()
end)

test("a run that fails marks its line, and the console opens beside the editor", function()
	local session = open(Vector2.new(2560, 1440))
	local client, world = session.Client, session.World
	local box = session.OpenEditor()
	client:run(function()
		box.Text = "local a = 1\nerror('boom')\nprint(a)"
	end)
	world:run(1)
	session.Press("▶ Run")
	session.Press("Run")
	world:run(1)
	local marker = assert(session.Part("LineMarker"), "the line has a mark")
	local place = client:caretPlace(box, 13)
	assert(math.abs(marker.AbsolutePosition.Y - place.Position.Y) <= 3, "the second line")
	assert(session.Find("boom", true))
	local editor, console = session.Part("CodeEditor"), session.Part("CommandBar")
	assert(console, "the console is open")
	local isLeft = console.AbsolutePosition.X + console.AbsoluteSize.X <= editor.AbsolutePosition.X
	local isRight = console.AbsolutePosition.X >= editor.AbsolutePosition.X + editor.AbsoluteSize.X
	assert(isLeft or isRight, "the console doesn't cover the code")
	session.Close()
end)

test("unsaved code goes to a new copy of Dex, and is asked about before Dex unloads", function()
	local session = open()
	local client, world = session.Client, session.World
	local box = session.OpenEditor()
	client:type(box, "print('kept')")
	world:run(1)
	session.OpenDex()
	session.OpenWindow("Script Editor")
	local taken = session.Part("Code", session.Part("CodeEditor"))
	assert(taken ~= box and taken.Text == "print('kept')", taken.Text)
	session.OpenWindow("Unload Dex")
	assert(session.Find("Unload Dex?"), "it asks")
	session.Press("Cancel")
	assert(session.Part("CodeEditor"), "Dex stays")
	session.OpenWindow("Unload Dex")
	session.Press("Unload")
	world:run(1)
	assert(not session.Part("CodeEditor"), "Dex is gone")
	session.OpenDex()
	session.OpenWindow("Script Editor")
	taken = session.Part("Code", session.Part("CodeEditor"))
	assert(not string.find(taken.Text, "kept", 1, true), "and so is what they were asked about")
	session.Close()
end)

test("the console's line has a caret, suggestions, a history and says why code failed", function()
	local session = open()
	local client, world = session.Client, session.World
	session.OpenWindow("Console")
	local bar = session.Part("CommandBar")
	local box = session.Part("Code", bar)
	assert(box.PlaceholderText == "Run code on the client (Ctrl+Space for suggestions)", box.PlaceholderText)
	session.Focus(box)
	client:pressKey(Key.LeftControl)
	client:tapKey(Key.Space)
	client:releaseKey(Key.LeftControl)
	world:run(0.1)
	assert(
		plain(session.Part("Highlighted", bar)) ~= "" and box.Text == "",
		"a suggestion for the empty line"
	)
	assert(box.TextTransparency == 1, "which hides the placeholder")
	checkCaret(session, box, bar)
	client:type(box, "return workspace:GetChil")
	world:run(0.2)
	checkCaret(session, box, bar)
	local shown = plain(session.Part("Highlighted", bar))
	assert(shown == "return workspace:GetChildren", shown)
	client:tapKey(Key.Return)
	world:run(0.3)
	assert(box.Text == "return workspace:GetChildren()", box.Text)
	client:placeCaret(box, 8, 17)
	world:run(0.1)
	assert(session.Part("Selection", bar), "the selection is drawn")
	checkCaret(session, box, bar)

	local function submit(code: string)
		client:run(function()
			box:CaptureFocus()
			box.Text = code
			box.CursorPosition = #code + 1
		end)
		world:run(0.2)
		client:tapKey(Key.Return)
		world:run(0.6)
		if session.Find("Run") then
			session.Press("Run")
		end
		world:run(0.6)
	end
	submit("return 1 + 1")
	assert(box.Text == "" and client:focused() == box, "empty, and ready for more")
	submit("error('boom')")
	assert(box.Text == "error('boom')", "code that fails comes back")
	assert(session.Find("Running code on the client failed", true), "with the reason")

	client:run(function()
		box:CaptureFocus()
		box.Text = "draft"
	end)
	world:run(0.1)
	client:tapKey(Key.Up)
	assert(box.Text == "error('boom')", box.Text)
	client:tapKey(Key.Up)
	assert(box.Text == "return 1 + 1", box.Text)
	client:tapKey(Key.Down)
	client:tapKey(Key.Down)
	assert(box.Text == "draft", "what was typed is still there")

	-- Several lines go to the script editor
	client:run(function()
		box.Text = "-- two\nprint(2)"
	end)
	world:run(1)
	local editor = session.Part("Code", session.Part("CodeEditor"))
	assert(editor.Text == "-- two\nprint(2)", editor.Text)
	session.Close()
end)

test("the list of scripts can be hidden and made wider", function()
	local session = open(Vector2.new(1700, 900))
	local client, world = session.Client, session.World
	session.Command("savescript Greeting print('Hello')")
	session.OpenEditor()
	local sidebar, editor = session.Part("Sidebar"), session.Part("CodeEditor")
	local width, left = sidebar.AbsoluteSize.X, editor.AbsolutePosition.X
	local grip = session.Part("ResizeGrip")
	local middle = grip.AbsolutePosition + grip.AbsoluteSize / 2
	client:drag(middle, middle + Vector2.new(60, 0))
	world:run(0.3)
	assert(math.abs(sidebar.AbsoluteSize.X - width - 60) <= 2, `{sidebar.AbsoluteSize.X} of {width}`)
	assert(editor.AbsolutePosition.X > left + 50, "the code makes room")
	session.Press("‹")
	assert(not session.Part("Sidebar") and editor.AbsolutePosition.X < left, "hidden")
	session.Press("Scripts")
	assert(session.Part("Sidebar") and session.Find("Greeting"), "and back")
	session.Close()
end)

test("on a phone the windows fit, and stay above the keyboard while someone writes", function()
	local size = Vector2.new(390, 844)
	local session = open(size, "touch")
	local client, world = session.Client, session.World
	session.OpenWindow("Script Editor")
	local editor = session.Part("CodeEditor")
	local layer = editor:FindFirstAncestorOfClass("ScreenGui")
	local inset = size.Y - layer.AbsoluteSize.Y
	local before = editor.AbsolutePosition
	assert(
		before.X >= 0 and before.X + editor.AbsoluteSize.X <= size.X,
		"it is as wide as the screen at most"
	)

	local box = session.Part("Code", editor)
	client:run(function()
		box.Text = string.rep("print(1)\n", 200)
	end)
	session.Focus(box)
	world:run(0.5)
	local free
	client:run(function()
		local input = world.game:GetService("UserInputService")
		assert(input.OnScreenKeyboardVisible, "the keyboard is up")
		free = size.Y - inset - input.OnScreenKeyboardSize.Y
	end)
	assert(editor.AbsolutePosition.Y + editor.AbsoluteSize.Y <= free, "the code is above the keyboard")
	checkCaret(session, box, editor)
	client:type(box, "workspace:Get")
	world:run(0.2)
	local first = assert(session.Find("GetAttribute"), "the list")
	assert(first.AbsolutePosition.Y + first.AbsoluteSize.Y <= free, "the list is above the keyboard")

	-- A finger that stays on a suggestion for a while still picks it, though the window goes down meanwhile
	local source = string.rep("local a = 1\n", 30)
	client:run(function()
		box.Text = source
	end)
	session.Focus(box)
	client:type(box, "workspace:Get")
	world:run(0.4)
	local row = session.Find("GetAttributeChangedSignal").Parent
	client:drag(row, row, 25)
	world:run(0.6)
	assert(box.Text == source .. "workspace:GetAttributeChangedSignal()", string.sub(box.Text, -50))
	assert(client:focused() == box)

	client:run(function()
		box:ReleaseFocus()
	end)
	world:run(0.5)
	assert(editor.AbsolutePosition == before, "the window goes back to where it was")
	client:click(session.Part("MoreButton", session.Part("ScriptEditorWindow")))
	world:run(0.6)
	session.Press("Undo")
	assert(box.Text == source .. "workspace:Get", string.sub(box.Text, -50))
	client:click(session.Part("MoreButton", session.Part("ScriptEditorWindow")))
	world:run(0.6)
	session.Press("Redo")
	assert(box.Text == source .. "workspace:GetAttributeChangedSignal()", string.sub(box.Text, -50))

	session.OpenWindow("Console")
	local line = session.Part("CommandBar")
	session.Focus(session.Part("Code", line))
	world:run(0.5)
	assert(line.AbsolutePosition.Y + line.AbsoluteSize.Y <= free, "the console's line as well")
	local scripts, warnings = session.Find("Scripts"), session.Find("Warn")
	assert(
		scripts.AbsolutePosition.Y >= warnings.AbsolutePosition.Y + warnings.AbsoluteSize.Y,
		"what doesn't fit in the toolbar goes to a second row"
	)
	session.Close()
end)

Harness.finish()
