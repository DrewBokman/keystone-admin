--[[
	;army: two armies of bots in Services/Army, the field they fight on and what they wear. What devices draw of bots is in Horde.spec,
	and how it looks and feels has to be seen in Studio.
]]

local G = require("./GamesWorld")
local Harness = require("./Harness")

local CFrame, Vector3 = G.CFrame, G.Vector3
local Color3 = Harness.types.Color3
local test, expect, says = G.test, G.expect, G.says
local start, server, run, try, put = G.start, G.server, G.run, G.try, G.put

local RED, BLUE = Color3.fromRGB(226, 72, 72), Color3.fromRGB(65, 125, 235)

local function wall(world, position, size, more)
	local properties = {
		Name = "Wall",
		Anchored = true,
		Size = size,
		CFrame = CFrame.new(position),
		Parent = world.game.Workspace,
	}
	for name, value in more or {} do
		properties[name] = value
	end
	return G.create(world, "Part", properties)
end

--- What the service calls the battle, for looking into it.
local function battleOf(world)
	return server(world, "Services.Army").Look()
end

--- Lets time pass until something is so. Returns the seconds that it took, or nil.
local function waitFor(world, seconds, isSo)
	for passed = 1, seconds * 10 do
		world:run(0.1)
		if isSo() then
			return passed / 10
		end
	end
	return nil
end

--- What is told to people from now on, by kind.
local function listen(world, kind)
	local list = {}
	local Network = server(world, "Network")
	local push = Network.Push
	Network.Push = function(player, what, data)
		if what == kind then
			table.insert(list, { Player = player, Data = data })
		end
		return push(player, what, data)
	end
	return list
end

--- The names of sounds from now on.
local function hear(world)
	local list = {}
	local Sounds = server(world, "Services.Sounds")
	local at = Sounds.At
	Sounds.At = function(name, place)
		table.insert(list, name)
		return at(name, place)
	end
	return list
end

test("two armies stand in ranks, charge at the horn, fight until one wins, and are gone", function()
	local world, people = start()
	local Bots = server(world, "Services.Bots")
	local heard, told = hear(world), listen(world, "toast")
	put(people.bob, 30, -500)
	local health = people.bob.Character.Humanoid.Health
	expect(
		run(world, people.owner, "army red blue 30"),
		"Red and Blue fight next to Owner, 30 soldiers on each side.",
		"the answer"
	)
	local battle = battleOf(world)
	expect(Bots.Count(), 60, "how many soldiers there are")
	expect(#battle.Up[1], 30, "the first army")
	local field = battle.Field
	local owner = people.owner.Character.HumanoidRootPart
	-- In front of whoever looks at them, one army on the left and one on the right.
	assert(
		(field.Middle - owner.Position).Unit:Dot(owner.CFrame.LookVector) > 0.9,
		"the field isn't in front of them"
	)
	local ranks = {}
	for side, list in battle.Up do
		for _, bot in list do
			local along = (bot.Legs.Place - field.Middle):Dot(field.Along)
			assert(if side == 1 then along < -20 else along > 20, `one of side {side} stands at {along}`)
			assert(
				owner.CFrame:PointToObjectSpace(bot.Legs.Place).X * (side - 1.5) > 0,
				"the sides are swapped"
			)
			ranks[math.round(along * 10)] = (ranks[math.round(along * 10)] or 0) + 1
			local facing = Vector3.new(-math.sin(bot.Legs.Facing), 0, -math.cos(bot.Legs.Facing))
			assert(
				facing:Dot(field.Along) * (if side == 1 then 1 else -1) > 0.95,
				"one doesn't look at the others"
			)
		end
	end
	for along, count in ranks do
		assert(count >= 3, `only {count} are in the rank at {along / 10}`)
	end
	local before = {}
	for _, list in battle.Up do
		for _, bot in list do
			before[bot] = bot.Legs.Place
		end
	end
	world:run(2.5)
	for bot, place in before do
		assert((bot.Legs.Place - place).Magnitude < 0.1, "one moves before the charge")
	end
	assert(table.find(heard, "WarHorn"), "no horn sounds")
	world:run(4)
	assert(table.find(heard, "BattleCry"), "nobody shouts")
	local moved = 0
	for bot, place in before do
		moved += if bot.Legs and (bot.Legs.Place - place).Magnitude > 12 then 1 else 0
	end
	assert(moved > 50, `only {moved} have charged`)
	local took = waitFor(world, 60, function()
		return battle.Phase == "cheers"
	end)
	assert(took and took > 4, `the fight took {took} seconds`)
	assert(table.find(heard, "SwordClash"), "no swords are heard")
	assert(battle.Winner, "nobody has won")
	expect(#battle.Up[3 - battle.Winner], 0, "how many of the others still stand")
	-- Those who are near see it on the banner, see Battle.spec.
	local said = told[#told].Data
	for _, one in told do
		assert(one.Player ~= people.bob, "Bob is told although he sees it")
	end
	expect(said.Title, if battle.Winner == 1 then "Red wins" else "Blue wins", "what people are told")
	expect(said.Text, `{#battle.Up[battle.Winner]} of 30 are still standing.`, "how many are left")
	world:run(8.5)
	expect(Bots.Count(), 0, "how many soldiers are left")
	expect(server(world, "Services.Army").IsOn(), false, "whether there still is a battle")
	expect(people.bob.Character.Humanoid.Health, health, "Bob's health")
	-- And again.
	run(world, people.owner, "army green #112233 5")
	world:assertNoErrors()
end)

test(
	"nothing is sent about those who stand or fight on the spot, and a thousand fit into the budget",
	function()
		local world, people = start()
		local Bots = server(world, "Services.Bots")
		run(world, people.owner, "army red blue 500")
		local battle = battleOf(world)
		expect(Bots.Count(), 1000, "how many soldiers there are")
		local Sender = server(world, "Services.Bots.Sender")
		local sent = 0
		local before = Sender.Put
		Sender.Put = function(entry)
			sent += 1
			return before(entry)
		end
		world:run(1)
		expect(sent, 0, "what is said about those who only stand there")
		-- What goes to each of six people besides that: sounds and who is gone. Nobody here reads it.
		local pushes = 0
		server(world, "Network").Push = function()
			pushes += 1
		end
		local rays = server(world, "Services.Bots.Rays")
		local total = rays.Total
		local worst, steps = 0, 0
		local began = os.clock()
		while battle.Phase ~= "cheers" and steps < 900 do
			local at = os.clock()
			world:run(0.1)
			steps += 1
			worst = math.max(worst, os.clock() - at)
		end
		-- Seconds of this machine, with all of the harness, so only a hint.
		local each = (os.clock() - began) / steps * 1000
		print(
			`        a battle of {steps / 10} s: {math.round(each)} ms for each tick of 100 ms, {math.round(
				worst * 1000
			)} at most, {rays.Total - total} rays, {math.round(pushes / 6 / steps * 10)} messages a second`
		)
		expect(battle.Phase, "cheers", "whether it is over in time")
		assert(
			pushes / 6 / (steps / 10) < 15,
			`{pushes / 6 / (steps / 10)} messages go to each device in a second`
		)
		assert(rays.Total - total < 2000, `{rays.Total - total} rays were needed`)
		world:assertNoErrors()
	end
)

test(
	"nobody runs through a wall or into deadly water, and the armies fight somewhere else if there is no place",
	function()
		local world, people = start()
		-- In front of the owner is a lake, and a wall with a gap stands on the side.
		wall(world, Vector3.new(0, 0.2, -590), Vector3.new(150, 0.5, 150), {
			Material = Harness.types.Enum.Material.CrackedLava,
			Name = "Lava",
		})
		put(people.owner, 0, -500)
		run(world, people.owner, "army red blue 20")
		local battle = battleOf(world)
		waitFor(world, 60, function()
			for _, list in battle.Up do
				for _, bot in list do
					local place = bot.Legs.Place
					assert(math.abs(place.X) > 74 or place.Z > -516, `one is in the lava at {place}`)
				end
			end
			return battle.Phase == "cheers"
		end)
		run(world, people.owner, "stoparmy")
		-- Pillars and a long wall on the only free place.
		for index = -4, 4 do
			wall(world, Vector3.new(index * 14, 5, -440), Vector3.new(3, 12, 3))
		end
		run(world, people.owner, "army red blue 20")
		battle = battleOf(world)
		local spots = {}
		waitFor(world, 60, function()
			for _, list in battle.Up do
				for _, bot in list do
					local place = bot.Legs.Place
					for index = -4, 4 do
						local isIn = math.abs(place.X - index * 14) < 1.4 and math.abs(place.Z + 440) < 1.4
						assert(not isIn, `one is inside of a pillar at {place}`)
					end
					spots[bot] = place
				end
			end
			return battle.Phase == "cheers"
		end)
		expect(battle.Phase, "cheers", "whether anybody has won")
		world:assertNoErrors()
	end
)

test("they fight side by side with room for their swords, not in one heap", function()
	local world, people = start({ count = 1 })
	run(world, people.owner, "army red blue 60")
	local battle = battleOf(world)
	assert(
		waitFor(world, 15, function()
			return #battle.Up[1] + #battle.Up[2] < 116
		end),
		"they don't fight"
	)
	local field = battle.Field
	for second = 1, 6 do
		world:run(1)
		local places = {}
		for _, list in battle.Up do
			for _, bot in list do
				table.insert(places, bot.Legs.Place)
			end
		end
		local rooms, left, right = {}, math.huge, -math.huge
		for index, place in places do
			local least = math.huge
			for other, at in places do
				least = if other == index then least else math.min(least, (at - place).Magnitude)
			end
			table.insert(rooms, least)
			local across = (place - field.Middle):Dot(field.Across)
			left, right = math.min(left, across), math.max(right, across)
		end
		table.sort(rooms)
		local middle, tenth = rooms[#rooms // 2], rooms[math.max(#rooms // 10, 1)]
		assert(middle > 1.9, `half of them have {middle} studs of room after {second} s`)
		assert(tenth > 0.8, `a tenth of them have {tenth} studs of room after {second} s`)
		assert(right - left > 30, `the front is {right - left} studs wide after {second} s`)
	end
	assert(
		waitFor(world, 50, function()
			return battle.Phase == "cheers"
		end),
		"it takes too long"
	)
	world:assertNoErrors()
end)

test(
	"on a small roof there is no battle, and it says why, and on a narrow one there are more ranks",
	function()
		local world, people = start()
		wall(world, Vector3.new(0, 59, -500), Vector3.new(60, 2, 60))
		put(people.owner, 0, -500, 63)
		says(try(world, people.owner, "army red blue 50"), "There is no open place", "a battle on a roof")
		-- Too narrow for as wide a front as they like, so there are more ranks.
		wall(world, Vector3.new(0, 159, -502), Vector3.new(190, 2, 90))
		put(people.owner, 0, -463, 163)
		run(world, people.owner, "army red blue 90")
		expect(server(world, "Services.Bots").Count(), 180, "how many are on a long roof")
		run(world, people.owner, "stoparmy")
		put(people.owner, 5000, 5000, 63)
		says(try(world, people.owner, "army red blue 50"), "There is no ground below", "a battle in the air")
		expect(server(world, "Services.Army").IsOn(), false, "whether there is a battle")
		expect(server(world, "Services.Bots").Count(), 0, "how many soldiers there are")
		world:assertNoErrors()
	end
)

test("teams of the game fight in their colors, and red is the color unless a team is called that", function()
	local world, people = start()
	local Teams = world.game:GetService("Teams")
	local BrickColor = Harness.types.BrickColor
	G.create(world, "Team", { Name = "Police", TeamColor = BrickColor.new("Bright blue"), Parent = Teams })
	G.create(
		world,
		"Team",
		{ Name = "Red Barons", TeamColor = BrickColor.new("Bright green"), Parent = Teams }
	)
	says(try(world, people.owner, "army police police 5"), "tell the armies apart", "the same team twice")
	says(try(world, people.owner, "army red rubbish 5"), "the name of a team", "no color")
	expect(
		run(world, people.owner, "army pol red 5"),
		"Police and Red fight next to Owner, 5 soldiers on each side.",
		"the answer"
	)
	local sides = battleOf(world).Options.Sides
	expect(sides[1].Color, BrickColor.new("Bright blue").Color, "the color of the police")
	assert(math.abs(sides[2].Color.R - RED.R) < 0.01, "red isn't red")
	run(world, people.owner, "stoparmy")
	G.create(world, "Team", { Name = "Red", TeamColor = BrickColor.new("Bright orange"), Parent = Teams })
	run(world, people.owner, "army red #4080f0 5")
	sides = battleOf(world).Options.Sides
	expect(sides[1].Color, BrickColor.new("Bright orange").Color, "the color of the team Red")
	expect(sides[2].Name, "The second army", "an army of a color without a name")
	world:assertNoErrors()
end)

test(
	"soldiers wear the color of their side, a sword or a banner, and look like people who aren't hidden",
	function()
		local world, people = start()
		run(world, people.owner, "invisible bob")
		local Bots = server(world, "Services.Bots")
		local seen, make = {}, Bots.MakeLook
		Bots.MakeLook = function(player, gait, dress)
			seen[player or "nobody"] = true
			expect(gait, "soldier", "how they move")
			return make(player, gait, dress)
		end
		run(world, people.owner, "army red blue 30")
		local battle = battleOf(world)
		expect(seen[people.bob], nil, "whether anybody looks like Bob, who is invisible")
		assert(seen.nobody and #battle.Looks >= 4, "all look the same")
		local banners, held = 0, 0
		for _, list in battle.Up do
			for _, bot in list do
				local model = bot.Look.Body.Character
				local longest = 0
				for _, child in model:GetChildren() do
					if child:IsA("Accessory") and child:FindFirstChild("Handle") then
						longest = math.max(longest, child.Handle.Size.Z)
					end
					assert(not child:IsA("Shirt"), "somebody still has a shirt over the uniform")
				end
				assert(longest > 2.5, "one has nothing in its hand")
				-- Without an attachment that both have Roblox would hang it on top of the head.
				for _, child in model:GetChildren() do
					local own = child:IsA("Accessory")
						and child:FindFirstChild("Handle")
						and child.Handle:FindFirstChildOfClass("Attachment")
					local weld = own and child.Handle:FindFirstChild("AccessoryWeld")
					if weld and child.Handle.Size.Z > 2.5 then
						local hook = weld.Part0:FindFirstChild(own.Name)
						assert(hook, "nothing holds the sword in the hand")
						local off = (hook.WorldPosition - own.WorldPosition).Magnitude
						assert(off < 0.01, `it would move by {off}`)
						held += 1
					end
				end
				banners += if longest > 6 then 1 else 0
				local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
				local wanted = if bot.Own.Side == 1 then RED else BLUE
				assert(math.abs(torso.Color.R - wanted.R) < 0.01, "one wears the wrong color")
			end
		end
		expect(banners, 4, "how many have a banner")
		assert(held >= 60, `only {held} hold something that stays where it is`)
		world:assertNoErrors()
	end
)

test("they are stopped by stoparmy, by clearbots and in every phase, and leave nothing", function()
	local world, people = start()
	local Bots = server(world, "Services.Bots")
	says(try(world, people.owner, "stoparmy"), "No armies are fighting", "stopping nothing")
	for _, seconds in { 0, 3, 7, 12 } do
		run(world, people.owner, "army red blue 15")
		says(try(world, people.owner, "army red blue 15"), "fighting already", "a second battle")
		world:run(seconds)
		expect(run(world, people.owner, "stoparmy"), "The armies are gone.", "the answer")
		world:run(0.2)
		expect(Bots.Count(), 0, `how many are left after {seconds} seconds`)
	end
	for _, seconds in { 1, 9 } do
		run(world, people.owner, "army red blue 15")
		world:run(seconds)
		run(world, people.owner, "clearbots")
		world:run(0.3)
		expect(server(world, "Services.Army").IsOn(), false, "whether there is a battle after clearbots")
		expect(Bots.Count(), 0, "how many are left after clearbots")
	end
	-- While they get their looks, and while they line up.
	local Army = server(world, "Services.Army")
	for name, after in { MakeLook = 3, Enlist = 40 } do
		local before, calls = Bots[name], 0
		Bots[name] = function(...)
			calls += 1
			if calls == after then
				Army.Stop(people.owner)
			end
			return before(...)
		end
		says(try(world, people.owner, "army red blue 100"), "were stopped", `stopping them in {name}`)
		Bots[name] = before
		world:run(1)
	end
	expect(server(world, "Services.Army").IsOn(), false, "whether there is a battle that was stopped early")
	expect(Bots.Count(), 0, "how many came although it was stopped")
	world:assertNoErrors()
end)

test("who may do it, how many there can be, and nonsense", function()
	local world, people = start({
		configure = function(config)
			config.Limits.Bots = 60
		end,
	})
	expect(try(world, people.bob, "army red blue 5").Ok, false, "whether anybody can send armies")
	says(try(world, people.owner, "army red blue 31"), "at most", "more than there can be")
	for _, count in { "0", "1", "-5", "nan", "inf", "1e9", "2.5" } do
		expect(try(world, people.owner, `army red blue {count}`).Ok, false, `an army of {count}`)
	end
	expect(try(world, people.owner, "army red 5").Ok, false, "an army against a number")
	run(world, people.owner, "bot me 40")
	world:run(0.5)
	expect(
		run(world, people.owner, "army red blue 30"),
		"Red and Blue fight next to Owner, 10 soldiers on each side.",
		"with bots who are here already"
	)
	expect(server(world, "Services.Bots").Count(), 60, "how many bots there are")
	-- Whoever ranks lower can't stop them.
	says(try(world, people.admin, "stoparmy"), "ranks above you", "an admin who stops those of the owner")
	run(world, people.owner, "stoparmy")
	expect(server(world, "Services.Bots").Count(), 40, "whether the other bots stay")
	run(world, people.owner, "bot me 19")
	world:run(0.5)
	says(try(world, people.owner, "army red blue 5"), "too many bots", "without room")
	run(world, people.owner, "clearbots")
	run(world, people.owner, "invisible bob")
	says(try(world, people.owner, "army red blue 5 bob"), "invisible", "next to somebody who is invisible")
	world:assertNoErrors()
end)

test(
	"explosions throw them, whoever is thrown off the field comes back, and people who leave change nothing",
	function()
		local world, people = start()
		run(world, people.owner, "army red blue 20 bob")
		local battle = battleOf(world)
		local Bots, Copies = server(world, "Services.Bots"), server(world, "Services.Copies")
		local bot = battle.Up[1][1]
		world:run(1)
		-- As something would that carries it away.
		local field = battle.Field
		local away = field.Middle + field.Across * (field.Wide / 2 + 25) + Vector3.new(0, bot.Legs.Foot, 0)
		server(world, "Services.Bots.Legs").Reset(bot.Legs, away, 0)
		-- Or it could fall, or all be over, before it is back.
		server(world, "Services.Army").Blow = function()
			return 0, false
		end
		people.bob:Kick()
		world:run(9)
		assert(
			bot.IsOver or math.abs((bot.Legs.Place - field.Middle):Dot(field.Across)) < field.Wide / 2,
			`it is still at {bot.Legs and bot.Legs.Place}`
		)
		local up = #battle.Up[1]
		Copies.Hurt(bot.Copy, math.huge, Vector3.new(0, 40, 0))
		world:run(5)
		expect(bot.IsOver, true, "whether one that an explosion broke is gone")
		assert(#battle.Up[1] < up, "it still counts")
		assert(Bots.Count() < 40, "somebody takes its place")
		world:assertNoErrors()
	end
)

Harness.finish()
