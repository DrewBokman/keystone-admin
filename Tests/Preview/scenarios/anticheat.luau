-- The anti-cheat's page and everything else of it that staff see.
local Harness = require("../../Harness")
local busy = require("../anticheat")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)

local function panel(client)
	return client:gui().KeystonePanel
end

local function find(client, name)
	return panel(client):FindFirstChild(name, true)
end

--- The first visible button in the panel that contains a text.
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
	return error(`There is no button that says "{text}"`)
end

local function press(place, text)
	place.client:click(button(place.client, text))
	place.world:run(1.2)
end

local function store(place)
	return place.client:require(
		place.world.game.ReplicatedStorage.Keystone.Features.AntiCheat.Client.Stores.AntiCheat
	)
end

--- Opens the panel at a page.
local function open(place, page)
	place.client:run(function()
		place.client
			:require(place.world.game.ReplicatedStorage.Keystone.Client.Stores.Windows)
			.OpenPanel({ Page = page or "anticheat" })
	end)
	place.world:run(2)
end

--- Shows a person, a check or the overview beside the list, or the list with nil.
local function show(place, shown)
	place.client:run(function()
		store(place).Show(shown)
	end)
	place.world:run(1.2)
end

local function scroll(place, name, distance)
	local pane = find(place.client, name)
	for _, object in pane:GetDescendants() do
		if object:IsA("ScrollingFrame") and place.client:isVisible(object) and object.Name == "Scroller" then
			object.CanvasPosition = Vector2.new(0, distance)
		end
	end
	place.world:run(0.5)
end

--- Takes away what is told in a corner, for pictures of what is under it.
local function quiet(place)
	place.client:run(function()
		place.client:require(place.world.game.ReplicatedStorage.Keystone.Client.Stores.Toasts).List:set({})
	end)
	place.world:run(0.6)
end

--- The page from the first look to one person and one check.
local function tour(options)
	return function(harness, capture)
		local place = busy(harness, options)
		local client = place.client
		open(place)
		quiet(place)
		capture(client, "first")
		show(place, { Kind = "person", Id = 41 })
		capture(client, "person")
		scroll(place, "DetailPane", 420)
		capture(client, "person-below")
		scroll(place, "DetailPane", 0)
		if place.world.viewport == LANDSCAPE then
			press(place, "More")
			capture(client, "more")
		end
		press(place, "Allow for a while")
		quiet(place)
		capture(client, "allow")
		show(place, nil)
		press(place, "Checks")
		capture(client, "checks")
		show(place, { Kind = "check", Id = "Speed" })
		capture(client, "check")
	end
end

local list = {}
local function add(name, viewport, platform, run, backdrop)
	table.insert(list, {
		name = `anticheat-{name}`,
		viewport = viewport,
		platform = platform,
		run = run,
		backdrop = backdrop,
	})
end

add("desktop", DESKTOP, nil, tour({ Question = true }))
add("portrait", PORTRAIT, "touch", tour({ Question = true }))
add("landscape", LANDSCAPE, "touch", tour())
add("paper", DESKTOP, nil, tour({ Theme = "Paper" }))
add("terminal", DESKTOP, nil, tour({ Theme = "Terminal" }))
add("calm", DESKTOP, nil, function(harness, capture)
	local place = busy(harness, { People = "none" })
	open(place)
	capture(place.client, "first")
end)
--- While the checks learn: nobody has points, and what they counted is there on request.
local function learning(harness, capture)
	local place = busy(harness, { Learned = false })
	open(place)
	quiet(place)
	capture(place.client, "first")
	if place.world.viewport ~= DESKTOP then
		show(place, { Kind = "overview" })
		capture(place.client, "overview")
		show(place, nil)
	end
	place.client:click(find(place.client, "More"))
	place.world:run(1.5)
	capture(place.client, "everyone")
	press(place, "Checks")
	show(place, { Kind = "check", Id = "Reach" })
	capture(place.client, "check")
end
add("learning", DESKTOP, nil, learning)
--- What needs an answer or a decision of the owner, and a kick that is possible.
local function owner(harness, capture)
	local place = busy(harness, {
		Question = true,
		Suspended = true,
		Configure = function(config)
			config.AntiCheat.Checks = { Speed = "kick", Rise = "kick", Hover = "kick", Reach = "kick" }
		end,
	})
	open(place)
	quiet(place)
	show(place, { Kind = "overview" })
	capture(place.client, "overview")
	scroll(place, "DetailPane", 500)
	capture(place.client, "overview-below")
	show(place, { Kind = "person", Id = 41 })
	capture(place.client, "near-kick")
	place.command("Builderman", "allow @nova_dash 10")
	place.world:run(2)
	scroll(place, "DetailPane", 200)
	capture(place.client, "allowed")
	show(place, nil)
	press(place, "Checks")
	show(place, { Kind = "check", Id = "Walls" })
	capture(place.client, "question")
	show(place, { Kind = "check", Id = "Step" })
	capture(place.client, "suspended")
end
add("owner", DESKTOP, nil, owner)
add("phoneowner", PORTRAIT, "touch", owner)
add("moderator", DESKTOP, nil, function(harness, capture)
	local place = busy(harness, { As = "moderator", Question = true })
	open(place)
	quiet(place)
	capture(place.client, "overview")
	press(place, "Nova")
	capture(place.client, "person")
	press(place, "Checks")
	show(place, { Kind = "check", Id = "Speed" })
	capture(place.client, "check")
end)
local function many(harness, capture)
	local place = busy(harness, { People = 60, Suspended = false })
	open(place)
	quiet(place)
	capture(place.client, "first")
end
add("many", DESKTOP, nil, many)
--- Something the game does looks like cheating, for everybody at once.
add("allsuspended", DESKTOP, nil, function(harness, capture)
	local place = busy(harness, { People = 12 })
	open(place)
	quiet(place)
	capture(place.client, "first")
end)
add("off", DESKTOP, nil, function(harness, capture)
	local place = busy(harness, {
		People = "none",
		Configure = function(config)
			config.AntiCheat.Enabled = false
		end,
	})
	open(place)
	capture(place.client, "first")
end)
--- What there is of it elsewhere: the notice, the section on a person's page and the log.
local function elsewhere(harness, capture)
	local place = busy(harness)
	local client = place.client
	place.world:run(8, 0.1)
	capture(client, "toast")
	client:click(client:gui().KeystoneToasts:FindFirstChild("Details", true))
	place.world:run(2)
	capture(client, "why")
	open(place, "players")
	client:run(function()
		client:require(place.world.game.ReplicatedStorage.Keystone.Client.Stores.Panel).ShowPerson(41)
	end)
	place.world:run(1.5)
	quiet(place)
	capture(client, "player")
	open(place, "logs")
	press(place, "Anti-cheat")
	capture(client, "log")
	if client:env().workspace.CurrentCamera.ViewportSize.X < 500 then
		client:click(find(client, "Navigation"):FindFirstChild("more", true))
		place.world:run(1)
		capture(client, "more")
	end
end
add("elsewhere", DESKTOP, nil, elsewhere)
add("phoneelsewhere", PORTRAIT, "touch", elsewhere)
--- What the scripts on players' devices do. How they answer is made up, but the words are those of Beat.
local function devices(harness, capture)
	local place = busy(harness)
	local Beat, Checks = place.module("Beat"), place.module("Checks")
	local STATES = {
		nova_dash = {
			Status = "suspicious",
			Slots = {
				"Was sent again, and stopped without an answer 2 times",
				"Answers",
				"It worked here at first and then stopped each time, so it isn't sent any more.",
				"Answers",
			},
		},
		patchwork_lee = {
			Status = "quiet",
			Slots = {
				"Last answered 4 minutes ago",
				"Last answered 4 minutes ago",
				"It never worked on this device.",
				"Last answered 4 minutes ago",
			},
		},
	}
	Beat.GetState = function(player)
		return STATES[player.Name]
			or { Status = "healthy", Slots = { "Answers", "Answers", "Answers", "Answers" } }
	end
	-- As if the live tests had passed.
	for id in Checks.All do
		Checks.LiveTested[id] = true
	end
	quiet(place)
	place.world:run(700, 0.5)
	place.module("Notices").Forget(41)
	place.find("nova_dash", "C1", {})
	place.find("nova_dash", "Blocked", { 2 })
	place.world:run(20, 0.5)
	place.find("nova_dash", "Forged", {})
	place.find("nova_dash", "Console", { 3 })
	place.world:run(20, 0.5)
	place.find("nova_dash", "Forged", {})
	for _ = 1, 60 do
		place.world:run(0.5)
		if place.client:gui().KeystoneToasts:FindFirstChild("Details", true) then
			break
		end
	end
	place.world:run(1)
	capture(place.client, "notice")
	open(place)
	quiet(place)
	show(place, { Kind = "overview" })
	place.world:run(6)
	capture(place.client, "overview")
	show(place, { Kind = "person", Id = 41 })
	capture(place.client, "person")
	scroll(place, "DetailPane", 900)
	capture(place.client, "blocked")
	show(place, { Kind = "person", Id = 44 })
	scroll(place, "DetailPane", 900)
	capture(place.client, "quiet")
	show(place, nil)
	press(place, "Checks")
	show(place, { Kind = "check", Id = "C1" })
	capture(place.client, "check")
end
add("devices", DESKTOP, nil, devices)
add("phonedevices", PORTRAIT, "touch", devices)
--- What moves while somebody watches.
add("motion", DESKTOP, nil, function(harness, _, film)
	local place = busy(harness)
	open(place)
	quiet(place)
	show(place, { Kind = "person", Id = 12 })
	place.find("alanturing", "Hover", { 24 }, "held")
	place.find("alanturing", "Rise", { 22, 8 }, "back")
	place.find("alanturing", "Arguments", { 1 })
	film(place.client, "overtakes", {
		seconds = 1.2,
		every = 0.1,
		columns = 4,
		crop = "Body",
	})
end)
assert(Enum)
return list
