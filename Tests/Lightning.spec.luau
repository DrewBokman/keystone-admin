--[[
	The lightning of storms: Features/Weather/Server/Commands, Shared/LightningTimeline and
	Features/Weather/Client/Effects/Lightning. The harness draws nothing, so these check that everyone gets the same,
	how often it can flash, where it strikes, that nothing is left over, and that the client stays within its limits.
	What it looks like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3
local test = Harness.test

local OWNER, BOB, EVE = 1, 30, 31
--- WCAG 2.3.1: so many flashes in any second, and the change of light that counts as one, of the most there is.
local MOST_FLASHES, COUNTS = 3, 0.1

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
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

--- A server with a wide floor whose top is at height 0. Everyone is in the middle, unless told otherwise.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	if options.floor ~= 0 then
		create(world, "Part", {
			Name = "Floor",
			Anchored = true,
			Size = Vector3.new(options.floor or 2000, 2, options.floor or 2000),
			Position = Vector3.new(0, -1, 0),
			Parent = world.game.Workspace,
		})
	end
	world:bootServer()
	world:run(0.5)
	local people = {}
	for index, name in { "owner", "bob", "eve" } do
		people[name] = world:addPlayer({
			Name = `{string.upper(string.sub(name, 1, 1))}{string.sub(name, 2)}`,
			UserId = ({ OWNER, BOB, EVE })[index],
		})
	end
	world:run(0.5)
	for index, name in { "owner", "bob", "eve" } do
		local character = people[name].Character
		character.HumanoidRootPart.Anchored = true
		character:PivotTo(CFrame.new(index * 6 - 12, 3, 0))
	end
	return world, people
end

local function run(world, player, text)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	return last.Message
end

local function newPart(world, size, position, properties)
	local all = { Anchored = true, Size = size, Position = position, Parent = world.game.Workspace }
	for name, value in properties or {} do
		all[name] = value
	end
	return create(world, "Part", all)
end

--- Walls and a roof of so many studs around a place on the ground.
local function newHouse(world, place, wide, high)
	newPart(world, Vector3.new(wide, 1, wide), place + Vector3.new(0, high, 0))
	for _, side in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		newPart(
			world,
			if side.X ~= 0 then Vector3.new(1, high, wide) else Vector3.new(wide, high, 1),
			place + side * wide / 2 + Vector3.new(0, high / 2, 0)
		)
	end
end

local function timelineOf(world)
	return world:require(world.game.ReplicatedStorage.Keystone.Shared.LightningTimeline)
end

local function partOf(world, client, name)
	return client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Lightning[name])
end

--- The first flash of a kind after a moment, for a seed.
local function findFlash(Timeline, seed, kind, after)
	local at = after or 0
	while true do
		local flash = Timeline.next(seed, at)
		if flash.Kind == kind then
			return flash
		end
		at = flash.At + flash.Length + 0.01
	end
end

--- Plays the lightning on one client alone, so many seconds before a flash if there is one.
local function play(world, client, params, flash, before)
	local effect =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Weather.Client.Effects.Lightning)
	local all = {
		Seed = 7,
		At = world.game.Workspace:GetServerTimeNow() - (if flash then flash.At - (before or 1) else 0),
		Middles = { { From = 0, Place = Vector3.zero } },
	}
	for name, value in params do
		all[name] = value
	end
	local stop, receive = client:run(effect, all)
	return function()
		client:run(stop)
	end, receive, all
end

local function look(world, client, from, at)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(from, at or from + Vector3.new(0, 1, -10))
	end)
end

--- What is there on a client: beams that are on, how bright they are, lights and the layer.
local function read(world, client)
	local layerName = Harness.nameOf(world, "KeystoneLightning")
	return client:run(function()
		local seen = { Beams = {}, All = 0, Lights = {}, Light = 0, Emitters = 0, Lift = 0, Layers = 0 }
		local base = world.game.Workspace:FindFirstChild("KeystoneLightning")
		seen.Base = base
		for _, instance in if base then base:GetDescendants() else {} do
			if instance:IsA("Beam") then
				seen.All += 1
				if instance.Enabled then
					table.insert(seen.Beams, instance)
				end
			elseif instance:IsA("PointLight") then
				table.insert(seen.Lights, instance)
				seen.Light = math.max(seen.Light, instance.Brightness)
			elseif instance:IsA("ParticleEmitter") then
				seen.Emitters += 1
			end
		end
		for _, instance in world.game.Workspace.CurrentCamera:GetChildren() do
			if instance.Name == layerName then
				seen.Layers += 1
				seen.Lift = instance.Brightness
			end
		end
		return seen
	end)
end

--- The lowest end of the beams that are on.
local function lowest(world, client)
	return client:run(function()
		local low = nil
		local base = world.game.Workspace.KeystoneLightning
		for _, beam in base:GetChildren() do
			if beam:IsA("Beam") and beam.Enabled and beam.Texture == "" then
				local place = beam.Attachment1.WorldPosition
				low = if low and low.Y < place.Y then low else place
			end
		end
		return low
	end)
end

--- Nothing of it can be touched, clicked or hit by a ray.
local function checkHarmless(world, client)
	client:run(function()
		local base = world.game.Workspace.KeystoneLightning
		local parts = { base }
		for _, instance in base:GetDescendants() do
			if instance:IsA("BasePart") then
				table.insert(parts, instance)
			end
		end
		for _, part in parts do
			for _, name in { "CanCollide", "CanTouch", "CanQuery", "CastShadow" } do
				expect(part[name], false, `{part.Name}.{name}`)
			end
			expect(part.Anchored, true, "Anchored")
			expect(part.Transparency, 1, "Transparency")
		end
	end)
end

--- All thunder that a client hears now.
local function thunders(world, client)
	local names = {}
	for _, name in { "ThunderCrack", "ThunderRoll", "Thunder" } do
		names[Harness.nameOf(world, `Keystone{name}`)] = true
	end
	return client:run(function()
		local found = {}
		for _, place in { world.game.SoundService, world.game.Workspace.Terrain } do
			for _, sound in place:GetDescendants() do
				if sound:IsA("Sound") and names[sound.Name] then
					table.insert(found, sound)
				end
			end
		end
		return found
	end)
end

--- When a value peaked: every rise and fall by at least so much is a flash.
local function newCounter(threshold)
	local peaks = {}
	local low, high, highAt = 0, nil, 0
	local counter = { Peaks = peaks }
	function counter.Add(t, value)
		if high then
			if value > high then
				high, highAt = value, t
			elseif high - value >= threshold then
				table.insert(peaks, highAt)
				low, high = value, nil
			end
		elseif value - low >= threshold then
			high, highAt = value, t
		else
			low = math.min(low, value)
		end
	end
	--- The most in any second.
	function counter.Most()
		local most = 0
		for index = 1, #peaks do
			local count = 0
			while peaks[index + count] and peaks[index + count] - peaks[index] <= 1 do
				count += 1
			end
			most = math.max(most, count)
		end
		return most
	end
	return counter
end

------------------------------------------------------------------------------------------- the timeline

test("every seed has its own storm, which is the same whenever somebody asks", function()
	local world = start()
	local Timeline = timelineOf(world)
	local function describe(flashes)
		local lines = {}
		for index, flash in flashes do
			lines[index] = `{flash.At} {flash.Kind} {flash.Offset} {flash.Seed} {#flash.Strokes}`
		end
		return table.concat(lines, "\n")
	end
	local all = Timeline.between(7, 0, 600)
	expect(describe(Timeline.between(7, 0, 600)), describe(all), "the same storm again")
	assert(describe(Timeline.between(8, 0, 600)) ~= describe(all), "another storm is the same")
	-- Whoever joins in the middle gets the rest of it.
	local later = Timeline.between(7, 300, 600)
	expect(
		describe(later),
		describe(table.move(all, #all - #later + 1, #all, 1, {})),
		"the rest of the storm"
	)
	for index = 2, #all do
		expect(
			Timeline.next(7, all[index - 1].At + all[index - 1].Length + 0.001).At,
			all[index].At,
			"the next one"
		)
	end
end)

test(
	"most of it stays in the clouds or far away, at irregular times, and one strikes close by soon",
	function()
		local world = start()
		local Timeline = timelineOf(world)
		local kinds, count, minutes = { cloud = 0, crawler = 0, far = 0, near = 0 }, 0, 0
		local pauses = {}
		for seed = 1, 60 do
			local last, firstNear = nil, nil
			for _, flash in Timeline.between(seed, 0, 600) do
				kinds[flash.Kind] += 1
				count += 1
				if last then
					table.insert(pauses, flash.At - last)
				end
				last = flash.At + flash.Length
				firstNear = firstNear or (if flash.Kind == "near" then flash.At else nil)
				local away = flash.Offset.Magnitude
				assert(away <= 1700, `one is {away} studs away`)
				assert(flash.Kind ~= "near" or away >= 100, `one strikes {away} studs from the middle`)
			end
			minutes += 10
			assert(
				firstNear and firstNear > 8 and firstNear < 45,
				`seed {seed} strikes close after {firstNear} s`
			)
		end
		local rate = count / minutes
		Harness.note(
			`{math.round(rate * 10) / 10} a minute: {math.round(100 * kinds.cloud / count)}% in clouds, `
				.. `{math.round(100 * kinds.crawler / count)}% crawlers, {math.round(100 * kinds.far / count)}% far, `
				.. `{math.round(100 * kinds.near / count)}% near`
		)
		assert(rate > 5 and rate < 12, `there are {rate} a minute`)
		assert((kinds.cloud + kinds.crawler) / count > 0.6, "too few stay in the clouds")
		assert(
			kinds.near / count < 0.12 and kinds.near / minutes > 0.35,
			"close ones are too many or too few"
		)
		table.sort(pauses)
		local short, long = pauses[#pauses // 5], pauses[#pauses - #pauses // 5]
		assert(short < 3 and long > 7, `pauses are too regular: {short} to {long} s`)
		assert(pauses[1] >= 0.1, `one begins {pauses[1]} s after another`)
		assert(pauses[#pauses] < 32, `there is nothing for {pauses[#pauses]} s`)
	end
)

test("no storm of any seed has more than three flashes in any second", function()
	local world = start()
	local Timeline = timelineOf(world)
	local most, fastest = 0, math.huge
	for index = 1, 60 do
		-- Small ones, the largest that the server makes, and any in between.
		local seed = if index <= 20 then index elseif index <= 30 then 2 ^ 30 - index else index * 17907411
		local channel, area = newCounter(COUNTS), newCounter(COUNTS)
		local start = (index % 7) * 1800
		for _, flash in Timeline.between(seed, start, start + 1200) do
			local risesFrom = nil
			for step = 0, math.ceil(flash.Length * 60) do
				local t = step / 60
				local lit = Timeline.area(flash, t)
				channel.Add(flash.At + t, Timeline.channel(flash, t))
				area.Add(flash.At + t, lit)
				if t <= flash.Strokes[1].At then
					risesFrom = t
				elseif risesFrom and lit > 0.9 then
					fastest = math.min(fastest, t - risesFrom)
					risesFrom = nil
				end
			end
			channel.Add(flash.At + flash.Length, 0)
			area.Add(flash.At + flash.Length, 0)
		end
		assert(#area.Peaks > 100, `seed {seed} flashed only {#area.Peaks} times`)
		most = math.max(most, channel.Most(), area.Most())
	end
	expect(most, MOST_FLASHES, "the most flashes in a second")
	assert(fastest > 0.05, `it gets bright within {fastest} s`)
end)

test("everybody around the storm sees each flash in one place, and nobody is without any", function()
	local world = start()
	local Timeline = timelineOf(world)
	local flashes = Timeline.between(7, 0, 1800)
	for _, eye in { Vector3.new(790, 0, 0), Vector3.new(-560, 40, 560), Vector3.new(0, 700, -790) } do
		for _, flash in flashes do
			expect(Timeline.place(Vector3.zero, flash, eye), flash.Offset, "where it is")
		end
	end
	local least = 1
	for away = 0, 9000, 250 do
		local eye, heard = Vector3.new(away, 0, 0.4 * away), 0
		for _, flash in flashes do
			local place = Timeline.place(Vector3.zero, flash, eye)
			heard += if ((place - eye) * Vector3.new(1, 0, 1)).Magnitude < 2300 then 1 else 0
		end
		least = math.min(least, heard / #flashes)
	end
	Harness.note(`at the worst place {math.round(100 * least)}% can be heard`)
	assert(least > 0.75, `somewhere only {100 * least}% can be heard`)
end)

--------------------------------------------------------------------------------------------- the server

test("everybody is told once when it began, and late people the same", function()
	local world, people = start()
	local sent = {}
	local clients = { world:bootClient(people.bob), world:bootClient(people.eve) }
	world:run(1)
	for index, client in clients do
		sent[index] = {}
		client:run(function()
			world.game.ReplicatedStorage.Keystone.Push.OnClientEvent:Connect(function(kind, payload)
				if type(payload) == "table" and payload.Name == "Lightning" then
					table.insert(sent[index], { Kind = kind, Payload = payload })
				end
			end)
		end)
	end
	local reply = run(world, people.owner, "storm")
	expect(reply, "A storm has come up.", "the answer")
	world:run(40)
	for index = 1, 2 do
		expect(#sent[index], 1, "the number of messages")
	end
	local first, second = sent[1][1].Payload.Params, sent[2][1].Payload.Params
	expect(first.Seed, second.Seed, "the seed")
	expect(first.At, second.At, "the beginning")
	expect(first.Middles[1].Place, second.Middles[1].Place, "the middle")
	assert((first.Middles[1].Place - Vector3.new(0, 3, 0)).Magnitude < 3, "the middle isn't where people are")

	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	world:run(0.5)
	local told = nil
	for _, effect in Effects.GetClientEffects(late) do
		told = if effect.Name == "Lightning" then effect.Params else told
	end
	expect(told.Seed, first.Seed, "the seed for whoever joins later")
	expect(told.At, first.At, "the beginning for whoever joins later")
	expect(late:GetAttribute("Keystone_Lightning"), nil, "the attribute")

	-- Rain has none.
	run(world, people.owner, "rain")
	assert(not Effects.Has(late, "Lightning"), "there is lightning in the rain")
	run(world, people.owner, "storm")
	assert(Effects.Has(late, "Lightning"), "the next storm has none")
	for _, effect in Effects.GetClientEffects(late) do
		assert(effect.Name ~= "Lightning" or effect.Params.Seed ~= first.Seed, "the next storm is the same")
	end
	run(world, people.owner, "clearweather")
	assert(not Effects.Has(late, "Lightning"), "it goes on after the storm")
	world:run(0.7)
	for _, client in clients do
		expect(read(world, client).Base, nil, "what is left of the lightning")
	end
	world:assertNoErrors()
end)

test("it follows when everyone goes somewhere else, and not when one does", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	run(world, people.owner, "storm")
	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	local function middles()
		for _, effect in Effects.GetClientEffects(people.bob) do
			if effect.Name == "Lightning" then
				return effect.Params.Middles
			end
		end
		return nil
	end
	people.eve.Character:PivotTo(CFrame.new(5000, 3, 0))
	world:run(30)
	expect(#middles(), 1, "the number of middles after one has left")
	for _, name in { "owner", "bob" } do
		people[name].Character:PivotTo(CFrame.new(5000, 3, 20))
	end
	world:run(14)
	expect(#middles(), 2, "the number of middles after all have left")
	assert((middles()[2].Place - Vector3.new(5000, 3, 13)).Magnitude < 5, `it is now at {middles()[2].Place}`)
	look(world, client, Vector3.new(5000, 10, 0))
	-- A flash that began before that ends where it was seen from the old place.
	world:run(3)
	-- The client knows, so all that is seen from now on is there.
	local seen = 0
	for _ = 1, 600 do
		world:run(0.05)
		local base = client:run(function()
			local base = world.game.Workspace.KeystoneLightning
			for _, beam in base:GetChildren() do
				if beam:IsA("Beam") and beam.Enabled then
					return base.Position
				end
			end
			return nil
		end)
		if base then
			seen += 1
			assert(
				((base - Vector3.new(5000, 0, 0)) * Vector3.new(1, 0, 1)).Magnitude < 1900,
				`one is at {base}`
			)
		end
	end
	assert(seen > 0, "there is no lightning there")
	run(world, people.owner, "clearweather")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- what is seen

test(
	"all devices draw the same bolt in the same place, however much of it, and whoever joins later too",
	function()
		local world, people = start()
		local Timeline = timelineOf(world)
		local clients =
			{ world:bootClient(people.owner), world:bootClient(people.bob), world:bootClient(people.eve) }
		world:run(1)
		for index, client in clients do
			look(world, client, Vector3.new(index * 25, 10, index * 10))
		end
		for _, kind in { "near", "far", "crawler", "cloud" } do
			local flash = findFlash(Timeline, 7, kind)
			local stops = {}
			local stopFirst, _, params = play(world, clients[1], { Tier = "low" }, flash, 2)
			stops[1] = stopFirst
			stops[2] = play(world, clients[2], { Tier = "high", At = params.At })
			-- One comes when it has begun.
			world:run(2 + 0.15)
			stops[3] = play(world, clients[3], { Tier = "medium", At = params.At })
			world:run(flash.Strokes[1].At)
			local place = nil
			for index, client in clients do
				local seen = read(world, client)
				assert(#seen.Beams > 0, `client {index} doesn't see the {kind} one`)
				local here = if kind == "near" or kind == "far"
					then lowest(world, client)
					else seen.Base.Position
				place = place or here
				assert(
					(here - place).Magnitude < 0.01,
					`the {kind} one is at {here} for client {index}, not {place}`
				)
			end
			for _, stop in stops do
				stop()
			end
			world:run(1)
		end
		world:assertNoErrors()
	end
)

test("those who are high up see the same bolt, and what leads to it from their clouds", function()
	local world, people = start()
	local clients = { world:bootClient(people.owner), world:bootClient(people.bob) }
	world:run(1)
	local flash = findFlash(timelineOf(world), 7, "near")
	--- Where the core has its joints, and its highest place.
	local function trace(client)
		return client:run(function()
			local places, high = {}, -math.huge
			for _, beam in world.game.Workspace.KeystoneLightning:GetChildren() do
				if beam:IsA("Beam") and beam.Enabled and beam.Texture == "" then
					for _, joint in { beam.Attachment0, beam.Attachment1 } do
						local place = joint.WorldPosition
						places[`{math.round(place.X * 10)} {math.round(place.Y * 10)} {math.round(
							place.Z * 10
						)}`] =
							true
						high = math.max(high, place.Y)
					end
				end
			end
			return places, high
		end)
	end
	for _, height in { 60, 90, 200, 600 } do
		look(world, clients[1], Vector3.new(0, 10, 0))
		look(world, clients[2], Vector3.new(0, height, 0))
		local stopFirst, _, params = play(world, clients[1], { Tier = "high" }, flash)
		local stopSecond = play(world, clients[2], { Tier = "high", At = params.At })
		world:run(1 + flash.Strokes[1].At + 0.1)
		local below, top = trace(clients[1])
		local above, topAbove = trace(clients[2])
		local count, same = 0, 0
		for place in below do
			count += 1
			same += if above[place] then 1 else 0
		end
		-- Fewer beams are left for the smallest branches there.
		assert(
			count > 60 and same > 0.6 * count,
			`from {height} studs up only {same} of {count} are the same`
		)
		assert(
			topAbove >= math.max(top, height + 109),
			`it begins {topAbove} studs up for someone at {height}`
		)
		stopFirst()
		stopSecond()
		world:run(0.6)
	end
	world:assertNoErrors()
end)

test("a channel has many small bends and few large ones, and never the same shape twice", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	local Path = partOf(world, client, "Path")
	local sum, count, sharp = 0, 0, 0
	local shapes = {}
	for seed = 1, 200 do
		local channels = Path.bolt(seed, Vector3.new(20, 180, 5), Vector3.zero)
		local points = channels[1].Points
		expect(points[1], Vector3.new(20, 180, 5), "the beginning")
		expect(points[#points], Vector3.zero, "the end")
		local shape = tostring(points[Path.PIECES // 2])
		assert(not shapes[shape], `seed {seed} has the shape of another`)
		shapes[shape] = true
		for index = 2, #points - 1 do
			-- As in a photograph, which is flat.
			local a = (points[index] - points[index - 1]) * Vector3.new(1, 1, 0)
			local b = (points[index + 1] - points[index]) * Vector3.new(1, 1, 0)
			local angle = math.deg(a:Angle(b))
			sum += angle
			count += 1
			sharp += if angle > 45 then 1 else 0
		end
		assert(#channels >= 5, `seed {seed} has only {#channels - 1} branches`)
		for index = 2, #channels do
			local branch = channels[index]
			assert(branch.Level < 0.8, "a branch is as bright as the channel")
			assert(
				branch.From >= 0 and branch.To <= 1 and branch.To > branch.From,
				"a branch grows backwards"
			)
			local tip = branch.Points[#branch.Points]
			assert(tip.Y < branch.Points[1].Y, "a branch goes up")
			for _, point in branch.Points do
				assert(point.Y > 0, "a branch gets into the ground")
			end
		end
	end
	local mean = sum / count
	Harness.note(
		`{math.round(mean * 10) / 10} degrees on average, {math.round(1000 * sharp / count) / 10}% over 45`
	)
	assert(mean > 13 and mean < 21, `it bends by {mean} degrees on average`)
	assert(sharp / count > 0.01 and sharp / count < 0.12, `{100 * sharp / count}% are sharp`)
end)

test("what is drawn stays close to the channel, and every twig begins on its branch", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Path, Tiers = partOf(world, client, "Path"), partOf(world, client, "Tiers").All
	for name, tier in Tiers do
		local outside, turned = 0, 0
		for seed = 1, 100 do
			local points = Path.bolt(seed, Vector3.new(20, 180, 5), Vector3.zero)[1].Points
			local core, glow = Path.thin(points, tier.Step), Path.thin(points, tier.Glow)
			local worst = 0
			for _, point in core.Points do
				worst = math.max(worst, (Path.nearest(glow.Points, point) - point).Magnitude)
			end
			-- Half of its width from close by.
			outside += if worst > 2.75 then 1 else 0
			expect(core.Points[1], points[1], "the beginning")
			expect(core.Points[#core.Points], points[#points], "the end")
			expect(core.Parts[#core.Parts], 1, "the last part")
			for index = 2, #core.Parts do
				turned += if core.Parts[index] <= core.Parts[index - 1] then 1 else 0
			end
		end
		Harness.note(`{name}: the core leaves the glow in {outside} of 100 bolts`)
		assert(outside <= 5, `{name}: the core leaves the glow in {outside} of 100 bolts`)
		expect(turned, 0, "the number of parts that go back")
	end
	look(world, client, Vector3.new(0, 10, 0))
	for _, kind in { "near", "crawler" } do
		for _, tier in { "low", "medium", "high" } do
			local flash = findFlash(timelineOf(world), 9, kind)
			local stop = play(world, client, { Seed = 9, Tier = tier }, flash)
			world:run(1 + flash.Strokes[1].At + 0.1)
			client:run(function()
				local beams, isEnd = {}, {}
				for _, beam in world.game.Workspace.KeystoneLightning:GetChildren() do
					if beam:IsA("Beam") and beam.Enabled and beam.Texture == "" then
						table.insert(beams, beam)
						isEnd[beam.Attachment1] = true
					end
				end
				local first = beams[1].Attachment0.WorldPosition
				for _, beam in beams do
					local begin = beam.Attachment0.WorldPosition
					if isEnd[beam.Attachment0] or (begin - first).Magnitude < 0.01 then
						continue
					end
					-- A branch. Curves go around their bends, so it is next to one of them at most.
					local least = math.huge
					for _, other in beams do
						if other ~= beam then
							local ends =
								{ other.Attachment0.WorldPosition, nil, other.Attachment1.WorldPosition }
							ends[2] = ends[1] + other.Attachment0.WorldCFrame.XVector * other.CurveSize0
							least = math.min(least, (Path.nearest(ends, begin) - begin).Magnitude)
						end
					end
					assert(least < 0.5, `{tier}: a {kind} has a branch {least} studs away from it`)
				end
			end)
			stop()
			world:run(0.6)
		end
	end
	world:assertNoErrors()
end)

test("a crawler spreads to several sides", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	local Path = partOf(world, client, "Path")
	for seed = 1, 100 do
		local channels = Path.crawler(seed, Vector3.new(0, 180, 0))
		local angles = {}
		for index = 1, Path.ARMS do
			local arm = channels[index]
			expect(arm.Order, 0, "an arm")
			expect(arm.Points[1], Vector3.new(0, 180, 0), "where it begins")
			local tip = arm.Points[#arm.Points]
			assert(tip.Magnitude > 180 and math.abs(tip.Y - 180) < 1, `an arm ends at {tip}`)
			angles[index] = math.deg(math.atan2(tip.Z, tip.X))
		end
		table.sort(angles)
		for index, angle in angles do
			local after = if index == #angles then angles[1] + 360 else angles[index + 1]
			assert(after - angle > 60 and after - angle < 200, `two arms are {after - angle} degrees apart`)
		end
		assert(#channels > Path.ARMS + 4, "it has too few branches")
	end
end)

test("the pieces of a channel meet without a gap or a corner", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local flash = findFlash(timelineOf(world), 7, "near")
	look(world, client, Vector3.new(0, 10, 0))
	local stop = play(world, client, { Tier = "high" }, flash)
	world:run(1 + flash.Strokes[1].At + 0.12)
	client:run(function()
		local from, joined, count = {}, 0, 0
		local beams = {}
		for _, beam in world.game.Workspace.KeystoneLightning:GetChildren() do
			if beam:IsA("Beam") and beam.Enabled and beam.Texture == "" then
				table.insert(beams, beam)
				from[beam.Attachment0] = beam
			end
		end
		for _, beam in beams do
			count += 1
			local after = from[beam.Attachment1]
			if after then
				-- One attachment is one direction.
				joined += 1
				assert(math.abs(beam.Width1 - after.Width0) < 1e-3, "one is wider than the next")
				assert(beam.CurveSize1 > 0 and after.CurveSize0 > 0, "it goes straight into a corner")
			end
		end
		assert(joined > 40 and joined > 0.8 * count, `only {joined} of {count} go on`)
	end)
	stop()
	world:assertNoErrors()
end)

test("the leader comes down first, dimly, and the stroke is brighter from the ground on", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Timeline = timelineOf(world)
	local flash = findFlash(Timeline, 7, "near")
	look(world, client, Vector3.new(0, 10, 0))
	local stop = play(world, client, { Tier = "high" }, flash)
	world:run(1 + 0.4 * Timeline.LEADER)
	local early = lowest(world, client)
	assert(early.Y > 60, `the leader is already at {early.Y}`)
	expect(read(world, client).Lift, 0, "the light of the leader on everything")
	world:run(0.55 * Timeline.LEADER)
	assert(lowest(world, client).Y < 30, `the leader is still at {lowest(world, client).Y}`)
	local function brightest()
		local most = 0
		for _, beam in read(world, client).Beams do
			most = math.max(most, if beam.Texture == "" then beam.Brightness else 0)
		end
		return most
	end
	local dim = brightest()
	world:run(0.05 * Timeline.LEADER + Timeline.RISE + 0.03)
	assert(brightest() > 3 * dim, `the stroke has {brightest()}, the leader {dim}`)
	assert(read(world, client).Light > 0, "it lights nothing")
	expect(read(world, client).Emitters, 2, "what flies off where it strikes")
	checkHarmless(world, client)
	stop()
	world:assertNoErrors()
end)

test("no piece of it, and nothing that it lights, blinks more than three times in a second", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local Timeline = timelineOf(world)
	local worst, highest = 0, 0
	for _, kind in { "near", "far", "crawler", "cloud" } do
		-- With as many strokes as there can be.
		local seed, flash = 1, nil
		repeat
			seed += 1
			flash = findFlash(Timeline, seed, kind)
		until #flash.Strokes == 3 or kind == "crawler"
		local stop = play(world, client, { Seed = seed, Tier = "medium" }, flash)
		world:run(0.98)
		local counters = {}
		local function add(key, limit, value)
			counters[key] = counters[key] or newCounter(COUNTS * limit)
			counters[key].Add(world.game.Workspace:GetServerTimeNow(), value)
		end
		for _ = 1, math.ceil((flash.Length + 0.1) * 60) do
			world:step(1 / 60)
			client:run(function()
				local base = world.game.Workspace.KeystoneLightning
				for _, instance in base:GetDescendants() do
					if instance:IsA("Beam") then
						add(instance, 2.6, if instance.Enabled then instance.Brightness else 0)
					elseif instance:IsA("PointLight") then
						add(instance, 2, instance.Brightness)
					end
				end
				local layer = world.game.Workspace.CurrentCamera:FindFirstChild("KeystoneLightning")
				add("lift", 0.042, if layer then layer.Brightness else 0)
				highest = math.max(highest, if layer then layer.Brightness else 0)
			end)
		end
		for key, counter in counters do
			worst = math.max(worst, counter.Most())
			assert(
				counter.Most() <= MOST_FLASHES,
				`{key} of a {kind} one blinks {counter.Most()} times in a second`
			)
		end
		stop()
		world:run(0.5)
	end
	assert(worst >= 2, "nothing was measured")
	assert(highest > 0.01 and highest <= 0.042, `the picture gets brighter by {highest}`)
	world:assertNoErrors()
end)

test("with reduced motion, a nuke, fireworks or a disco nothing flashes, and some glow slowly", function()
	for _, why in { "motion", "nuke", "fireworks me long", "disco 60", "party 60" } do
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		look(world, client, Vector3.new(0, 10, 0))
		local stop, params = nil, nil
		if why == "motion" then
			client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
			stop, _, params = play(world, client, {})
		else
			-- As commands do both, one after the other.
			run(world, people.owner, "storm")
			run(world, people.owner, why)
			world:run(0.5)
			local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
			for _, effect in Effects.GetClientEffects(people.bob) do
				params = if effect.Name == "Lightning" then effect.Params else params
			end
		end
		local glows, fastest, last, isUp, heard, sounds = 0, 0, {}, false, {}, 0
		local seconds = if why == "motion" then 120 else 50
		-- Every storm is different.
		local Timeline = timelineOf(world)
		local from = world.game.Workspace:GetServerTimeNow() - params.At
		local calm, all = 0, 0
		for _, flash in Timeline.between(params.Seed, from, from + seconds - 5) do
			calm += if Timeline.isCalm(params.Seed, flash) then 1 else 0
			all += 1
		end
		for _ = 1, seconds * 20 do
			world:step(1 / 20)
			local seen = read(world, client)
			expect(#seen.Lights, 0, `the number of lights ({why})`)
			expect(seen.Layers, 0, `the number of layers over the picture ({why})`)
			expect(seen.Emitters, 0, `the number of emitters ({why})`)
			local now = {}
			for _, beam in seen.Beams do
				now[beam] = beam.Brightness
				fastest = math.max(fastest, (beam.Brightness - (last[beam] or 0)) * 20)
			end
			last = now
			if #seen.Beams > 0 and not isUp then
				glows += 1
			end
			isUp = #seen.Beams > 0
			for _, sound in thunders(world, client) do
				sounds += if heard[sound] then 0 else 1
				heard[sound] = true
			end
		end
		assert(
			glows >= calm and glows <= seconds / 12 + 1,
			`it glowed {glows} times in {seconds} s, not {calm} ({why})`
		)
		assert(fastest < 3, `a beam gets brighter by {fastest} a second ({why})`)
		-- Sound flashes for nobody. Only so many play at once, and other shows are loud as well.
		assert(sounds > 0.4 * all, `there are {sounds} thunders for {all} flashes ({why})`)
		if stop then
			stop()
		else
			run(world, people.owner, "clearweather")
		end
		world:run(1)
		expect(read(world, client).Base, nil, "what is left of it")
		world:assertNoErrors()
	end
end)

test("glows get dimmer the closer the camera is", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local flash = findFlash(timelineOf(world), 7, "near")
	local function measure(away)
		look(
			world,
			client,
			flash.Offset - flash.Offset.Unit * away + Vector3.new(0, 10, 0),
			flash.Offset + Vector3.new(0, 60, 0)
		)
		local stop = play(world, client, { Tier = "high" }, flash)
		world:run(1 + flash.Strokes[1].At + 0.11)
		local Look = partOf(world, client, "Look")
		local most = 0
		for _, beam in read(world, client).Beams do
			-- The halo is the widest that isn't a patch.
			if beam.TextureLength < 1 and beam.Width0 > 15 then
				most = math.max(most, beam.Brightness / Look.HALO.Brightness)
			end
		end
		stop()
		world:run(0.6)
		return most
	end
	local far, close = measure(130), measure(25)
	assert(far > 0.6, `from 130 studs away it has {far}`)
	assert(close < 0.42 * far, `from 25 studs away it has {close}, and {far} from 130`)
	world:assertNoErrors()
end)

test("a bolt takes the grey away for a moment, which comes back exactly", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	run(world, people.owner, "rain")
	run(world, people.owner, "clearweather")
	world:run(4)
	local storm = client:run(
		client:require(world.game.ReplicatedStorage.Keystone.Features.Weather.Client.Effects.Weather),
		{ Kind = "Storm" }
	)
	world:run(3)
	local function tint()
		return client:run(function()
			return world.game.Lighting.KeystoneWeather.TintColor
		end)
	end
	local usual = tint()
	assert(usual.R < 0.9, `the storm has the tint {usual}`)
	local stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.12)
	assert(tint().R > usual.R + 0.05, `with a bolt the tint is {tint()}, and {usual} without`)
	world:run(flash.Length)
	expect(tint(), usual, "the tint after it")
	stop()
	world:run(1)
	-- Stopped in the middle of one, and not at all with less motion.
	stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.12)
	stop()
	world:run(0.6)
	expect(tint(), usual, "the tint after one that was stopped")
	client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
	stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.12)
	expect(tint(), usual, "the tint with reduced motion")
	client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", false)
	stop()
	world:run(1)
	-- The storm ends in the middle of one.
	stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.12)
	client:run(storm)
	stop()
	world:run(4)
	expect(world.game.Lighting:FindFirstChild("KeystoneWeather"), nil, "what is left of the storm")
	world:assertNoErrors()
end)

test("the settings say how much wind there is and how high the clouds are", function()
	local world, people = start({
		configure = function(config)
			config.Weather = { Wind = 0, CloudHeight = 1200 }
		end,
	})
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local function measure()
		return client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			local folder = world.game.Workspace.KeystoneWeather
			return folder.Air.CFrame.UpVector.Y, folder.Sky.Position.Y - camera.CFrame.Y
		end)
	end
	run(world, people.owner, "snow")
	world:run(3)
	local up, height = measure()
	assert(math.abs(up - 1) < 1e-6, `it leans, {up}`)
	assert(math.abs(height - 1200) < 2, `the clouds are {height} studs up`)
	run(world, people.owner, "clearweather")
	world:run(5)

	-- What scripts start without them is as it always was.
	local stop = client:run(
		client:require(world.game.ReplicatedStorage.Keystone.Features.Weather.Client.Effects.Weather),
		{ Kind = "Snow" }
	)
	world:run(1)
	up, height = measure()
	assert(up < 0.99, "there is no wind")
	assert(math.abs(height - 180) < 2, `the clouds are {height} studs up`)
	client:run(stop)
	world:run(4)
	world:assertNoErrors()
end)

test("a flash ends at once when somebody asks for less motion in the middle of it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	local stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.1)
	assert(read(world, client).Lift > 0, "it doesn't light the picture")
	client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
	world:run(0.4)
	local seen = read(world, client)
	expect(#seen.Beams + seen.Layers + #seen.Lights, 0, "what is still there")
	stop()
	world:assertNoErrors()
end)

test("it leaves out what would be one flash too many together with other shows", function()
	for before = 1, MOST_FLASHES do
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		look(world, client, Vector3.new(0, 10, 0))
		local flash = findFlash(timelineOf(world), 7, "near")
		local Flashes = partOf(world, client, "Flashes")
		local noted = {}
		client:run(function()
			local note = Flashes.Note
			function Flashes.Note(at)
				table.insert(noted, at)
				return note(at)
			end
		end)
		local stop, _, params = play(world, client, {}, flash)
		local first = params.At + flash.At + flash.Strokes[1].At
		world:run(first - world.game.Workspace:GetServerTimeNow() - 0.2)
		-- Such as rocks that land right before it.
		for index = 1, before do
			client:run(function()
				assert(Flashes.Claim(first - 0.2 + 0.04 * index), "a rock may not flash")
			end)
		end
		local lift = 0
		for _ = 1, 40 do
			world:step(1 / 60)
			lift = math.max(lift, read(world, client).Lift)
		end
		expect(lift > 0, before < MOST_FLASHES, `whether it lights the picture after {before}`)
		world:run(1)
		table.sort(noted)
		for index = MOST_FLASHES + 1, #noted do
			assert(noted[index] - noted[index - MOST_FLASHES] > 1, `one too many after {before}`)
		end
		stop()
		world:assertNoErrors()
	end
end)

------------------------------------------------------------------------------------------- where it strikes

test("it strikes what is tall, goes through what can't be seen, and stays away from everyone", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Target = partOf(world, client, "Target")
	local function find(place, isNear)
		return client:run(Target.find, place, 180, isNear ~= false)
	end
	local spot = Vector3.new(300, 0, 0)
	expect(find(spot).Position, spot, "where it strikes on open ground")
	create(world, "Part", {
		Anchored = true,
		Transparency = 1,
		Size = Vector3.new(400, 2, 400),
		Position = Vector3.new(300, 100, 0),
		Parent = world.game.Workspace,
	})
	expect(find(spot).Position, spot, "where it strikes below a part that can't be seen")
	create(world, "Part", {
		Name = "Tower",
		Anchored = true,
		Size = Vector3.new(6, 50, 6),
		Position = Vector3.new(309, 25, 0),
		Parent = world.game.Workspace,
	})
	expect(find(spot).Position.Y, 50, "the height of where it strikes next to a tower")

	-- Someone stands on every place that it could take.
	for _, place in { spot, Vector3.new(309, 0, 0), Vector3.new(0, 0, 200) } do
		people.eve.Character:PivotTo(CFrame.new(place + Vector3.new(0, 3, 0)))
		for angle = 0, 350, 10 do
			local out = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(Vector3.xAxis) * (angle / 4)
			local target = find(place + out)
			if target then
				local away = ((target.Position - place) * Vector3.new(1, 0, 1)).Magnitude
				assert(away >= Target.SAFE - 0.01, `it strikes {away} studs from somebody`)
			end
		end
	end
	-- A crowd everywhere leaves no place at all.
	for index, name in { "owner", "bob", "eve" } do
		people[name].Character:PivotTo(CFrame.new(index * 45 - 90, 3, -400))
	end
	local crowded = find(Vector3.new(0, 0, -400))
	if crowded then
		assert(client:run(Target.isSafe, crowded.Position), "it strikes in the middle of a crowd")
	end
	-- NPCs count as well.
	people.eve.Character:PivotTo(CFrame.new(0, 3, 0))
	local npc = create(world, "Model", { Name = "Npc", Parent = world.game.Workspace })
	create(world, "Humanoid", { Parent = npc })
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(4, 60, 4),
		Position = Vector3.new(-300, 30, 0),
		Parent = npc,
	})
	assert(find(Vector3.new(-300, 0, 0)).Position.Y < 1, "it strikes an NPC")
	world:assertNoErrors()
end)

test("it strikes the top of what is higher than the clouds, the same for everybody", function()
	local world, people = start()
	local clients = { world:bootClient(people.owner), world:bootClient(people.bob) }
	world:run(1)
	local Target = partOf(world, clients[1], "Target")
	local function find(place)
		return clients[1]:run(Target.find, place, 180, true).Position
	end
	-- One of stone, one with floors, and something that floats in the sky on its own.
	local flash = findFlash(timelineOf(world), 7, "near")
	newPart(world, Vector3.new(80, 400, 80), flash.Offset + Vector3.new(0, 200, 0))
	for floor = 0, 20 do
		newPart(world, Vector3.new(80, 1, 80), Vector3.new(700, floor * 15 + 0.5, 0))
	end
	newPart(world, Vector3.new(200, 20, 200), Vector3.new(-700, 800, 0))
	newPart(world, Vector3.new(300, 1, 300), Vector3.new(-700, 1000, 0), { Transparency = 1 })
	expect(find(flash.Offset).Y, 400, "where it strikes a tower")
	expect(find(Vector3.new(700, 0, 0)).Y, 301, "where it strikes a building")
	expect(find(Vector3.new(-700, 0, 0)).Y, 0, "where it strikes below a lobby in the sky")

	look(world, clients[1], Vector3.new(0, 10, 0))
	look(world, clients[2], Vector3.new(0, 420, 0))
	local stopFirst, _, params = play(world, clients[1], { Tier = "high" }, flash)
	local stopSecond = play(world, clients[2], { Tier = "high", At = params.At })
	world:run(1 + flash.Strokes[1].At + 0.1)
	for index, client in clients do
		-- Branches stay above the end.
		expect(lowest(world, client).Y, 400, `where it ends for client {index}`)
	end
	stopFirst()
	stopSecond()
	world:assertNoErrors()
end)

test("it stays away from NPCs, and from what they wear", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Target = partOf(world, client, "Target")
	local npc = create(world, "Model", { Name = "Npc", Parent = world.game.Workspace })
	create(world, "Humanoid", { Parent = npc })
	local root = newPart(world, Vector3.new(2, 5, 2), Vector3.new(303, 2.5, 0), { Parent = npc })
	for angle = 0, 330, 30 do
		local out = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(Vector3.xAxis) * (angle / 6)
		local target = client:run(Target.find, root.Position + out, 180, true)
		local away = ((target.Position - root.Position) * Vector3.new(1, 0, 1)).Magnitude
		assert(away >= Target.SAFE - 2, `it strikes {away} studs from an NPC`)
	end
	local worn = create(world, "Model", { Name = "Worn", Parent = npc })
	newPart(world, Vector3.new(4, 60, 4), Vector3.new(-300, 30, 0), { Parent = worn })
	local target = client:run(Target.find, Vector3.new(-300, 0, 0), 180, true)
	assert(target.Position.Y < 1, `it strikes what an NPC wears at {target.Position}`)
	-- A model without anybody in it is only a thing.
	local tree = create(world, "Model", { Name = "Tree", Parent = world.game.Workspace })
	newPart(world, Vector3.new(4, 30, 4), Vector3.new(0, 15, 400), { Parent = tree })
	expect(
		client:run(Target.find, Vector3.new(0, 0, 400), 180, true).Position.Y,
		30,
		"where it strikes a tree"
	)
	world:assertNoErrors()
end)

test("no bolt of a real storm comes near anyone, wherever they stand", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Timeline = timelineOf(world)
	local checked = 0
	for seed = 1, 6 do
		local flash = findFlash(Timeline, seed, "near")
		-- Right where it would strike.
		people.eve.Character:PivotTo(CFrame.new(flash.Offset + Vector3.new(0, 3, 0)))
		look(world, client, Vector3.new(0, 10, 0))
		local stop = play(world, client, { Seed = seed, Tier = "low" }, flash)
		world:run(1 + flash.Strokes[1].At + 0.05)
		local foot = lowest(world, client)
		if foot then
			checked += 1
			local away = ((foot - people.eve.Character:GetPivot().Position) * Vector3.new(1, 0, 1)).Magnitude
			assert(away >= 55, `it strikes {away} studs from somebody`)
		end
		stop()
		world:run(0.5)
	end
	assert(checked >= 4, `only {checked} struck`)
	world:assertNoErrors()
end)

test("over nothing it goes out in the air, and it does no harm anywhere", function()
	local world, people = start({ floor = 0 })
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	local stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.12)
	assert(lowest(world, client).Y > 10, `it goes on down to {lowest(world, client).Y}`)
	local seen = read(world, client)
	expect(seen.Emitters, 0, "the number of emitters where nothing is struck")
	checkHarmless(world, client)
	client:run(function()
		for _, instance in seen.Base:GetDescendants() do
			assert(not instance:IsA("GuiObject"), `there is a {instance.ClassName}`)
		end
	end)
	stop()
	world:assertNoErrors()
end)

test("under a roof there is less light on the picture, and none through the walls", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local flash = findFlash(timelineOf(world), 7, "near")
	look(world, client, Vector3.new(0, 10, 0))
	local function measure()
		local stop = play(world, client, { Tier = "high" }, flash)
		world:run(1 + flash.Strokes[1].At + 0.11)
		local seen = read(world, client)
		stop()
		world:run(0.6)
		return seen
	end
	local outside = measure()
	expect(#outside.Lights, 2, "the number of lights outside")
	-- A box around the camera.
	for _, wall in
		{
			{ 0, 20, 0, 40, 1, 40 },
			{ 0, 10, 20, 40, 20, 1 },
			{ 0, 10, -20, 40, 20, 1 },
			{ 20, 10, 0, 1, 20, 40 },
			{ -20, 10, 0, 1, 20, 40 },
		}
	do
		create(world, "Part", {
			Anchored = true,
			Position = Vector3.new(wall[1], wall[2], wall[3]),
			Size = Vector3.new(wall[4], wall[5], wall[6]),
			Parent = world.game.Workspace,
		})
	end
	world:run(0.1)
	local inside = measure()
	for _, light in inside.Lights do
		assert(light.Shadows, "a lamp inside has no shadows")
	end
	assert(
		inside.Lift < 0.4 * outside.Lift,
		`the picture gets {inside.Lift} brighter, and {outside.Lift} outside`
	)
	-- Someone who asked to see everything has a bright picture already.
	people.bob:SetAttribute(Harness.nameOf(world, "Keystone_Fullbright"), true)
	world:run(0.1)
	expect(measure().Layers, 0, "the number of layers with fullbright")
	world:assertNoErrors()
end)

test("lamps stay out of rooms", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local flash = findFlash(timelineOf(world), 7, "near")
	local function measure(tier)
		local stop = play(world, client, { Tier = tier }, flash)
		world:run(1 + flash.Strokes[1].At + 0.11)
		local lights = {}
		for index, light in read(world, client).Lights do
			lights[index] = { Range = light.Range, Shadows = light.Shadows }
		end
		stop()
		world:run(0.6)
		return lights
	end
	look(world, client, Vector3.new(0, 10, 0))
	local open = measure("low")
	expect(#open, 2, "the number of lights in the open")
	-- Under a roof without walls the way to the bolt is free, but not that to the neighbours.
	newPart(world, Vector3.new(30, 1, 30), Vector3.new(0, 20, 0))
	expect(#measure("medium"), 1, "the number of lights under a roof")
	local outside = measure("high")
	expect(#outside, 2, "the number of lights under a roof if they have shadows")
	assert(outside[1].Shadows and outside[2].Shadows, "a lamp shines through the roof")
	-- A lamp in the house of somebody else is worse than none.
	local other = newPart(world, Vector3.new(60, 60, 60), flash.Offset.Unit * 62)
	expect(#measure("high"), 1, "the number of lights when one would be in a house")
	other:Destroy()
	-- A house where it strikes.
	newHouse(world, flash.Offset, 60, 15)
	local low, high = measure("low")[1], measure("medium")[1]
	assert(low.Range <= 15, `on a roof the lamp reaches {low.Range} studs`)
	assert(high.Range <= 30 and high.Shadows, `on a roof the lamp reaches {high.Range} studs`)
	world:assertNoErrors()
end)

test("steam stays until it is gone by itself", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	local stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.1)
	expect(read(world, client).Emitters, 2, "the number of emitters")
	local where = client:run(function()
		return world.game.Workspace.KeystoneLightning.Struck.Position
	end)
	world:run(2.4)
	expect(read(world, client).Emitters, 2, "the number of emitters after 2.5 s")
	expect(
		client:run(function()
			return world.game.Workspace.KeystoneLightning.Struck.Position
		end),
		where,
		"where they are"
	)
	world:run(4)
	local left = client:run(function()
		return world.game.Workspace.KeystoneLightning:FindFirstChild("Struck")
	end)
	assert(not left or left.Position ~= where, "they are never taken away")
	stop()
	world:run(0.6)
	expect(read(world, client).Base, nil, "what is left of it")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- thunder

test("thunder comes later the farther away it was, and sounds different there", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local Thunder = partOf(world, client, "Thunder")
	local Scope = client:require(world.game.ReplicatedStorage.Keystone.Client.Core.Scope)
	local function hear(away, isInside, isCloud)
		local scope = client:run(Scope.new)
		local struck = if isCloud then nil else Vector3.new(away, 0, 0)
		client:run(Thunder.play, scope, away, 0, struck, function()
			return isInside
		end)
		local names = {}
		for _, name in { "ThunderCrack", "ThunderRoll", "Thunder" } do
			names[Harness.nameOf(world, `Keystone{name}`)] = name
		end
		for step = 1, 200 do
			world:run(0.05)
			local sound = thunders(world, client)[1]
			local found = if sound and sound.Playing
				then {
					Name = names[sound.Name],
					Volume = sound.Volume,
					After = step * 0.05,
					Side = if sound.Parent:IsA("Attachment")
						then sound.Parent.Position - world.game.Workspace.CurrentCamera.CFrame.Position
						else nil,
					Near = sound.RollOffMinDistance,
				}
				else nil
			if found then
				client:run(function()
					scope:Destroy()
				end)
				world:run(1.5)
				return found
			end
		end
		return nil
	end
	local last = 0
	for _, case in { { 150, "ThunderCrack" }, { 600, "ThunderRoll" }, { 1500, "Thunder" } } do
		local heard = hear(case[1], false)
		assert(heard, `nothing is heard from {case[1]} studs away`)
		expect(heard.Name, case[2], `what is heard from {case[1]} studs away`)
		assert(math.abs(heard.After - case[1] / Thunder.SPEED) < 0.2, `it comes after {heard.After} s`)
		assert(heard.After > last, "it isn't later")
		last = heard.After
	end
	local outside, inside = hear(150, false), hear(150, true)
	assert(
		inside.Volume < 0.6 * outside.Volume,
		`it has {inside.Volume} under a roof, {outside.Volume} outside`
	)
	expect(hear(2600, false), nil, "what is heard from very far away")

	-- It comes from where it struck, no quieter than without a direction.
	assert(outside.Side.X > 40 and outside.Side.Magnitude < outside.Near, `it comes from {outside.Side}`)
	local cloud = hear(150, false, true)
	expect(cloud.Name, "ThunderRoll", "what is heard from clouds close by")
	expect(cloud.Side, nil, "where it comes from")
	-- It never gets louder with more distance, not even where another recording begins.
	local loud = math.huge
	for _, away in { 50, 300, 379, 381, 600, 940 } do
		local volume = hear(away, false).Volume
		assert(volume <= loud + 0.01, `from {away} studs away it has {volume}, and {loud} closer by`)
		loud = volume
	end
	world:assertNoErrors()
end)

test("whoever comes right after a flash still hears it, and nothing is heard after the storm", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	-- The stroke was 0.1 seconds ago.
	local stop = play(world, client, {}, flash, -(flash.Strokes[1].At + 0.1))
	world:run(0.2)
	expect(#thunders(world, client), 0, "the thunder that is there too soon")
	world:run(1.2)
	assert(#thunders(world, client) > 0, "it isn't heard")
	stop()
	world:run(1.5)
	expect(#thunders(world, client), 0, "the thunder after the storm")
	world:run(10)
	expect(#thunders(world, client), 0, "the thunder long after the storm")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- limits

test("each tier stays within its beams and lights, and nothing happens between flashes", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local Timeline = timelineOf(world)
	local LIMITS = { low = { 60, 2, 45, 1000 }, medium = { 97, 2, 75, 1500 }, high = { 135, 2, 100, 2000 } }
	for tier, limits in LIMITS do
		local most, lights, changesMost, readyMost = 0, 0, 0, 0
		for _, kind in { "near", "far", "crawler", "cloud" } do
			local flash = findFlash(Timeline, 7, kind)
			local stop = play(world, client, { Tier = tier }, flash, 2)
			local changed, now, ready = world.propertyChanged, 0, 0
			-- All beams are there by then, and what is made ready for the flash is made in one frame.
			world:run(1)
			world.propertyChanged = function(...)
				now += 1
				return changed(...)
			end
			for _ = 1, 58 do
				now = 0
				world:step(1 / 60)
				ready = math.max(ready, now)
			end
			world.propertyChanged = changed
			readyMost = math.max(readyMost, ready)
			local changes = 0
			local frames = 0
			world.propertyChanged = function(...)
				changes += 1
				return changed(...)
			end
			for _ = 1, math.ceil(flash.Length * 60) do
				world:step(1 / 60)
				frames += 1
			end
			world.propertyChanged = changed
			changesMost = math.max(changesMost, changes / frames)
			local seen = read(world, client)
			most, lights = math.max(most, seen.All), math.max(lights, #seen.Lights)
			stop()
			world:run(0.5)
		end
		Harness.note(
			`{tier}: {most} beams, {math.round(changesMost)} changes in a frame of the busiest flash, `
				.. `{readyMost} in the frame that makes one ready`
		)
		assert(most <= limits[1], `{tier} has {most} beams`)
		assert(lights <= limits[2], `{tier} has {lights} lights`)
		assert(changesMost <= limits[3], `{tier} changes {changesMost} properties in a frame`)
		assert(readyMost <= limits[4], `{tier} changes {readyMost} properties to make a flash ready`)
	end

	-- In between, for the longest pause within a minute.
	local flashes, from, pause = Timeline.between(7, 0, 60), 0, 0
	for index = 2, #flashes do
		local ended = flashes[index - 1].At + flashes[index - 1].Length
		if flashes[index].At - ended > pause then
			from, pause = ended, flashes[index].At - ended
		end
	end
	local stop = play(world, client, { At = world.game.Workspace:GetServerTimeNow() - from - 0.3 })
	-- By then all beams are made.
	world:run(0.6)
	local baseName = Harness.nameOf(world, "KeystoneLightning")
	local changed, count = world.propertyChanged, 0
	world.propertyChanged = function(self, record, ...)
		local name = record.proxy.Name
		count += if name == baseName or name == "Ribbon" then 1 else 0
		return changed(self, record, ...)
	end
	world:run(pause - 1.5)
	world.propertyChanged = changed
	expect(count, 0, "the number of changes between flashes")
	expect(#read(world, client).Beams, 0, "the number of beams between flashes")
	stop()
	world:assertNoErrors()
end)

test("a storm that ends in the middle of a bolt leaves nothing, and beams are used again", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	for _, moment in { -0.2, 0.05, flash.Strokes[1].At + 0.05, flash.Length - 0.1 } do
		local stop = play(world, client, {}, flash)
		world:run(1 + moment)
		stop()
		world:run(0.7)
		local seen = read(world, client)
		expect(seen.Base, nil, "what is left of the bolt")
		expect(seen.Layers, 0, "what is left over the picture")
	end
	local stop = play(world, client, { Tier = "medium" })
	world:run(60)
	assert(read(world, client).All <= 97, `there are {read(world, client).All} beams after a minute`)
	-- Another one begins while the first one ends.
	stop()
	local second = play(world, client, { Seed = 8 }, findFlash(timelineOf(world), 8, "near"), 0.1)
	world:run(1)
	assert(#read(world, client).Beams > 0, "the second storm has no lightning")
	second()
	world:run(1)
	expect(read(world, client).Base, nil, "what is left of both")
	world:assertNoErrors()
end)

test("beams that another script has taken away are made again, and few in one frame", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	look(world, client, Vector3.new(0, 10, 0))
	local flash = findFlash(timelineOf(world), 7, "near")
	local stop = play(world, client, { Tier = "high" }, nil)
	local most, all = 0, 0
	for _ = 1, 120 do
		world:step(1 / 60)
		local now = read(world, client).All
		most, all = math.max(most, now - all), now
	end
	expect(all, 135, "the number of beams before the first flash")
	assert(most <= 12, `{most} were made in one frame`)
	stop()
	world:run(1)
	stop = play(world, client, { Tier = "high" }, flash, 4)
	world:run(4 + flash.Strokes[1].At)
	client:run(function()
		world.game.Workspace.KeystoneLightning:ClearAllChildren()
	end)
	world:run(flash.Length)
	local seen = 0
	for _ = 1, 400 do
		world:run(0.05)
		seen = math.max(seen, #read(world, client).Beams)
	end
	assert(seen > 0, "nothing is seen after that")
	stop()
	world:run(1)
	expect(read(world, client).Base, nil, "what is left of it")
	world:assertNoErrors()
end)

test("other scripts can take the camera, the place or people away in the middle of it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local flash = findFlash(timelineOf(world), 7, "near")
	local stop = play(world, client, {}, flash)
	world:run(1 + flash.Strokes[1].At + 0.05)
	client:run(function()
		local workspace = world.game.Workspace
		local old = workspace.CurrentCamera
		local camera = client:env().Instance.new("Camera")
		camera.Parent = workspace
		workspace.CurrentCamera = camera
		old:Destroy()
	end)
	people.eve.Character:Destroy()
	world:run(20)
	look(world, client, Vector3.new(0 / 0, 0, 0), Vector3.new(0, 0, 1))
	world:run(20)
	client:run(function()
		world.game.Workspace.KeystoneLightning:Destroy()
	end)
	world:run(20)
	stop()
	world:run(1)
	expect(read(world, client).Layers, 0, "what is left over the picture")
	world:assertNoErrors()
end)

Harness.finish()
