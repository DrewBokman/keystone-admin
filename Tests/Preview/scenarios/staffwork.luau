-- What staff wrote about players, and the numbers of staff.
local Harness = require("../../Harness")
local session = require("../session")

local Vector2 = Harness.types.Vector2

local DESKTOP = Vector2.new(1280, 720)
local PORTRAIT = Vector2.new(390, 844)
local LANDSCAPE = Vector2.new(844, 390)

local LONGNAME = 98765432

--- When the server starts: noon, so that today has something in it as well.
local NOW = 1767225600 + 43200
--- User ID, name, role, and about how busy they are.
local STAFF = {
	{ 201, "MarigoldMay", "admin", 1.2, 1 },
	{ 202, "tidewater_tom", "moderator", 1.7, 0.7 },
	{ 203, "Pixel_Priya", "moderator", 0.9, 1.6 },
	{ 204, "oakleaf", "helper", 0.6, 2.4 },
	{ 205, "JunoAtDawn", "helper", 1.1, 1.1 },
	{ 206, "formerfinn", nil, 0.5, 3 },
}

local function entry(value)
	return { value = value, version = 1, userIds = {}, metadata = {} }
end

--- Thirty days of somebody, the same numbers each time.
local function days(seed, busy, slow, first)
	local state = seed * 7919 + 17
	local function random()
		state = (state * 1103515245 + 12345) % 2 ^ 31
		return state / 2 ^ 31
	end
	local today = NOW // 86400
	local list = {}
	for number = today - 29, today - (first or 0) do
		if random() < 0.28 then
			continue
		end
		local function some(most)
			return math.floor(random() * most * busy + 0.35)
		end
		local handled, nothing, unclear = some(5), some(3), some(1.4)
		local closed = handled + nothing + unclear
		local take, close = {}, {}
		for _ = 1, closed do
			local range = tostring(math.clamp(math.floor(random() * 6 + 2 + slow * 2), 1, 24))
			local later = tostring(math.clamp(math.floor(random() * 5 + 8 + slow * 2), 1, 24))
			take[range] = (take[range] or 0) + 1
			close[later] = (close[later] or 0) + 1
		end
		list[tostring(number)] = {
			A = 1,
			T = closed + some(1),
			C = closed,
			H = handled,
			N = nothing,
			U = unclear,
			R = some(0.9),
			W = some(3),
			M = some(2),
			K = some(1.6),
			B = some(1.1),
			t = take,
			c = close,
		}
	end
	return { Days = list, Batches = {} }
end

local function data()
	local today = NOW // 86400
	local store = { staffstats = entry({ People = {} }) }
	local roles = {}
	for index, person in STAFF do
		local userId, _, role, busy, slow = table.unpack(person, 1, 5)
		store[`staffstats/{userId}`] = entry(days(index, busy, slow, if role then 0 else 6))
		store.staffstats.value.People[tostring(userId)] = today - (if role then 0 else 6)
		if role then
			roles[tostring(userId)] = { Role = role, By = 1, At = NOW }
		end
	end
	store["staffstats/1"] = entry(days(11, 0.4, 0.8))
	store.staffstats.value.People["1"] = today
	roles["7"] = { Role = "helper", By = 1, At = NOW }
	store["staffstats/7"] = entry(days(12, 0.8, 1))
	store.staffstats.value.People["7"] = today
	store.roles = entry(roles)
	local now = NOW
	store[`notes/{LONGNAME}`] = entry({
		Last = 3,
		List = {
			{
				Id = "a",
				Number = 1,
				Text = "Traded fair with two new players after we talked. Doing better.",
				By = 203,
				ByLevel = 200,
				At = now - 86400 * 12,
				Level = 0,
			},
			{
				Id = "b",
				Number = 2,
				Text = "Camps the spawn when nobody of us is on. Look at a replay before you act, he says that it is lag.",
				By = 202,
				ByLevel = 200,
				At = now - 86400 * 3,
				Level = 0,
				Pinned = true,
			},
			{
				Id = "c",
				Number = 3,
				Text = "Reported five people at once last night, none of it was true.",
				By = 1,
				ByLevel = 1000,
				At = now - 3600 * 5,
				Level = 0,
			},
		},
	})
	return { ["Keystone_v1/global"] = store }
end

local function open(harness)
	local users = {}
	for _, person in STAFF do
		table.insert(users, { UserId = person[1], Name = person[2] })
	end
	return session(
		harness,
		{ startTime = NOW, gameId = 99, placeId = 4999, datastores = data(), users = users }
	)
end

--- Runs something with a store of the client.
local function with(world, client, name, action)
	client:run(function()
		action(client:require(Harness.find(world.game.ReplicatedStorage.Keystone, "Client", `Stores.{name}`)))
	end)
end

local function go(world, client, page)
	with(world, client, "Windows", function(Windows)
		Windows.OpenPanel({ Page = page })
	end)
	world:run(2)
end

--- Scrolls the details until something with a name is near the top.
local function scrollTo(world, client, name)
	for _, object in client:gui().KeystonePanel:GetDescendants() do
		if object.Name == name and object:IsA("GuiObject") then
			local column = object:FindFirstAncestorWhichIsA("ScrollingFrame")
			if column and client:isVisible(column) then
				local below = object.AbsolutePosition.Y - column.AbsolutePosition.Y
				column.CanvasPosition += Vector2.new(0, below - 8)
				world:run(0.5)
				return
			end
		end
	end
	error(`there is no {name}`)
end

local function notes(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = open(harness)
			world:run(9)
			capture(client, "joined")
			world:run(12)
			go(world, client, "players")
			with(world, client, "Panel", function(Panel)
				Panel.ShowPerson(LONGNAME)
			end)
			world:run(2)
			scrollTo(world, client, "Notes from staff")
			capture(client, "player")
			with(world, client, "Notes", function(Notes)
				Notes.Draft(LONGNAME):set("Said sorry, gave the sword back")
			end)
			world:run(0.5)
			for _, object in client:gui().KeystonePanel:GetDescendants() do
				if object.Name == "Save note" and client:isVisible(object) then
					client:click(object)
					break
				end
			end
			world:run(1.4)
			capture(client, "saved")
			world:run(8)
			world:chat(players.Ada_Lovelace, ";report @xX_LongestNameXx_20 camping the spawn")
			world:run(3)
			with(world, client, "Reports", function(Reports)
				Reports.Open(nil)
			end)
			world:run(2)
			with(world, client, "Reports", function(Reports)
				Reports.Shown:set(Reports.List.Data:get().Reports[1].Id)
			end)
			world:run(1.5)
			scrollTo(world, client, "Notes from staff")
			capture(client, "report")
			world:chat(
				players.Builderman,
				";ban @xX_LongestNameXx_20 7d Camping the spawn after three warnings"
			)
			world:run(3)
			go(world, client, "bans")
			with(world, client, "Panel", function(Panel)
				Panel.Ban:set(LONGNAME)
			end)
			world:run(9)
			capture(client, "ban")
			world:chat(players.Builderman, ";notes @xX_LongestNameXx_20")
			world:run(2)
			capture(client, "command")
		end,
	}
end

local function stats(name, viewport, platform, theme)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = open(harness)
			world:run(26)
			if theme then
				world:chat(players.Builderman, `;theme {theme}`)
				world:run(6)
			end
			if platform == "touch" then
				go(world, client, "more")
				capture(client, "more")
			end
			go(world, client, "staff")
			capture(client, "list")
			with(world, client, "StaffStats", function(StaffStats)
				StaffStats.Sort:set("TakeTime")
				StaffStats.Range:set("Month")
				StaffStats.Shown:set(202)
			end)
			world:run(2)
			capture(client, "person")
			scrollTo(world, client, "Day by day")
			capture(client, "person-more")
			with(world, client, "Windows", function(Windows)
				Windows.ClosePanel()
			end)
			local ada = world:bootClient(players.Ada_Lovelace)
			world:run(26)
			if not theme then
				go(world, ada, "staff")
				capture(ada, "own")
			end
		end,
	}
end

--- A new game, where nobody has written or done anything, and then the longest note with nothing to break it at.
local function empty(name, viewport, platform)
	return {
		name = name,
		viewport = viewport,
		platform = platform,
		backdrop = "game",
		run = function(harness, capture)
			local world, client, players = session(harness, { startTime = NOW, gameId = 99, placeId = 4999 })
			world:run(26)
			go(world, client, "staff")
			with(world, client, "StaffStats", function(StaffStats)
				StaffStats.Shown:set(0)
			end)
			world:run(1.5)
			capture(client, "stats")
			go(world, client, "players")
			with(world, client, "Panel", function(Panel)
				Panel.ShowPerson(LONGNAME)
			end)
			world:run(2)
			scrollTo(world, client, "Notes from staff")
			capture(client, "notes")
			world:chat(players.Builderman, `;note @xX_LongestNameXx_20 {string.rep("Wmmmmmmmmm", 12)}`)
			world:run(1)
			world:chat(
				players.Builderman,
				`;note @xX_LongestNameXx_20 {string.rep("He gave the sword back ", 13)}`
			)
			world:run(9)
			go(world, client, "staff")
			go(world, client, "players")
			with(world, client, "Panel", function(Panel)
				Panel.ShowPerson(LONGNAME)
			end)
			world:run(2)
			scrollTo(world, client, "Notes from staff")
			capture(client, "long")
		end,
	}
end

--- Going through the page, one picture for each twelfth of a second.
local function film(name)
	return {
		name = name,
		viewport = DESKTOP,
		backdrop = "game",
		run = function(harness, capture)
			local world, client = open(harness)
			world:run(26)
			go(world, client, "staff")
			local index = 0
			local function play(count, change)
				if change then
					with(world, client, "StaffStats", change)
				end
				for _ = 1, count do
					index += 1
					capture(client, string.format("%04d", index))
					world:run(1 / 12)
				end
			end
			play(8)
			play(14, function(StaffStats)
				StaffStats.Range:set("Month")
			end)
			play(14, function(StaffStats)
				StaffStats.Sort:set("Taken")
				StaffStats.Shown:set(203)
			end)
			play(16, function(StaffStats)
				StaffStats.Sort:set("TakeTime")
			end)
		end,
	}
end

return {
	film("filmstaff"),
	notes("staffnotes", DESKTOP),
	notes("phone-staffnotes", PORTRAIT, "touch"),
	notes("sideways-staffnotes", LANDSCAPE, "touch"),
	stats("staffstats", DESKTOP),
	stats("phone-staffstats", PORTRAIT, "touch"),
	stats("sideways-staffstats", LANDSCAPE, "touch"),
	stats("paper-staffstats", DESKTOP, nil, "paper"),
	empty("emptystaff", DESKTOP),
	empty("phone-emptystaff", PORTRAIT, "touch"),
}
