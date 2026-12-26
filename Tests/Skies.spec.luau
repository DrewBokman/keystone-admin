--[[
	Features/Skies/Server/Commands, Services/Spectacle and Wonders, and Features/Skies/Client/Effects/Eclipse and
	Aurora, with what the shows share: Daylight, Dome, Grade, Play and the order of Lens/Keep. The harness draws
	nothing, so these check the moments of each show, that every device is told the same, that commands about light work
	in the middle of one, and that the light is as it was in the end. What it looks like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local Color3 = Types.Color3
local test = Harness.test
local create, expect, refuse, succeed, told =
	ShowWorld.create, ShowWorld.expect, ShowWorld.refuse, ShowWorld.succeed, ShowWorld.told

--- A server with a haze, at a time of day. Options are those of ShowWorld, with Clock, and with Bare for a game without
--- haze and Sky.
local function start(options)
	options = options or {}
	options.cooldowns = { "eclipse", "aurora", "sandstorm" }
	options.build = function(world)
		local lighting = world.game.Lighting
		lighting.ClockTime = options.Clock or 14
		for _, className in { "Atmosphere", "Sky" } do
			local old = lighting:FindFirstChildOfClass(className)
			if old then
				old:Destroy()
			end
		end
		if not options.Bare then
			create(world, "Atmosphere", { Density = 0.3, Haze = 1, Parent = lighting })
			create(world, "Sky", { SunAngularSize = 15, Parent = lighting })
		end
	end
	return ShowWorld.start(options)
end

local function shared(world, name)
	return world:require(Harness.find(world.root.proxy, "Shared", name))
end

local function now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Starts a show and returns what devices were told.
local function show(world, people, line)
	succeed(world, people.owner, line)
	local updates = told(world, people.owner, if string.find(line, "eclipse") then "Eclipse" else "Aurora")
	return updates[#updates].Params
end

--- Runs until so many seconds after its beginning.
local function runTo(world, params, t)
	world:run(math.max(params.At + t - now(world), 0))
end

--- What a device has of a property.
local function seen(client, instance, property)
	return Instances.read(Instances.record(instance), property, client.side)
end

local function base(world, client, name)
	return client:run(function()
		return world.game.Workspace:FindFirstChild(name)
	end)
end

--------------------------------------------------------------------------------------- the moments

test("the moon covers the sun once, and the light follows without a jump", function()
	local world = start()
	local Timeline = shared(world, "EclipseTimeline")
	expect(Timeline.covered(1 + Timeline.MOON + 0.1), 0, "a moon that is away")
	expect(Timeline.covered(0), 1, "a moon in front of it")
	for _, seconds in { Timeline.SHORTEST, Timeline.USUAL, Timeline.LONGEST } do
		local first, second, third, fourth, over = Timeline.times(seconds)
		expect(third - second, seconds, "the time that it is covered")
		local last, lastDark, lastCovered = Timeline.offset(seconds, 0), 0, 0
		local rises, wasUp, before = {}, false, 0
		for step = 0, over * 60 do
			local t = step / 60
			local offset, dark = Timeline.offset(seconds, t), Timeline.dark(seconds, t)
			assert(offset <= last + 1e-9, "the moon goes back")
			assert(math.abs(dark - lastDark) < 0.02, `the light jumps at {t}`)
			local covered = Timeline.covered(offset)
			assert(covered >= -1e-9 and covered <= 1 + 1e-9, `{covered} of the sun is covered`)
			assert(math.abs(covered - lastCovered) < 0.02, `the moon jumps at {t}`)
			if t > second + 0.01 and t < third - 0.01 then
				expect(covered, 1, `the covered part at {t}`)
			end
			-- The diamond is a rise of light. There are two of them, far apart.
			local shine = Timeline.diamond(seconds, t)
			if shine > before + 1e-6 and not wasUp then
				table.insert(rises, t)
				wasUp = true
			elseif shine < before - 1e-6 then
				wasUp = false
			end
			last, lastDark, lastCovered, before = offset, dark, covered, shine
		end
		expect(#rises, 2, "how often the diamond shines")
		assert(rises[2] - rises[1] > 2, "the diamonds are too close to each other")
		expect(Timeline.dark(seconds, (second + third) / 2), 1, "how dark it gets")
		expect(Timeline.dark(seconds, first), 0, "how dark it is before")
		expect(Timeline.dark(seconds, fourth), 0, "how dark it is afterwards")
		expect(Timeline.moved(seconds, over), 0, "how far the sun is still away")
	end
end)

test("the sun is where people can see it, on every latitude and at every time", function()
	local world = start()
	local Timeline = shared(world, "EclipseTimeline")
	local lighting = world.game.Lighting
	for _, latitude in { 0, 23.5, 41.733, -30 } do
		lighting.GeographicLatitude = latitude
		for hour = 0, 23.5, 0.5 do
			lighting.ClockTime = hour
			lighting.ClockTime = Timeline.clock(hour, lighting:GetSunDirection().Y)
			local height = lighting:GetSunDirection().Y
			assert(height > 0.33 and height < 0.81, `at {hour} on {latitude} the sun is {height} high`)
		end
	end
	expect(Timeline.clock(9, 0.6), 9, "a time that will do")
end)

test("the aurora comes and goes softly, at night by itself", function()
	local world = start()
	local Timeline = shared(world, "AuroraTimeline")
	for _, hour in { 0, 2, 21, 23.9 } do
		expect(Timeline.clock(hour), hour, "a night")
	end
	expect(Timeline.clock(14), 20.5, "an afternoon")
	expect(Timeline.clock(8), 3.5, "a morning")
	for _, seconds in { Timeline.SHORTEST, Timeline.USUAL } do
		local last, lastSurge = 0, 0
		for step = 0, Timeline.over(seconds) * 30 do
			local t = step / 30
			local level, surge = Timeline.level(seconds, t), Timeline.surge(5, t)
			assert(math.abs(level - last) < 0.02, `it jumps at {t}`)
			assert(math.abs(surge - lastSurge) < 0.03, `it breaks out at once at {t}`)
			last, lastSurge = level, surge
		end
		expect(last, 0, "what is left of it")
		expect(Timeline.night(seconds, Timeline.over(seconds)), 0, "what is left of the night")
	end
end)

--------------------------------------------------------------------------------------- the commands

test("who may run them, what they take, and only one at a time", function()
	local world, people = start()
	for _, name in { "eclipse", "stopeclipse", "aurora", "stopaurora" } do
		refuse(world, people.bob, name, "")
	end
	refuse(world, people.owner, "eclipse 4", "5")
	refuse(world, people.owner, "eclipse nan", "")
	refuse(world, people.owner, "eclipse 999999999", "120")
	refuse(world, people.owner, "aurora mud", "")
	refuse(world, people.owner, "aurora green 100000", "600")
	expect(#told(world, people.owner, "Eclipse") + #told(world, people.owner, "Aurora"), 0, "shows so far")
	refuse(world, people.owner, "stopeclipse", "no eclipse")
	refuse(world, people.owner, "stopaurora", "no aurora")

	succeed(world, people.owner, "eclipse", "27 seconds, for 30 seconds")
	refuse(world, people.owner, "eclipse", "stopeclipse")
	refuse(world, people.owner, "aurora", "stopeclipse")
	succeed(world, people.owner, "stopeclipse")
	refuse(world, people.owner, "stopeclipse", "no eclipse")
	-- While the first one still goes away.
	succeed(world, people.owner, "aurora purple 30", "It gets night")
	expect(told(world, people.bob, "Aurora")[1].Params.Style, "violet", "the style")
	refuse(world, people.owner, "eclipse", "stopaurora")
	world:run(30 + 6 + 6 + 1)
	succeed(world, people.owner, "eclipse 5")
	world:assertNoErrors()
end)

test("at night the sun comes up for it, and whoever is under clouds is told", function()
	local world, people = start({ Clock = 1 })
	succeed(world, people.owner, "rain")
	succeed(world, people.owner, "eclipse", "The sun comes up")
	succeed(world, people.owner, "stopeclipse")
	succeed(world, people.owner, "eclipse", "clearweather")
	world:assertNoErrors()
end)

test("everybody is told the same, also who comes later, and that it was stopped", function()
	local world, people = start()
	local params = show(world, people, "eclipse 20")
	world:run(8)
	local late = world:addPlayer({ Name = "Late", UserId = 99 })
	world:run(0.5)
	local theirs = told(world, late, "Eclipse")[1].Params
	for name, value in params do
		expect(theirs[name], value, name)
	end
	succeed(world, people.owner, "stopeclipse")
	local last = world:addPlayer({ Name = "Last", UserId = 98 })
	world:run(0.5)
	assert(told(world, last, "Eclipse")[1].Params.Ends, "who comes last isn't told that it ends")
	local ends = nil
	for _, entry in world.traffic do
		if entry.player == people.bob.Name and entry.arguments[1] == "effectData" then
			ends = entry.arguments[2].Data.Ends
		end
	end
	assert(ends, "Bob wasn't told that it ends")
	world:run(5)
	local module = world:require(world.root.proxy.Server.Effects)
	expect(module.Has(people.bob, "Eclipse"), false, "the show after its end")
	world:assertNoErrors()
end)

test("whoever makes it day in an aurora, or night in an eclipse, ends it", function()
	local world, people = start()
	succeed(world, people.owner, "aurora")
	world:run(12)
	succeed(world, people.owner, "day")
	world:run(1)
	refuse(world, people.owner, "stopaurora", "no aurora")

	succeed(world, people.owner, "aurora")
	world:run(12)
	-- That fits, so it goes on.
	succeed(world, people.owner, "night")
	world:run(1)
	succeed(world, people.owner, "stopaurora")
	succeed(world, people.owner, "day")
	succeed(world, people.owner, "eclipse")
	world:run(12)
	succeed(world, people.owner, "night")
	world:run(1)
	refuse(world, people.owner, "stopeclipse", "no eclipse")
	-- A script of the game does it. A usual cycle of day and night is much slower.
	succeed(world, people.owner, "aurora")
	for _ = 1, 20 do
		world.game.Lighting.ClockTime += 0.02
		world:run(0.5)
	end
	expect(told(world, people.owner, "Aurora")[3].Params.Ends, nil, "the end of an aurora in a slow cycle")
	world.game.Lighting.ClockTime = 9
	world:run(1)
	refuse(world, people.owner, "stopaurora", "no aurora")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------- the devices

test("the light is as it was after each show, with and without a sky of the game", function()
	for _, bare in { false, true } do
		for _, clock in { 14, 0.5 } do
			local world, people = start({ Bare = bare, Clock = clock })
			local client = world:bootClient(people.bob)
			world:run(1)
			local before = ShowWorld.snapshot(world, client)
			local lighting = world.game.Lighting
			local real = lighting.Brightness

			local params = show(world, people, "eclipse 6")
			runTo(world, params, 5 + 22 + 3)
			assert(seen(client, lighting, "Brightness") < 0.1 * real, "the sun still shines")
			assert(base(world, client, "KeystoneEclipse"), "nothing is drawn")
			local hour = seen(client, lighting, "ClockTime")
			assert(hour > 6 and hour < 18, `the sun is down at {hour}`)
			local sky = client:run(function()
				return lighting:FindFirstChildOfClass("Sky")
			end)
			expect(seen(client, sky, "SunAngularSize"), 0, "the sun of the game")
			expect(lighting.Brightness, real, "the light on the server")
			world:run(6 + 18 + 5)
			ShowWorld.same(before, ShowWorld.snapshot(world, client))

			params = show(world, people, "aurora storm 25")
			runTo(world, params, 6 + 12)
			hour = seen(client, lighting, "ClockTime")
			assert(hour >= 20 or hour <= 4, `there is an aurora at {hour}`)
			assert(base(world, client, "KeystoneAurora"), "nothing is drawn")
			world:run(25 + 6)
			ShowWorld.same(before, ShowWorld.snapshot(world, client))
			world:assertNoErrors()
		end
	end
end)

test("commands about light in the middle of one are there afterwards, and undone as ever", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local lighting = world.game.Lighting
	local before = ShowWorld.snapshot(world, client)
	for _, line in { "eclipse 6", "aurora green 20" } do
		local params = show(world, people, line)
		runTo(world, params, 29)
		-- Fog takes the haze out of the game, and restorelighting puts it back.
		succeed(world, people.owner, "ambient red && brightness 1 && fog 200")
		world:run(0.5)
		succeed(world, people.owner, "restorelighting && fog 300 && brightness 4")
		world:run(30)
		for _, property in
			{ "Ambient", "OutdoorAmbient", "Brightness", "FogEnd", "FogColor", "FogStart", "ClockTime" }
		do
			expect(seen(client, lighting, property), lighting[property], property)
		end
		expect(lighting.FogEnd, 300, "the fog")
		succeed(world, people.owner, "restorelighting")
		world:run(0.5)
		ShowWorld.same(before, ShowWorld.snapshot(world, client))
	end
	-- The game does the same, and gets itself another sky.
	local params = show(world, people, "eclipse 6")
	runTo(world, params, 29)
	lighting:FindFirstChildOfClass("Sky"):Destroy()
	create(world, "Sky", { SunAngularSize = 18, Parent = lighting })
	lighting.Atmosphere.Density = 0.45
	lighting.OutdoorAmbient = Color3.new(0.2, 0.4, 0.6)
	world:run(0.5)
	expect(seen(client, lighting:FindFirstChildOfClass("Sky"), "SunAngularSize"), 0, "the sun of the new sky")
	world:run(30)
	expect(
		seen(client, lighting:FindFirstChildOfClass("Sky"), "SunAngularSize"),
		18,
		"the sun of it afterwards"
	)
	expect(seen(client, lighting.Atmosphere, "Density"), lighting.Atmosphere.Density, "the haze")
	expect(seen(client, lighting, "OutdoorAmbient"), lighting.OutdoorAmbient, "the light in the shade")
	world:assertNoErrors()
end)

test(
	"fullbright shows everything in every show, whichever is first, and nothing is left of either",
	function()
		for _, first in { true, false } do
			local world, people = start()
			local client = world:bootClient(people.owner)
			world:run(1)
			local before = ShowWorld.snapshot(world, client)
			if first then
				succeed(world, people.owner, "fullbright")
			end
			local params = show(world, people, "eclipse 6")
			runTo(world, params, 29)
			if not first then
				succeed(world, people.owner, "fullbright")
			end
			world:run(0.5)
			assert(seen(client, world.game.Lighting, "Ambient").R > 0.9, "it is dark with fullbright")
			client:run(function()
				for _, thing in base(world, client, "KeystoneEclipse"):GetDescendants() do
					assert(
						thing.Name ~= "Dome" or not thing:IsA("Beam") or not thing.Enabled,
						"the sky is dark with fullbright"
					)
				end
			end)
			world:run(30)
			succeed(world, people.owner, "unfullbright")
			world:run(0.5)
			ShowWorld.same(before, ShowWorld.snapshot(world, client))
			world:assertNoErrors()
		end
	end
)

test(
	"photo mode, the film camera and a camera that flies work in the middle of each show, whichever ends first",
	function()
		for _, line in { "eclipse 20", "aurora green 40", "sandstorm strong me 20" } do
			for _, order in
				{
					{ line, "photo", "PICK", "unphoto", "STOP" },
					{ "photo", "PICK", line, "STOP", "unphoto" },
					{ line, "film", "STOP", "unfilm" },
					{ line, "freecam", "fov 100", "STOP", "resetfov", "unfreecam" },
				}
			do
				local world, people = start()
				local client = world:bootClient(people.owner)
				world:run(2)
				local before = ShowWorld.snapshot(world, client)
				local lighting = world.game.Lighting
				for _, step in order do
					if step == "PICK" then
						-- Whoever takes a photo has the last word about the time of day in it.
						for _, item in client:gui().KeystonePhoto:GetDescendants() do
							if (item:IsA("TextLabel") or item:IsA("TextButton")) and item.Text == "Light" then
								client:click(
									if item:IsA("TextButton")
										then item
										else item:FindFirstAncestorWhichIsA("GuiButton")
								)
								break
							end
						end
						world:run(0.6)
						client:click(client:gui().KeystonePhoto:FindFirstChild("Time of day", true))
						world:run(0.2)
						local picked = seen(client, lighting, "ClockTime")
						world:run(3)
						expect(
							seen(client, lighting, "ClockTime"),
							picked,
							`the time of day in a photo with {line}`
						)
					elseif step == "STOP" then
						succeed(world, people.owner, `stop{string.match(line, "^%a+")}`)
					else
						succeed(world, people.owner, step)
						world:run(3)
					end
				end
				world:run(20)
				ShowWorld.same(before, ShowWorld.snapshot(world, client))
				world:assertNoErrors()
			end
		end
	end
)

test("a sandstorm in an eclipse, and one that ends first, leave the light to the other", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	local lighting = world.game.Lighting
	succeed(world, people.owner, "sandstorm strong me 15")
	world:run(4)
	local params = show(world, people, "eclipse 6")
	runTo(world, params, 29)
	local both = seen(client, lighting, "Brightness")
	assert(both < 0.1 * lighting.Brightness, "it isn't dark")
	succeed(world, people.owner, "stopeclipse")
	world:run(4.5)
	local one = seen(client, lighting, "Brightness")
	assert(one > both and one < lighting.Brightness, `with the sandstorm alone it is {one}`)
	world:run(30)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
end)

test("stopping is soft, and a cleared map doesn't leave the dark behind", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local before = ShowWorld.snapshot(world, client)
	local lighting = world.game.Lighting
	local params = show(world, people, "eclipse 30")
	runTo(world, params, 35)
	succeed(world, people.owner, "stopeclipse")
	local last = seen(client, lighting, "Brightness")
	for _ = 1, 45 do
		world:run(0.1)
		local bright = seen(client, lighting, "Brightness")
		assert(math.abs(bright - last) < 0.2 * lighting.Brightness, `the light jumps from {last} to {bright}`)
		last = bright
	end
	world:run(3)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))

	params = show(world, people, "eclipse 30")
	runTo(world, params, 35)
	client:run(function()
		base(world, client, "KeystoneEclipse"):Destroy()
	end)
	-- The wind dies down for a moment longer.
	world:run(3)
	ShowWorld.same(before, ShowWorld.snapshot(world, client))
	world:assertNoErrors()
end)

test("a phone draws much less, and with less motion nothing twinkles or runs", function()
	local counts = {}
	for _, platform in { "desktop", "touch" } do
		local world, people = start({
			platform = platform,
			viewport = if platform == "touch" then Types.Vector2.new(844, 390) else nil,
		})
		local client = world:bootClient(people.bob)
		world:run(1)
		local params = show(world, people, "aurora storm 30")
		runTo(world, params, 20)
		counts[platform] = ShowWorld.made(world, client, "KeystoneAurora").Beam
		world:assertNoErrors()
	end
	assert(
		counts.touch < 0.6 * counts.desktop,
		`a phone has {counts.touch} beams, a computer {counts.desktop}`
	)
	assert(counts.touch < 100, `a phone has {counts.touch} beams`)
end)

test("bots stop and look up at the dark sun, and go on afterwards", function()
	local world, people = start()
	succeed(world, people.owner, "bot bob 3 wander")
	local Mind = world:require(world.root.proxy.Features.Bots.Server.Bots.Mind)
	local think, bots = Mind.Think, {}
	Mind.Think = function(bot, ...)
		bots[bot.Id] = bot
		return think(bot, ...)
	end
	local function gazing()
		local count = 0
		for _, bot in bots do
			count += if bot.Plan.Kind == "gazes" then 1 else 0
		end
		return count
	end
	world:run(3)
	local Wonders = world:require(world.root.proxy.Features.Skies.Server.Wonders)
	local params = show(world, people, "eclipse 6")
	runTo(world, params, 20)
	expect(Wonders.Find(0), nil, "what there is to see before it is dark")
	runTo(world, params, 29)
	local way = Wonders.Find(0)
	assert(way and way.Y > 0.1, "nobody knows where to look")
	expect(gazing(), 3, "how many look up")
	for _, bot in bots do
		local _, pitch = Mind.Gaze(bot, { People = {} })
		assert(pitch > 0.2, `one looks {pitch} up`)
	end
	succeed(world, people.owner, "stopeclipse")
	world:run(5)
	expect(Wonders.Find(0), nil, "what there is to see afterwards")
	expect(gazing(), 0, "how many still look up")
	world:assertNoErrors()
end)

Harness.finish()
