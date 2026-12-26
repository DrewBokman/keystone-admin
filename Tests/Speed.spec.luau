--[[
	What runs often does no more than it has to, and still shows what it should. These count what scripts do
	instead of timing them, since times in the harness say nothing about Roblox. The exception is xray, where
	only the growth with the map counts.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Enum, Vector3 = Harness.types.CFrame, Harness.types.Enum, Harness.types.Vector3
local test = Harness.test

local OWNER, HELPER, PEOPLE = 1, 4, 40

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

--- A full server with a client for the owner, who sees everyone else.
local function start(options: { WithoutAntiCheat: boolean }?)
	local world = Harness.new({
		creatorId = OWNER,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			config.AntiCheat.Client = not (options and options.WithoutAntiCheat)
			for _, role in config.Roles do
				if role.Id == "helper" then
					role.Members.Users = { HELPER }
				end
			end
		end,
	})
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	local others = {}
	for index = 1, PEOPLE - 1 do
		others[index] = world:addPlayer({ Name = `Person_{index}`, UserId = 100 + index })
	end
	world:run(1)
	for index, player in others do
		player.Character:PivotTo(CFrame.new((index % 8 - 4) * 9, 3, -30 - index // 8 * 12))
	end
	local client = world:bootClient(owner)
	world:run(3)
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 12, 15) * CFrame.Angles(-0.2, 0, 0)
	end)
	return world, client, owner, others
end

local function command(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
end

--- Properties that a client's scripts set per frame, also to what they are already.
local function countWrites(world, client, frames: number, each: ((frame: number) -> ())?): number
	local before = client.side.writes
	for frame = 1, frames do
		if each then
			each(frame)
		end
		world:step()
	end
	return (client.side.writes - before) / frames
end

test("nothing runs on a client while the interface is closed", function()
	-- The anti-cheat's scripts answer the server all the time, whatever is open.
	local world, client = start({ WithoutAntiCheat = true })
	for _, key in { Enum.KeyCode.F4, Enum.KeyCode.Semicolon } do
		client:tapKey(key)
		world:run(1)
		client:tapKey(if key == Enum.KeyCode.F4 then key else Enum.KeyCode.Escape)
		world:run(1)
	end
	world:run(5)
	local scheduler, runs = world.scheduler, 0
	local resume = scheduler.resume
	scheduler.resume = function(self, thread, side, ...)
		runs += if side == client.side then 1 else 0
		return resume(self, thread, side, ...)
	end
	world:run(5)
	scheduler.resume = nil
	expect(runs, 0, "how often scripts ran in 5 seconds")
	world:assertNoErrors()
end)

test("marks and boxes are only written when something moves", function()
	local world, client, owner, others = start()
	--- One step to the side per frame for everyone.
	local function walk(frame: number)
		for index, player in others do
			local x = (index % 8 - 4) * 9 + math.sin(frame / 30) * 3
			player.Character.HumanoidRootPart.CFrame = CFrame.new(x, 3, -30 - index // 8 * 12)
		end
	end
	for _, case in
		{
			-- Standing still leaves the texts, which take turns.
			{ Start = "esp", Stop = "unesp", Still = 40, Walking = 160 },
			{ Start = "track all", Stop = "untrack", Still = 40, Walking = 80 },
			{ Start = "hitboxes", Stop = "unhitboxes", Still = 1, Walking = 1 },
		}
	do
		command(world, owner, case.Start)
		world:run(4)
		local still = countWrites(world, client, 60)
		assert(still <= case.Still, `{case.Start} writes {still} properties per frame while nobody moves`)
		local walking = countWrites(world, client, 60, walk)
		assert(walking <= case.Walking, `{case.Start} writes {walking} properties per frame while all walk`)
		command(world, owner, case.Stop)
		world:run(1)
	end
	world:assertNoErrors()
end)

--- Everything that marks and boxes show at the moment.
local function draws(world, client): string
	local lines = {}
	client:run(function()
		for _, object in client:gui().KeystoneMarks:GetDescendants() do
			if object:IsA("GuiObject") then
				local look = if object:IsA("TextLabel")
					then object.Text
					else tostring(object.BackgroundColor3)
				local place = `{object.Position} {object.Size} {object.Rotation}`
				table.insert(
					lines,
					`{object:GetFullName()} {if object.Visible then `{place} {look}` else "hidden"}`
				)
			end
		end
		for _, box in world.game.Workspace.KeystoneHitboxes:GetChildren() do
			if box.Visible then
				table.insert(lines, `{box.Adornee:GetFullName()} {box.Size} {box.Color3}`)
			end
		end
	end)
	table.sort(lines)
	return table.concat(lines, "\n")
end

test("marks and boxes that were there all along look like new ones", function()
	local world, client, owner, others = start()
	local function turnAround()
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CFrame *= CFrame.Angles(0, math.pi, 0)
		end)
	end
	-- Few enough that every label has room, since which ones move depends on who was there first.
	local starting = "esp person_1,person_2,person_3,person_4 && track person_5,person_6 && hitboxes"
	command(world, owner, starting)
	world:run(2)
	-- Out of view and back, on another screen, with other colours, parts and characters.
	turnAround()
	world:run(1)
	assert(string.find(draws(world, client), "Dot hidden"), "nobody is pointed at")
	client:resize(Harness.types.Vector2.new(1000, 640))
	others[3].Character.Head.Size *= 3
	command(world, owner, "respawn person_4,person_5 && theme paper")
	world:run(1)
	for index = 4, 5 do
		others[index].Character:PivotTo(CFrame.new(index * 5 - 20, 3, -25))
	end
	turnAround()
	world:run(3)
	local before = draws(world, client)
	command(world, owner, "unesp && untrack && unhitboxes && " .. starting)
	world:run(3)
	local after = draws(world, client)
	assert(#before > 10000, "there is little to see")
	assert(before == after, "something still looks like it did earlier")
	world:assertNoErrors()
end)

test("lights and particles of a disco are only switched when the distance changes that", function()
	local world, client, owner = start()
	command(world, owner, "disco 60")
	world:run(2)
	local writes = countWrites(world, client, 60)
	assert(writes <= 15, `a disco writes {writes} properties per frame`)

	--- How many are on, and how many there are.
	local function count(class: string): (number, number)
		local on, all = 0, 0
		for _, instance in world.game.Workspace.KeystoneDisco:GetDescendants() do
			if instance:IsA(class) then
				all += 1
				on += if instance.Enabled then 1 else 0
			end
		end
		return on, all
	end
	local function look(distance: number, isOn: boolean)
		client:run(function()
			world.game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 12, distance)
			world.scheduler:wait()
			world.scheduler:wait()
			for _, class in { "SpotLight", "ParticleEmitter" } do
				local on, all = count(class)
				assert(all > 0, `there is no {class}`)
				expect(on, if isOn then all else 0, `{class} from {distance} studs`)
			end
		end)
	end
	look(20, true)
	look(1000, false)
	look(20, true)
	world:assertNoErrors()
end)

test("a new list only goes to those who have a command for it", function()
	local world, _, owner, others = start()
	local helper = world:addPlayer({ Name = "Helga", UserId = HELPER })
	local request = world.game.ReplicatedStorage.Keystone.Request
	world:run(1)
	for _, player in { helper, others[1], others[2] } do
		assert(world:invokeRemote(player, request, "hello").Ok)
	end
	world:run(1)
	--- The catalogs that were sent since, by name.
	local seen = #world.traffic
	local function sent()
		local catalogs = {}
		for index = seen + 1, #world.traffic do
			local entry = world.traffic[index]
			if entry.direction == "client" and entry.arguments[1] == "catalog" then
				catalogs[entry.player] = entry.arguments[2]
			end
		end
		seen = #world.traffic
		return catalogs
	end

	local tool = Instances.new(world, "Tool").proxy
	tool.Name = "Bow"
	tool.Parent = world.game.ServerStorage
	world:run(0.2)
	local catalogs = sent()
	assert(table.find(catalogs[owner.Name].Lists.tool, "Bow"), "the owner wasn't told of a new tool")
	for _, player in { helper, others[1], others[2] } do
		expect(catalogs[player.Name], nil, `what {player.Name} was sent for a tool they can't give`)
	end

	-- New commands are for everyone, and don't leave old lists behind.
	local api = world:require(world.game.ServerScriptService.Keystone.API)
	api.AddCommand({
		Name = "aardvark",
		Category = "Economy",
		Description = "Comes first.",
		Run = function()
			return "Done."
		end,
	})
	world:run(0.2)
	catalogs = sent()
	expect(catalogs[owner.Name].Commands[1].Name, "aardvark", "the owner's first command")
	for _, player in { helper, others[1] } do
		assert(catalogs[player.Name], `{player.Name} got no new catalog`)
		-- Players without a role are told of no commands at all.
		local first = catalogs[player.Name].Commands[1]
		assert(not first or first.Name ~= "aardvark", `{player.Name} was told of the command`)
	end
	command(world, owner, "aardvark")

	-- A new role brings the lists of its commands along, and what is new in them from then on.
	command(world, owner, "setrole helga admin")
	world:run(0.2)
	assert(table.find(sent()[helper.Name].Lists.tool, "Bow"), "a new admin wasn't told of the tools")
	tool.Name = "Crossbow"
	tool.Parent = nil
	tool.Parent = world.game.ServerStorage
	world:run(0.2)
	catalogs = sent()
	assert(table.find(catalogs[helper.Name].Lists.tool, "Crossbow"), "an admin wasn't told of a new tool")
	expect(catalogs[others[1].Name], nil, "what a player was sent for it")
	command(world, owner, "removerole helga")
	world:run(0.2)
	expect(sent()[helper.Name].Lists.tool, nil, "the tools that a former admin is told of")
	world:assertNoErrors()
end)

--- Parts that xray puts back per frame here.
local PARTS_PER_FRAME = 2000

--- What the scripts on the server do per frame for the anti-cheat while a full server does something: the difference to
--- the same without it. Each says where somebody is after so many seconds.
local function countAntiCheat(where: (index: number, seconds: number) -> any): { [string]: number }
	local FRAMES = 180
	local function count(isOn: boolean): { [string]: number }
		local world = Harness.new({
			creatorId = OWNER,
			configure = function(config)
				config.AntiCheat.Enabled = isOn
			end,
		})
		world:bootServer()
		local people = {}
		for index = 1, PEOPLE do
			people[index] = world:addPlayer({ Name = `Person_{index}`, UserId = 100 + index })
		end
		world:run(1)
		local function place(seconds: number)
			for index, player in people do
				world:moveCharacter(player, where(index, seconds))
			end
		end
		place(0)
		-- Until spawning is over.
		world:run(6)
		local side = world.server
		local reads, heard, calls = side.reads, side.heard, table.clone(side.calls)
		for frame = 1, FRAMES do
			place(frame / 60)
			world:step()
		end
		local result =
			{ reads = (side.reads - reads) / FRAMES, heard = (side.heard - heard) / FRAMES, calls = 0 }
		for name, times in side.calls do
			local more = (times - (calls[name] or 0)) / FRAMES
			result[name] = more
			result.calls += more
		end
		world:assertNoErrors()
		return result
	end
	local with, without = count(true), count(false)
	for name, value in with do
		with[name] = value - (without[name] or 0)
	end
	return with
end

local function atMost(counts: { [string]: number }, name: string, most: number)
	local value = counts[name] or 0
	assert(
		value <= most,
		`{name}: {math.round(value * 100) / 100} per frame, and no more than {most} are needed`
	)
end

local function standAt(index: number): any
	return Vector3.new((index % 8 - 4) * 9, 3, index // 8 * 12 - 30)
end

test("the anti-cheat does little for 40 people who stand", function()
	local counts = countAntiCheat(standAt)
	-- Each is looked at every 0.15 seconds, which makes 4.4 per frame. Only one in seven needs a ray to the floor.
	atMost(counts, "Raycast", 1)
	atMost(counts, "GetPartBoundsInBox", 0)
	atMost(counts, "IsA", 2)
	atMost(counts, "calls", 20)
	atMost(counts, "reads", 110)
	atMost(counts, "heard", 2)
end)

test("the anti-cheat needs no new rays for every step of 40 people who walk", function()
	local counts = countAntiCheat(function(index, seconds)
		return standAt(index) + Vector3.new(0, 0, 16 * seconds)
	end)
	assert(counts.Raycast >= 1, "nobody was looked at")
	atMost(counts, "Raycast", 3.5)
	atMost(counts, "GetPartBoundsInBox", 0)
	atMost(counts, "calls", 22)
	atMost(counts, "reads", 110)
end)

--- Seconds of each frame in which xray is taken back on a map with so many parts. They are plain tables, since the
--- harness needs more time for a part than the script does. The script sees a clock that ends each of its
--- frames after the same number of parts, however fast the computer is.
local function timeXray(parts: number): { number }
	local map = table.create(parts)
	for index = 1, parts do
		map[index] = {
			LocalTransparencyModifier = 0,
			IsA = function(_, class)
				return class == "BasePart"
			end,
			IsDescendantOf = function()
				return true
			end,
			GetChildren = function()
				return {}
			end,
		}
	end
	local work: (() -> ())? = nil
	local function connection(callback)
		return {
			Disconnect = function()
				work = if work == callback then nil else work
			end,
		}
	end
	local services = {
		RunService = {
			Heartbeat = {
				Connect = function(_, callback)
					work = callback
					return connection(callback)
				end,
			},
		},
		Workspace = {
			DescendantAdded = { Connect = connection },
			DescendantRemoving = { Connect = connection },
			GetChildren = function()
				return table.clone(map)
			end,
		},
	}
	local looks = 0
	local start = luau.load(luau.compile(fs.readFile("src/Features/Watch/Client/Effects/Xray.luau")), {
		environment = {
			os = {
				-- It looks once as a frame begins, and then after every 50 parts.
				clock = function()
					looks += 1
					return if looks > PARTS_PER_FRAME / 50 then math.huge else 0
				end,
			},
			game = {
				GetService = function(_, name)
					return services[name]
				end,
			},
		},
	})()
	local frames = {}
	local function finish()
		while work do
			looks = 0
			local began = os.clock()
			work()
			table.insert(frames, os.clock() - began)
		end
	end
	local stop = start({ Transparency = 0.7 })
	finish()
	expect(map[parts].LocalTransparencyModifier, 0.7, "the last part")
	table.clear(frames)
	-- It already does some within the call, which isn't measured: 50 parts.
	looks = PARTS_PER_FRAME / 50 - 1
	stop()
	finish()
	for _, part in map do
		assert(part.LocalTransparencyModifier == 0, "a part stayed see-through")
	end
	return frames
end

test("putting a large map back takes xray as long per part as a small one", function()
	-- What is in the middle of many frames, because other programs get in the way of some.
	local function typical(parts: number, times: number): number
		local frames = {}
		for _ = 1, times do
			for _, seconds in timeXray(parts) do
				table.insert(frames, seconds)
			end
		end
		table.sort(frames)
		return frames[math.ceil(#frames / 2)]
	end
	local growth = typical(16000, 5) / typical(2000, 20)
	assert(growth < 3.3, `with 8 times the parts, a frame takes {math.round(growth * 10) / 10} times as long`)
end)

Harness.finish()
