--[[
	Teleporting, world, tool, server and general commands, run through the real server the way
	a client does: every line goes through the Request remote.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Sandbox = require("./Harness/Sandbox")

local CFrame, Color3, Vector3 = Harness.types.CFrame, Harness.types.Color3, Harness.types.Vector3
local test = Harness.test

local ADMIN, MOD, OTHER_MOD = 10, 20, 21

--- A server with one role per user ID above. User 1 owns the experience.
local function start(options)
	options = options or {}
	local configure = options.configure
	options.configure = function(config)
		for _, role in config.Roles do
			if role.Id == "admin" then
				role.Members.Users = { ADMIN }
			elseif role.Id == "moderator" then
				role.Members.Users = { MOD, OTHER_MOD }
			end
		end
		-- Tests send many commands in no time.
		config.Limits.CommandBurst = 1000
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	local game = world.game
	if options.setup then
		options.setup(world, game)
	end
	world:bootServer()
	-- In Studio the server first finds out whether it may use DataStores.
	world:run(0.5)
	return world, game
end

local function create(world, className, properties)
	local instance = Instances.new(world, className).proxy
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent
	return instance
end

--- A floor whose top is at height 0.
local function addFloor(world, game)
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(400, 2, 400),
		Position = Vector3.new(0, -1, 0),
		Parent = game.Workspace,
	})
end

--- Sends a line as a player. Returns whether all of it worked, and the last message.
local function run(world, player, text)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

local function succeed(world, player, text, expected)
	local ok, message = run(world, player, text)
	assert(ok, `"{text}" failed: {message}`)
	if expected then
		assert(message == expected, `"{text}" answered "{message}", not "{expected}"`)
	end
	return message
end

local function refuse(world, player, text, fragment)
	local ok, message = run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(
		string.find(message, fragment, 1, true),
		`"{text}" was refused with "{message}", which lacks "{fragment}"`
	)
end

--- What the server pushed to a player of one kind, oldest first.
local function pushed(world, player, kind)
	world:run(0.1)
	local payloads = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == kind then
			table.insert(payloads, entry.arguments[2])
		end
	end
	return payloads
end

local function rowsOf(listing)
	local rows = {}
	for _, row in listing.Rows do
		rows[row.Label] = row.Detail or true
	end
	return rows
end

local function root(player)
	return player.Character.HumanoidRootPart
end

local function put(player, x, y, z)
	player.Character:PivotTo(CFrame.new(x, y, z))
end

local function near(a, b, tolerance)
	return (a - b).Magnitude <= (tolerance or 0.1)
end

------------------------------------------------------------------------------------------ teleporting

test("goto and bring put people next to each other, facing each other", function()
	local world, game = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	put(mod, 0, 3, 0)
	put(bob, 100, 3, 50)

	succeed(world, mod, "goto bob", "You are now with Bob.")
	local distance = (root(mod).Position - root(bob).Position).Magnitude
	assert(distance > 2 and distance < 6, `stands {distance} studs away`)
	local towards = (root(bob).Position - root(mod).Position).Unit
	assert(root(mod).CFrame.LookVector:Dot(towards) > 0.99, "does not face the player")

	put(mod, 0, 3, 0)
	succeed(world, mod, "bring bob", "Brought Bob.")
	assert((root(mod).Position - root(bob).Position).Magnitude < 6)
	world:assertNoErrors()
	assert(game)
end)

test("a group fans out without overlapping, away from walls and drops", function()
	local world, game = start({
		setup = function(world, game)
			-- A ledge 40 studs wide with a wall right in front of where the moderator will look.
			create(world, "Part", {
				Anchored = true,
				Size = Vector3.new(40, 2, 40),
				Position = Vector3.new(0, 99, 0),
				Parent = game.Workspace,
			})
			create(world, "Part", {
				Name = "Wall",
				Anchored = true,
				Size = Vector3.new(40, 20, 1),
				Position = Vector3.new(0, 110, -3),
				Parent = game.Workspace,
			})
			addFloor(world, game)
		end,
	})
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local others = {}
	for index = 1, 12 do
		others[index] = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	put(mod, 0, 103, 0)
	succeed(world, mod, "bring others", "Brought 12 players.")

	table.insert(others, mod)
	for index, player in others do
		local position = root(player).Position
		assert(position.Z > -2.5, `{player.Name} is past the wall`)
		assert(math.abs(position.X) <= 20 and position.Z <= 20, `{player.Name} is over the edge`)
		for other = index + 1, #others do
			assert(not near(position, root(others[other]).Position, 3), "two players overlap")
		end
	end
	world:assertNoErrors()
	assert(game)
end)

test("nobody moves people above them, but anyone may be visited", function()
	local world = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local peer = world:addPlayer({ Name = "Peer", UserId = OTHER_MOD })
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	put(admin, 50, 3, 0)

	refuse(world, mod, "bring boss", "not below your role")
	refuse(world, mod, "bring peer", "not below your role")
	refuse(world, mod, "send boss bob", "not below your role")
	assert(near(root(admin).Position, Vector3.new(50, 3, 0)))
	succeed(world, mod, "bring all", "Brought Bob. Left out 2 with your role or higher.")
	succeed(world, mod, "goto boss")
	succeed(world, mod, "send bob boss", "Sent Bob to Boss.")
	refuse(world, bob, "goto boss", "There is no command")
	refuse(world, bob, "bring mod", "There is no command")
	refuse(world, mod, "bring me", "Choose someone else")
	refuse(world, mod, "goto me", "Choose someone else")
	world:assertNoErrors()
	assert(peer)
end)

test("return goes back one teleport at a time", function()
	local world = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	put(mod, 10, 3, 10)
	refuse(world, mod, "return", "no earlier position")
	succeed(world, mod, "position 50 3 0", "You are now at 50 3 0.")
	succeed(world, mod, "position 90 3 0")
	succeed(world, mod, "return", "Returned Mod.")
	assert(near(root(mod).Position, Vector3.new(50, 3, 0)))
	succeed(world, mod, "back")
	assert(near(root(mod).Position, Vector3.new(10, 3, 10)))
	refuse(world, mod, "return", "no earlier position")
	world:assertNoErrors()
end)

test("coordinates: position, offset and coords", function()
	local world, game = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	succeed(world, mod, "pos 12.5 8 -3")
	succeed(world, mod, "coords", "You are at 12.5 8 -3.")
	root(mod).Parent:PivotTo(CFrame.lookAlong(Vector3.new(0, 5, 0), Vector3.xAxis))
	succeed(world, mod, "offset 0 2 10", "You are now at 10 7 0.")
	refuse(world, mod, `position 0 {game.Workspace.FallenPartsDestroyHeight - 1} 0`, "falling characters die")
	refuse(world, mod, "position 1e9 0 0", "needs a number")
	refuse(world, mod, "position nan 0 0", "needs a number")
	refuse(world, mod, "position 999999 0 0", "can't be higher")
	world:assertNoErrors()
end)

test("missing characters are reported", function()
	local world = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30, spawn = false })
	local ann = world:addPlayer({ Name = "Ann", UserId = 31 })
	refuse(world, mod, "bring bob", "Bob doesn't have a living character right now.")
	refuse(world, mod, "goto bob", "Bob doesn't have a living character right now.")
	succeed(world, mod, "bring bob,ann", "Brought Ann. Bob doesn't have a living character right now.")
	ann.Character.Humanoid.Health = 0
	refuse(world, mod, "bring ann", "living character")
	world:assertNoErrors()
	assert(bob)
end)

test("destinations are streamed in first", function()
	local world, game = start({
		setup = function(world, game)
			addFloor(world, game)
			Instances.record(game.Workspace).props.StreamingEnabled = true
		end,
	})
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	put(mod, 0, 3, 0)
	succeed(world, mod, "position 180 3 180", "You are now at 180 3 180.")
	assert(near(root(mod).Position, Vector3.new(180, 3, 180)))
	world:assertNoErrors()
	assert(game)
end)

test("warps are saved, shared between servers and protected", function()
	local datastores, bus = {}, {}
	local function configure(config)
		config.Warps = { Lobby = Vector3.new(0, 10, 0), Lounge = Vector3.new(5, 10, 0) }
	end
	local shared = { datastores = datastores, bus = bus, configure = configure, setup = addFloor }
	local world = start(table.clone(shared))
	local other = start(table.clone(shared))
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local far = other:addPlayer({ Name = "Peer", UserId = OTHER_MOD })
	other:run(1)

	root(mod).Parent:PivotTo(CFrame.lookAlong(Vector3.new(40, 3, 7), Vector3.xAxis))
	succeed(world, mod, 'setwarp "Shop door"', "Saved this spot as Shop door.")
	refuse(world, mod, "setwarp lobby", "Config.luau")
	refuse(world, mod, "setwarp Another", "one text for others a minute")
	world:run(61)
	refuse(world, mod, "setwarp badword", "text filter")
	refuse(world, mod, 'setwarp "  "', "Give the warp a name")
	refuse(world, mod, `setwarp {string.rep("a", 31)}`, "at most 30")
	world.failing["TextService"] = true
	refuse(world, mod, "setwarp fine", "could not be checked")
	world.failing["TextService"] = nil

	refuse(world, mod, "warp lo", "could be Lobby or Lounge")
	refuse(world, mod, "warp moon", "no warp called")
	succeed(world, mod, "warp shop bob", "Took Bob to Shop door.")
	assert(near(root(bob).Position, Vector3.new(40, 3, 7)))
	assert(root(bob).CFrame.LookVector:Dot(Vector3.xAxis) > 0.99, "the heading was lost")

	-- The other server hears about it.
	other:run(2)
	succeed(other, far, "warp shop", "Took Peer to Shop door.")

	succeed(world, mod, "warps")
	local listing = pushed(world, mod, "listing")[1]
	assert(rowsOf(listing).Lobby == "0 10 0" and rowsOf(listing)["Shop door"] == "40 3 7")

	refuse(world, mod, "removewarp lobby", "only be removed there")
	succeed(world, mod, "removewarp shop", "Deleted the warp Shop door.")
	refuse(world, mod, "warp shop", "no warp called")

	world.failDataStores = true
	refuse(world, mod, "setwarp later", "could not be saved")
	assert(#world:clearErrors() > 0, "a failed save is worth a warning")
	other:assertNoErrors()
end)

test("a warp reaches another server although the message about it got lost", function()
	local datastores, bus = {}, {}
	local world = start({ datastores = datastores, bus = bus, setup = addFloor })
	local other = start({ datastores = datastores, bus = bus, setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local far = other:addPlayer({ Name = "Peer", UserId = OTHER_MOD })
	world:run(1)
	other:run(1)
	other.loseMessages = true
	succeed(world, mod, "setwarp Shop")
	other:run(5)
	refuse(other, far, "warp shop", "no warp called")
	other:run(400, 1)
	succeed(other, far, "warp shop", "Took Peer to Shop.")
	succeed(world, mod, "removewarp shop")
	other:run(400, 1)
	refuse(other, far, "warp shop", "no warp called")
	world:assertNoErrors()
	other:assertNoErrors()
end)

test("everyone who may warp gets the names for autocomplete", function()
	local world, game = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local request = game.ReplicatedStorage.Keystone.Request
	assert(world:invokeRemote(mod, request, "hello").Ok)
	succeed(world, mod, "setwarp Arena")
	local catalogs = pushed(world, mod, "catalog")
	assert(table.find(catalogs[#catalogs].Lists.warp, "Arena"), "the new warp was not sent")
	world:assertNoErrors()
end)

test("spawnpoint survives respawns until it is removed", function()
	local world = start({ setup = addFloor })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	put(bob, 77, 3, 5)
	succeed(world, mod, "spawnpoint bob", "Bob will respawn here.")
	world:await(function()
		bob:LoadCharacterAsync()
	end)
	world:run(1)
	assert(near(root(bob).Position, Vector3.new(77, 3, 5), 1), "did not respawn at the spot")
	succeed(world, mod, "unspawnpoint bob")
	world:await(function()
		bob:LoadCharacterAsync()
	end)
	world:run(1)
	assert(not near(root(bob).Position, Vector3.new(77, 3, 5), 5))
	refuse(world, mod, "unspawnpoint bob", "no spawn point")
	world:assertNoErrors()
end)

test("place keeps groups together only within the experience", function()
	local world = start({
		setup = addFloor,
		places = { { Name = "Start", PlaceId = 2000001 }, { Name = "Arena", PlaceId = 555 } },
		products = {
			[555] = { Name = "Arena", AssetTypeId = 9 },
			[777] = { Name = "Elsewhere", AssetTypeId = 9 },
			[888] = { Name = "A hat", AssetTypeId = 8 },
		},
	})
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	world:addPlayer({ Name = "Bob", UserId = 30 })
	world:addPlayer({ Name = "Ann", UserId = 31 })

	refuse(world, mod, "place bob 888", "888 is not a place")
	refuse(world, mod, "place bob 0", "can't be lower")
	world.failTeleports = true
	succeed(world, mod, "place bob 555")
	local toasts = pushed(world, mod, "toast")
	assert(toasts[1].Kind == "error" and string.find(toasts[1].Text, "^Bob could not be teleported"))
	world.failTeleports = false
	table.clear(world.teleports)

	succeed(world, mod, "place bob,ann 777", "Sending Bob and Ann to Elsewhere.")
	assert(#world.teleports == 2, "other experiences take one player at a time")
	table.clear(world.teleports)
	world:run(2)
	world:addPlayer({ Name = "Cat", UserId = 32 })
	world:addPlayer({ Name = "Dan", UserId = 33 })
	world:run(1)
	succeed(world, mod, "place cat,dan 555", "Sending Cat and Dan to Arena.")
	assert(#world.teleports == 1 and #world.teleports[1].players == 2)
	world:run(2)

	world.failing["TeleportService.TeleportAsync"] = true
	refuse(world, mod, "place me 555", "refused the teleport")
	world:clearErrors()
end)

test("places can't be tested in Studio, and the reply says so", function()
	local world = start({ isStudio = true, setup = addFloor })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	refuse(world, bob, "place me 555", "does not work in Studio")
	refuse(world, bob, "rejoin", "does not work in Studio")
end)

------------------------------------------------------------------------------------------------ world

test("lighting changes can all be undone", function()
	local world, game = start({
		setup = function(world, game)
			create(world, "Atmosphere", { Parent = game.Lighting })
			game.Lighting.ClockTime = 9
			game.Lighting.Brightness = 3
		end,
	})
	local lighting = game.Lighting
	local fogEnd, ambient, gravity = lighting.FogEnd, lighting.Ambient, game.Workspace.Gravity
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	refuse(world, admin, "restorelighting", "have not been changed")

	succeed(world, admin, "time 14:30", "It is now 14:30.")
	assert(math.abs(lighting.ClockTime - 14.5) < 0.001)
	succeed(world, admin, "time 24", "It is now 00:00.")
	succeed(world, admin, "time 6.5", "It is now 06:30.")
	for _, wrong in { "25", "12:75", "noon", "-3", "1e1" } do
		refuse(world, admin, `time {wrong}`, "is not a time")
	end
	succeed(world, admin, "night")
	assert(lighting.ClockTime == 0)
	succeed(world, admin, "day")
	assert(lighting.ClockTime == 14)
	succeed(world, admin, "brightness 5", "Set the brightness to 5.")
	refuse(world, admin, "brightness 99", "can't be higher than 10")
	succeed(world, admin, "ambient #336699", "Set the ambient light to #336699.")
	assert(lighting.Ambient == Color3.fromHex("#336699") and lighting.OutdoorAmbient == lighting.Ambient)
	succeed(world, admin, "fog 60")
	assert(lighting.FogEnd == 60 and not lighting:FindFirstChildOfClass("Atmosphere"))
	succeed(world, admin, "nofog")
	assert(lighting.FogEnd > 100000)
	succeed(world, admin, "gravity 50", "Set gravity to 50.")
	assert(game.Workspace.Gravity == 50)
	succeed(world, admin, "gravity")
	assert(math.abs(game.Workspace.Gravity - gravity) < 0.01)
	refuse(world, admin, "gravity", "already normal")
	succeed(world, admin, "gravity 20")

	succeed(world, admin, "restorelighting")
	assert(lighting.ClockTime == 9 and lighting.Brightness == 3)
	assert(lighting.FogEnd == fogEnd and lighting.Ambient == ambient)
	assert(lighting:FindFirstChildOfClass("Atmosphere"), "the atmosphere is gone")
	assert(math.abs(game.Workspace.Gravity - gravity) < 0.01)
	refuse(world, admin, "restorelighting", "have not been changed")
	world:assertNoErrors()
end)

test("an atmosphere that the experience destroys meanwhile doesn't keep the others away", function()
	local day, night
	local world, game = start({
		setup = function(world, game)
			day = create(world, "Atmosphere", { Name = "Day", Parent = game.Lighting })
			night = create(world, "Atmosphere", { Name = "Night", Parent = game.Lighting })
		end,
	})
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	succeed(world, admin, "nofog")
	assert(not game.Lighting:FindFirstChildOfClass("Atmosphere"), "there still is haze")
	day:Destroy()
	succeed(world, admin, "restorelighting")
	assert(night.Parent == game.Lighting, "the other atmosphere stays away")
	refuse(world, admin, "restorelighting", "have not been changed")
	world:assertNoErrors()
end)

test("an atmosphere that the experience replaces meanwhile doesn't come back beside the new one", function()
	local day
	local world, game = start({
		setup = function(world, game)
			day = create(world, "Atmosphere", { Name = "Day", Parent = game.Lighting })
		end,
	})
	local lighting, storage = game.Lighting, game.ServerStorage
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local function names()
		local list = {}
		for _, child in lighting:GetChildren() do
			if child:IsA("Atmosphere") then
				table.insert(list, child.Name)
			end
		end
		return table.concat(list, ", ")
	end
	-- A new map brings its own.
	succeed(world, admin, "nofog")
	local night = create(world, "Atmosphere", { Name = "Night", Parent = lighting })
	succeed(world, admin, "restorelighting")
	assert(names() == "Night", `after a new one: {names()}`)

	-- The same, when staff take that one away as well.
	succeed(world, admin, "nofog")
	local dawn = create(world, "Atmosphere", { Name = "Dawn", Parent = lighting })
	succeed(world, admin, "fog 100")
	assert(names() == "", `with fog: {names()}`)
	succeed(world, admin, "restorelighting")
	assert(names() == "Dawn", `after fog: {names()}`)

	-- It puts the one that it still knows somewhere else.
	succeed(world, admin, "nofog")
	dawn.Parent = storage
	succeed(world, admin, "restorelighting")
	assert(names() == "" and dawn.Parent == storage, `after putting it away: {names()}`)
	assert(day.Parent == nil and night.Parent == nil)
	world:assertNoErrors()
end)

test("what the experience sets meanwhile stays, but the time goes back whatever a day cycle did", function()
	local world, game = start()
	local lighting, workspace = game.Lighting, game.Workspace
	lighting.ClockTime = 9
	lighting.Brightness = 3
	local ambient, usual = lighting.Ambient, workspace.Gravity
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	succeed(world, admin, "gravity 50 && gravity 60")
	workspace.Gravity = 100
	succeed(world, admin, "gravity", "Gravity is back to 100.")
	refuse(world, admin, "gravity", "already normal")
	-- What it set in between is what a later one goes back to.
	succeed(world, admin, "gravity 50")
	workspace.Gravity = 120
	succeed(world, admin, "gravity 60")
	succeed(world, admin, "gravity", "Gravity is back to 120.")
	workspace.Gravity = usual

	succeed(world, admin, "night && brightness 5.3 && ambient #336699 && fog 60")
	lighting.ClockTime += 0.5
	lighting.Brightness = 1
	lighting.FogEnd = 700
	succeed(world, admin, "restorelighting")
	assert(lighting.ClockTime == 9, `the time is {lighting.ClockTime}`)
	assert(lighting.Brightness == 1, `the brightness is {lighting.Brightness}`)
	assert(lighting.FogEnd == 700, `the fog is at {lighting.FogEnd}`)
	assert(lighting.Ambient == ambient, "the ambient light isn't back")
	refuse(world, admin, "restorelighting", "have not been changed")
	world:assertNoErrors()
end)

test("music only plays sounds that load", function()
	local world, game = start({
		products = {
			[1001] = { Name = "Calm", AssetTypeId = 3 },
			[1002] = { Name = "Private", AssetTypeId = 3 },
			[1003] = { Name = "A decal", AssetTypeId = 13 },
			[1004] = { Name = "Loud", AssetTypeId = 3 },
		},
	})
	world.missingContent["rbxassetid://1002"] = true
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local function playing()
		return game.SoundService:FindFirstChild("KeystoneMusic")
	end

	refuse(world, admin, "stopmusic", "No music")
	refuse(world, admin, "music hello", "is not a sound ID")
	refuse(world, admin, "music 1002", "can't be played")
	refuse(world, admin, "music 1003", "is not a sound")
	assert(not playing())
	succeed(world, admin, "music 1001", "Playing Calm.")
	assert(playing().SoundId == "rbxassetid://1001" and playing().Looped)
	succeed(world, admin, "musicvolume 25")
	assert(playing().Volume == 0.25)
	succeed(world, admin, "music rbxassetid://1004", "Playing Loud.")
	assert(playing().SoundId == "rbxassetid://1004" and playing().Volume == 0.25)
	local count = 0
	for _, child in game.SoundService:GetChildren() do
		count += if child.Name == "KeystoneMusic" then 1 else 0
	end
	assert(count == 1, "the old sound is still there")
	succeed(world, admin, "stopmusic")
	assert(not playing())
	world:assertNoErrors({ allowWarnings = true })
end)

test("fullbright only touches the caller's screen", function()
	local world, game = start({
		setup = function(_, game)
			game.Lighting.Brightness = 1
		end,
	})
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local lighting = game.Lighting
	local view = world:clientOf(Instances.record(mod))
	local effect = world:awaitAs(view, function()
		return Sandbox.require(view, game.ReplicatedStorage.Keystone.Features.World.Client.Effects.Fullbright)
	end)
	local function seen(property)
		return Instances.read(Instances.record(lighting), property, view)
	end

	local stop = world:awaitAs(view, effect, {})
	world:run(0.1)
	assert(seen("Brightness") == 2 and lighting.Brightness == 1)
	lighting.Brightness = 4
	world:run(0.1)
	assert(seen("Brightness") == 2, "a server change got through")
	world:awaitAs(view, stop)
	assert(seen("Brightness") == 4, `the current value was not restored, it is {seen("Brightness")}`)

	world:bootClient(mod)
	world:run(1)
	succeed(world, mod, "fullbright")
	world:run(0.1)
	assert(seen("Brightness") == 2)
	assert(mod:GetAttribute("Keystone_Fullbright") == true)
	succeed(world, mod, "unfullbright")
	world:run(0.1)
	assert(seen("Brightness") == 4)
	refuse(world, mod, "unfullbright", "not on")
	world:assertNoErrors()
end)

test("fullbright gives back the haze that fog took away meanwhile", function()
	local world, game = start({
		setup = function(world, game)
			create(world, "Atmosphere", { Density = 0.3, Parent = game.Lighting })
		end,
	})
	local admin = world:addPlayer({ Name = "Adam", UserId = ADMIN })
	local atmosphere = Instances.record(game.Lighting.Atmosphere)
	local view = world:clientOf(Instances.record(admin))
	world:bootClient(admin)
	world:run(1)
	succeed(world, admin, "fullbright && fog 100")
	world:run(0.2)
	succeed(world, admin, "restorelighting")
	world:run(0.2)
	assert(Instances.read(atmosphere, "Density", view) == 0, "the haze is back too early")
	succeed(world, admin, "unfullbright")
	world:run(0.2)
	local density = Instances.read(atmosphere, "Density", view)
	assert(math.abs(density - 0.3) < 1e-3, `the density is {density}`)
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ tools

test("tools are found, given, copied and removed", function()
	local world, game = start({
		setup = function(world, game)
			local folder = create(world, "Folder", { Name = "Items", Parent = game.ServerStorage })
			create(world, "Tool", { Name = "Sword", Parent = folder })
			create(world, "Tool", { Name = "Sweeper", Parent = folder })
			create(world, "Tool", { Name = "Hidden", Parent = game.ServerScriptService })
		end,
	})
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local request = game.ReplicatedStorage.Keystone.Request
	local catalog = world:invokeRemote(admin, request, "hello").Catalog
	assert(table.concat(catalog.Lists.tool, ",") == "Sweeper,Sword")

	refuse(world, admin, "give bob sw", "could be Sweeper or Sword")
	refuse(world, admin, "give bob hidden", "no tool called")
	succeed(world, admin, "give bob swo", "Gave Sword to Bob.")
	succeed(world, admin, "give bob sword")
	assert(#bob.Backpack:GetChildren() == 2)
	succeed(world, admin, "backpack bob")
	assert(rowsOf(pushed(world, admin, "listing")[1]).Sword == "2")

	succeed(world, admin, "copytools bob", "Copied 2 tools from Bob to Boss.")
	assert(#admin.Backpack:GetChildren() == 2 and #bob.Backpack:GetChildren() == 2)
	refuse(world, admin, "copytools bob bob", "Nothing was copied")

	bob.Backpack.Sword.Parent = bob.Character
	succeed(world, admin, "removetools bob", "Removed 2 tools from Bob.")
	assert(not bob.Character:FindFirstChildOfClass("Tool"))
	refuse(world, admin, "removetools bob", "No tools to remove")
	refuse(world, admin, "copytools bob", "not carrying")

	local before = #pushed(world, admin, "catalog")
	create(world, "Tool", { Name = "Bow", Parent = game.ReplicatedStorage })
	create(world, "Tool", { Name = "Sword", Parent = game.ReplicatedStorage })
	local catalogs = pushed(world, admin, "catalog")
	assert(#catalogs == before + 1, "one new name should mean one update")
	assert(table.find(catalogs[#catalogs].Lists.tool, "Bow"))
	succeed(world, admin, "give bob bow")
	world:assertNoErrors()
end)

test("a missing tool folder is pointed out", function()
	local world = start({
		configure = function(config)
			config.ToolFolders = { "ServerStorage.Nothing" }
		end,
	})
	local warned = false
	for _, entry in world:clearErrors() do
		warned = warned or string.find(entry.message, "ServerStorage.Nothing", 1, true) ~= nil
	end
	assert(warned)
end)

test("cleartools leaves the map and worn things alone", function()
	local world, game = start({
		setup = function(world, game)
			local model = create(world, "Model", { Name = "Rack", Parent = game.Workspace })
			create(world, "Tool", { Name = "Display", Parent = model })
			create(world, "Tool", { Name = "Dropped", Parent = game.Workspace })
			create(world, "Accessory", { Name = "Hat", Parent = game.Workspace })
		end,
	})
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	succeed(world, admin, "cleartools", "Removed 2 items.")
	assert(game.Workspace.Rack:FindFirstChild("Display"))
	refuse(world, admin, "cleartools", "nothing to clear")
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------------- server

test("announcements are filtered, and not shown when that fails", function()
	local world = start()
	local admin = world:addPlayer({ Name = "Boss", DisplayName = "The Boss", UserId = ADMIN })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	succeed(world, admin, "announce Hello badword friends")
	local shown = pushed(world, bob, "announce")
	assert(shown[1].Text == "Hello ####### friends" and shown[1].From == "Staff", shown[1].Text)
	world:run(61)
	refuse(world, admin, 'announce "  "', "Write a message first")
	refuse(world, admin, `announce {string.rep("a", 301)}`, "at most 300")
	world.failing["TextService"] = true
	refuse(world, admin, "announce Hello", "text filter")
	refuse(world, admin, "shutdown Bye", "text filter")
	assert(#pushed(world, bob, "announce") == 1 and #world.kicks == 0)
	world:assertNoErrors()
end)

test("message reaches only the chosen players below you", function()
	local world = start()
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local owner = world:addPlayer({ Name = "Owner", UserId = 1 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local ann = world:addPlayer({ Name = "Ann", UserId = 31 })
	succeed(world, admin, "message bob Please stop that", "Message sent to Bob.")
	local notice = pushed(world, bob, "announce")[1]
	assert(notice.Text == "Please stop that" and notice.Title == "Notice from the staff")
	assert(#pushed(world, ann, "announce") == 0)
	refuse(world, admin, "message owner hi", "not below your role")
	assert(owner)
	world:assertNoErrors()
end)

test("broadcast reaches other servers and ignores malformed messages", function()
	local bus = {}
	local world = start({ bus = bus })
	local other, game = start({ bus = bus })
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local bob = other:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(1)
	other:run(1)
	succeed(world, admin, "broadcast Hello badword")
	other:run(1)
	local shown = pushed(other, bob, "announce")
	assert(#shown == 1 and shown[1].Text == "Hello #######", "it did not arrive filtered")
	assert(#pushed(world, admin, "announce") == 1)
	refuse(world, admin, "broadcast again", "one text for others a minute")

	for _, payload in
		{
			"text",
			{ Text = 5, From = "Boss" },
			{ Text = string.rep("a", 800), From = "Boss" },
			{ Text = "Hi" },
			{ Text = "Hi", From = string.rep("a", 81) },
			{ Text = "Hi \255", From = "Boss" },
		}
	do
		pcall(function()
			world:awaitAs(world.server, function()
				world.game
					:GetService("MessagingService")
					:PublishAsync("Keystone", { Kind = "broadcast", From = "x", Payload = payload })
			end)
		end)
	end
	other:run(1)
	assert(#pushed(other, bob, "announce") == 1, "a malformed message was shown")

	world:run(61)
	world.failing["MessagingService.PublishAsync"] = true
	refuse(world, admin, "broadcast hello", "can't be reached")
	assert(#pushed(world, admin, "announce") == 1, "it was announced here all the same")
	world.failing["MessagingService.PublishAsync"] = nil
	succeed(world, admin, "broadcast hello")
	other:assertNoErrors()
	assert(game)
end)

test(
	"two servers that save the same at once both count, and an error about a save doesn't count it twice",
	function()
		local world = start()
		local Store = world:require(world.game.ServerScriptService.Keystone.Server.Store)
		local function count(): number
			local ok, value = world:await(Store.Update, "counter", function(current)
				return (current or 0) + 1
			end)
			assert(ok, "it could not be saved")
			return value
		end
		assert(count() == 1)
		world.rivalSaves.counter = 2
		local value = count()
		assert(value == 3, `both counted one up from 1: got {value}, expected 3`)
		world.lostAnswers.counter = 1
		value = count()
		assert(value == 4, `saved with an error: got {value}, expected 4`)
		world:assertNoErrors()
	end
)

test("a server that couldn't listen to the others when it started tries again", function()
	local bus = {}
	local world = start({ bus = bus })
	local other = start({
		bus = bus,
		setup = function(starting)
			starting.failing["MessagingService.SubscribeAsync"] = "HTTP 500 (Internal Server Error)"
		end,
	})
	local messages = other:require(other.game.ServerScriptService.Keystone.Server.Bus)
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local bob = other:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(1)
	other:run(60, 0.5)
	assert(messages.GetProblem(), "nothing says that it doesn't hear the others")
	assert(#other:clearErrors() == 2, "it warns again each time that it tries")
	succeed(world, admin, "broadcast Hello")
	other:run(1)
	assert(#pushed(other, bob, "announce") == 0)

	other.failing["MessagingService.SubscribeAsync"] = nil
	other:run(300, 1)
	assert(messages.GetProblem() == nil, "it still doesn't hear the others")
	world:run(61, 1)
	succeed(world, admin, "broadcast Again")
	other:run(1)
	local shown = pushed(other, bob, "announce")
	assert(#shown == 1 and shown[1].Text == "Again", `{#shown} messages arrived`)
	for topic, list in bus do
		local listening = 0
		for _, subscriber in list do
			listening += if subscriber.world == other then 1 else 0
		end
		assert(listening <= 1, `it listens to {topic} {listening} times`)
	end
	other:assertNoErrors()
end)

test("listening that began although Roblox said no doesn't make everything arrive twice", function()
	local bus = {}
	local world = start({ bus = bus })
	local other = start({
		bus = bus,
		setup = function(starting)
			starting.lostSubscriptions = 4
		end,
	})
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local bob = other:addPlayer({ Name = "Bob", UserId = 30 })
	other:run(60, 0.5)
	other:clearErrors()
	assert(other.lostSubscriptions == 0, "it didn't try again")
	succeed(world, admin, "broadcast Hello")
	other:run(1)
	local count = #pushed(other, bob, "announce")
	assert(count == 1, `Bob saw it {count} times`)
	other:assertNoErrors()
end)

test("countdown is shared through Workspace and can be stopped", function()
	local world, game = start()
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local function ends()
		return game.Workspace:GetAttribute("Keystone_Countdown")
	end
	local client = world:bootClient(admin)
	world:run(1)
	local function pill()
		return client:gui():FindFirstChild("Countdown", true)
	end
	--- The digits, each of which is a label that rolls over on its own.
	local function time()
		local digits = {}
		for _, digit in pill().Time:GetChildren() do
			if digit:IsA("Frame") then
				table.insert(digits, digit)
			end
		end
		table.sort(digits, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		local text = ""
		for _, digit in digits do
			text ..= digit:FindFirstChildOfClass("TextLabel").Text
		end
		return text
	end
	assert(not client:isVisible(pill()))
	refuse(world, admin, "stopcountdown", "no countdown")
	refuse(world, admin, "countdown 0", "can't be lower")
	succeed(world, admin, "countdown 5", "Started a countdown of 5 seconds.")
	succeed(world, admin, "countdown 20")
	world:run(10.5)
	assert(ends(), "the first countdown ended the second")
	assert(client:isVisible(pill()) and time() == "0:10", time())
	world:run(10)
	assert(pill().Label.Text == "Time is up" and not pill().Time.Visible)
	world:run(5)
	assert(not ends() and not client:isVisible(pill()))
	succeed(world, admin, "countdown 65")
	world:run(0.5)
	assert(time() == "1:05", time())
	succeed(world, admin, "stopcountdown")
	world:run(0.5)
	assert(not ends() and not client:isVisible(pill()))
	world:assertNoErrors()
end)

test("shutdown removes everyone and keeps them out", function()
	local world = start()
	local admin = world:addPlayer({ Name = "Boss", UserId = ADMIN })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	world:addPlayer({ Name = "Bob", UserId = 30 })
	refuse(world, mod, "shutdown", "There is no command")
	pcall(run, world, admin, "shutdown Update time")
	world:run(0.5)
	assert(#world.kicks == 3)
	assert(world.kicks[1].message == "This server was shut down. Reason: Update time")
	world:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(0.5)
	assert(#world.kicks == 4, "someone got back in")
end)

---------------------------------------------------------------------------------------------- general

test("players get only harmless commands", function()
	local world, game = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(1)
	assert(#world:invokeRemote(bob, game.ReplicatedStorage.Keystone.Request, "hello").Catalog.Commands == 0)
	local server = game.ServerScriptService.Keystone.Server
	local role = world:require(server.Permissions).GetRole(bob)
	local names = {}
	for _, command in world:require(server.Registry).GetAvailable(role) do
		table.insert(names, command.Name)
	end
	local harmless =
		"capes choose coinflip eightball help joingame leavegame panel ping rejoin report role roll rules screenshake serverinfo sounds theme vote whois"
	assert(table.concat(names, " ") == harmless, table.concat(names, " "))
	world:assertNoErrors()
end)

test("help explains commands without revealing others", function()
	local world = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	succeed(world, bob, "help")
	assert(#pushed(world, bob, "open") == 0 and rowsOf(pushed(world, bob, "listing")[1])[";ping"])
	succeed(world, mod, "help")
	assert(pushed(world, mod, "open")[1].Page == "commands")
	refuse(world, bob, "help bring", 'There is no command "bring" you can use.')
	refuse(world, bob, "help nonsense", 'There is no command "nonsense" you can use.')
	succeed(world, mod, "help ;tp")
	local listing = pushed(world, mod, "listing")[1]
	assert(listing.Title == "send <players> <destination>")
	assert(rowsOf(listing).Permission == "teleport.send")
	world:assertNoErrors()
end)

test("a misspelled command is guessed, but only among those the player may use", function()
	local world = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local unknown = 'There is no command "%s" you can use.'
	local function answer(player, line, expected)
		local ok, message = run(world, player, line)
		assert(not ok and message == expected, message)
	end
	answer(mod, "kikc bob", `{string.format(unknown, "kikc")} Did you mean kick?`)
	answer(bob, "kikc mod", string.format(unknown, "kikc"))
	answer(bob, "kick mod", string.format(unknown, "kick"))
	answer(bob, "whosi mod", `{string.format(unknown, "whosi")} Did you mean whois?`)
	assert(bob.Parent, "the guess was run")
	world:assertNoErrors()
end)

test(
	"a second Keystone in ReplicatedStorage is refused, so that nobody can take one for the other",
	function()
		local world = Harness.new()
		create(world, "Folder", { Name = "Keystone", Parent = world.game.ReplicatedStorage })
		world:bootServer()
		world:run(0.5)
		local found = 0
		for _, child in world.game.ReplicatedStorage:GetChildren() do
			if child.Name == "Keystone" then
				found += 1
			end
		end
		assert(found == 1, `there are {found}`)
		local ok, problem = pcall(world.assertNoErrors, world)
		assert(not ok and string.find(tostring(problem), "installed twice", 1, true), problem)
	end
)

test("players can't push the commands of staff out of the log", function()
	local world = start({
		configure = function(config)
			config.Limits.LogLength = 10
		end,
	})
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	for index = 1, 5 do
		succeed(world, mod, `whois bob && ping`)
		run(world, bob, `nonsense{index}`)
	end
	for index = 1, 300 do
		run(world, bob, `flood{index}`)
		world:run(0.05)
	end
	succeed(world, mod, "whois mod")
	local request = world.game.ReplicatedStorage.Keystone.Request
	local entries = world:invokeRemote(
		mod,
		request,
		"query",
		{ Name = "logs", Params = { Kind = "commands" } }
	).Data.Entries
	local mine, others = 0, 0
	for index, entry in entries do
		if entry.UserId == MOD then
			mine += 1
		else
			others += 1
		end
		assert(index == 1 or entry.Time <= entries[index - 1].Time, "they are out of order")
	end
	assert(entries[1].Text == ";whois mod" or entries[1].Text == "whois mod", entries[1].Text)
	assert(mine == 11 or mine == 10, `{mine} entries of staff are left`)
	assert(others >= 10 and others <= 12, `{others} entries of others are left`)
	world:assertNoErrors()
end)

test("commands of staff have half of the places on the page of the log, and others get the rest", function()
	local world = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	local Log = world:require(world.game.ServerScriptService.Keystone.Server.Log)
	world:run(1)
	local function read(limit, search)
		local staff, last = 0, math.huge
		local entries = Log.Read("commands", limit, search)
		for _, entry in entries do
			assert(entry.Id < last, "they are out of order")
			last = entry.Id
			staff += if entry.UserId == MOD then 1 else 0
			assert(Log.Find("commands", entry.Id) == entry, "it can't be found by its ID")
		end
		return #entries, staff
	end
	local function check(all, staff, limit, search)
		local gotAll, gotStaff = read(limit, search)
		assert(gotAll == all and gotStaff == staff, `{gotAll} entries, {gotStaff} of staff`)
	end
	for index = 1, 30 do
		Log.Add("commands", mod, `kick {index}`, true)
	end
	check(20, 20, 20)
	for index = 1, 2000 do
		Log.Add("commands", bob, `flood {index}`, false, { IsMinor = true })
	end
	check(20, 10, 20)
	check(100, 30, 100)
	check(1, 1, 20, "kick 30")
	-- What someone did while they had a role stays with that of staff.
	Log.Add("commands", bob, "ping", true)
	check(1, 0, 20, "ping")
	world:assertNoErrors()
end)

test("whois, serverinfo, ping and panel", function()
	local world, game = start()
	local bob = world:addPlayer({ Name = "Bob", DisplayName = "Bobby", UserId = 30, AccountAge = 1 })
	local mod = world:addPlayer({ Name = "Mod", UserId = MOD })
	succeed(world, bob, "whois mod")
	local rows = rowsOf(pushed(world, bob, "listing")[1])
	assert(not rows.Role and rows["User ID"] == "20" and rows.Team == "None")
	succeed(world, bob, "whois")
	assert(rowsOf(pushed(world, bob, "listing")[2]).Role == "Player")
	assert(rowsOf(pushed(world, bob, "listing")[2]).Username == "@Bob")
	assert(not rowsOf(pushed(world, bob, "listing")[2])["Account age"], "players see how old accounts are")
	succeed(world, mod, "whois bob")
	assert(rowsOf(pushed(world, mod, "listing")[1])["Account age"] == "1 day")
	succeed(world, bob, "serverinfo")
	rows = rowsOf(pushed(world, bob, "listing")[3])
	assert(rows.Players == "2 of 30" and rows.Kind == "Public" and rows["Server ID"] == game.JobId)
	assert(string.match(succeed(world, bob, "ping"), "^Your ping is %d+ ms%.$"))
	succeed(world, mod, "panel")
	assert(#pushed(world, mod, "open") == 1)
	world:assertNoErrors()
end)

test("rejoin returns to the same server, or explains why it can't", function()
	local world, game = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local jobId = game.JobId
	succeed(world, bob, "rejoin", "Rejoining.")
	assert(world.teleports[1].instanceId == jobId and world.teleports[1].placeId == game.PlaceId)

	local private = start({ privateServerId = "abc", privateServerOwnerId = 5 })
	local ann = private:addPlayer({ Name = "Ann", UserId = 31 })
	succeed(private, ann, "rejoin")
	assert(private.teleports[1].instanceId == "", "Roblox picks the private server by itself")

	local reserved = start({ privateServerId = "abc", privateServerOwnerId = 0 })
	local cat = reserved:addPlayer({ Name = "Cat", UserId = 32 })
	refuse(reserved, cat, "rejoin", "can't rejoin this kind of server")
	world:assertNoErrors()
end)

Harness.finish()
