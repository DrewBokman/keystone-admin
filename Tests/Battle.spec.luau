--!nocheck
--[[
	How hurt bots are, and how a battle goes, as devices show it: the bytes of Shared/BlowsWire, Services/Blows and Services/Army/Herald,
	and the effects Blows and Battle, with a real server and a real client. The battle itself is in Army.spec. How it looks has to be
	seen in Studio.
]]

local G = require("./GamesWorld")
local Harness = require("./Harness")
local HordeSender = require("./HordeSender")

local CFrame, Vector3 = G.CFrame, G.Vector3
local test, expect, near, says = G.test, G.expect, G.near, G.says
local start, server, run, try, put = G.start, G.server, G.run, G.try, G.put

local BLOWS, COUNTS = 2, 3

--- What of an effect a device has on the screen or in the world, or nil.
local function layerOf(world, client, name)
	return client:gui():FindFirstChild(Harness.nameOf(world, name))
end
local function anchorOf(world, client)
	local at = Harness.nameOf(world, "KeystoneBlows")
	return client:run(function()
		return world.game.Workspace:FindFirstChild(at)
	end)
end

--- The bars that can be seen: { Gui, Place, Share, Color, Clear }.
local function barsOf(world, client)
	local anchor = anchorOf(world, client)
	return client:run(function()
		local list = {}
		for _, gui in if anchor then anchor:GetChildren() else {} do
			if gui:IsA("BillboardGui") and gui.Enabled then
				table.insert(list, {
					Gui = gui,
					Place = gui.Adornee.Position,
					Share = gui.Track.Health.Size.X.Scale,
					Late = if gui.Track.Lost.Visible then gui.Track.Lost.Size.X.Scale else 0,
					Color = gui.Track.Health.BackgroundColor3,
					Clear = gui.Track.Health.BackgroundTransparency,
				})
			end
		end
		return list
	end)
end

--- The numbers that can be seen.
local function numbersOf(world, client)
	local layer = layerOf(world, client, "KeystoneBlowNumbers")
	return client:run(function()
		local list = {}
		for _, label in if layer then layer:GetChildren() else {} do
			if label:IsA("TextLabel") and label.Visible then
				table.insert(list, label)
			end
		end
		return list
	end)
end

local function bannerOf(world, client)
	local layer = layerOf(world, client, "KeystoneBattle")
	return layer and layer:FindFirstChild("Battle")
end

--- Listens to packets of one kind: a list of { Player, Packet, Bytes }, or drops some of them on the way.
local function tap(world, kind, loses)
	local Network, list = server(world, "Network"), {}
	local stream = Network.Stream
	Network.Stream = function(player, packet)
		if buffer.readu8(packet, 0) == kind then
			table.insert(list, { Player = player, Packet = packet, Bytes = buffer.len(packet) })
			if loses and loses() then
				return
			end
		end
		return stream(player, packet)
	end
	return list
end

local function battleOf(world)
	return server(world, "Services.Army").Look()
end

local function untilFight(world, more)
	local battle = battleOf(world)
	for _ = 1, 200 do
		if battle.Phase == "fights" then
			break
		end
		world:run(0.1)
	end
	expect(battle.Phase, "fights", "the phase")
	world:run(more or 0)
	return battle
end

--- A battle that a device watches from the side, right before it begins or some seconds later.
local function watch(count, seconds, options)
	local world, people = start(options)
	local client = world:bootClient(people.owner, options and options.device)
	world:run(1)
	run(world, people.owner, `army red blue {count}`)
	local battle = battleOf(world)
	HordeSender.look(
		world,
		client,
		battle.Field.Middle + battle.Field.Across * 25 + Vector3.new(0, 14, 0),
		battle.Field.Middle
	)
	if seconds then
		untilFight(world, seconds)
	end
	return world, people, client, battle
end

--- How much health each soldier has that isn't whole, by the id that devices know.
local function hurtOf(world, battle)
	local Bots, list = server(world, "Services.Bots"), {}
	for _, side in battle.Up do
		for _, bot in side do
			local health = Bots.HealthOf(bot)
			if health < 100 then
				list[Bots.ShownOf(bot).Id] = math.ceil(health)
			end
		end
	end
	return list
end

------------------------------------------------------------------------------------------ bytes

test("blows and counts come out of their bytes as they went in, and are no news of bots", function()
	local world = Harness.new({})
	local shared = world.root.proxy.Shared
	local Wire, HordeWire = world:require(shared.BlowsWire), world:require(shared.HordeWire)
	local list = {
		{ Id = 65535, Health = 100, Damage = 0, IsCritical = false },
		{ Id = 1, Health = 0, Damage = 95, IsCritical = true },
		{ Id = 300, Health = 0.2, Damage = 0.3, IsCritical = false },
		{ Id = 2, Health = 50, Damage = 1e9, IsCritical = false },
	}
	local packet = Wire.Blows(65536 + 7, list, 4)
	expect(buffer.len(packet), 3 + 4 * 4, "the bytes")
	expect(Wire.TickOf(packet), 7, "the tick")
	local got = {}
	Wire.Read(packet, function(blow)
		table.insert(got, table.clone(blow))
	end)
	expect(#got, 4, "how many blows")
	expect(got[1].Id, 65535, "an id")
	expect(got[1].Health, 100, "full health")
	expect(got[2].IsCritical, true, "whether it is critical")
	expect(got[2].Health, 0, "no health")
	expect(got[2].Damage, 95, "the damage")
	expect(got[3].Health, 1, "the health of somebody who is nearly gone")
	expect(got[3].Damage, 1, "a tiny blow")
	expect(got[4].Damage, 255, "a huge one")
	expect(HordeWire.Head(packet), nil, "whether that is news of bots")
	local counts = Wire.Counts(9, 500, 0)
	expect(HordeWire.Head(counts), nil, "whether counts are news of bots")
	expect(Wire.TickOf(counts), nil, "whether counts are blows")
	local id, first, second = Wire.ReadCounts(counts)
	assert(id == 9 and first == 500 and second == 0, "the counts are others")
	expect(Wire.ReadCounts(packet), nil, "whether blows are counts")
	for length = 0, 2 do
		expect(Wire.TickOf(buffer.create(length)), nil, `a packet of {length} bytes`)
	end
end)

test("with 500 against 500 and 40 people nobody gets 3 KB a second of it", function()
	local world, people = start()
	for index = 1, 35 do
		world:addPlayer({ Name = `Guest{index}`, UserId = 1000 + index })
	end
	run(world, people.owner, "army red blue 500")
	local battle = battleOf(world)
	local index = 0
	for _, player in world.game.Players:GetPlayers() do
		index += 1
		local angle, away = index * 2.4, index * 3
		player.Character:PivotTo(
			CFrame.new(battle.Field.Middle + Vector3.new(math.cos(angle) * away, 3, math.sin(angle) * away))
		)
	end
	untilFight(world, 1)
	-- Nobody's device runs here.
	local blows, counts = {}, {}
	local kinds = { [BLOWS] = blows, [COUNTS] = counts }
	server(world, "Network").Stream = function(player, packet)
		local list = kinds[buffer.readu8(packet, 0)]
		if list then
			list[player] = (list[player] or 0) + buffer.len(packet)
		end
	end
	world:run(4)
	expect(battle.Phase, "fights", "the phase")
	local most, total, served = 0, 0, 0
	for player, bytes in blows do
		local each = (bytes + (counts[player] or 0)) / 4
		most = math.max(most, each)
		total += each
		served += 1
	end
	print(
		`        {served} people get {math.round(total / served)} bytes a second, {math.round(most)} at most`
	)
	assert(served >= 38, `only {served} are told`)
	assert(most < 2048, `{most} bytes go to one of them in a second`)
	assert(total / served > 300, "they are told next to nothing")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- on a device

test(
	"whoever is hit gets a bar in the color of its side, numbers jump off, and nobody else has one",
	function()
		local world, _, client, battle = watch(15)
		expect(#barsOf(world, client), 0, "how many bars there are before anybody is hit")
		untilFight(world, 0)
		local Theme = client:require(Harness.tree(world).Client.Theme)
		local most, texts, instances = 0, 0, nil
		for _ = 1, 30 do
			world:run(0.1)
			local list = barsOf(world, client)
			local right = 0
			for _, bar in list do
				for index, side in battle.Options.Sides do
					if bar.Color == Theme.visible(side.Color) then
						right += index
					end
				end
				assert(bar.Share < 1, "somebody who is whole has a bar")
				assert(bar.Late == 0 or bar.Late > bar.Share, "the pale part is behind the other one")
			end
			assert(#list == 0 or right >= #list, "a bar has another color")
			most = math.max(most, #list)
			texts = math.max(texts, #numbersOf(world, client))
			local anchor, layer = anchorOf(world, client), layerOf(world, client, "KeystoneBlowNumbers")
			local now = #anchor:GetDescendants() + #layer:GetDescendants()
			instances = instances or now
			expect(now, instances, "how many instances there are during the fight")
		end
		assert(most >= 5 and most <= 30, `{most} bars at most`)
		assert(texts >= 2, `{texts} numbers at most`)
		world:assertNoErrors()
	end
)

test(
	"bars are right two seconds after a third of all packets got lost, and for whoever comes late",
	function()
		local world, people, client, battle = watch(12)
		local random = Harness.types.Random.new(5)
		tap(world, BLOWS, function()
			return random:NextNumber() < 0.34
		end)
		untilFight(world, 2.5)
		local late = world:bootClient(people.bob)
		put(people.bob, battle.Field.Middle.X, battle.Field.Middle.Z + 20)
		-- From now on nobody hits anybody.
		server(world, "Services.Army").Blow = function()
			return 0, false
		end
		HordeSender.look(world, late, battle.Field.Middle + Vector3.new(0, 14, 25), battle.Field.Middle)
		world:run(6)
		local hurt, count = {}, 0
		for _, health in hurtOf(world, battle) do
			hurt[health] = (hurt[health] or 0) + 1
			count += 1
		end
		assert(count >= 3, `only {count} are hurt`)
		for name, device in { ["who was there"] = client, ["who came late"] = late } do
			local left, bars = table.clone(hurt), barsOf(world, device)
			expect(#bars, count, `how many bars somebody sees {name}`)
			for _, bar in bars do
				local health = math.round(bar.Share * 100)
				assert((left[health] or 0) > 0, `somebody {name} sees {health} %, which nobody has`)
				left[health] -= 1
			end
		end
		world:assertNoErrors()
	end
)

test("no bar comes or goes while the camera turns, and only the nearest have one", function()
	local world, _, client, battle = watch(60)
	untilFight(world, 4)
	server(world, "Services.Army").Blow = function()
		return 0, false
	end
	-- Everybody stays where they are.
	battle.Troop.Think = function() end
	battle.Troop.Step = function(bot)
		return bot.Legs.Place, bot.Legs.Facing, 1
	end
	local Bots = server(world, "Services.Bots")
	for _, side in battle.Up do
		for _, bot in side do
			if Bots.HealthOf(bot) >= 100 then
				Bots.Hurt(bot, 30)
			end
		end
	end
	world:run(3)
	local first = barsOf(world, client)
	expect(#first, 30, "how many bars a computer has at first")
	local had = {}
	for _, bar in first do
		had[bar.Gui] = true
	end
	local eye, middle =
		battle.Field.Middle + battle.Field.Across * 25 + Vector3.new(0, 14, 0), battle.Field.Middle
	local changes = 0
	client:run(function()
		world.game.Workspace.CurrentCamera.Focus = CFrame.new(middle)
	end)
	world:run(1.5)
	table.clear(had)
	for _, bar in barsOf(world, client) do
		had[bar.Gui] = true
	end
	for step = 1, 24 do
		-- Around whoever it follows, which is what counts.
		local turn = CFrame.Angles(0, step * math.pi / 12, 0)
		HordeSender.look(world, client, middle + turn:VectorToWorldSpace(eye - middle), middle)
		world:run(0.1)
		local now = barsOf(world, client)
		for _, bar in now do
			if not had[bar.Gui] then
				changes += 1
				had[bar.Gui] = true
			end
		end
		changes += math.abs(#now - 30)
	end
	assert(changes <= 1, `{changes} bars came or went while it turned around once`)
	world:assertNoErrors()
end)

test("a phone has few bars and numbers, and with reduced motion nothing jumps", function()
	local world, _, client, battle = watch(40, nil, {
		device = { platform = "touch", viewport = Harness.types.Vector2.new(844, 390) },
	})
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	untilFight(world, 0)
	local most, texts, sizes = 0, 0, {}
	for _ = 1, 40 do
		world:run(0.1)
		most = math.max(most, #barsOf(world, client))
		local list = numbersOf(world, client)
		texts = math.max(texts, #list)
		for _, bar in barsOf(world, client) do
			sizes[bar.Gui.Track.UIScale.Scale] = true
			assert(bar.Late <= bar.Share, "a pale part runs after the health")
		end
	end
	assert(most >= 5 and most <= 15, `{most} bars on a phone`)
	assert(texts >= 1 and texts <= 7, `{texts} numbers on a phone`)
	expect(next(sizes), 1, "the size of a bar")
	expect(next(sizes, 1), nil, "another size of a bar")
	-- The banner fits between the buttons of Roblox.
	local banner = bannerOf(world, client)
	assert(banner.AbsoluteSize.X <= 844 - 300, `the banner is {banner.AbsoluteSize.X} wide`)
	assert(battle.Phase, "there is no battle")
	world:assertNoErrors()
end)

test(
	"whoever is hit jerks back around its feet and stands straight again, but not with reduced motion",
	function()
		local world, _, client, battle = watch(4)
		server(world, "Services.Army").Blow = function()
			return 0, false
		end
		local Bots = server(world, "Services.Bots")
		local Sight = client:require(Harness.tree(world).Client.Effects.Horde.Sight)
		local bot = battle.Up[1][1]
		world:run(0.5)
		local entry = client:run(Sight.Find, Bots.ShownOf(bot).Id)
		assert(entry and entry.Body, "the device doesn't draw it")
		local function lowest()
			local least, feet = 1, nil
			for _ = 1, 40 do
				world:step()
				local frame = entry.Body.Root.CFrame
				if frame.UpVector.Y < least then
					least = frame.UpVector.Y
					feet = frame * Vector3.new(0, -entry.Body.Look.Foot, 0)
				end
			end
			return least, feet
		end
		expect(lowest(), 1, "how straight it stands before")
		Bots.Hurt(bot, 10)
		local least, feet = lowest()
		assert(least < 0.985 and least > 0.9, `it leans to {least}`)
		near(
			feet,
			Vector3.new(entry.X, entry.Y + entry.Ground, entry.Z),
			0.02,
			"where its feet are meanwhile"
		)
		near(entry.Body.Root.CFrame.UpVector.Y, 1, 1e-4, "how straight it stands afterwards")
		expect(client:run(Sight.IsFlinching, entry, os.clock()), false, "whether that ever ends")
		client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		Bots.Hurt(bot, 10)
		expect(lowest(), 1, "how straight it stands with reduced motion")
		world:assertNoErrors()
	end
)

------------------------------------------------------------------------------------ what hurts

test(
	"tools show up, and scripts that hurt a soldier while something holds it, and whoever is beaten counts at once",
	function()
		local world, people = start()
		run(world, people.owner, "army red blue 10")
		local battle = untilFight(world, 0)
		put(people.owner, battle.Field.Middle.X, battle.Field.Middle.Z)
		server(world, "Services.Army").Blow = function()
			return 0, false
		end
		world:run(0.3)
		local Bots, Copies = server(world, "Services.Bots"), server(world, "Services.Copies")
		local Wire = world:require(world.root.proxy.Shared.BlowsWire)
		local packets = tap(world, BLOWS)
		local function heard(bot)
			local id, best = Bots.ShownOf(bot).Id, nil
			for _, one in packets do
				Wire.Read(one.Packet, function(blow)
					if blow.Id == id and blow.Damage > 0 then
						best = table.clone(blow)
					end
				end)
			end
			table.clear(packets)
			return best
		end
		local bot = battle.Up[1][1]
		-- What the tools of Keystone do.
		Copies.Hurt(bot.Copy, 35)
		world:run(0.2)
		local blow = heard(bot)
		expect(blow and blow.Damage, 35, "the damage of a tool")
		expect(blow.Health, 65, "what is left after it")
		-- A script of the experience only knows humanoids, so something has to hold its body first.
		local letGo = assert(Copies.Hold(bot.Copy, false, function() end), "it can't be held")
		bot.Copy.Parts.Humanoid.Health -= 20
		world:run(0.3)
		blow = heard(bot)
		expect(blow and blow.Damage, 20, "the damage of a script of the experience")
		letGo()
		world:run(1)
		near(Bots.HealthOf(bot), 45, 0.01, "what is left after that, and after its body is gone")
		local up = #battle.Up[1]
		Copies.Hurt(bot.Copy, math.huge)
		expect(#battle.Up[1], up - 1, "how many are standing right after it was blown up")
		world:run(0.2)
		world:assertNoErrors()
	end
)

test("a soldier has 100 health, two or three blows fell it, and it doesn't get better", function()
	local world, people = start()
	run(world, people.owner, "army red blue 10")
	local Army, Bots = server(world, "Services.Army"), server(world, "Services.Bots")
	local battle = battleOf(world)
	local bot = battle.Up[1][1]
	expect(Bots.HealthOf(bot), 100, "its health")
	local blows, criticals, total = 0, 0, 0
	for _ = 1, 3000 do
		local left = 100
		while left > 0 do
			local damage, isCritical = Army.Blow()
			assert(damage >= 10 and damage <= 95, `a blow of {damage}`)
			assert(not isCritical or damage >= 70, "a critical blow is weak")
			left -= damage
			blows += 1
			criticals += if isCritical then 1 else 0
		end
		total += 1
	end
	near(blows / total, 2.7, 0.15, "how many blows fell somebody")
	near(criticals / blows, 0.08, 0.02, "the share of critical blows")
	Bots.Hurt(bot, 60)
	server(world, "Services.Army").Blow = function()
		return 0, false
	end
	world:run(12)
	near(Bots.HealthOf(bot), 40, 0.01, "its health after 12 seconds")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- the banner

test("the banner has both armies, counts along, says who won, and goes", function()
	local world, people, client, battle = watch(10)
	world:run(1)
	local banner = bannerOf(world, client)
	assert(banner and banner.Visible, "there is no banner")
	local words = banner.Body.Words
	expect(words.First.Title.Text, "Red", "the first army")
	expect(words.Second.Title.Text, "Blue", "the second army")
	expect(words.First.Up.Text, "10", "how many are standing")
	expect(words.First.Count.Text, "of 10", "of how many")
	untilFight(world, 0)
	for _ = 1, 600 do
		if battle.Phase ~= "fights" then
			break
		end
		world:run(0.1)
	end
	world:run(2)
	assert(battle.Winner, "nobody has won")
	local winner, left = battle.Options.Sides[battle.Winner].Name, #battle.Up[battle.Winner]
	expect(banner.Body.Winner.Title.Text, winner, "who it says has won")
	assert(banner.Body.Winner.Wins.Visible, "it doesn't say that they have won")
	expect(banner.Body.Winner.Left.Text, `{left} of 10 still standing`, "how many are left")
	expect(words.Visible, false, "whether the names are still there")
	expect(#barsOf(world, client), 0, "how many bars there are once it is over")
	-- Somebody who comes now sees who won as well.
	local late = world:bootClient(people.bob)
	put(people.bob, battle.Field.Middle.X, battle.Field.Middle.Z)
	HordeSender.look(world, late, battle.Field.Middle + Vector3.new(0, 10, 30), battle.Field.Middle)
	world:run(1.5)
	expect(bannerOf(world, late).Body.Winner.Title.Text, winner, "who has won for somebody who comes late")
	world:run(9)
	for name, device in { ["who was there"] = client, ["who came late"] = late } do
		local gone = bannerOf(world, device)
		assert(not gone or not gone.Visible, `the banner stays for somebody {name}`)
	end
	world:run(40)
	for _, name in { "KeystoneBattle", "KeystoneBlowNumbers" } do
		expect(layerOf(world, client, name), nil, `{name} much later`)
	end
	expect(anchorOf(world, client), nil, "the bars much later")
	world:assertNoErrors()
end)

test("whoever is far away has no banner and is sent nothing of it, and only then is told who won", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	run(world, people.owner, "army red blue 5")
	local battle = battleOf(world)
	local field = battle.Field
	put(people.bob, field.Middle.X, field.Middle.Z + 280)
	put(people.eve, field.Middle.X, field.Middle.Z + 900)
	put(people.owner, field.Middle.X, field.Middle.Z + 900)
	put(people.mod, field.Middle.X, field.Middle.Z + 20)
	HordeSender.look(world, client, field.Middle + Vector3.new(0, 10, 290), field.Middle)
	local told, Network = {}, server(world, "Network")
	local push = Network.Push
	Network.Push = function(player, kind, data)
		if kind == "toast" then
			told[player] = data
		end
		return push(player, kind, data)
	end
	world:run(1)
	local packets = { tap(world, BLOWS), tap(world, COUNTS) }
	untilFight(world, 0)
	for _ = 1, 600 do
		if battle.Phase ~= "fights" then
			break
		end
		world:run(0.1)
	end
	local banner = bannerOf(world, client)
	assert(not banner or not banner.Visible, "somebody far away sees the banner")
	for _, list in packets do
		for _, one in list do
			assert(one.Player ~= people.eve and one.Player ~= people.owner, "somebody far away is told")
		end
	end
	assert(told[people.bob], "somebody who hears it isn't told who won")
	assert(told[people.owner], "whoever made it isn't told who won")
	expect(told[people.eve], nil, "what somebody is told who is far away")
	expect(told[people.mod], nil, "what somebody is told who sees the banner")
	world:assertNoErrors()
end)

test("nothing stays on the screen however it ends", function()
	local world, people, client = watch(12, 4)
	local endings = {
		function()
			run(world, people.owner, "stoparmy")
		end,
		function()
			run(world, people.owner, "clearbots")
		end,
		function()
			run(world, people.owner, "undo")
		end,
	}
	for index, finish in endings do
		if index > 1 then
			run(world, people.owner, "army red blue 12")
			untilFight(world, 4)
		end
		assert(#barsOf(world, client) > 0, `nobody has a bar before ending {index}`)
		assert(bannerOf(world, client).Visible, `there is no banner before ending {index}`)
		finish()
		world:run(1.2)
		expect(#barsOf(world, client), 0, `the bars after ending {index}`)
		expect(#numbersOf(world, client), 0, `the numbers after ending {index}`)
		local banner = bannerOf(world, client)
		assert(not banner or not banner.Visible, `the banner stays after ending {index}`)
		expect(server(world, "Services.Blows").Count(), 0, `who is told about after ending {index}`)
	end
	-- One that can't begin.
	put(people.owner, 5000, 5000, 63)
	says(try(world, people.owner, "army red blue 50"), "There is no ground below", "a battle in the air")
	world:run(0.5)
	local banner = bannerOf(world, client)
	assert(not banner or not banner.Visible, "a battle that didn't begin has a banner")
	world:assertNoErrors()
end)

test("zombies have the same bars, in one color", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	run(world, people.owner, "zombies me 20 2 now")
	world:run(0.5)
	-- A device is told of those around its camera.
	local root = G.rootOf(people.owner)
	HordeSender.look(world, client, root.Position + Vector3.new(0, 10, 20), root.Position)
	local view = G.viewOf(world, people.owner)
	world:run(view.Ends - world.game.Workspace:GetServerTimeNow() + 3)
	local Copies = server(world, "Services.Copies")
	local hit, nearby = 0, 0
	for _, copy in Copies.GetAll() do
		Copies.Hurt(copy, 40)
		hit += 1
		nearby += if (Copies.PlaceOf(copy) - root.Position).Magnitude < 60 then 1 else 0
	end
	assert(hit >= 5, `only {hit} zombies came`)
	world:run(0.6)
	expect(server(world, "Services.Blows").Count(), hit, "how many hurt zombies are told about")
	local bars = barsOf(world, client)
	assert(#bars >= math.min(nearby, 5), `{#bars} have a bar, and {nearby} are near`)
	for _, bar in bars do
		near(bar.Share, 0.6, 0.02, "the health of one")
	end
	world:assertNoErrors()
end)

test("a team with a long name fits on an upright phone, while they fight and when it has won", function()
	local world, people = start()
	local Teams, name = world.game:GetService("Teams"), "The Royal Guard of the Northern Kingdom"
	local red = Harness.types.BrickColor.new("Bright red")
	G.create(world, "Team", { Name = name, TeamColor = red, Parent = Teams })
	local client = world:bootClient(people.owner, {
		platform = "touch",
		viewport = Harness.types.Vector2.new(390, 844),
	})
	world:run(1)
	run(world, people.owner, `army "{name}" blue 8`)
	local battle = battleOf(world)
	HordeSender.look(world, client, battle.Field.Middle + Vector3.new(0, 14, 25), battle.Field.Middle)
	world:run(1)
	local body = bannerOf(world, client).Body
	local function fits(what, ...)
		local left, right = body.AbsolutePosition.X, body.AbsolutePosition.X + body.AbsoluteSize.X
		local last = left
		for _, label in { ... } do
			local from, to = label.AbsolutePosition.X, label.AbsolutePosition.X + label.AbsoluteSize.X
			assert(from >= last - 1 and to <= right + 1, `{what}: {label.Name} is from {from} to {to}`)
			last = to
		end
	end
	local first, second = body.Words.First, body.Words.Second
	fits("they fight", first.Title, first.Up, first.Count)
	fits("they fight", second.Up, second.Count, second.Title)
	untilFight(world, 0)
	-- Those with the long name win.
	local Bots = server(world, "Services.Bots")
	for _, bot in table.clone(battle.Up[2]) do
		Bots.Hurt(bot, 100)
	end
	for _ = 1, 600 do
		if battle.Phase ~= "fights" then
			break
		end
		world:run(0.1)
	end
	world:run(2)
	expect(battle.Winner, 1, "who has won")
	fits("it is over", body.Winner.Title, body.Winner.Wins, body.Winner.Left)
	expect(body.Winner.Wins.AbsoluteSize.X >= 30, true, "whether there is room for the word")
	world:assertNoErrors()
end)

test("the banner of a battle goes below the bar of a game, and back up when that is over", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	G.play(world, people, "tag all 3 classic now")
	run(world, people.owner, "army red blue 10")
	local battle = battleOf(world)
	HordeSender.look(world, client, battle.Field.Middle + Vector3.new(0, 14, 25), battle.Field.Middle)
	world:run(2)
	local banner = bannerOf(world, client)
	local bar = layerOf(world, client, "KeystoneGame"):FindFirstChild("Bar")
	assert(banner.Visible and bar.Visible, "one of them isn't there")
	local low = bar.AbsolutePosition.Y + bar.AbsoluteSize.Y
	assert(
		banner.AbsolutePosition.Y >= low + 26,
		`the banner is at {banner.AbsolutePosition.Y}, and the bar ends at {low}`
	)
	run(world, people.owner, "stopgame")
	for _ = 1, 300 do
		if not layerOf(world, client, "KeystoneGame") then
			break
		end
		world:run(0.1)
	end
	world:run(1)
	expect(banner.AbsolutePosition.Y, 8, "where the banner is after the game")
	world:assertNoErrors()
end)

test("somebody whose camera is far from their character sees the right numbers, or no banner", function()
	local world, people, client, battle = watch(12)
	local middle = battle.Field.Middle
	put(people.owner, middle.X + 330, middle.Z)
	world:run(1)
	HordeSender.look(world, client, middle + Vector3.new(0, 14, 25), middle)
	untilFight(world, 5)
	local banner = bannerOf(world, client)
	assert(banner.Visible, "there is no banner")
	server(world, "Services.Army").Blow = function()
		return 0, false
	end
	world:run(1.5)
	assert(#battle.Up[1] + #battle.Up[2] < 24, "nobody has fallen")
	expect(banner.Body.Words.First.Up.Text, tostring(#battle.Up[1]), "how many of the first army it shows")
	expect(banner.Body.Words.Second.Up.Text, tostring(#battle.Up[2]), "how many of the second army it shows")
	-- However far away they are, what counts is what the camera sees.
	put(people.owner, middle.X + 2000, middle.Z)
	world:run(6)
	expect(banner.Visible, true, "whether there is a banner where the camera is")
	HordeSender.look(
		world,
		client,
		Vector3.new(middle.X + 2000, 14, middle.Z + 25),
		Vector3.new(middle.X + 2000, 3, middle.Z)
	)
	world:run(6)
	expect(banner.Visible, false, "whether there is a banner without news")
	world:assertNoErrors()
end)

test("no number shows through a wall, but through a window", function()
	local world, _, client, battle = watch(6)
	server(world, "Services.Army").Blow = function()
		return 0, false
	end
	local Bots, field = server(world, "Services.Bots"), battle.Field
	local function most()
		for _, bot in battle.Up[1] do
			Bots.Hurt(bot, 10)
		end
		local count = 0
		for _ = 1, 5 do
			world:run(0.1)
			count = math.max(count, #numbersOf(world, client))
		end
		world:run(1.5)
		return count
	end
	-- Its device has to know them first.
	world:run(1)
	assert(most() >= 3, "there are no numbers without a wall")
	local wall = G.create(world, "Part", {
		Anchored = true,
		CanCollide = true,
		Size = Vector3.new(120, 120, 2),
		CFrame = CFrame.lookAt(field.Middle + field.Across * 20, field.Middle),
		Parent = world.game.Workspace,
	})
	world:run(0.2)
	expect(most(), 0, "how many numbers there are through a wall")
	wall.Transparency = 0.6
	world:run(0.2)
	assert(most() >= 3, "there are no numbers through a window")
	world:assertNoErrors()
end)

test(
	"bars are gone while something hides the interface, and follow a theme that only changes their color",
	function()
		local world, people, client, battle = watch(6)
		server(world, "Services.Army").Blow = function()
			return 0, false
		end
		for _, bot in battle.Up[1] do
			server(world, "Services.Bots").Hurt(bot, 30)
		end
		world:run(1)
		local layer, count = layerOf(world, client, "KeystoneBlowNumbers"), #barsOf(world, client)
		assert(count >= 3, `only {count} have a bar`)
		client:set(layer, "Enabled", false)
		world:run(0.1)
		expect(#barsOf(world, client), 0, "how many bars are on a photo")
		client:set(layer, "Enabled", true)
		world:run(0.1)
		expect(#barsOf(world, client), count, "how many bars there are after that")
		-- Bars in the usual color, as over zombies.
		local paints = {}
		for _, look in battle.Looks do
			table.insert(paints, { Look = look.Shown.Index })
		end
		server(world, "Network").Push(
			people.owner,
			"effectData",
			{ Name = "Blows", Data = { Paints = paints } }
		)
		local Client = Harness.tree(world).Client
		local Theme, Library = client:require(Client.Theme), client:require(Client.Theme.Library)
		local pink = Harness.types.Color3.new(1, 0, 1)
		client:run(function()
			local theme = table.clone(Library.load("Graphite"))
			theme.Tokens = table.clone(theme.Tokens)
			theme.Tokens.Colors = table.clone(theme.Tokens.Colors)
			theme.Tokens.Colors.Danger = pink
			Theme.apply(theme)
		end)
		world:run(2)
		for _, bar in barsOf(world, client) do
			expect(bar.Color, pink, "the color of a bar")
		end
		world:assertNoErrors()
	end
)

test("names of what it makes are hidden like all others", function()
	local world, people = start({ hidden = true })
	local client = world:bootClient(people.owner)
	run(world, people.owner, "army red blue 5")
	untilFight(world, 1)
	for _, name in { "KeystoneBattle", "KeystoneBlowNumbers" } do
		expect(client:gui():FindFirstChild(name), nil, `something called {name}`)
		local names = {}
		for _, child in client:gui():GetChildren() do
			table.insert(names, child.Name)
		end
		assert(layerOf(world, client, name), `{name} isn't there, but {table.concat(names, ", ")}`)
	end
	world:assertNoErrors()
end)

Harness.finish()
