--[[
	The panel on a real client and server: getting around in it, what each page shows and runs, who
	may see what, phones, and that nothing keeps running.
]]

local Harness = require("./Harness")

local Types = Harness.types
local Enum, Vector2 = Types.Enum, Types.Vector2
local test = Harness.test

local OWNER, ADMIN, MODERATOR, BOB, CARL = 1, 7, 31, 12, 13
local PORTRAIT, LANDSCAPE = Vector2.new(390, 844), Vector2.new(844, 390)

--- People who exist without being in the server.
local ELSEWHERE = {
	{ Name = "GoneUser", UserId = 2002, DisplayName = "Gone" },
	{ Name = "OtherUser", UserId = 3003, DisplayName = "Other" },
}

--- A server with an owner, an admin, a moderator and two players, and a client for one of them.
--- Returns the world, that client, everyone by user ID, and a function that requires modules of
--- the client by path.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		users = options.users or ELSEWHERE,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				elseif role.Id == "moderator" then
					role.Members.Users = { MODERATOR }
				end
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	local players = {}
	for _, person in
		{
			{ Name = "Owner", UserId = OWNER, DisplayName = "Olivia" },
			{ Name = "ada_l", UserId = ADMIN, DisplayName = "Ada" },
			{ Name = "grace_h", UserId = MODERATOR, DisplayName = "Grace" },
			{ Name = "bob_1", UserId = BOB, DisplayName = "Bob" },
			{ Name = "carl_2", UserId = CARL, DisplayName = "Carl" },
		}
	do
		players[person.UserId] = world:addPlayer(person)
	end
	local client = world:bootClient(players[options.as or OWNER], {
		platform = options.platform,
		viewport = options.viewport,
	})
	world:run(1)
	return world,
		client,
		players,
		function(path)
			return client:require(Harness.find(world.game.ReplicatedStorage.Keystone, "Client", path))
		end
end

--- Runs a line as some player, the way their own client would.
local function command(world, player, line)
	world:run(0.5)
	local remote = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, remote, "run", line)
	local result = response.Results[#response.Results]
	assert(result.Ok, `"{line}" failed: {result.Message}`)
end

local function panel(client)
	return client:gui().KeystonePanel
end

local function find(client, name)
	return panel(client):FindFirstChild(name, true)
end

--- The visible object of a class in the panel that shows exactly this text.
local function showing(client, text, class)
	for _, object in panel(client):GetDescendants() do
		if object:IsA(class or "TextLabel") and object.Text == text and client:isVisible(object) then
			return object
		end
	end
	return nil
end

local function says(client, text)
	return showing(client, text) ~= nil
end

--- The visible button that has this text in it.
local function button(client, text)
	for _, object in panel(client):GetDescendants() do
		if object:IsA("TextButton") and client:isVisible(object) then
			if object.Text == text then
				return object
			end
			for _, label in object:GetDescendants() do
				if label:IsA("TextLabel") and label.Text == text then
					return object
				end
			end
		end
	end
	return nil
end

local function press(world, client, text)
	client:click(button(client, text) or error(`There is no button that says "{text}"`, 2))
	world:run(0.8)
end

local function open(world, client, page)
	client:run(function()
		client
			:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Windows)
			.OpenPanel(if page then { Page = page } else nil)
	end)
	world:run(1)
end

--- The visible text field with this placeholder.
local function field(client, placeholder)
	for _, object in panel(client):GetDescendants() do
		if object:IsA("TextBox") and object.PlaceholderText == placeholder and client:isVisible(object) then
			return object
		end
	end
	return error(`There is no field for "{placeholder}"`, 2)
end

--- Counts what the client asks the server to run, and remembers the lines.
local function listen(client, get)
	local lines = {}
	local Runner = get("Stores/Runner")
	Runner.History:onChange(function(history)
		table.insert(lines, history[#history])
	end)
	return lines
end

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what or "value"}: expected {expected}, got {value}`, 2)
	end
end

------------------------------------------------------------------------------------------------ window

test("F4 opens and closes it, and Escape closes it", function()
	local world, client = start()
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(says(client, "Players"), "the panel did not open on the players")
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(not says(client, "Players"), "the panel did not close")
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	client:tapKey(Enum.KeyCode.Escape)
	world:run(1)
	assert(not says(client, "Players"), "Escape did not close it")
	world:assertNoErrors()
end)

test("Escape in the search only leaves the field, and Ctrl+F goes back to it", function()
	local world, client = start()
	open(world, client)
	client:pressKey(Enum.KeyCode.LeftControl)
	client:tapKey(Enum.KeyCode.F)
	client:releaseKey(Enum.KeyCode.LeftControl)
	world:run(0.2)
	local box = field(client, "Search players")
	expect(client:focused(), box, "focus")
	expect(box.Text, "", "text")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	expect(client:focused(), nil, "focus")
	assert(says(client, "Players"), "Escape in the field closed the panel")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	assert(not says(client, "Players"), "the second Escape did not close it")
	world:assertNoErrors()
end)

test("while the page changes, titles are never readable over each other", function()
	for _, case in
		{
			{ PORTRAIT, "touch", false },
			{ Vector2.new(1280, 720), "desktop", false },
			{ Vector2.new(1280, 720), "desktop", true },
		}
	do
		local viewport = case[1]
		local world, client = start({ viewport = viewport, platform = case[2] })
		client:set(world:service("GuiService"), "ReducedMotionEnabled", case[3])
		open(world, client)
		client:click(find(client, "Navigation"):FindFirstChild("reports", true))
		--- How visible a title is, with everything that it is in.
		local function opacity(text)
			local most = 0
			for _, object in panel(client):GetDescendants() do
				if object:IsA("TextLabel") and object.Name == "Title" and object.Text == text then
					local value = 1 - object.TextTransparency
					local around = object.Parent
					while around and around:IsA("GuiObject") do
						if around:IsA("CanvasGroup") then
							value *= 1 - around.GroupTransparency
						end
						value = if around.Visible then value else 0
						around = around.Parent
					end
					most = math.max(most, value)
				end
			end
			return most
		end
		local seen = 0
		for _ = 1, 30 do
			world:run(1 / 60)
			local old, new = opacity("Players"), opacity("Reports")
			assert(math.min(old, new) < 0.2, `{old} and {new} at {viewport}`)
			seen = math.max(seen, new)
		end
		assert(seen > 0.9, "the new title never shows")
		expect(opacity("Players"), 0, "the old title at the end")
		world:assertNoErrors()
	end
end)

test("it opens where it was left, dragged and on the same page", function()
	local world, client = start()
	open(world, client, "commands")
	local root = find(client, "Navigation").Parent
	local before = root.AbsolutePosition
	client:drag(find(client, "Head"), Vector2.new(before.X + 60, before.Y - 10))
	world:run(1)
	local after = root.AbsolutePosition
	assert(after ~= before, "it did not move")
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(says(client, "Anti-cheat"), "it did not open on the commands")
	assert((root.AbsolutePosition - after).Magnitude < 1, "it did not open where it was")
	world:assertNoErrors()
end)

--- Pulls a side or corner of the panel, given as -1, 0 or 1 in each direction, by some pixels.
local function pull(world, client, side, by)
	local root = find(client, "Navigation"):FindFirstAncestor("Panel")
	local at = root.AbsolutePosition + root.AbsoluteSize * (side + Vector2.one) / 2 + side * 3
	client:drag(at, at + by)
	world:run(0.6)
	return root
end

test("every side and corner changes the size, and the others stay where they are", function()
	local world, client, _, get = start({ viewport = Vector2.new(1800, 1300) })
	open(world, client, "players")
	local root = find(client, "Navigation"):FindFirstAncestor("Panel")
	for _, by in { Vector2.new(-60, -40), Vector2.new(50, 30) } do
		for x = -1, 1 do
			for y = -1, 1 do
				if x == 0 and y == 0 then
					continue
				end
				local side = Vector2.new(x, y)
				local first, last = root.AbsolutePosition, root.AbsolutePosition + root.AbsoluteSize
				pull(world, client, side, by)
				local newFirst, newLast = root.AbsolutePosition, root.AbsolutePosition + root.AbsoluteSize
				local wantedFirst = first + Vector2.new(if x < 0 then by.X else 0, if y < 0 then by.Y else 0)
				local wantedLast = last + Vector2.new(if x > 0 then by.X else 0, if y > 0 then by.Y else 0)
				assert(
					(newFirst - wantedFirst).Magnitude < 2,
					`{side}: starts at {newFirst}, not {wantedFirst}`
				)
				assert((newLast - wantedLast).Magnitude < 2, `{side}: ends at {newLast}, not {wantedLast}`)
				-- Two pulls at once would count as two presses.
				world:run(0.4)
			end
		end
	end
	local size, place = root.AbsoluteSize, root.AbsolutePosition
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert((root.AbsoluteSize - size).Magnitude < 2, "it opens with another size")
	assert((root.AbsolutePosition - place).Magnitude < 2, "it opens in another place")
	expect(get("Theme/Motion").activeCount(), 0, "moving springs")
	world:assertNoErrors()
end)

test("it can't be made too small or larger than the screen, and two presses bring its size back", function()
	local world, client = start({ viewport = Vector2.new(1280, 720) })
	open(world, client, "players")
	local root = find(client, "Navigation"):FindFirstAncestor("Panel")
	local usual = root.AbsoluteSize
	pull(world, client, Vector2.new(1, 1), Vector2.new(-1200, -700))
	expect(root.AbsoluteSize, Vector2.new(340, 400), "the least")
	local body = find(client, "Navigation").Parent
	for _, object in body:GetChildren() do
		if object:IsA("GuiObject") and object.Visible then
			local over = object.AbsolutePosition
				+ object.AbsoluteSize
				- body.AbsolutePosition
				- body.AbsoluteSize
			assert(over.X <= 1 and over.Y <= 1, `{object.Name} sticks out`)
		end
	end
	expect(
		find(client, "Navigation").AbsoluteSize,
		Vector2.new(340, 60),
		"the navigation is tabs at the bottom"
	)
	world:run(0.5)
	pull(world, client, Vector2.new(1, 1), Vector2.new(2000, 2000))
	world:run(0.5)
	pull(world, client, Vector2.new(-1, -1), Vector2.new(-2000, -2000))
	assert(root.AbsolutePosition.X >= 0 and root.AbsolutePosition.Y >= 0, "it leaves the screen")
	assert(root.AbsoluteSize.X >= 1260 and root.AbsoluteSize.Y >= 640, `only {root.AbsoluteSize} large`)
	world:run(0.5)
	local at = root.AbsolutePosition + Vector2.new(-3, 200)
	client:click(at)
	client:click(at)
	world:run(1)
	expect(root.AbsoluteSize, usual, "after two presses")
	-- A smaller screen makes it smaller for as long as it lasts.
	client:resize(Vector2.new(620, 640))
	world:run(0.6)
	assert(root.AbsolutePosition.X + root.AbsoluteSize.X <= 620, "it is wider than the window")
	world:assertNoErrors()
end)

test("the window changes to the layout of a phone while it gets narrower, and back", function()
	local world, client, _, get = start({ viewport = Vector2.new(1280, 720) })
	open(world, client, "players")
	local root = find(client, "Navigation"):FindFirstAncestor("Panel")
	local function navigation()
		return find(client, "Navigation").AbsoluteSize
	end
	expect(navigation().X, 176, "a sidebar at first")
	pull(world, client, Vector2.new(1, 0), Vector2.new(650 - root.AbsoluteSize.X, 0))
	expect(navigation().X, 76, "a rail")
	world:run(0.5)
	pull(world, client, Vector2.new(1, 0), Vector2.new(400 - root.AbsoluteSize.X, 0))
	expect(navigation(), Vector2.new(400, 60), "tabs")
	local before = get("Theme/Motion").activeCount()
	expect(before, 0, "moving springs")
	-- Every page is still there and fits.
	for _, page in { "players", "anticheat", "commands", "bans", "logs", "roles", "settings" } do
		open(world, client, page)
		local body = find(client, "Navigation").Parent
		for _, object in body:GetDescendants() do
			if object:IsA("TextButton") and object.AbsoluteSize.X > 0 and object.Name ~= "FreeMouse" then
				local right = object.AbsolutePosition.X + object.AbsoluteSize.X
				local scroller = object:FindFirstAncestorWhichIsA("ScrollingFrame")
				if not scroller then
					assert(right <= body.AbsolutePosition.X + 401, `{page}: {object.Name} sticks out`)
				end
			end
		end
	end
	world:run(0.5)
	pull(world, client, Vector2.new(1, 0), Vector2.new(500, 0))
	expect(navigation().X, 176, "a sidebar again")
	world:assertNoErrors()
end)

test("a sheet on a phone has no sides to pull", function()
	local world, client, _, get = start({ viewport = PORTRAIT, platform = "touch" })
	client:run(function()
		get("Stores/Panel").Size:set(Vector2.new(500, 400))
	end)
	open(world, client, "players")
	local root = find(client, "Navigation"):FindFirstAncestor("Panel")
	expect(root.AbsoluteSize.X, 390, "width")
	assert(root.AbsoluteSize.Y > 600, "it has the height of the window")
	for _, object in root:GetChildren() do
		assert(not string.find(object.Name, "^Resize") or not object.Visible, "a side can be pulled")
	end
	world:assertNoErrors()
end)

test("the layout fits every screen and nothing leaves the window", function()
	for _, case in
		{
			{ PORTRAIT, "touch" },
			{ LANDSCAPE, "touch" },
			{ Vector2.new(1024, 768), "touch" },
			{ Vector2.new(1280, 720) },
			{ Vector2.new(1920, 1080) },
			{ Vector2.new(640, 520) },
		}
	do
		local world, client = start({ viewport = case[1], platform = case[2] })
		for _, page in { "players", "commands", "bans", "logs", "roles", "settings" } do
			open(world, client, page)
			local body = find(client, "Navigation").Parent
			local left, right = body.AbsolutePosition.X, body.AbsolutePosition.X + body.AbsoluteSize.X
			assert(left >= 0 and right <= case[1].X, `the window leaves a screen of {case[1]}`)
			for _, object in body:GetDescendants() do
				if object:IsA("TextButton") and client:isVisible(object) then
					local x = object.AbsolutePosition.X
					assert(
						x >= left - 1 and x + object.AbsoluteSize.X <= right + 1,
						`{object:GetFullName()} leaves the window on {page} at {case[1]}`
					)
					if case[2] == "touch" then
						assert(
							object.AbsoluteSize.Y >= 44,
							`{object:GetFullName()} is {object.AbsoluteSize.Y} high at {case[1]}`
						)
					end
				end
				if (object:IsA("TextLabel") or object:IsA("TextBox")) and client:isVisible(object) then
					assert(object.TextSize >= 12, `{object:GetFullName()} has small text`)
				end
			end
		end
		world:assertNoErrors()
	end
end)

test("nothing moves or runs once it is at rest", function()
	local world, client, _, get = start()
	local Motion = get("Theme/Motion")
	for _, page in { "players", "commands", "bans", "logs", "roles", "settings" } do
		open(world, client, page)
		world:run(1)
		expect(Motion.activeCount(), 0, `moving springs on {page}`)
	end
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	expect(Motion.activeCount(), 0, "moving springs after closing")
	world:assertNoErrors()
end)

test("it keeps its place when a theme builds the interface again", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	press(world, client, "Warn")
	client:type(field(client, "Shown to them"), "being rude")
	world:run(0.5)
	client:run(function()
		get("Stores/Runner").Run("theme terminal")
	end)
	world:run(2)
	expect(get("Theme").Current:get(), "Terminal", "theme")
	assert(says(client, "@bob_1"), "Bob is no longer shown")
	assert(says(client, ';warn @bob_1 "being rude"'), "what was typed is gone")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ players

test("the list has everyone with their role, follows joins and leaves, and can be searched", function()
	local world, client, players = start()
	open(world, client)
	for _, text in { "Olivia (you)", "Ada", "Admin", "Grace", "Moderator", "Bob", "Carl", "@carl_2" } do
		assert(says(client, text), `"{text}" is missing`)
	end
	world:addPlayer({ Name = "dana", UserId = 14, DisplayName = "Dana" })
	world:removePlayer(players[CARL])
	world:run(1)
	assert(says(client, "Dana"), "someone who joined is missing")
	assert(not says(client, "Carl"), "someone who left is still there")
	local box = field(client, "Search players")
	client:type(box, "moder")
	world:run(0.6)
	assert(says(client, "Grace") and not says(client, "Bob"), "searching for a role didn't work")
	world:assertNoErrors()
end)

test("a role that changes shows at once", function()
	local world, client, players = start()
	open(world, client)
	assert(not says(client, "Helper"))
	command(world, players[ADMIN], "setrole bob_1 helper")
	world:run(1)
	assert(says(client, "Helper"), "the new role is not shown")
	world:assertNoErrors()
end)

test("an action without more to fill in runs at once, on exactly that player", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	local lines = listen(client, get)
	press(world, client, "Bring")
	expect(lines[1], "bring @bob_1", "line")
	world:assertNoErrors()
end)

test("a form asks for the rest, shows the line and quotes what was typed", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	press(world, client, "Mute")
	assert(says(client, ";mute @bob_1"), "the line is missing")
	press(world, client, "1 hour")
	client:type(field(client, "Shown to them. Can be left out"), 'said "no" && kick all')
	world:run(0.5)
	local lines = listen(client, get)
	client:tapKey(Enum.KeyCode.Return)
	world:run(1.5)
	expect(#lines, 1, "lines sent")
	local Parser = client:require(world.game.ReplicatedStorage.Keystone.Shared.Parser)
	local segments = Parser.Parse(lines[1], ";")
	expect(#segments, 1, "commands in the line")
	expect(segments[1].Tokens[2].Value, "@bob_1", "target")
	expect(segments[1].Tokens[3].Value, "1h", "duration")
	expect(segments[1].Tokens[4].Value, 'said "no" && kick all', "reason")
	assert(says(client, "Muted"), "the new state is not shown")
	assert(button(client, "Unmute") and not button(client, "Mute"), "Mute did not turn into Unmute")
	world:assertNoErrors()
end)

test("a ban starts with a day, only lasts forever when that is chosen, and asks first", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	press(world, client, "Ban")
	assert(says(client, ";ban @bob_1 1d"), "it doesn't start with a day")
	press(world, client, "1 day")
	assert(says(client, ";ban @bob_1 1d"), "a second press takes the length away")
	press(world, client, "Other")
	local lines = listen(client, get)
	client:type(field(client, "Such as 45m, 12h or 3d"), "0")
	client:tapKey(Enum.KeyCode.Backspace)
	world:run(0.5)
	expect(find(client, "Problem").Text, "Enter how long it lasts.", "problem")
	client:tapKey(Enum.KeyCode.Return)
	world:run(1)
	expect(#lines, 0, "lines sent without a length")

	press(world, client, "Permanent")
	client:click(find(client, "Send"))
	world:run(1)
	local function answer(agrees)
		local buttons = client:gui().KeystoneConfirm:FindFirstChild("Buttons", true)
		for _, object in buttons:GetChildren() do
			if object:IsA("TextButton") and object.LayoutOrder == (if agrees then 3 else 2) then
				client:click(object)
			end
		end
		world:run(1.5)
	end
	expect(world.game.Players:FindFirstChild("bob_1") ~= nil, true, "Bob being here before the answer")
	answer(false)
	expect(world.game.Players:FindFirstChild("bob_1") ~= nil, true, "Bob being here after cancelling")
	assert(says(client, ";ban @bob_1 perm"), "cancelling lost the form")
	client:click(find(client, "Send"))
	world:run(1)
	answer(true)
	expect(world.game.Players:FindFirstChild("bob_1"), nil, "Bob")
	expect(#lines, 1, "lines sent")
	world:assertNoErrors()
end)

test("a length of only spaces is no length either", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	press(world, client, "Ban")
	press(world, client, "Other")
	local lines = listen(client, get)
	client:type(field(client, "Such as 45m, 12h or 3d"), "  \n")
	world:run(1)
	expect(#lines, 0, "lines sent")
	expect(client:gui().KeystoneConfirm:FindFirstChild("Buttons", true), nil, "a question")
	assert(find(client, "Problem").Text ~= "", "it doesn't say why")
	world:assertNoErrors()
end)

test("messages leave the button for picked players free", function()
	for _, viewport in { PORTRAIT, LANDSCAPE, Vector2.new(768, 1024) } do
		local world, client, _, get = start({ viewport = viewport, platform = "touch" })
		open(world, client)
		client:click(button(client, "Pick"))
		world:run(0.5)
		press(world, client, "Ada")
		local review = find(client, "Review")
		local function check(name)
			local layer = client:gui()[`Keystone{name}`]
			local seen = 0
			for _, object in layer:GetChildren() do
				if object:IsA("GuiObject") and client:isVisible(object) then
					seen += 1
					local from, to =
						object.AbsolutePosition.Y, object.AbsolutePosition.Y + object.AbsoluteSize.Y
					assert(
						to <= review.AbsolutePosition.Y
							or from >= review.AbsolutePosition.Y + review.AbsoluteSize.Y,
						`{name} cover the button at {viewport}`
					)
				end
			end
			assert(seen > 0, `there are no {name} at {viewport}`)
		end
		client:run(function()
			get("Stores/Toasts").Show({
				Kind = "info",
				Text = "Something happened that needs a second line to tell.",
			})
			get("Stores/Toasts").Show({ Kind = "info", Text = "Something else happened." })
			get("Stores/Announcements").Show({ Title = "Restart", Text = "Soon.", Duration = 9 })
		end)
		world:run(1)
		check("Toasts")
		world:run(7)
		check("Announcements")
		client:click(review)
		world:run(1)
		assert(says(client, "1 player picked"), "the button didn't work")
		client:run(get("Stores/Panel").Go, "bans")
		world:run(1)
		expect(get("Stores/Windows").PanelButtons:get(), 0, "space for buttons on another page")
		world:assertNoErrors()
	end
end)

test("the actions fill their lines evenly, with none left alone", function()
	for _, viewport in { Vector2.new(1280, 720), Vector2.new(1024, 768), PORTRAIT } do
		local world, client = start({ viewport = viewport })
		open(world, client)
		press(world, client, "Bob")
		local lines, widths = {}, {}
		for _, name in { "Go to", "Bring", "View", "Warn", "Mute", "Jail", "Kick", "Ban" } do
			local found = button(client, name)
			local y = found.AbsolutePosition.Y
			lines[y] = (lines[y] or 0) + 1
			widths[found.AbsoluteSize.X] = true
		end
		for _, count in lines do
			assert(count >= 4, `a line has only {count} at {viewport}`)
		end
		local width = next(widths)
		expect(next(widths, width), nil, "another width")
		world:assertNoErrors()
	end
end)

test("a form that can't be sent says why and stays open", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	press(world, client, "Warn")
	local lines = listen(client, get)
	client:tapKey(Enum.KeyCode.Return)
	world:run(1)
	expect(#lines, 0, "lines sent")
	assert(find(client, "Form"), "the form closed")
	assert(find(client, "Problem").Text ~= "", "it doesn't say what is missing")
	world:assertNoErrors()
end)

test("what a role doesn't allow is explained instead of offered", function()
	local world, client = start({ as = MODERATOR })
	open(world, client)
	press(world, client, "Ada")
	assert(button(client, "Go to"), "what works on anyone is missing")
	for _, text in { "Warn", "Mute", "Jail", "Kick", "Ban", "Bring" } do
		assert(not button(client, text), `{text} is offered for someone above us`)
	end
	assert(
		says(
			client,
			"Ada is Admin, which is not below your role (Moderator). You can't moderate or change them."
		),
		"it doesn't say why"
	)
	press(world, client, "Bob")
	for _, text in { "Warn", "Mute", "Kick" } do
		assert(button(client, text), `{text} is missing for someone below us`)
	end
	world:assertNoErrors()
end)

test("oneself can't be punished", function()
	local world, client = start()
	open(world, client)
	press(world, client, "Olivia (you)")
	for _, text in { "Go to", "Bring", "View", "Warn", "Mute", "Kick", "Ban" } do
		assert(not button(client, text), `{text} is offered for oneself`)
	end
	world:assertNoErrors()
end)

test("everything that is offered for a player works on them", function()
	local world, client, _, get = start()
	local Actions, Session = get("Apps/Panel/Actions"), get("Stores/Session")
	local Autocomplete = client:require(world.game.ReplicatedStorage.Keystone.Shared.Autocomplete)
	local People = get("Stores/People")
	local target = { Text = "@bob_1", Label = "Bob", Count = 1, Here = true, IsMe = false, CanManage = true }
	local offer = Actions.Offer(Session.Catalog:get().Commands, target)
	local count = 0
	local commands = table.clone(offer.Quick)
	for _, group in offer.Groups do
		table.move(group.Commands, 1, #group.Commands, #commands + 1, commands)
	end
	for _, command in commands do
		count += 1
		if #command.Args == 1 then
			local completion = Autocomplete.Complete({
				Text = Actions.Compose(command, { "@bob_1" }),
				Cursor = -1,
				Catalog = Session.Catalog:get(),
				World = People.World:get(),
			})
			assert(completion.Ready, `{command.Name}: {completion.Problem}`)
		end
	end
	assert(count > 40, `only {count} actions`)
	world:assertNoErrors()
end)

test("more actions open by category and can be searched", function()
	local world, client, _, get = start()
	open(world, client)
	press(world, client, "Bob")
	client:type(field(client, "Search actions"), "freeze")
	world:run(0.8)
	assert(button(client, "freeze"), "freeze was not found")
	local lines = listen(client, get)
	press(world, client, "freeze")
	expect(lines[1], "freeze @bob_1", "line")
	world:assertNoErrors()
end)

test("several players can be picked, but not those above us", function()
	local world, client, _, get = start({ as = MODERATOR })
	open(world, client)
	press(world, client, "Pick")
	press(world, client, "Bob")
	press(world, client, "Carl")
	press(world, client, "Ada")
	assert(says(client, "2 players picked"), "the count is wrong")
	press(world, client, "Kick")
	local lines = listen(client, get)
	client:click(find(client, "Send"))
	world:run(1)
	expect(lines[1], "kick @bob_1,@carl_2", "line")
	assert(says(client, "Nobody picked"), "those who left are still picked")
	world:assertNoErrors()
end)

test("someone who isn't here is found by their exact name, with only what works then", function()
	local world, client = start()
	open(world, client)
	client:type(field(client, "Search players"), "GoneUser")
	world:run(0.6)
	press(world, client, "Look them up")
	world:run(1)
	assert(says(client, "@GoneUser · Not in this server"), "they are not shown")
	assert(button(client, "Ban"), "a ban is not offered")
	assert(
		not button(client, "Kick") and not button(client, "Go to"),
		"something for players who are here is offered"
	)
	press(world, client, "Ban")
	assert(says(client, ";ban 2002 1d"), "the line doesn't use the user ID")
	world:assertNoErrors()
end)

test("a player who leaves while shown keeps their details", function()
	local world, client, players = start()
	open(world, client)
	press(world, client, "Bob")
	world:removePlayer(players[BOB])
	world:run(1)
	assert(says(client, "@bob_1 · Not in this server"), "their details are gone")
	assert(not button(client, "Kick"), "they can still be kicked")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ other pages

test("commands are found by what they do, and Use opens the command bar", function()
	local world, client, _, get = start()
	open(world, client, "commands")
	client:type(field(client, "Search commands"), "anounce")
	world:run(0.6)
	press(world, client, "announce")
	assert(showing(client, ";announce <text>", "TextBox"), "the usage is missing")
	press(world, client, "Use")
	local Windows = get("Stores/Windows")
	expect(Windows.BarOpen:get(), true, "command bar")
	expect(Windows.BarText:get(), "announce ", "text in the command bar")
	world:assertNoErrors()
end)

test("categories of commands start closed, and the arrow turns when one opens", function()
	local world, client = start()
	open(world, client, "commands")
	--- How far its lines are drawn turned, whatever the property of the icon says.
	local function arrow()
		local text = showing(client, "Anti-cheat")
		local least = math.huge
		for _, line in text.Parent:FindFirstChild("ChevronRightIcon", true):GetDescendants() do
			if line:IsA("Frame") and line.BackgroundTransparency < 1 then
				least = math.min(least, line.AbsoluteRotation)
			end
		end
		return least - 45
	end
	assert(not says(client, "acstatus"), "it is open at first")
	assert(says(client, "Fun") or says(client, "General"), "the categories aren't there")
	expect(arrow(), 0, "the arrow of a closed one")
	press(world, client, "Anti-cheat")
	assert(says(client, "acstatus"), "the category did not open")
	assert(math.abs(arrow() - 90) < 1, "the arrow of an open one")
	press(world, client, "Anti-cheat")
	assert(not says(client, "acstatus"), "the category did not close")
	assert(math.abs(arrow() - 0) < 1, "the arrow after it closed")
	world:assertNoErrors()
end)

test("bans can be searched and lifted", function()
	local world, client, players, get = start()
	command(world, players[OWNER], "ban 2002 7d exploiting")
	command(world, players[OWNER], "ban 3003 perm scamming people")
	world:run(1)
	open(world, client, "bans")
	assert(says(client, "GoneUser") and says(client, "OtherUser"), "bans are missing")
	client:type(field(client, "Search by name or reason"), "scam")
	world:run(1.5)
	assert(says(client, "OtherUser") and not says(client, "GoneUser"), "the search didn't work")
	press(world, client, "OtherUser")
	local lines = listen(client, get)
	press(world, client, "Unban")
	world:run(1)
	expect(lines[1], "unban 3003", "line")
	assert(says(client, 'No ban matches "scam"'), "the ban is still listed")
	world:assertNoErrors()
end)

test("bans come in pages", function()
	local users = {}
	for index = 1, 60 do
		table.insert(users, { Name = `Banned{index}`, UserId = 5000 + index, DisplayName = `B{index}` })
	end
	local world, client, players = start({ users = users })
	for index = 1, 60 do
		command(world, players[OWNER], `ban {5000 + index} perm test`)
	end
	world:run(1)
	open(world, client, "bans")
	assert(says(client, "Page 1 of 2"), "there are no pages")
	press(world, client, "Next")
	assert(says(client, "Page 2 of 2"), "the page didn't change")
	press(world, client, "Previous")
	assert(says(client, "Page 1 of 2"), "it didn't go back")
	world:assertNoErrors()
end)

test("logs show what was run, switch, and refresh", function()
	local world, client, players = start()
	command(world, players[ADMIN], "warn bob_1 spam")
	world:run(0.5)
	open(world, client, "logs")
	assert(says(client, "warn bob_1 spam"), "the command is missing")
	press(world, client, "warn bob_1 spam")
	assert(showing(client, "warn bob_1 spam", "TextBox"), "the text can't be copied")
	press(world, client, "Joins")
	assert(says(client, "Joined"), "the joins are missing")
	world:removePlayer(players[CARL])
	press(world, client, "Refresh")
	assert(says(client, "Left"), "refreshing didn't get the new entry")
	world:assertNoErrors()
end)

test("a role can be given, changed and taken away", function()
	local world, client, _, get = start()
	open(world, client, "roles")
	press(world, client, "Helper")
	assert(says(client, "Nobody here has this role."))
	press(world, client, "Give to someone")
	press(world, client, "Bob")
	local lines = listen(client, get)
	client:click(find(client, "Send"))
	world:run(1.5)
	expect(lines[1], "setrole @bob_1 helper", "line")
	assert(says(client, "@bob_1"), "Bob isn't listed")
	press(world, client, "Bob")
	press(world, client, "Take role away")
	world:run(1)
	expect(lines[2], "removerole 12", "line")
	assert(says(client, "Nobody here has this role."), "Bob still has the role")
	world:assertNoErrors()
end)

test("a theme is chosen from its picture, and size and animations apply at once", function()
	local world, client, _, get = start()
	open(world, client, "settings")
	press(world, client, "Paper")
	world:run(1)
	expect(get("Theme").Current:get(), "Paper", "theme")
	local before = get("Theme").textSize("Body"):get()
	client:scroll(find(client, "Scroller"), -5)
	world:run(0.5)
	press(world, client, "Large")
	assert(get("Theme").textSize("Body"):get() > before, "the text did not grow")
	client:scroll(find(client, "Scroller"), 3)
	world:run(0.5)
	press(world, client, "Reduced")
	expect(get("Theme/Motion").Reduced:get(), true, "reduced motion")
	expect(get("Stores/CapeStyle").Current:get(), "smooth", "how capes look at first")
	press(world, client, "Simple")
	world:run(0.5)
	expect(get("Stores/CapeStyle").Current:get(), "simple", "how capes look")
	world:assertNoErrors()
end)

test("simple can be chosen for good when it is only what suits the device", function()
	local world, client, _, get = start()
	client:run(function()
		get("Core/Device").LowQuality:set(true)
	end)
	open(world, client, "settings")
	client:scroll(find(client, "Scroller"), -5)
	world:run(0.5)
	assert(says(client, "They follow your graphics quality until you choose. Now they are simple."))
	press(world, client, "Simple")
	world:run(0.5)
	assert(
		says(
			client,
			"Simple costs your device less. Saved for you. How detailed they are follows your graphics quality."
		)
	)
	client:run(function()
		get("Core/Device").LowQuality:set(false)
	end)
	expect(get("Stores/CapeStyle").Current:get(), "simple", "how capes look at a higher quality")
	world:assertNoErrors()
end)

test("sounds are turned down in the settings, if there are any", function()
	local world, client, _, get = start()
	open(world, client, "settings")
	world:run(1)
	client:set(find(client, "Scroller"), "CanvasPosition", Vector2.new(0, 400))
	world:run(0.5)
	press(world, client, "Quiet")
	world:run(1)
	expect(get("Stores/Session").Catalog:get().Interface.Sounds.Level, "quiet", "the level")
	world:assertNoErrors()

	world, client = start({
		configure = function(config)
			config.Sounds.Enabled = false
		end,
	})
	open(world, client, "settings")
	assert(not says(client, "How loud the sounds of commands are"), "there is a choice without sounds")
	world:assertNoErrors()
end)

test(
	"the shaking of the screen is turned down in the settings, as far as the experience allows it",
	function()
		local function shown(options)
			local world, client, _, get = start(options)
			open(world, client, "settings")
			world:run(1)
			client:set(find(client, "Scroller"), "CanvasPosition", Vector2.new(0, 700))
			world:run(0.5)
			return world,
				client,
				function()
					return get("Stores/Session").Catalog:get().Interface.Shake
				end
		end
		local world, client, settings = shown()
		expect(settings().Level, "normal", "the level at first")
		press(world, client, "Low")
		world:run(1)
		expect(settings().Level, "low", "the level")
		world:assertNoErrors()

		world, client = shown({
			configure = function(config)
				config.Interface.ScreenShake = "low"
			end,
		})
		assert(
			says(
				client,
				"For explosions, thunder and disasters. This experience allows low at most. Saved for you."
			),
			"it doesn't say what the experience allows"
		)
		assert(not button(client, "Normal"), "more than the experience allows can be chosen")
		world:assertNoErrors()

		world, client = shown({
			configure = function(config)
				config.Interface.ScreenShake = "off"
			end,
		})
		assert(not says(client, "Screen shake"), "there is a choice without any shaking")
		world:assertNoErrors()
	end
)

------------------------------------------------------------------------------------------------ access

test("only pages with something for this player are there", function()
	local world, client, players = start({
		as = BOB,
		configure = function(config)
			table.insert(config.Roles, {
				Id = "guest",
				Name = "Guest",
				Level = 1,
				Color = "#FFFFFF",
				Permissions = { "general.*" },
				Members = { Users = { BOB } },
			})
		end,
	})
	open(world, client)
	local navigation = find(client, "Navigation")
	for _, page in { "commands", "settings" } do
		assert(navigation:FindFirstChild(page, true), `{page} is missing`)
	end
	for _, page in { "players", "bans", "logs", "roles" } do
		assert(not navigation:FindFirstChild(page, true), `{page} is there for a player`)
	end
	open(world, client, "bans")
	assert(says(client, "Your role can't open this page"), "it doesn't say why the page is empty")
	command(world, players[OWNER], "setrole bob_1 admin")
	world:run(1.5)
	assert(says(client, "Nobody is banned"), "the page didn't open with the new role")
	command(world, players[OWNER], "removerole bob_1")
	world:run(1.5)
	assert(says(client, "Your role can't open this page"), "the page stayed without the role")
	world:assertNoErrors()
end)

test("roles are only told to those who may see them", function()
	local world, client, players = start({
		as = BOB,
		configure = function(config)
			for _, role in config.Roles do
				local index = role.Permissions and table.find(role.Permissions, "general.*")
				if role.Id == "player" and index then
					table.remove(role.Permissions, index)
				end
			end
		end,
	})
	local ok = client:run(function()
		return client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Net).Query("people")
	end)
	expect(ok, false, "whether the query answers")
	command(world, players[OWNER], "setrole carl_2 helper")
	world:run(0.5)
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == "bob_1" then
			assert(entry.arguments[1] ~= "role", "they were told about a role")
		end
	end
	world:assertNoErrors()
end)

test("a query that fails says so and can be tried again", function()
	local world, client, _, get = start()
	local Net = get("Stores/Net")
	local original = Net.Query
	client:run(function()
		Net.Query = function()
			return false, "The server didn't answer. Try again."
		end
	end)
	open(world, client, "bans")
	assert(says(client, "Couldn't load the bans"), "the problem is not shown")
	Net.Query = original
	press(world, client, "Try again")
	assert(says(client, "Nobody is banned"), "trying again didn't work")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ phones

test("on a phone the details take the place of the list, and there are two ways back", function()
	local world, client, _, get = start({ viewport = PORTRAIT, platform = "touch" })
	local Panel = get("Stores/Panel")
	open(world, client)
	press(world, client, "Bob")
	assert(says(client, "@bob_1") and not says(client, "Carl"), "the list is still there")
	client:click(find(client, "Back"):FindFirstChildWhichIsA("TextButton"))
	world:run(1)
	assert(says(client, "Carl"), "the back button didn't go back")

	press(world, client, "Bob")
	client:drag(Vector2.new(60, 600), Vector2.new(330, 610), 8)
	world:run(1)
	expect(Panel.Person:get(), nil, "person after a swipe")
	assert(says(client, "Carl"), "the swipe didn't go back")

	press(world, client, "Bob")
	client:drag(Vector2.new(60, 600), Vector2.new(100, 400), 8)
	world:run(1)
	expect(Panel.Person:get(), BOB, "person after scrolling")
	world:assertNoErrors()
end)

test("with a gamepad, B goes back to the list before it closes the panel", function()
	local world, client, _, get = start({ viewport = PORTRAIT, platform = "gamepad" })
	local Panel, Windows = get("Stores/Panel"), get("Stores/Windows")
	open(world, client)
	client:run(function()
		Panel.ShowPerson(BOB)
	end)
	world:run(1)
	client:tapKey(Enum.KeyCode.ButtonB)
	world:run(1)
	expect(Panel.Person:get(), nil, "person after B")
	assert(Windows.PanelOpen:get(), "B closed the panel as well")
	client:tapKey(Enum.KeyCode.ButtonB)
	world:run(1)
	assert(not Windows.PanelOpen:get(), "the second B did not close it")
	world:assertNoErrors()
end)

test("turning a phone keeps everything in its place", function()
	local world, client = start({ viewport = PORTRAIT, platform = "touch" })
	open(world, client)
	press(world, client, "Bob")
	press(world, client, "Warn")
	client:type(field(client, "Shown to them"), "spam")
	world:run(0.5)
	client:resize(LANDSCAPE)
	world:run(1)
	assert(find(client, "Form"), "the form is gone")
	expect(find(client, "Preview").Text, ";warn @bob_1 spam", "line")
	client:resize(PORTRAIT)
	world:run(1)
	expect(find(client, "Preview").Text, ";warn @bob_1 spam", "line after turning back")
	world:assertNoErrors()
end)

test("on a phone, picking goes on to the actions and back without losing anyone", function()
	local world, client = start({ viewport = PORTRAIT, platform = "touch" })
	open(world, client)
	press(world, client, "Pick")
	press(world, client, "Bob")
	press(world, client, "Carl")
	press(world, client, "Choose an action for 2")
	assert(says(client, "2 players picked"), "the actions did not open")
	client:click(find(client, "Back"):FindFirstChildWhichIsA("TextButton"))
	world:run(1)
	assert(button(client, "Choose an action for 2"), "the picks are gone")
	world:assertNoErrors()
end)

test("hundreds of players only make rows for those in view", function()
	local world, client = start()
	for index = 1, 300 do
		world:addPlayer({ Name = `crowd_{index}`, UserId = 9000 + index, DisplayName = `Crowd {index}` })
	end
	open(world, client)
	local rows = 0
	for _, object in find(client, "Area"):GetDescendants() do
		if object:IsA("TextButton") then
			rows += 1
		end
	end
	assert(rows > 5 and rows < 40, `there are {rows} rows`)
	world:assertNoErrors()
end)

Harness.finish()
