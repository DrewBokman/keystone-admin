--[[
	How Dex's windows get along with Keystone's own interface, which lies above them: its buttons, its command bar and
	its panel.
]]

local DexServer = require("./DexServer")
local DexWindows = require("./DexWindows")
local Harness = require("./Harness")
local test = Harness.test
local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local newServer, join, run, make = DexServer.newServer, DexServer.join, DexServer.run, DexServer.make
local shown, press, opened = DexWindows.shown, DexWindows.press, DexWindows.opened
local selectInstance, openApp = DexWindows.selectInstance, DexWindows.openApp

test("shortcuts don't reach through Keystone's windows", function()
	local world, client = opened()
	local part = make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	world:run(0.5)
	selectInstance(world, client, "Lamp")
	client:run(function()
		local env = client:env()
		local gui = env.Instance.new("ScreenGui")
		gui.Name, gui.DisplayOrder = "KeystoneTest", 1001
		gui:SetAttribute("KeystoneMark", true)
		local cover = env.Instance.new("Frame")
		cover.Size, cover.Active = env.UDim2.fromScale(1, 1), true
		cover.Parent = gui
		gui.Parent = client:gui()
	end)
	world:run(0.2)
	client:tapKey(Enum.KeyCode.Delete)
	world:run(0.5)
	assert(part.Parent, "deleted through another window")
	world:assertNoErrors()
end)

test("wide windows end above the bottom of a phone's screen", function()
	local world, client = opened("owner", { viewport = Vector2.new(844, 390), platform = "touch" })
	for _, name in { "Console", "Remote Spy" } do
		openApp(world, client, name)
		local frame = assert(shown(client, if name == "Console" then "A+" else "Record"))
		while not frame.Parent:IsA("ScreenGui") do
			frame = frame.Parent
		end
		local top = frame.AbsolutePosition.Y
		assert(top >= 0 and top + frame.AbsoluteSize.Y <= 390, `{name}: {top} + {frame.AbsoluteSize.Y}`)
	end
	world:assertNoErrors()
end)

test("menus open next to Keystone's buttons, not underneath", function()
	local world, client = opened()
	make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	selectInstance(world, client, "Lamp")
	client:click(assert(shown(client, "Lamp")).AbsolutePosition + Vector2.new(4, 6), { button = "Right" })
	world:run(1)
	local cut = assert(shown(client, "Cut"), "the menu isn't open")
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local launcher = client:run(function()
		return client:require(dexGui.main_NewDex.Core.Host).launcher()
	end)
	local bottom = launcher.AbsolutePosition.Y + launcher.AbsoluteSize.Y
	assert(cut.AbsolutePosition.Y >= bottom, `{cut.AbsolutePosition.Y} above {bottom}`)
	world:assertNoErrors()
end)

--- The line below Keystone's buttons, and the top of Dex's Explorer.
local function tops(client)
	local launcher = client:gui().KeystoneLauncher:FindFirstChild("Launcher")
	local explorer = assert(client:gui().Dex_Shell:FindFirstChild("ExplorerWindow", true), "no Explorer")
	return launcher.AbsolutePosition.Y + launcher.AbsoluteSize.Y, explorer.AbsolutePosition.Y
end

test("windows make room for Keystone's buttons when those come later", function()
	-- Dex arrives while Keystone's client still waits for a part of itself
	local world = newServer()
	local owner = join(world, "owner")
	local themes = world:service("ReplicatedStorage").Keystone.Themes
	local late = themes:GetChildren()[1]
	late.Parent = nil
	assert(run(world, owner, "dex"))
	local client = world:bootClient(owner)
	world:run(4)
	assert(shown(client, "Explorer") and not client:gui():FindFirstChild("KeystoneLauncher"))
	late.Parent = themes
	world:run(4)
	local bottom, top = tops(client)
	assert(top >= bottom, `the Explorer starts at {top}, the buttons end at {bottom}`)
	world:assertNoErrors()
end)

test("closing the command bar with Escape keeps Dex's selection", function()
	local world, client = opened()
	make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	world:run(0.5)
	selectInstance(world, client, "Lamp")
	assert(shown(client, "Transparency"), "nothing is selected")
	client:tapKey(Enum.KeyCode.Semicolon)
	world:run(0.5)
	assert(client:focused(), "the command bar isn't open")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	assert(not client:focused() and shown(client, "Transparency"), "the selection is gone")
	-- On its own it still clears the selection
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.5)
	assert(not shown(client, "Transparency"), "Escape does nothing any more")
	world:assertNoErrors()
end)

test("clicking parts to select them leaves out Keystone's windows", function()
	local world, client = opened()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local Settings = client:require(dexGui.main_NewDex.Stores.Settings)
	make(world, "Part", world:service("Workspace"), { Name = "Lamp" })
	world:run(0.5)
	selectInstance(world, client, "Lamp")
	Settings.Explorer.ClickToSelect = true
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	local label
	for _, descendant in client:gui().KeystonePanel:GetDescendants() do
		if descendant:IsA("TextLabel") and descendant.Text ~= "" and client:isVisible(descendant) then
			label = label or descendant
		end
	end
	client:click(assert(label, "the panel isn't open"), { force = true })
	world:run(0.5)
	local text = label.Text
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(shown(client, "Lamp") and shown(client, "Transparency"), `"{text}" was selected instead`)
	world:assertNoErrors()
end)

test("a window stays above the on-screen keyboard while someone types in it", function()
	local size = Vector2.new(390, 844)
	local world, client = opened("owner", { viewport = size, platform = "touch" })
	openApp(world, client, "Console")
	local field = assert(shown(client, "Filter"), "the console isn't open")
	local frame = field:FindFirstAncestor("ConsoleWindow")
	client:drag(frame.AbsolutePosition + Vector2.new(40, 10), Vector2.new(60, 500))
	world:run(0.5)
	local before, height = frame.AbsolutePosition, frame.AbsoluteSize.Y
	client:click(field)
	world:run(0.5)
	local input = world.game:GetService("UserInputService")
	local free
	client:run(function()
		assert(input.OnScreenKeyboardVisible, "the keyboard isn't up")
		free = client:gui().Dex_Shell.AbsolutePosition.Y + size.Y - input.OnScreenKeyboardSize.Y
	end)
	assert(frame.AbsolutePosition.Y + frame.AbsoluteSize.Y <= free, "the keyboard covers the window")
	client:run(function()
		client:focused():ReleaseFocus()
	end)
	world:run(0.5)
	assert(frame.AbsolutePosition == before and frame.AbsoluteSize.Y == height, "it isn't back in its place")
	world:assertNoErrors()
end)

test("a change to a thousand parts is made at once, and holds nothing up", function()
	local world, client = opened()
	local dexGui = client:gui():FindFirstChild("Dex_Client")
	local modules = dexGui.main_NewDex
	local Instances = client:require(modules.Actions.Instances)
	local Server = client:require(modules.Stores.Server)
	local folder = make(world, "Folder", world:service("Workspace"))
	for _ = 1, 1000 do
		make(world, "Part", folder)
	end
	world:run(1)
	table.clear(world.traffic)
	local took, waited
	client:run(function()
		local env = client:env()
		local actions = Instances.new({}, {}, {}, {}, false)
		local start = env.os.clock()
		env.task.spawn(function()
			actions:_setAll(folder:GetChildren(), "Transparency", 0.5)
			took = env.os.clock() - start
		end)
		env.task.wait(0.1)
		assert(Server.request("root"))
		waited = env.os.clock() - start
	end)
	world:run(3)
	for _, part in folder:GetChildren() do
		assert(part.Transparency == 0.5)
	end
	assert(took < 2 and waited < 0.5, `it took {took} s, and the next request {waited} s`)
	local requests = 0
	for _, entry in world.traffic do
		requests += if entry.arguments and entry.arguments[1] == "dex" then 1 else 0
	end
	assert(requests < 60, `{requests} requests`)
	world:assertNoErrors()
end)

Harness.finish()
