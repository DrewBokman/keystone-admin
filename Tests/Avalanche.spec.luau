--[[
	Features/Avalanche/Server/Commands, Services/Surge/Land, Features/Avalanche/Shared/AvalancheTimeline and
	Features/Avalanche/Client/Effects/Avalanche with Effects/Surge/Buried. These check that it finds the slope and stays
	on the ground of it, that it has two sides, that people are pushed by its air, swept along, buried to the chest and
	get out again, who may do what, and that nothing is left over. What it looks like has to be seen in Studio.
]]

local BotMap = require("./BotMap")
local FloodMap = require("./FloodMap")
local Harness = require("./Harness")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test
local State = Enum.HumanoidStateType
local expect, put, refuse, succeed, told =
	ShowWorld.expect, ShowWorld.put, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told

local EFFECT, BASE = "Avalanche", "KeystoneAvalanche"

local function start(options)
	options = options or {}
	options.cooldowns = { "flood", "tsunami", "avalanche" }
	return ShowWorld.start(options)
end

local function timelineOf(world)
	return world:require(world.root.proxy.Features.Avalanche.Shared.AvalancheTimeline)
end

--- A hill to the east: its foot is at x = 120, its top 160 studs higher at x = 440.
local function hill(world)
	local long = math.sqrt(320 ^ 2 + 160 ^ 2)
	ShowWorld.create(world, "Part", {
		Name = "Hill",
		Anchored = true,
		Size = Vector3.new(long, 10, 700),
		CFrame = CFrame.new(280, 80, 0) * CFrame.Angles(0, 0, math.atan(0.5)) * CFrame.new(0, -5, 0),
		Parent = world.game.Workspace,
	})
	ShowWorld.create(world, "Part", {
		Name = "Top",
		Anchored = true,
		Size = Vector3.new(200, 10, 700),
		Position = Vector3.new(540, 155, 0),
		Parent = world.game.Workspace,
	})
end

local function avalanche(world, people, line, by)
	succeed(world, by or people.owner, line)
	local updates = told(world, people.owner, EFFECT)
	local params = updates[#updates].Params
	return params, timelineOf(world).surge(params)
end

------------------------------------------------------------------------------------- where it comes

test("it comes down the slope nearby, stays on its ground, and says so", function()
	local world, people = start({ build = hill })
	local message = succeed(world, people.owner, "avalanche")
	assert(string.find(message, "comes down the slope", 1, true), message)
	local updates = told(world, people.owner, EFFECT)
	local params = updates[1].Params
	local surge = timelineOf(world).surge(params)
	assert(surge.Frame.XVector.X < -0.9, `it runs towards {surge.Frame.XVector}`)
	assert(params.IsSlope and params.From < -400 and params.From > -480, `it begins at {params.From}`)
	assert(params.Slows < -90 and params.Slows > -150, `it gets slower at {params.Slows}`)
	for x = -400, 40, 20 do
		local place = surge.Frame * Vector3.new(x, 0, 0)
		local real = math.clamp((place.X - 120) * 0.5, 0, 160)
		local off = math.abs(surge.Ground(x, 0) - real)
		assert(off < 5, `the ground at {place.X} is {off} studs off`)
	end
	-- It gathers speed, as anything that slides does.
	local run = timelineOf(world).run(params)
	assert(run.Speed(5) < run.Speed(6) and run.Speed(6) < run.Speed(8), "it is fast at once")
	world:shutdown()
end)

test("houses are no ground, and without a slope it comes over flat ground and says so", function()
	local world, people = start({
		build = function(world)
			for _, x in { 60, 160 } do
				ShowWorld.create(world, "Part", {
					Name = "House",
					Anchored = true,
					Size = Vector3.new(30, 26, 30),
					Position = Vector3.new(x, 13, 0),
					Parent = world.game.Workspace,
				})
			end
		end,
	})
	succeed(
		world,
		people.owner,
		"avalanche 3 east",
		"comes over the ground from the east, since there is no slope there"
	)
	local updates = told(world, people.owner, EFFECT)
	local params = updates[1].Params
	local surge = timelineOf(world).surge(params)
	expect(params.IsSlope, false, "whether it is a slope")
	for x = -200, 0, 5 do
		assert(
			math.abs(surge.Ground(x, 0) - surge.Ground(0, 0)) < 0.5,
			`a house is a hill, {surge.Ground(x, 0)} high`
		)
	end
	succeed(world, people.owner, "stopavalanche", "The snow is gone.")
	succeed(world, people.owner, "avalanche", "since there is no slope nearby")
	world:shutdown()
end)

test("a slope with trees on it is still a slope", function()
	local world, people = start({
		build = function(world)
			hill(world)
			for x = 135, 435, 60 do
				for z = -300, 300, 25 do
					ShowWorld.create(world, "Part", {
						Name = "Pine",
						Anchored = true,
						Size = Vector3.new(10, 34, 10),
						Position = Vector3.new(x, (x - 120) / 2 + 15, z),
						Parent = world.game.Workspace,
					})
				end
			end
		end,
	})
	succeed(world, people.owner, "avalanche 3 east", "comes down the slope")
	local updates = told(world, people.owner, EFFECT)
	local from = updates[1].Params.From
	assert(from < -400, `it begins only at {from}`)
	world:shutdown()
end)

test("it is deep in the middle and nothing beside it, stops, lies there, and melts", function()
	local world, people = start()
	local before = 0
	for strength = 1, 5 do
		local params = avalanche(world, people, `avalanche {strength}`)
		-- The heaps are elsewhere each time, which would be more than the difference between two strengths.
		params.Seed = 7
		local surge = timelineOf(world).surge(params)
		local wide = surge.Wide
		local arrives = -surge.Since(0, 0, 0)
		assert(arrives > 9 and arrives < 24, `{strength} arrives after {arrives} seconds`)
		assert(surge.Over < 75, `{strength} takes {surge.Over} seconds`)
		assert(surge.Since(0, wide + 5, 40) < 0 and surge.Since(0, -wide - 5, 40) < 0, "it has no sides")
		assert(surge.At(0, wide).Crest < 0.15 * surge.At(0, 0).Crest, "its sides are as high as its middle")
		local lies, most = 0, 0
		for z = -30, 30, 3 do
			for x = -30, 20, 5 do
				local deep = surge.Level(x, z, 20, surge.Ebb - 1) - surge.Ground(x, z)
				lies += deep
				most = math.max(most, deep)
			end
		end
		lies /= 21 * 11
		assert(lies > before, `strength {strength} leaves no more snow than the one below`)
		assert(most < 5, `{most} studs of snow would bury somebody whole`)
		before = lies
		expect(surge.Stream(0, 0, 20, surge.Ebb - 1), 0, "how fast it is when it lies there")
		assert(surge.Level(0, 0, 40, surge.Gone) < surge.Ground(0, 0), "it hasn't melted when it is gone")
		succeed(world, people.owner, "stopavalanche")
	end
	assert(before > 3, `the strongest one leaves only {before} studs of snow`)
	world:shutdown()
end)

test("wrong words, the chat, no ground, and people without the permission are refused", function()
	local world, people = start({ floor = 300 })
	for _, line in { "avalanche 0", "avalanche 6", "avalanche nan", "avalanche 2 nobodyhere" } do
		local ok = ShowWorld.run(world, people.owner, line)
		assert(not ok, `"{line}" is accepted`)
	end
	refuse(world, people.bob, "avalanche", "")
	refuse(world, people.bob, "stopavalanche", "")
	refuse(world, people.admin, "avalanche 3 owner", "")
	world:chat(people.owner, ";avalanche 5")
	world:run(0.5)
	expect(#told(world, people.owner, EFFECT), 0, "the number of the strongest from the chat")
	put(people.owner, 1500, 1500, 500)
	refuse(world, people.owner, "avalanche", "There is no ground below you")
	world:shutdown()
end)

test("bots to the side of it aren't in danger, those in its way are", function()
	local world, people = start()
	local Dangers = world:require(world.root.proxy.Server.Services.Dangers)
	local _, surge = avalanche(world, people, "avalanche 2")
	world:run(-surge.Since(0, 0, 0) - 1.5)
	assert(Dangers.Find(surge.Frame.Position, 0), "nobody hears of it")
	expect(Dangers.Find(surge.Frame * Vector3.new(0, 0, 400), 0), nil, "a danger far beside it")
	-- They run to the side, and neither towards it nor ahead of it.
	local beside = surge.Frame * Vector3.new(0, 0, 30)
	local away = surge.Frame:VectorToObjectSpace(beside - Dangers.Find(beside, 0).Place)
	assert(away.Z > 25 and math.abs(away.X) < 2, `they run {away}`)
	world:run(surge.Ebb - surge.Warn)
	expect(Dangers.Find(surge.Frame.Position, 0), nil, "a danger when it has stopped")
	world:shutdown()
end)

------------------------------------------------------------------------------------------ in the snow

--- Somebody in the way of one that runs to +X, up to when it has stopped. Returns the map, their body and the surge.
local function caught(line, x, z)
	local map = FloodMap.new({ town = false, floor = 1400 })
	map.people.owner.Character:PivotTo(CFrame.lookAlong(Vector3.new(0, 3, 0), Vector3.new(-1, 0, 0)))
	local bob = map.join(map.people.bob, x or -20, z or 10)
	put(map.people.owner, 0, -400)
	return map, bob, map.show(line, EFFECT)
end

test(
	"it blows somebody forward, sweeps them along and buries them to the chest, and they dig themselves out",
	function()
		local map, bob, surge = caught("avalanche 3 west")
		-- It is for whoever runs it, who stands far away.
		map.world:shutdown()
		map = FloodMap.new({ town = false, floor = 1400 })
		bob = map.join(map.people.bob, -20, 10)
		put(map.people.owner, 0, 0)
		surge = map.show("avalanche 3 west", EFFECT)
		local arrives = map.arrival(bob.Root().Position)
		local before = bob.Root().Position.X
		map.liveTo(arrives - 1.2)
		assert(math.abs(bob.Root().Position.X - before) < 0.5, "something moves him before the air is there")
		map.liveTo(arrives - 0.05)
		assert(bob.Root().Position.X > before + 2, "the air ahead of it does nothing")
		local over = 1
		map.liveTo(surge.Ebb - 16.5, function()
			over = math.min(over, bob.Root().CFrame.UpVector.Y)
		end)
		assert(over < 0, `he is never turned over, only to {over}`)
		local place = bob.Root().Position
		assert(place.X > before + 30, `it only carries him to {place.X}`)
		-- Up to the chest: his feet are on the ground, and his head is out.
		local function buriedBy()
			local own = surge.Frame:PointToObjectSpace(bob.Root().Position)
			return surge.Level(own.X, own.Z, 20, map.now()) - own.Y
		end
		assert(math.abs(place.Y - 3) < 0.8, `he is {place.Y} up instead of on the ground`)
		assert(buriedBy() > -1.6 and buriedBy() < 2, `the snow is {buriedBy()} over his middle at {place}`)
		expect(bob.Player.Character.Humanoid:GetState(), State.Physics, "his state")
		expect(bob.Health(), 100, "his health")
		-- Nobody gets anywhere before they are out, and moving gets them out.
		bob.Walk(Vector3.new(0, 0, 1))
		map.live(1)
		assert((bob.Root().Position - place).Magnitude < 1, "he walks through the snow that holds him")
		map.live(6)
		assert(
			bob.Root().Position.Z > place.Z + 3,
			`he is still stuck after 7 seconds, at {bob.Root().Position}`
		)
		map.world:assertNoErrors()
		map.world:shutdown()
	end
)

test("doing nothing takes longer than digging, and somebody who helps makes it quicker", function()
	local seconds = {}
	for _, how in { "nothing", "digs", "helped" } do
		local map = FloodMap.new({ town = false, floor = 1400 })
		local bob = map.join(map.people.bob, -20, 10)
		put(map.people.owner, 0, 0)
		local surge = map.show("avalanche 4 west", EFFECT)
		map.liveTo(surge.Ebb - 16)
		local humanoid = bob.Player.Character.Humanoid
		expect(humanoid:GetState(), State.Physics, "his state when it has stopped")
		if how == "digs" then
			bob.Walk(Vector3.new(0, 0, 1))
		end
		local lasts = 0
		while humanoid:GetState() == State.Physics and lasts < 20 do
			if how == "helped" then
				local helper = map.people.mod.Character
				helper:PivotTo(CFrame.new(bob.Root().Position + Vector3.new(4, 1, 0)))
				helper.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(3, 0, 0)
			end
			map.live(0.1)
			lasts += 0.1
		end
		seconds[how] = lasts
		map.world:assertNoErrors()
		map.world:shutdown()
	end
	assert(seconds.nothing < 14, `whoever does nothing is stuck for {seconds.nothing} seconds`)
	assert(
		seconds.digs < 0.6 * seconds.nothing,
		`digging takes {seconds.digs}, and nothing {seconds.nothing}`
	)
	assert(seconds.helped < 0.6 * seconds.nothing, `with help it takes {seconds.helped}`)
end)

test("nobody hears of somebody invisible who walks around them", function()
	local map = FloodMap.new({ town = false, floor = 1400 })
	local bob = map.join(map.people.bob, -20, 10)
	put(map.people.owner, 0, 0)
	local surge = map.show("avalanche 4 west", EFFECT)
	map.liveTo(surge.Ebb - 16)
	local helper = map.people.mod.Character
	local function signs()
		local texts = {}
		for _ = 1, 12 do
			helper:PivotTo(CFrame.new(bob.Root().Position + Vector3.new(4, 1, 0)))
			helper.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(3, 0, 0)
			map.live(0.1)
			bob.Client:run(function()
				for _, one in bob.Player.PlayerGui:GetDescendants() do
					if one:IsA("TextLabel") then
						texts[one.Text] = true
					end
				end
			end)
		end
		return texts
	end
	succeed(map.world, map.people.mod, "invisible")
	local texts = signs()
	assert(texts["Buried. Move or jump to dig out"], "he isn't told what to do")
	assert(not texts["Somebody is digging you out"], "he hears of somebody whom nobody sees")
	succeed(map.world, map.people.mod, "visible")
	assert(signs()["Somebody is digging you out"], "he doesn't hear of somebody whom he sees")
	map.world:shutdown()
end)

test("whoever is in a hall that it runs over isn't touched", function()
	local map = FloodMap.new({
		town = false,
		floor = 1400,
		build = function(world)
			BotMap.part(world, "Roof", Vector3.new(0, 21, 0), Vector3.new(160, 2, 160))
			for _, side in { -1, 1 } do
				BotMap.part(world, "Side", Vector3.new(0, 10, 80 * side), Vector3.new(160, 20, 2))
				BotMap.part(world, "Side", Vector3.new(80 * side, 10, 0), Vector3.new(2, 20, 160))
			end
		end,
	})
	local bob = map.join(map.people.bob, 10, 10)
	put(map.people.owner, 100, 0)
	local surge = map.show("avalanche 4 west yes", EFFECT)
	local own = surge.Frame:PointToObjectSpace(Vector3.new(10, 0, 10))
	assert(surge.Ground(own.X, own.Z) > 15, "it doesn't run over the roof")
	map.liveTo(surge.Ebb - 10, function()
		local place = bob.Root().Position
		assert((place - Vector3.new(10, 3, 10)).Magnitude < 1, `it takes him to {place}`)
	end)
	expect(bob.Health(), 100, "his health")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("nobody hangs in the air when it stops, and whoever is over nothing is put back", function()
	for _, where in { "in the air", "at the edge", "over nothing" } do
		local map = FloodMap.new({
			town = false,
			floor = 1400,
			build = function(world)
				-- It ends 40 studs behind the middle.
				world.game.Workspace.Floor.Size = Vector3.new(740, 2, 1400)
				world.game.Workspace.Floor.Position = Vector3.new(-330, -1, 0)
			end,
		})
		local bob = map.join(map.people.bob, if where == "at the edge" then 20 else -60, 10)
		put(map.people.owner, 0, 0)
		local surge = map.show("avalanche 5 west", EFFECT)
		local stops = surge.Ebb - 17
		if where ~= "at the edge" then
			map.liveTo(stops - 1)
			-- As a slope or a bridge would have it, that ends below him.
			local place = if where == "in the air" then Vector3.new(0, 13, 10) else Vector3.new(60, 9, 10)
			bob.Player.Character:PivotTo(CFrame.new(place))
		end
		local lowest = math.huge
		map.liveTo(stops + 3, function()
			lowest = math.min(lowest, bob.Root().Position.Y)
		end)
		local place = bob.Root().Position
		assert(place.X < 40 and math.abs(place.Y - 3) < 1, `{where} he ends at {place}`)
		assert(lowest > -40, `{where} he falls to {lowest}`)
		expect(bob.Health(), 100, "his health")
		map.world:assertNoErrors()
		map.world:shutdown()
	end
end)

test("stopping it lifts nobody, also where the ground is lower than where it was started", function()
	local map = FloodMap.new({ town = false, floor = 1400, build = hill })
	put(map.people.owner, 260, 0, 71)
	local bob = map.join(map.people.bob, 200, 10, 41)
	map.show("avalanche 3 east", EFFECT)
	map.liveTo(map.arrival(bob.Root().Position) + 0.7)
	local before = bob.Root().Position.Y
	succeed(map.world, map.people.owner, "stopavalanche")
	map.live(2.5, function()
		local high = bob.Root().Position.Y - before
		assert(high < 2, `it lifts him {high} studs`)
	end)
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("running to the side gets somebody out of its way", function()
	local map = FloodMap.new({ town = false, floor = 1400 })
	local bob = map.join(map.people.bob, 0, 40)
	put(map.people.owner, 0, 0)
	local surge = map.show("avalanche 2 west", EFFECT)
	bob.Walk(Vector3.new(0, 0, 1))
	local arrives = -surge.Since(0, 0, 0)
	map.liveTo(arrives + 6)
	assert(bob.Root().Position.X < 4, `it got him, and he is at {bob.Root().Position}`)
	assert(bob.Player.Character.Humanoid:GetState() ~= State.Physics, "he is stuck")
	map.world:shutdown()
end)

test("whoever is stuck when it is stopped is free at once, and so is whoever dies in it", function()
	for _, how in { "stopped", "dead" } do
		local map = FloodMap.new({ town = false, floor = 1400 })
		local bob = map.join(map.people.bob, -20, 10)
		put(map.people.owner, 0, 0)
		local surge = map.show("avalanche 4 west", EFFECT)
		map.liveTo(surge.Ebb - 16)
		if how == "stopped" then
			succeed(map.world, map.people.owner, "stopavalanche")
			map.live(2.5)
			local mover = bob.Movers()
			assert(not mover or not mover.Enabled, "something still holds him")
			assert(bob.Player.Character.Humanoid:GetState() ~= State.Physics, "he is still stuck")
		else
			bob.Player.Character.Humanoid.Health = 0
			map.live(surge.Over - map.now() + 1)
		end
		map.world:assertNoErrors()
		map.world:shutdown()
	end
end)

test("with deadly it hurts whoever ranks lower, and god mode and force fields protect", function()
	local map = FloodMap.new({ town = false, floor = 1400 })
	local bob = map.join(map.people.bob, -20, 10)
	put(map.people.owner, 0, 0)
	put(map.people.other, -20, 20)
	put(map.people.mod, -20, 0)
	succeed(map.world, map.people.owner, "god mod")
	put(map.people.admin, 0, 0)
	map.show("avalanche 4 west yes", EFFECT, map.people.admin)
	map.liveTo(map.arrival(bob.Root().Position) + 1.5)
	assert(bob.Health() < 95 and bob.Health() > 10, `it leaves him {bob.Health()} health`)
	expect(ShowWorld.health(map.people.other), 100, "the health of another admin")
	assert(ShowWorld.health(map.people.mod) >= 100, "god mode doesn't protect")
	map.world:assertNoErrors()
	map.world:shutdown()
end)

test("a clone is swept along as well, and stands there afterwards", function()
	local world, people = start()
	local copy = ShowWorld.clone(world, people.owner, people.bob, 0, 0)
	local before = copy.HumanoidRootPart.Position
	local _, surge = avalanche(world, people, "avalanche 3")
	ShowWorld.flow(world, { copy }, -surge.Since(0, 0, 0) + 5)
	assert((copy.HumanoidRootPart.Position - before).Magnitude > 25, "nothing happens to it")
	ShowWorld.flow(world, { copy }, surge.Gone + 3 + surge.Since(0, 0, 0) - 5)
	assert(copy.Parent and copy.HumanoidRootPart.Position.Y < 6, "it doesn't stand on the ground")
	world:assertNoErrors()
	world:shutdown()
end)

test("a clone stands in the snow when it has stopped, and digs itself out", function()
	local world, people = start()
	local copy = ShowWorld.clone(world, people.owner, people.bob, 0, 0)
	local _, surge = avalanche(world, people, "avalanche 5")
	ShowWorld.flow(world, { copy }, surge.Ebb - 14)
	local root = copy.HumanoidRootPart
	for _ = 1, 9 do
		assert(root.CFrame.UpVector.Y > 0.95, "it lies on top of the snow")
		assert(math.abs(root.Position.Y - 3) < 0.3, `it stands {root.Position.Y} high`)
		ShowWorld.flow(world, { copy }, 1)
	end
	expect(root:FindFirstChildWhichIsA("AlignPosition", true), nil, "what holds it, long after it stopped")
	world:assertNoErrors()
	world:shutdown()
end)

----------------------------------------------------------------------------------------- devices

test("a device leaves nothing behind, whether it ends by itself or is stopped at any moment", function()
	local world, people = start({ build = hill })
	local client = world:bootClient(people.owner)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	for _, lasts in { 2.5, 9, 24, 40 } do
		avalanche(world, people, "avalanche 1")
		world:run(lasts)
		local counts, base = ShowWorld.made(world, client, BASE)
		assert(base and (counts.Part or 0) > 100, `nothing is drawn after {lasts} seconds`)
		succeed(world, people.owner, "stopavalanche")
		world:run(6)
		put(people.owner, 0, 0)
		world:run(0.2)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
	end
	local _, surge = avalanche(world, people, "avalanche 2")
	world:run(surge.Over + 5)
	put(people.owner, 0, 0)
	world:run(0.2)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
	world:shutdown()
end)

test("the screen turns white once and slowly, less so with less motion, and never flashes", function()
	for _, isReduced in { false, true } do
		local world, people = start({})
		local client = world:bootClient(people.owner, { reducedMotion = isReduced })
		if isReduced then
			client.reducedMotion = true
		end
		world:run(1)
		local _, surge = avalanche(world, people, "avalanche 4")
		local last, most, steepest, turns, way = 0, 0, 0, 0, 1
		for _ = 1, (surge.Over + 1) * 20 do
			world:run(0.05)
			local white = client:run(function()
				for _, one in world.game.Workspace.CurrentCamera:GetChildren() do
					if one:IsA("ColorCorrectionEffect") and one.Enabled and one.Contrast < 0 then
						return -one.Contrast
					end
				end
				return 0
			end)
			most, steepest = math.max(most, white), math.max(steepest, math.abs(white - last))
			if (white - last) * way < -0.02 then
				turns, way = turns + 1, -way
			end
			last = white
		end
		assert(most > 0.25, `it only gets {most} white`)
		assert(steepest < 0.14, `it changes by {steepest} in a twentieth of a second`)
		assert(turns <= 3, `it goes back and forth {turns} times`)
		expect(last, 0, "how white it is when it is over")
		world:assertNoErrors()
		world:shutdown()
	end
end)

test("a weak device draws much less of it, and nothing of it can be touched", function()
	local parts = {}
	for _, tier in { "low", "high" } do
		local world, people = start({ build = hill })
		local client = world:bootClient(people.owner)
		world:run(1)
		local params = avalanche(world, people, "avalanche 5")
		world:run(1)
		succeed(world, people.owner, "stopavalanche")
		world:run(4)
		local own = table.clone(params)
		own.At, own.Ends, own.Tier = world.game.Workspace:GetServerTimeNow(), nil, tier
		local stop = client:run(function()
			return client:require(
				world.game.ReplicatedStorage.Keystone.Features.Avalanche.Client.Effects.Avalanche
			)(own)
		end)
		local rates, seen = 0, 0
		for _ = 1, 60 do
			world:run(0.5)
			local rate, count = client:run(function()
				local rate, count = 0, 0
				for _, one in world.game.Workspace:FindFirstChild(BASE):GetDescendants() do
					if one:IsA("ParticleEmitter") and one.Enabled then
						rate += one.Rate
					elseif one:IsA("BasePart") then
						assert(
							one.Anchored and not (one.CanCollide or one.CanTouch or one.CanQuery),
							`{one.Name} gets in the way`
						)
						count += 1
					end
				end
				return rate, count
			end)
			rates, seen = math.max(rates, rate), math.max(seen, count)
		end
		parts[tier] = { Rate = rates, Parts = seen }
		client:run(stop)
		world:assertNoErrors()
		world:shutdown()
	end
	assert(parts.low.Parts < 460, `a phone gets {parts.low.Parts} parts`)
	assert(parts.high.Parts < 1200, `a computer gets {parts.high.Parts} parts`)
	assert(parts.low.Rate < 1600, `a phone gets {parts.low.Rate} particles per second`)
	assert(parts.low.Parts < 0.6 * parts.high.Parts, "a phone gets nearly as much as a computer")
end)

Harness.finish()
