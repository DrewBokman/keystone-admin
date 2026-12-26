--[[
	The interface's own parts, on a real client: surfaces that open and close, motion that comes
	to rest, toasts, dialogs, listings and keys. The command bar and panel have their own specs.
]]

local Harness = require("./Harness")

local Types = Harness.types
local Enum, UDim2, Vector2 = Types.Enum, Types.UDim2, Types.Vector2
local test = Harness.test

local OWNER, PLAYER = 1, 2

--- A server with one client that has finished loading, and a function that requires client modules
--- by their path, such as "Stores/Toasts".
local function start(options)
	options = options or {}
	local world = Harness.new({ creatorId = OWNER, configure = options.configure })
	world:bootServer()
	local player = world:addPlayer({ Name = "Ada", UserId = options.userId or OWNER })
	local client = world:bootClient(player, { platform = options.platform, viewport = options.viewport })
	world:run(1)
	return world,
		client,
		function(path)
			return client:require(Harness.find(world.game.ReplicatedStorage.Keystone, "Client", path))
		end
end

local function layer(client, name)
	return client:gui():FindFirstChild(`Keystone{name}`)
end

local function find(client, layerName, name)
	return layer(client, layerName):FindFirstChild(name, true)
end

--- The toasts on screen, topmost first.
local function cards(client)
	local found = {}
	for _, toast in layer(client, "Toasts"):GetChildren() do
		table.insert(found, toast)
	end
	table.sort(found, function(a, b)
		return a.AbsolutePosition.Y < b.AbsolutePosition.Y
	end)
	return found
end

--- Whether some label inside an object says exactly this.
local function says(object, text)
	for _, descendant in object:GetDescendants() do
		if descendant:IsA("TextLabel") and descendant.Text == text then
			return true
		end
	end
	return false
end

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what or "value"}: expected {expected}, got {value}`, 2)
	end
end

------------------------------------------------------------------------------------------------ motion

test("the client waits for its modules, whatever order they arrive in", function()
	local world = Harness.new({ creatorId = 1 })
	world:bootServer()
	local player = world:addPlayer({ Name = "Ada", UserId = 1 })
	local keystone = world.game.ReplicatedStorage.Keystone
	-- Takes everything but the script away, and gives it back piece by piece while the script runs.
	local missing = {}
	local function take(root)
		for _, child in root:GetChildren() do
			if child.Name ~= "Main" then
				take(child)
				table.insert(missing, { Child = child, Parent = root })
				child.Parent = nil
			end
		end
	end
	take(keystone.Client)
	take(keystone.Shared)
	take(keystone.Themes)
	take(keystone.Features)
	for _, name in { "Shared", "Themes", "Features", ".config" } do
		table.insert(missing, { Child = keystone[name], Parent = keystone })
		keystone[name].Parent = nil
	end
	local client = world:bootClient(player)
	world:run(0.5)
	world:assertNoErrors()
	for index = #missing, 1, -1 do
		assert(not client:gui():FindFirstChild("KeystoneLauncher"), "started too early")
		missing[index].Child.Parent = missing[index].Parent
		if index % 10 == 0 then
			world:run(1 / 60)
		end
	end
	world:run(1)
	world:assertNoErrors()
	assert(client:gui():FindFirstChild("KeystoneLauncher"), "it never started")
end)

test("springs swing past a little, settle, and then nothing runs", function()
	local world, client, get = start()
	local Motion, Scope = get("Theme/Motion"), get("Core/Scope")
	local scope = Scope.new()
	local spring = Motion.spring(scope, 0, Motion.Open)
	local highest, arrived = 0, 0
	spring.Value:onChange(function(value)
		highest = math.max(highest, value)
	end)
	client:run(function()
		spring:To(1, nil, function()
			arrived += 1
		end)
	end)
	expect(Motion.activeCount(), 1, "moving springs")
	world:run(0.13)
	assert(spring.Value:get() > 0.9, `only at {spring.Value:get()} after 130 ms`)
	world:run(1)
	expect(spring.Value:get(), 1, "value")
	expect(arrived, 1, "times arrived")
	expect(Motion.activeCount(), 0, "moving springs")
	assert(highest > 1.01 and highest < 1.1, `it went to {highest}`)
	world:assertNoErrors()
end)

test("a spring sent elsewhere carries on from where it is", function()
	local world, client, get = start()
	local Motion = get("Theme/Motion")
	local spring = Motion.spring(get("Core/Scope").new(), 0)
	local last, jump, arrived = 0, 0, false
	spring.Value:onChange(function(value)
		jump = math.max(jump, math.abs(value - last))
		last = value
	end)
	client:run(function()
		spring:To(100, Motion.Open, function()
			arrived = true
		end)
	end)
	world:run(0.05)
	client:run(function()
		spring:To(0)
	end)
	world:run(1)
	expect(spring.Value:get(), 0, "value")
	expect(arrived, false, "whether it says it arrived at the first target")
	assert(jump < 40, `it jumped by {jump}`)
	expect(Motion.activeCount(), 0, "moving springs")
end)

test("springs end with their scope", function()
	local world, client, get = start()
	local Motion = get("Theme/Motion")
	local scope = get("Core/Scope").new()
	local spring = Motion.spring(scope, 0)
	client:run(function()
		spring:To(1)
	end)
	world:run(0.03)
	client:run(function()
		scope:Destroy()
	end)
	local stopped = spring.Value:get()
	world:run(0.1)
	expect(spring.Value:get(), stopped, "value")
	expect(Motion.activeCount(), 0, "moving springs")
end)

test("reduced motion skips movement but keeps fades", function()
	local world, client, get = start()
	local Motion = get("Theme/Motion")
	local function check(what)
		local scope = get("Core/Scope").new()
		local moving, fading = Motion.spring(scope, 0), Motion.fade(scope, 0)
		client:run(function()
			moving:To(1)
			fading:To(1)
			moving:Push(500)
		end)
		expect(moving.Value:get(), 1, `{what}: movement`)
		assert(fading.Value:get() < 1, `{what}: the fade was skipped`)
		world:run(0.2)
		expect(fading.Value:get(), 1, `{what}: fade`)
	end
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	check("Roblox's setting")
	client:set(world:service("GuiService"), "ReducedMotionEnabled", false)
	Motion.Animations:set("reduced")
	check("Keystone's setting")

	client:run(get("Stores/Windows").ShowListing, { Title = "Rows", Rows = { { Label = "One" } } })
	world:step()
	world:step()
	local window = find(client, "Listing", "Listing")
	expect(window.UIScale.Scale, 1, "scale while it fades in")
	client:run(get("Stores/Windows").CloseListing)
	world:run(0.5)
	expect(#layer(client, "Listing"):GetChildren(), 0, "windows left")
	world:assertNoErrors()
end)

test("fading keeps changes that others make to transparency meanwhile", function()
	local world, client, get = start()
	local New, Fade, State = get("Core/New"), get("Components/Fade"), get("Core/State")
	client:run(function()
		local scope = get("Core/Scope").new()
		local label = New(scope, "TextLabel", { TextTransparency = 0.2 })
		local root = New(scope, "Frame", { Parent = layer(client, "Toasts") }, { label })
		local opacity = State.value(0.5)
		Fade(scope, root, opacity)
		assert(math.abs(label.TextTransparency - 0.6) < 1e-3, "not faded")
		label.TextTransparency = 0
		opacity:set(0.75)
		local late = New(scope, "Frame", { BackgroundTransparency = 0.5, Parent = root })
		client:env().task.wait()
		assert(late.BackgroundTransparency > 0.6, "a new child is not faded")
		opacity:set(1)
		expect(label.TextTransparency, 0, "text")
		expect(late.BackgroundTransparency, 0.5, "new child")
		scope:Destroy()
	end)
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- surfaces

test("a window opens, can be interrupted, and hides when closed", function()
	local world, client, get = start()
	local State = get("Core/State")
	local open, closed = State.value(false), 0
	local window = client:run(function()
		return get("Shell/Floating")(get("Core/Scope").new(), {
			Layer = layer(client, "Panel"),
			Name = "Sample",
			Open = open,
			Width = 300,
			Height = 200,
			OnClosed = function()
				closed += 1
			end,
		})
	end)
	local root = window.Root
	local surface = get("Theme").token("Surface", "Solid"):get()
	expect(root.Visible, false, "visible at first")

	client:run(open.set, open, true)
	world:run(0.05)
	local partly = root.BackgroundTransparency
	assert(partly > surface and partly < 1, `transparency {partly} is not in between`)
	client:run(open.set, open, false)
	world:step()
	client:run(open.set, open, true)
	assert(math.abs(root.BackgroundTransparency - partly) < 0.35, "reopening started over")
	world:run(1)
	assert(math.abs(root.BackgroundTransparency - surface) < 1e-4, "not as opaque as designed")
	expect(root.AbsoluteSize, Vector2.new(300, 200), "size")
	expect(closed, 0, "times closed")

	client:run(open.set, open, false)
	expect(window.Body.Interactable, false, "whether its buttons work while it closes")
	world:run(1)
	expect(root.Visible, false, "visible when closed")
	expect(closed, 1, "times closed")
	expect(get("Theme/Motion").activeCount(), 0, "moving springs")
	world:assertNoErrors()
end)

test("a window grows out of what opened it and returns there", function()
	local world, client, get = start()
	local button = find(client, "Launcher", "Panel")
	local center = button.AbsolutePosition + button.AbsoluteSize / 2
	client:click(button)
	world:run(0.02)
	local panel = find(client, "Panel", "Panel")
	local function distance()
		return (panel.AbsolutePosition + panel.AbsoluteSize / 2 - center).Magnitude
	end
	local before = distance()
	world:run(1)
	local settled = distance()
	assert(before < settled * 0.5, `it starts {before} pixels away, and ends up {settled} away`)
	client:click(button)
	world:run(0.08)
	assert(distance() < settled * 0.5, `{distance()} pixels away when it is almost closed`)
	world:run(1)
	expect(panel.Visible, false, "visible when closed")
	world:assertNoErrors()
end)

test("a sheet on a phone is dragged down to dismiss, and springs back otherwise", function()
	local world, client, get = start({ platform = "touch", viewport = Vector2.new(390, 844) })
	local Windows = get("Stores/Windows")
	client:run(Windows.ShowListing, { Title = "Rows", Rows = { { Label = "One" }, { Label = "Two" } } })
	world:run(1)
	local sheet = find(client, "Listing", "Listing")
	local size = layer(client, "Listing").AbsoluteSize
	expect(sheet.AbsoluteSize.X, size.X, "width")
	assert(sheet.AbsolutePosition.Y + sheet.AbsoluteSize.Y > size.Y, "it doesn't reach the bottom")

	local grab = sheet:FindFirstChild("Grab", true)
	local middle, top = grab.AbsolutePosition + grab.AbsoluteSize / 2, sheet.AbsolutePosition.Y
	client:drag(middle, middle + Vector2.new(0, 30), 30)
	world:run(1)
	expect(sheet.AbsolutePosition.Y, top, "top after a short drag")
	client:drag(middle, middle + Vector2.new(0, 240), 10)
	world:run(1)
	expect(Windows.Listing:get(), nil, "listing after a long drag")
	expect(#layer(client, "Listing"):GetChildren(), 0, "windows left")
	world:assertNoErrors()
end)

test("a window stays on screen when dragged and when the window shrinks", function()
	local world, client, get = start()
	client:run(function()
		get("Stores/Windows").ShowListing({ Title = "Numbers", Rows = { { Label = "1" }, { Label = "2" } } })
	end)
	world:run(1)
	local window = find(client, "Listing", "Listing")
	local before = window.AbsolutePosition
	client:drag(
		find(client, "Listing", "Title"),
		find(client, "Listing", "Title").AbsolutePosition + Vector2.new(150, 60)
	)
	assert(window.AbsolutePosition ~= before, "it did not move")

	local title = find(client, "Listing", "Title")
	client:drag(title, Vector2.new(1279, 600))
	world:run(1)
	local layerSize = layer(client, "Listing").AbsoluteSize
	local corner = window.AbsolutePosition + window.AbsoluteSize
	assert(corner.X <= layerSize.X - 8 and corner.Y <= layerSize.Y - 8, `it reaches {corner} of {layerSize}`)

	client:resize(Vector2.new(620, 640))
	world:run(1)
	corner = window.AbsolutePosition + window.AbsoluteSize
	assert(
		window.AbsolutePosition.X >= 8 and corner.X <= 612,
		`it spans {window.AbsolutePosition} to {corner}`
	)
	client:resize(Vector2.new(390, 844))
	world:run(1)
	expect(window.AbsolutePosition.X, 0, "left edge as a sheet")
	world:assertNoErrors()
end)

test("windows make room for a phone's keyboard", function()
	local world, client, get = start({ platform = "touch", viewport = Vector2.new(844, 390) })
	local rows = {}
	for index = 1, 30 do
		rows[index] = { Label = `Row {index}` }
	end
	client:run(function()
		get("Stores/Windows").ShowListing({ Title = "Rows", Rows = rows })
	end)
	world:run(1)
	local window = find(client, "Listing", "Listing")
	local height = window.AbsoluteSize.Y
	client:click(find(client, "Listing", "Input"))
	world:run(1)
	local keyboard = 390 - math.floor(390 * 0.45) - world.topbar
	local rowArea = find(client, "Listing", "Rows")
	assert(rowArea.AbsolutePosition.Y + rowArea.AbsoluteSize.Y <= keyboard, "it is under the keyboard")
	client:tapKey(Enum.KeyCode.Return)
	world:run(1)
	expect(window.AbsoluteSize.Y, height, "height without the keyboard")
	world:assertNoErrors()
end)

test("a gamepad gets a selection, and B closes the window", function()
	local world, client, get = start({ platform = "gamepad" })
	local guiService = world:service("GuiService")
	client:run(function()
		get("Stores/Windows").ShowListing({ Title = "Rows", Rows = { { Label = "One" }, { Label = "Two" } } })
		client:env().task.wait()
		assert(guiService.SelectedObject and guiService.SelectedObject.Name == "Row", "nothing is selected")
	end)
	world:run(1)
	client:tapKey(Enum.KeyCode.ButtonB)
	world:run(1)
	expect(#layer(client, "Listing"):GetChildren(), 0, "windows left")
	client:run(function()
		expect(guiService.SelectedObject, nil, "selection afterwards")
	end)
	world:assertNoErrors()
end)

test("closed windows leave nothing behind", function()
	local world, client, get = start()
	local Windows = get("Stores/Windows")
	local count = #client:gui():GetDescendants()
	for _ = 1, 5 do
		client:run(function()
			Windows.ShowListing({ Title = "Rows", Rows = { { Label = "a", Detail = "b" } } })
		end)
		world:run(0.05)
	end
	client:run(function()
		Windows.CloseListing()
	end)
	world:run(1)
	expect(#client:gui():GetDescendants(), count, "instances")
	expect(get("Theme/Motion").activeCount(), 0, "moving springs")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ toasts

test("toasts stack without overlapping and close the gap when one leaves", function()
	local world, client, get = start()
	local Toasts = get("Stores/Toasts")
	client:run(function()
		Toasts.Show({ Kind = "success", Text = "First." })
		Toasts.Show({
			Kind = "error",
			Text = "A second message that is long enough to need more than a single line of text here.",
		})
		Toasts.Show({ Kind = "info", Text = "Third." })
	end)
	world:run(0.6)
	local list = cards(client)
	expect(#list, 3, "toasts")
	for index = 2, 3 do
		local above, below = list[index - 1], list[index]
		assert(above.AbsolutePosition.Y + above.AbsoluteSize.Y <= below.AbsolutePosition.Y, "toasts overlap")
	end
	assert(says(list[3], "Third."), "the newest is not at the edge")

	local first = list[1].AbsolutePosition.Y
	client:click(list[2].Card)
	world:run(0.6)
	expect(#cards(client), 2, "toasts after dismissing one")
	assert(cards(client)[1].AbsolutePosition.Y > first, "the gap was not closed")
	world:assertNoErrors()
end)

test("a toast has room for every line without help from automatic sizes", function()
	local world, client, get = start()
	client:run(function()
		get("Stores/Toasts").Show({
			Kind = "info",
			Text = "You were stopped for a moment because of how you moved. If that was a mistake, tell staff.",
			Duration = 60,
		})
		get("Stores/Toasts").Show({
			Kind = "warning",
			Title = "A title that is long enough to need more than one line in a toast like this",
			Text = "And a text below it which doesn't fit on a single line either, so both have to be counted.",
			Duration = 60,
		}, nil, { Actions = { { Label = "Watch", OnActivated = function() end } } })
	end)
	world:run(1)
	-- Roblox can go on using the height for another width, which is as if there was no automatic size.
	local list = cards(client)
	expect(#list, 2, "toasts")
	for _, toast in list do
		for _, object in toast:GetDescendants() do
			if object:IsA("GuiObject") and object.Name ~= "Below" and not object:IsA("TextButton") then
				object.AutomaticSize = Enum.AutomaticSize.None
			end
		end
		toast.Card.AutomaticSize = Enum.AutomaticSize.None
	end
	world:run(0.5)
	for _, toast in list do
		local card = toast.Card
		local bottom = card.AbsolutePosition.Y + card.AbsoluteSize.Y
		for _, name in { "Title", "Text", "Watch" } do
			local object = card:FindFirstChild(name, true)
			assert(object or name ~= "Watch" or toast ~= list[2], "no button")
			if object then
				assert(object.AbsolutePosition.Y + object.AbsoluteSize.Y <= bottom - 8, `{name} sticks out`)
				if name ~= "Watch" then
					assert(object.AbsoluteSize.Y >= 30, `{name} is {object.AbsoluteSize.Y} high`)
					assert(object.TextFits, `{name} is cut off`)
				end
			end
		end
	end
	world:assertNoErrors()
end)

test("toasts leave on their own, wait while hovered, and count repeats", function()
	local world, client, get = start()
	local Toasts = get("Stores/Toasts")
	client:run(function()
		Toasts.Show({ Kind = "success", Text = "Healed Bob." })
		Toasts.Show({ Kind = "success", Text = "Healed Bob." })
	end)
	world:run(0.5)
	expect(#cards(client), 1, "toasts")
	expect(find(client, "Toasts", "Count").Text, "×2", "count")
	client:hover(cards(client)[1])
	world:run(20)
	expect(#cards(client), 1, "toasts while hovered")
	client:hover(Vector2.new(20, 300))
	world:run(8)
	expect(#cards(client), 0, "toasts afterwards")
	expect(get("Theme/Motion").activeCount(), 0, "moving springs")
	world:assertNoErrors()
end)

test("a swipe dismisses a toast and a short one does not", function()
	local world, client, get = start()
	client:run(function()
		get("Stores/Toasts").Show({ Kind = "info", Text = "Swipe me.", Duration = 60 })
	end)
	world:run(0.5)
	local card = cards(client)[1]
	local from = card.AbsolutePosition + Vector2.new(40, 20)
	client:drag(from, from + Vector2.new(40, 0))
	world:run(0.5)
	expect(#cards(client), 1, "toasts after a short swipe")
	client:drag(from, from + Vector2.new(140, 0))
	world:run(0.5)
	expect(#cards(client), 0, "toasts after a swipe")
	world:assertNoErrors()
end)

test("only a few toasts are on screen at once", function()
	local world, client, get = start()
	client:run(function()
		for index = 1, 12 do
			get("Stores/Toasts").Show({ Kind = "info", Text = `Message {index}.` })
		end
	end)
	world:run(1)
	expect(#cards(client), 5, "toasts")
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------- announcements

test("announcements and toasts never cover one another", function()
	for _, screen in
		{
			{ "touch", Vector2.new(390, 844) },
			{ "touch", Vector2.new(844, 390) },
			{ "touch", Vector2.new(1024, 768) },
			{ "desktop", Vector2.new(1024, 640) },
			{ "desktop", Vector2.new(1920, 1080) },
		}
	do
		local world, client, get = start({ platform = screen[1], viewport = screen[2] })
		client:run(function()
			for index = 1, 5 do
				get("Stores/Toasts").Show({
					Kind = "info",
					Text = `Message {index}, which is long enough to need a second line on most screens.`,
				})
			end
			get("Stores/Announcements").Show({
				Title = "Server restart",
				Text = string.rep("Everything is saved. ", 8),
				Duration = 20,
			})
		end)
		world:run(1.5)
		local card = find(client, "Announcements", "Announcement")
		local bottom = card.AbsolutePosition.Y + card.AbsoluteSize.Y
		assert(#cards(client) > 0, "there are no toasts")
		for _, toast in cards(client) do
			local apart = toast.AbsolutePosition.Y >= bottom
				or toast.AbsolutePosition.X >= card.AbsolutePosition.X + card.AbsoluteSize.X
			assert(apart, `a toast covers the announcement at {screen[2]}`)
		end
		world:assertNoErrors()
	end
end)

--- Whether two objects share more than an edge.
local function overlap(a, b)
	local from, to = a.AbsolutePosition, a.AbsolutePosition + a.AbsoluteSize
	local otherFrom, otherTo = b.AbsolutePosition, b.AbsolutePosition + b.AbsoluteSize
	return from.X < otherTo.X - 0.5
		and otherFrom.X < to.X - 0.5
		and from.Y < otherTo.Y - 0.5
		and otherFrom.Y < to.Y - 0.5
end

local TOUCH_SCREENS = {
	Vector2.new(390, 844),
	Vector2.new(360, 640),
	Vector2.new(844, 390),
	Vector2.new(667, 375),
	Vector2.new(1024, 768),
}

test("with touch, what comes up by itself leaves the controls of windows free", function()
	for _, viewport in TOUCH_SCREENS do
		local world, client, get = start({ platform = "touch", viewport = viewport })
		local Windows, Toasts = get("Stores/Windows"), get("Stores/Toasts")
		local function comeUp()
			client:run(function()
				Toasts.Show({ Kind = "success", Text = "Muted Ada for 1 hour." })
				Toasts.Show({ Kind = "info", Text = "Another one." })
				get("Stores/Announcements").Show({ Title = "Restart", Text = "Soon.", Duration = 5 })
			end)
			world:run(1.2)
			local found = cards(client)
			assert(#found > 0, "there are no toasts")
			table.insert(found, find(client, "Announcements", "Announcement"))
			return found
		end

		client:run(function()
			Windows.OpenPanel({ Page = "commands" })
		end)
		world:run(1)
		for _, notice in comeUp() do
			local bottom = notice.AbsolutePosition.Y + notice.AbsoluteSize.Y
			local tabs = Windows.PanelTabs:get()
			assert(bottom <= viewport.Y - tabs, `{notice} covers the tabs at {viewport}`)
			for _, object in layer(client, "Panel"):GetDescendants() do
				local isHeader = object.Name == "Close"
					or object.Name == "Back"
					or object:IsA("TextBox") and object.PlaceholderText == "Search commands"
				if isHeader and client:isVisible(object) then
					assert(not overlap(notice, object), `{notice} covers {object} at {viewport}`)
				end
			end
		end
		world:run(8)
		client:run(Windows.ClosePanel)
		client:run(function()
			Windows.OpenBar("kick a")
		end)
		world:run(1)
		local line = find(client, "CommandBar", "Field")
		comeUp()
		local announcement = find(client, "Announcements", "Announcement")
		assert(not overlap(announcement, line), `the announcement covers the line at {viewport}`)
		for _, toast in cards(client) do
			assert(not overlap(toast, line), `a toast covers the line at {viewport}`)
			assert(
				not client:isVisible(announcement) or not overlap(toast, announcement),
				`a toast covers the announcement at {viewport}`
			)
		end
		world:run(9)
		expect(#layer(client, "Announcements"):GetChildren(), 0, "announcements left")
		world:assertNoErrors()
	end
end)

test("an announcement moves toasts over, and doesn't take them away", function()
	for _, viewport in { Vector2.new(390, 844), Vector2.new(1024, 768) } do
		local world, client, get = start({ platform = "touch", viewport = viewport })
		client:run(function()
			get("Stores/Announcements").Show({
				Title = "Server restart",
				Text = "This server restarts in five minutes. Finish what you are doing.",
				Duration = 6,
			})
			get("Stores/Toasts").Show({ Kind = "success", Text = "Muted Ada for 1 hour." })
			get("Stores/Toasts").Show({ Kind = "info", Text = "Another one." })
		end)
		local lowest = 0
		for _ = 1, 40 do
			world:run(1 / 30)
			for _, toast in cards(client) do
				lowest = math.max(lowest, toast.AbsolutePosition.Y + toast.AbsoluteSize.Y)
			end
		end
		expect(#cards(client), 2, "toasts")
		assert(lowest < viewport.Y / 2, `a toast went down to {lowest} at {viewport}`)
		world:assertNoErrors()
	end
end)

test("with touch, what comes up leaves the title of a listing free, however long it is", function()
	for _, viewport in { Vector2.new(390, 844), Vector2.new(360, 640), Vector2.new(844, 390) } do
		local world, client, get = start({ platform = "touch", viewport = viewport })
		local Windows, Toasts = get("Stores/Windows"), get("Stores/Toasts")
		for _, count in { 0, 1, 4, 7, 30 } do
			local rows = {}
			for index = 1, count do
				rows[index] = { Label = `Row {index}` }
			end
			client:run(Windows.ShowListing, { Title = "Rows", Rows = rows })
			world:run(1)
			client:run(function()
				for index = 1, 3 do
					Toasts.Show({
						Kind = "info",
						Text = `Message {index}, which needs a second line on most.`,
					})
				end
				get("Stores/Announcements").Show({ Title = "Restart", Text = "Soon.", Duration = 9 })
			end)
			world:run(1)
			local close = find(client, "Listing", "Close")
			assert(#cards(client) > 0, "there are no toasts")
			for _, toast in cards(client) do
				assert(not overlap(toast, close), `a toast covers the button at {viewport} with {count} rows`)
			end
			world:run(7)
			expect(#cards(client), 0, "toasts left")
			local announcement = find(client, "Announcements", "Announcement")
			assert(client:isVisible(announcement), "the announcement didn't come back")
			assert(
				not overlap(announcement, close),
				`the announcement covers the button at {viewport} with {count} rows`
			)
			client:run(Windows.CloseListing)
			world:run(9)
		end
		world:assertNoErrors()
	end
end)

test("on a phone held sideways, replies use the top bar while the command bar is open", function()
	for _, viewport in { Vector2.new(844, 390), Vector2.new(667, 375) } do
		local world, client, get = start({ platform = "touch", viewport = viewport })
		local Windows = get("Stores/Windows")
		world:invokeRemote(
			world.game.Players.Ada,
			world.game.ReplicatedStorage.Keystone.Request,
			"run",
			"countdown 95"
		)
		world:run(1)
		assert(client:isVisible(find(client, "Countdown", "Countdown")), "there is no countdown")
		client:run(Windows.OpenBar, "kick a")
		world:run(1)
		local line, launcher = find(client, "CommandBar", "Field"), find(client, "Launcher", "Launcher")
		client:run(function()
			get("Stores/Toasts").Show({
				Kind = "error",
				Text = "Nobody here is called bobb. Did you mean Bob?",
			})
			get("Stores/Toasts").Show({ Kind = "info", Text = "Another one." })
			get("Stores/Announcements").Show({ Title = "Restart", Text = "Soon.", Duration = 9 })
		end)
		world:run(1)
		assert(not client:isVisible(find(client, "Countdown", "Countdown")), "the countdown is in the way")
		assert(#cards(client) > 0, "there are no toasts")
		for _, toast in cards(client) do
			assert(not overlap(toast, line), `a toast covers the line at {viewport}`)
			assert(not overlap(toast, launcher), `a toast covers the launcher at {viewport}`)
		end
		world:run(7)
		local announcement = find(client, "Announcements", "Announcement")
		assert(client:isVisible(announcement), "the announcement didn't come back")
		assert(not overlap(announcement, line), `the announcement covers the line at {viewport}`)
		assert(not overlap(announcement, launcher), `the announcement covers the launcher at {viewport}`)
		client:run(Windows.CloseBar)
		world:run(1)
		assert(client:isVisible(find(client, "Countdown", "Countdown")), "the countdown didn't come back")
		world:assertNoErrors()
	end
end)

test("with touch, polls, the countdown, the launcher and announcements stay apart", function()
	for _, viewport in TOUCH_SCREENS do
		local world, client, get = start({ platform = "touch", viewport = viewport })
		local request = world.game.ReplicatedStorage.Keystone.Request
		local owner = world.game.Players.Ada
		world:invokeRemote(owner, request, "run", "countdown 95")
		world:invokeRemote(owner, request, "run", "poll Which map comes next? | Desert | Big forest | Sea")
		client:run(function()
			get("Stores/Announcements").Show({ Title = "Restart", Text = "In five minutes.", Duration = 20 })
			get("Stores/Toasts").Show({ Kind = "info", Text = "Something happened." })
		end)
		world:run(1.5)
		local shown = {
			find(client, "Poll", "Poll"),
			find(client, "Announcements", "Announcement"),
			find(client, "Countdown", "Countdown"),
			find(client, "Launcher", "Launcher"),
			cards(client)[1],
		}
		expect(#shown, 5, "things on the screen")
		for index, one in shown do
			for other = index + 1, #shown do
				assert(not overlap(one, shown[other]), `{one} covers {shown[other]} at {viewport}`)
			end
		end
		world:assertNoErrors()
	end
end)

test("announcements wait for one another", function()
	local world, client, get = start()
	local Announcements = get("Stores/Announcements")
	client:run(function()
		Announcements.Show({ Title = "One", Text = "First", Duration = 3 })
		Announcements.Show({ Title = "Two", Text = "Second", From = "Ada", Duration = 3 })
	end)
	world:run(1)
	expect(find(client, "Announcements", "Title").Text, "One", "first title")
	world:run(3)
	expect(find(client, "Announcements", "Title").Text, "Two", "second title")
	client:click(find(client, "Announcements", "Close"))
	world:run(5)
	expect(#layer(client, "Announcements"):GetChildren(), 0, "announcements left")
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- launcher

test("the buttons in the top bar stay above windows, and close what they opened", function()
	for _, viewport in TOUCH_SCREENS do
		local world, client, get = start({ platform = "touch", viewport = viewport })
		local Windows = get("Stores/Windows")
		local isCompact = get("Core/Device").Compact:get()
		for _, name in { "Panel", "Listing", "CommandBar" } do
			assert(
				layer(client, "Launcher").DisplayOrder > layer(client, name).DisplayOrder,
				`{name} is above the launcher`
			)
		end
		assert(layer(client, "Confirm").DisplayOrder > layer(client, "Launcher").DisplayOrder)

		client:click(find(client, "Launcher", "Panel"))
		world:run(1)
		expect(Windows.PanelOpen:get(), true, "the panel being open")
		client:click(find(client, "Launcher", "Panel"))
		world:run(1)
		expect(Windows.PanelOpen:get(), false, "the panel being open after another press")

		client:click(find(client, "Launcher", "Commands"))
		world:run(1)
		client:click(find(client, "Launcher", "Panel"))
		world:run(1)
		expect(Windows.PanelOpen:get(), true, "the panel being open over the command bar")
		if isCompact then
			expect(Windows.BarOpen:get(), false, "the command bar being open over the panel")
		end
		world:assertNoErrors()
	end
end)

----------------------------------------------------------------------------------------------- confirm

--- Asks and returns a table whose Answer is set once there is one.
local function ask(client, get, title)
	local result = {}
	local Questions = get("Stores/Questions")
	client:env().task.spawn(function()
		result.Answer = Questions.Ask({ Title = title or "Sure?", Text = "Really.", ConfirmLabel = "Do it" })
	end)
	return result
end

test("a question can be answered with the keyboard", function()
	local world, client, get = start()
	local result = ask(client, get)
	client:tapKey(Enum.KeyCode.Return)
	world:run(0.6)
	expect(result.Answer, nil, "answer to a key press that came with the question")
	client:tapKey(Enum.KeyCode.Return)
	world:run(0.6)
	expect(result.Answer, true, "answer to Enter")
	expect(client:focused(), nil, "focus afterwards")

	result = ask(client, get)
	world:run(0.6)
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.6)
	expect(result.Answer, false, "answer to Escape")
	expect(#layer(client, "Confirm"):GetChildren(), 0, "dialogs left")
	world:assertNoErrors()
end)

test("a question can be answered with the mouse, or by asking another", function()
	local world, client, get = start()
	local result = ask(client, get)
	world:run(0.6)
	for _, button in find(client, "Confirm", "Buttons"):GetChildren() do
		if button.Name == "Button" and says(button, "Do it") then
			client:click(button)
		end
	end
	expect(result.Answer, true, "answer to the button")
	world:run(0.6)

	result = ask(client, get)
	world:run(0.6)
	client:click(Vector2.new(20, 20))
	expect(result.Answer, false, "answer to a click outside")
	world:run(0.6)

	result = ask(client, get, "First?")
	world:run(0.6)
	local second = ask(client, get, "Second?")
	expect(result.Answer, false, "answer to the first question")
	expect(second.Answer, nil, "answer to the second question")
	world:run(0.6)
	client:tapKey(Enum.KeyCode.Return)
	expect(second.Answer, true, "answer to the second question")
	world:assertNoErrors()
end)

test("a question is as high as its parts, whatever Roblox makes of a label", function()
	for _, look in
		{
			{ Size = Vector2.new(1300, 900) },
			{ Size = Vector2.new(390, 844), Platform = "touch" },
			{ Size = Vector2.new(844, 390), Platform = "touch" },
		}
	do
		for _, danger in { true, false } do
			local world, client, get = start({ viewport = look.Size, platform = look.Platform })
			client:env().task.spawn(function()
				get("Stores/Questions").Ask({
					Title = "Run nuke?",
					Text = "Drops a bomb that destroys everything near where you look, and hurts everyone there. It takes a while.",
					Command = ";nuke me 400",
					ConfirmLabel = "Run nuke",
					Danger = danger,
				})
			end)
			world:run(1)
			local dialog = find(client, "Confirm", "Column")
			local function check(when)
				local last, count = dialog.AbsolutePosition.Y, 0
				for _, name in { "Title", "Text", "Command", "Buttons" } do
					local part = dialog:FindFirstChild(name, true)
					assert(part.AbsolutePosition.Y >= last, `{name} lies over what is above it {when}`)
					last = part.AbsolutePosition.Y + (if name == "Buttons" then part.AbsoluteSize.Y else 10)
				end
				for _, button in dialog.Buttons:GetChildren() do
					if button.Name == "Button" then
						count += 1
						local corner = button.AbsolutePosition + button.AbsoluteSize
						local edge = dialog.Parent.AbsolutePosition + dialog.Parent.AbsoluteSize
						assert(corner.X <= edge.X and corner.Y <= edge.Y, `a button sticks out {when}`)
					end
				end
				expect(count, 2, "buttons")
			end
			check("at first")
			local height = dialog.AbsoluteSize.Y
			assert(height > 120 and height < 330, `{height} pixels high`)
			for _, part in dialog:GetDescendants() do
				if part:IsA("Frame") then
					local way = part.AutomaticSize.Name
					assert(way == "None" or way == "X", `{part.Name} gets its height from what is in it`)
				end
			end
			for _, name in { "Title", "Text", "Command" } do
				dialog:FindFirstChild(name, true).Size = client:env().UDim2.new(1, 0, 0, 2000)
			end
			world:run(0.5)
			expect(dialog.AbsoluteSize.Y, height, "height with labels that are far too high")
			check("with such labels")
			world:assertNoErrors()
		end
	end
end)

----------------------------------------------------------------------------------------------- listing

test("a long listing only makes rows for what is in view, and can be searched", function()
	local world, client, get = start()
	local rows = {}
	for index = 1, 700 do
		rows[index] = { Label = `Player {index}`, Detail = `Id {index * 7}` }
	end
	client:run(function()
		get("Stores/Windows").ShowListing({ Title = "Everyone", Rows = rows })
	end)
	world:run(1)
	local list = find(client, "Listing", "List")
	local function rowAt(index)
		for _, row in list:GetChildren() do
			if row.Name == "Row" and row.Visible and row.LayoutOrder == index then
				return row
			end
		end
		return nil
	end
	expect(rowAt(1).Label.Text, "Player 1", "first row")
	client:scroll(list, -40)
	world:run(0.5)
	expect(rowAt(1), nil, "first row after scrolling")
	assert(#list:GetChildren() < 40, `{#list:GetChildren()} instances for the rows in view`)

	client:type(find(client, "Listing", "Input"), "player 699")
	world:run(0.5)
	expect(rowAt(1).Label.Text, "Player 699", "row found")
	expect(rowAt(2), nil, "second row")
	client:click(rowAt(1))
	world:run(0.5)
	expect(find(client, "Listing", "Footer").Visible, true, "details shown")
	client:type(find(client, "Listing", "Input"), "zzz")
	world:run(0.5)
	expect(find(client, "Listing", "EmptyState").Visible, true, "no matches shown")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ runner

test("dangerous commands ask first, and history keeps each line once", function()
	local world, client, get = start()
	local Runner = get("Stores/Runner")
	local results = client:run(function()
		return Runner.Run("  ping ")
	end)
	expect(results[1].Ok, true, "ping")
	client:run(function()
		Runner.Run("nosuchcommand")
		Runner.Run("ping")
	end)
	expect(table.concat(Runner.History:get(), ","), "nosuchcommand,ping", "history")
	expect(Runner.Usage:get().ping, 2, "times used")

	local name
	for _, command in get("Stores/Session").Catalog:get().Commands do
		if command.Dangerous then
			name = command.Name
		end
	end
	assert(name, "no command is marked as dangerous")
	local finished, outcome = false, nil
	client:env().task.spawn(function()
		outcome = Runner.Run(`{name} x`)
		finished = true
	end)
	world:run(0.6)
	expect(finished, false, "ran without asking")
	expect(find(client, "Confirm", "Command").Text, `{name} x`, "command shown")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.2)
	expect(finished, true, "answered")
	expect(outcome, nil, "outcome")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- interface

test("the server's messages reach the screen", function()
	local world, client = start()
	local push = world.game.ReplicatedStorage.Keystone.Push
	push:FireClient(client.player, "toast", { Kind = "warning", Text = "Careful." })
	push:FireClient(client.player, "announce", { Title = "Hello", Text = "All.", Duration = 5 })
	push:FireClient(client.player, "listing", { Title = "Empty", Rows = {}, Empty = "Nobody is muted" })
	push:FireClient(client.player, "open", {})
	world:run(1)
	expect(#cards(client), 1, "toasts")
	expect(find(client, "Announcements", "Title").Text, "Hello", "announcement")
	assert(says(find(client, "Listing", "EmptyState"), "Nobody is muted"), "the listing is not there")
	expect(find(client, "Panel", "Panel").Visible, true, "panel")
	world:assertNoErrors()
end)

test("keys open and close the command bar and panel, but not while typing in the game", function()
	local world, client, get = start()
	local Windows = get("Stores/Windows")
	client:tapKey(Enum.KeyCode.F4)
	world:run(0.5)
	expect(Windows.PanelOpen:get(), true, "panel after F4")
	client:tapKey(Enum.KeyCode.F4)
	expect(Windows.PanelOpen:get(), false, "panel after F4 again")
	client:tapKey(Enum.KeyCode.Semicolon)
	world:run(0.5)
	expect(Windows.BarOpen:get(), true, "command bar after the semicolon")
	expect(client:focused().Text, "", "text in it")
	client:tapKey(Enum.KeyCode.F4)
	expect(Windows.PanelOpen:get(), true, "panel after F4 in our own field")
	client:run(function()
		Windows.CloseBar()
		Windows.ClosePanel()
	end)
	world:run(1)

	local box
	client:run(function()
		local New, scope = get("Core/New"), get("Core/Scope").new()
		local gui = New(scope, "ScreenGui", { Name = "Game", Parent = client:gui() })
		box = New(scope, "TextBox", { Size = UDim2.fromOffset(200, 40), Parent = gui })
	end)
	client:focus(box)
	client:tapKey(Enum.KeyCode.Semicolon)
	client:tapKey(Enum.KeyCode.F4)
	expect(Windows.BarOpen:get(), false, "command bar while typing")
	expect(Windows.PanelOpen:get(), false, "panel while typing")
	world:assertNoErrors()
end)

test("other keys count as soon as the settings name them", function()
	local world, client, get = start()
	local Session, Windows = get("Stores/Session"), get("Stores/Windows")
	client:run(function()
		local catalog = table.clone(Session.Catalog:get())
		catalog.Interface = table.clone(catalog.Interface)
		catalog.Interface.PanelKey = "F6"
		Session.Catalog:set(catalog)
	end)
	client:tapKey(Enum.KeyCode.F4)
	expect(Windows.PanelOpen:get(), false, "panel after the old key")
	client:tapKey(Enum.KeyCode.F6)
	expect(Windows.PanelOpen:get(), true, "panel after the new key")
	world:assertNoErrors()
end)

test("the top bar buttons are for staff, and are large enough to touch", function()
	local world, client, get = start({ platform = "touch", viewport = Vector2.new(390, 844) })
	local button = find(client, "Launcher", "Commands")
	assert(button.AbsoluteSize.X >= 44 and button.AbsoluteSize.Y >= 44, "the button is too small")
	client:click(button)
	world:run(0.5)
	expect(get("Stores/Windows").BarOpen:get(), true, "command bar after a tap")

	world, client = start({ userId = PLAYER })
	expect(layer(client, "Launcher"), nil, "buttons for a player")
	world:assertNoErrors()
end)

test("nothing covers the game while everything is closed", function()
	local world, client, get = start()
	local Windows = get("Stores/Windows")
	client:run(Windows.OpenBar)
	client:run(Windows.OpenPanel)
	client:run(Windows.ShowListing, { Title = "Empty", Rows = {} })
	world:run(0.5)
	client:run(Windows.CloseBar)
	client:run(Windows.ClosePanel)
	client:run(Windows.CloseListing)
	world:run(1)
	for _, gui in client:gui():GetChildren() do
		for _, child in gui:GetChildren() do
			local isButton = child.Name == "Launcher" or child.Name == "ReportButton"
			if not isButton and child:IsA("GuiObject") and child.Visible then
				error(`{child:GetFullName()} is still visible`)
			end
		end
	end
	world:assertNoErrors()
end)

Harness.finish()
