--[[
	The code editor by itself, with the look of the Code page and with that of Dex: the caret and the selection
	that it draws, and everything it does while someone types. The pages around it are in Tests/CodePage.spec.luau.
]]

local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector2, UDim2 = Harness.types.Enum, Harness.types.Vector2, Harness.types.UDim2
local Key = Enum.KeyCode

--- Suggests a few methods after a colon.
local METHODS = { "GetService", "GetChildren", "GetAttribute" }
local function complete(source: string, cursor: number)
	local from, word = string.match(string.sub(source, 1, cursor - 1), ":()([%w_]*)$")
	if not from then
		return nil
	end
	local items = {}
	for _, name in METHODS do
		if string.sub(name, 1, #word) == word then
			table.insert(items, { Label = name, Kind = "Method" })
		end
	end
	return { From = from, Items = items }
end

--- A client with Dex, and with it both kits. World is made once for the tests that a computer runs.
local function start(platform: string?)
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
	local client = world:bootClient(player, {
		platform = platform,
		viewport = if platform == "touch" then Vector2.new(390, 844) else nil,
	})
	world:run(1)
	world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", "dex")
	world:run(3)
	local dex = assert(client:gui():FindFirstChild("CodeExecution", true), "Dex is there")
	local layer = client:run(function()
		local made = client:env().Instance.new("ScreenGui")
		made.Name = "Bench"
		made.DisplayOrder = 10000
		made.Parent = client:gui()
		return made
	end)
	local keystone = world.game.ReplicatedStorage.Keystone
	local bench = { World = world, Client = client, Layer = layer }
	bench.Editor = client:require(keystone.Shared.CodeEditor)
	bench.Kits = {
		Panel = client:require(keystone.Features.Code.Client.Panel.Code.Kit).new(layer),
		Dex = client:require(dex.Kit),
	}
	bench.Scopes = {
		Panel = client:require(keystone.Client.Core.Scope),
		Dex = client:require(dex.Parent.Parent.Core.Scope),
	}
	return bench
end

local shared = nil
local function onComputer()
	shared = shared or start()
	return shared
end

--- An editor with this code, focused, with the caret at the end. Options go to it. Look is "Panel" or "Dex", and
--- size a size of the code other than the usual. With the option StaysUnfocused it isn't focused.
local function open(bench, look: string, source: string, options: any?, size: number?)
	local world, client = bench.World, bench.Client
	if bench.Close then
		bench.Close()
	end
	local kit = table.clone(bench.Kits[look])
	local given = table.clone(options or {})
	local made: any = { Client = client, World = world }
	client:run(function()
		local scope = bench.Scopes[look].new()
		bench.Close = function()
			client:run(function()
				scope:Destroy()
			end)
			bench.Close = nil
		end
		if size then
			kit.TextSize = kit.State.value(size)
			made.TextSize = kit.TextSize
		end
		made.Text = kit.State.value(source)
		given.Text = made.Text
		given.Overlay = bench.Layer
		given.Complete = given.Complete or complete
		given.Props = given.Props
			or { Position = UDim2.fromOffset(20, 60), Size = UDim2.fromOffset(340, 240), Parent = bench.Layer }
		made.Editor = bench.Editor(scope, kit, given)
	end)
	world:run(0.1)
	made.Box = made.Editor.Box
	made.Suggestions = function(): { string }
		local labels = {}
		for _, object in bench.Layer:GetDescendants() do
			if object.Name == "Suggestion" and client:isVisible(object) then
				table.insert(labels, object.Label.Text)
			end
		end
		return labels
	end
	--- Every visible frame of a name in the editor, from the top.
	made.All = function(name: string): { any }
		local found = {}
		for _, object in made.Editor.Container:GetDescendants() do
			if object.Name == name and object.Visible then
				table.insert(found, object)
			end
		end
		table.sort(found, function(a, b)
			return a.AbsolutePosition.Y < b.AbsolutePosition.Y
		end)
		return found
	end
	made.Move = function(position: number, from: number?)
		client:focus(made.Box)
		client:placeCaret(made.Box, position, from)
		world:step()
		world:step()
	end
	made.Type = function(text: string)
		client:type(made.Box, text)
		world:step()
		world:step()
	end
	made.Tap = function(key, ...)
		local held = { ... }
		for _, other in held do
			client:pressKey(other)
		end
		client:tapKey(key)
		for _, other in held do
			client:releaseKey(other)
		end
		world:step()
		world:step()
	end
	if not given.StaysUnfocused then
		made.Move(#made.Box.Text + 1)
	end
	return made
end

local function eachLook(run: (look: string) -> ())
	for _, look in { "Panel", "Dex" } do
		run(look)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) <= 1
end

--- The caret is drawn where the character after it begins, and can be seen. Off is how many pixels it may be
--- beside it, if not 1.
local function checkCaret(made, what: string, off: number?)
	local client, box = made.Client, made.Box
	local caret = made.All("Caret")[1]
	assert(caret, `{what}: a caret is drawn`)
	local place = client:caretPlace(box, box.CursorPosition)
	local at = caret.AbsolutePosition
	assert(
		math.abs(at.X + 1 - place.Position.X) <= (off or 1) and near(at.Y, place.Position.Y),
		`{what}: the caret is at {at}, and its character at {place.Position}`
	)
	assert(near(caret.AbsoluteSize.Y, place.Height), `{what}: as high as a line`)
	assert(client:isVisible(caret), `{what}: it is in view`)
end

--- The drawn selection covers exactly the characters between the caret and the other end.
local function checkSelection(made, what: string)
	local client, box = made.Client, made.Box
	local from = math.min(box.CursorPosition, box.SelectionStart)
	local to = math.max(box.CursorPosition, box.SelectionStart)
	assert(from > 0 and from < to, `{what}: something is selected`)
	local rects = made.All("Selection")
	local lines = string.split(string.sub(box.Text, from, to - 1), "\n")
	assert(#rects == #lines, `{what}: {#rects} rectangles for {#lines} lines`)
	local position = from
	for index, line in lines do
		local rect = rects[index]
		local first = client:caretPlace(box, position).Position
		local last = client:caretPlace(box, position + #line).Position
		local right = rect.AbsolutePosition.X + rect.AbsoluteSize.X
		assert(near(rect.AbsolutePosition.X, first.X) and near(rect.AbsolutePosition.Y, first.Y), what)
		if index == #lines then
			assert(near(right, last.X), `{what}: line {index} ends at {right}, not {last.X}`)
		else
			assert(right > last.X, `{what}: the line break of line {index} is selected too`)
		end
		position += #line + 1
	end
end

---------------------------------------------------------------------------------------- caret and selection

test("a box with hidden text shows no caret or selection of its own", function()
	local bench = onComputer()
	local client = bench.Client
	local box = client:run(function()
		local made = client:env().Instance.new("TextBox")
		made.Size = UDim2.fromOffset(200, 40)
		made.ClearTextOnFocus = false
		made.Text = "print(1)"
		made.Parent = bench.Layer
		return made
	end)
	assert(client:drawnCaret(box) == nil, "none without the focus")
	client:focus(box)
	client:placeCaret(box, 3, 6)
	local own = client:drawnCaret(box)
	assert(own and own.HasSelection and own.Position == client:caretPlace(box, 3).Position)
	client:run(function()
		box.TextTransparency = 1
	end)
	assert(client:drawnCaret(box) == nil, "text that is hidden takes them with it")
	client:run(function()
		box:Destroy()
	end)

	eachLook(function(look)
		local made = open(bench, look, "print(1)")
		made.Move(3, 6)
		assert(
			made.Box.TextTransparency == 1 and client:drawnCaret(made.Box) == nil,
			"the editor hides its text"
		)
		checkCaret(made, look)
		checkSelection(made, look)
	end)
end)

test("the caret is where the text is, for any characters and any size", function()
	local bench = onComputer()
	eachLook(function(look)
		for _, size in { 11, 14, 23 } do
			local made = open(bench, look, 'local a = "é日本語🙂 ok"\n\n    x()', nil, size)
			local position = 1
			while position <= #made.Box.Text + 1 do
				made.Move(position)
				checkCaret(made, `{look}, size {size}, byte {position}`)
				position = utf8.offset(made.Box.Text, 2, position) or math.huge
			end
			made.Move(string.find(made.Box.Text, "ok", 1, true), 5)
			checkSelection(made, `{look}, size {size}`)
		end
		-- Another size while it is open, as when the text size of the interface changes
		local made = open(bench, look, "one\ntwo three", nil, 14)
		made.Client:run(function()
			made.TextSize:set(20)
		end)
		made.World:run(0.1)
		made.Move(9)
		checkCaret(made, `{look}, after another size`)
	end)
end)

test("the caret of an empty editor and of one with tabs", function()
	local bench = onComputer()
	eachLook(function(look)
		local made = open(bench, look, "", { Placeholder = "print(1)" })
		-- The text isn't hidden while there is none, so the box shows its own caret and the placeholder
		assert(made.Client:drawnCaret(made.Box), "the box has its own caret")
		assert(#made.All("Caret") == 0, "so none is drawn over it")
		made.Type("a")
		assert(made.Client:drawnCaret(made.Box) == nil)
		checkCaret(made, look)
		made.Tap(Key.Backspace)
		assert(made.Client:drawnCaret(made.Box) and #made.All("Caret") == 0, "the same after erasing it all")

		made = open(bench, look, "if x then\n\ty()\nend")
		assert(made.Box.Text == "if x then\n    y()\nend", "tabs become spaces")
		made.Move(15)
		checkCaret(made, look)
		made.Tap(Key.Tab)
		assert(made.Box.CursorPosition == 19, made.Box.CursorPosition)
		checkCaret(made, look)
	end)
end)

test("the caret stays in view and in place when the code scrolls", function()
	local bench = onComputer()
	local lines = {}
	for index = 1, 80 do
		lines[index] = `local value{index} = {string.rep("x", index)}`
	end
	eachLook(function(look)
		local made = open(bench, look, table.concat(lines, "\n"))
		local scroller = made.Box:FindFirstAncestorWhichIsA("ScrollingFrame")
		assert(not made.Box.TextWrapped and not made.All("Highlighted")[1].TextWrapped, "lines scroll")
		checkCaret(made, "at the end")
		assert(scroller.CanvasPosition.Y > 500 and scroller.CanvasPosition.X > 100, "scrolled both ways")
		made.Tap(Key.Home)
		checkCaret(made, "at the start of the last line")
		assert(scroller.CanvasPosition.X == 0)
		for _ = 1, 30 do
			made.Tap(Key.Up)
		end
		checkCaret(made, "going up")
		made.Move(1)
		checkCaret(made, "at the start")

		-- Scrolled away from it, the caret moves with its text
		made.Client:scroll(made.Box, -1)
		local caret, place = made.All("Caret")[1], made.Client:caretPlace(made.Box, 1)
		assert(near(caret.AbsolutePosition.Y, place.Position.Y), "the caret moved with the text")
		made.Tap(Key.Right)
		checkCaret(made, "and is back in view when it moves")

		-- Of a long selection, only the lines in view are drawn
		made.Tap(Key.A, Key.LeftControl)
		local rects = made.All("Selection")
		assert(#rects > 5 and #rects < 40, `{#rects} lines of 80 are drawn`)
		assert(made.Client:isVisible(rects[#rects // 2]))

		-- and the rest once there is room for them, also when nothing scrolls
		made.Move(1, #made.Box.Text + 1)
		made.Client:run(function()
			made.Editor.Container.Size = UDim2.fromOffset(340, 600)
		end)
		made.World:step()
		local more = made.All("Selection")
		local last = more[#more]
		local bottom = scroller.AbsolutePosition.Y + scroller.AbsoluteWindowSize.Y
		assert(#more > #rects and last.AbsolutePosition.Y + last.AbsoluteSize.Y >= bottom, `{#more} lines`)
	end)
end)

test("line numbers have room, and columns count characters", function()
	local bench = onComputer()
	local column
	eachLook(function(look)
		for _, count in { 9, 1200, 12000 } do
			for _, size in { 14, 24 } do
				local made = open(bench, look, string.rep("\n", count - 1), nil, size)
				local numbers = made.All("LineNumbers")[1]
				local scroller = made.Box:FindFirstAncestorWhichIsA("ScrollingFrame")
				assert(numbers.TextBounds.X <= numbers.AbsoluteSize.X - 4, `{count} lines at size {size}`)
				assert(
					near(numbers.Parent.AbsoluteSize.X, scroller.AbsolutePosition.X - 20),
					"the code is beside"
				)
				checkCaret(made, `{count} lines at size {size}`)
			end
		end
	end)
	local made = open(bench, "Panel", "x\n-- 日本語 ok", {
		OnCaret = function(line: number, at: number)
			column = `{line}, {at}`
		end,
	})
	assert(column == "2, 10", column)
	made.Move(6)
	assert(column == "2, 4", column)
end)

test("the caret blinks, stays on while it moves and is only there with the focus", function()
	local bench = onComputer()
	local world, client = bench.World, bench.Client
	local made = open(bench, "Panel", "print(1)")
	made.Move(4)
	local function isOn(): boolean
		local caret = made.All("Caret")[1]
		return caret ~= nil and caret.BackgroundTransparency == 0
	end
	assert(isOn())
	local solid, gone, between, last, jump = 0, 0, 0, 0, 0
	for _ = 1, 240 do
		world:step(1 / 60)
		local now = made.All("Caret")[1].BackgroundTransparency
		solid += if now == 0 then 1 else 0
		gone += if now == 1 then 1 else 0
		between += if now > 0 and now < 1 then 1 else 0
		jump = math.max(jump, math.abs(now - last))
		last = now
	end
	assert(solid > 60 and gone > 24 and between > 40, `solid {solid}, gone {gone} and between {between}`)
	assert(jump < 0.2, `it jumps by {jump}`)
	made.Tap(Key.Left)
	for index = 1, 20 do
		made.Tap(if index % 2 == 0 then Key.Left else Key.Right)
		assert(isOn(), "it doesn't blink while it moves")
		world:run(0.1)
	end

	made.Move(3, 6)
	client:run(function()
		made.Box:ReleaseFocus()
	end)
	world:run(0.1)
	assert(
		not isOn() and #made.All("Selection") == 0 and #made.All("CurrentLine") == 0,
		"gone with the focus"
	)
	client:click(made.Box.AbsolutePosition + Vector2.new(30, 5))
	world:step()
	assert(isOn() and #made.All("CurrentLine") == 1, "back with it")
	checkCaret(made, "after a click")
end)

test("a click puts the caret there, and dragging and Shift select", function()
	local bench = onComputer()
	local client = bench.Client
	eachLook(function(look)
		local made = open(bench, look, "local a = 1\nlocal bb = 22\nreturn a")
		local box = made.Box
		local function at(position: number): any
			local place = client:caretPlace(box, position)
			return place.Position + Vector2.new(0, place.Height // 2)
		end
		client:click(at(19))
		made.World:step()
		assert(box.CursorPosition == 19 and box.SelectionStart == -1)
		checkCaret(made, look)

		client:drag(at(7), at(22))
		assert(
			box.SelectionStart == 7 and box.CursorPosition == 22,
			`{box.SelectionStart}, {box.CursorPosition}`
		)
		checkSelection(made, "dragged down")
		checkCaret(made, "dragged down")
		client:drag(at(22), at(7))
		assert(box.SelectionStart == 22 and box.CursorPosition == 7)
		checkSelection(made, "dragged up")

		made.Move(7)
		for _ = 1, 3 do
			made.Tap(Key.Right, Key.LeftShift)
		end
		assert(box.SelectionStart == 7 and box.CursorPosition == 10)
		checkSelection(made, "with Shift and an arrow")
		made.Tap(Key.Down, Key.LeftShift)
		checkSelection(made, "with Shift and down")
		made.Tap(Key.Left)
		assert(#made.All("Selection") == 0, "gone when the caret moves on")

		made.Tap(Key.A, Key.LeftSuper)
		assert(box.SelectionStart == 1 and box.CursorPosition == #box.Text + 1, "all of it, also on a Mac")
		checkSelection(made, "everything")
		made.Type("x")
		assert(box.Text == "x" and #made.All("Selection") == 0, "typing replaces it")
	end)
end)

test("on a phone a tap places the caret, and a tap on a suggestion picks it", function()
	local bench = start("touch")
	local client = bench.Client
	eachLook(function(look)
		local made = open(bench, look, "local a = 1\nlocal bb = 22")
		local box = made.Box
		local place = client:caretPlace(box, 19)
		client:click(place.Position + Vector2.new(0, 6))
		bench.World:step()
		assert(box.CursorPosition == 19)
		checkCaret(made, look)
		made.Move(#box.Text + 1)
		made.Type("\ngame:GetSer")
		assert(made.Suggestions()[1] == "GetService", table.concat(made.Suggestions(), ", "))
		local row
		for _, object in bench.Layer:GetDescendants() do
			if object.Name == "Suggestion" and client:isVisible(object) then
				row = row or object
			end
		end
		client:click(row)
		bench.World:run(0.2)
		assert(string.find(box.Text, "game:GetService()", 1, true), box.Text)
		assert(client:focused() == box, "the box keeps the focus")
		checkCaret(made, "after the pick")
	end)
	bench.World:shutdown()
end)

---------------------------------------------------------------------------------------------------- typing

test("Enter indents, ends blocks and adds a missing do or then", function()
	local bench = onComputer()
	local function enter(source: string, position: number, settings: any?): any
		local made = open(bench, "Panel", source, { Settings = settings })
		made.Move(position)
		made.Tap(Key.Return)
		return made
	end
	local function check(source: string, position: number, expected: string, caret: number?, settings: any?)
		local box = enter(source, position, settings).Box
		assert(box.Text == expected, `{source}\nbecame\n{box.Text}`)
		assert(not caret or box.CursorPosition == caret, `the caret is at {box.CursorPosition}, not {caret}`)
	end
	check("if x then\nend", 10, "if x then\n    \nend", 15)
	check("if x then", 10, "if x then\n    \nend", 15)
	check("f(function())", 13, "f(function()\n    \nend)")
	check("repeat", 7, "repeat\n    \nuntil")
	check("local t = {}", 12, "local t = {\n    \n}")
	check(
		"for i,v in pairs(workspace:GetChildren())",
		41,
		"for i,v in pairs(workspace:GetChildren()) do\n    \nend",
		50
	)
	check("    if ready", 13, "    if ready then\n        \n    end")
	check("while true do\nend", 14, "while true do\n    \nend")
	check("if x then", 10, "if x then\n    ", nil, { AutoEnd = false })
	local open = enter("for i in pairs(", 16).Box.Text
	assert(not string.find(open, "do", 1, true), "an open bracket isn't finished")
end)

test("brackets and quotes close themselves", function()
	local made = open(onComputer(), "Dex", "")
	local box = made.Box
	made.Type("(")
	assert(box.Text == "()" and box.CursorPosition == 2)
	made.Type(")")
	assert(box.Text == "()" and box.CursorPosition == 3, "a typed one steps over it")
	made.Type(" [")
	made.Tap(Key.Backspace)
	assert(box.Text == "() ", "erasing one erases the other")
	made.Type('"a"')
	assert(box.Text == '() "a"' and box.CursorPosition == 7)

	made = open(onComputer(), "Dex", "isn")
	made.Type("'")
	assert(made.Box.Text == "isn'", "none after a word")
	made = open(onComputer(), "Dex", "x")
	made.Move(1)
	made.Type("(")
	assert(made.Box.Text == "(x", "none before a word")
	made = open(onComputer(), "Dex", "", { Settings = { AutoCloseBrackets = false } })
	made.Type("('")
	assert(made.Box.Text == "(''", "brackets and quotes have their own switches")
end)

test("suggestions show their rest after the caret, and Tab, Enter and clicks pick them", function()
	local bench = onComputer()
	local client = bench.Client
	eachLook(function(look)
		local picked = {}
		local made = open(bench, look, "x = game:GetSer", {
			OnAccept = function(item)
				table.insert(picked, item.Label)
			end,
		})
		local box = made.Box
		local function shown(): string
			return (string.gsub(made.All("Highlighted")[1].Text, "<[^>]+>", ""))
		end
		made.Type("v")
		assert(box.Text == "x = game:GetServ" and shown() == "x = game:GetService", shown())
		checkCaret(made, "before the rest")
		made.Tap(Key.Tab)
		assert(box.Text == "x = game:GetService()" and box.CursorPosition == 21, "Tab, with brackets")
		assert(shown() == box.Text and #made.Suggestions() == 0 and picked[1] == "GetService")
		checkCaret(made, "after the pick")

		made = open(bench, look, "local p = game:Get\nprint(p)")
		box = made.Box
		made.Move(19)
		made.Type("S")
		made.Tap(Key.Return)
		assert(box.Text == "local p = game:GetService()\nprint(p)" and box.CursorPosition == 27, "Enter")

		made = open(bench, look, "x = game:GetServic")
		made.Type("e")
		made.Tap(Key.Return)
		assert(made.Box.Text == "x = game:GetService\n", "a word that is there in full takes no Enter")

		-- The arrow keys choose, the caret stays, and the rest changes
		made = open(bench, look, "game:")
		made.Type("Get")
		local before = shown()
		assert(#made.Suggestions() == 3 and before == "game:GetService", before)
		made.Tap(Key.Down)
		bench.World:run(0.2)
		assert(shown() == "game:GetChildren" and made.Box.CursorPosition == 9, shown())
		local row
		for _, object in bench.Layer:GetDescendants() do
			if object.Name == "Suggestion" and object.Label.Text == "GetAttribute" then
				row = object
			end
		end
		client:click(row)
		bench.World:run(0.2)
		assert(made.Box.Text == "game:GetAttribute()", made.Box.Text)
		assert(client:focused() == made.Box and made.Box.CursorPosition == 19, "a click keeps the focus")

		made = open(bench, look, "game:Ge", { Settings = { InlineSuggestions = false } })
		made.Type("t")
		assert(#made.Suggestions() == 3 and shown() == "game:Get", "the list without the rest")
		made = open(bench, look, "game:Ge", { Settings = { SuggestWhileTyping = false } })
		made.Type("t")
		assert(#made.Suggestions() == 0, "nothing until it is asked for")
		made.Tap(Key.Space, Key.LeftControl)
		assert(#made.Suggestions() == 3 and made.Box.Text == "game:Get", made.Box.Text)
		made.Tap(Key.Escape)

		-- A phone's keyboard puts in whole words
		made = open(bench, look, "x:")
		bench.World:insertText(client.side, "Get")
		bench.World:step()
		assert(#made.Suggestions() == 3, "several letters at once")
	end)
end)

test("a suggestion in an empty editor takes the place of the placeholder", function()
	local bench = onComputer()
	eachLook(function(look)
		local made = open(bench, look, "", {
			Placeholder = 'print("Hello")',
			Complete = function()
				return { From = 1, Items = { { Label = "assert", Kind = "Function" } } }
			end,
		})
		assert(made.Box.TextTransparency == 0, "the placeholder shows")
		made.Tap(Key.Space, Key.LeftControl)
		assert(#made.Suggestions() == 1 and made.Box.Text == "")
		assert(string.find(made.All("Highlighted")[1].Text, "assert", 1, true))
		assert(made.Box.TextTransparency == 1 and #made.All("Caret") == 1, "only one of the two shows")
		checkCaret(made, look)
		made.Tap(Key.Escape)
		bench.World:run(0.5) -- Escape takes the focus as well, and a press on the list may be why it is gone
		assert(made.Box.TextTransparency == 0 and #made.All("Caret") == 0, "and comes back")
	end)
end)

test("the list and the caret follow the text when its size or place changes", function()
	local bench = onComputer()
	eachLook(function(look)
		local made = open(bench, look, string.rep("x = 1\n", 11) .. "game:Ge", nil, 14)
		made.Type("t")
		local function check(what: string)
			made.World:run(0.1)
			checkCaret(made, what)
			local list
			for _, object in bench.Layer:GetChildren() do
				if object.Name == "Suggestions" and object.Visible then
					list = object
				end
			end
			local place = made.Client:caretPlace(made.Box, #made.Box.Text - 2)
			local top, bottom = list.AbsolutePosition.Y, list.AbsolutePosition.Y + list.AbsoluteSize.Y
			local line = place.Position.Y
			assert(
				near(top, line + place.Height + 2) or near(bottom, line - 2),
				`{what}: the list is from {top} to {bottom}, the line at {line}`
			)
		end
		check("before")
		made.Client:run(function()
			made.TextSize:set(22)
		end)
		check("larger")
		made.Client:run(function()
			made.Editor.Container.Position += UDim2.fromOffset(30, 40)
		end)
		check("moved")
	end)
end)

test("Backspace erases a whole indent, and more the longer it is held", function()
	local made = open(onComputer(), "Panel", "      x")
	local box = made.Box
	made.Move(7)
	made.Tap(Key.Backspace)
	assert(box.Text == "    x" and box.CursorPosition == 5, "to the level before")
	made.Tap(Key.Backspace)
	assert(box.Text == "x" and box.CursorPosition == 1)
	made = open(onComputer(), "Panel", "a   b")
	made.Move(5)
	made.Tap(Key.Backspace)
	assert(made.Box.Text == "a  b", "only at the start of a line")

	made = open(onComputer(), "Panel", "local value = abc + defgh")
	box = made.Box
	local client, world = made.Client, made.World
	client:pressKey(Key.Backspace)
	assert(box.Text == "local value = abc + defg")
	world:run(0.85)
	client:repeatKey(Key.Backspace)
	assert(box.Text == "local value = abc + de", box.Text)
	world:run(1.2)
	client:repeatKey(Key.Backspace)
	assert(box.Text == "local value = abc + ", box.Text)
	client:releaseKey(Key.Backspace)
	made.Tap(Key.Backspace)
	assert(box.Text == "local value = abc +", box.Text)

	-- Characters of several bytes go as a whole
	for length = 1, 9 do
		made = open(onComputer(), "Panel", 'x = "日本語' .. string.rep("a", length))
		client:pressKey(Key.Backspace)
		for _, pause in { 0.85, 0.1, 0.6, 0.1 } do
			world:run(pause)
			client:repeatKey(Key.Backspace)
			assert(utf8.len(made.Box.Text), `half a character is left of {length}`)
		end
		client:releaseKey(Key.Backspace)
	end
end)

test("Tab and Shift+Tab move selected lines, and Ctrl+/ comments them", function()
	eachLook(function(look)
		local made = open(onComputer(), look, "a\nb\nc")
		local box = made.Box
		made.Move(4, 1)
		made.Tap(Key.Tab)
		assert(box.Text == "    a\n    b\nc", box.Text)
		assert(box.SelectionStart == 1 and box.CursorPosition == 12, "they stay selected")
		checkSelection(made, look)
		made.Tap(Key.Tab, Key.LeftShift)
		assert(box.Text == "a\nb\nc" and box.SelectionStart == 1 and box.CursorPosition == 4, box.Text)
		made.Tap(Key.Slash, Key.LeftControl)
		assert(box.Text == "-- a\n-- b\nc", box.Text)

		made = open(onComputer(), look, "        x = 1")
		made.Move(11)
		made.Tap(Key.Tab, Key.LeftShift)
		assert(made.Box.Text == "    x = 1" and made.Box.CursorPosition == 7)
		made.Tap(Key.Tab)
		assert(made.Box.Text == "    x     = 1" and made.Box.CursorPosition == 11)
	end)
end)

test("undo and redo take back words, and what the editor added with them", function()
	eachLook(function(look)
		local made = open(onComputer(), look, "")
		local box = made.Box
		local function undo()
			made.Tap(Key.Z, Key.LeftControl)
		end
		made.Type("local x")
		undo()
		assert(box.Text == "local ", box.Text)
		undo()
		undo()
		assert(box.Text == "" and made.Text:get() == "", box.Text)
		made.Tap(Key.Y, Key.LeftControl)
		assert(box.Text == "local", box.Text)
		made.Tap(Key.Z, Key.LeftSuper, Key.LeftShift)
		assert(box.Text == "local ", "also with the keys of a Mac")

		made = open(onComputer(), look, "if x then")
		made.Tap(Key.Return)
		undo()
		assert(made.Box.Text == "if x then", "one step for the line and its end")
		made.Type(" f(")
		undo()
		assert(made.Box.Text == "if x then f", made.Box.Text)

		made.Client:run(function()
			made.Editor.Replace("all new")
		end)
		made.World:step()
		assert(made.Text:get() == "all new")
		undo()
		assert(made.Box.Text == "if x then f", "as Beautify is taken back")

		-- Another script, whose tabs are turned into spaces, has nothing to undo
		made.Client:run(function()
			made.Text:set("if x then\n\tother()\nend")
		end)
		made.World:step()
		undo()
		assert(made.Box.Text == "if x then\n    other()\nend", made.Box.Text)
	end)
end)

test("undo and redo have a way without keys, which tells whether there is something to take back", function()
	eachLook(function(look)
		local lines = string.rep("x = 1\n", 100)
		local made = open(onComputer(), look, lines .. "last")
		local client, editor = made.Client, made.Editor
		local scroller = made.Box:FindFirstAncestorWhichIsA("ScrollingFrame")
		assert(not editor.CanUndo:get() and not editor.CanRedo:get())
		made.Type("!")
		assert(editor.CanUndo:get() and not editor.CanRedo:get())
		-- A press on a button takes the focus, and then someone may scroll somewhere else
		client:run(function()
			made.Box:ReleaseFocus()
			scroller.CanvasPosition = Vector2.zero
			editor.Undo()
		end)
		made.World:step()
		assert(made.Box.Text == lines .. "last" and made.Text:get() == made.Box.Text)
		assert(not editor.CanUndo:get() and editor.CanRedo:get())
		assert(scroller.CanvasPosition.Y > 500, "it shows what changed")
		client:run(editor.Redo)
		made.World:step()
		assert(made.Box.Text == lines .. "last!" and not editor.CanRedo:get())
	end)
end)

test("history, caret and scroll position belong to the script that is open", function()
	local bench = onComputer()
	local long = string.rep("x = 1\n", 150)
	eachLook(function(look)
		local State = bench.Kits[look].State
		local first, second = {}, {}
		local document = State.value(first)
		local made = open(bench, look, long, { Document = document })
		made.Type("ab")
		local scroller = made.Box:FindFirstAncestorWhichIsA("ScrollingFrame")
		local place, caret = scroller.CanvasPosition, made.Box.CursorPosition
		assert(place.Y > 1000)

		-- An editor that is made later for the same script goes on where this one was
		made = open(bench, look, long .. "ab", { Document = document, StaysUnfocused = true })
		scroller = made.Box:FindFirstAncestorWhichIsA("ScrollingFrame")
		assert(scroller.CanvasPosition == place, `{scroller.CanvasPosition}, not {place}`)
		assert(first.Cursor == caret)
		made.Move(caret)
		made.Tap(Key.Z, Key.LeftControl)
		assert(made.Box.Text == long, "it can still be undone")
		made.Tap(Key.Y, Key.LeftControl)

		-- Another script starts at its top, whichever of the two is told first
		made.Client:run(function()
			document:set(second)
			made.Text:set(long .. long)
		end)
		made.World:run(0.1)
		assert(scroller.CanvasPosition == Vector2.zero, `{scroller.CanvasPosition}`)
		assert(made.Box.CursorPosition == 1)
		made.Tap(Key.Z, Key.LeftControl)
		assert(made.Box.Text == long .. long, "there is nothing to undo")
		-- also when it has the same code
		made.Type("9")
		made.Tap(Key.Backspace)
		made.Client:run(function()
			document:set({})
		end)
		made.World:run(0.1)
		made.Tap(Key.Z, Key.LeftControl)
		assert(made.Box.Text == long .. long, "the other script's 9 stays away")
	end)
end)

test("Ctrl+Enter runs the code and changes nothing", function()
	local bench = onComputer()
	eachLook(function(look)
		local ran = {}
		local made
		local source = "local a = 1\nprint(a)\nprint(2)"
		made = open(bench, look, source, {
			OnRun = function()
				table.insert(ran, made.Text:get())
			end,
		})
		local box = made.Box
		made.Move(21, 13)
		made.Tap(Key.Return, Key.LeftControl)
		assert(box.Text == source and #ran == 1 and ran[1] == source, box.Text)
		assert(box.CursorPosition == 21 and box.SelectionStart == 13, "what is selected still is")
		checkSelection(made, look)
		made.Move(12)
		made.Tap(Key.Return, Key.LeftControl)
		assert(box.Text == source and box.CursorPosition == 12 and #ran == 2)
		made.Tap(Key.Z, Key.LeftControl)
		assert(box.Text == source, "that is no step")

		-- It doesn't pick a suggestion either
		made.Move(#source + 1)
		made.Type("\ngame:GetS")
		assert(#made.Suggestions() == 1)
		made.Tap(Key.Return, Key.LeftControl)
		assert(box.Text == source .. "\ngame:GetS" and ran[3] == box.Text, box.Text)
		assert(#made.Suggestions() == 0, "and the list is gone")
		made.Type("e")
		made.Tap(Key.F5)
		assert(#ran == 4 and #made.Suggestions() == 0)

		-- A line break that is pasted isn't Enter
		made.Client:pressKey(Key.LeftControl)
		made.Client:pressKey(Key.V)
		made.World:insertText(made.Client.side, "\n")
		made.World:step()
		made.Client:releaseKey(Key.V)
		made.Client:releaseKey(Key.LeftControl)
		assert(string.sub(box.Text, -1) == "\n", box.Text)
	end)
end)

test("other code keeps the line that the caret is on", function()
	eachLook(function(look)
		local made = open(onComputer(), look, string.rep("x = 1\n", 100))
		local scroller = made.Box:FindFirstAncestorWhichIsA("ScrollingFrame")
		local replaced = string.rep("  x = 2\n", 100)
		made.Move(1 + 6 * 50 + 3)
		made.Client:run(function()
			made.Editor.Replace(replaced)
		end)
		made.World:run(0.1)
		assert(made.Box.CursorPosition == 1 + 8 * 50 + 3, made.Box.CursorPosition)
		checkCaret(made, look)

		-- After a press on a button there is no caret, and nothing scrolls
		made.Client:run(function()
			made.Box:ReleaseFocus()
		end)
		made.World:run(0.1)
		local place = scroller.CanvasPosition
		assert(place.Y > 200)
		made.Client:run(function()
			made.Editor.Replace(string.rep("x = 3\n", 100))
		end)
		made.World:run(0.1)
		assert(scroller.CanvasPosition == place, `{scroller.CanvasPosition}, not {place}`)
		assert(#made.All("CurrentLine") == 0, "no line is marked without the focus")
	end)
end)

---------------------------------------------------------------------------------------------------- colours

test("code of any length has colours and numbers around what is in view", function()
	local lines = {}
	for index = 1, 3000 do
		lines[index] = `local value{index} = {index}`
	end
	eachLook(function(look)
		local made = open(onComputer(), look, table.concat(lines, "\n"))
		made.Move(1)
		local label, numbers = made.All("Highlighted")[1], made.All("LineNumbers")[1]
		assert(
			string.find(label.Text, "<font", 1, true) and string.find(label.Text, "value1<", 1, true) == nil
		)
		assert(string.find(label.Text, "value1 ", 1, true), string.sub(label.Text, 1, 100))
		assert(not string.find(label.Text, "value2000", 1, true), "only around the lines in view")
		made.Client:run(function()
			made.Editor.GoTo(2000)
		end)
		made.World:step()
		checkCaret(made, look)
		assert(string.find(label.Text, "value2000 ", 1, true) and string.find(numbers.Text, "2000", 1, true))
		assert(not string.find(label.Text, "value1 ", 1, true))
		-- The coloured line and its number are where the box has the line
		local first = tonumber(string.match(label.Text, "value(%d+)"))
		local lineHeight = made.Client:caretPlace(made.Box, 1).Height
		local place = made.Client:caretPlace(made.Box, made.Box.CursorPosition).Position
		assert(near(label.AbsolutePosition.Y + (2000 - first) * lineHeight, place.Y))
		assert(
			near(
				numbers.AbsolutePosition.Y + (2000 - tonumber(string.match(numbers.Text, "%d+"))) * lineHeight,
				place.Y
			)
		)

		-- Far down, the code gets much shorter in lines, as when it is minified
		made.Client:run(function()
			made.Editor.Replace(string.rep("x = 1 ", 5000) .. "local last = 1")
		end)
		made.World:step()
		assert(made.Box.CursorPosition == 1, "it was at the start of a line")
		made.Move(#made.Box.Text + 1)
		-- Pixels that a character is wide are only known so well, which adds up over 30000 of them.
		checkCaret(made, "at the end of one long line", 5)
		assert(string.find(label.Text, "last", 1, true), "the characters in view are coloured")
	end)
end)

test("indent guides run through their blocks", function()
	eachLook(function(look)
		local made =
			open(onComputer(), look, "if x then\n    y()\n\n    if z then\n        w()\n    end\nend")
		local guides = made.All("IndentGuide")
		assert(#guides == 2, `{#guides} guides`)
		local lineHeight = made.Client:caretPlace(made.Box, 1).Height
		assert(near(guides[1].AbsoluteSize.Y, 5 * lineHeight), "through the blank line")
		assert(near(guides[2].AbsoluteSize.Y, lineHeight))
		assert(
			near(guides[2].AbsolutePosition.X, made.Client:caretPlace(made.Box, 1 + #"if x").Position.X),
			"at a level"
		)
		made = open(onComputer(), look, "do\n    y()\nend", { Settings = { IndentGuides = false } })
		assert(#made.All("IndentGuide") == 0, "the switch")
	end)
end)

test("code that can only be read has colours, and takes no keys", function()
	local made = open(onComputer(), "Panel", "print(1)")
	local bench = onComputer()
	bench.Close()
	local world, client = bench.World, bench.Client
	client:run(function()
		local scope = bench.Scopes.Panel.new()
		made.Editor = bench.Editor(scope, bench.Kits.Panel, {
			Text = bench.Kits.Panel.State.value("local x = 1"),
			ReadOnly = true,
			Overlay = bench.Layer,
			Props = { Size = UDim2.fromOffset(300, 100), Parent = bench.Layer },
		})
		bench.Close = function()
			client:run(function()
				scope:Destroy()
			end)
			bench.Close = nil
		end
	end)
	world:run(0.1)
	client:click(made.Editor.Box)
	client:tapKey(Key.Tab)
	assert(made.Editor.Box.Text == "local x = 1" and client:focused() == nil)
	assert(string.find(made.Editor.Container:FindFirstChild("Highlighted", true).Text, "<font", 1, true))
end)

test("nothing went wrong", function()
	local bench = onComputer()
	if bench.Close then
		bench.Close()
	end
	bench.World:assertNoErrors({ allowWarnings = true })
	bench.World:shutdown()
end)

Harness.finish()
