--!nocheck
--[[
	The whole anti-cheat with all of Keystone around it: honest players who do everything that Keystone lets them do,
	with every check allowed to act, and what the experience's own scripts can tell it.

	The players are Fixtures/anticheat/Device.luau, which isn't Roblox. Passing here doesn't show that something works
	there: docs/ANTICHEAT.md lists what has to be tried in Studio and with real devices.
]]
local fs = require("@lune/fs")

local CommandLines = require("./CommandLines")
local Device = require("./Fixtures/anticheat/Device")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Place = require("./Fixtures/anticheat/Place")

local CFrame, Enum, Vector3 = Harness.types.CFrame, Harness.types.Enum, Harness.types.Vector3
local test = Harness.test

local FRAME = 1 / 30
local OWNER, BOB, ANN = 1, 30, 31

--- Kinds of commands that may move somebody, which takes a moment.
local MOVING =
	{ Character = true, Fun = true, Moderation = true, Movement = true, Teleport = true, World = true }

--- One way in seconds. The last one stops now and then.
local NETS = {
	good = { delay = 0.03, jitter = 0.01 },
	far = { delay = 0.12, jitter = 0.03 },
	bad = { delay = 0.08, jitter = 0.05, every = 25, length = 0.9 },
}

local function create(world, class: string, properties)
	local instance = world:env().Instance.new(class)
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent
	return instance
end

--- A place where every check acts, with a floor, platforms of different heights and walls.
local function open(options)
	options = options or {}
	options.gameId = 99
	options.creatorId = OWNER
	options.ping = options.ping or 0.15
	options.users = { { Name = "Offline", UserId = 50 } }
	options.products = { [CommandLines.HAT] = { Name = "Fedora", AssetTypeId = Enum.AssetType.Hat.Value } }
	local configure = options.configure
	options.configure = function(config)
		config.Limits.CommandBurst = 100000
		config.Moderation.WarningsBeforeKick = 0
		for _, name in
			{
				"roll",
				"coinflip",
				"choose",
				"eightball",
				"broadcast",
				"tornado",
				"meteors",
				"volcano",
				"earthquake",
				"blackhole",
				"boss",
				"flood",
				"tsunami",
				"avalanche",
			}
		do
			config.Commands[name] = { Cooldown = 0 }
		end
		if configure then
			configure(config)
		end
	end
	local place = Place.new(options)
	place:arm()
	local world = place.world
	local workspace = world.game.Workspace
	local function block(size, position)
		create(world, "Part", { Anchored = true, Size = size, Position = position, Parent = workspace })
	end
	block(Vector3.new(2048, 1, 2048), Vector3.new(0, -0.5, 0))
	for index = 1, 8 do
		block(Vector3.new(20, index * 1.5, 20), Vector3.new(60 + 20 * index, index * 0.75, 40))
		block(Vector3.new(4, 20, 60), Vector3.new(-40 * index, 10, -60))
	end
	for name, color in { Red = "Really red", Blue = "Really blue" } do
		create(world, "Team", {
			Name = name,
			AutoAssignable = false,
			TeamColor = Harness.types.BrickColor.new(color),
			Parent = world.game.Teams,
		})
	end
	create(world, "Tool", { Name = "Sword", Parent = world.game.ServerStorage })
	place.devices = {}
	return place
end

--- Lets somebody join who plays by themselves, or stands still until told otherwise.
local function join(place, name: string, userId: number, net, isBusy: boolean?)
	local player = place:join(name, { UserId = userId, AccountAge = 1000 })
	net = table.clone(net or NETS.good)
	net.isBusy = isBusy == true
	local device = Device.new(place, player, net)
	table.insert(place.devices, device)
	return player, device
end

local function live(place, seconds: number, frame: number?)
	frame = frame or FRAME
	for _ = 1, math.ceil(seconds / frame) do
		for _, device in place.devices do
			if device.player.Parent then
				device:step(frame)
			end
		end
		place.world:step(frame)
	end
end

local function run(place, player, text: string)
	local response = place.world:invokeRemote(player, Harness.remotes(place.world).Request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

--- Raises when anyone was blamed for something, or moved back.
local function needClean(place, doing: string)
	local lines = {}
	local Checks = place:module("AntiCheat.Checks")
	for _, incident in place.incidents do
		-- What never counts, because it can happen to anyone with a bad connection.
		if Checks.All[incident.Check].Weight == 0 and not incident.Points then
			continue
		end
		table.insert(
			lines,
			`{incident.Check} by {incident.Player.Name} ({table.concat(incident.Numbers, ", ")}) at {incident.At}`
		)
	end
	assert(#lines == 0, `{doing}: {table.concat(lines, "; ")}`)
	local told = place:module("Log").Read("anticheat", 10)
	assert(#told == 0, `{doing}: staff were told "{told[1] and told[1].Text}"`)
	place.world:assertNoErrors()
end

------------------------------------------------------------------------------------- everything at once

--- These would hide what this looks for. AntiCheatStaff.spec.luau runs them.
local FORGIVING = { allow = true, acclear = true, acmode = true }
local PARTS = 4
for part = 1, PARTS do
	test(`every command leaves everyone without an incident, part {part} of {PARTS}`, function()
		math.randomseed(part)
		-- Whether the server hears of movement as a change is one of the things to try in Roblox. Both have to do.
		local place = open({ movementFiresSignals = part % 2 == 0 })
		local world = place.world
		local owner = join(place, "Olga", OWNER, NETS.good, true)
		local bob = join(place, "Bob", BOB, NETS.bad, true)
		join(place, "Ann", ANN, NETS.far, true)
		bob.Neutral = false
		bob.Team = world.game.Teams.Red
		live(place, 7)

		local catalog = world:invokeRemote(owner, Harness.remotes(world).Request, "hello").Catalog
		local byName, undoOf = CommandLines.plan(catalog)
		-- What starts it, for commands that undo.
		local starts = {}
		for _, command in catalog.Commands do
			local undo = undoOf(command.Name)
			local target = undo and byName[string.match(undo, "^%S+")]
			if target and target ~= command then
				starts[target.Name] = starts[target.Name] or command
			end
		end
		local covered = 0
		local function attempt(line: string, seconds: number)
			run(place, owner, line)
			live(place, seconds)
			needClean(place, `after "{line}"`)
		end
		for index, command in catalog.Commands do
			if index % PARTS ~= part - 1 or CommandLines.AWAY[command.Name] or FORGIVING[command.Name] then
				continue
			end
			local seconds = if MOVING[command.Category] then 2 else 0.2
			if command.Name == "cleartools" then
				create(world, "Tool", { Name = "Lost sword", Parent = world.game.Workspace })
			end
			local before = CommandLines.before(command.Name)
			if before then
				for _, line in before do
					attempt(line, 0.5)
				end
			elseif starts[command.Name] then
				attempt(CommandLines.write(starts[command.Name]), 1)
			end
			attempt(CommandLines.write(command), seconds)
			covered += 1
			local undo = undoOf(command.Name)
			if undo then
				attempt(undo, seconds)
			end
			if CommandLines.AFTER[command.Name] then
				attempt(CommandLines.AFTER[command.Name], seconds)
			end
		end
		live(place, 8)
		needClean(place, "after everything")
		assert(covered > 35, `only {covered} commands were run`)
	end)
end

------------------------------------------------------------------------------------------------ an hour

--- What staff do to players in the middle of a game, for somebody in the place of WHO.
local PRANKS = {
	"fly WHO",
	"fly WHO 120",
	"unfly WHO",
	"noclip WHO",
	"unnoclip WHO",
	"float WHO",
	"unfloat WHO",
	"infinitejump WHO",
	"uninfinitejump WHO",
	"speed WHO 60",
	"speed WHO 16",
	"jumppower WHO 90",
	"jumppower WHO 50",
	"resetstats WHO",
	"hipheight WHO 5",
	"size WHO 3",
	"unsize WHO",
	"giant WHO",
	"tiny WHO",
	"launch WHO 80",
	"rocket WHO",
	"bounce WHO",
	"nuke WHO",
	"tornado e1 WHO",
	"tornado e3 WHO",
	"meteors 3 WHO",
	"volcano 1 WHO",
	"earthquake 9 WHO",
	"blackhole WHO",
	"boss WHO 5",
	"stopboss",
	"flood 18 10",
	"tsunami 2 WHO",
	"avalanche 2 WHO",
	"unbounce WHO",
	"moongravity WHO",
	"unmoongravity WHO",
	"slippery WHO",
	"unslippery WHO",
	"dizzy WHO 5",
	"trip WHO",
	"swap WHO me",
	"conga me WHO",
	"unconga WHO",
	"bring WHO",
	"goto WHO",
	"return WHO",
	"send WHO me",
	"refresh WHO",
	"respawn WHO",
	"kill WHO",
	"jail WHO",
	"unjail WHO",
	"freeze WHO",
	"unfreeze WHO",
	"stun WHO",
	"unstun WHO",
	"sit WHO",
	"jump WHO",
	"become WHO Offline",
	"unbecome WHO",
	"gravity 60",
	"gravity 196.2",
	"clearfx WHO",
}
--- Six kinds of a game, each with five people for two minutes.
local GAMES = 6
local MINUTES = 2

for game = 1, GAMES do
	test(`an hour of play has nothing to blame anyone for, game {game} of {GAMES}`, function()
		math.randomseed(100 + game)
		local place = open({ movementFiresSignals = game % 2 == 0 })
		local world = place.world
		local Guard = place:module("AntiCheat.Guard")
		local workspace = world.game.Workspace

		-- A shop, a sword, a prompt and lava, as in docs/ANTICHEAT.md.
		local buy = create(world, "RemoteEvent", { Name = "Buy", Parent = world.game.ReplicatedStorage })
		local bought, hits, opened = 0, 0, 0
		world:await(function()
			Guard.Remote(buy, {
				Args = { { Type = "string", MaxLength = 30 }, { Type = "integer", Min = 1, Max = 99 } },
				Rate = 5,
				Alive = true,
			}, function()
				bought += 1
			end)
		end)
		local chest = create(world, "Part", {
			Anchored = true,
			CanCollide = false,
			Size = Vector3.new(4, 4, 4),
			Position = Vector3.new(0, 2, 30),
			Parent = workspace,
		})
		local prompt = create(world, "ProximityPrompt", { MaxActivationDistance = 40, Parent = chest })
		world:await(function()
			Guard.Prompt(prompt, function()
				opened += 1
			end)
		end)

		local people = {}
		for index, name in { "Olga", "Bob", "Ann", "Cem", "Dana" } do
			local net = if index == 5 then NETS.bad elseif index % 2 == 0 then NETS.far else NETS.good
			-- The first one is the owner, who does things to the others.
			people[index] = join(place, name, if index == 1 then OWNER else 200 + index, net, true)
		end
		live(place, 6)
		for _ = 1, MINUTES * 60 do
			for _, player in people do
				local parts = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if not parts or player.Character.Humanoid.Health <= 0 then
					continue
				end
				if math.random() < 0.5 then
					world:fireRemote(player, buy, "Sword", math.random(1, 99))
				end
				if (parts.Position - chest.Position).Magnitude < 35 and math.random() < 0.3 then
					Instances.fire(Instances.record(prompt), "Triggered", nil, player)
				end
				for _, other in people do
					local root = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
					if other ~= player and root and (root.Position - parts.Position).Magnitude < 10 then
						hits += if world:await(Guard.Hit, player, other, { Range = 12, Cooldown = 0.5 })
							then 1
							else 0
					end
				end
			end
			if math.random() < 0.3 then
				local line = PRANKS[math.random(#PRANKS)]
				run(place, people[1], (string.gsub(line, "WHO", people[math.random(2, #people)].Name)))
			end
			live(place, 1)
			needClean(place, `game {game}`)
		end
		assert(bought > 100, `only {bought} requests arrived`)
		assert(hits > 0 or opened > 0, "nobody met anybody")
	end)
end

---------------------------------------------------------------------------- what Keystone allows itself

--- What a command allows whoever it is used on. Each one is a field of the limits and its lowest value.
local ALLOWED = {
	["fly bob 80"] = { Any = true, Speed = 80 },
	["noclip bob"] = { Walls = true },
	["infinitejump bob"] = { FreeAir = true },
	["float bob"] = { FreeAir = true, Rise = 3 },
	["moongravity bob"] = { FreeAir = true },
	["launch bob 90"] = { FreeAir = true, Speed = 90 },
	["rocket bob"] = { FreeAir = true, Speed = 1 },
	["bounce bob"] = { FreeAir = true, Speed = 1 },
	["trip bob"] = { FreeAir = true, Speed = 1 },
	["slippery bob"] = { FreeAir = true, Speed = 1 },
	["dizzy bob 5"] = { FreeAir = true, Speed = 1 },
	["conga me bob"] = { Any = true, Speed = math.huge },
}
--- These change what somebody's humanoid can do, which the anti-cheat reads there. A cheat that uses them as cover
--- would get nothing.
local NOTHING = {
	"speed bob 60",
	"jumppower bob 90",
	"hipheight bob 5",
	"freeze bob",
	"stun bob",
	"spin bob",
	"clone bob",
}

test("every command that moves somebody allows that and nothing more", function()
	local place = open()
	local owner = join(place, "Olga", OWNER)
	local bob = join(place, "Bob", BOB)
	live(place, 6)
	local Allowances = place:module("AntiCheat.Movement.Allowances")
	local clock = place.world:env().os.clock
	local function get()
		return Allowances.Get(bob, clock())
	end
	local FIELDS = { "Speed", "Rise", "FreeAir", "Walls", "Any" }
	for line, expected in ALLOWED do
		local ok, message = run(place, owner, line)
		assert(ok, `"{line}": {message}`)
		local limits = get()
		for _, field in FIELDS do
			local value, wanted = limits[field], expected[field]
			if type(value) == "number" then
				assert(if wanted then value >= wanted else value == 0, `"{line}" allows {field} = {value}`)
			elseif expected.Any and field ~= "Any" then
				assert(value, `"{line}" allows anything but {field}`)
			else
				assert(value == (wanted or false), `"{line}" allows {field} = {value}`)
			end
		end
		run(place, owner, "clearfx bob")
		for _, undo in { "unfly", "unnoclip", "uninfinitejump", "unfloat", "unconga" } do
			run(place, owner, `{undo} bob`)
		end
		live(place, 14)
		local after = get()
		for _, field in FIELDS do
			assert(not after[field] or after[field] == 0, `{field} stays allowed after "{line}"`)
		end
	end
	for _, line in NOTHING do
		local ok, message = run(place, owner, line)
		assert(ok, `"{line}": {message}`)
		local limits = get()
		for _, field in FIELDS do
			assert(not limits[field] or limits[field] == 0, `"{line}" allows {field}`)
		end
	end
	needClean(place, "after all of them")
end)

test("a flight that gets slower isn't blamed for how fast it was", function()
	local place = open()
	local owner = join(place, "Olga", OWNER)
	local bob, device = join(place, "Bob", BOB, NETS.far)
	live(place, 6)
	device.way = Vector3.new(0, 0, 1)
	run(place, owner, "fly bob 150")
	live(place, 4)
	run(place, owner, "fly bob 20")
	live(place, 5)
	run(place, owner, "unfly bob")
	device.way = Vector3.zero
	live(place, 8)
	needClean(place, "after three speeds")
	assert(device.position.Z > 300, "he didn't fly")
	assert(bob.Character.HumanoidRootPart.Position.Y < 10, "he is still up there")
end)

test("nobody is blamed for where the blast of a nuke throws them", function()
	local place = open()
	local owner = join(place, "Olga", OWNER, NETS.good, true)
	local bob = join(place, "Bob", BOB, NETS.far)
	local ann = join(place, "Ann", ANN, NETS.bad)
	local Characters = place:module("Characters")
	live(place, 6)
	Characters.Teleport(owner, CFrame.new(0, 3, 200))
	Characters.Teleport(bob, CFrame.new(10, 3, 200))
	Characters.Teleport(ann, CFrame.new(-40, 3, 230))
	live(place, 1)
	local ok, message = run(place, owner, "nuke me large")
	assert(ok, message)
	local thrown = {}
	place:module("Effects").Changed:Connect(function(player, name, isOn)
		if name == "Blast" and isOn then
			thrown[player] = Characters.Get(player).Root.Position
		end
	end)
	live(place, 20)
	needClean(place, "after the blast")
	for _, player in { bob, ann } do
		local to = Characters.Get(player).Root.Position
		assert(thrown[player], `{player.Name} wasn't pushed`)
		assert((to - thrown[player]).Magnitude > 15, `{player.Name} only went {to - thrown[player]}`)
	end
	run(place, owner, "stopnuke")
	live(place, 8)
	needClean(place, "after the end")
end)

test("nobody is blamed for standing on a volcano while it grows, but for the same without one", function()
	for _, isThere in { true, false } do
		local place = open()
		local owner = join(place, "Olga", OWNER)
		local bob = join(place, "Bob", BOB)
		live(place, 6)
		table.clear(place.devices)
		local shared = place.world.root.proxy.Shared
		local Timeline = place.world:require(place.world.root.proxy.Features.Volcano.Shared.VolcanoTimeline)
		local kind = Timeline.KINDS[1]
		local middle, seed = Vector3.new(0, 0, 400), 5
		if isThere then
			local Mountain = place:module("Mountain")
			local find, new = Mountain.Find, Mountain.new
			Mountain.Find = function()
				return middle
			end
			Mountain.new = function(options)
				seed = options.Seed
				return new(options)
			end
			local ok, message = run(place, owner, "volcano 1 me no")
			Mountain.Find, Mountain.new = find, new
			assert(ok, message)
		end
		local shape = place.world
			:require(place.world.root.proxy.Features.Volcano.Shared.VolcanoShape)
			.new(kind, seed, { Sectors = 25, Rings = 6 })
		local offset = Vector3.new(0.45 * kind.Radius, 0, 0)
		local surface = shape.At(0, offset.X).Y
		local at = place.world.game.Workspace:GetServerTimeNow()
		place:module("Characters").Teleport(bob, CFrame.new(middle + offset + Vector3.new(0, 3, 0)))
		local highest = 0
		-- Up with it, a while on top, and a jump down.
		while true do
			local t = place.world.game.Workspace:GetServerTimeNow() - at
			if t > 30 then
				break
			end
			local height = math.max(surface + Timeline.sunk(kind, Timeline.risen(kind, t)), 0)
			highest = math.max(highest, height)
			place.world:moveCharacter(bob, middle + offset + Vector3.new(0, 3 + height, 0)):step(FRAME)
		end
		assert(highest > 10, `he only got {highest} studs up`)
		if isThere then
			needClean(place, "on the volcano")
		else
			assert(#place.incidents > 0, "standing in the air is fine without a volcano as well")
		end
	end
end)

--- Starts a flood on a place and returns it with the moment that it began. The wave runs through where people are.
local function floodPlace(place, owner, line)
	local flood = nil
	local Water = place:module("Services.Surge.Water")
	local new = Water.new
	Water.new = function(options)
		flood = options.Flood
		return new(options)
	end
	place:module("Characters").Teleport(owner, CFrame.new(0, 3, 300))
	live(place, 1)
	local ok, message = run(place, owner, line)
	Water.new = new
	assert(ok, message)
	return flood, place.world.game.Workspace:GetServerTimeNow()
end

test("nobody is blamed for being swept away and swimming in a flood, but for the same without one", function()
	for _, isThere in { true, false } do
		local place = open()
		local owner = join(place, "Olga", OWNER)
		local people = {}
		for index, net in { "good", "bad" } do
			people[index] = join(place, `Person{index}`, 40 + index, NETS[net])
		end
		live(place, 6)
		table.clear(place.devices)
		local Timeline = place.world:require(place.world.root.proxy.Shared.Surge.FloodTimeline)
		local Body = place.world:require(place.world.root.proxy.Shared.Surge.FloodBody)
		local Characters = place:module("Characters")
		local workspace = place.world.game.Workspace
		local flood, at
		if isThere then
			flood, at = floodPlace(place, owner, "flood 18 8 no")
		else
			flood = {
				Position = Vector3.zero,
				Heading = 1,
				Height = 18,
				Seconds = 8,
				Reach = 450,
				Seed = 5,
			}
			at = workspace:GetServerTimeNow()
		end
		local frame = Timeline.frame(flood)
		local _, ebb, gone = Timeline.times(flood)
		local places, speeds, heights, lifted = {}, {}, { 3, 3 }, 0
		for index, player in people do
			places[index] = frame * Vector3.new(-60, 0, 20 * index)
			speeds[index] = 0
			Characters.Teleport(player, CFrame.new(places[index] + Vector3.new(0, 3, 0)))
		end
		-- They stand there, are swept away and tumbled, swim in circles at the surface, jump, are pulled back, and end up lying.
		while true do
			local t = workspace:GetServerTimeNow() - at
			if t > gone + 2 then
				break
			end
			for index, player in people do
				local own = frame:PointToObjectSpace(places[index])
				local since = Timeline.since(flood, own.X, own.Z, t)
				local level = if since < 0 then 0 else Timeline.level(flood, since, t)
				local goal = math.max(level - 0.9, 3)
				if since > 0 and since < 0.1 then
					speeds[index] = Body.SWEPT
				elseif since > 0 then
					local stream = Timeline.stream(flood, since, t)
					speeds[index] += (stream - speeds[index]) * 2.4 * FRAME
					if since < 2.4 then
						-- Under water, close to the ground.
						goal = 4 + 2.5 * math.sin(3 * since)
					elseif level > 3 then
						places[index] += Vector3.new(math.cos(t), 0, math.sin(t)) * 13 * FRAME
					elseif t > ebb and level > 0 then
						goal = 0.7
					end
					places[index] += frame.XVector * speeds[index] * FRAME
				end
				heights[index] += math.clamp(goal - heights[index], -20 * FRAME, 14 * FRAME)
				local leap = if level > 15 and since > 4 then math.max(0, 6 * math.sin(1.3 * t)) else 0
				lifted = math.max(lifted, heights[index])
				place.world:moveCharacter(player, places[index] + Vector3.new(0, heights[index] + leap, 0))
			end
			place.world:step(FRAME)
		end
		assert(lifted > 15, `they only got {lifted} studs up`)
		if isThere then
			needClean(place, "in the flood")
		else
			assert(#place.incidents > 0, "swimming in the air is fine without a flood as well")
		end
	end
end)

for _, name in { "Tsunami", "Avalanche" } do
	test(`nobody is blamed for what the {string.lower(name)} does to them`, function()
		local place = open()
		local owner = join(place, "Olga", OWNER)
		local people = {}
		for index, net in { "good", "bad" } do
			people[index] = join(place, `Person{index}`, 40 + index, NETS[net])
		end
		live(place, 6)
		table.clear(place.devices)
		local Body = place.world:require(place.world.root.proxy.Shared.Surge.FloodBody)
		local Water = place:module("Services.Surge.Water")
		local over = Water.Over
		local surge = nil
		Water.Over = function(options)
			surge = options.Surge
			return over(options)
		end
		local ok, message = run(place, owner, `{string.lower(name)} 4 me`)
		Water.Over = over
		assert(ok, message)
		local workspace = place.world.game.Workspace
		local at = workspace:GetServerTimeNow()
		local frame = surge.Frame
		local places, speeds, heights, furthest = {}, {}, { 3, 3 }, 0
		local blown = {}
		for index, player in people do
			places[index] = frame * Vector3.new(-30, 0, 20 * index)
			speeds[index] = 0
			place:module("Characters").Teleport(player, CFrame.new(places[index] + Vector3.new(0, 3, 0)))
		end
		-- The air blows them forward, then they go where it carries them, at the surface or on the ground.
		while true do
			local t = workspace:GetServerTimeNow() - at
			if t > surge.Gone + 1 then
				break
			end
			for index, player in people do
				local own = frame:PointToObjectSpace(places[index])
				local since = surge.Since(own.X, own.Z, t)
				local level = if since < 0 then 0 else math.max(surge.Level(own.X, own.Z, since, t), 0)
				if since > 0 and since < 0.1 then
					speeds[index] = math.min(Body.SWEPT, 1.2 * surge.Speed(t))
				elseif since > 0 then
					speeds[index] += (surge.Stream(own.X, own.Z, since, t) - speeds[index]) * 2.4 * FRAME
				elseif since > -surge.Gust and surge.Gust > 0 then
					-- It gets them off the ground for a moment, once.
					blown[index] = blown[index] or t
					speeds[index] = if t - blown[index] < 0.25 then 26 else 0
				end
				places[index] += frame.XVector * speeds[index] * FRAME
				furthest = math.max(furthest, own.X)
				local goal = math.max(level - 0.9, 3)
				heights[index] += math.clamp(goal - heights[index], -20 * FRAME, 14 * FRAME)
				place.world:moveCharacter(player, places[index] + Vector3.new(0, heights[index], 0))
			end
			place.world:step(FRAME)
		end
		assert(furthest > 30, `it only carries them to {furthest}`)
		needClean(place, `in the {string.lower(name)}`)
	end)
end

test("a flood is no excuse for hovering over it, or for being faster than the water", function()
	for _, how in { "hovers", "races", "stays up" } do
		local place = open()
		local owner = join(place, "Olga", OWNER)
		local cheat = join(place, "Cheat", 41, NETS.good)
		live(place, 6)
		table.clear(place.devices)
		local Timeline = place.world:require(place.world.root.proxy.Shared.Surge.FloodTimeline)
		local flood, at = floodPlace(place, owner, "flood 18 12 no")
		local frame = Timeline.frame(flood)
		local high, _, gone = Timeline.times(flood)
		local spot = frame * Vector3.new(-60, 3, 20)
		place:module("Characters").Teleport(cheat, CFrame.new(spot))
		local height = 3
		while true do
			local t = place.world.game.Workspace:GetServerTimeNow() - at
			if t > gone + 4 then
				break
			end
			local own = frame:PointToObjectSpace(spot)
			local since = Timeline.since(flood, own.X, own.Z, t)
			local level = if since < 0 then -1 else Timeline.level(flood, since, t)
			local goal = math.max(level - 0.9, 3)
			if how == "hovers" and t > high then
				goal = 34
			elseif how == "stays up" and t > high then
				goal = 17
			end
			height += math.clamp(goal - height, -14 * FRAME, 14 * FRAME)
			local speed = if level > 0 then Timeline.stream(flood, since, t) else 0
			if how == "races" and t > high and t < high + 8 then
				speed = 60
			end
			spot += frame.XVector * speed * FRAME
			place.world:moveCharacter(cheat, Vector3.new(spot.X, height, spot.Z))
			place.world:step(FRAME)
		end
		assert(#place.incidents > 0, `nobody notices somebody who {how}`)
	end
end)

test("nobody is blamed for being carried, thrown, frozen or hit by a rocket", function()
	-- A connection that stops for a moment right when the push comes would miss it.
	math.randomseed(11)
	local place = open()
	local world = place.world
	local owner = join(place, "Olga", OWNER)
	local people = {}
	for index, net in { "good", "far", "bad" } do
		people[index] = join(place, `Person{index}`, 40 + index, NETS[net])
	end
	local Characters = place:module("Characters")
	-- What the tools declare has to be enough without what the anti-cheat sees by itself.
	place:module("AntiCheat.Movement.Movers").Read = function()
		return { Speed = 0, FreeAir = false, Lift = 0 }
	end
	live(place, 6)
	Characters.Teleport(owner, CFrame.new(0, 3, 400))
	live(place, 3)
	place.incidents = {}
	local function hold(command, name)
		assert(run(place, owner, command))
		owner.Character.Humanoid:EquipTool(owner.Backpack[name])
		live(place, 0.3)
	end
	local function use(kind, at, what, distance)
		local from = Characters.Get(owner).Root.Position + Vector3.new(0, 4, 0)
		return world:invokeRemote(owner, Harness.remotes(world).Request, kind, {
			Do = what,
			Origin = from,
			Direction = (at - from).Unit,
			Distance = distance,
		})
	end
	local ground = Vector3.new(0, 3, 370)
	local function each(doing)
		for _, player in people do
			Characters.Teleport(player, CFrame.new(ground))
			live(place, 2)
			doing(player, Characters.Get(player).Root)
			live(place, 9)
			needClean(place, player.Name)
			assert(player.Character.Humanoid.Health == 100, `{player.Name} was hurt`)
			Characters.Teleport(player, CFrame.new(300, 3, 300))
			live(place, 2)
		end
	end

	hold("gravitygun me", "Gravity Gun")
	each(function(player, root)
		local answer = use("grab", root.Position, "grab")
		assert(answer.Ok, answer.Message)
		local highest = 0
		-- Swung about as far as it goes.
		for index = 1, 30 do
			local to = Vector3.new(40 * math.sin(index / 3), 30 + 20 * math.cos(index / 4), 340)
			use("grab", to, "move", 48)
			live(place, 0.2)
			highest = math.max(highest, root.Position.Y)
		end
		assert(highest > 25, `{player.Name} only got {highest} studs up`)
		local from = root.Position
		assert(use("grab", Vector3.new(0, 40, 300), "throw").Ok, "the throw")
		live(place, 3)
		local way = (root.Position - from) * Vector3.new(1, 0, 1)
		assert(way.Magnitude > 25, `{player.Name} only flew {way.Magnitude} studs`)
	end)
	hold("freezeray me 3", "Freeze Ray")
	each(function(_, root)
		assert(use("freeze", root.Position).Ok)
		live(place, 1)
		assert(root.Anchored, "they aren't frozen")
	end)
	hold("rocketlauncher me 0", "Rocket Launcher")
	each(function(_, root)
		local from = root.Position
		assert(use("rocket", from + Vector3.new(1, -2, 4)).Ok)
		live(place, 3)
		assert((root.Position - from).Magnitude > 8, `they only went {root.Position - from}`)
	end)
	-- And its holder, who jumps with it.
	for _ = 1, 3 do
		assert(use("rocket", Characters.Get(owner).Root.Position + Vector3.new(0.5, -3, 1)).Ok)
		live(place, 4)
	end
	needClean(place, "after rocket jumps")
end)

test("nobody is blamed when their connection pauses while they are put somewhere", function()
	local place = open()
	local Characters = place:module("Characters")
	local people = {}
	for index = 1, 12 do
		local player, device = join(place, `Late{index}`, 60 + index, { delay = 0.08, jitter = 0.05 })
		people[index] = { Player = player, Device = device }
	end
	live(place, 6)
	place.incidents = {}
	for round = 1, 6 do
		local side = if round % 2 == 1 then 1 else -1
		for index, one in people do
			Characters.Teleport(one.Player, CFrame.new(300 * side, 3, 300 + 10 * index))
			-- From nothing to 1.65 seconds, from the same moment on or a little later.
			one.Device.pausedUntil = place.world.scheduler.now + 0.15 * (index - 1)
		end
		live(place, 5)
		needClean(place, `round {round}`)
	end
end)

test("whoever goes back to where they were taken from is found, also when they pretend to be late", function()
	local place = open()
	local Characters = place:module("Characters")
	local player, device = join(place, "Back", 90, { delay = 0.05 })
	live(place, 6)
	-- At once, and after a pause that takes as much time as anybody gets for one.
	for _, pause in { 0, 2.5 } do
		local before = device.position
		Characters.Teleport(player, CFrame.new(300, 3, 300))
		device.pausedUntil = place.world.scheduler.now + pause
		device.way = Vector3.xAxis
		live(place, pause + 2)
		assert((device.position - Vector3.new(300, 3, 300)).Magnitude < 60, "they aren't there")
		place.incidents = {}
		device.position = before
		live(place, 1)
		local isFound = false
		for _, incident in place.incidents do
			isFound = isFound or incident.Check == "Teleport"
		end
		assert(isFound, `nobody noticed that they went back after a pause of {pause} seconds`)
		live(place, 8)
	end
end)

test("nobody is blamed for what is carried into them, or for standing on it", function()
	local place = open()
	local world = place.world
	local Characters = place:module("Characters")
	local owner = join(place, "Olga", OWNER)
	local people = {}
	for index, net in { "good", "far", "bad" } do
		local player, device = join(place, `Person{index}`, 40 + index, NETS[net])
		people[index] = { Player = player, Device = device }
	end
	live(place, 6)
	Characters.Teleport(owner, CFrame.new(0, 3, 400))
	live(place, 3)
	place.incidents = {}
	assert(run(place, owner, "gravitygun me"))
	owner.Character.Humanoid:EquipTool(owner.Backpack["Gravity Gun"])
	live(place, 0.3)
	local function use(what, at, distance)
		local from = Characters.Get(owner).Root.Position + Vector3.new(0, 4, 0)
		return world:invokeRemote(owner, Harness.remotes(world).Request, "grab", {
			Do = what,
			Origin = from,
			Direction = (at - from).Unit,
			Distance = distance,
		})
	end
	--- The block goes where the gun pulls it, as fast as that may be, with whoever is on it or in its way.
	local function pull(block, seconds, act)
		for _ = 1, seconds / FRAME do
			local anchor = block:FindFirstChild("KeystoneCarry")
			local align = anchor and anchor:FindFirstChildOfClass("AlignPosition")
			assert(align, "it isn't carried")
			local offset = align.Position - block.Position
			local velocity = if offset.Magnitude > 0.1
				then offset.Unit * math.min(offset.Magnitude * 8, align.MaxVelocity)
				else Vector3.zero
			block.CFrame = CFrame.new(block.Position + velocity * FRAME)
			block.AssemblyLinearVelocity = velocity
			act(velocity)
			live(place, FRAME)
		end
	end
	local function newBlock(size, at)
		local block = create(world, "Part", { Size = size, Position = at, Parent = world.game.Workspace })
		live(place, 0.3)
		local answer = use("grab", at)
		assert(answer.Ok, answer.Message)
		return block
	end
	for _, one in people do
		local player, device = one.Player, one.Device
		-- Swept over the ground from one side to the other, five times.
		Characters.Teleport(player, CFrame.new(-18, 3, 370))
		live(place, 2)
		local block = newBlock(Vector3.new(6, 6, 6), Vector3.new(-36, 4, 370))
		local pushed = 0
		for index = 1, 5 do
			local side = if index % 2 == 1 then 1 else -1
			local isTouched = false
			-- Over them to their other side, and from there through where they are.
			local from = device.position.X - side * 12
			for _, to in
				{
					Vector3.new(block.Position.X, 20, 370),
					Vector3.new(from, 20, 370),
					Vector3.new(from, 4, 370),
				}
			do
				use("move", to, 47)
				pull(block, 0.8, function() end)
			end
			use("move", Vector3.new(from + side * 45, 4, 370), 47)
			pull(block, 1.5, function(velocity)
				local ahead = (device.position.X - block.Position.X) * side
				if ahead > -3 and ahead < 4.5 and velocity.X * side > 1 then
					device.position = Vector3.new(block.Position.X + side * 4.5, device.position.Y, 370)
					-- They slide on for a moment.
					device.push = Vector3.new(velocity.X, 0, 0)
					isTouched = true
				end
			end)
			pushed += if isTouched then 1 else 0
		end
		assert(pushed == 5, `{player.Name} was only pushed {pushed} times`)
		-- And thrown at them, slowed down by the ground.
		use("drop", Vector3.zero)
		block:Destroy()
		live(place, 6)
		needClean(place, `{player.Name}, who was pushed`)

		block = newBlock(Vector3.new(12, 1, 12), Vector3.new(0, 1, 372))
		use("move", Vector3.new(0, 1, 372), 28)
		Characters.Teleport(player, CFrame.new(0, 4.5, 372))
		-- With the slowest connection they hear of that late, and have to be on it before it leaves.
		pull(block, 1.5, function()
			device.position, device.rise, device.push =
				block.Position + Vector3.new(0, 3.5, 0), 0, Vector3.zero
		end)
		for index = 1, 12 do
			use("move", Vector3.new(30 * math.sin(index / 2), 12 + 10 * math.sin(index / 3), 365), 40)
			local before = block.Position
			pull(block, 0.8, function()
				device.position += block.Position - before
				device.position = Vector3.new(device.position.X, block.Position.Y + 3.5, device.position.Z)
				device.rise, device.push = 0, Vector3.zero
				before = block.Position
			end)
		end
		use("drop", Vector3.zero)
		live(place, 3)
		block:Destroy()
		needClean(place, `{player.Name}, who rode along`)
		Characters.Teleport(player, CFrame.new(300, 3, 300))
		live(place, 2)
	end
	world:assertNoErrors()
end)

for _, strength in { "e1", "e3", "e5" } do
	test(`nobody is blamed for where an {strength} tornado throws them`, function()
		math.randomseed(11)
		local place = open()
		local owner = join(place, "Olga", OWNER, NETS.good)
		local Characters = place:module("Characters")
		local Force = place:module("Whirl").FORCES[tonumber(string.sub(strength, 2))]
		-- The anti-cheat also sees by itself what pushes a character. What the tornado declares has to be enough alone.
		place:module("AntiCheat.Movement.Movers").Read = function()
			return { Speed = 0, FreeAir = false, Lift = 0 }
		end
		local people = {}
		for index, net in { "good", "far", "bad" } do
			people[index] = join(place, `Person{index}`, 40 + index, NETS[net])
		end
		-- One of them walks about all the time.
		place.devices[4].isBusy = true
		live(place, 6)
		Characters.Teleport(owner, CFrame.new(0, 3, 400))
		for index, player in people do
			Characters.Teleport(player, CFrame.new(3 * index, 3, 400))
		end
		live(place, 6)
		place.incidents = {}
		local ok, message = run(place, owner, `tornado {strength} me`)
		assert(ok, message)
		local held, blown, furthest, highest, thrown = {}, {}, {}, {}, {}
		place:module("Effects").Changed:Connect(function(player, name, isOn)
			if name == "Whirl" and isOn then
				held[player] = held[player] or Characters.Get(player).Root.Position
			elseif name == "Whirl" then
				thrown[player] = true
			elseif name == "Wind" and isOn then
				blown[player] = true
			end
		end)
		local function go(seconds)
			for _ = 1, seconds * 2 do
				live(place, 0.5)
				for player, from in held do
					local parts = Characters.Get(player)
					if parts then
						local way = parts.Root.Position - from
						furthest[player] =
							math.max(furthest[player] or 0, (way * Vector3.new(1, 0, 1)).Magnitude)
						highest[player] = math.max(highest[player] or 0, way.Y)
					end
				end
			end
		end
		-- It gets to where they were, and holds someone at least once more after that.
		go(9 + 5 + Force.Reach / 10 + 6)
		needClean(place, "in the middle of it")
		assert(next(blown), "nobody felt the wind")
		assert(next(thrown), "nobody was thrown")
		live(place, 2)
		go(1)
		for player in thrown do
			assert(furthest[player] > 0.5 * Force.Out, `{player.Name} only went {furthest[player]} studs`)
			assert(highest[player] > 0.5 * Force.Height, `{player.Name} only got {highest[player]} studs up`)
		end
		-- And when it ends in the middle of a hold.
		run(place, owner, "stoptornado")
		live(place, 10)
		needClean(place, "after the end")
		for _, player in place.world.game.Players:GetPlayers() do
			assert(player.Character.Humanoid.Health == 100, `{player.Name} was hurt`)
		end
	end)
end

test("nobody is blamed for walking with the wind of a sandstorm", function()
	math.randomseed(5)
	local place = open()
	local owner = join(place, "Olga", OWNER, NETS.good)
	-- What the wind declares has to be enough alone.
	place:module("AntiCheat.Movement.Movers").Read = function()
		return { Speed = 0, FreeAir = false, Lift = 0 }
	end
	for index, net in { "good", "far", "bad" } do
		join(place, `Person{index}`, 40 + index, NETS[net])
	end
	for index = 2, 4 do
		place.devices[index].isBusy = true
	end
	live(place, 6)
	place.incidents = {}
	local blown = {}
	place:module("Effects").Changed:Connect(function(player, name, isOn)
		if name == "Gale" and isOn then
			blown[player] = true
		end
	end)
	local ok, message = run(place, owner, "sandstorm extreme me 20")
	assert(ok, message)
	live(place, 17 + 20)
	needClean(place, "in the middle of it")
	assert(next(blown), "nobody felt the wind")
	run(place, owner, "stopsandstorm")
	live(place, 12)
	needClean(place, "after the end")
end)

test("nobody is blamed for floating without gravity", function()
	local place = open()
	local owner = join(place, "Olga", OWNER)
	local bob = join(place, "Bob", BOB)
	live(place, 6)
	run(place, owner, "gravity 0")
	local from = bob.Character.HumanoidRootPart.Position
	for index = 1, 300 do
		place.world
			:moveCharacter(bob, from + Vector3.new(0, math.min(index / 10, 20), index / 10))
			:step(FRAME)
	end
	needClean(place, "20 studs up")
end)

test("an effect that moves people can't be started without saying what it allows", function()
	local place = open()
	local bob = join(place, "Bob", BOB)
	local Effects = place:module("Effects")
	for _, name in { "Fly", "Noclip", "Launch", "Conga", "Slippery" } do
		local ok, problem = pcall(Effects.StartOnClient, bob, name)
		assert(not ok and string.find(problem, "what it allows"), `{name} started: {problem}`)
		assert(not Effects.Has(bob, name))
	end
	assert(Effects.StartOnClient(bob, "Sparkle"), "one that moves nobody")
end)

------------------------------------------------------------------------------------------- a real cheat

test("somebody who flies and speeds is put back, reported and not kicked, and nobody else is", function()
	math.randomseed(7)
	local place = open()
	local world = place.world
	local owner = join(place, "Olga", OWNER, NETS.good, true)
	join(place, "Bob", BOB, NETS.bad, true)
	local eve = place:join("Eve", { UserId = ANN })
	live(place, 7)
	-- What she was allowed before doesn't cover what comes later.
	run(place, owner, "fly eve 100")
	live(place, 1)
	run(place, owner, "unfly eve")
	live(place, 5)
	local position = eve.Character.HumanoidRootPart.Position
	local wentBack = 0
	for index = 1, 40 * 30 do
		local root = eve.Character:FindFirstChild("HumanoidRootPart")
		if root and not root.Anchored then
			if (root.Position - position).Magnitude > 2 then
				wentBack += 1
			end
			position = root.Position + Vector3.new(0, if index < 600 then 0.5 else 0, 40 * FRAME)
			world:moveCharacter(eve, position)
			position = root.Position
		end
		live(place, FRAME)
	end
	local found = 0
	for _, incident in place.incidents do
		assert(incident.Player == eve, `{incident.Player.Name} was blamed for {incident.Check}`)
		found += 1
	end
	assert(found >= 3, `only {found} incidents`)
	assert(wentBack > 0, "she was never put back")
	local total, families = 0, nil
	local summary = place:module("AntiCheat.Score").Get(eve)
	total, families = summary.Total, summary.Families
	assert(total >= 30, `she has {total} points`)
	for family, points in families do
		assert(family == "Movement" or points == 0, family)
	end
	assert(#place:module("Log").Read("anticheat", 10) > 0, "staff weren't told")
	assert(eve.Parent, "one kind of sign isn't enough for a kick")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- API.AntiCheat

local function openForScripts(options)
	local place = open(options)
	local api = place.world:require(place.world.root.proxy.API)
	local owner = join(place, "Olga", OWNER)
	local bob = join(place, "Bob", BOB)
	live(place, 6)
	return place, api, owner, bob
end

--- Moves somebody over the ground without them walking there.
local function dash(place, player, speed: number, seconds: number)
	local from = player.Character.HumanoidRootPart.Position
	for index = 1, math.ceil(seconds / FRAME) do
		place.world:moveCharacter(player, from + Vector3.new(0, 0, index * speed * FRAME)):step(FRAME)
	end
end

test("a script can announce a dash, a teleport and a pause", function()
	local place, api, owner, bob = openForScripts()
	table.clear(place.devices)
	api.AntiCheat.Expect(bob, 3, { Speed = 60 })
	dash(place, bob, 55, 2)
	needClean(place, "a dash that was expected")

	assert(api.AntiCheat.Teleport(bob, CFrame.new(300, 3, -900)))
	assert((bob.Character.HumanoidRootPart.Position - Vector3.new(300, 3, -900)).Magnitude < 5)
	place.world:run(3)
	needClean(place, "a teleport")

	api.AntiCheat.Pause(bob, 5, "Intro\nscene")
	local allowed = place:module("AntiCheat.Movement").Describe(bob)
	assert(string.find(table.concat(allowed, "; "), "Intro scene", 1, true), table.concat(allowed, "; "))
	dash(place, bob, 200, 3)
	needClean(place, "a pause")
	assert(run(place, owner, "why bob"))

	place.world:run(10)
	dash(place, bob, 55, 6)
	assert(place:count("Speed", bob) > 0, "the same dash without a word")
end)

test("a script can't allow more than the longest time, or by mistake", function()
	local place, api, _, bob = openForScripts()
	local Allowances = place:module("AntiCheat.Movement.Allowances")
	local clock = place.world:env().os.clock
	table.clear(place.devices)
	api.AntiCheat.Expect(bob, 1000, { Speed = 60 })
	place.world:run(29, 0.1)
	assert(Allowances.Get(bob, clock()).Speed == 60)
	-- What they did last still has to arrive.
	place.world:run(3, 0.1)
	assert(Allowances.Get(bob, clock()).Speed == 0, "still allowed after 32 seconds")
	api.AntiCheat.Pause(bob, 1000, "Forever")
	place.world:run(59, 0.1)
	assert(Allowances.Get(bob, clock()).Any)
	place.world:run(5, 0.1)
	assert(not Allowances.Get(bob, clock()).Any, "still allowed after 64 seconds")

	-- Asking all the time neither ends sooner nor piles up.
	for index = 1, 200 do
		api.AntiCheat.Expect(bob, 5, { Speed = 60 + index % 2 })
		place.world:step()
	end
	assert(#Allowances.Describe(bob, clock()) <= 4, "one entry for each time")
	place.world:run(4, 0.1)
	assert(Allowances.Get(bob, clock()).Speed == 61)
	place.world:run(4, 0.1)
	assert(Allowances.Get(bob, clock()).Speed == 0)

	local nan = 0 / 0
	for name, call in
		{
			["no player"] = function()
				api.AntiCheat.Expect("Bob", 1, { Speed = 60 })
			end,
			["no limits"] = function()
				api.AntiCheat.Expect(bob, 1, {})
			end,
			["an unknown limit"] = function()
				api.AntiCheat.Expect(bob, 1, { speed = 60 })
			end,
			["a limit that is no number"] = function()
				api.AntiCheat.Expect(bob, 1, { Speed = nan })
			end,
			["endless seconds"] = function()
				api.AntiCheat.Pause(bob, math.huge, "Forever")
			end,
			["no reason"] = function()
				api.AntiCheat.Pause(bob, 5, "  ")
			end,
			["an unknown normal"] = function()
				api.AntiCheat.SetNormal({ WalkSpeed = 24 })
			end,
			["points below 0"] = function()
				api.AntiCheat.Report(bob, "sold an item twice", -5)
			end,
			["numbers that are none"] = function()
				api.AntiCheat.Report(bob, "sold an item twice", 5, { "4" })
			end,
			["a decider that is none"] = function()
				api.AntiCheat.SetDecider(true)
			end,
		}
	do
		assert(not pcall(call), `{name} was accepted`)
	end
	assert(not Allowances.Get(bob, clock()).Any)
end)

test("a sprint script that SetNormal tells of is normal", function()
	local place, api, _, bob = openForScripts()
	table.clear(place.devices)
	api.AntiCheat.SetNormal({ Speed = 28 })
	dash(place, bob, 28, 20)
	needClean(place, "sprinting")
	dash(place, bob, 50, 5)
	assert(place:count("Speed", bob) > 0, "faster than the sprint")
end)

test("a script's reports count, up to a limit, and it hears of what is found", function()
	local place, api, owner, bob = openForScripts()
	local heard = {}
	api.AntiCheat.Detected:Connect(function(player, check, points)
		table.insert(heard, { player, check, points })
	end)
	assert(api.AntiCheat.GetScore(bob) == 0)
	assert(api.AntiCheat.Report(bob, "sold an item twice", 500, { 4, 250 }))
	local total, families = api.AntiCheat.GetScore(bob)
	assert(total > 29 and total <= 30, total)
	assert(families.Developer == total, "in another family")
	place.world:run(0.1)
	assert(#heard == 1 and heard[1][1] == bob and heard[1][2] == "Report" and heard[1][3] == 30)
	place.world:run(2)
	local told = place:module("Log").Read("anticheat", 1)[1]
	assert(told and string.find(told.Text, "sold an item twice (4, 250)", 1, true), told and told.Text)
	assert(run(place, owner, "acclear bob"))
	assert(api.AntiCheat.GetScore(bob) == 0)
end)

test("a decider can stop a kick", function()
	local place, api, _, bob = openForScripts()
	local asked = {}
	api.AntiCheat.SetDecider(function(player, action, why)
		table.insert(asked, { player, action, why })
		return false
	end)
	local Actions = place:module("AntiCheat.Actions")
	assert(not place.world:await(Actions.Kick, bob, "K-10"))
	assert(bob.Parent, "gone although the decider said no")
	assert(#asked == 1 and asked[1][1] == bob and asked[1][2] == "kick", "not asked")
end)

test("scripts hear when effects start and end", function()
	local place, api, owner, bob = openForScripts()
	local heard = {}
	api.EffectChanged:Connect(function(player, name, isOn)
		table.insert(heard, `{player.Name} {name} {isOn} {api.HasEffect(player, name)}`)
	end)
	run(place, owner, "fly bob")
	run(place, owner, "unfly bob")
	place.world:run(0.1)
	local text = table.concat(heard, ", ")
	assert(text == "Bob Fly true true, Bob Fly false false", text)
end)

test("the examples in docs/ANTICHEAT.md run as they are written there", function()
	local place, _, _, bob = openForScripts()
	table.clear(place.devices)
	local world = place.world
	local workspace, storage = world.game.Workspace, world.game.ReplicatedStorage
	local function part(name: string, position)
		return create(world, "Part", {
			Name = name,
			Anchored = true,
			CanCollide = false,
			Size = Vector3.new(10, 2, 10),
			Position = position,
			Parent = workspace,
		})
	end
	local buy = create(world, "RemoteEvent", { Name = "Buy", Parent = storage })
	create(world, "RemoteEvent", { Name = "SwordHit", Parent = storage })
	part("Shop", bob.Character.HumanoidRootPart.Position)
	part("Arena", Vector3.new(-600, 0, 600))
	part("Lava", Vector3.new(600, 0, 600))
	create(world, "ProximityPrompt", { Parent = part("Chest", Vector3.new(500, 0, 500)) })

	local count = 0
	for example in string.gmatch(fs.readFile("docs/ANTICHEAT.md"), "\n```lua\n(.-)\n```") do
		-- The other one is a line of Keystone's own.
		if string.find(example, "Keystone.API", 1, true) then
			world:execute(example)
			count += 1
		end
	end
	assert(count == 6, `{count} examples`)
	world:run(0.5)
	world:fireRemote(bob, buy, "Sword", 3)
	world:fireRemote(bob, buy, "Sword", 3.5)
	world:run(0.5)
	local bought = 0
	for _, entry in world.output do
		bought += if string.find(entry.message, "Bob buys 3 Sword", 1, true) then 1 else 0
	end
	assert(bought == 1, `bought {bought} times`)
	bob.Character:PivotTo(CFrame.new(600, 3, 600))
	world:run(1)
	assert(bob.Character.Humanoid.Health < 80, "the lava doesn't hurt")
	world:assertNoErrors()
end)

test("it can all be turned off, and the rest works without it", function()
	local place, api, owner, bob = openForScripts({
		configure = function(config)
			config.AntiCheat.Enabled = false
		end,
	})
	table.clear(place.devices)
	dash(place, bob, 200, 5)
	api.AntiCheat.Expect(bob, 5, { Speed = 60 })
	api.AntiCheat.Pause(bob, 5, "Scene")
	assert(api.AntiCheat.Teleport(bob, CFrame.new(0, 3, 0)))
	assert(run(place, owner, "fly bob"))
	needClean(place, "turned off")

	-- Guard's rules belong to the game, not to the anti-cheat.
	local remote =
		create(place.world, "RemoteEvent", { Name = "Buy", Parent = place.world.game.ReplicatedStorage })
	local calls = 0
	place.world:await(function()
		api.Guard.Remote(remote, { Args = { "integer" } }, function()
			calls += 1
		end)
	end)
	place.world:fireRemote(bob, remote, 0 / 0)
	place.world:fireRemote(bob, remote, 3)
	place.world:run(0.2)
	assert(calls == 1, `{calls} calls went through`)
end)

Harness.finish()
