--[[
	Code in the interface: the page in the panel and the script editor in Dex. What the server does is in
	Tests/Code.spec.luau.
]]

local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

--- A server with an owner who has their interface running, someone who may run code and two others.
local function open(options)
	options = options or {}
	options.guessDefaults = true
	local configure = options.configure
	options.configure = function(config)
		config.CodeExecution.Enabled = not options.off
		table.insert(config.Roles, {
			Id = "builder",
			Name = "Builder",
			Level = 900,
			Color = "#FFFFFF",
			Permissions = options.permissions
				or { "developer.run", "developer.runclient", "developer.code", "developer.dex" },
			Members = { Users = { 3 } },
		})
		for _, role in config.Roles do
			if role.Id == "owner" then
				role.Members.Users = { 1 }
			end
		end
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	world:bootServer()
	local players = {}
	for _, person in { { "Olive", 1 }, { "Bea", 3 }, { "Bob", 10 }, { "Cleo", 11 } } do
		players[person[1]] = world:addPlayer({ Name = person[1], UserId = person[2] })
	end
	local client = world:bootClient(players[options.as or "Olive"], options.client)
	world:run(1)
	return world, client, players
end

local function request(world, player, ...)
	return world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, ...)
end

local function revisionOf(world, player, name)
	return request(world, player, "query", { Name = "codescript", Params = { Name = name } }).Data.Script.Revision
end

local function run(world, player, line)
	world:run(1)
	local response = request(world, player, "run", line)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{line}" failed: {last.Message}`)
	return last
end

local function textOf(object)
	if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
		return object.Text
	end
	return nil
end

--- The first visible text that has a fragment in it.
local function find(client, fragment, where)
	for _, object in (where or client:gui()):GetDescendants() do
		local text = textOf(object)
		if text and string.find(text, fragment, 1, true) and client:isVisible(object) then
			return object
		end
	end
	return nil
end

local function see(client, fragment, where)
	return find(client, fragment, where) or error(`nothing on the screen says "{fragment}"`, 2)
end

-- ---------------------------------------------------------------- Dex

local function openDex(world, client, player)
	run(world, player, "dex")
	world:run(3)
	return client:gui().Dex_Client or client:gui()
end

--- Presses something in Dex by its exact text.
local function press(world, client, text)
	for _, object in client:gui():GetDescendants() do
		if textOf(object) == text and not object:IsA("TextBox") and client:isVisible(object) then
			client:click(object.AbsolutePosition + Vector2.new(4, 6))
			world:run(1)
			return
		end
	end
	error(`nothing in Dex says "{text}"`, 2)
end

local function editorBox(client)
	for _, object in client:gui():GetDescendants() do
		if object.Name == "CodeEditor" and client:isVisible(object) then
			return object:FindFirstChild("Code", true)
		end
	end
	return error("there is no editor", 2)
end

test("Dex has no editor when code is off, or for someone who may not run any", function()
	local world, client, players = open({ off = true })
	openDex(world, client, players.Olive)
	assert(not client:gui():FindFirstChild("CodeExecution", true))
	for _, action in
		{ "loadstring", "loadstringclient", "runsavedscript", "listscripts", "savescript", "checksyntax" }
	do
		local reply = request(world, players.Olive, "dex", action, "1")
		assert(not reply.Ok and string.find(reply.Message, "no such action", 1, true), action)
	end
	world:shutdown()

	world, client, players = open({ as = "Bea", permissions = { "developer.*" } })
	openDex(world, client, players.Bea)
	assert(not client:gui():FindFirstChild("CodeExecution", true))
	for _, action in { "listscripts", "readscript", "checksyntax" } do
		assert(not request(world, players.Bea, "dex", action, "1").Ok, action)
	end
	for _, action in { "loadstring", "loadstringclient" } do
		assert(not request(world, players.Bea, "dex", action, "1").Result.Ok, action)
	end
	world:shutdown()
end)

test("the editor in Dex runs, saves and refuses to overwrite", function()
	local world, client, players = open()
	run(world, players.Bea, "savescript Shared return 'from' .. ' the server'")
	openDex(world, client, players.Olive)
	press(world, client, "Dex")
	press(world, client, "Script Editor")
	press(world, client, "Shared")
	local box = editorBox(client)
	assert(box.Text == "return 'from' .. ' the server'", box.Text)

	-- Someone else is faster.
	run(world, players.Bea, `updatescript Shared {revisionOf(world, players.Bea, "Shared")} return 'newer'`)
	box.Text = "return 5"
	world:run(1)
	press(world, client, "Save")
	see(client, "was changed by someone else")
	press(world, client, "Close")
	assert(
		request(world, players.Olive, "query", { Name = "codescript", Params = { Name = "Shared" } }).Data.Script.Source
			== "return 'newer'"
	)

	press(world, client, "▶ Run")
	press(world, client, "Run")
	world:run(1)
	see(client, '> Running "Shared" on the client')
	see(client, "5")
	assert(not find(client, "Still running"))
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

-- ---------------------------------------------------------------- The page

local function panel(client)
	return client:gui().KeystonePanel
end

--- Presses a button of the panel by its name, or by a text on it.
local function click(world, client, name, where)
	for _, object in (where or panel(client)):GetDescendants() do
		if object:IsA("GuiButton") and client:isVisible(object) then
			local matches = object.Name == name
			for _, label in object:GetDescendants() do
				matches = matches or textOf(label) == name
			end
			if matches then
				client:click(object)
				world:run(1)
				return
			end
		end
	end
	error(`there is no button "{name}"`, 2)
end

local function part(client, name)
	for _, object in panel(client):GetDescendants() do
		if object.Name == name and object:IsA("GuiObject") and client:isVisible(object) then
			return object
		end
	end
	return nil
end

local function paste(world, client, source)
	editorBox(client).Text = source
	world:run(1.5)
end

--- Answers a question with yes.
local function agree(world, client)
	local buttons = client:gui().KeystoneConfirm:FindFirstChild("Buttons", true)
	for _, object in buttons:GetChildren() do
		if object:IsA("TextButton") and not find(client, "Cancel", object) then
			client:click(object)
			break
		end
	end
	world:run(2)
end

--- Scrolls the details to their end.
local function scrollDown(world, client)
	local scroller = part(client, "DetailPane"):FindFirstChildWhichIsA("ScrollingFrame", true)
	while scroller and scroller.Name == "Tabs" do
		scroller.Name = "Seen"
		scroller = part(client, "DetailPane"):FindFirstChild("Scroller", true)
	end
	scroller.CanvasPosition = Vector2.new(0, scroller.AbsoluteCanvasSize.Y - scroller.AbsoluteWindowSize.Y)
	world:run(0.5)
end

--- Opens the page with a command.
local function openPage(world, client, player, line)
	run(world, player, line or "scripts")
	world:run(1.5)
end

test("the page is only there with the toggle and the permission", function()
	for _, options in { { off = true }, { as = "Bea", permissions = { "developer.*", "logs.*" } } } do
		local world, client = open(options)
		client:click(client:gui().KeystoneLauncher:FindFirstChild("Panel", true))
		world:run(1)
		assert(part(client, "Navigation"):FindFirstChild("commands", true), "the panel is open")
		assert(not part(client, "Navigation"):FindFirstChild("code", true))
		world:assertNoErrors({ allowWarnings = true })
		world:shutdown()
	end
end)

test("code is written, run and saved on the page", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	see(client, "Nothing is saved yet")
	paste(world, client, "print('one', '<b>two</b>')\nreturn 1 + 1")
	see(client, "No problems found")
	click(world, client, "Run")
	see(client, "one <b>two</b>")
	see(client, "Result")
	see(client, "Finished")

	click(world, client, "Save")
	client:type(
		client:gui().KeystonePanel:FindFirstChild("Naming", true):FindFirstChild("Input", true),
		"Sum"
	)
	client:tapKey(Enum.KeyCode.Return)
	world:run(2)
	see(client, "Saved by Olive")
	local saved = request(world, players.Olive, "query", { Name = "codescript", Params = { Name = "Sum" } })
	assert(saved.Data.Script.Source == "print('one', '<b>two</b>')\nreturn 1 + 1")

	local first = saved.Data.Script.Revision
	paste(world, client, "return 5")
	see(client, "Changed, not saved")
	click(world, client, "Save")
	see(client, "Saved by Olive")
	saved = request(world, players.Olive, "query", { Name = "codescript", Params = { Name = "Sum" } })
	assert(saved.Data.Script.Source == "return 5" and saved.Data.Script.Revision == first + 1)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("a mistake is underlined, and pressing it goes to its line", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	paste(world, client, "local a = 1\n\nprint(a")
	see(client, "Line 3: ")
	click(world, client, "Run")
	see(client, "Didn't start")
	client:focus(editorBox(client))
	click(world, client, "error")
	local box = editorBox(client)
	assert(box:IsFocused() and box.CursorPosition == 14, box.CursorPosition)
	world:shutdown()
end)

--- The caret is drawn where the text is, and the box draws none itself.
local function checkCaret(client, box)
	assert(
		box.TextTransparency == 1 and client:drawnCaret(box) == nil,
		"the box hides its text and its caret"
	)
	local caret = assert(part(client, "Caret"), "a caret is drawn")
	local place = client:caretPlace(box, box.CursorPosition).Position
	assert(
		math.abs(caret.AbsolutePosition.X + 1 - place.X) <= 1
			and math.abs(caret.AbsolutePosition.Y - place.Y) <= 1,
		`the caret is at {caret.AbsolutePosition}, and its character at {place}`
	)
end

local function shownCode(client): string
	return (string.gsub(part(client, "Highlighted").Text, "<[^>]+>", ""))
end

test("the page shows a caret and a selection, and suggests what instances have", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	local box = editorBox(client)
	client:type(box, "local a = workspace:GetChil")
	world:run(0.2)
	assert(
		box.Text == "local a = workspace:GetChil" and shownCode(client) == "local a = workspace:GetChildren"
	)
	checkCaret(client, box)
	client:tapKey(Enum.KeyCode.Tab)
	world:run(0.2)
	assert(box.Text == "local a = workspace:GetChildren()", box.Text)
	checkCaret(client, box)
	-- Members that a service inherits, and ones of its own
	paste(world, client, "")
	client:type(box, "game:GetService('Players').LocalPl")
	world:run(0.2)
	assert(string.sub(shownCode(client), -11) == "LocalPlayer", shownCode(client))
	client:tapKey(Enum.KeyCode.Escape)

	local place = client:caretPlace(box, 6).Position
	client:drag(place + Vector2.new(0, 5), client:caretPlace(box, 16).Position + Vector2.new(0, 5))
	world:run(0.1)
	assert(box.SelectionStart == 6 and box.CursorPosition == 16)
	local selection = assert(part(client, "Selection"), "the selection is drawn")
	assert(math.abs(selection.AbsolutePosition.X - place.X) <= 1)
	checkCaret(client, box)

	-- Another theme has other fonts and sizes
	run(world, players.Olive, "theme Paper")
	world:run(2)
	client:run(function()
		box:CaptureFocus()
	end)
	client:placeCaret(box, 20)
	world:run(0.1)
	checkCaret(client, box)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("what was picked often comes first, and globals from further down are known", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	local box = editorBox(client)
	local function first(): string
		return assert(client:gui():FindFirstChild("Suggestion", true), "there are suggestions").Label.Text
	end
	client:type(box, "workspace:GetA")
	world:run(0.2)
	local before = shownCode(client)
	client:tapKey(Enum.KeyCode.Down)
	world:run(0.2)
	local other = shownCode(client)
	assert(before ~= other, "the arrow chooses another")
	client:tapKey(Enum.KeyCode.Tab)
	world:run(0.2)
	assert(box.Text == other .. "()", box.Text)
	paste(world, client, "")
	client:type(box, "workspace:GetA")
	world:run(0.2)
	assert(shownCode(client) == other, `{shownCode(client)} instead of {other}, after {first()}`)

	paste(world, client, "\nfunction helperOfMine() end")
	client:placeCaret(box, 1)
	client:type(box, "helperOf")
	world:run(0.2)
	assert(string.find(shownCode(client), "helperOfMine\n", 1, true), shownCode(client))
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("the page lays code out, and has switches for what the editor does", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	local box = editorBox(client)
	local source = "local value = 1\nif value then\nprint(value)\nend"
	paste(world, client, source)
	assert(not part(client, "Tools"))
	click(world, client, "Tools for the code")
	click(world, client, "Beautify")
	assert(box.Text == "local value = 1\nif value then\n    print(value)\nend\n", box.Text)
	click(world, client, "Minify")
	assert(#box.Text < #source and not string.find(box.Text, "\n"), box.Text)
	client:focus(box)
	client:pressKey(Enum.KeyCode.LeftControl)
	client:tapKey(Enum.KeyCode.Z)
	client:tapKey(Enum.KeyCode.Z)
	client:releaseKey(Enum.KeyCode.LeftControl)
	world:run(0.2)
	assert(box.Text == source, box.Text)
	-- The buttons do the same as the keys
	click(world, client, "Redo")
	assert(string.find(box.Text, "    print(value)", 1, true), box.Text)
	click(world, client, "Undo")
	assert(box.Text == source, box.Text)
	paste(world, client, "print('open")
	click(world, client, "Beautify")
	assert(box.Text == "print('open")
	see(client, "unfinished string or comment")
	world:run(12) -- The message leaves, and nothing is below it any more

	paste(world, client, "do\n    x()\nend")
	assert(part(client, "IndentGuide"))
	click(world, client, "Editor settings")
	scrollDown(world, client)
	click(world, client, "Close brackets")
	click(world, client, "Indent guides")
	click(world, client, "code")
	assert(not part(client, "IndentGuide"), "the guides are gone")
	paste(world, client, "")
	client:type(editorBox(client), "(")
	assert(editorBox(client).Text == "(", editorBox(client).Text)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("what was done can be undone after a look at the details, but not into another script", function()
	local world, client, players = open()
	local long = string.rep("print(1) -- one\n", 120)
	run(world, players.Olive, `savescript Long {long}`)
	run(world, players.Bea, "savescript Same return 1")
	world:run(61) -- A person may name one a minute
	run(world, players.Bea, "savescript Twin return 1")
	openPage(world, client, players.Olive)
	local function undo()
		client:focus(editorBox(client))
		client:pressKey(Enum.KeyCode.LeftControl)
		client:tapKey(Enum.KeyCode.Z)
		client:releaseKey(Enum.KeyCode.LeftControl)
		world:run(0.2)
	end
	click(world, client, "Long")
	local source = editorBox(client).Text
	local scroller = editorBox(client):FindFirstAncestorWhichIsA("ScrollingFrame")
	assert(scroller.CanvasPosition == Vector2.zero, "a script opens at its top")
	client:focus(editorBox(client))
	client:placeCaret(editorBox(client), #source // 2)
	world:run(0.2)
	local place = scroller.CanvasPosition
	assert(place.Y > 300)
	click(world, client, "Tools for the code")
	click(world, client, "Beautify")
	place = scroller.CanvasPosition
	assert(place.Y > 300, "the code stays where it is")
	click(world, client, "details")
	click(world, client, "code")
	scroller = editorBox(client):FindFirstAncestorWhichIsA("ScrollingFrame")
	assert(math.abs(scroller.CanvasPosition.Y - place.Y) < 60, `{scroller.CanvasPosition}, not {place}`)
	click(world, client, "Tools for the code")
	click(world, client, "Minify")
	assert(not string.find(editorBox(client).Text, "one", 1, true), "the comments are gone")
	click(world, client, "Editor settings")
	click(world, client, "code")
	undo()
	assert(editorBox(client).Text == source, "and back")

	click(world, client, "Same")
	client:type(editorBox(client), "9")
	client:tapKey(Enum.KeyCode.Backspace)
	click(world, client, "Twin")
	undo()
	assert(editorBox(client).Text == "return 1", editorBox(client).Text)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("someone else's newer version is pointed out and never overwritten", function()
	local world, client, players = open()
	run(world, players.Bea, "savescript Shared return 1")
	openPage(world, client, players.Olive)
	click(world, client, "Shared")
	paste(world, client, "return 'mine'")
	run(world, players.Bea, `updatescript Shared {revisionOf(world, players.Bea, "Shared")} return 'theirs'`)
	click(world, client, "Save")
	see(client, "was changed by someone else")
	see(client, "Bea saved this since you opened it")
	assert(editorBox(client).Text == "return 'mine'", "what was written is gone")

	-- Loading asks before it throws anything away.
	click(world, client, "Load again")
	see(client, "Discard your changes?")
	agree(world, client)
	assert(editorBox(client).Text == "return 'theirs'", editorBox(client).Text)
	paste(world, client, "return 'both'")
	click(world, client, "Save")
	see(client, "Saved by Olive")

	-- The other way out of it: under a name of its own.
	run(world, players.Bea, `updatescript Shared {revisionOf(world, players.Bea, "Shared")} return 'again'`)
	paste(world, client, "return 'apart'")
	click(world, client, "Save")
	click(world, client, "Save as")
	client:type(
		client:gui().KeystonePanel:FindFirstChild("Naming", true):FindFirstChild("Input", true),
		"Apart"
	)
	client:tapKey(Enum.KeyCode.Return)
	world:run(2)
	see(client, "Apart")
	assert(revisionOf(world, players.Olive, "Apart"))

	-- One that someone deletes stays in the editor as what isn't saved.
	run(world, players.Bea, "delscript Apart")
	world:run(16)
	see(client, "was renamed or deleted since you opened it")
	see(client, "Not saved any more")
	assert(editorBox(client).Text == "return 'apart'")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("a script is described, limited, copied and deleted in its details", function()
	local world, client, players = open()
	run(world, players.Olive, "savescript Lamp return 1")
	world:run(61) -- Names and descriptions need a minute between them
	openPage(world, client, players.Olive)
	click(world, client, "Lamp")
	click(world, client, "details")
	local field = part(client, "Describe"):FindFirstChild("Input", true)
	client:type(field, "Turns it on")
	world:run(0.5)
	click(world, client, "Describe")
	world:run(1)
	click(world, client, "client")
	click(world, client, "long")
	scrollDown(world, client)
	click(world, client, "Save with the script")
	local function scripts()
		return request(world, players.Olive, "query", { Name = "codescripts" }).Data.Scripts
	end
	local entry = scripts()[1]
	assert(entry.Description == "Turns it on" and entry.Limits.Rate == 5e4 and entry.Where == "client")
	scrollDown(world, client)
	click(world, client, "Duplicate")
	assert(#scripts() == 2 and scripts()[2].Name == "Lamp 2")
	click(world, client, "Delete")
	see(client, "Delete Lamp?")
	see(client, "This can't be undone")
	agree(world, client)
	assert(#scripts() == 1 and editorBox(client).Text == "return 1", "the code stays in the editor")
	see(client, "Not saved")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("runs of everyone are listed live, stopped and given other limits", function()
	local world, client, players = open()
	world:bootClient(players.Bob)
	local loop = run(world, players.Bea, "run while true do task.wait(1) print('tick') end").Runs[1]
	run(world, players.Olive, "runclient @Bob while true do task.wait(1) end")
	openPage(world, client, players.Olive, "code")
	see(client, "2 running")
	see(client, "Server, by Bea")
	click(world, client, "Bob's device")
	see(client, "can make it say anything")
	click(world, client, "Stop", part(client, "DetailPane"))
	world:run(2)
	see(client, "Stopped by Olive")

	click(world, client, "Server, by Bea")
	see(client, "tick")
	click(world, client, "Change limits")
	click(world, client, "quick")
	scrollDown(world, client)
	see(client, "Everything it has used so far still counts")
	click(world, client, "Stop all")
	agree(world, client)
	see(client, "Nothing is running")
	assert(request(world, players.Bea, "query", { Name = "coderun", Params = { Id = loop } }).Data.Run.Over)
	world:shutdown()
end)

test("limits are applied to what runs, and a restart takes all of them", function()
	local world, client, players = open()
	local id = run(world, players.Olive, "run while true do task.wait(1) end").Runs[1]
	openPage(world, client, players.Olive, "code")
	click(world, client, "while true do task.wait(1) end")
	click(world, client, "Change limits")
	click(world, client, "long")
	scrollDown(world, client)
	click(world, client, "Apply now")
	local function get(which)
		return request(world, players.Olive, "query", { Name = "coderun", Params = { Id = which } }).Data.Run
	end
	assert(get(id).Limits.Rate == 5e4 and get(id).Limits.Timeout == 0)

	world:run(1)
	click(world, client, "Change limits")
	click(world, client, "none")
	scrollDown(world, client)
	see(client, "That takes a restart")
	click(world, client, "Restart with these")
	world:run(2)
	assert(get(id).State == "stopped" and get(id + 1).Limits.CheckEvery == 1024)
	see(client, `#{id + 1}`)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("code of someone else is opened as it ran, and asked about before it runs", function()
	local world, client, players = open()
	world:bootClient(players.Bob)
	local id = run(
		world,
		players.Bea,
		"runclientwith quick @Bob -- a comment\nworkspace:SetAttribute('By', player.Name) task.wait(9)"
	).Runs[1]
	openPage(world, client, players.Olive, "code")
	click(world, client, "Bob's device, by Bea")
	scrollDown(world, client)
	click(world, client, "Open in the editor")
	local Code = client:require(world.game.ReplicatedStorage.Keystone.Features.Code.Client.Stores.Code)
	assert(Code.Where:get() == "players" and Code.Players:get() == "@Bob")
	assert(Code.Limits:get().Timeout == 5, Code.Limits:get().Timeout)
	click(world, client, "Run", part(client, "DetailPane"))
	see(client, "Run code of Bea?")
	agree(world, client)
	assert(#request(world, players.Olive, "query", { Name = "code" }).Data.Runs == 2)
	see(client, "Running")

	-- Restarting that of someone else runs it as oneself too.
	client:run(function()
		Code.ShowRun(id)
	end)
	world:run(1)
	client:execute([[
		local Code = require(game.ReplicatedStorage.Keystone.Features.Code.Client.Stores.Code)
		task.spawn(Code.Restart, Code.Details.Data:get().Run, Code.Limits:get())
	]])
	world:run(1)
	see(client, "Restart code of Bea?")
	agree(world, client)
	local all = request(world, players.Olive, "query", { Name = "code" }).Data.Runs
	local newest = all[1]
	for _, one in all do
		newest = if one.Id > newest.Id then one else newest
	end
	assert(#all == 3 and newest.By == "Olive" and newest.Target == "Bob" and newest.State ~= "stopped")
	world:shutdown()
end)

test("a script that is unchanged runs by its name, in the version that is shown", function()
	local world, client, players = open()
	run(world, players.Bea, "savescript Night return 'old'")
	openPage(world, client, players.Olive)
	click(world, client, "Night")
	click(world, client, "Run", part(client, "DetailPane"))
	see(client, "old")
	assert(request(world, players.Olive, "query", { Name = "code" }).Data.Runs[1].Script == "Night")
	run(world, players.Bea, `updatescript Night {revisionOf(world, players.Bea, "Night")} return 'new'`)
	click(world, client, "Run", part(client, "DetailPane"))
	see(client, "was changed since you opened it")
	assert(not find(client, "new", part(client, "Output")))
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("the output says whose device each line is from, and how the runs ended", function()
	local world, client, players = open()
	world:bootClient(players.Bob)
	world:bootClient(players.Cleo)
	openPage(world, client, players.Olive)
	local Code = client:require(world.game.ReplicatedStorage.Keystone.Features.Code.Client.Stores.Code)
	client:run(function()
		Code.Where:set("players")
		Code.Players:set("nonstaff")
	end)
	paste(world, client, "if player.Name == 'Bob' then error('no') end print('hello') return 1")
	click(world, client, "Run", part(client, "DetailPane"))
	-- A group is asked about first.
	agree(world, client)
	world:run(2)
	see(client, "Bob, line 1")
	see(client, "Cleo")
	see(client, "1 finished, 1 failed")
	world:shutdown()
end)

test("lines that were left out are counted at the top, and too long code is pointed out", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	paste(world, client, "for i = 1, 900 do print('n' .. i) end")
	click(world, client, "Run")
	world:run(2)
	local output = client:run(function()
		return client
			:require(world.game.ReplicatedStorage.Keystone.Features.Code.Client.Stores.Code).Output
			:get()
	end)
	assert(#output == 301 and output[1].Text == "600 earlier lines were left out", output[1].Text)
	assert(output[2].Text == "n601" and output[301].Text == "n900")

	paste(world, client, string.rep("-- a = 1...\n", 2600))
	see(client, "Too long to check")
	paste(world, client, string.rep("-- a = 1...\n", 4500))
	see(client, "4000 characters too long")
	world:shutdown()
end)

test("the numbers of the limits are checked while they are typed", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	click(world, client, "Limits", part(client, "Footer"))
	local function field(name)
		return part(client, name):FindFirstChild("Input", true)
	end
	local busy = field("Busy")
	busy.Text = "9"
	world:run(0.5)
	see(client, "Config.luau allows at most 5 seconds here.")
	busy.Text = ""
	world:run(0.5)
	see(client, "This one always needs a number.")
	-- A preset has the last word, also the one that is chosen already.
	click(world, client, "normal")
	assert(busy.Text == "1 second" and not find(client, "always needs a number"))
	busy.Text = "0.5"
	field("Timeout").Text = ""
	field("Steps").Text = "20 millon"
	world:run(0.5)
	assert(not find(client, "allows at most 5 seconds here"))
	-- The last number that could be used isn't sent instead.
	local steps = field("Steps")
	scrollDown(world, client)
	see(client, "Can't be used yet: Steps in total")
	assert(not see(client, "Use for new code"):FindFirstAncestorWhichIsA("TextButton").Interactable)
	steps.Text = "20m"
	world:run(0.5)
	assert(not find(client, "Can't be used yet"))
	click(world, client, "Use for new code")
	world:run(1)
	local defaults = request(world, players.Olive, "query", { Name = "code" }).Data.Defaults
	assert(defaults.Busy == 0.5 and defaults.Timeout == 0 and defaults.Steps == 2e7)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("who may not change the limits for new code only sees them", function()
	local world, client, players =
		open({ as = "Bea", permissions = { "developer.runclient", "panel.open", "panel.players" } })
	openPage(world, client, players.Bea)
	click(world, client, "Limits", part(client, "Footer"))
	see(client, "Only people who may run code on the server can change them.")
	see(client, "5 minutes", part(client, "Timeout"))
	assert(not part(client, "Timeout"):FindFirstChildWhichIsA("TextBox", true))
	world:shutdown()
end)

test("the values of a limit go away with the run that they are for", function()
	local world, client, players = open()
	local id = run(world, players.Olive, "run while true do task.wait(1) end").Runs[1]
	openPage(world, client, players.Olive, "code")
	click(world, client, "while true do task.wait(1) end")
	click(world, client, "Change limits")
	click(world, client, "Choose", part(client, "Busy"))
	assert(find(client, "2 seconds") and client:focused())
	run(world, players.Olive, `stopcode {id}`)
	world:run(3)
	assert(not find(client, "2 seconds") and not client:focused())
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("the values of a limit stay at its field when the keyboard goes and the window changes", function()
	local world, client, players = open({ client = { platform = "touch", viewport = Vector2.new(390, 844) } })
	openPage(world, client, players.Olive)
	click(world, client, "Limits", part(client, "Footer"))
	local arrow = part(client, "Timeout"):FindFirstChild("Choose", true)
	client:focus(arrow.Parent:FindFirstChild("Input", true))
	world:run(1)
	-- The window grows once the keyboard is gone, while the values are open already.
	client:click(arrow)
	world:run(1)
	local function isBelow()
		local menu = part(client, "Menu")
		return menu and menu.AbsolutePosition - arrow.Parent.AbsolutePosition == Vector2.new(0, 50)
	end
	assert(not client:focused() and isBelow(), "they aren't at the field")
	client:resize(Vector2.new(430, 900))
	world:run(1)
	assert(isBelow(), "they stay behind")
	see(client, "1 hour")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("on a phone it is a list first, and the editor stays when the keyboard is up", function()
	local world, client, players = open({ client = { platform = "touch", viewport = Vector2.new(390, 844) } })
	run(world, players.Olive, "savescript Lamp return 1")
	openPage(world, client, players.Olive)
	assert(not part(client, "CodeEditor"))
	click(world, client, "Lamp")
	client:focus(editorBox(client))
	world:run(1)
	assert(part(client, "CodeEditor").AbsoluteSize.Y > 100 and part(client, "Run"))
	-- Sideways there is only room for the code.
	client:resize(Vector2.new(844, 390))
	world:run(1)
	assert(part(client, "CodeEditor").AbsoluteSize.Y > 60, part(client, "CodeEditor").AbsoluteSize.Y)

	-- And the output takes its place until it is closed, or a line of it is pressed.
	client:run(function()
		editorBox(client):ReleaseFocus()
	end)
	world:run(1)
	paste(world, client, "local x = 1\nerror('no')")
	click(world, client, "Run")
	see(client, "no")
	assert(not part(client, "CodeEditor"))
	click(world, client, "error")
	assert(part(client, "CodeEditor").AbsoluteSize.Y > 60)
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("on a phone a suggestion can be held, and there is a way to undo", function()
	local world, client, players = open({ client = { platform = "touch", viewport = Vector2.new(390, 844) } })
	run(world, players.Olive, "savescript Lamp return 1")
	openPage(world, client, players.Olive)
	click(world, client, "Lamp")
	local box = editorBox(client)
	local source = string.rep("local a = 1\n", 30)
	for _, frames in { 1, 20, 40 } do
		client:run(function()
			box:CaptureFocus()
			box.Text = source
		end)
		client:placeCaret(box, #source + 1)
		world:run(1)
		client:type(box, "workspace:Get")
		world:run(0.3)
		local rows = {}
		for _, object in client:gui():GetDescendants() do
			if object.Name == "Suggestion" and client:isVisible(object) then
				table.insert(rows, object)
			end
		end
		local wanted, place = rows[3].Label.Text, rows[3].AbsolutePosition
		-- The press takes the keyboard away, so the editor grows while the finger is there
		client:drag(rows[3], rows[3], frames)
		assert(rows[3].AbsolutePosition == place, "the list stays under the finger")
		world:run(0.6)
		assert(box.Text == `{source}workspace:{wanted}()`, `{frames} frames: {string.sub(box.Text, -30)}`)
		assert(client:focused() == box, "and writing goes on")
	end
	client:run(function()
		box:ReleaseFocus()
	end)
	world:run(1)
	click(world, client, "Tools for the code")
	click(world, client, "Undo")
	assert(string.sub(box.Text, -13) == "workspace:Get", string.sub(box.Text, -30))
	click(world, client, "Redo")
	assert(string.sub(box.Text, -2) == "()")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("the page survives a theme change with everything that was written", function()
	local world, client, players = open()
	openPage(world, client, players.Olive)
	paste(world, client, "return 'kept'")
	run(world, players.Olive, "theme Paper")
	world:run(2)
	assert(editorBox(client).Text == "return 'kept'")
	world:assertNoErrors({ allowWarnings = true })
	world:shutdown()
end)

test("the log shows all of a long run", function()
	local world, client, players = open()
	local source = `return "{string.rep("x", 900)} the end"`
	run(world, players.Olive, `run {source}`)
	openPage(world, client, players.Olive, "logs")
	client:type(part(client, "ListPane"):FindFirstChild("Input", true), "return")
	world:run(1)
	click(world, client, "Olive", part(client, "Area"))
	world:run(1)
	see(client, "the end")
	world:shutdown()
end)

Harness.finish()
