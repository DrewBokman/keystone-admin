-- The panel with its pages, driven the way a person would.
local Harness = require("../../Harness")
local session = require("../session")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)
local TABLET = Vector2.new(1024, 768)
local LARGE = Vector2.new(1920, 1080)

--- Lines that the owner ran before the panel is opened.
local HISTORY = {
	"warn @alanturing spamming the chat",
	"warn @alanturing said something rude to three people at once in the lobby and then left",
	"ban 2002 7d exploiting",
	"ban 3003 perm selling things outside of Roblox",
	"ban 4004 1d",
	"mute @xX_LongestNameXx_20 1h too loud",
	"temprole @alanturing helper 7d",
	"fly me",
	"frobnicate",
	"speed me 32",
}

--- People who are banned and aren't in the server.
local GONE = {
	{ Name = "ExploitKing99", UserId = 2002, DisplayName = "King" },
	{ Name = "robux_seller", UserId = 3003, DisplayName = "Seller" },
	{ Name = "Quiet_Pat", UserId = 4004, DisplayName = "Pat" },
}

local function find(client, name)
	return client:gui().KeystonePanel:FindFirstChild(name, true)
end

--- The first visible button that contains a text.
local function button(client, text)
	for _, object in client:gui().KeystonePanel:GetDescendants() do
		if object:IsA("TextButton") and client:isVisible(object) then
			for _, label in object:GetDescendants() do
				if label:IsA("TextLabel") and label.Text == text then
					return object
				end
			end
		end
	end
	error(`There is no button that says "{text}"`)
end

--- The session with some history: punishments, warnings, teams, roles and log entries.
local function start(harness, options)
	options = options or {}
	local world, client, players = session(harness, {
		users = GONE,
		configure = function(config)
			config.Interface.Blur = options.blur ~= false
			if options.theme then
				config.Interface.Theme = options.theme
			end
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { 7 }
				elseif role.Id == "moderator" then
					role.Members.Users = { 31 }
				end
			end
		end,
	})
	local request = world.game.ReplicatedStorage.Keystone.Request
	for _, line in HISTORY do
		client:run(function()
			request:InvokeServer("run", line)
		end)
		world:run(0.5)
	end
	-- Long enough for what these left on the screen to go away.
	world:run(8)
	if options.count then
		for index = 1, options.count do
			world:addPlayer({
				Name = `Visitor_{index}`,
				UserId = 1000 + index,
				DisplayName = `Visitor {index}`,
			})
		end
		world:run(1)
	end
	return world, client, players
end

local function open(world, client)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Panel", true))
	world:run(1.2)
end

local function go(world, client, page)
	client:click(find(client, "Navigation"):FindFirstChild(page, true))
	world:run(1)
end

--- Every page, and the details in each.
local function tour(options)
	return function(harness, capture)
		local world, client = start(harness, options)
		open(world, client)
		capture(client, "players")
		client:click(button(client, "Alan"))
		world:run(1.2)
		capture(client, "person")
		client:click(button(client, "Ban"))
		world:run(1.2)
		capture(client, "ban-form")
		go(world, client, "commands")
		capture(client, "commands")
		client:click(button(client, "Fun"))
		world:run(1)
		capture(client, "commands-open")
		client:type(find(client, "Input"), "announse")
		world:run(1)
		capture(client, "command-search")
		client:click(button(client, "announce"))
		world:run(1)
		capture(client, "command")
		go(world, client, "bans")
		capture(client, "bans")
		client:click(find(client, "Area"):FindFirstChildWhichIsA("TextButton", true))
		world:run(1)
		capture(client, "ban")
		go(world, client, "logs")
		capture(client, "logs")
		client:click(find(client, "Area"):FindFirstChildWhichIsA("TextButton", true))
		world:run(1)
		capture(client, "log")
		go(world, client, "roles")
		capture(client, "roles")
		client:click(button(client, "Moderator"))
		world:run(1)
		capture(client, "role")
		go(world, client, "settings")
		capture(client, "settings")
	end
end

--- Lets two messages come up, one after the other.
local function notify(world, client)
	local Toasts = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Toasts)
	client:run(function()
		Toasts.Show({ Kind = "success", Text = "Muted Alan for 1 hour." })
	end)
	world:run(0.1)
	client:run(function()
		Toasts.Show({ Kind = "error", Text = "Ada is no longer here." })
	end)
end

--- Film strips of what moves.
local function motion(harness, _, film)
	local world, client = start(harness)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Panel", true))
	film(client, "open", { seconds = 0.4, every = 1 / 20, columns = 3 })
	world:run(1)
	client:click(button(client, "Alan"))
	film(client, "select", { seconds = 0.3, every = 1 / 20, columns = 3 })
	world:run(1)
	client:click(button(client, "Ban"))
	film(client, "form", { seconds = 0.3, every = 1 / 20, columns = 3 })
	world:run(1)
	client:click(find(client, "Navigation"):FindFirstChild("logs", true))
	film(client, "page", { seconds = 0.3, every = 1 / 20, columns = 3 })
	world:run(1)
	client:click(find(client, "Navigation"):FindFirstChild("players", true))
	world:run(1)
	client:click(button(client, "Pick"))
	film(client, "pick", { seconds = 0.3, every = 1 / 20, columns = 3 })
	world:run(1)
	client:type(find(client, "Input"), "ala")
	film(client, "list", { seconds = 0.4, every = 1 / 20, columns = 3 })
	world:run(1)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Panel", true))
	film(client, "close", { seconds = 0.4, every = 1 / 20, columns = 3 })
	notify(world, client)
	film(client, "toast", { seconds = 0.4, every = 1 / 20, columns = 3 })
end

local function phoneMotion(harness, _, film)
	local world, client = start(harness)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Panel", true))
	film(client, "open", { seconds = 0.35, every = 1 / 20, columns = 8 })
	world:run(1)
	client:click(button(client, "Alan"))
	film(client, "push", { seconds = 0.35, every = 1 / 20, columns = 8 })
	world:run(1)
	client:click(find(client, "Navigation"):FindFirstChild("bans", true))
	film(client, "page", { seconds = 0.35, every = 1 / 20, columns = 8 })
	notify(world, client)
	film(client, "toast", { seconds = 0.35, every = 1 / 20, columns = 8 })
	world:run(1)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Panel", true))
	film(client, "close", { seconds = 0.35, every = 1 / 20, columns = 8 })
	world:run(1)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Commands", true))
	film(client, "bar", { seconds = 0.35, every = 1 / 20, columns = 8 })
	client:type(client:focused(), "kick a")
	film(client, "typing", { seconds = 0.35, every = 1 / 20, columns = 8 })
	world:run(1)
	client:click(client:gui().KeystoneLauncher:FindFirstChild("Commands", true))
	film(client, "unbar", { seconds = 0.35, every = 1 / 20, columns = 8 })
end

--- What is less common: nothing found, several picked, someone above us, no permission, errors.
local function states(harness, capture)
	local world, client, players = start(harness, { count = 12 })
	open(world, client)
	client:type(find(client, "Input"), "nobody_like_this")
	world:run(1)
	capture(client, "nothing-found")
	client:click(find(client, "Clear"))
	world:run(0.5)
	client:click(button(client, "Pick"))
	world:run(0.5)
	client:click(button(client, "Ada"))
	client:click(button(client, "Grace"))
	client:click(button(client, "Visitor 1"))
	world:run(1)
	capture(client, "picked")
	if find(client, "Review") and client:isVisible(find(client, "Review")) then
		client:click(find(client, "Review"))
		world:run(1)
		capture(client, "review")
	end

	local grace = world:bootClient(players.GraceHopper)
	world:run(1)
	open(world, grace)
	grace:click(button(grace, "Ada"))
	world:run(1)
	capture(grace, "above-us")

	local visitor = world:bootClient(players.xX_LongestNameXx_20)
	world:run(1)
	visitor:tapKey(Enum.KeyCode.F4)
	world:run(1)
	capture(visitor, "visitor")
end

--- What opens inside the details, and what a page shows while it waits or can't load.
local function more(harness, capture)
	local world, client = start(harness)
	local module = world.game.ReplicatedStorage.Keystone.Client
	local Net = client:require(module.Stores.Net)
	local query = Net.Query
	open(world, client)
	client:click(button(client, "Somebody Longname"))
	world:run(1)
	for _, box in client:gui().KeystonePanel:GetDescendants() do
		if box:IsA("TextBox") and box.PlaceholderText == "Search actions" then
			client:type(box, "speed")
		end
	end
	world:run(0.8)
	capture(client, "actions")
	client:click(button(client, "speed"))
	world:run(1)
	capture(client, "action")
	client:run(function()
		client:require(module.Stores.Panel).ShowPerson(2002)
	end)
	world:run(1)
	capture(client, "offline")
	go(world, client, "roles")
	client:click(button(client, "Helper"))
	world:run(1)
	client:click(find(client, "DetailPane"):FindFirstChild("Person", true))
	world:run(0.6)
	client:click(button(client, "Change role"))
	world:run(1)
	capture(client, "role-change")
	Net.Query = function()
		return false, "The server didn't answer. Try again."
	end
	go(world, client, "bans")
	capture(client, "failed")
	Net.Query = function()
		client:env().task.wait(5)
		return query("logs", {})
	end
	client:click(find(client, "Navigation"):FindFirstChild("logs", true))
	world:run(0.5)
	capture(client, "loading")
	Net.Query = query
	go(world, client, "settings")
	client:run(function()
		client:require(module.Theme).Scale:set(1.3)
	end)
	world:run(1)
	go(world, client, "players")
	capture(client, "largest")
end

local list = {}
local function add(name, viewport, platform, run, backdrop)
	table.insert(
		list,
		{ name = `panel-{name}`, viewport = viewport, platform = platform, run = run, backdrop = backdrop }
	)
end

add("desktop", DESKTOP, nil, tour())
add("portrait", PORTRAIT, "touch", tour())
add("landscape", LANDSCAPE, "touch", tour())
add("tablet", TABLET, "touch", tour())
add("large", LARGE, nil, tour({ count = 40 }))
add("paper", DESKTOP, nil, tour({ theme = "Paper" }))
add("terminal", DESKTOP, nil, tour({ theme = "Terminal", blur = false }))
add("motion", DESKTOP, nil, motion)
add("phonemotion", PORTRAIT, "touch", phoneMotion)
add("states", DESKTOP, nil, states)
add("more", DESKTOP, nil, more)
add("phonemore", PORTRAIT, "touch", more)
add("phonestates", PORTRAIT, "touch", states)
return list
