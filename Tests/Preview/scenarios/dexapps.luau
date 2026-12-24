--[[
	The windows of Dex in a theme, on a computer and on a phone: its menus, the Remote Spy, the settings and what
	else its button opens. dex.luau has the first look at it, and dexcode.luau the script editor.
]]
local Harness = require("../../Harness")
local session = require("../session")

local Color3, Enum, Vector2 = Harness.types.Color3, Harness.types.Enum, Harness.types.Vector2
local PHONE = Vector2.new(844, 390)

--- The first visible label, button or empty box with this text. Later ones are in front.
local function withText(client, text: string, inside: string?): any
	local found
	for _, object in client:gui():GetDescendants() do
		local isText = object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox")
		if isText and (if object:IsA("TextBox") then object.PlaceholderText else object.Text) == text then
			if client:isVisible(object) and (not inside or object:FindFirstAncestor(inside)) then
				found = object
			end
		end
	end
	return found or error(`nothing on the screen says "{text}"`)
end

local function open(harness, themeName: string)
	local world, client, players = session(harness, { guessDefaults = true })
	local env = world:env()
	local storage = world:service("ReplicatedStorage")
	local map = env.Instance.new("Model", env.workspace)
	map.Name = "Map"
	local lamp = env.Instance.new("Part", map)
	lamp.Name, lamp.Color = "Lamp", Color3.fromRGB(255, 176, 0)
	lamp:SetAttribute("Brightness", 4)
	local remotes = {}
	for _, name in { "Hit", "Buy", "Emote" } do
		local remote = env.Instance.new("RemoteEvent", storage)
		remote.Name = name
		remote.OnServerEvent:Connect(function() end)
		remotes[name] = remote
	end

	world:invokeRemote(players.Builderman, storage.Keystone.Request, "run", "dex")
	world:run(3)
	local modules = client:gui():FindFirstChild("Dex_Client").main_NewDex
	local Theme = client:require(modules.Theme)
	client:run(function()
		Theme.Mode:set(themeName)
	end)
	world:run(0.5)

	local view = { World = world, Client = client, Remotes = remotes, Players = players, Lamp = lamp }
	function view.press(text: string, inside: string?, options)
		client:click(withText(client, text, inside).AbsolutePosition + Vector2.new(4, 6), options)
		world:run(0.7)
	end
	--- Opens an app from Dex's own button.
	function view.app(name: string)
		view.press("Dex", "Dex_Launcher")
		if client.side.platform == "touch" then
			client:scroll(withText(client, "Remote Spy", "Dex_Launcher"), -4)
			world:run(0.3)
		end
		view.press(name, "Dex_Launcher")
	end
	return view
end

local function windows(themeName: string, viewport): { any }
	local isPhone = viewport ~= nil
	local place = `{string.lower(themeName)}{if isPhone then "-phone" else ""}`
	local function scenario(name: string, run)
		return {
			name = `dexapps-{place}-{name}`,
			viewport = viewport,
			platform = if isPhone then "touch" else nil,
			run = function(harness, capture)
				local view = open(harness, themeName)
				run(view, function(shot)
					capture(view.Client, shot)
				end)
				view.World:assertNoErrors({ allowWarnings = true })
			end,
		}
	end
	local scenarios = {
		scenario("tools", function(view, capture)
			capture("explorer")
			view.press("Dex", "Dex_Launcher")
			capture("menu")
			view.press("Remote Spy")
			view.World:run(0.5)
			view.World:fireRemote(view.Players.GraceHopper, view.Remotes.Hit, "Head", 35)
			view.World:fireRemote(
				view.Players.alanturing,
				view.Remotes.Buy,
				"Sword",
				{ Price = 250, Gift = true }
			)
			view.World:run(0.2)
			view.Remotes.Emote:FireClient(view.Players.Builderman, "wave", Vector2.new(1, 2))
			view.World:run(0.5)
			view.press("Buy")
			capture("spy")
			-- What goes through Keystone's own remotes
			local request = view.World:service("ReplicatedStorage").Keystone.Request
			view.World:invokeRemote(view.Players.Builderman, request, "run", "speed me 30")
			view.World:invokeRemote(view.Players.Builderman, request, "run", "view alan")
			view.World:invokeRemote(view.Players.GraceHopper, request, "run", "speed me 30")
			view.World:run(26)
			-- The phone only has room for the newest
			view.press(if isPhone then "Keystone: Body" else "Keystone: Request")
			capture("spy-keystone")
		end),
		scenario("more", function(view, capture)
			view.app("Settings")
			capture("settings")
			view.app("What's New")
			capture("news")
			view.app("About")
			capture("about")
			view.press("Dex", "Dex_Launcher")
			view.press("Unload Dex")
			capture("unload")
			view.press("Unload", "Dex_Overlay")
			view.World:run(1.8)
			capture("goodbye")
		end),
		scenario("edit", function(view, capture)
			local client, world = view.Client, view.World
			client:type(withText(client, "Search instances"), "Lamp")
			world:run(1)
			view.press("Lamp")
			capture("properties")
			client:click(withText(client, "Lamp").AbsolutePosition + Vector2.new(4, 6), { button = "Right" })
			world:run(0.5)
			capture("menu")
			if client.side.platform == "touch" then
				client:scroll(withText(client, "Group"), -8)
				world:run(0.3)
			end
			view.press("Insert Object")
			capture("insert")
		end),
		scenario("values", function(view, capture)
			local client, world = view.Client, view.World
			client:type(withText(client, "Search instances"), "Lamp")
			world:run(1)
			view.press("Lamp")
			local swatch -- The topmost, which is the one of Color
			for _, button in client:gui():GetDescendants() do
				if button.Name == "SwatchButton" and client:isVisible(button) then
					if not swatch or button.AbsolutePosition.Y < swatch.AbsolutePosition.Y then
						swatch = button
					end
				end
			end
			client:click(swatch)
			world:run(0.7)
			capture("color")
			view.press("Cancel")
			world:env().print("Round 3 started")
			world:env().print("The lamp is lit")
			view.app("Console")
			view.press("Server", "ConsoleWindow")
			capture("console")
		end),
	}
	if not isPhone then
		-- Keystone's own windows lie above everything of Dex, the outline of selected UI included
		table.insert(
			scenarios,
			scenario("beside", function(view, capture)
				local client, world = view.Client, view.World
				client:run(function()
					local env = client:env()
					local gui = env.Instance.new("ScreenGui")
					gui.Name = "Hud"
					local bar = env.Instance.new("Frame")
					bar.Name, bar.Size = "HealthBar", env.UDim2.fromScale(0.5, 0.5)
					bar.Position, bar.BackgroundColor3 =
						env.UDim2.fromScale(0.2, 0.2), env.Color3.fromRGB(60, 140, 90)
					bar.Parent = gui
					gui.Parent = client:gui()
				end)
				client:type(withText(client, "Search instances"), "HealthBar")
				world:run(1)
				view.press("HealthBar")
				capture("outline")
				client:tapKey(Enum.KeyCode.Semicolon)
				world:run(1)
				capture("bar")
				client:tapKey(Enum.KeyCode.Escape)
				world:run(0.5)
				client:tapKey(Enum.KeyCode.F4)
				world:run(1)
				capture("panel")
			end)
		)
	end
	return scenarios
end

local scenarios = {}
for _, themeName in { "Glass", "Classic" } do
	table.insert(scenarios, windows(themeName, nil)[1])
end
for _, themeName in { "Dark", "Light" } do
	for _, viewport in { false, PHONE } :: { any } do
		for _, scenario in windows(themeName, viewport or nil) do
			table.insert(scenarios, scenario)
		end
	end
end
return scenarios
