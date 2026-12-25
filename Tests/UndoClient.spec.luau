--[[
	Undoing on a real client: the button in answers, what it turns into, Ctrl+Z, and the button in the log. What the
	server does is in Tests/Undo.spec.luau.
]]

local AutomationServer = require("./AutomationServer")
local Harness = require("./Harness")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2
local test = Harness.test
local succeed = AutomationServer.succeed

local function expect(value, expected, what)
	if value ~= expected then
		error(`{what or "value"}: expected {expected}, got {value}`, 2)
	end
end

--- A server on which somebody has the interface running, and short ways to look at it and use it.
local function start(options)
	options = options or {}
	local world, people = AutomationServer.start(options)
	local me = people[options.as or "olga"]
	local client = world:bootClient(me, { platform = options.platform, viewport = options.viewport })
	world:run(1)
	local screen = { world = world, people = people, me = me, client = client }

	--- A client module by its path, such as "Stores/Runner".
	function screen.get(path)
		local module = world.game.ReplicatedStorage.Keystone.Client
		for name in string.gmatch(path, "[^/]+") do
			module = module[name]
		end
		return client:require(module)
	end
	--- Runs a line as the command bar does.
	function screen.run(line)
		local Runner = screen.get("Stores/Runner")
		client:run(function()
			Runner.Run(line)
		end)
		world:run(1)
	end
	--- All visible objects with a name.
	function screen.all(name)
		local found = {}
		for _, object in client:gui():GetDescendants() do
			if object.Name == name and object:IsA("GuiObject") and client:isVisible(object) then
				table.insert(found, object)
			end
		end
		return found
	end
	function screen.says(text)
		for _, object in client:gui():GetDescendants() do
			if object:IsA("TextLabel") and object.Text == text and client:isVisible(object) then
				return true
			end
		end
		return false
	end
	function screen.toasts()
		return screen.get("Stores/Toasts").List:get()
	end
	function screen.pressZ(others)
		for _, key in others or { Enum.KeyCode.LeftControl } do
			client:pressKey(key)
		end
		client:tapKey(Enum.KeyCode.Z)
		for _, key in others or { Enum.KeyCode.LeftControl } do
			client:releaseKey(key)
		end
		world:run(1)
	end
	function screen.openLogs()
		local Windows = screen.get("Stores/Windows")
		client:run(function()
			Windows.OpenPanel({ Page = "logs" })
		end)
		world:run(1)
	end
	function screen.speed(who)
		return people[who].Character.Humanoid.WalkSpeed
	end
	return screen
end

test("the answer of a command has a button that puts it back and says so in the same place", function()
	local screen = start()
	screen.run("speed bob 50")
	expect(screen.speed("bob"), 50)
	expect(#screen.all("Undo"), 1, "buttons")
	local id = screen.toasts()[1].Id
	local button = screen.all("Undo")[1]
	screen.client:click(button)
	assert(not pcall(screen.client.click, screen.client, button), "it can be pressed again meanwhile")
	screen.world:run(1)
	expect(screen.speed("bob"), 16)
	expect(#screen.toasts(), 1, "toasts")
	expect(screen.toasts()[1].Id, id, "the same one")
	assert(screen.says("Undid ;speed for Bob."), "it doesn't say so")
	expect(#screen.all("Undo"), 0, "buttons afterwards")
	-- It leaves by itself, like any other, once the pointer isn't on it.
	screen.client:hover()
	screen.world:run(8)
	expect(#screen.toasts(), 0, "toasts in the end")
	screen.world:assertNoErrors()
end)

test("it waits long enough for an oops, and an answer without a way back doesn't", function()
	local screen = start()
	screen.run("announce Hi")
	screen.run("speed bob 50")
	expect(#screen.toasts(), 2)
	expect(#screen.all("Undo"), 1)
	screen.world:run(7)
	expect(#screen.toasts(), 1)
	expect(#screen.all("Undo"), 1)
	screen.world:run(5)
	expect(#screen.toasts(), 0)
	screen.world:assertNoErrors()
end)

test("undoing in another way takes the button away, and what fails says why", function()
	local screen = start()
	screen.run("speed bob 50")
	screen.run("undo")
	expect(#screen.all("Undo"), 0)
	expect(#screen.toasts(), 1)
	screen.world:run(10)
	-- Somebody else changed it since.
	screen.run("speed bob 50")
	succeed(screen.world, screen.people.adam, "speed bob 70")
	screen.client:click(screen.all("Undo")[1])
	screen.world:run(1)
	expect(screen.speed("bob"), 70)
	expect(#screen.toasts(), 1)
	expect(screen.toasts()[1].Kind, "error")
	assert(string.find(screen.toasts()[1].Text, "changed by another command since", 1, true), "why")
	screen.world:assertNoErrors()
end)

test("the same answer again counts up, and its button undoes the latest", function()
	local screen = start()
	screen.run("speed bob 50")
	succeed(screen.world, screen.people.olga, "speed bob 20")
	screen.run("speed bob 50")
	expect(#screen.toasts(), 1)
	expect(screen.toasts()[1].Count, 2)
	screen.client:click(screen.all("Undo")[1])
	screen.world:run(1)
	expect(screen.speed("bob"), 20)
	screen.world:assertNoErrors()
end)

test("with touch the button is large enough and far from the jump button", function()
	for _, viewport in { Vector2.new(844, 390), Vector2.new(390, 844) } do
		local screen = start({ platform = "touch", viewport = viewport })
		screen.run("bring others")
		local button = screen.all("Undo")[1]
		assert(button.AbsoluteSize.X >= 44 and button.AbsoluteSize.Y >= 44, `{button.AbsoluteSize}`)
		local bottom = button.AbsolutePosition.Y + button.AbsoluteSize.Y
		assert(bottom < viewport.Y / 2, `it reaches down to {bottom}`)
		screen.client:click(button)
		screen.world:run(1)
		expect(screen.toasts()[1].Undo.Phase, "done")
		screen.world:assertNoErrors()
	end
end)

test("Ctrl+Z undoes the last one, but only when nothing else is meant by it", function()
	local screen = start()
	-- Nothing was done yet, so nothing is said either.
	screen.pressZ()
	expect(#screen.toasts(), 0)
	screen.run("speed bob 50")
	screen.pressZ({})
	screen.pressZ({ Enum.KeyCode.LeftControl, Enum.KeyCode.LeftShift })
	expect(screen.speed("bob"), 50, "with other keys")
	screen.client:tapKey(Enum.KeyCode.Semicolon)
	screen.world:run(1)
	screen.pressZ()
	expect(screen.speed("bob"), 50, "while the command bar is open")
	screen.client:tapKey(Enum.KeyCode.Escape)
	screen.world:run(1)
	screen.pressZ()
	expect(screen.speed("bob"), 16)
	screen.world:run(12)
	screen.pressZ()
	expect(#screen.toasts(), 0, "there is nothing left")
	-- Its toast is long gone, and something came after it that can't be undone.
	screen.run("speed bob 60")
	screen.run("warn bob Stop that")
	screen.run("announce Hi")
	screen.world:run(15)
	screen.pressZ()
	expect(#screen.toasts(), 1)
	expect(screen.toasts()[1].Kind, "error")
	expect(screen.speed("bob"), 60)
	screen.world:assertNoErrors()
end)

test("a line of one's own on Ctrl+Z comes first, and the setting turns ours off", function()
	local screen = start()
	screen.run("speed bob 50")
	succeed(screen.world, screen.people.olga, "bindkey Ctrl+Z night")
	screen.world:run(1)
	screen.pressZ()
	expect(screen.speed("bob"), 50, "with a line of their own")
	expect(screen.world.game.Lighting.ClockTime, 0)

	screen = start({
		configure = function(config)
			config.Interface.UndoShortcut = false
		end,
	})
	screen.run("speed bob 50")
	screen.pressZ()
	expect(screen.speed("bob"), 50, "turned off")
	expect(#screen.all("Undo"), 1, "the button is there")
	screen.world:assertNoErrors()
end)

test("the log has the button in rows of one's own commands", function()
	local screen = start()
	succeed(screen.world, screen.people.adam, "speed bob 40")
	screen.run("speed bob 50")
	screen.run("announce Hi")
	screen.world:run(12)
	screen.openLogs()
	expect(#screen.all("Undo"), 1, "buttons")
	screen.client:click(screen.all("Undo")[1])
	screen.world:run(1)
	expect(screen.speed("bob"), 40)
	expect(#screen.all("Undo"), 0, "buttons afterwards")
	assert(screen.says("Undone"), "the row doesn't say so")
	assert(screen.says("Select an entry"), "the press opened the row as well")
	screen.world:assertNoErrors()
end)

test("whoever has no role gets nothing of it", function()
	local screen = start({ as = "bob" })
	local Toasts = screen.get("Stores/Toasts")
	screen.client:run(function()
		Toasts.Show({ Kind = "success", Text = "Hi.", Undo = 5 })
	end)
	screen.world:run(1)
	expect(#screen.all("Undo"), 0)
	screen.pressZ()
	expect(#screen.toasts(), 1)
	screen.world:assertNoErrors()
end)

Harness.finish()
