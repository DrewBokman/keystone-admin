-- The settings of the experience, as its creator sees them.
local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)

--- What was saved before, oldest first.
local HISTORY = {
	{ To = "all", Changes = { { "Interface.Prefix", "!" }, { "Moderation.WarningDays", 180 } } },
	{ To = "place", Changes = { { "AntiCheat.KickAt", 90 }, { "Rules", { "Be kind.", "Don't cheat." } } } },
	{
		To = "all",
		Changes = { { "Roles.moderator.Members.Users", { 31, 12 } }, { "Commands.fly.Cooldown", 30 } },
	},
}

--- Saves something as the page would, without it.
local function save(client, request, id, entry)
	client:run(function()
		local answer = request:InvokeServer("settings", { Action = "read", Params = {} })
		local changes = {}
		for number, change in entry.Changes do
			local value = answer.Data.Values[change[1]]
			changes[number] = {
				Path = change[1],
				Value = change[2],
				Seen = {
					All = if value and value.All then value.All.R else 0,
					Place = if value and value.Place then value.Place.R else 0,
				},
			}
		end
		local saved = request:InvokeServer("settings", {
			Action = "save",
			Params = {
				Id = id,
				To = entry.To,
				Changes = changes,
				Stamp = answer.Data.Stamp,
				Confirmed = true,
			},
		})
		assert(saved.Ok and saved.Data.Saved, saved.Message or saved.Data.Message or "Not saved")
	end)
end

local function start(harness, options)
	options = options or {}
	local world, client, players = session(harness, {
		placeId = 100,
		configure = function(config)
			config.InGameSettings.IgnoreSaved = options.safe == true
			if options.theme then
				config.Interface.Theme = options.theme
			end
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { 7 }
				end
			end
		end,
	})
	local modules = world.game.ReplicatedStorage.Keystone.Client
	local store =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Settings.Client.Stores.GameSettings)
	local windows = client:require(modules.Stores.Windows)
	local request = world.game.ReplicatedStorage.Keystone.Request
	if options.history ~= false then
		for index, entry in HISTORY do
			save(client, request, `history{index}`, entry)
			world:run(200)
		end
	end
	client:run(function()
		windows.OpenPanel({ Page = "settings" })
	end)
	if options.capture then
		world:run(1.5)
		options.capture(client, "loading")
	end
	world:run(4)
	return world, client, store, players
end

local function show(world, client, store, page, path)
	client:run(function()
		store.Show(page, path)
	end)
	world:run(1.2)
end

local function set(world, client, store, changes)
	client:run(function()
		for path, value in changes do
			store.Set(path, value)
		end
	end)
	world:run(1)
end

local CHANGES = {
	["Interface.Theme"] = "Terminal",
	["Moderation.WarningsBeforeKick"] = 5,
	["AntiCheat.Ban"] = true,
	["AntiCheat.KickForMovement"] = true,
	["Commands.nuke.Disabled"] = true,
	["Roles.helper.Permissions"] = { "camera.*", "moderation.*" },
}

local PAGES = {
	groups = { "interface", "roles", "commands", "moderation", "anticheat" },
	["more-groups"] = { "limits", "places", "media", "dex", "code", "file" },
	details = { "roles/helper", "commands/kick", "history", "export" },
}

local function tour(options, pages)
	return function(harness, capture)
		if pages == PAGES.groups then
			options = table.clone(options)
			options.capture = capture
		end
		local world, client, store = start(harness, options)
		if pages == PAGES.groups then
			capture(client, "first")
		end
		for _, page in pages do
			show(world, client, store, page)
			capture(
				client,
				(string.gsub(page, "/.*", "")) .. (if string.find(page, "/") then "-details" else "")
			)
		end
	end
end

local function changing(options)
	return function(harness, capture)
		local world, client, store = start(harness, options)
		show(world, client, store, "interface")
		set(world, client, store, CHANGES)
		capture(client, "unsaved")
		set(world, client, store, { ["Interface.Prefix"] = "ab cd" })
		show(world, client, store, "interface", "Interface.Prefix")
		world:run(2)
		capture(client, "error")
		client:run(function()
			store.Undo("Interface.Prefix")
			store.OpenReview()
		end)
		world:run(2)
		capture(client, "review-place")
		client:run(function()
			store.SaveFor("all")
		end)
		world:run(2)
		capture(client, "review-all")
		client:run(function()
			store.CloseReview()
			store.Page:set(nil)
			store.Search:set("kick")
		end)
		world:run(1)
		capture(client, "search")
	end
end

--- Something in the panel by its name.
local function find(client, name)
	return client:gui().KeystonePanel:FindFirstChild(name, true) or error(`There is no "{name}"`)
end

--- The first visible button that contains a text, in the panel or on top of it. The Terminal theme has it in brackets.
local function button(client, text, within)
	for _, object in (within or client.player.PlayerGui):GetDescendants() do
		if object:IsA("TextButton") and client:isVisible(object) then
			if object.Text == `[ {text} ]` then
				return object
			end
			for _, label in object:GetDescendants() do
				if label:IsA("TextLabel") and label.Text == text then
					return object
				end
			end
		end
	end
	error(`There is no button that says "{text}"`)
end

--- Scrolls until something is near the top of what it is in.
local function reach(world, client, object)
	local scroller = object:FindFirstAncestorWhichIsA("ScrollingFrame")
	client:set(
		scroller,
		"CanvasPosition",
		scroller.CanvasPosition + Vector2.new(0, object.AbsolutePosition.Y - scroller.AbsolutePosition.Y - 40)
	)
	world:run(0.5)
end

--- The controls that open or hold something: a list to choose from, a colour, a key, times, people and ticks.
local function controls(options)
	return function(harness, capture)
		local world, client, store = start(harness, options)
		show(world, client, store, "interface", "Interface.Accent")
		client:click(button(client, "Pick", find(client, "Interface.Accent")))
		world:run(1)
		capture(client, "color")
		show(world, client, store, "interface", "Interface.PanelKey")
		if options.platform ~= "touch" then
			client:click(find(client, "Interface.PanelKey"):FindFirstChildWhichIsA("TextButton", true))
			world:run(1)
			capture(client, "key")
			client:tapKey(harness.types.Enum.KeyCode.F6)
			world:run(0.5)
		end
		show(world, client, store, "anticheat")
		reach(world, client, find(client, "Checks: movement"))
		capture(client, "checks")
		show(world, client, store, "moderation", "Rules")
		client:click(button(client, "Use in all", find(client, "Rules")))
		world:run(1)
		capture(client, "everywhere")
		show(world, client, store, "roles/moderator", "Roles.moderator.Members.Users")
		capture(client, "people")
		show(world, client, store, "roles/helper", "Roles.helper.Permissions")
		local ticks = find(client, "Ticks")
		for _, object in ticks:GetDescendants() do
			if object:IsA("TextLabel") and object.Text == "Logs" then
				reach(world, client, object)
				break
			end
		end
		client:click(button(client, "Moderation", ticks))
		world:run(1)
		capture(client, "ticks")
		show(world, client, store, "roles")
		client:click(button(client, "New role"))
		world:run(1)
		client:type(find(client, "New"):FindFirstChildWhichIsA("TextBox", true), "Helper")
		world:run(0.5)
		capture(client, "new-role")
	end
end

local function menus(options)
	return function(harness, capture)
		local world, client, store = start(harness, options)
		show(world, client, store, "interface", "Interface.Theme")
		client:click(find(client, "Interface.Theme"):FindFirstChild("Control", true))
		world:run(1)
		capture(client, "choice")
		client:click(find(client, "Interface.Theme"):FindFirstChild("Control", true))
		world:run(0.5)
		show(world, client, store, "commands/kick", "Commands.kick.Cooldown")
		client:click(find(client, "Commands.kick.Cooldown"):FindFirstChild("Choose", true))
		world:run(1)
		capture(client, "time")
		client:click(find(client, "Commands.kick.Cooldown"):FindFirstChild("Choose", true))
		world:run(0.5)
		show(world, client, store, "anticheat", "AntiCheat.Exempt.Users")
		capture(client, "exempt")
		set(world, client, store, CHANGES)
		client:run(store.OpenReview)
		world:run(2)
		client:click(button(client, "Save for this place"))
		world:run(1.5)
		capture(client, "confirm")
		client:click(button(client, "Save anyway"))
		world:run(4)
		capture(client, "saved")
	end
end

--- What can go wrong, or needs a decision.
local function states(options)
	return function(harness, capture)
		local world, client, store = start(harness, options)
		local modules = world.game.ReplicatedStorage.Keystone.Client
		local request = world.game.ReplicatedStorage.Keystone.Request
		show(world, client, store, "moderation")
		set(world, client, store, { ["Moderation.WarningsBeforeKick"] = 5 })
		save(
			client,
			request,
			"meanwhile",
			{ To = "place", Changes = { { "Moderation.WarningsBeforeKick", 8 } } }
		)
		world:run(3)
		capture(client, "meanwhile")
		client:run(store.OpenReview)
		world:run(3)
		capture(client, "conflict")
		client:run(function()
			store.KeepMine("Moderation.WarningsBeforeKick")
		end)
		world:run(3)
		local Net = client:require(modules.Stores.Net)
		local ask = Net.Settings
		client:run(function()
			store.Progress:set({ Kind = "saving", IsSlow = true })
		end)
		world:run(1)
		capture(client, "slow")
		client:run(function()
			store.Progress:set({ Kind = "idle" })
		end)
		world:run(1)
		Net.Settings = function(action, params)
			if action == "save" then
				return false, "The server didn't answer. Try again."
			end
			return ask(action, params)
		end
		client:click(button(client, "Save for this place"))
		world:run(4)
		capture(client, "failed")
		set(world, client, store, { ["Roles.helper.Level"] = 200 })
		world:run(3)
		capture(client, "refused")
	end
end

local function safe(options)
	return function(harness, capture)
		options = table.clone(options)
		options.safe, options.history = true, false
		local world, client, store = start(harness, options)
		show(world, client, store, "interface")
		capture(client, "start")
	end
end

local scenarios = {}
for _, screen in
	{
		{ Name = "desktop", Viewport = DESKTOP },
		{ Name = "light", Viewport = DESKTOP, Theme = "Paper" },
		{ Name = "terminal", Viewport = DESKTOP, Theme = "Terminal" },
		{ Name = "phone", Viewport = PORTRAIT, Platform = "touch" },
		{ Name = "phone-light", Viewport = PORTRAIT, Platform = "touch", Theme = "Paper" },
		{ Name = "sideways", Viewport = LANDSCAPE, Platform = "touch" },
	}
do
	for name, pages in PAGES do
		table.insert(scenarios, {
			name = `settings-{screen.Name}-{name}`,
			viewport = screen.Viewport,
			platform = screen.Platform,
			run = tour({ theme = screen.Theme }, pages),
		})
	end
	for name, make in { change = changing, controls = controls, menus = menus, states = states, safe = safe } do
		table.insert(scenarios, {
			name = `settings-{screen.Name}-{name}`,
			viewport = screen.Viewport,
			platform = screen.Platform,
			run = make({ theme = screen.Theme, platform = screen.Platform }),
		})
	end
end
return scenarios
