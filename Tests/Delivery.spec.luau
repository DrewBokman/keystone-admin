--[[
	What each player is sent and what it is called, with Config.Hidden as games have it: staff's part only for staff,
	effects only for whoever has them, whatever order things arrive in, and no name or answer that tells more.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local CommandLines = require("./CommandLines")
local Enum = Harness.types.Enum
local test = Harness.test

local OWNER, ADMIN, MODERATOR, HELPER, BOB, ANN = 1, 2, 3, 4, 10, 11
local PEOPLE = {
	{ Name = "Olivia", UserId = OWNER },
	{ Name = "Adam", UserId = ADMIN },
	{ Name = "Mia", UserId = MODERATOR },
	{ Name = "Hugo", UserId = HELPER },
	{ Name = "Bob", UserId = BOB },
	{ Name = "Ann", UserId = ANN },
}

local function configure(config)
	local users = { owner = OWNER, admin = ADMIN, moderator = MODERATOR, helper = HELPER }
	for _, role in config.Roles do
		if users[role.Id] then
			role.Members.Users = { users[role.Id] }
		end
	end
end

--- A server with the people whose names are given, and their clients.
local function start(names, options)
	local settings = table.clone(options or {})
	local change = settings.configure
	if settings.hidden == nil then
		settings.hidden = true
	end
	settings.configure = function(config)
		configure(config)
		-- The scripts of the anti-cheat have containers of their own. They are in AntiCheatClient.spec.luau.
		config.AntiCheat.Client = false
		-- So has the button for reports, which is in Reports.spec.luau.
		config.Interface.ReportButton = false
		if change then
			change(config)
		end
	end
	settings.gameId = settings.gameId or 99
	settings.users = { { Name = "Offline", UserId = 50 } }
	local world = Harness.new(settings)
	world:bootServer()
	local players, clients = {}, {}
	for _, person in PEOPLE do
		if table.find(names, person.Name) then
			players[person.Name] = world:addPlayer(table.clone(person))
			clients[person.Name] = world:bootClient(players[person.Name])
		end
	end
	world:run(1)
	return world, players, clients
end

local function request(world, player, ...)
	return world:invokeRemote(player, Harness.remotes(world).Request, ...)
end

--- Runs a line and returns its first result.
local function run(world, player, line)
	local response = request(world, player, "run", line)
	assert(response.Ok, `"{line}": {response.Message}`)
	return response.Results[1]
end

local function succeed(world, player, line)
	local result = run(world, player, line)
	assert(result.Ok, `"{line}": {result.Message}`)
	return result.Message
end

--- Lets somebody send another text for others at once.
local function takeBack(world, player)
	world:require(world.game.ServerScriptService.Keystone.Server.Filter).TakeBack(player)
end

local function refuse(world, player, line, message)
	local result = run(world, player, line)
	assert(not result.Ok, `"{line}" worked`)
	assert(result.Message == message, `"{line}" was refused with "{result.Message}"`)
end

--- The name that something has in this server.
local function nameOf(world, readable)
	return world:require(world.game.ServerScriptService.Keystone.Shared.Disguise).Get(readable)
end

--- Whether an effect is on for a player, as their own device knows it.
local function knowsOf(world, client, effect)
	local name = nameOf(world, `Keystone_{effect}`)
	return client:run(function()
		return client.player:GetAttribute(name)
	end) == true
end

local function layer(world, client, name)
	return client:gui():FindFirstChild(nameOf(world, `Keystone{name}`))
end

--- Paths of all modules and scripts that a client can see of Keystone, in the tree and in containers.
local function seen(world, client)
	local tree = Harness.tree(world)
	return client:run(function()
		local found = {}
		local function look(root, path)
			for _, child in root:GetChildren() do
				local own = `{path}{child.Name}`
				if child:IsA("LuaSourceContainer") then
					found[own] = true
				end
				look(child, `{own}/`)
			end
		end
		look(tree, "")
		for _, gui in client.player:FindFirstChildOfClass("PlayerGui"):GetChildren() do
			look(gui, "")
		end
		return found
	end)
end

--- What belongs to staff: modules that Client/Staff leads to and nobody else needs.
local function isStaffs(path)
	return string.find(path, "^Client/Apps") ~= nil
		or string.find(path, "^Features/%w+/Client/Panel") ~= nil
		or string.find(path, "^Client/Staff$") ~= nil
		or string.find(path, "^Client/Shell/Launcher$") ~= nil
		or string.find(path, "^Client/Shell/Confirm$") ~= nil
		or string.find(path, "^Features/AntiCheat/Client/Stores/AntiCheat") ~= nil
		or string.find(path, "^Client/Stores/Runner$") ~= nil
		or string.find(path, "^Client/Stores/People$") ~= nil
		or string.find(path, "^Features/Code/Client/Stores/Code$") ~= nil
		or string.find(path, "^Shared/Luau") ~= nil
		or string.find(path, "^Shared/CodeEditor") ~= nil
		or string.find(path, "^Shared/Completion") ~= nil
		or string.find(path, "^Shared/Selectors$") ~= nil
		or string.find(path, "^Features/AntiCheat/Shared/AntiCheatTypes$") ~= nil
end

local function assertNoStaff(paths, who)
	for path in paths do
		assert(not isStaffs(path), `{who} was sent {path}`)
	end
end

--- Whether some text on a client's screen has these words.
local function says(client, words)
	for _, object in client:gui():GetDescendants() do
		if
			(object:IsA("TextLabel") or object:IsA("TextButton"))
			and string.find(object.Text, words, 1, true)
			and client:isVisible(object)
		then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------------------------- who gets what

test("without a role there is no staff module, effect, list or window on a device", function()
	local world, _, clients = start({ "Olivia", "Bob" })
	local paths = seen(world, clients.Bob)
	assert(paths["Client/Main"] and paths["Themes/Graphite"], "the base isn't there")
	assertNoStaff(paths, "Bob")
	for path in paths do
		assert(not string.find(path, "Client/Effects"), `Bob was sent {path}`)
	end

	assert(layer(world, clients.Bob, "Toasts"), "Bob has no toasts")
	for _, name in { "Launcher", "Panel", "CommandBar", "Confirm" } do
		assert(not layer(world, clients.Bob, name), `Bob has the layer {name}`)
		assert(layer(world, clients.Olivia, name), `Olivia misses the layer {name}`)
	end
	clients.Bob:tapKey(Enum.KeyCode.Semicolon)
	clients.Bob:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(not clients.Bob:focused(), "the key of the command bar did something")

	-- Olivia's part is in her own PlayerGui, where Bob's device can't look.
	local others = clients.Bob:run(function()
		return clients.Olivia.player:FindFirstChildOfClass("PlayerGui")
	end)
	assert(others == nil, "Bob sees what Olivia was sent")
	world:assertNoErrors()
end)

test("the catalog of a player without a role only has their own role", function()
	local world, players = start({ "Olivia", "Hugo", "Bob" })
	local catalog = request(world, players.Bob, "hello").Catalog
	assert(#catalog.Roles == 1 and catalog.Roles[1].Id == "player", "it lists other roles")
	assert(#catalog.Commands == 0, "it lists commands")
	assert(next(catalog.Queries) == nil, "it lists queries")
	assert(next(catalog.Lists) == nil, "it has lists")
	local staffs = request(world, players.Hugo, "hello").Catalog
	assert(#staffs.Roles == 5 and #staffs.Commands > 5 and staffs.Queries.people, "staff miss something")
	world:assertNoErrors()
end)

test("everyone still gets replies, announcements, polls, lists, the countdown and themes", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	world:chat(players.Bob, ";ping")
	world:run(1)
	assert(says(clients.Bob, "Your ping is"), "the reply didn't show")
	world:chat(players.Bob, ";help")
	world:run(1)
	assert(says(clients.Bob, "Commands") and says(clients.Bob, ";ping"), "the list didn't show")
	succeed(world, players.Olivia, "announce Doors open soon")
	world:run(1)
	assert(says(clients.Bob, "Doors open soon"), "the announcement didn't show")
	succeed(world, players.Olivia, "countdown 30")
	world:run(2)
	local shows = false
	for _, object in layer(world, clients.Bob, "Countdown"):GetDescendants() do
		shows = shows or (object:IsA("TextLabel") and clients.Bob:isVisible(object))
	end
	assert(shows, "the countdown didn't show")
	takeBack(world, players.Olivia)
	succeed(world, players.Olivia, "poll Which map? | Desert | Forest")
	world:run(1)
	assert(says(clients.Bob, "Which map?"), "the poll didn't show")
	for _, object in clients.Bob:gui():GetDescendants() do
		if object:IsA("TextLabel") and object.Text == "Desert" then
			clients.Bob:click(object)
			break
		end
	end
	world:run(1)
	assert(string.find(succeed(world, players.Olivia, "endpoll"), "."), "no answer")
	succeed(world, players.Bob, "theme paper")
	world:run(1)
	local theme = clients.Bob:require(Harness.tree(world).Client.Theme)
	assert(theme.Current:get() == "Paper", "the theme didn't change")
	world:assertNoErrors()
end)

test("staff's part comes with a role, leaves with it, and carries on when it is back", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	succeed(world, players.Olivia, "setrole bob helper")
	world:run(1)
	local tree = Harness.tree(world)
	assert(layer(world, clients.Bob, "Launcher"), "the launcher didn't come")
	clients.Bob:tapKey(Enum.KeyCode.Semicolon)
	world:run(0.5)
	clients.Bob:type(assert(clients.Bob:focused(), "there is no command bar"), "ping")
	clients.Bob:tapKey(Enum.KeyCode.Return)
	world:run(1)
	assert(says(clients.Bob, "Your ping is"), "the command bar did nothing")
	local runner = clients.Bob:run(function()
		return tree.Client.Stores.Runner
	end)
	assert(#clients.Bob:require(runner).History:get() == 1)
	clients.Bob:tapKey(Enum.KeyCode.F4)
	world:run(1)

	succeed(world, players.Olivia, "removerole bob")
	world:run(1)
	assert(not layer(world, clients.Bob, "Launcher") and not layer(world, clients.Bob, "Panel"), "it stayed")
	world:run(6)
	assertNoStaff(seen(world, clients.Bob), "Bob, who has no role any more,")
	clients.Bob:tapKey(Enum.KeyCode.F4)
	world:run(0.5)
	world:assertNoErrors()

	succeed(world, players.Olivia, "setrole bob moderator")
	world:run(1)
	assert(layer(world, clients.Bob, "Panel"), "it didn't come back")
	assert(#clients.Bob:require(runner).History:get() == 1, "it started from nothing")
	clients.Bob:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(says(clients.Bob, "Players"), "the panel is empty")
	world:assertNoErrors()
end)

test("a role that is given and taken over and over ends in the right state", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	local tree = Harness.tree(world)
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	for round = 1, 6 do
		Delivery.Give(players.Bob, "staff")
		if round % 2 == 0 then
			world:run(0.01)
		end
		Delivery.Take(players.Bob, "staff")
	end
	world:run(8)
	assertNoStaff(seen(world, clients.Bob), "Bob")
	Delivery.Take(players.Bob, "staff")
	Delivery.Give(players.Bob, "staff")
	Delivery.Give(players.Bob, "staff")
	assert(#Delivery.GetContainers(players.Bob) == 1, "he was sent the same twice")
	world:run(1)
	assert(clients.Bob:run(function()
		return tree.Client:FindFirstChild("Staff") ~= nil
	end))
	world:assertNoErrors()
end)

test("effects come when they start, with what they need, and only once", function()
	local world, players, clients = start({ "Olivia", "Bob", "Ann" })
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	succeed(world, players.Olivia, "fly bob")
	world:run(1)
	local paths = seen(world, clients.Bob)
	assert(
		paths["Features/Movement/Client/Effects/Fly"] and paths["Client/MoveInput"],
		"the effect isn't there"
	)
	assert(not paths["Features/Camera/Client/Effects/Freecam"], "others came along")
	assert(not seen(world, clients.Ann)["Features/Movement/Client/Effects/Fly"], "Ann was sent it as well")
	local count = #Delivery.GetContainers(players.Bob)
	succeed(world, players.Olivia, "unfly bob")
	succeed(world, players.Olivia, "fly bob")
	assert(#Delivery.GetContainers(players.Bob) == count, "it was sent again")
	succeed(world, players.Olivia, "rain")
	world:run(1)
	assert(seen(world, clients.Ann)["Features/Weather/Client/Effects/Weather"], "Ann has no rain")
	world:assertNoErrors()
end)

test("somebody who trips while flying falls, and flies again afterwards", function()
	local world, players, clients = start({ "Olivia" })
	local humanoid = players.Olivia.Character:FindFirstChildOfClass("Humanoid")
	local function state()
		return clients.Olivia:run(function()
			return humanoid:GetState()
		end)
	end
	succeed(world, players.Olivia, "fly")
	world:run(0.5)
	assert(state() == Enum.HumanoidStateType.PlatformStanding, `flying is {state()}`)
	succeed(world, players.Olivia, "trip me")
	-- Flight only hears of it together with the fall, and lets go a frame later.
	world:run(0.3)
	assert(state() == Enum.HumanoidStateType.FallingDown, `falling is {state()}`)
	world:run(4)
	assert(state() == Enum.HumanoidStateType.PlatformStanding, `flying again is {state()}`)
	world:assertNoErrors()
end)

test("an effect knows of the others, and nobody else does", function()
	local world, players, clients = start({ "Olivia", "Bob", "Ann" })
	succeed(world, players.Olivia, "stun bob")
	succeed(world, players.Olivia, "freeze bob")
	succeed(world, players.Olivia, "esp")
	world:run(0.5)
	assert(knowsOf(world, clients.Bob, "Stun"), "Bob's device doesn't know")
	assert(next(players.Bob:GetAttributes()) == nil, "it is on the server")
	assert(clients.Bob:run(function()
		return players.Bob:GetAttribute("Keystone_Stun")
	end) == nil, "it says where it is from")
	assert(clients.Ann:run(function()
		return next(players.Bob:GetAttributes())
	end) == nil, "Ann can tell")
	assert(knowsOf(world, clients.Olivia, "Esp"))
	succeed(world, players.Olivia, "unstun bob")
	world:run(0.5)
	assert(not knowsOf(world, clients.Bob, "Stun"), "it stayed")
	-- What staff see of a player still says it, but not that somebody watches.
	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	assert(table.find(Effects.GetNames(players.Bob), "Freeze") ~= nil)
	assert(#Effects.GetNames(players.Olivia) == 0, "watching is listed")
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------------- arrival

--- Takes the contents of containers away as they come, and gives them back with the function it returns: a piece in
--- every frame, in the order that "pick" chooses.
local function holdBack(world, player)
	local held = {}
	local gui = player:FindFirstChildOfClass("PlayerGui")
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	local function take(root)
		for _, child in root:GetChildren() do
			take(child)
			table.insert(held, { Child = child, Parent = root })
			child.Parent = nil
		end
	end
	local connection = gui.ChildAdded:Connect(function(child)
		if Delivery.IsOwn(child) then
			take(child)
		end
	end)
	return function(pick)
		connection:Disconnect()
		while #held > 0 do
			for _ = 1, 8 do
				local piece = table.remove(held, pick(#held))
				if piece then
					piece.Child.Parent = piece.Parent
				end
			end
			world:run(1 / 60)
		end
	end,
		held
end

for name, pick in
	{
		["first things first"] = function()
			return 1
		end,
		["last things first"] = function(count)
			return count
		end,
		["things from the middle"] = function(count)
			return math.ceil(count / 2)
		end,
	}
do
	test(`staff's part and an effect work when they arrive late, {name}`, function()
		local world, players, clients = start({ "Olivia", "Bob" })
		local release, held = holdBack(world, players.Bob)
		succeed(world, players.Olivia, "setrole bob helper")
		succeed(world, players.Olivia, "fly bob")
		succeed(world, players.Olivia, "message bob Welcome to the team")
		world:run(1)
		assert(#held > 100, "nothing was held back")
		assert(not layer(world, clients.Bob, "Launcher"), "started too early")
		assert(says(clients.Bob, "Welcome to the team"), "a message waits for what it doesn't need")
		release(pick)
		world:run(1)
		assert(layer(world, clients.Bob, "Launcher"), "it never started")
		assert(knowsOf(world, clients.Bob, "Fly"), "the effect didn't start")
		world:assertNoErrors()
	end)
end

test("a player who joins with staff's part still on its way starts as soon as it is there", function()
	local world = Harness.new({ hidden = true, creatorId = OWNER })
	world:bootServer()
	local player = world:addPlayer({ Name = "Olivia", UserId = OWNER })
	local release = holdBack(world, player)
	local client = world:bootClient(player)
	world:run(2)
	assert(layer(world, client, "Toasts"), "the base waits for staff's part")
	assert(not layer(world, client, "Panel"))
	release(function(count)
		return count
	end)
	world:run(1)
	assert(layer(world, client, "Panel"), "it never started")
	world:assertNoErrors()
end)

test("a container that is lost on the way is asked for and sent again", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	local lost = 0
	local gui = players.Bob:FindFirstChildOfClass("PlayerGui")
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	gui.ChildAdded:Connect(function(child)
		if lost < 2 and Delivery.IsOwn(child) then
			lost += 1
			child:Destroy()
		end
	end)
	succeed(world, players.Olivia, "setrole bob helper")
	world:run(50)
	assert(lost == 2, `it was lost {lost} times`)
	assert(layer(world, clients.Bob, "Panel"), "it was never sent again")
	world:assertNoErrors()
end)

test("staff's part arrives on a slow connection, however long that takes, and isn't sent twice", function()
	for _, seconds in { 22, 45, 130 } do
		local world, players, clients = start({ "Olivia", "Bob" })
		local _, held = holdBack(world, players.Bob)
		succeed(world, players.Olivia, "setrole bob helper")
		world:run(0.5)
		local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
		local container = Delivery.GetContainers(players.Bob)[1]
		local total = #held
		for second = 1, seconds do
			while #held > total * (1 - second / seconds) do
				local piece = table.remove(held)
				piece.Child.Parent = piece.Parent
			end
			world:run(1, 1 / 20)
		end
		world:run(1)
		assert(layer(world, clients.Bob, "Panel"), `after {seconds} seconds it isn't there`)
		assert(Delivery.GetContainers(players.Bob)[1] == container, "it was sent again")
		world:assertNoErrors()
	end
end)

--- Warnings on the server that tell the owner to turn hiding off.
local function adviceOf(world)
	local list = {}
	for _, message in world.output do
		if string.find(message.message, "Config.Hidden = false", 1, true) then
			table.insert(list, message.message)
		end
	end
	return list
end

--- Has nothing that the server puts into a player's PlayerGui get to them, without anything on the device removing it.
--- Returns how many containers were sent that way so far.
local function loseAll(world, player)
	local nowhere = world:env().Instance.new("Folder")
	nowhere.Parent = world.game:GetService("ServerStorage")
	world.server.hooks = {
		FindFirstChildOfClass = function(original, self, class)
			return if class == "PlayerGui" and self == player then nowhere else original(self, class)
		end,
	}
	return function()
		return #nowhere:GetChildren()
	end
end

test("staff's part takes another way when the game empties PlayerGui all the time", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	local gui = players.Bob:FindFirstChildOfClass("PlayerGui")
	gui.ChildAdded:Connect(function(child)
		if Delivery.IsOwn(child) then
			child:Destroy()
		end
	end)
	-- It is gone before all of it has arrived, which takes a while over a real connection.
	clients.Bob:hook("GetAttribute", function(original, self, name)
		local isThere = name ~= "Size" or self:IsDescendantOf(world.game.ReplicatedStorage)
		return if isThere then original(self, name) else math.huge
	end)
	succeed(world, players.Olivia, "setrole bob helper")
	world:run(10)
	assert(layer(world, clients.Bob, "Panel"), "it never came")
	local advice = adviceOf(world)
	assert(#advice == 1 and string.find(advice[1], "empties PlayerGui", 1, true), table.concat(advice, " / "))
	-- What comes later doesn't have to get lost first.
	succeed(world, players.Olivia, "fly bob")
	world:run(0.5)
	assert(knowsOf(world, clients.Bob, "Fly"), "the effect didn't start")
	-- It leaves with the role, and with the player.
	assert(#Delivery.GetContainers(players.Bob) >= 2)
	succeed(world, players.Olivia, "setrole bob player")
	world:run(6)
	assert(not layer(world, clients.Bob, "Panel"))
	world:removePlayer(players.Bob)
	world:run(1)
	for _, container in Delivery.GetAll() do
		assert(container:IsDescendantOf(players.Olivia), `{container:GetFullName()} stayed`)
	end
	assert(#adviceOf(world) == 1)
end)

test("the owner has the command bar when Roblox doesn't bring anything in PlayerGui", function()
	for _, isStudio in { false, true } do
		local world = Harness.new({
			hidden = true,
			creatorId = OWNER,
			isStudio = isStudio,
			configure = function(config)
				config.AntiCheat.Client = false
			end,
		})
		world:bootServer()
		local player = world:addPlayer({ Name = "Olivia", UserId = OWNER })
		local countSent = loseAll(world, player)
		local client = world:bootClient(player)
		world:run(if isStudio then 12 else 33, 1 / 20)
		assert(layer(world, client, "Panel"), `it never came, Studio: {isStudio}`)
		client:tapKey(Enum.KeyCode.F4)
		world:run(1)
		assert(says(client, "Players"), "the panel is empty")
		assert(countSent() == 0, "what got lost is still there")
		local advice = adviceOf(world)
		assert(
			#advice == 1 and string.find(advice[1], "didn't bring it", 1, true),
			table.concat(advice, " / ")
		)
		succeed(world, player, "fly me")
		world:run(1)
		assert(knowsOf(world, client, "Fly"), "an effect has to get lost first")
		world:run(200, 1 / 10)
		assert(#adviceOf(world) == 1, "something is still told as missing")
	end
end)

test(
	"when no way works, the output and the player are told what to do, and the chat still has commands",
	function()
		local world = Harness.new({
			hidden = true,
			creatorId = OWNER,
			configure = function(config)
				config.AntiCheat.Client = false
			end,
		})
		world:bootServer()
		local player = world:addPlayer({ Name = "Olivia", UserId = OWNER })
		local client = world:bootClient(player)
		-- Of no container all has arrived, wherever it is.
		local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
		client:hook("GetAttribute", function(original, self, name)
			return if name == "Size" and Delivery.IsOwn(self) then math.huge else original(self, name)
		end)
		world:run(170, 1 / 10)
		world:chat(player, ";message me Still here")
		world:run(1)
		assert(says(client, "Still here"), "a command in the chat did nothing")
		world:run(200, 1 / 10)
		local told = 0
		for _, entry in world.traffic do
			local toast = entry.player == player.Name and entry.arguments[1] == "toast" and entry.arguments[2]
			told += if toast and string.find(toast.Text, "Config.Hidden = false", 1, true) then 1 else 0
		end
		assert(told == 1, `the owner is told {told} times`)
		assert(not layer(world, client, "Panel"))
		local advice = table.concat(adviceOf(world), "\n")
		assert(
			string.find(advice, "Commands in the chat still work", 1, true)
				or string.find(advice, "Commands in the chat work", 1, true),
			advice
		)
		assert(#adviceOf(world) <= 3, advice)
	end
)

test("a device on which staff's part fails to start is told to the owner", function()
	local world = Harness.new({
		hidden = true,
		creatorId = OWNER,
		configure = function(config)
			config.AntiCheat.Client = false
		end,
	})
	local broken = world:env().Instance.new("ModuleScript")
	broken.Name = "Staff"
	Instances.record(broken).source = {
		path = "Broken",
		text = "error('as if Roblox refused to run a copy')",
		relative = "Broken",
	}
	world.game.ServerScriptService.Keystone.Client.Staff:Destroy()
	broken.Parent = world.game.ServerScriptService.Keystone.Client
	world:bootServer()
	local player = world:addPlayer({ Name = "Olivia", UserId = OWNER })
	local client = world:bootClient(player)
	world:run(179, 1 / 10)
	assert(#adviceOf(world) == 0)
	world:run(3, 1 / 10)
	local advice = adviceOf(world)
	assert(
		#advice == 1 and string.find(advice[1], "haven't started for Olivia", 1, true),
		table.concat(advice, " / ")
	)
	assert(says(client, "haven't reached your device"), "she isn't told")
	assert(succeed(world, player, "fly me"))
end)

test("a device on which nothing starts is told to the owner, once and only for staff", function()
	for _, hidden in { true, false } do
		local world = Harness.new({
			hidden = hidden,
			creatorId = OWNER,
			configure = function(config)
				config.AntiCheat.Client = false
			end,
		})
		world:bootServer()
		local player = world:addPlayer({ Name = "Olivia", UserId = OWNER })
		world:addPlayer({ Name = "Bob", UserId = BOB })
		world:run(400, 1 / 10)
		local advice = adviceOf(world)
		-- Without hiding there is nothing to turn off.
		assert(#advice == (if hidden then 1 else 0), `{#advice} times, hidden: {hidden}`)
		assert(not hidden or string.find(advice[1], "haven't started for Olivia", 1, true), advice[1])
		world:chat(player, ";kick bob")
		world:run(1)
		assert(#world.kicks == 1, "a command in the chat did nothing")
	end
end)

test("it is also told for whoever may change the settings without having a role", function()
	local world = Harness.new({
		hidden = true,
		creatorId = OWNER,
		configure = function(config)
			config.AntiCheat.Client = false
			config.InGameSettings.Users = { BOB }
		end,
	})
	world:bootServer()
	world:addPlayer({ Name = "Bob", UserId = BOB })
	world:addPlayer({ Name = "Ann", UserId = ANN })
	world:run(400, 1 / 10)
	local advice = adviceOf(world)
	assert(#advice == 1 and string.find(advice[1], "haven't started for Bob", 1, true), `{#advice} times`)
end)

test("what ends an effect doesn't wait for modules, and what starts one isn't done after its end", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	succeed(world, players.Olivia, "fly bob")
	world:run(1)
	assert(knowsOf(world, clients.Bob, "Fly"))
	local release = holdBack(world, players.Bob)
	succeed(world, players.Olivia, "rain")
	succeed(world, players.Olivia, "disco")
	succeed(world, players.Olivia, "unfly bob")
	succeed(world, players.Olivia, "undisco")
	world:run(0.5)
	local EffectRunner = clients.Bob:require(Harness.tree(world).Client.EffectRunner)
	assert(not EffectRunner.IsRunning("Fly") and not knowsOf(world, clients.Bob, "Fly"), "Bob still flies")
	release(function()
		return 1
	end)
	world:run(1)
	assert(
		not EffectRunner.IsRunning("Fly") and not EffectRunner.IsRunning("Disco"),
		"something started after its end"
	)
	world:assertNoErrors()
end)

test("nobody can have containers sent again and again", function()
	local world, players = start({ "Olivia" })
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	local sent = {}
	for _ = 1, 12 do
		local names = request(world, players.Olivia, "hello", { Lost = "Panel1" }).Parts
		names = request(world, players.Olivia, "hello", { Lost = names[1] }).Parts
		sent[names[1]] = true
		world:run(3)
	end
	local count = 0
	for _ in sent do
		count += 1
	end
	assert(count == 5, `{count} different ones`)
	assert(#Delivery.GetContainers(players.Olivia) == 1)
	for _, odd in { 5, {}, "", string.rep("x", 9999), true } do
		world:run(2)
		assert(request(world, players.Olivia, "hello", { Lost = odd }).Ok)
	end
	-- One more time comes back after a while, and only the owner's output says that something is wrong here, once.
	local before = Delivery.GetContainers(players.Olivia)[1]
	world:run(300, 1 / 20)
	request(world, players.Olivia, "hello", { Lost = before.Name })
	assert(Delivery.GetContainers(players.Olivia)[1] ~= before, "nothing is ever sent again")
	assert(#world.errors <= 2 and #adviceOf(world) == #world.errors, `{#world.errors} errors`)
end)

test("nothing is lost when the experience removes containers from PlayerGui", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	for _, container in Delivery.GetAll() do
		container:Destroy()
	end
	world:run(0.1)
	assert(#Delivery.GetAll() == 0)
	world:run(1)
	clients.Olivia:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(says(clients.Olivia, "Players"), "the panel is empty")
	succeed(world, players.Olivia, "fly bob")
	succeed(world, players.Olivia, "track bob")
	world:run(1)
	succeed(world, players.Olivia, "respawn bob")
	world:run(1)
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------------- names

--- What says where it is from, of all that a client can see: "name" or "attribute" and the text.
local function findReadable(world, client)
	return client:run(function()
		local found = {}
		local function check(instance, where)
			-- A skinned mesh finds its bones by the names in its file, so those of a cape can't have others.
			local isCapeBone = instance:IsA("Bone") and string.find(instance.Name, "^KeystoneCape_") ~= nil
			if string.find(instance.Name, "Keystone", 1, true) and not isCapeBone then
				table.insert(found, `{where} has the name {instance.Name}`)
			end
			for attribute in instance:GetAttributes() do
				if string.find(attribute, "Keystone", 1, true) then
					table.insert(found, `{where} has the attribute {attribute}`)
				end
			end
		end
		for _, service in
			{
				"Workspace",
				"ReplicatedStorage",
				"Players",
				"Lighting",
				"SoundService",
				"StarterGui",
				"StarterPlayer",
				"Teams",
				"TextChatService",
			}
		do
			local root = world.game:GetService(service)
			check(root, service)
			for _, instance in root:GetDescendants() do
				check(instance, instance:GetFullName())
			end
		end
		return found
	end)
end

for part = 1, 4 do
	test(`no command leaves a name that says where it is from ({part} of 4)`, function()
		local world, players, clients = start({ "Olivia", "Bob", "Ann" }, {
			products = {
				[CommandLines.HAT] = { Name = "Fedora", AssetTypeId = Enum.AssetType.Hat.Value },
			},
		})
		local env = world:env()
		local team = env.Instance.new("Team")
		team.Name, team.AutoAssignable = "Blue", false
		team.Parent = world:service("Teams")
		local red = team:Clone()
		red.Name = "Red"
		red.Parent = world:service("Teams")
		local sword = env.Instance.new("Tool")
		sword.Name = "Sword"
		sword.Parent = world:service("ServerStorage")
		local Server = world.game.ServerScriptService.Keystone.Server
		local Filter = world:require(Server.Filter)

		local catalog = request(world, players.Olivia, "hello").Catalog
		local byName, undoOf = CommandLines.plan(catalog)
		assert(next(byName))
		local shown = {}
		local count = 0
		local function type(line)
			world:run(0.7)
			Filter.TakeBack(players.Olivia)
			return request(world, players.Olivia, "run", line)
		end
		for index, command in catalog.Commands do
			if index % 4 ~= part - 1 or CommandLines.AWAY[command.Name] or command.Name == "doctor" then
				continue
			end
			local before = CommandLines.before(command.Name)
			if before then
				for _, line in before do
					type(line)
				end
			end
			local line = CommandLines.write(command)
			local response = type(line)
			assert(response.Ok, `{line}: {response.Message}`)
			world:run(0.3)
			for name, client in clients do
				for _, text in findReadable(world, client) do
					if not shown[text] then
						shown[text] = true
						error(`after "{line}", for {name}: {text}`)
					end
				end
			end
			local undo = undoOf(command.Name)
			if undo then
				type(undo)
			end
			if CommandLines.AFTER[command.Name] then
				type(CommandLines.AFTER[command.Name])
			end
			-- Some have nothing to do here, which Commands.spec.luau looks after.
			count += if response.Results[1].Ok then 1 else 0
		end
		assert(count > 30, `only {count} commands worked`)
		world:assertNoErrors()
	end)
end

test("names differ between servers and are the same for both sides", function()
	local first, _, clients = start({ "Bob" })
	local second = start({ "Bob" }, { startTime = 1800000000 })
	assert(Harness.tree(first).Name ~= Harness.tree(second).Name, "the folder has the same name")
	assert(Harness.remotes(first).Request.Name ~= Harness.remotes(second).Request.Name)
	local Disguise = clients.Bob:require(Harness.tree(first).Shared.Disguise)
	assert(Disguise.Get("KeystoneTitle") == nameOf(first, "KeystoneTitle"))
	assert(Disguise.IsOwn(Disguise.Get("KeystoneTitle")) and not Disguise.IsOwn("Title"))
	first:assertNoErrors()
end)

test("different things have different names", function()
	local world = start({})
	local names = {}
	for _, readable in
		{ "Keystone", "Request", "Push", "Channel", "Relay", "KeystoneMark", "Keystone_Fly", "Keystone_Stun" }
	do
		local name = nameOf(world, readable)
		assert(not names[name], `{readable} and {names[name]} are both {name}`)
		names[name] = readable
	end
end)

test("whoever Config names for the settings gets the panel without a role, and nobody else does", function()
	local world, players, clients = start({ "Olivia", "Bob", "Ann" }, {
		configure = function(config)
			config.InGameSettings.Users = { BOB }
		end,
	})
	assert(layer(world, clients.Bob, "Panel"), "no panel for Bob")
	assert(not layer(world, clients.Ann, "Panel"), "a panel for Ann")
	local catalog = request(world, players.Bob, "hello").Catalog
	assert(catalog.CanConfigure and #catalog.Commands == 0 and next(catalog.Queries) == nil)
	world:assertNoErrors()
end)

test("with Hidden off everything is in ReplicatedStorage under its own name", function()
	local world, players, clients = start({ "Olivia", "Bob" }, { hidden = false })
	local tree = world.game.ReplicatedStorage.Keystone
	assert(
		tree.Request and tree.Push and tree.Client.Apps.Panel and tree.Features.Movement.Client.Effects.Fly
	)
	assert(#findReadable(world, clients.Bob) > 1, "nothing was found where there is something")
	assert(clients.Olivia:gui():FindFirstChild("KeystonePanel"))
	assert(not clients.Bob:gui():FindFirstChild("KeystonePanel"), "Bob has a panel")
	succeed(world, players.Olivia, "fly bob")
	world:run(0.5)
	assert(players.Bob:GetAttribute("Keystone_Fly") == true)
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	assert(#Delivery.GetContainers(players.Olivia) == 0 and #Delivery.GetContainers(players.Bob) == 0)
	world:assertNoErrors()
end)

test("Hidden has to be true or false", function()
	local world = start({ "Olivia" }, {
		configure = function(config)
			config.Hidden = "no"
		end,
	})
	local errors = world:clearErrors()
	assert(#errors == 1 and string.find(errors[1].message, "Config.Hidden", 1, true), "no warning")
end)

---------------------------------------------------------------------------------------------------- answers

test("players without a role can't find out who has one", function()
	local world, players = start({ "Olivia", "Hugo", "Bob", "Ann" })
	refuse(world, players.Bob, "role olivia", "You can only look up your own role.")
	assert(string.find(succeed(world, players.Bob, "role"), "Bob is Player"))
	assert(string.find(succeed(world, players.Hugo, "role olivia"), "Olivia is Owner"))
	assert(not run(world, players.Bob, "roles").Ok, "Bob got the list of roles")
	assert(run(world, players.Hugo, "roles").Ok, "Hugo didn't get it")
	refuse(world, players.Bob, "whois staff", 'No player here is called "staff".')
	refuse(world, players.Bob, "whois role:owner", 'No player here is called "role:owner".')
	refuse(world, players.Bob, "whois nonstaff", 'No player here is called "nonstaff".')
	local answer = request(world, players.Bob, "query", { Name = "people" })
	assert(not answer.Ok, "Bob may ask for everyone's role")
	assert(request(world, players.Hugo, "query", { Name = "people" }).Ok)
	world:assertNoErrors()
end)

--- The rows of the last list that a client was shown.
local function rowsOf(world, client)
	world:run(0.2)
	local windows = client:require(Harness.tree(world).Client.Stores.Windows)
	local rows = {}
	for _, row in windows.Listing:get().Rows do
		rows[row.Label] = row.Detail or ""
	end
	return rows
end

test("details about players and commands leave out what is for staff", function()
	local world, players, clients = start({ "Olivia", "Hugo", "Bob" })
	succeed(world, players.Bob, "whois olivia")
	assert(rowsOf(world, clients.Bob).Role == nil, "whois tells the role")
	succeed(world, players.Bob, "whois")
	assert(rowsOf(world, clients.Bob).Role == "Player")
	succeed(world, players.Hugo, "whois olivia")
	assert(rowsOf(world, clients.Hugo).Role == "Owner")
	succeed(world, players.Bob, "help ping")
	assert(rowsOf(world, clients.Bob).Permission == nil, "help tells the permission")
	succeed(world, players.Hugo, "help kick")
	assert(rowsOf(world, clients.Hugo).Permission == "moderation.kick")
	refuse(world, players.Bob, "help kick", 'There is no command "kick" you can use.')
	for _, line in { "help", "panel" } do
		succeed(world, players.Bob, line)
		local rows = rowsOf(world, clients.Bob)
		assert(rows[";ping"], `{line} has no list`)
		for label in rows do
			assert(not string.find(label, "kick", 1, true), `{line} lists {label}`)
		end
	end
	world:assertNoErrors()
end)

test("a player without a role who may do something doesn't learn why it fails", function()
	local world, players = start({ "Olivia", "Hugo", "Bob", "Ann" }, {
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "player" then
					table.insert(role.Permissions, "character.heal")
					table.insert(role.Permissions, "moderation.warnings")
				end
			end
		end,
	})
	refuse(world, players.Bob, "heal olivia", "You can't do that to Olivia.")
	-- The same whether nobody is there or only staff.
	refuse(world, players.Bob, "heal others,-ann", 'Nobody matches "others,-ann".')
	assert(not string.find(succeed(world, players.Bob, "heal all"), "Left out", 1, true))
	local result = run(world, players.Bob, "warnings olivia")
	assert(result.Ok or result.Message == "You can't do that to them.", result.Message)
	assert(string.find(run(world, players.Hugo, "kick olivia").Message, "Owner is not below", 1, true))
	world:assertNoErrors()
end)

test("a locked server doesn't say who may join", function()
	local world, players = start({ "Olivia" })
	succeed(world, players.Olivia, "lock moderator")
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	world:run(1)
	assert(bob.Parent == nil, "Bob got in")
	local told = false
	for _, entry in world.kicks or {} do
		told = told or string.find(entry.message or "", "Moderator", 1, true) ~= nil
	end
	assert(not told)
end)

test("announcements are from the staff, unless they are to be signed", function()
	for _, signed in { false, true } do
		local world, players, clients = start({ "Olivia", "Bob" }, {
			configure = function(config)
				config.Interface.SignAnnouncements = signed
			end,
		})
		succeed(world, players.Olivia, "announce Hello there")
		world:run(1)
		assert(says(clients.Bob, "Olivia") == signed, `signed: {signed}`)
		takeBack(world, players.Olivia)
		succeed(world, players.Olivia, "poll Shall we?")
		world:run(1)
		local poll = clients.Bob:require(Harness.tree(world).Features.Polls.Client.Stores.Poll).Current:get()
		assert(poll.From == if signed then "Olivia" else "Staff", poll.From)
		world:assertNoErrors()
	end
end)

test("everything that isn't for a player gets the same answer", function()
	local world, players = start({ "Olivia", "Hugo", "Bob" })
	for _, name in { "Bob", "Hugo" } do
		for _, kind in { "nosuchthing", "dex", "code", "", 5, {} } do
			world:run(1)
			local answer = request(world, players[name], kind, "children", 1)
			assert(not answer.Ok and answer.Message == "Not available.", `{name}, {kind}: {answer.Message}`)
		end
	end
	-- However many they send, they can't tell known kinds from others by when it stops.
	local stopped = false
	for _ = 1, 400 do
		local answer = request(world, players.Bob, "nosuchthing")
		stopped = stopped or string.find(answer.Message, "too fast", 1, true) ~= nil
	end
	assert(stopped, "requests of unknown kinds aren't limited")
	world:clearErrors()
end)

test("a device's output says nothing about Keystone, except in Studio", function()
	for _, isStudio in { false, true } do
		local world, players, clients = start({ "Olivia", "Bob" }, { isStudio = isStudio })
		local before = #world.output
		local remotes = Harness.remotes(world)
		world:env().task.spawn(function()
			remotes.Push:FireClient(players.Bob, "effect", { Name = "Nonsense", Enabled = true, Params = {} })
		end)
		world:run(1)
		local warned = false
		for index = before + 1, #world.output do
			warned = warned or string.find(tostring(world.output[index].message), "Keystone", 1, true) ~= nil
		end
		assert(warned == isStudio, `in Studio: {isStudio}`)
		assert(clients.Bob)
	end
end)

test("nothing on a device writes to the output but the one module that knows when it may", function()
	local world = start({ "Olivia" })
	local count = 0
	local keystone = world.game.ServerScriptService.Keystone
	local roots = { keystone.Client, keystone.Shared, keystone.Themes }
	for _, feature in keystone.Features:GetChildren() do
		table.insert(roots, feature:FindFirstChild("Client"))
		table.insert(roots, feature:FindFirstChild("Shared"))
	end
	for _, root in roots do
		for _, module in root:GetDescendants() do
			local source = Instances.record(module).source
			if source and module.Name ~= "Warn" then
				count += 1
				for line in string.gmatch(source.text, "[^\n]+") do
					local code = string.gsub(line, "%-%-.*", "")
					for _, write in { "warn", "print" } do
						assert(
							not string.find(` {code}`, `[^%w_.:\`]{write}%(`),
							`{module:GetFullName()} writes to the output: {line}`
						)
					end
				end
			end
		end
	end
	assert(count > 50, `only {count} modules`)
end)

---------------------------------------------------------------------------------------------------- the rest

test("the owner alone in Studio has everything and no warnings", function()
	local world = Harness.new({ hidden = true, isStudio = true })
	world:bootServer()
	local player = world:addPlayer({ Name = "Olivia", UserId = 77 })
	local client = world:bootClient(player)
	world:run(2)
	assert(layer(world, client, "Launcher"), "there is no launcher")
	client:tapKey(Enum.KeyCode.F4)
	world:run(1)
	assert(says(client, "Players"), "the panel is empty")
	succeed(world, player, "fly me")
	succeed(world, player, "god me")
	world:run(180)
	assert(player.Parent, "the owner was kicked")
	world:assertNoErrors()
	assert(#world.output == 0, `it printed {#world.output} lines`)
end)

test("in Studio the output says when nothing is saved, once and not as a warning", function()
	for _, options in { { studioApiAccess = false }, { gameId = 0 }, {}, { isStudio = false, gameId = 0 } } do
		local settings = table.clone(options)
		settings.isStudio = options.isStudio ~= false
		settings.hidden = true
		local world = Harness.new(settings)
		world:bootServer()
		world:addPlayer({ Name = "Olivia", UserId = 77 })
		world:run(2)
		local isSaved = world:require(world.game.ServerScriptService.Keystone.Server.Store).IsPersistent()
		local lines = 0
		for _, entry in world.output do
			lines += if string.find(tostring(entry.message), "Nothing is saved", 1, true) then 1 else 0
		end
		local wanted = if settings.isStudio and not isSaved then 1 else 0
		assert(lines == wanted, `there are {lines} lines about it, not {wanted}`)
		assert(isSaved == (next(options) == nil), "it isn't known whether something is saved")
		world:assertNoErrors()
	end
end)

test("Dex opens and works, and can't get at what players were sent", function()
	local world, players, clients = start({ "Olivia", "Bob" })
	succeed(world, players.Olivia, "dex")
	world:run(3)
	world:assertNoErrors()
	local window
	for _, child in clients.Olivia:gui():GetChildren() do
		window = window or string.find(child.Name, "^Dex_") and child
	end
	assert(window, "Dex didn't open")
	local remotes = Harness.remotes(world)
	assert(window:GetAttribute("Home") == remotes.Folder.Name)
	assert(window:GetAttribute("Request") == remotes.Request.Name)
	local part = world:env().Instance.new("Part")
	part.Name = "Crate"
	part.Parent = world.game.Workspace
	local answer = request(world, players.Olivia, "dex", "SetProperty", part, "Name", "Box")
	assert(
		answer and part.Name == "Box" or answer.Ok == false and answer.Message ~= "Not available.",
		"no answer"
	)

	local Guard = world:require(world.game.ServerScriptService.Keystone.Server.Dex.Guard)
	local Delivery = world:require(world.game.ServerScriptService.Keystone.Server.Delivery)
	local container = Delivery.GetContainers(players.Olivia)[1]
	assert(Delivery.IsOwn(container) and not Delivery.IsOwn(part))
	for _, name in { "Change", "Copy", "Remove" } do
		local ok, problem =
			pcall(Guard[name], if name == "Copy" then container else players.Olivia, container)
		local refusal = not ok and Guard.GetRefusal(problem)
		assert(refusal and string.find(refusal, "part of Keystone", 1, true), `{name}: {refusal}`)
	end
	-- Someone's whole PlayerGui can go, as long as no other part of Keystone is in there.
	succeed(world, players.Olivia, "fly bob")
	Guard.Remove(players.Olivia, clients.Bob:gui())
end)

test("code runs on the server and on a device, and Dex has its editor", function()
	local world, players, clients = start({ "Olivia", "Bob" }, {
		configure = function(config)
			config.CodeExecution.Enabled = true
		end,
	})
	assert(string.find(succeed(world, players.Olivia, "run 20 + 22"), "42", 1, true), "it didn't run")
	succeed(world, players.Olivia, "runclient me print(20 + 23) return 44")
	world:run(2)
	local answer = request(world, players.Olivia, "query", { Name = "code", Params = {} })
	assert(answer.Ok, answer.Message)
	local id = answer.Data.Runs[1].Id
	local run = request(world, players.Olivia, "query", { Name = "coderun", Params = { Id = id } }).Data
	local text = ""
	for _, line in run.Run and run.Run.Lines or run.Lines do
		text ..= `{line.Text or line[1]}\n`
	end
	assert(
		string.find(text, "43", 1, true) and string.find(text, "44", 1, true),
		`the device answered "{text}"`
	)

	succeed(world, players.Olivia, "dex")
	world:run(3)
	local editor = clients.Olivia:gui():FindFirstChild("CodeExecution", true)
	assert(editor, "Dex has no editor for code")
	assert(editor.Shared.CodeEditor and editor.Shared.Luau.Assist, "it misses its modules")
	assert(not seen(world, clients.Bob)["Shared/CodeEditor"], "Bob was sent the editor")
	world:assertNoErrors()
end)

test("everyone gets capes that move, also without a role", function()
	local world, players, clients = start({ "Olivia", "Bob" }, {
		editableApis = true,
		resetsPoses = true,
	})
	world:run(2)
	succeed(world, players.Olivia, "cape bob")
	world:run(2)
	local bones = 0
	for _, name in { "Olivia", "Bob" } do
		bones = 0
		clients[name]:run(function()
			for _, instance in world.game.Workspace:GetDescendants() do
				bones += if instance:IsA("Bone") then 1 else 0
			end
		end)
		assert(bones > 5, `{name} sees {bones} bones`)
	end
	world:assertNoErrors()
end)

test("a module that is missing from the list is reported, and Keystone starts without it", function()
	local world = Harness.new({ hidden = true, creatorId = OWNER })
	local module = world:env().Instance.new("ModuleScript")
	module.Name = "Forgotten"
	module.Parent = world.game.ServerScriptService.Keystone.Client.Stores
	world:bootServer()
	local client = world:bootClient(world:addPlayer({ Name = "Olivia", UserId = OWNER }))
	world:run(1)
	local errors = world:clearErrors()
	assert(#errors == 1 and string.find(errors[1].message, "Client/Stores/Forgotten", 1, true), "no warning")
	assert(layer(world, client, "Panel"), "it didn't start")
end)

test("a theme that the owner added is there for everyone, and isn't reported", function()
	local world = Harness.new({ hidden = true, creatorId = OWNER })
	local themes = world.game.ServerScriptService.Keystone.Themes
	local mine = themes.Graphite:Clone()
	mine.Name = "Mine"
	local inner = world:env().Instance.new("ModuleScript")
	inner.Name = "Colors"
	Instances.record(inner).source = { path = "Colors", text = "return {}", relative = "Colors" }
	inner.Parent = mine
	mine.Parent = themes
	world:bootServer()
	local client = world:bootClient(world:addPlayer({ Name = "Olivia", UserId = OWNER }))
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	world:bootClient(bob)
	world:run(1)
	assert(seen(world, client)["Themes/Mine/Colors"], "it isn't there")
	succeed(world, bob, "theme mine")
	world:run(1)
	world:assertNoErrors()
end)

test("the interface comes back when a script of the game empties PlayerGui", function()
	for _, hidden in { true, false } do
		local world, players, clients = start({ "Olivia", "Bob" }, { hidden = hidden })
		local client = clients.Olivia
		client:tapKey(Enum.KeyCode.F4)
		world:run(1)
		assert(says(client, "Players"))
		local function empty()
			client:run(function()
				players.Olivia:FindFirstChildOfClass("PlayerGui"):ClearAllChildren()
			end)
		end
		for _ = 1, 3 do
			empty()
			world:run(3)
			for _, name in { "Toasts", "Listing", "Panel", "CommandBar", "Launcher", "Confirm" } do
				assert(layer(world, client, name), `{name} is gone`)
			end
		end
		assert(says(client, "Players"), "the panel that was open is closed")
		succeed(world, players.Olivia, "message me Hello again")
		world:run(1)
		assert(says(client, "Hello again"), "messages don't show")
		client:tapKey(Enum.KeyCode.F4)
		world:run(1)
		client:tapKey(Enum.KeyCode.F4)
		world:run(1)
		assert(says(client, "Players"), "the key does nothing")
		-- Without a role as well, and it is still only there once after that.
		succeed(world, players.Olivia, "setrole bob helper")
		succeed(world, players.Olivia, "setrole bob player")
		world:run(1)
		clients.Bob:run(function()
			players.Bob:FindFirstChildOfClass("PlayerGui"):ClearAllChildren()
		end)
		world:run(1)
		assert(layer(world, clients.Bob, "Toasts") and not layer(world, clients.Bob, "Panel"))
		world:assertNoErrors()
		-- All the time: it is made less and less often.
		local made = 0
		players.Bob:FindFirstChildOfClass("PlayerGui").ChildAdded:Connect(function()
			made += 1
		end)
		for _ = 1, 60 do
			clients.Bob:run(function()
				players.Bob:FindFirstChildOfClass("PlayerGui"):ClearAllChildren()
			end)
			world:run(0.5, 1 / 20)
		end
		assert(made > 0 and made <= 8 * 5, `{made} layers in 30 seconds`)
	end
end)

test("a second Keystone notices the first one, whatever that is called", function()
	local world = start({ "Olivia" })
	local copy = world.game.ServerScriptService.Keystone:Clone()
	copy.Name = "Second"
	copy.Parent = world.game.ServerScriptService
	world:run(1)
	local errors = world:clearErrors()
	assert(#errors >= 1 and string.find(errors[1].message, "installed twice", 1, true), "nobody noticed")
	Harness.tree(world)
end)

test("it doesn't start in Workspace, where players could read Config, and says where it belongs", function()
	local world = Harness.new({ hidden = true, configure = configure })
	world.root.proxy.Parent = world.game.Workspace
	world:bootServer()
	world:run(1)
	local errors = world:clearErrors()
	assert(#errors == 1, `there are {#errors} errors`)
	assert(string.find(errors[1].message, "into ServerScriptService", 1, true), errors[1].message)
	local made = world.game.ReplicatedStorage:GetChildren()
	assert(#made == 0, `it made {#made} things for players`)
end)

test("a script can be replaced with a channel of its own, and taken away", function()
	local world, players = start({ "Bob" })
	local keystone = world.game.ServerScriptService.Keystone
	local Delivery = world:require(keystone.Server.Delivery)
	local channel = Delivery.Replace(players.Bob, 1)
	local gui = channel.Parent
	assert(channel:IsA("RemoteEvent") and gui.Parent == players.Bob:FindFirstChildOfClass("PlayerGui"))
	assert(gui:GetAttribute("Size") == #gui:GetDescendants() and not gui.ResetOnSpawn)
	for _, instance in gui:GetDescendants() do
		assert(instance.Name ~= "Link" and instance.Name ~= "Channel", `it is called {instance.Name}`)
	end
	local again = Delivery.Replace(players.Bob, 1)
	assert(again ~= channel and gui.Parent == nil, "the last one stayed")
	assert(#Delivery.GetContainers(players.Bob) == 1 and Delivery.IsOwn(again))
	Delivery.Withdraw(players.Bob, 1)
	Delivery.Withdraw(players.Bob, 2)
	assert(again.Parent == nil or not again:IsDescendantOf(world.game))
	assert(#Delivery.GetContainers(players.Bob) == 0)
	Delivery.Replace(players.Bob, 3)
	world:removePlayer(players.Bob)
	world:run(1)
	assert(#Delivery.GetAll() == 0, "something of a player who left is still there")
	world:assertNoErrors()
end)

test("the list of modules and what they need is up to date and leads everywhere", function()
	local world = Harness.new({ hidden = true })
	world:bootServer()
	local keystone = world.game.ServerScriptService.Keystone
	local Parts = world:require(keystone.Server.Parts)
	local count = 0
	local function look(side, path)
		local effects = side and side:FindFirstChild("Effects")
		for _, effect in effects and effects:GetChildren() or {} do
			if effect:IsA("ModuleScript") then
				count += 1
				assert(Parts[`{path}/Effects/{effect.Name}`], `{effect.Name} is missing`)
			end
		end
	end
	look(keystone.Client, "Client")
	for _, feature in keystone.Features:GetChildren() do
		look(feature:FindFirstChild("Client"), `Features/{feature.Name}/Client`)
	end
	assert(count > 30, `only {count} effects were found`)
	world:assertNoErrors()
end)

Harness.finish()
