--[[
	The command bar on a real client and server: what is typed, what the keys do, what it says
	back, how a line is sent, and how it fits on each kind of screen.
]]

local Harness = require("./Harness")

local Types = Harness.types
local Enum, Vector2 = Types.Enum, Types.Vector2
local test = Harness.test

local OWNER = 1
local PHONE, SIDEWAYS = Vector2.new(390, 844), Vector2.new(844, 390)

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what or "value"}: expected {expected}, got {value}`, 2)
	end
end

--- A bar on the screen of the owner, with ways to look at it and use it. Bob and Bonnie are there.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		configure = options.configure,
		viewport = options.viewport,
		platform = options.platform,
	})
	world:bootServer()
	local ann = world:addPlayer({ Name = "ann_dev", UserId = OWNER, DisplayName = "Ann" })
	local others = {
		Bob = world:addPlayer({ Name = "bob99", UserId = 2, DisplayName = "Bob" }),
		Bonnie = world:addPlayer({ Name = "Bonnie", UserId = 3 }),
	}
	for index = 1, options.crowd or 0 do
		world:addPlayer({ Name = `Extra{index}`, UserId = 1000 + index })
	end
	local client = world:bootClient(ann)
	world:run(1)

	local bar = { world = world, client = client, others = others, owner = ann }

	--- A client module by its path, such as "Stores/Runner".
	function bar.get(path)
		local module = world.game.ReplicatedStorage.Keystone.Client
		for name in string.gmatch(path, "[^/]+") do
			module = module[name]
		end
		return client:require(module)
	end
	function bar.layer(name)
		return client:gui():FindFirstChild(`Keystone{name}`)
	end
	function bar.root()
		return bar.layer("CommandBar").CommandBar
	end
	--- A part of the bar by its name.
	function bar.part(name)
		return assert(bar.root():FindFirstChild(name, true), `no {name} in the bar`)
	end
	function bar.box()
		return bar.part("Input")
	end
	--- Whether an object and everything around it is visible.
	function bar.shows(object)
		while object and object:IsA("GuiObject") do
			if not object.Visible then
				return false
			end
			object = object.Parent
		end
		return true
	end
	function bar.open()
		if client.side.platform == "touch" then
			client:click(bar.layer("Launcher"):FindFirstChild("Commands", true))
		else
			client:tapKey(Enum.KeyCode.Semicolon)
		end
		world:run(0.5)
	end
	function bar.isOpen()
		return bar.get("Stores/Windows").BarOpen:get()
	end
	function bar.press(name)
		client:tapKey(Enum.KeyCode[name])
		world:run(0.05)
	end
	function bar.type(text)
		client:type(assert(client:focused(), "the bar has no focus"), text)
		world:run(0.05)
	end
	--- Replaces the whole line.
	function bar.write(text)
		client:set(bar.box(), "Text", "")
		world:run(0.05)
		bar.type(text)
	end
	function bar.text()
		return bar.box().Text
	end
	--- What the coloured text over the box says, without its markup.
	function bar.seen()
		return (
			string.gsub(string.gsub(bar.part("Ink").Text, "<[^>]+>", ""), "&(%w+);", {
				amp = "&",
				lt = "<",
				gt = ">",
				quot = '"',
				apos = "'",
			})
		)
	end
	--- The names in the visible rows, from the top.
	function bar.rows()
		local list = bar.part("ListArea")
		local rows = {}
		for _, row in list:GetDescendants() do
			if row.Name == "Row" and bar.shows(row) then
				table.insert(rows, row)
			end
		end
		table.sort(rows, function(a, b)
			return a.AbsolutePosition.Y < b.AbsolutePosition.Y
		end)
		local names = {}
		for index, row in rows do
			names[index] = string.gsub(row:FindFirstChild("Name", true).Text, "<[^>]+>", "")
		end
		return names, rows
	end
	--- What the bar says about the line, put together.
	function bar.says()
		local readback = bar.part("Readback")
		local message = readback.Message
		if message.Visible then
			return message.Words.Text.Text
		end
		local words = { readback.Sentence.Lead.Text }
		for _, label in readback.Sentence.Chips:GetDescendants() do
			if label:IsA("TextLabel") and #label.Text > 1 and bar.shows(label) then
				table.insert(words, `({label.Text})`)
			end
		end
		table.insert(words, readback.Sentence.Rest.Text)
		return table.concat(words, " ")
	end
	function bar.isRed()
		return bar.shows(bar.part("Message").Mark)
	end
	function bar.toasts()
		local texts = {}
		for _, object in bar.layer("Toasts"):GetDescendants() do
			if object:IsA("TextLabel") and object.Name == "Text" then
				table.insert(texts, object.Text)
			end
		end
		return texts
	end
	function bar.speedOf(player)
		return player.Character.Humanoid.WalkSpeed
	end
	return bar
end

--------------------------------------------------------------------------------------------- opening

test("the key opens the bar ready to type, and is not typed", function()
	local bar = start()
	expect(bar.root().Visible, false, "visible before")
	bar.client:tapKey(Enum.KeyCode.Semicolon)
	bar.world:run(0.05)
	expect(bar.client:focused(), bar.box(), "focus")
	expect(bar.text(), "")
	expect(bar.root().Visible, true, "visible")
end)

test("Escape closes the bar and gives the keyboard back", function()
	local bar = start()
	bar.open()
	bar.press("Escape")
	bar.world:run(0.5)
	expect(bar.isOpen(), false, "open")
	expect(bar.client:focused(), nil, "focus")
	expect(bar.root().Visible, false, "visible")
end)

test("a press beside the bar closes it, one inside does not and keeps the focus", function()
	local bar = start()
	bar.open()
	bar.client:click(bar.part("Hints"))
	bar.world:run(0.1)
	expect(bar.isOpen(), true, "open after a press inside")
	expect(bar.client:focused(), bar.box(), "focus after a press inside")
	bar.client:click(Vector2.new(20, 600))
	bar.world:run(0.1)
	expect(bar.isOpen(), false, "open after a press outside")
	expect(bar.client:focused(), nil, "focus after a press outside")
end)

test("the button that opened the bar closes it", function()
	local bar = start()
	local button = bar.layer("Launcher"):FindFirstChild("Commands", true)
	bar.client:click(button)
	bar.world:run(0.5)
	expect(bar.isOpen(), true, "after the first press")
	bar.client:click(button)
	bar.world:run(0.5)
	expect(bar.isOpen(), false, "after the second press")
end)

test("other parts can open the bar with a command in it", function()
	local bar = start()
	bar.client:run(function()
		bar.get("Stores/Windows").OpenBar("kick ")
	end)
	bar.world:run(0.3)
	expect(bar.text(), "kick ")
	expect(bar.client:focused(), bar.box(), "focus")
	bar.type("bob")
	expect(bar.text(), "kick bob", "typing goes on at the end")
end)

---------------------------------------------------------------------------------------------- typing

test("the coloured text says what is typed, with a completion after it", function()
	local bar = start()
	bar.open()
	bar.type("kick bo")
	expect(string.sub(bar.seen(), 1, 7), "kick bo")
	assert(#bar.seen() > 7, "nothing suggested after the text")
	bar.write("kick bob <b>\"&amp;' é日本")
	expect(bar.seen(), "kick bob <b>\"&amp;' é日本", "markup and other alphabets")
end)

test("tabs are never typed, and pasted line breaks become spaces", function()
	local bar = start()
	bar.open()
	bar.client:set(bar.box(), "Text", "kick\tbob\nfor\r\nspam")
	bar.world:run(0.1)
	expect(string.find(bar.text(), "[\t\r\n]"), nil, "control characters")
	expect(string.gsub(bar.text(), "%s+", " "), "kick bob for spam")
	bar.write("ki")
	bar.client:set(bar.box(), "Text", "ki\t")
	bar.world:run(0.1)
	expect(bar.text(), "ki", "a tab from the key")
end)

test("the line stops at the limit, without half characters", function()
	local bar = start({
		configure = function(config)
			config.Limits.MaxInputLength = 50
		end,
	})
	local limit = bar.get("Stores/Session").Catalog:get().Interface.MaxInputLength
	bar.open()
	bar.client:set(bar.box(), "Text", "kick bob " .. string.rep("é", limit))
	bar.world:run(0.1)
	assert(#bar.text() <= limit, `{#bar.text()} bytes`)
	assert(utf8.len(bar.text()), "cut through a character")
end)

test("a long line scrolls so that the caret stays in view, over the same character", function()
	local bar = start()
	bar.open()
	bar.type("kick bob " .. string.rep("because of it ", 10))
	bar.world:run(0.3)
	local view, caret, ink = bar.part("Placeholder").Parent, bar.part("Caret"), bar.part("Ink")
	local left, right = view.AbsolutePosition.X, view.AbsolutePosition.X + view.AbsoluteSize.X
	assert(caret.AbsolutePosition.X > left and caret.AbsolutePosition.X < right, "caret out of view")
	expect(ink.AbsolutePosition.X, bar.box().AbsolutePosition.X, "the box and the text over it")
	assert(ink.AbsolutePosition.X < left, "did not scroll")
	-- The box has room for the caret behind its text, and the suggestion after that is not typed.
	local finish = bar.box().AbsolutePosition.X + bar.box().AbsoluteSize.X - 24
	assert(
		math.abs(caret.AbsolutePosition.X - finish) < 14,
		`the caret is at {caret.AbsolutePosition.X}, the text ends at {finish}`
	)

	bar.client:set(bar.box(), "CursorPosition", 1)
	bar.world:run(0.3)
	assert(math.abs(caret.AbsolutePosition.X - left) < 3, "caret is not at the start")
	assert(math.abs(ink.AbsolutePosition.X - left) < 3, "did not scroll back")
end)

test("the caret fades in and out, and is solid while something is typed", function()
	local bar = start()
	bar.open()
	local caret = bar.part("Caret")
	local least, most, jump, last = 1, 0, 0, caret.BackgroundTransparency
	for _ = 1, 150 do
		bar.world:step(1 / 60)
		local now = caret.BackgroundTransparency
		least, most, jump = math.min(least, now), math.max(most, now), math.max(jump, math.abs(now - last))
		last = now
	end
	expect(least, 0, "solid")
	expect(most, 1, "gone")
	assert(jump < 0.2, `it jumps by {jump}`)
	for _ = 1, 12 do
		bar.type("a")
		bar.world:run(0.2)
		expect(caret.BackgroundTransparency, 0, "while typing")
	end
	bar.world:assertNoErrors()
end)

test("selected text is marked", function()
	local bar = start()
	bar.open()
	bar.type("kick bob")
	bar.client:set(bar.box(), "SelectionStart", 1)
	bar.world:run(0.1)
	local width = bar.part("Selection").AbsoluteSize.X
	assert(width > 40 and width <= bar.part("Ink").TextBounds.X, `{width} pixels`)
end)

test("text in the middle of the line is edited where the caret is", function()
	local bar = start()
	bar.open()
	bar.type("kick bob spam")
	bar.client:set(bar.box(), "CursorPosition", 6)
	bar.world:run(0.1)
	bar.type("x")
	expect(bar.text(), "kick xbob spam")
	expect(bar.box().CursorPosition, 7, "caret")
end)

--------------------------------------------------------------------------------------- what keys do

test("Tab completes, and a comma right after goes on with the list", function()
	local bar = start()
	bar.open()
	bar.type("kic")
	bar.press("Tab")
	expect(bar.text(), "kick ")
	bar.type("bob")
	bar.press("Tab")
	expect(bar.text(), "kick bob99 ")
	bar.type(",bon")
	expect(bar.text(), "kick bob99,bon")
	bar.press("Tab")
	expect(bar.text(), "kick bob99,Bonnie ")
	expect(bar.box().CursorPosition, #bar.text() + 1, "caret")
end)

test(
	"the caret goes along with what a key fills in, also when Roblox moves its own a moment later",
	function()
		local bar = start()
		bar.open()
		bar.type("speed bob 30")
		bar.press("Return")
		bar.world:run(0.5)
		bar.open()
		for index, wait in { 0, 0.02, 0.08, 0.03 } do
			local key = if index == 2 then "Up" elseif index == 4 then "Right" else "Tab"
			bar.write("kic")
			bar.world:run(0.5)
			local old = bar.part("Caret").Position.X.Offset
			bar.press(key)
			if wait > 0 then
				bar.world:run(wait)
			end
			bar.client:placeCaret(bar.box(), 4)
			bar.world:run(0.6)
			local text = bar.text()
			expect(text, if key == "Up" then "speed bob 30" else "kick ", `what {key} fills in`)
			expect(bar.box().CursorPosition, #text + 1, `where {key} leaves the caret after {wait} s`)
			if key ~= "Up" then
				assert(bar.part("Caret").Position.X.Offset > old + 5, `the drawn caret stayed after {wait} s`)
			end
			-- Then it is the player's again.
			bar.client:placeCaret(bar.box(), 2)
			bar.world:run(0.3)
			expect(bar.box().CursorPosition, 2, "a caret that the player moved")
		end
		-- Also at once, when they are quicker than that.
		bar.write("kic")
		bar.press("Tab")
		bar.press("Left")
		bar.world:run(0.4)
		expect(bar.box().CursorPosition, 5, "one to the left of the end")
	end
)

test("Right at the end of the line completes, and elsewhere only moves the caret", function()
	local bar = start()
	bar.open()
	bar.type("kic")
	bar.client:set(bar.box(), "CursorPosition", 2)
	bar.world:run(0.05)
	bar.press("Right")
	expect(bar.text(), "kic")
	bar.client:set(bar.box(), "CursorPosition", 4)
	bar.world:run(0.05)
	bar.press("Right")
	expect(bar.text(), "kick ")
end)

test("Enter finishes a word that can't run yet, and runs a line that can", function()
	local bar = start()
	bar.open()
	bar.type("spee")
	bar.press("Return")
	expect(bar.text(), "speed ")
	expect(bar.isOpen(), true, "open")
	expect(bar.client:focused(), bar.box(), "focus")
	bar.type("bob 40")
	bar.press("Return")
	bar.world:run(0.5)
	expect(bar.speedOf(bar.others.Bob), 40, "speed")
	expect(bar.isOpen(), false, "open")
	expect(#bar.toasts(), 1, "toasts")
end)

test("a misspelled command is put right by Tab or Enter, and not run by it", function()
	for _, key in { "Tab", "Return" } do
		local bar = start()
		bar.open()
		bar.type("spede bob 40")
		expect(bar.rows()[1], "speed", "first suggestion")
		bar.press(key)
		expect(bar.text(), "speed bob 40", key)
		expect(bar.isOpen(), true, "open")
		bar.world:run(0.5)
		expect(bar.speedOf(bar.others.Bob), 16, "speed before it was run")
		bar.press("Return")
		bar.world:run(0.5)
		expect(bar.speedOf(bar.others.Bob), 40, "speed")
		bar.world:assertNoErrors()
	end
end)

test("Enter never picks someone for an empty word, and says what is missing", function()
	local bar = start()
	bar.open()
	bar.type("kick ")
	expect(bar.isRed(), false, "red while typing")
	bar.press("Return")
	expect(bar.text(), "kick ")
	expect(bar.isRed(), true, "red after trying")
	assert(string.find(bar.says(), "players"), bar.says())
	bar.type("b")
	expect(bar.isRed(), false, "red after typing on")
end)

test("the arrow keys choose a row, which Tab and Enter accept", function()
	local bar = start()
	bar.open()
	bar.type("speed bo")
	local names = bar.rows()
	assert(#names >= 2, "expected both players")
	bar.press("Down")
	local caret = bar.box().CursorPosition
	expect(caret, 9, "the caret stays")
	local ghost = string.sub(bar.seen(), 9)
	bar.press("Return")
	expect(bar.text(), "speed bob99 ", "accepted")
	expect(ghost, "b99", "what was shown after the text")

	bar.write("speed bo")
	bar.press("Down")
	bar.press("Up")
	bar.press("Tab")
	expect(bar.text(), "speed Bonnie ", "back on the first")
end)

test("the hint of an empty line makes room for the row that is chosen", function()
	local bar = start()
	bar.open()
	local hint = bar.part("Placeholder")
	assert(hint.Visible, "the hint is missing")
	bar.press("Down")
	bar.press("Down")
	assert(string.find(bar.seen(), "%a"), "the chosen row isn't shown in the line")
	assert(not hint.Visible, "the hint and the row are written over each other")
	bar.type("k")
	assert(not hint.Visible, "the hint is over what is typed")
end)

test("holding an arrow key goes on through the rows, and stops when it is let go", function()
	local bar = start({ crowd = 20 })
	bar.open()
	bar.type("speed ")
	local selected = function()
		return bar.get("Stores/Windows").BarText:get(), bar.seen()
	end
	local first = bar.rows()
	assert(#first >= 5, "expected a long list")
	bar.client:pressKey(Enum.KeyCode.Down)
	bar.world:run(0.2)
	local _, once = selected()
	bar.world:run(1.2)
	local _, held = selected()
	assert(once ~= held, "it doesn't go on")
	assert(bar.rows()[1] ~= first[1], "the list doesn't scroll along")
	bar.client:releaseKey(Enum.KeyCode.Down)
	bar.world:run(0.1)
	local _, released = selected()
	bar.world:run(1)
	expect(select(2, selected()), released, "after letting go")
	-- Back up, it stays at the line instead of going on to earlier commands.
	bar.client:pressKey(Enum.KeyCode.Up)
	bar.world:run(5)
	bar.client:releaseKey(Enum.KeyCode.Up)
	expect(bar.text(), "speed ")
	bar.press("Down")
	bar.press("Tab")
	expect(bar.text(), `speed {first[1]} `, "the first row")
	bar.world:assertNoErrors()
end)

test("holding Up goes back through earlier lines, and Down to what was typed", function()
	local bar = start()
	for speed = 20, 26 do
		bar.open()
		bar.type(`speed bob {speed}`)
		bar.press("Return")
		bar.world:run(0.4)
	end
	bar.open()
	bar.type("ju")
	bar.client:pressKey(Enum.KeyCode.Up)
	bar.world:run(2)
	bar.client:releaseKey(Enum.KeyCode.Up)
	expect(bar.text(), "speed bob 20")
	bar.client:pressKey(Enum.KeyCode.Down)
	bar.world:run(2)
	bar.client:releaseKey(Enum.KeyCode.Down)
	expect(bar.text(), "ju", "draft")
	bar.world:assertNoErrors()
end)

test("the pointer over a row changes nothing about Enter", function()
	local bar = start()
	bar.open()
	bar.type("speed bo")
	local _, rows = bar.rows()
	bar.client:hover(rows[2])
	bar.world:run(0.1)
	bar.press("Return")
	expect(bar.text(), "speed Bonnie ")
end)

test("a press on a row accepts it", function()
	local bar = start()
	bar.open()
	bar.type("speed bo")
	local _, rows = bar.rows()
	bar.client:click(rows[2])
	bar.world:run(0.1)
	expect(bar.text(), "speed bob99 ")
	expect(bar.client:focused(), bar.box(), "focus")
	bar.type("30")
	expect(bar.text(), "speed bob99 30")
end)

test("Up brings back earlier lines, and Down the one that was being typed", function()
	local bar = start()
	for _, line in { "speed bob 20", "speed bob 30" } do
		bar.open()
		bar.type(line)
		bar.press("Return")
		bar.world:run(0.5)
	end
	bar.open()
	bar.type("ju")
	bar.press("Up")
	expect(bar.text(), "speed bob 30")
	bar.press("Up")
	expect(bar.text(), "speed bob 20")
	bar.press("Up")
	expect(bar.text(), "speed bob 20", "stops at the first")
	bar.press("Down")
	bar.press("Down")
	expect(bar.text(), "ju", "draft")
	expect(bar.box().CursorPosition, 3, "caret")
end)

test("a line that was closed without running it is still there", function()
	local bar = start()
	bar.open()
	bar.type("kick bob being rude")
	bar.press("Escape")
	bar.world:run(0.5)
	bar.open()
	expect(bar.text(), "")
	bar.press("Up")
	expect(bar.text(), "kick bob being rude")
end)

------------------------------------------------------------------------------------- what it says back

test("a person who comes into the line never covers what is said after them", function()
	local bar = start()
	bar.open()
	bar.type("speed bo")
	bar.world:run(1)
	bar.press("Down")
	bar.press("Tab")
	local seen = false
	for _ = 1, 30 do
		bar.world:run(1 / 60)
		local sentence = bar.part("Readback").Sentence
		local rest = sentence.Rest.AbsolutePosition.X
		for _, place in sentence.Chips:GetChildren() do
			if place.Name == "Place" then
				for _, chip in place:GetChildren() do
					local right = chip.AbsolutePosition.X + chip.AbsoluteSize.X
					assert(right <= rest + 1, `it covers {right - rest} pixels`)
					seen = seen or chip.AbsoluteSize.X > 20
				end
			end
		end
	end
	assert(seen, "nobody came in")
	bar.world:assertNoErrors()
end)

test("the bar says who and what a line is for", function()
	local bar = start()
	bar.open()
	bar.type("speed bob,me 40")
	bar.world:run(0.3)
	expect(bar.says(), "Speed (Bob) (You) speed: 40")
	assert(bar.shows(bar.part("RunHint")), "no hint for Enter")
	bar.write("speed bob")
	bar.world:run(0.3)
	assert(not bar.shows(bar.part("RunHint")), "a hint for Enter before the line can run")
end)

test("many people are counted", function()
	local bar = start({ crowd = 20 })
	bar.open()
	bar.type("speed all 40")
	bar.world:run(0.3)
	assert(string.find(bar.says(), "^Speed 23 people "), bar.says())
	assert(string.find(bar.says(), "(+", 1, true), bar.says())
end)

test("someone without commands is told so", function()
	local bar = start()
	bar.client:run(function()
		local Session = bar.get("Stores/Session")
		local catalog = table.clone(Session.Catalog:get())
		catalog.Commands = {}
		Session.Catalog:set(catalog)
	end)
	bar.open()
	expect(bar.says(), "Your role has no commands.")
	expect(bar.isRed(), false, "red")
end)

test("the arguments are listed with help for the one at the caret", function()
	local bar = start()
	bar.open()
	bar.type("speed bob ")
	bar.world:run(0.2)
	local help = bar.part("Help").Text
	assert(string.find(help, "0 to 500"), help)
	assert(bar.shows(bar.part("Signature")), "hidden")
	bar.write("ju")
	bar.world:run(0.5)
	assert(not bar.shows(bar.part("Signature")), "still there without a command")
end)

test("a poll asks for the question and then each option", function()
	local bar = start()
	bar.open()
	local function helpFor(text)
		bar.write(text)
		bar.world:run(0.3)
		return bar.part("Help").Text
	end
	local function marked()
		local names = {}
		for _, label in bar.part("Names"):GetChildren() do
			if label:IsA("TextLabel") then
				table.insert(names, { label.LayoutOrder, label.Text })
			end
		end
		table.sort(names, function(a, b)
			return a[1] < b[1]
		end)
		local texts = {}
		for _, entry in names do
			table.insert(texts, entry[2])
		end
		return table.concat(texts, " ")
	end
	assert(string.find(helpFor("poll "), "What to ask"), bar.part("Help").Text)
	expect(marked(), "question [option 1] [option 2]")
	helpFor("poll Which map?")
	bar.client:tapKey(Enum.KeyCode.Tab)
	bar.world:run(0.3)
	expect(bar.box().Text, "poll Which map? | ")
	assert(string.find(bar.part("Help").Text, "Something to vote for"), bar.part("Help").Text)
	bar.type("Desert")
	bar.client:tapKey(Enum.KeyCode.Tab)
	bar.type("Forest")
	bar.world:run(0.3)
	expect(bar.box().Text, "poll Which map? | Desert | Forest")
	expect(marked(), "question [option 1] [option 2] [option 3]")
	bar.client:tapKey(Enum.KeyCode.Return)
	bar.world:run(1)
	local poll = bar.get("Stores/Poll").Current:get()
	assert(poll, "there is no poll")
	expect(poll.Question, "Which map?")
	expect(table.concat(poll.Options, ","), "Desert,Forest")
	bar.world:assertNoErrors()
end)

test("people who leave and join are followed, and the chosen row stays", function()
	local bar = start()
	bar.open()
	bar.type("speed b")
	bar.press("Down")
	local before = bar.rows()
	bar.world:addPlayer({ Name = "Bart", UserId = 44 })
	bar.world:run(0.6)
	local after = bar.rows()
	assert(#after > #before, "the new player is missing")
	local chosen = before[2]
	bar.press("Return")
	local accepted = if string.find(chosen, "Bonnie") then "speed Bonnie " else "speed bob99 "
	expect(bar.text(), accepted)
end)

--------------------------------------------------------------------------------------------- running

test("Enter hides the bar before the server has answered", function()
	local bar = start()
	bar.open()
	bar.type("speed bob 40")
	bar.client:tapKey(Enum.KeyCode.Return)
	expect(bar.isOpen(), false, "open")
	bar.world:run(0.6)
	expect(bar.speedOf(bar.others.Bob), 40, "speed")
	expect(#bar.toasts(), 1, "toasts")
	expect(bar.client:focused(), nil, "focus")
end)

test("an error is a toast, and Up brings the line back", function()
	local bar = start()
	bar.open()
	bar.type("unban 123456")
	bar.press("Return")
	bar.world:run(0.6)
	expect(bar.isOpen(), false, "open")
	expect(#bar.toasts(), 1, "toasts")
	bar.open()
	expect(bar.text(), "")
	bar.press("Up")
	expect(bar.text(), "unban 123456")
end)

test("the next line can be run while the server works on the first", function()
	local bar = start()
	bar.open()
	bar.type("speed bob 40")
	bar.client:tapKey(Enum.KeyCode.Return)
	bar.client:tapKey(Enum.KeyCode.Semicolon)
	bar.world:run(0.02)
	bar.type("speed bonnie 50")
	bar.press("Return")
	bar.world:run(0.6)
	expect(bar.speedOf(bar.others.Bob), 40, "first")
	expect(bar.speedOf(bar.others.Bonnie), 50, "second")
	expect(bar.isOpen(), false, "open")
end)

test("with Ctrl and Enter an error stays in the bar with the text", function()
	local bar = start()
	bar.open()
	bar.type("unban 123456")
	bar.client:pressKey(Enum.KeyCode.LeftControl)
	bar.press("Return")
	bar.client:releaseKey(Enum.KeyCode.LeftControl)
	bar.world:run(0.6)
	expect(bar.isOpen(), true, "open")
	expect(bar.text(), "unban 123456")
	expect(bar.isRed(), true, "red")
	expect(#bar.toasts(), 0, "toasts")
	expect(bar.client:focused(), bar.box(), "focus")
	bar.type("7")
	expect(bar.isRed(), false, "red after a change")
end)

test("after an error the commands that worked are not run again", function()
	local bar = start()
	bar.open()
	bar.type("speed bob 40 && unban 123456")
	bar.press("Return")
	bar.world:run(0.6)
	expect(bar.speedOf(bar.others.Bob), 40, "speed")
	expect(#bar.toasts(), 2, "toasts")
	bar.open()
	bar.press("Up")
	expect(bar.text(), "unban 123456")
end)

test("Ctrl and Enter keep the bar open for the next command", function()
	local bar = start()
	bar.open()
	bar.type("speed bob 40")
	bar.client:pressKey(Enum.KeyCode.LeftControl)
	bar.press("Return")
	bar.client:releaseKey(Enum.KeyCode.LeftControl)
	bar.world:run(0.5)
	expect(bar.speedOf(bar.others.Bob), 40, "speed")
	expect(bar.isOpen(), true, "open")
	expect(bar.text(), "")
	expect(bar.client:focused(), bar.box(), "focus")
end)

test("a theme picked with Ctrl and Enter leaves an empty bar", function()
	local bar = start()
	bar.open()
	bar.type("theme paper")
	bar.client:pressKey(Enum.KeyCode.LeftControl)
	bar.press("Return")
	bar.client:releaseKey(Enum.KeyCode.LeftControl)
	bar.world:run(0.6)
	expect(bar.isOpen(), true, "open")
	expect(bar.text(), "")
	bar.world:assertNoErrors()
end)

test("kicking a group asks first, but kicking people by name doesn't", function()
	local bar = start()
	local Questions = bar.get("Stores/Questions")
	for _, line in { "kick all", "kick bob,others", "kick -bonnie", "kick role:player", "ping && kick #2" } do
		bar.open()
		bar.write(line)
		bar.press("Return")
		bar.world:run(0.5)
		assert(Questions.Current:get(), `"{line}" didn't ask`)
		bar.press("Escape")
		bar.world:run(0.5)
		bar.press("Escape")
		bar.world:run(0.5)
	end
	assert(bar.others.Bob.Parent and bar.others.Bonnie.Parent, "kicked anyway")

	bar.open()
	bar.write("kick bob99,@Bonnie all of you")
	bar.press("Return")
	bar.world:run(0.5)
	expect(Questions.Current:get(), nil, "question")
	assert(not bar.others.Bob.Parent and not bar.others.Bonnie.Parent, "not kicked")
end)

test("a dangerous line asks first, and cancelling goes back to it", function()
	local bar = start()
	bar.open()
	bar.type("ban bob")
	bar.press("Return")
	bar.world:run(0.5)
	assert(bar.get("Stores/Questions").Current:get(), "no question")
	expect(bar.isOpen(), true, "open behind the question")
	bar.press("Escape")
	bar.world:run(0.5)
	expect(bar.get("Stores/Questions").Current:get(), nil, "question")
	expect(bar.isOpen(), true, "open after cancelling")
	expect(bar.text(), "ban bob")
	expect(bar.client:focused(), bar.box(), "focus")
	assert(bar.others.Bob.Parent, "banned anyway")
end)

test("closing the bar while the server works shows the answer as a toast", function()
	local bar = start()
	bar.open()
	bar.type("unban 123456")
	bar.client:pressKey(Enum.KeyCode.LeftControl)
	bar.client:tapKey(Enum.KeyCode.Return)
	bar.client:releaseKey(Enum.KeyCode.LeftControl)
	bar.client:run(function()
		bar.get("Stores/Windows").CloseBar()
	end)
	bar.world:run(0.6)
	expect(#bar.toasts(), 1, "toasts")
	expect(bar.isOpen(), false, "open")
end)

--------------------------------------------------------------------------------------------- devices

--- Whether an object is entirely above the on-screen keyboard and on the screen.
local function isInReach(bar, object, viewport)
	local top = object.AbsolutePosition.Y + 58
	return top >= 0 and top + object.AbsoluteSize.Y <= viewport.Y * 0.55 + 1
end

test("on a phone the bar is above the keyboard, with the best row next to the line", function()
	local bar = start({ platform = "touch", viewport = PHONE })
	bar.open()
	expect(bar.client:focused(), bar.box(), "focus")
	bar.type("speed bo")
	bar.world:run(0.6)
	assert(isInReach(bar, bar.root(), PHONE), "under the keyboard or off the screen")
	local names, rows = bar.rows()
	assert(string.find(names[#names], "Bonnie"), `the lowest row is {names[#names]}`)
	assert(rows[#rows].AbsolutePosition.Y < bar.part("Field").AbsolutePosition.Y, "rows below the line")
	for _, row in rows do
		assert(row.AbsoluteSize.Y >= 44, "a row is too small to touch")
	end
end)

test("the list stays at its end while the bar swings open above the keyboard", function()
	local bar = start({ viewport = PHONE, platform = "touch" })
	bar.client:click(bar.layer("Launcher"):FindFirstChild("Commands", true))
	local largest = 0
	for _ = 1, 30 do
		bar.world:run(1 / 60)
		local list = bar.part("ListArea"):FindFirstChild("List", true)
		if list.AbsoluteWindowSize.Y > 0 then
			local rest = list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y - list.CanvasPosition.Y
			assert(math.abs(rest) < 2, `it is {rest} pixels away from its end`)
			largest = math.max(largest, bar.root().AbsoluteSize.Y)
		end
	end
	assert(largest > bar.root().AbsoluteSize.Y, "it doesn't swing past its size")
	bar.world:assertNoErrors()
end)

test("quick keys write a line without the keyboard", function()
	local bar = start({ platform = "touch", viewport = PHONE })
	local function key(name)
		local button = bar.part("QuickKeys"):FindFirstChild(name, true)
		assert(button.AbsoluteSize.Y >= 44 and button.AbsoluteSize.X >= 44, `{name} is too small`)
		bar.client:click(button)
		bar.world:run(0.3)
	end
	bar.open()
	bar.type("spee")
	key("Complete")
	expect(bar.text(), "speed ")
	expect(bar.client:focused(), bar.box(), "focus")
	key("me")
	expect(bar.text(), "speed me ")
	bar.type(",bob 40")
	key("&&")
	expect(bar.text(), "speed me,bob 40 && ")
	bar.type("speed ")
	key("others")
	bar.type("20")
	expect(bar.text(), "speed me,bob 40 && speed others 20")
	key("Run")
	bar.world:run(0.5)
	expect(bar.speedOf(bar.owner), 40, "own speed")
	expect(bar.speedOf(bar.others.Bob), 20, "their speed")
	expect(bar.isOpen(), false, "open")
end)

test("the cross on a phone empties the line, and then closes the bar", function()
	local bar = start({ platform = "touch", viewport = PHONE })
	bar.open()
	bar.type("speed bob")
	bar.client:click(bar.part("Clear"))
	bar.world:run(0.3)
	expect(bar.text(), "")
	expect(bar.isOpen(), true, "open")
	bar.client:click(bar.part("Clear"))
	bar.world:run(0.3)
	expect(bar.isOpen(), false, "open")
end)

test("on a phone the keyboard makes room for a question", function()
	local bar = start({ platform = "touch", viewport = PHONE })
	bar.open()
	bar.type("ban bob")
	bar.client:click(bar.part("QuickKeys").Run)
	bar.world:run(0.6)
	assert(bar.get("Stores/Questions").Current:get(), "no question")
	expect(bar.client:focused(), nil, "focus")
end)

test("turning the phone keeps the line, and shows suggestions side by side", function()
	local bar = start({ platform = "touch", viewport = PHONE })
	bar.open()
	bar.type("speed bo")
	bar.client:resize(SIDEWAYS)
	bar.world:run(0.6)
	expect(bar.text(), "speed bo")
	assert(isInReach(bar, bar.root(), SIDEWAYS), "under the keyboard or off the screen")
	assert(bar.shows(bar.part("Choices")), "no suggestions")
	local choice = bar.part("Choices"):FindFirstChild("Choice")
	bar.client:click(choice)
	bar.world:run(0.2)
	expect(bar.text(), "speed Bonnie ")
	bar.client:resize(PHONE)
	bar.world:run(0.6)
	assert(bar.shows(bar.part("ListArea")), "no rows after turning back")
end)

test("a gamepad chooses rows and quick keys without a keyboard", function()
	local bar = start({ platform = "gamepad" })
	bar.client:run(function()
		bar.get("Stores/Windows").OpenBar()
	end)
	bar.world:run(0.6)
	local GuiService = bar.world:service("GuiService")
	local function selected()
		local object
		bar.client:run(function()
			object = GuiService.SelectedObject
		end)
		return object
	end
	expect(bar.client:focused(), nil, "a keyboard that nobody asked for")
	expect(selected() and selected().Name, "Row", "selected")
	bar.client:run(function()
		bar.get("Stores/Windows").BarText:set("speed bo")
	end)
	bar.world:run(0.3)
	bar.press("ButtonA")
	bar.world:run(0.3)
	expect(bar.text(), "speed Bonnie ")
	expect(selected(), bar.part("Run"), "selected without rows")
	bar.press("ButtonB")
	bar.world:run(0.4)
	expect(bar.isOpen(), false, "open")
end)

--------------------------------------------------------------------------------------- whole client

test("a change of theme keeps the line that is being typed", function()
	local bar = start()
	bar.open()
	bar.type("speed bo")
	bar.client:run(function()
		bar.get("Theme").apply(bar.get("Theme/Library").load("Terminal"))
	end)
	bar.world:run(0.6)
	expect(bar.text(), "speed bo")
	expect(bar.client:focused(), bar.box(), "focus")
	bar.press("Tab")
	expect(bar.text(), "speed Bonnie ")
end)

test("nothing moves while the bar waits, and rows are reused", function()
	local bar = start({ crowd = 60 })
	bar.open()
	bar.type("speed ")
	bar.world:run(2)
	expect(bar.get("Theme/Motion").activeCount(), 0, "springs")
	local function count()
		return #bar.layer("CommandBar"):GetDescendants()
	end
	bar.write("kick bo")
	bar.write("speed ")
	bar.world:run(1)
	local before = count()
	for _ = 1, 5 do
		bar.write("kick bo")
		bar.write("speed ")
	end
	bar.world:run(1)
	expect(count(), before, "instances after typing the same again")
end)

test("nothing is worked out while the bar is closed", function()
	local bar = start()
	bar.open()
	bar.press("Escape")
	bar.world:run(1)
	local Autocomplete = bar.client:require(bar.world.game.ReplicatedStorage.Keystone.Shared.Autocomplete)
	local calls, complete = 0, Autocomplete.Complete
	Autocomplete.Complete = function(...)
		calls += 1
		return complete(...)
	end
	bar.world:addPlayer({ Name = "Late", UserId = 90 })
	bar.world:run(1)
	Autocomplete.Complete = complete
	expect(calls, 0, "completions")
end)

test("the bar works with reduced motion", function()
	local bar = start()
	bar.client:set(bar.world:service("GuiService"), "ReducedMotionEnabled", true)
	bar.open()
	bar.type("speed bob 40")
	bar.press("Return")
	bar.world:run(0.4)
	expect(bar.speedOf(bar.others.Bob), 40, "speed")
	expect(bar.isOpen(), false, "open")
end)

Harness.finish()
