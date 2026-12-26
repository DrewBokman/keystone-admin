--[[
	Features/Fireworks/Shared/FireworksShow, Features/Fireworks/Server/Commands and
	Features/Fireworks/Client/Effects/Fireworks. The harness draws nothing and makes no sound, so these check what a
	show is made of, who is told what, that a device keeps to its limits and to what is safe to look at, and that
	nothing is left over. What it looks and sounds like has to be found out in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector2, Vector3 = Types.CFrame, Types.Enum, Types.Vector2, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, MOD, BOB = 1, 10, 20, 30
--- Seconds from the command to the first launch, and from the last burst until everything is gone.
local LEAD, LINGER = 2.5, 9
--- Something that is brighter and darker more often than three times a second can harm people. A burst is both.
local SAFE_GAP = 1 / 3
local PHONE = { platform = "touch", viewport = Vector2.new(844, 390) }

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

--- A server at night with a floor whose top is at height 0. The owner is in the middle and looks north.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		configure = function(config)
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				elseif role.Id == "moderator" then
					role.Members.Users = { MOD }
				end
			end
			config.Limits.CommandBurst = 1000
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(options.floor or 2000, 2, options.floor or 2000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	world.game.Lighting.ClockTime = options.clock or 0
	world:bootServer()
	world:run(0.5)
	local people = {}
	for name, id in { owner = OWNER, admin = ADMIN, mod = MOD, bob = BOB } do
		people[name] = world:addPlayer({
			Name = `{string.upper(string.sub(name, 1, 1))}{string.sub(name, 2)}`,
			UserId = id,
		})
	end
	world:run(0.5)
	for index, name in { "owner", "admin", "mod", "bob" } do
		people[name].Character:PivotTo(CFrame.new(index * 10 - 10, 3, 0))
	end
	return world, people
end

--- Sends a line as a player. Returns whether it worked, and the message.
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
end

local function refuse(world, player, text, fragment)
	local ok, message = run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(
		string.find(message, fragment, 1, true),
		`"{text}" was refused with "{message}", which lacks "{fragment}"`
	)
end

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

--- What the server told a player about fireworks, oldest first.
local function told(world, player)
	world:run(0.1)
	local updates = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == player.Name and entry.arguments[1] == "effect" then
			if entry.arguments[2].Name == "Fireworks" then
				table.insert(updates, entry.arguments[2])
			end
		end
	end
	return updates
end

local function showIn(world)
	return world:require(world.game.ServerScriptService.Keystone.Features.Fireworks.Shared.FireworksShow)
end

--- The unseen part that holds everything on a device.
local function baseOn(world, client)
	return client:run(function()
		return world.game.Workspace:FindFirstChild("KeystoneFireworks")
	end)
end

--- Starts a show on a device without a command.
local function begin(world, client, options)
	local effect =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Fireworks.Client.Effects.Fireworks)
	return client:run(effect, {
		Position = options.position or Vector3.new(0, 0, -260),
		Heading = math.pi,
		At = world.game.Workspace:GetServerTimeNow() + LEAD - (options.late or 0),
		Seed = options.seed or 7,
		Length = options.length or "short",
		Style = options.style or "classic",
		Tier = options.tier,
	})
end

--- Physics, and what moves with it.
local VOLATILE = {
	CFrame = true,
	Position = true,
	Orientation = true,
	Rotation = true,
	Focus = true,
	WorldPivot = true,
	AssemblyLinearVelocity = true,
	AssemblyAngularVelocity = true,
}

--- Everything in some places as one client sees it, as { [path] = value }.
local function snapshot(client, roots)
	local seen = {}
	local side = client.side
	local function add(record, path)
		-- With their defaults, since something that was set back has a value of its own.
		for name, member in record.class.members do
			if not VOLATILE[name] and member.kind == "property" then
				local works, value = pcall(Instances.read, record, name, side)
				seen[`{path}.{name}`] = if works then tostring(value) else nil
			end
		end
		seen[path] = record.class.name
	end
	for _, root in roots do
		local list = client:run(function()
			return root:GetDescendants()
		end)
		add(Instances.record(root), root.Name)
		local counts = {}
		for _, instance in list do
			local name = client:run(function()
				return instance:GetFullName()
			end)
			counts[name] = (counts[name] or 0) + 1
			add(Instances.record(instance), `{name}#{counts[name]}`)
		end
	end
	return seen
end

--- Fails with what differs between two snapshots.
local function same(before, after)
	local problems = {}
	for path, value in before do
		if after[path] ~= value then
			table.insert(problems, `{path}: {value} became {after[path]}`)
		end
	end
	for path, value in after do
		if before[path] == nil then
			table.insert(problems, `{path}: {value} is new`)
		end
	end
	table.sort(problems)
	assert(#problems == 0, table.concat(problems, "\n", 1, math.min(#problems, 12)))
end

local function places(world, client)
	local game = world.game
	local camera = client:run(function()
		-- Sounds that belong to no part are in there. The harness makes it once somebody asks for it.
		assert(game.Workspace.Terrain, "there is no terrain")
		return game.Workspace.CurrentCamera
	end)
	return { game.Lighting, game.SoundService, camera, game.Workspace }
end

test("a show opens, builds up, takes a breath and ends with a finale", function()
	local world = start()
	local Show = showIn(world)
	for length, seconds in Show.LENGTHS do
		for seed = 1, 30 do
			local shells = Show.compose(seed, length, "classic")
			local last = shells[#shells].At
			assert(math.abs(last - seconds) < 6, `{length} takes {last} seconds`)
			assert(
				shells[1].Kind == "comet" or shells[1].Kind == "mine",
				`it starts with a {shells[1].Kind} in the sky`
			)
			local function between(from, to)
				local count = 0
				for _, shell in shells do
					count += if shell.At >= from and shell.At < to and shell.Rise > 0 then 1 else 0
				end
				return count / (to - from)
			end
			local early, finale = between(3, 0.5 * seconds), between(last - 7, last)
			assert(
				finale > 1.4 * early,
				`{length} {seed}: {early} shells a second early, {finale} at the end`
			)
			for _, shell in shells do
				assert(shell.At - shell.Rise >= 0, "a shell leaves the ground before the show starts")
				assert(shell.To.Y + shell.Size < 280, "a shell goes higher than anyone can see")
			end
		end
	end
end)

test("nothing gets brighter and darker more than three times a second, in any show", function()
	local world = start()
	local Show = showIn(world)
	for _, style in Show.STYLES do
		for length in Show.LENGTHS do
			for seed = 1, 40 do
				local moment, first, last = 0, -math.huge, -math.huge
				for _, shell in Show.compose(seed, length, style) do
					-- Comets rise and glow for two seconds. They don't burst.
					if shell.Kind == "comet" then
						continue
					elseif shell.Moment ~= moment then
						local gap = shell.At - last
						assert(
							gap >= math.max(Show.GAP, SAFE_GAP) - 1e-6,
							`{style} {length} {seed}: two bursts are {gap} seconds apart`
						)
						moment, first = shell.Moment, shell.At
					end
					last = shell.At
					-- What bursts together is one burst.
					assert(last - first <= Show.TOGETHER + 1e-6, `one burst takes {last - first} seconds`)
				end
			end
		end
	end
end)

test("the same seed makes the same show everywhere, and another one another", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	local Show = showIn(world)
	local Other =
		client:require(world.game.ReplicatedStorage.Keystone.Features.Fireworks.Shared.FireworksShow)
	local function write(shells)
		local lines = {}
		for _, shell in shells do
			table.insert(
				lines,
				`{shell.Kind} {shell.At} {shell.Rise} {shell.From} {shell.To} {shell.Size} {shell.Palette} {shell.Core} {shell.Slow} {shell.Moment} {shell.Seed}`
			)
		end
		return table.concat(lines, "\n")
	end
	for _, style in Show.STYLES do
		local first = write(Show.compose(5, "medium", style))
		assert(first == write(Other.compose(5, "medium", style)), `{style} differs between server and device`)
		assert(first ~= write(Show.compose(6, "medium", style)), `{style} is always the same`)
	end
end)

test(
	"every kind and colour of a show can be drawn, and a style of one kind has only that in the sky",
	function()
		local world, people = start()
		local client = world:bootClient(people.bob)
		local Effects = world.game.ReplicatedStorage.Keystone.Client.Effects
		local Kinds, Look =
			client:require(
				world.game.ReplicatedStorage.Keystone.Features.Fireworks.Client.Effects.Fireworks.Kinds
			),
			client:require(
				world.game.ReplicatedStorage.Keystone.Features.Fireworks.Client.Effects.Fireworks.Look
			)
		local Show = showIn(world)
		for _, style in Show.STYLES do
			for seed = 1, 20 do
				for _, shell in Show.compose(seed, "medium", style) do
					assert(Kinds[shell.Kind], `there is no {shell.Kind}`)
					assert(Look.PALETTES[shell.Palette], `there is no {shell.Palette}`)
					assert(not shell.Core or Look.PALETTES[shell.Core], `there is no {shell.Core}`)
					if Kinds[style] and shell.Rise > 0 and shell.Kind ~= "salute" then
						expect(shell.Kind, style, "what bursts")
					end
					if style == "quiet" then
						assert(shell.Kind ~= "salute" and not shell.Whistles, "it isn't quiet")
					end
				end
			end
		end
	end
)

test("fireworks tells everyone the same in one message, and draws nothing itself", function()
	local world, people = start()
	local before = #world.game.Workspace:GetDescendants()
	succeed(world, people.owner, "fireworks bob short gold")
	local first
	for name, player in people do
		local updates = told(world, player)
		expect(#updates, 1, `messages for {name}`)
		local params = updates[1].Params
		first = first or params
		expect(params.Seed, first.Seed, "the seed")
		expect(params.At, first.At, "the moment")
		expect(params.Style, "gold", "the style")
		expect(params.Length, "short", "the length")
	end
	-- In front of Bob, who looks north, on the ground.
	assert((first.Position - Vector3.new(30, 0, -260)).Magnitude < 0.01, tostring(first.Position))
	local away = CFrame.Angles(0, first.Heading, 0) * Vector3.zAxis
	assert((away + Vector3.zAxis).Magnitude < 1e-4, `it faces {away}`)
	expect(#world.game.Workspace:GetDescendants(), before, "instances on the server")
	world:run(20)
	expect(#told(world, people.bob), 1, "messages while it runs")
	world:assertNoErrors()
end)

test("it is for whoever has the right, and its words are completed and checked", function()
	local world, people = start()
	refuse(world, people.bob, "fireworks", "")
	refuse(world, people.owner, "fireworks me forever", "")
	refuse(world, people.owner, "fireworks me short banana", "")
	refuse(world, people.owner, "stopfireworks", "There are no fireworks")
	local works, message = run(world, people.owner, "fireworks")
	local seconds =
		tonumber(string.match(message, "^Fireworks start in front of you%. They last about (%d+) seconds%.$"))
	assert(works and seconds and math.abs(seconds - 60) <= 5, message)
	expect(told(world, people.owner)[1].Params.Style, "classic", "the usual style")
	world:assertNoErrors()
end)

test("there is one show at a time, which stopfireworks ends for everyone", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.owner, "fireworks me")
	refuse(world, people.admin, "fireworks me", "There are fireworks already")
	world:run(8)
	assert(baseOn(world, client), "there is nothing in the sky")
	succeed(world, people.admin, "stopfireworks", "Stopped the fireworks.")
	world:run(0.7)
	expect(baseOn(world, client), nil, "what is left in the sky")
	refuse(world, people.admin, "unfireworks", "There are no fireworks")
	succeed(world, people.owner, "fireworks me short")
	world:run(LEAD + 28 + LINGER)
	succeed(world, people.owner, "fireworks me short")
	world:assertNoErrors()
end)

test("whoever joins in the middle sees the rest, and nobody sees it after its end", function()
	local world, people = start()
	succeed(world, people.owner, "fireworks me short")
	world:run(12)
	local cal = world:addPlayer({ Name = "Cal", UserId = 40 })
	local client = world:bootClient(cal)
	world:run(1)
	local updates = told(world, cal)
	assert(#updates >= 1, "nobody told Cal")
	expect(updates[1].Params.At, told(world, people.bob)[1].Params.At, "the moment")
	-- There may be few just between two bursts.
	local most = 0
	for _ = 1, 20 do
		world:run(0.25)
		client:run(function()
			local lit = 0
			for _, trail in world.game.Workspace.KeystoneFireworks:GetDescendants() do
				lit += if trail:IsA("Trail") and trail.Enabled then 1 else 0
			end
			most = math.max(most, lit)
		end)
	end
	assert(most > 10, `Cal sees {most} stars`)
	world:run(27)
	expect(baseOn(world, client), nil, "what Cal still sees")
	local dee = world:addPlayer({ Name = "Dee", UserId = 41 })
	world:run(0.5)
	expect(#told(world, dee), 0, "messages for Dee")
	world:assertNoErrors()
end)

test("someone who comes late doesn't see everything burst that they missed", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local stop = begin(world, client, { late = 18, tier = "high" })
	world:run(1 / 60)
	client:run(function()
		local lit = 0
		for _, instance in world.game.Workspace.KeystoneFireworks:GetDescendants() do
			lit += if instance:IsA("Trail") and instance.Enabled then 1 else 0
		end
		assert(lit <= 8, `{lit} stars show up at once`)
	end)
	client:run(stop)
	world:assertNoErrors()
end)

test("an invisible player isn't given away, and the show stays where it is", function()
	local world, people = start()
	succeed(world, people.owner, "invisible bob")
	refuse(world, people.owner, "fireworks bob", "Bob is invisible")
	-- Those below them get the same answer as always, and don't learn that they are.
	local _, seen = run(world, people.admin, "fireworks owner")
	succeed(world, people.owner, "invisible me")
	refuse(world, people.admin, "fireworks owner", seen)
	succeed(world, people.owner, "visible me")
	succeed(world, people.owner, "visible bob")
	succeed(world, people.owner, "fireworks bob && invisible bob")
	people.bob.Character:PivotTo(CFrame.new(500, 3, 0))
	world:run(10)
	local updates = told(world, people.owner)
	expect(#updates, 1, "messages")
	assert(updates[1].Params.Position.X < 100, "it followed Bob")
	world:assertNoErrors()
end)

test("it works without ground, and needs a living character", function()
	local world, people = start({ floor = 60 })
	succeed(world, people.owner, "fireworks me")
	local params = told(world, people.owner)[1].Params
	assert((params.Position - Vector3.new(0, 0, -260)).Magnitude < 0.01, tostring(params.Position))
	succeed(world, people.owner, "stopfireworks")
	people.bob.Character:Destroy()
	people.bob.Character = nil
	refuse(world, people.owner, "fireworks bob", "Bob doesn't have a living character")
	world:removePlayer(people.owner)
	world:assertNoErrors()
end)

test("nobody is moved, hurt or changed", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local stood, health = {}, {}
	for name, player in people do
		stood[name] = player.Character:GetPivot()
		health[name] = player.Character.Humanoid.Health
	end
	succeed(world, people.owner, "fireworks bob short")
	for _ = 1, 30 do
		world:run(1)
		client:run(function()
			local base = world.game.Workspace:FindFirstChild("KeystoneFireworks")
			for _, instance in base and base:GetDescendants() or {} do
				if instance:IsA("BasePart") then
					assert(
						instance.Anchored
							and not instance.CanCollide
							and not instance.CanTouch
							and not instance.CanQuery,
						`{instance:GetFullName()} gets in the way`
					)
				end
			end
		end)
	end
	for name, player in people do
		expect(player.Character:GetPivot(), stood[name], `where {name} is`)
		expect(player.Character.Humanoid.Health, health[name], `the health of {name}`)
	end
	world:assertNoErrors()
end)

test("everything is gone and as before in the end, on each kind of device, by day and night", function()
	for _, clock in { 0, 14 } do
		for _, device in { "desktop", "phone" } do
			local world, people = start({ clock = clock })
			local client = world:bootClient(people.bob, if device == "phone" then PHONE else nil)
			world:run(1)
			local before = snapshot(client, places(world, client))
			succeed(world, people.owner, "fireworks bob short")
			world:run(LEAD + 28 + LINGER + 1)
			same(before, snapshot(client, places(world, client)))
			world:assertNoErrors()
		end
	end
end)

test("stopping at any moment leaves nothing either", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local before = snapshot(client, places(world, client))
	for _, seconds in { 0.05, 2, 6.3, 15, 25 } do
		succeed(world, people.owner, "fireworks bob short")
		world:run(seconds)
		succeed(world, people.owner, "stopfireworks")
		world:run(1)
		same(before, snapshot(client, places(world, client)))
	end
	world:assertNoErrors()
end)

test("a new camera and an emptied Workspace are fine in the middle of it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	begin(world, client, { tier = "high" })
	world:run(8)
	local function lens()
		return client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			return camera:FindFirstChild("KeystoneFireworks")
		end)
	end
	assert(lens(), "nothing shines")
	client:run(function()
		local workspace = world.game.Workspace
		local old = workspace.CurrentCamera
		local camera = client:env().Instance.new("Camera")
		camera.Parent = workspace
		workspace.CurrentCamera = camera
		old:Destroy()
	end)
	world:run(0.2)
	assert(lens(), "the new camera has no effect")
	client:run(function()
		world.game.Workspace.KeystoneFireworks:Destroy()
	end)
	world:run(0.5)
	expect(lens(), nil, "what stayed in the camera")
	world:assertNoErrors()
end)

test("time, weather and lighting commands work while it runs, and keep what they set", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	succeed(world, people.owner, "fireworks me short")
	world:run(6)
	succeed(world, people.owner, "time 14")
	succeed(world, people.owner, "rain")
	succeed(world, people.owner, "ambient red")
	-- What burned already when it became day keeps its looks until it is out.
	world:run(8)
	client:run(function()
		-- By day there is nothing to light up, and no light is added to the sky.
		for _, instance in world.game.Workspace.KeystoneFireworks:GetDescendants() do
			if instance:IsA("Light") then
				expect(instance.Enabled and instance.Brightness > 0.3, false, "whether it lights up the day")
			elseif instance:IsA("Trail") and instance.Enabled then
				expect(instance.LightEmission, 0, "the light that is added")
			end
		end
	end)
	succeed(world, people.owner, "stopfireworks")
	expect(math.round(world.game.Lighting.ClockTime), 14, "the time of day")
	succeed(world, people.owner, "clearweather")
	succeed(world, people.owner, "restorelighting")
	expect(world.game.Lighting.ClockTime, 0, "the time of day after restorelighting")
	world:assertNoErrors()
end)

test("with reduced motion nothing lights up, glows or pops, and bursts are far apart", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	world:run(1)
	-- Stars of a crossette would light up a second time.
	begin(world, client, { tier = "high", length = "medium", style = "peony" })
	local bursts, wasLit, last, least = 0, {}, -math.huge, math.huge
	for step = 1, 50 * 20 do
		world:run(1 / 20)
		client:run(function()
			expect(#world.game.Workspace.CurrentCamera:GetChildren(), 0, "effects in the camera")
			local base = world.game.Workspace:FindFirstChild("KeystoneFireworks")
			local fresh = 0
			for _, instance in base and base:GetDescendants() or {} do
				assert(not instance:IsA("Light"), "there is a light")
				assert(instance.Name ~= "Halo", "there is a glow")
				if instance:IsA("Trail") then
					-- The fan at the beginning goes up, it doesn't burst.
					if instance.Enabled and not wasLit[instance] then
						fresh += 1
					end
					wasLit[instance] = instance.Enabled
				end
			end
			-- Shells of one moment burst a bit apart.
			if fresh > 10 and step / 20 - last > 0.15 then
				bursts += 1
				least = math.min(least, step / 20 - last)
				last = step / 20
			end
		end)
	end
	assert(bursts >= 5, `only {bursts} bursts`)
	assert(least >= 1.9, `two bursts are {least} seconds apart`)
	world:assertNoErrors()
end)

test("lights on the ground follow slowly, however many shells burst", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	begin(world, client, { tier = "high" })
	local turns, highest = {}, 0
	local extreme, direction = 0, 1
	for step = 1, 34 * 60 do
		world:run(1 / 60)
		local now = client:run(function()
			local base = world.game.Workspace:FindFirstChild("KeystoneFireworks")
			local most = 0
			for _, instance in base and base:GetDescendants() or {} do
				if instance:IsA("PointLight") then
					assert(instance.Range <= 120, "a light reaches farther than the engine lets it")
					most = math.max(most, if instance.Enabled then instance.Brightness else 0)
				end
			end
			return most
		end)
		highest = math.max(highest, now)
		-- Changes by a tenth of the brightest that it can be count.
		if (now - extreme) * direction > 0 then
			extreme = now
		elseif math.abs(now - extreme) > 0.11 then
			direction, extreme = -direction, now
			table.insert(turns, step / 60)
		end
	end
	assert(highest > 0.4, `the brightest was {highest}`)
	assert(highest <= 1.2, `the brightest was {highest}`)
	for index, at in turns do
		local after = turns[index + 6]
		assert(not after or after - at > 1, `six changes from {at} to {after}`)
	end
	world:assertNoErrors()
end)

test("tails and sparks stretch along their way, not across it", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local streaks = 0
	begin(world, client, { tier = "high", style = "peony" })
	for _ = 1, 60 do
		world:run(0.2)
		client:run(function()
			for _, instance in world.game.Workspace.KeystoneFireworks:GetDescendants() do
				if
					instance:IsA("ParticleEmitter")
					and instance.Orientation == Enum.ParticleOrientation.VelocityParallel
				then
					streaks += 1
					for _, point in instance.Squash.Keypoints do
						assert(point.Value <= 0, `{instance:GetFullName()} has a Squash of {point.Value}`)
					end
				end
			end
		end)
	end
	assert(streaks > 0, "there are no streaks")
	world:assertNoErrors()
end)

test("every burst is heard after it is seen, where it is, and a quiet show is quieter", function()
	local function listen(style)
		local world, people = start()
		local client = world:bootClient(people.bob)
		world:run(1)
		local heard = {}
		client:require(world.game.ReplicatedStorage.Keystone.Client.Sounds).Play = function(name, options)
			table.insert(heard, { Name = name, Options = options })
			return function() end
		end
		begin(world, client, { style = style, tier = "low" })
		world:run(LEAD + 28)
		world:assertNoErrors()
		local counts, loudest = {}, 0
		for _, one in heard do
			counts[one.Name] = (counts[one.Name] or 0) + 1
			loudest = math.max(loudest, one.Options.Volume)
			expect(one.Options.Travels, true, `whether {one.Name} takes its time`)
			assert(one.Options.Place.Z < -100, `{one.Name} is at {one.Options.Place}`)
		end
		return counts, loudest
	end
	local counts, loudest = listen("classic")
	assert(counts.FireworkThump > 10 and counts.FireworkBreak > 5 and counts.FireworkBreakBig > 3)
	expect(loudest, 1, "the loudest")
	counts, loudest = listen("quiet")
	expect(counts.FireworkWhistle, nil, "whistles in a quiet show")
	assert(loudest < 0.5, `a quiet show has a volume of {loudest}`)
end)

test("whoever is far away only hears a rumble, and sees it once they come nearer", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local heard = {}
	client:require(world.game.ReplicatedStorage.Keystone.Client.Sounds).Play = function(name)
		heard[name] = true
		return function() end
	end
	local stop = begin(world, client, { position = Vector3.new(0, 0, -1200) })
	world:run(12)
	expect(next(heard), "FireworkBreakFar", "what is heard")
	expect(next(heard, "FireworkBreakFar"), nil, "what else is heard")
	client:run(stop)
	world:run(1)
	local function count()
		return client:run(function()
			local trails, lit = 0, 0
			for _, instance in world.game.Workspace.KeystoneFireworks:GetDescendants() do
				if instance:IsA("Trail") then
					trails += 1
					lit += if instance.Enabled then 1 else 0
				end
			end
			return { trails, lit }
		end)
	end
	begin(world, client, { position = Vector3.new(0, 0, -3000), length = "medium" })
	world:run(9)
	expect(count()[1], 0, "stars that are made that far away")
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 10, -2740)
	end)
	world:run(5)
	assert(count()[1] > 160, `{count()[1]} stars are made for someone who came near`)
	local most = 0
	for _ = 1, 20 do
		world:run(0.2)
		most = math.max(most, count()[2])
	end
	assert(most > 30, `{most} stars burn for someone who came near`)
	world:assertNoErrors()
end)

--- The plan of what a device draws, from a client's modules.
local function planner(world, client)
	local Fireworks = world.game.ReplicatedStorage.Keystone.Features.Fireworks.Client.Effects.Fireworks
	return client:require(Fireworks.Plan), client:require(Fireworks.Kinds), client:require(Fireworks.Tiers)
end

test("the finale is as full as what comes before it, on each kind of device", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	local Plan, Kinds, Tiers = planner(world, client)
	local Show = showIn(world)
	-- Stars and what stands in for them, in half of the shells at least.
	local wanted = { low = { 32, 45 }, medium = { 45, 70 }, high = { 60, 90 } }
	for name, tier in Tiers.All do
		local finale, crown, left, total = {}, {}, 0, 0
		for seed = 1, 40 do
			local shells = Show.compose(seed, "medium", "classic")
			local planned = Plan.make(shells, { Tier = tier, Reduced = false, Strain = 1 })
			total += #shells
			left += #shells - #planned
			local last = 0
			for _, shell in shells do
				last = if shell.Kind == "salute" then last else math.max(last, shell.At)
			end
			for _, one in planned do
				local shell, kind = one.Shell, Kinds[one.Shell.Kind]
				if shell.Rise == 0 or shell.Kind == "salute" or shell.At < last - 8 then
					continue
				end
				local seen = one.Stars * if kind.Splits then 4 else 1
				for _, layer in kind.Layers do
					if layer.Kind == "streaks" then
						seen += layer.Count * (1 - one.Stars / kind.Stars) * one.Streaks
					elseif layer.Kind == "stars" then
						seen += layer.Count * one.Particles
					end
				end
				table.insert(if shell.At > last - 0.1 then crown else finale, seen)
			end
		end
		table.sort(finale)
		table.sort(crown)
		local middle, high = finale[#finale // 2], crown[#crown // 2]
		assert(
			middle >= wanted[name][1],
			`half of the finale's shells have less than {middle} stars on {name}`
		)
		assert(high >= wanted[name][2], `half of the crown's shells have less than {high} stars on {name}`)
		assert(left <= 0.04 * total, `{left} of {total} shells are left out on {name}`)
	end
end)

test("shells never plan for more stars than there are, and make room for new ones", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	local Plan, Kinds, Tiers = planner(world, client)
	local Show = showIn(world)
	for _, tier in Tiers.All do
		for _, style in Show.STYLES do
			for seed = 1, 6 do
				for _, strain in { 1, 0.5 } do
					local shells = Show.compose(seed, "long", style)
					local planned = Plan.make(shells, { Tier = tier, Reduced = false, Strain = strain })
					for _, now in planned do
						local at = now.Shell.At - Plan.READY
						local used = 0
						for _, one in planned do
							local kind, from = Kinds[one.Shell.Kind], one.Shell.At - Plan.READY
							if from <= at and at < one.Shell.At + one.Life then
								used += one.Stars * if kind.Splits then 4 else 1
							end
							if one.Shell.Rise > 0 and one.Launch <= at and at < one.Shell.At then
								used += 1
							end
						end
						assert(
							used <= tier.Stars * strain,
							`{style} {seed} {tier.Name}: {used} stars at {at} seconds`
						)
						assert(now.Life <= LINGER, `a {now.Shell.Kind} lives for {now.Life} seconds`)
					end
				end
			end
		end
	end
end)

test("a long show has every kind in it, and shows open and end differently", function()
	local world = start()
	local Show = showIn(world)
	local openings, crowns, breaths = {}, {}, {}
	for seed = 1, 60 do
		local shells = Show.compose(seed, "long", "classic")
		local seen = {}
		local opening, crown = {}, {}
		local lastMoment = 0
		for _, shell in shells do
			seen[shell.Kind] = true
			if shell.Kind ~= "salute" then
				lastMoment = math.max(lastMoment, shell.Moment)
			end
			if shell.At < 5 then
				table.insert(opening, shell.Kind)
			end
			if shell.Slow > 1 then
				breaths[shell.Kind] = true
			end
		end
		for _, shell in shells do
			if shell.Moment == lastMoment then
				table.insert(crown, shell.Kind)
			end
		end
		openings[table.concat(opening, " ")] = true
		crowns[table.concat(crown, " ")] = true
		for _, kind in Show.STYLES do
			if string.find("classic gold colorful quiet", kind, 1, true) == nil then
				assert(seen[kind], `show {seed} has no {kind}`)
			end
		end
	end
	local function count(list)
		local all = 0
		for _ in list do
			all += 1
		end
		return all
	end
	assert(count(openings) > 10, `{count(openings)} openings`)
	assert(count(crowns) >= 5, `{count(crowns)} crowns`)
	expect(count(breaths), 3, "kinds in the breath")
end)

test("asking for less motion counts at once, and keeps what bursts together together", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	local Plan, _, Tiers = planner(world, client)
	local Show = showIn(world)
	for seed = 1, 40 do
		local shells = Show.compose(seed, "medium", "classic")
		local planned = Plan.make(shells, { Tier = Tiers.All.high, Reduced = true, Strain = 1 })
		local wanted, got, crown = {}, {}, 0
		for _, shell in shells do
			if shell.Kind ~= "salute" and shell.Kind ~= "crackle" then
				wanted[shell.Moment] = (wanted[shell.Moment] or 0) + 1
				crown = math.max(crown, shell.Moment)
			end
		end
		for _, one in planned do
			got[one.Shell.Moment] = (got[one.Shell.Moment] or 0) + 1
		end
		assert(got[crown], `show {seed} has no crown`)
		for moment, count in got do
			expect(count, wanted[moment], `shells in moment {moment} of show {seed}`)
		end
	end

	world:run(1)
	begin(world, client, { tier = "high", length = "medium" })
	world:run(12)
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	world:run(2.5)
	for _ = 1, 40 do
		world:run(0.5)
		client:run(function()
			expect(#world.game.Workspace.CurrentCamera:GetChildren(), 0, "effects in the camera")
			for _, instance in world.game.Workspace.KeystoneFireworks:GetDescendants() do
				assert(not instance:IsA("Light"), "there is still a light")
				assert(instance.Name ~= "Halo", "there is still a glow")
			end
		end)
	end
	client:set(world:service("GuiService"), "ReducedMotionEnabled", false)
	world:run(1)
	client:run(function()
		expect(#world.game.Workspace.CurrentCamera:GetChildren(), 1, "effects in the camera")
	end)
	world:assertNoErrors()
end)

test("no frame has to make many things, also for someone who joins in the finale", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	for _, late in { 0, 17 } do
		local stop = begin(world, client, { tier = "high", late = late })
		local before, most, lit = 0, 0, 0
		for step = 1, 60 * 8 do
			world:step(1 / 60)
			local now = client:run(function()
				local trails = 0
				for _, instance in world.game.Workspace.KeystoneFireworks:GetDescendants() do
					if instance:IsA("Trail") then
						trails += 1
						lit = math.max(lit, if instance.Enabled then step else 0)
					end
				end
				return trails
			end)
			most, before = math.max(most, now - before), now
		end
		assert(most <= 5, `{most} stars are made in one frame`)
		assert(before > 480, `{before} stars are made in 8 seconds`)
		assert(lit > 0, "nothing burns")
		client:run(stop)
		world:run(1)
	end
	world:assertNoErrors()
end)

test(
	"by day nothing adds light and colours are deep, and with reduced motion everything is darker",
	function()
		local world, people = start()
		local client = world:bootClient(people.bob)
		local Look = client:require(
			world.game.ReplicatedStorage.Keystone.Features.Fireworks.Client.Effects.Fireworks.Look
		)
		for name, palette in Look.PALETTES do
			for _, kind in { "star", "charcoal", "glitter", "rising", "comet", "trunk" } do
				local night = Look.tail(palette.Star, kind, false, false)
				local calm = Look.tail(palette.Star, kind, false, true)
				local day = Look.tail(palette.Star, kind, true, false)
				expect(night.LightEmission, 1, `light of a {name} {kind} at night`)
				expect(day.LightEmission, 0, `light of a {name} {kind} by day`)
				assert(calm.Brightness < 0.5 * night.Brightness, `a calm {name} {kind} is as bright as any`)
				-- Silver is white by day.
				local _, before = palette.Star:ToHSV()
				local _, after = day.Color.Keypoints[2].Value:ToHSV()
				assert(name == "silver" or after >= before - 1e-3, `a {name} {kind} is paler by day`)
			end
		end
	end
)

test("a stopped show goes out within a moment, not in one frame", function()
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	local stop = begin(world, client, { tier = "high" })
	world:run(20)
	client:run(stop)
	world:run(0.25)
	client:run(function()
		local base = world.game.Workspace:FindFirstChild("KeystoneFireworks")
		assert(base, "it is gone at once")
		for _, instance in base:GetDescendants() do
			if instance:IsA("Trail") then
				expect(instance.Enabled, false, "whether a star still burns")
			end
		end
	end)
	world:run(0.35)
	expect(baseOn(world, client), nil, "what is left")
	client:run(stop)
	world:assertNoErrors()
end)

test("by day the answer says that fireworks look best at night", function()
	local world, people = start({ clock = 14 })
	local works, message = run(world, people.owner, "fireworks me short")
	assert(works and string.find(message, "best at night", 1, true), message)
	succeed(world, people.owner, "stopfireworks")
	succeed(world, people.owner, "time 0")
	works, message = run(world, people.owner, "fireworks me short")
	assert(works and not string.find(message, "best at night", 1, true), message)
	world:assertNoErrors()
end)

test("each tier stays within its limits, also in the finale", function()
	local limits = {
		low = { Stars = 150, PointLight = 1, BloomEffect = 0, Halo = 0 },
		medium = { Stars = 340, PointLight = 1, BloomEffect = 1, Halo = 2 },
		high = { Stars = 700, PointLight = 2, BloomEffect = 1, Halo = 5 },
	}
	local world, people = start()
	local client = world:bootClient(people.bob)
	world:run(1)
	for tier, most in limits do
		local peak = { Stars = 0, Trails = 0, Emitters = 0, PointLight = 0, BloomEffect = 0, Halo = 0 }
		for _, style in { "classic", "crossette", "willow" } do
			local stop = begin(world, client, { tier = tier, style = style, seed = 21 })
			for _ = 1, 36 * 4 do
				world:run(1 / 4)
				client:run(function()
					local now =
						{ Stars = 0, Trails = 0, Emitters = 0, PointLight = 0, BloomEffect = 0, Halo = 0 }
					local base = world.game.Workspace:FindFirstChild("KeystoneFireworks")
					for _, instance in base and base:GetDescendants() or {} do
						if instance:IsA("Trail") then
							now.Trails += 1
							now.Stars += if instance.Enabled then 1 else 0
						elseif instance:IsA("ParticleEmitter") then
							now.Emitters += 1
						elseif instance.Name == "Halo" then
							now.Halo += 1
						elseif now[instance.ClassName] then
							now[instance.ClassName] += 1
						end
					end
					for _, instance in world.game.Workspace.CurrentCamera:GetChildren() do
						now[instance.ClassName] += 1
					end
					for name, count in now do
						peak[name] = math.max(peak[name], count)
					end
				end)
			end
			client:run(stop)
		end
		for name, limit in most do
			assert((peak[name] or 0) <= limit, `{tier} has {peak[name]} of {name}, more than {limit}`)
		end
		assert(peak.Trails <= most.Stars, `{tier} has made {peak.Trails} trails`)
		Harness.note(
			`{tier}: {peak.Stars} stars at once, {peak.Trails} trails made, {peak.Emitters} emitters, `
				.. `{peak.PointLight} lights`
		)
	end
	world:assertNoErrors()
end)

Harness.finish()
