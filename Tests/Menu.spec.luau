--[[
	The menu of values, the field that opens it, and how the numbers of limits are read and written in it.
	Tests/CodePage.spec.luau has the page that they are on.
]]

local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local FRUIT = { "Apple", "Pear", "Plum", "Cherry" }

local function expect(actual, expected, what)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

--- Boots the interface. Get requires a client module by its path.
local function start(options)
	options = options or {}
	options.guessDefaults = true
	options.creatorId = 1
	local world = Harness.new(options)
	world:bootServer()
	local client = world:bootClient(world:addPlayer({ Name = "Olga", UserId = 1 }))
	world:run(1)
	local function get(path)
		local module = world.game.ReplicatedStorage.Keystone.Client
		for name in string.gmatch(path, "[^/]+") do
			module = module[name]
		end
		return client:require(module)
	end
	return world, client, get
end

--- A scrolling column with a field at some height in it, which offers names. Returns the parts, and what was chosen.
local function form(world, client, get, options)
	options = options or {}
	local made = { Chosen = {}, Left = 0 }
	client:run(function()
		local env = client:env()
		local New, State = get("Core/New"), get("Core/State")
		local UDim2 = env.UDim2
		local scope = get("Core/Scope").new()
		local items = {}
		for _, name in options.Names or FRUIT do
			table.insert(items, { Id = string.lower(name), Label = name })
		end
		made.Scope, made.Text, made.Selected = scope, State.value("Pear"), State.value("pear")
		made.Layer = client:gui().KeystonePanel
		made.Column = New(scope, "ScrollingFrame", {
			Name = "Column",
			Position = UDim2.fromOffset(20, 20),
			Size = UDim2.new(0, 300, 1, -40),
			CanvasSize = UDim2.fromOffset(0, 3000),
			Parent = made.Layer,
		})
		made.Fields = {}
		made.Items = State.value(items)
		for index, top in options.Tops or { 40 } do
			made.Fields[index] = get("Components/ComboField")(scope, {
				Text = made.Text,
				Placeholder = "Fruit",
				Items = made.Items,
				Selected = made.Selected,
				Note = options.Note,
				OnSelected = function(id)
					table.insert(made.Chosen, id)
				end,
				OnLeft = function()
					made.Left += 1
				end,
				Props = {
					Position = UDim2.fromOffset(100, top),
					Size = UDim2.fromOffset(180, 32),
					Parent = made.Column,
				},
			})
		end
	end)
	made.Root, made.Box = made.Fields[1].Root, made.Fields[1].Box
	made.Arrow = made.Root:FindFirstChild("Choose")
	world:run(0.5)
	return made
end

--- The menu that answers presses, or nil.
local function menu(made)
	for _, object in made.Layer:GetChildren() do
		if object.Name == "Menu" and object.Interactable then
			return object
		end
	end
	return nil
end

local function rowOf(made, name)
	for _, object in menu(made):GetDescendants() do
		if object:IsA("TextLabel") and object.Text == name and object.Parent.Name == "Row" then
			return object.Parent
		end
	end
	return error(`there is no "{name}"`, 2)
end

--- The name of the marked row.
local function marked(made)
	local marker = menu(made):FindFirstChild("Selection", true)
	if marker.BackgroundTransparency > 0.5 then
		return nil
	end
	for _, object in marker.Parent:GetChildren() do
		if object.Name == "Row" and object.Visible then
			if math.abs(object.AbsolutePosition.Y - marker.AbsolutePosition.Y) < 1.5 then
				return object:FindFirstChildWhichIsA("TextLabel").Text
			end
		end
	end
	return nil
end

local function press(world, client, target)
	client:click(target)
	world:run(0.6)
end

--------------------------------------------------------------------------------------------- the menu

test("the arrow opens the values over everything else, and choosing one closes them", function()
	local world, client, get = start()
	local made = form(world, client, get)
	local count = #made.Layer:GetDescendants()
	assert(not menu(made), "it is open from the start")
	press(world, client, made.Arrow)
	local root = menu(made)
	expect(root.Parent, made.Layer, "what it lies in")
	-- As wide as the field and right below it.
	expect(root.AbsolutePosition.X, made.Root.AbsolutePosition.X, "left edge")
	expect(root.AbsoluteSize.X, 180, "width")
	expect(root.AbsolutePosition.Y, made.Root.AbsolutePosition.Y + 32 + 6, "top")
	for _, name in FRUIT do
		expect(rowOf(made, name).Tick.Visible, name == "Pear", `tick of {name}`)
	end
	expect(marked(made), "Pear", "marked")
	-- The field has the keyboard, so that the keys work and the next key press replaces the text.
	assert(made.Box:IsFocused())
	press(world, client, rowOf(made, "Cherry"))
	expect(table.concat(made.Chosen, " "), "cherry", "chosen")
	assert(not menu(made), "it is still open")
	-- What was made for it is gone.
	expect(#made.Layer:GetDescendants(), count, "instances")
	expect(get("Theme/Motion").activeCount(), 0, "springs")

	press(world, client, made.Arrow)
	press(world, client, made.Arrow)
	assert(not menu(made), "a second press doesn't close it")
	expect(#made.Chosen, 1, "choices")
	world:assertNoErrors()
end)

test("it works with the arrow keys, Enter and Escape", function()
	local world, client, get = start()
	local made = form(world, client, get)
	client:focus(made.Box)
	client:tapKey(Enum.KeyCode.Down)
	world:run(0.5)
	expect(marked(made), "Pear", "marked at first")
	for _, step in { { "Down", "Plum" }, { "Down", "Cherry" }, { "Down", "Apple" }, { "Up", "Cherry" } } do
		client:tapKey(Enum.KeyCode[step[1]])
		world:run(0.4)
		expect(marked(made), step[2], `marked after {step[1]}`)
	end
	client:tapKey(Enum.KeyCode.Return)
	world:run(0.5)
	expect(table.concat(made.Chosen, " "), "cherry", "chosen")
	assert(not menu(made) and not made.Box:IsFocused())

	client:focus(made.Box)
	client:tapKey(Enum.KeyCode.Up)
	world:run(0.5)
	assert(menu(made))
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	assert(not menu(made), "Escape doesn't close it")
	expect(#made.Chosen, 1, "choices")

	-- Without the focus the keys belong to the game.
	client:tapKey(Enum.KeyCode.Down)
	world:run(0.5)
	assert(not menu(made))
	world:assertNoErrors()
end)

test("a held arrow key goes on until it is let go", function()
	local world, client, get = start()
	local names = {}
	for index = 1, 40 do
		names[index] = `Number {index}`
	end
	local made = form(world, client, get, { Names = names })
	made.Selected:set("number 1")
	client:focus(made.Box)
	client:tapKey(Enum.KeyCode.Down)
	world:run(0.5)
	client:pressKey(Enum.KeyCode.Down)
	world:run(1.5)
	client:releaseKey(Enum.KeyCode.Down)
	world:run(0.5)
	local at = marked(made)
	local reached = tonumber(string.match(at, "%d+"))
	assert(reached > 10 and reached < 30, at)
	assert(client:isVisible(rowOf(made, at)), "it isn't scrolled to")
	world:run(0.5)
	expect(marked(made), at, "marked after letting go")
	world:assertNoErrors()
end)

test("typing closes it, and replaces what was there", function()
	local world, client, get = start()
	local made = form(world, client, get)
	press(world, client, made.Arrow)
	client:type(made.Box, "Fig")
	world:run(0.5)
	assert(not menu(made))
	expect(made.Text:get(), "Fig", "text")
	expect(made.Left, 0, "times it was left")
	client:type(made.Box, "\n")
	expect(made.Left, 1, "times it was left")
	expect(#made.Chosen, 0, "choices")

	-- The button that clears it is only there meanwhile, and stays long enough to be pressed.
	client:focus(made.Box)
	world:run(0.1)
	press(world, client, made.Root:FindFirstChild("Clear"))
	expect(made.Text:get(), "", "text")
	made.Text:set("Fig")
	client:type(made.Box, "\n")
	world:run(1)
	assert(not made.Root:FindFirstChild("Clear").Visible)
	world:assertNoErrors()
end)

test("it closes when something else is pressed, scrolled or opened, and when its field goes away", function()
	local world, client, get = start()
	local made = form(world, client, get, { Tops = { 40, 300 } })
	local function open()
		press(world, client, made.Arrow)
		assert(menu(made), "it didn't open")
	end
	local function isClosed(why)
		world:run(0.6)
		assert(not menu(made), `it is still open {why}`)
	end
	open()
	client:click(Vector2.new(900, 500))
	isClosed("after a press outside")
	open()
	client:scroll(made.Column, -1)
	isClosed("after scrolling")
	client:scroll(made.Column, 1)
	world:run(0.5)

	open()
	local first = menu(made)
	press(world, client, made.Fields[2].Root:FindFirstChild("Choose"))
	assert(menu(made) and menu(made) ~= first, "the other didn't open")
	local open2 = 0
	for _, object in made.Layer:GetChildren() do
		open2 += if object.Name == "Menu" then 1 else 0
	end
	expect(open2, 1, "open menus")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)

	-- As when a window closes, a page is left, and what it is in is taken away.
	for _, property in { "Interactable", "Visible" } do
		open()
		made.Column[property] = false
		isClosed(`without {property}`)
		made.Column[property] = true
		world:run(0.2)
	end
	open()
	client:run(function()
		made.Scope:Destroy()
	end)
	world:run(0.1)
	assert(not made.Layer:FindFirstChild("Menu"))
	world:assertNoErrors()
end)

test("it follows its field when that moves for another reason", function()
	local world, client, get = start()
	local made = form(world, client, get)
	press(world, client, made.Arrow)
	made.Root.Position += Harness.types.UDim2.fromOffset(10, 30)
	world:run(0.2)
	expect(menu(made).AbsolutePosition, made.Root.AbsolutePosition + Vector2.new(0, 38), "position")
	-- Out of sight behind the edge of the column.
	made.Root.Position = Harness.types.UDim2.fromOffset(100, -200)
	world:run(0.5)
	assert(not menu(made), "it is still open for a field that can't be seen")
	world:assertNoErrors()
end)

test("it opens upwards at the bottom, and scrolls when it is long", function()
	local world, client, get = start({ viewport = Vector2.new(800, 560) })
	local names = {}
	for index = 1, 30 do
		names[index] = `Number {index}`
	end
	local made = form(world, client, get, { Names = names, Tops = { 40, 400 } })
	made.Selected:set("number 20")
	press(world, client, made.Arrow)
	local root = menu(made)
	assert(root.AbsolutePosition.Y > made.Root.AbsolutePosition.Y, "it opened upwards")
	-- Nine rows at most, and half a row says that there are more.
	expect(root.AbsoluteSize.Y, 8.5 * 32 + 10, "height")
	assert(client:isVisible(rowOf(made, "Number 20")), "the ticked one isn't scrolled to")
	client:scroll(root, 3)
	world:run(0.5)
	assert(menu(made), "scrolling in it closes it")

	local low = made.Fields[2]
	press(world, client, low.Root:FindFirstChild("Choose"))
	root = menu(made)
	expect(root.AbsolutePosition.Y + root.AbsoluteSize.Y, low.Root.AbsolutePosition.Y - 6, "bottom")
	assert(root.AbsolutePosition.Y >= 0)
	world:assertNoErrors()
end)

test("long texts make it wider than its field, within the screen, and a note is below them", function()
	local world, client, get = start({ viewport = Vector2.new(500, 700) })
	local made = form(world, client, get, {
		Names = { "Something that is much longer than the field", "Short" },
		Note = "Others aren't allowed.",
	})
	press(world, client, made.Arrow)
	local root = menu(made)
	assert(root.AbsoluteSize.X > 300 and root.AbsoluteSize.X <= 360, root.AbsoluteSize.X)
	assert(root.AbsolutePosition.X >= 8 and root.AbsolutePosition.X + root.AbsoluteSize.X <= 492)
	local note = root:FindFirstChild("Note", true)
	assert(
		client:isVisible(note)
			and note:FindFirstChildWhichIsA("TextLabel", true).Text == "Others aren't allowed."
	)
	local last = rowOf(made, "Short")
	assert(last.AbsolutePosition.Y + last.AbsoluteSize.Y <= note.AbsolutePosition.Y, "the note covers a row")
	world:assertNoErrors()
end)

test("on a phone no keyboard comes up, and rows are large enough for a finger", function()
	local world, client, get = start({ platform = "touch", viewport = Vector2.new(390, 844) })
	local made = form(world, client, get, { Tops = { 40, 300 } })
	press(world, client, made.Arrow)
	assert(not client:focused(), "the keyboard is up")
	assert(rowOf(made, "Plum").AbsoluteSize.Y >= 44)
	press(world, client, rowOf(made, "Plum"))
	expect(table.concat(made.Chosen, " "), "plum", "chosen")

	-- The keyboard of a field is on its way out while another one opens its menu.
	client:focus(made.Box)
	world:run(1)
	press(world, client, made.Fields[2].Root:FindFirstChild("Choose"))
	world:run(0.5)
	assert(menu(made), "the keyboard closed it")
	world:assertNoErrors()
end)

test("a gamepad moves through it, chooses with A and closes it with B", function()
	local world, client, get = start({ platform = "gamepad" })
	local made = form(world, client, get)
	local GuiService = world:service("GuiService")
	local function selected(set)
		return client:run(function()
			if set then
				GuiService.SelectedObject = set
			end
			return GuiService.SelectedObject
		end)
	end
	selected(made.Arrow)
	client:tapKey(Enum.KeyCode.ButtonA)
	world:run(0.6)
	expect(selected(), rowOf(made, "Pear"), "selection")
	selected(rowOf(made, "Plum"))
	world:run(0.5)
	expect(marked(made), "Plum", "marked")
	client:tapKey(Enum.KeyCode.ButtonA)
	world:run(0.6)
	expect(table.concat(made.Chosen, " "), "plum", "chosen")
	expect(selected(), made.Arrow, "selection afterwards")

	client:tapKey(Enum.KeyCode.ButtonA)
	world:run(0.6)
	assert(menu(made))
	client:tapKey(Enum.KeyCode.ButtonB)
	world:run(0.6)
	assert(not menu(made), "B doesn't close it")
	expect(selected(), made.Arrow, "selection after B")
	world:assertNoErrors()
end)

test("a press in it that isn't on a row leaves it the keys", function()
	local world, client, get = start()
	local made = form(world, client, get, { Note = "Others aren't allowed." })
	press(world, client, made.Arrow)
	press(world, client, menu(made):FindFirstChild("Note", true))
	assert(menu(made) and made.Box:IsFocused(), "the keys go to the game")
	client:tapKey(Enum.KeyCode.Down)
	client:tapKey(Enum.KeyCode.Return)
	world:run(0.5)
	expect(table.concat(made.Chosen, " "), "plum", "chosen")

	-- What was typed is written differently as soon as the press takes the focus.
	client:run(function()
		made.Fields[1].Box.FocusLost:Connect(function()
			made.Text:set("Something else")
		end)
	end)
	client:type(made.Box, "Fig")
	client:tapKey(Enum.KeyCode.Down)
	world:run(0.5)
	press(world, client, rowOf(made, "Cherry"))
	expect(table.concat(made.Chosen, " "), "plum cherry", "chosen")

	-- Someone who chose with the mouse goes on with the game.
	press(world, client, made.Arrow)
	press(world, client, rowOf(made, "Apple"))
	assert(not client:focused(), "the field keeps the keys after a choice")
	world:assertNoErrors()
end)

test("nothing stays with a field that goes away", function()
	local world, client, get = start()
	local made = form(world, client, get)
	press(world, client, made.Arrow)
	assert(client:focused())
	made.Column.Visible = false
	world:run(0.5)
	assert(not client:focused(), "the keyboard still types into it")

	made.Column.Visible = true
	world:run(0.2)
	press(world, client, made.Arrow)
	local GuiService = world:service("GuiService")
	-- Someone picks up a gamepad while it is open.
	client:tapKey(Enum.KeyCode.ButtonL1)
	world:run(0.5)
	local function selected()
		return client:run(function()
			return GuiService.SelectedObject
		end)
	end
	expect(selected(), rowOf(made, "Pear"), "selection")
	made.Column.Interactable = false
	world:run(0.5)
	expect(selected(), nil, "selection afterwards")

	made.Column.Interactable = true
	press(world, client, made.Arrow)
	assert(menu(made))
	client:run(function()
		made.Items:set({})
	end)
	world:run(0.5)
	assert(not menu(made), "it is open without anything in it")
	press(world, client, made.Arrow)
	assert(not menu(made), "it opens without anything in it")
	world:assertNoErrors()
end)

test("a text that is too long ends before the tick", function()
	local world, client, get = start({ viewport = Vector2.new(330, 700) })
	local long = "Something that is so long that no screen of a phone has enough room for all of it"
	local made = form(world, client, get, { Names = { long, "Short" } })
	made.Selected:set(string.lower(long))
	press(world, client, made.Arrow)
	local row = rowOf(made, long)
	local label = row:FindFirstChildWhichIsA("TextLabel")
	assert(menu(made).AbsoluteSize.X <= 330 - 16)
	assert(
		label.AbsolutePosition.X + label.AbsoluteSize.X < row.Tick.AbsolutePosition.X,
		"it is over the tick"
	)
	assert(label.AbsoluteSize.X > 200, label.AbsoluteSize.X)
	world:assertNoErrors()
end)

test("with reduced motion it only fades", function()
	local world, client, get = start()
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	local made = form(world, client, get)
	client:click(made.Arrow)
	world:step()
	world:step()
	local root = menu(made)
	local before = root.AbsolutePosition
	expect(root:FindFirstChildWhichIsA("UIScale").Scale, 1, "scale")
	world:run(0.5)
	expect(root.AbsolutePosition, before, "position")
	client:tapKey(Enum.KeyCode.Escape)
	world:step()
	expect(root.AbsolutePosition, before, "position while closing")
	world:run(0.5)
	assert(not made.Layer:FindFirstChild("Menu"))
	world:assertNoErrors()
end)

test("a menu for something that isn't a field takes the keyboard itself", function()
	local world, client, get = start()
	local made = form(world, client, get)
	local open, button
	client:run(function()
		open = get("Core/State").value(false)
		button = get("Components/Button")(made.Scope, {
			Label = "Change",
			OnActivated = function()
				open:set(not open:get())
			end,
			Props = { Parent = made.Column },
		})
		get("Components/Menu")(made.Scope, {
			Open = open,
			Anchor = button,
			Items = { { Id = "a", Label = "One" }, { Id = "b", Label = "Two" } },
			Selected = made.Selected,
			OnSelected = function(id)
				table.insert(made.Chosen, id)
			end,
		})
	end)
	world:run(0.5)
	press(world, client, button)
	assert(open:get() and client:focused(), "keys go to the game")
	expect(marked(made), nil, "marked")
	client:tapKey(Enum.KeyCode.Down)
	client:tapKey(Enum.KeyCode.Return)
	world:run(0.5)
	expect(table.concat(made.Chosen, " "), "a", "chosen")
	press(world, client, button)
	press(world, client, button)
	assert(not open:get() and not client:focused())
	press(world, client, button)
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	assert(not open:get() and not client:focused())
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- numbers in words

local function limits()
	local world = Harness.new()
	world:bootServer()
	return world:require(world.game.ServerScriptService.Keystone.Shared.CodeLimits)
end

test("a form understands numbers the way people write them", function()
	local CodeLimits = limits()
	for key, cases in
		{
			timeout = {
				["300"] = 300,
				["5 min"] = 300,
				["5m"] = 300,
				[" 5 Minutes "] = 300,
				["1h"] = 3600,
				["1h30m"] = 5400,
				["1 hour 30 minutes"] = 5400,
				["1.5 hours"] = 5400,
				["1,5 h"] = 5400,
				["2 days"] = 172800,
				["1 week"] = 604800,
				["250 ms"] = 0.25,
				["20k"] = 20000,
				["1,000"] = 1000,
				["0,500"] = 0.5,
				["1 000"] = 1000,
				["123.4 ms"] = 0.1234,
				["0.7 min"] = 42,
				["0 min"] = 0,
				["0.0"] = 0,
				[""] = 0,
				none = 0,
				["No limit"] = 0,
			},
			busy = { ["0.5"] = 0.5, [".5s"] = 0.5, ["1 sec"] = 1 },
			steps = {
				["20k"] = 20000,
				["1 million steps"] = 1e6,
				["1.5m"] = 1.5e6,
				["1,000,000"] = 1e6,
				["2 bn"] = 2e9,
				["300 thousand"] = 300000,
				["1 step"] = 1,
				["16.1k"] = 16100,
				["1 000 000 steps"] = 1e6,
			},
			rate = {
				["20k/s"] = 20000,
				["20k steps per second"] = 20000,
				["50,000 steps a second"] = 50000,
			},
			memory = {
				["2048 kb"] = 2,
				["200 mb"] = 200,
				["200m"] = 200,
				["1 GB"] = 1024,
				["12.5"] = 12.5,
			},
		}
	do
		local field = CodeLimits.FindField(key)
		for typed, expected in cases do
			local value, problem = CodeLimits.ReadTyped(typed, field)
			expect(value, expected, `{key} "{typed}" ({problem})`)
		end
	end
	for key, cases in
		{
			timeout = {
				["5 mb"] = 'It needs a number, not "5 mb".',
				["1h 30"] = "It needs a number",
				["1 00"] = "It needs a number",
				["1 000 00"] = "It needs a number",
				["1e5"] = "It needs a number",
				["nan"] = "It needs a number",
				["5 min /s"] = "It needs a number",
				["5 min ago"] = "It needs a number",
				abc = "It needs a number",
				["-5"] = "It needs a number",
				["."] = "It needs a number",
				["8 days"] = "It has to be from 0.1 seconds to 7 days.",
			},
			busy = {
				[""] = "This one always needs a number.",
				none = "Without a pause always needs a limit.",
				["0 s"] = "Without a pause always needs a limit.",
				["1 min"] = "It has to be from 0.05 seconds to 10 seconds.",
			},
			steps = {
				["1.5"] = "It has to be a whole number.",
				["5 min"] = "It needs a number",
				["1k 5"] = "It needs a number",
				["2000 trillion"] = "It has to be from 1 step to 1 trillion steps.",
			},
		}
	do
		for typed, expected in cases do
			local value, problem = CodeLimits.ReadTyped(typed, CodeLimits.FindField(key))
			assert(
				not value and string.find(problem, expected, 1, true),
				`{key} "{typed}": {value} {problem}`
			)
		end
	end
end)

test("what a form writes is read back as the same number", function()
	local CodeLimits = limits()
	local function check(field, value)
		local words = CodeLimits.Words(field, value)
		expect(CodeLimits.ReadTyped(words, field), value, `{field.Key} {words}`)
	end
	for _, field in CodeLimits.Fields do
		for _, value in field.Common do
			check(field, value)
		end
		check(field, field.Min)
		check(field, field.Max)
		for _, preset in CodeLimits.Presets do
			if preset.Limits[field.Id] > 0 or not field.Always then
				check(field, preset.Limits[field.Id])
			end
		end
		for _, part in { 0.0001, 0.013, 0.2, 0.377, 0.9 } do
			check(field, math.ceil(field.Min + (field.Max - field.Min) * part))
		end
	end
	local words = {}
	for _, entry in
		{
			{ "timeout", 90 },
			{ "timeout", 5400 },
			{ "timeout", 86400 },
			{ "steps", 1e6 },
			{ "steps", 1234567 },
		}
	do
		table.insert(words, CodeLimits.Words(CodeLimits.FindField(entry[1]), entry[2]))
	end
	expect(
		table.concat(words, ", "),
		"90 seconds, 90 minutes, 1 day, 1 million steps, 1,234,567 steps",
		"in words"
	)
end)

test("a form offers what the maximum allows, and the maximum itself", function()
	local CodeLimits = limits()
	local function offer(key, maximum)
		local values, isCut = CodeLimits.Offer(CodeLimits.FindField(key), maximum)
		return `{table.concat(values, " ")}{if isCut then " cut" else ""}`
	end
	expect(offer("timeout", 0), "5 30 60 300 1800 3600 86400 0", "time")
	expect(offer("timeout", 300), "5 30 60 300 cut", "time up to 300")
	expect(offer("timeout", 45), "5 30 45 cut", "time up to 45")
	expect(offer("busy", 5), "0.1 0.25 0.5 1 2 5 cut", "without a pause up to 5")
	expect(offer("busy", 10), "0.1 0.25 0.5 1 2 5 10", "without a pause up to 10")
	expect(offer("memory", 20), "20 cut", "memory up to 20")
end)

test("commands read limits as before", function()
	local CodeLimits = limits()
	local base = CodeLimits.Presets[1].Limits
	expect(CodeLimits.Parse("timeout=0.5m", base).Timeout, 500000, "timeout")
	expect(CodeLimits.Parse("steps=5m,rate=20k", base).Steps, 5e6, "steps")
	for text, expected in
		{
			["timeout=5min"] = 'timeout needs a number, not "5min".',
			["memory=200mb"] = 'memory needs a number, not "200mb".',
			["timeout=5m"] = "timeout has to be from 0.1 to 604.8k.",
			["busy=none"] = "Without a pause always needs a limit.",
			["steps=1.5"] = "steps has to be a whole number.",
		}
	do
		local parsed, problem = CodeLimits.Parse(text, base)
		assert(not parsed and problem == expected, `{text}: {problem}`)
	end
end)

Harness.finish()
