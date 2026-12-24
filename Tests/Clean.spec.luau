--[[
	Every registered command, followed by whatever undoes it, for both kinds of bodies. Afterwards the
	game has to be as it was before: every instance and property, on the server and on two devices, and
	everything that listens or waits.

	Arguments are made up from their types, so a new command is covered without touching this file unless
	it needs a special line or has an undo command that isn't called "un" and its name.
]]

local Api = require("./Harness/Api")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Color3, Enum = Harness.types.CFrame, Harness.types.Color3, Harness.types.Enum
local Vector3 = Harness.types.Vector3
local test = Harness.test

local OWNER, BOB, ANN = 1, 30, 31
local HAT = 1001
--- Longest wait for what ends by itself, in seconds.
local SETTLE = 40

--- Values for arguments, by type. Numbers come from their limits.
local VALUES = {
	players = "bob",
	player = "bob",
	user = "bob",
	color = "red",
	text = "Hello there",
	string = "Hello",
	boolean = "on",
	duration = "1h",
	role = "helper",
	team = "blue",
	theme = "paper",
	tool = "sword",
	warp = "home",
}

--- Lines for commands whose arguments mean more than their type.
local LINES = {
	help = "help kick",
	time = "time 18:30",
	music = "music 1837",
	offset = "offset 1 0 1",
	position = "position 5 3 5",
	hat = `hat bob {HAT}`,
	poll = "poll Which map? | Desert | Forest",
	choose = "choose pizza, pasta",
	conga = "conga me bob",
	become = "become bob Offline",
	ban = "ban Offline 7d Cheating",
	unban = "unban Offline",
	baninfo = "baninfo Offline",
	jumppower = "jumppower bob 80",
	size = "size bob 2",
	health = "health bob 60",
	damage = "damage bob 10",
	fov = "fov 90",
	launch = "launch bob 50",
	gravity = "gravity 100",
	copytools = "copytools bob me",
	send = "send bob ann",
	swap = "swap bob ann",
}

--- What takes a command back, where that isn't "un" and its name.
local UNDO = {
	speed = "resetstats bob",
	jumppower = "resetstats bob",
	hipheight = "resetstats bob",
	damage = "heal bob",
	health = "respawn bob",
	kill = "respawn bob",
	removehats = "respawn bob",
	sit = "jump bob",
	team = "team bob red",
	give = "removetools bob",
	copytools = "removetools me && removetools bob",
	invisible = "visible bob",
	explode = "respawn bob",
	flyspeed = "unfly bob",
	setwarp = "removewarp hello",
	time = "restorelighting",
	day = "restorelighting",
	night = "restorelighting",
	brightness = "restorelighting",
	ambient = "restorelighting",
	fog = "restorelighting",
	nofog = "restorelighting",
	gravity = "restorelighting",
	musicvolume = "musicvolume 50",
	rain = "clearweather",
	snow = "clearweather",
	storm = "clearweather",
	bighead = "unheadsize bob",
	countdown = "stopcountdown",
	nuke = "stopnuke",
	poll = "endpoll",
	vote = "endpoll",
	setrole = "removerole bob",
	temprole = "removerole bob",
	theme = "theme graphite",
}

--- What has to be going on before a command does anything.
local BEFORE = {
	flyspeed = "fly bob",
	resetstats = "speed bob 30",
	removetools = "give bob sword",
	copytools = "give bob sword",
	["return"] = "bring bob",
	clearfx = "hearts bob && dance bob && giant bob",
	vote = "poll Shall we?",
	stopcountdown = "countdown 30",
	stopnuke = "nuke bob",
	endpoll = "poll Shall we?",
	restorelighting = "fog 100",
	clearweather = "rain",
	stopmusic = "music 1837",
	removewarp = "setwarp home",
	warp = "setwarp home",
	removerole = "setrole bob helper",
	unwarn = "warn bob Too loud && warn bob Too loud",
}

--- Takes back what BEFORE did, for commands that don't.
local AFTER = { warp = "removewarp home" }

--- Bodies of the older kind can't be stretched.
local ONLY_R15 = { width = true, unwidth = true, paper = true, unpaper = true }

--- These send people or the whole server away. Tests/Commands.spec.luau runs them.
local AWAY = { kick = true, place = true, rejoin = true, shutdown = true }

--- Undone by nothing, and not part of the world: they only leave a record or a message.
local function configure(config)
	config.Limits.CommandBurst = 100000
	config.Moderation.WarningsBeforeKick = 0
	for _, name in { "roll", "coinflip", "choose", "eightball", "nuke" } do
		config.Commands[name] = { Cooldown = 0 }
	end
end

------------------------------------------------------------------------------------------- snapshots

--- Physics, and what a person does with their own character.
local VOLATILE = {
	CFrame = true,
	Position = true,
	Orientation = true,
	Rotation = true,
	Focus = true,
	AssemblyLinearVelocity = true,
	AssemblyAngularVelocity = true,
	WalkToPoint = true,
	WalkToPart = true,
	Jump = true,
	ResetOnSpawn = true,
	Character = true,
	WorldPivot = true,
	TimeOfDay = true,
	-- Counts how often something moved them.
	["attribute Keystone_Moved"] = true,
}

local function write(value): string
	if type(value) == "number" then
		return string.format("%.3f", value)
	elseif Harness.typeof(value) == "Vector3" then
		return string.format("%.3f %.3f %.3f", value.X, value.Y, value.Z)
	elseif Harness.typeof(value) == "Instance" then
		return value:GetFullName()
	end
	return tostring(value)
end

--- Everything one side sees, as { [path] = { Record, Properties } }. Connections count as properties.
local function look(world, side)
	local seen = {}
	local function add(record, path)
		local entry = { record = record, properties = {} }
		seen[path] = entry
		local names = {}
		for name in record.props do
			names[name] = true
		end
		for name in record.overlays and record.overlays[side] or {} do
			names[name] = true
		end
		for name in names do
			if not VOLATILE[name] and record.class.members[name] then
				entry.properties[name] = write((Instances.read(record, name, side)))
			end
		end
		for name, value in record.attributes or {} do
			if not VOLATILE[`attribute {name}`] then
				entry.properties[`attribute {name}`] = write(value)
			end
		end
		for _, list in { record.signals, record.propertySignals or {}, record.attributeSignals or {} } do
			for name, signal in list do
				local count = 0
				for _, connection in signal.connections do
					count += if connection.side == side then 1 else 0
				end
				if count > 0 then
					entry.properties[`connections of {name}`] = tostring(count)
				end
			end
		end
	end
	local function visit(record, path)
		local taken = {}
		for _, child in record.children do
			-- Explosions take themselves out of the game, which the harness doesn't.
			if not Instances.visibleHere(child, side) or child.class.name == "Explosion" then
				continue
			end
			local name = child.props.Name
			taken[name] = (taken[name] or 0) + 1
			local own = `{path}.{name}{if taken[name] > 1 then `#{taken[name]}` else ""} ({child.class.name})`
			-- What the interface does with its own layers is for its own tests.
			if child.class.name == "PlayerGui" then
				continue
			end
			add(child, own)
			visit(child, own)
		end
	end
	for _, name in { "Workspace", "Lighting", "SoundService", "Players", "ReplicatedStorage", "Teams" } do
		local record = world:serviceRecord(name)
		add(record, name)
		visit(record, name)
	end
	add(world:serviceRecord("RunService"), "RunService")
	if side.kind == "client" then
		local layers = {}
		for _, layer in side.playerGui.children do
			-- These belong to effects.
			for _, name in { "KeystoneMarks", "KeystoneInspect", "KeystoneTrace" } do
				if layer.props.Name == name then
					table.insert(layers, name)
				end
			end
		end
		local bindings = {}
		for _, binding in side.renderBindings or {} do
			table.insert(bindings, binding.name)
		end
		table.sort(bindings)
		seen["the device"] = {
			properties = {
				layers = table.concat(layers, " "),
				["render steps"] = table.concat(bindings, " "),
			},
		}
	end
	return seen
end

--- What differs between two looks, or nil.
local function compare(before, after): string?
	local found = {}
	for path, entry in after do
		local old = before[path]
		if not old then
			table.insert(found, `{path} is new`)
			continue
		end
		local names = {}
		for name in old.properties do
			names[name] = true
		end
		for name in entry.properties do
			names[name] = true
		end
		for name in names do
			local function read(from)
				local value = from.properties[name]
				if value == nil and from.record then
					local member = from.record.class.members[name]
					return if member then write((Api.default(from.record.class, member))) else "nothing"
				end
				return value
			end
			if read(old) ~= read(entry) then
				table.insert(found, `{path}: {name} was {read(old)} and is {read(entry)}`)
			end
		end
	end
	for path in before do
		if not after[path] then
			table.insert(found, `{path} is gone`)
		end
	end
	table.sort(found)
	return if #found > 0 then table.concat(found, "\n        ", 1, math.min(#found, 12)) else nil
end

----------------------------------------------------------------------------------------------- bodies

local LIMBS = {
	{ "Torso", Vector3.new(2, 2, 1), Vector3.zero },
	{ "Head", Vector3.new(2, 1, 1), Vector3.new(0, 1.5, 0) },
	{ "Left Arm", Vector3.new(1, 2, 1), Vector3.new(-1.5, 0, 0) },
	{ "Right Arm", Vector3.new(1, 2, 1), Vector3.new(1.5, 0, 0) },
	{ "Left Leg", Vector3.new(1, 2, 1), Vector3.new(-0.5, -2, 0) },
	{ "Right Leg", Vector3.new(1, 2, 1), Vector3.new(0.5, -2, 0) },
}

--- Gives everyone in a world the older kind of body, with six parts and a mesh for the head.
local function useR6(world)
	world.buildCharacter = function(self, name, cframe, description)
		local model = Instances.build(self, "Model", { Name = name })
		local root = Instances.build(self, "Part", {
			Name = "HumanoidRootPart",
			Size = Vector3.new(2, 2, 1),
			Transparency = 1,
			CanCollide = false,
			CFrame = cframe,
		}, model)
		Instances.build(self, "Attachment", { Name = "RootAttachment" }, root)
		local parts = {}
		for _, limb in LIMBS do
			parts[limb[1]] = Instances.build(self, "Part", {
				Name = limb[1],
				Size = limb[2],
				CFrame = cframe * CFrame.new(limb[3]),
			}, model)
		end
		for _, limb in LIMBS do
			local isTorso = limb[1] == "Torso"
			Instances.build(self, "Motor6D", {
				Name = if limb[1] == "Head" then "Neck" elseif isTorso then "RootJoint" else limb[1],
				Part0 = if isTorso then root.proxy else parts.Torso.proxy,
				Part1 = parts[limb[1]].proxy,
			}, if isTorso then root else parts.Torso)
		end
		Instances.build(self, "SpecialMesh", {
			Name = "Mesh",
			MeshType = Enum.MeshType.Head,
			Scale = Vector3.new(1.25, 1.25, 1.25),
		}, parts.Head)
		Instances.build(
			self,
			"Decal",
			{ Name = "face", Texture = "rbxasset://textures/face.png" },
			parts.Head
		)
		model.props.PrimaryPart = root.proxy

		local humanoid = Instances.build(self, "Humanoid", {
			RigType = Enum.HumanoidRigType.R6,
			DisplayName = "",
			HipHeight = 0,
		}, model)
		humanoid.state = Enum.HumanoidStateType.Running
		Instances.build(self, "Animator", {}, humanoid)
		Instances.setParent(
			if description
				then Instances.clone(description, nil)
				else Instances.create(self, "HumanoidDescription"),
			humanoid
		)
		Instances.build(self, "BodyColors", { Name = "Body Colors" }, model)
		Instances.build(self, "Shirt", { ShirtTemplate = "rbxassetid://11" }, model)
		Instances.build(self, "Pants", { PantsTemplate = "rbxassetid://12" }, model)
		local hat = Instances.build(self, "Accessory", { Name = "Hair" }, model)
		Instances.build(self, "Part", {
			Name = "Handle",
			Size = Vector3.new(1.2, 1, 1.2),
			CFrame = cframe * CFrame.new(0, 2.2, 0),
			CanCollide = false,
		}, hat)
		return model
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

--- An owner and Bob with their devices, and Ann, on a floor.
local function start(body: string)
	local world = Harness.new({
		configure = configure,
		gameId = 99,
		creatorId = OWNER,
		users = { { Name = "Offline", UserId = 50 } },
		products = { [HAT] = { Name = "Fedora", AssetTypeId = Enum.AssetType.Hat.Value } },
	})
	if body == "R6" then
		useR6(world)
	end
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(1000, 2, 1000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	-- The engine makes it when a script asks for it.
	assert(world.game.Workspace.Terrain)
	create(world, "Atmosphere", { Density = 0.3, Parent = world.game.Lighting })
	for name, color in { Red = "Really red", Blue = "Really blue" } do
		create(world, "Team", {
			Name = name,
			AutoAssignable = false,
			TeamColor = Harness.types.BrickColor.new(color),
			Parent = world.game.Teams,
		})
	end
	create(world, "Tool", { Name = "Sword", Parent = world.game.ServerStorage })
	world:bootServer()
	world:run(0.5)

	local people = {
		owner = world:addPlayer({ Name = "Olga", UserId = OWNER }),
		bob = world:addPlayer({ Name = "Bob", UserId = BOB }),
		ann = world:addPlayer({ Name = "Ann", UserId = ANN }),
	}
	local clients = { world:bootClient(people.owner), world:bootClient(people.bob) }
	people.bob.Neutral = false
	people.bob.Team = world.game.Teams.Red
	for _, client in clients do
		client:run(function()
			local camera = world.game.Workspace.CurrentCamera
			camera.CFrame = CFrame.new(0, 10, 30)
			-- As Roblox's camera scripts do.
			camera.CameraSubject = client.player.Character.Humanoid
			client.player.CharacterAdded:Connect(function(character)
				camera.CameraSubject = character:WaitForChild("Humanoid")
			end)
		end)
	end
	world:run(1)
	return world, people, clients
end

--- Puts everyone on the floor, some studs from each other.
local function place(people)
	for index, player in { people.owner, people.bob, people.ann } do
		if player.Parent and player.Character then
			player.Character:PivotTo(CFrame.new(index * 10, 3, 0))
		end
	end
end

local function run(world, player, text: string)
	-- Texts for others need a minute between them, which has nothing to do with what is left behind.
	world:require(world.game.ServerScriptService.Keystone.Server.Filter).TakeBack(player)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

--- Compares every side with an earlier look at it, and gives things that end by themselves time to.
local function settle(world, sides, before): string?
	local problem: string? = nil
	for _ = 1, SETTLE * 2 do
		problem = nil
		for index, side in sides do
			local difference = compare(before[index], look(world, side))
			if difference then
				problem =
					`{if side.kind == "client" then side.player.props.Name else "the server"} sees that\n        {difference}`
				break
			end
		end
		if not problem then
			return nil
		end
		world:run(0.5)
	end
	return problem
end

local function lookAll(world, sides)
	local looks = {}
	for index, side in sides do
		looks[index] = look(world, side)
	end
	return looks
end

--- How many threads that have begun wait for something, on the server and on all devices.
local function countThreads(world): number
	local count = 0
	for thread in world.scheduler.waiting do
		count += if debug.traceback(thread) ~= "" then 1 else 0
	end
	return count
end

--- A line for a command, with an argument for everything it takes.
local function write_line(command): string
	if LINES[command.Name] then
		return LINES[command.Name]
	end
	local words = { command.Name }
	for _, arg in command.Args do
		local value = VALUES[arg.Type]
		if arg.Type == "option" then
			value = arg.Options[#arg.Options]
		elseif arg.Type == "number" or arg.Type == "integer" then
			value = arg.Default or tostring(math.clamp(2, arg.Min or -math.huge, arg.Max or math.huge))
		elseif arg.Type == "command" then
			value = "kick"
		end
		assert(
			value,
			`{command.Name} has an argument of the type {arg.Type}, which this test has no value for`
		)
		table.insert(words, value)
	end
	return table.concat(words, " ")
end

--- The commands with their undo, as a catalog tells them.
local function plan(catalog)
	local byName = {}
	for _, command in catalog.Commands do
		byName[command.Name] = command
		for _, alias in command.Aliases do
			byName[alias] = command
		end
	end
	local function undoOf(name: string): string?
		if UNDO[name] then
			return UNDO[name]
		end
		local undo = byName[`un{name}`]
		return if undo then write_line(undo) else nil
	end
	return byName, undoOf
end

for _, body in { "R15", "R6" } do
	test(`every command can be taken back without a trace, {body}`, function()
		local world, people, clients = start(body)
		local request = world.game.ReplicatedStorage.Keystone.Request
		local catalog = world:invokeRemote(people.owner, request, "hello").Catalog
		local byName, undoOf = plan(catalog)
		-- What starts it, for commands that undo.
		local starts = {}
		for _, command in catalog.Commands do
			local undo = undoOf(command.Name)
			local target = undo and byName[string.match(undo, "^%S+")]
			if target and target ~= command then
				starts[target.Name] = starts[target.Name] or command
			end
		end

		local sides = { world.server, clients[1].side, clients[2].side }
		local problems = {}
		local covered = 0
		-- Settings that are only there after the first use.
		for _, line in { "fog 100", "restorelighting" } do
			run(world, people.owner, line)
		end
		world:run(5)

		local baseline = nil
		local threads = 0
		for _, command in catalog.Commands do
			if AWAY[command.Name] or (body == "R6" and ONLY_R15[command.Name]) then
				continue
			end
			place(people)
			if command.Name == "cleartools" then
				create(world, "Tool", { Name = "Lost sword", Parent = world.game.Workspace })
			end
			if not baseline then
				world:run(5)
				baseline = lookAll(world, sides)
				threads = countThreads(world)
			end
			local function attempt(line: string)
				local ok, message = run(world, people.owner, line)
				if not ok then
					table.insert(problems, `"{line}": {message}`)
				end
				world:run(0.4)
			end

			local before = BEFORE[command.Name]
			if before then
				attempt(before)
			elseif starts[command.Name] then
				attempt(write_line(starts[command.Name]))
			end
			local line = write_line(command)
			attempt(line)
			covered += 1
			local undo = undoOf(command.Name)
			if undo then
				-- Twice is once: whatever the first did must not be taken for the original.
				run(world, people.owner, line)
				world:run(0.4)
				attempt(undo)
			end
			if AFTER[command.Name] then
				attempt(AFTER[command.Name])
			end

			local problem = settle(world, sides, baseline)
			if problem then
				table.insert(problems, `after "{line}"{if undo then ` and "{undo}"` else ""}, {problem}`)
				baseline = lookAll(world, sides)
			end
			local ok, reported = pcall(world.assertNoErrors, world)
			if not ok then
				table.insert(problems, `after "{line}": {reported}`)
				world:clearErrors()
			end
		end
		-- Longer than anything that ends by itself.
		world:run(150)
		local left = countThreads(world)
		assert(left <= threads, `{left} threads are waiting, and {threads} did before`)
		assert(covered > 150, `only {covered} commands were run`)
		for _, problem in problems do
			print(`        {problem}`)
		end
		assert(#problems == 0, `{#problems} problems, listed above`)
	end)
end

------------------------------------------------------------------------------------------------ chaos

--- Everything that lasts, with values at and near the limits, for somebody that takes the place of WHO.
local CHAOS = {
	"rainbow WHO",
	"color WHO red",
	"color WHO #101010",
	"material WHO ghost",
	"material WHO gold",
	"trail WHO",
	"headsize WHO 4",
	"headsize WHO 0.5",
	"bighead WHO",
	"width WHO 3",
	"paper WHO",
	"giant WHO",
	"tiny WHO",
	"size WHO 5",
	"size WHO 1",
	"hearts WHO",
	"bubbles WHO",
	"halo WHO",
	"crown WHO",
	"cape WHO",
	"balloon WHO",
	"noface WHO",
	"title WHO Hello",
	`hat WHO {HAT}`,
	"clone WHO",
	"confetti WHO",
	"fireworks WHO",
	"launch WHO 40",
	"rocket WHO",
	"bounce WHO",
	"moongravity WHO",
	"slippery WHO",
	"swap WHO me",
	"conga me WHO",
	"conga WHO others",
	"dance WHO",
	"emote WHO wave",
	"dizzy WHO 5",
	"disco 5",
	"party 5",
	"rain",
	"storm",
	"fog 50",
	"night",
	"fire WHO",
	"smoke WHO",
	"sparkles WHO",
	"spin WHO",
	"light WHO",
	"god WHO",
	"speed WHO 60",
	"hipheight WHO 5",
	"jumppower WHO 90",
	"freeze WHO",
	"stun WHO",
	"invisible WHO",
	"forcefield WHO",
	"become WHO Offline",
	"fly WHO",
	"noclip WHO",
	"float WHO",
	"infinitejump WHO",
	"trip WHO",
	"sit WHO",
	"jump WHO",
	"refresh WHO",
	"respawn WHO",
	"kill WHO",
	"jail WHO",
	"unjail WHO",
	"bring WHO",
	"return WHO",
	"clearfx WHO",
	"restorelighting",
	"clearweather",
	"esp",
	"track WHO",
	"inspect WHO",
	"trace WHO 5",
	"hitboxes",
	"xray",
	"view WHO",
	"freecam",
	"fullbright",
}
local CHAOS_STEPS = 160
local SEEDS = 4
--- These bring a new body, which hides what was left on the old one. Half of the mixes go without.
local REPLACES = { refresh = true, respawn = true, kill = true }

for _, body in { "R15", "R6" } do
	for seed = 1, SEEDS do
		test(`any mix of effects in any order ends without a trace, {body}, seed {seed}`, function()
			local world, people, clients = start(body)
			local request = world.game.ReplicatedStorage.Keystone.Request
			local catalog = world:invokeRemote(people.owner, request, "hello").Catalog
			local _, undoOf = plan(catalog)
			local sides = { world.server, clients[1].side, clients[2].side }
			for _, line in { "fog 100", "restorelighting" } do
				run(world, people.owner, line)
			end
			place(people)
			world:run(5)
			local baseline = lookAll(world, sides)

			local undos, known = {}, {}
			for _, line in CHAOS do
				local undo = undoOf(string.match(line, "^%S+"))
				undo = undo and string.gsub(undo, " bob$", " all")
				if undo and not known[undo] and not REPLACES[string.match(undo, "^%S+")] then
					known[undo] = true
					table.insert(undos, undo)
				end
			end

			local random = world:env().Random.new(seed)
			local history = {}
			for _ = 1, CHAOS_STEPS do
				local line = CHAOS[random:NextInteger(1, #CHAOS)]
				if random:NextNumber() < 0.3 then
					line = undos[random:NextInteger(1, #undos)]
				end
				if REPLACES[string.match(line, "^%S+")] and seed % 2 == 1 then
					continue
				end
				line = string.gsub(line, "WHO", if random:NextNumber() < 0.7 then "bob" else "ann")
				table.insert(history, line)
				local _, message = run(world, people.owner, line)
				assert(not string.find(message or "", "Something went wrong"), `"{line}": {message}`)
				world:run(random:NextNumber(0.05, 0.6))
			end

			random:Shuffle(undos)
			for _, line in undos do
				run(world, people.owner, line)
				world:run(0.05)
			end
			-- Whoever is dead is back by then.
			world:run(8)
			run(world, people.owner, "unjail all && heal all && resetstats all")
			run(world, people.owner, "jump all")
			local problem = settle(world, sides, baseline)
			assert(not problem, `{problem}\n      after {table.concat(history, " && ")}`)
			world:assertNoErrors({ allowWarnings = true })
		end)
	end
end

---------------------------------------------------------------------------------------------- leaving

--- What differs, without what belongs to someone who is gone.
local function compareWithout(name: string, before, after): string?
	local kept = {}
	for path, entry in before do
		if not string.find(path, `^%a+%.{name} `) then
			kept[path] = entry
		end
	end
	return compare(kept, after)
end

for _, body in { "R15", "R6" } do
	test(`nothing stays of someone who leaves in the middle of everything, {body}`, function()
		local world, people, clients = start(body)
		local catalog =
			world:invokeRemote(people.owner, world.game.ReplicatedStorage.Keystone.Request, "hello").Catalog
		local _, undoOf = plan(catalog)
		for _, line in { "fog 100", "restorelighting" } do
			run(world, people.owner, line)
		end
		place(people)
		world:run(5)
		local sides = { world.server, clients[1].side }
		local baseline = lookAll(world, sides)
		local others = {}
		for _, line in CHAOS do
			local name = string.match(line, "^%S+")
			-- Those that bring a new body or end the rest would leave less to clean up.
			if not REPLACES[name] and name ~= "clearfx" and name ~= "restorelighting" then
				run(world, people.owner, (string.gsub(line, "WHO", "bob")))
				world:run(0.05)
				local undo = undoOf(name)
				-- Marks wait for them to come back, until they are taken away.
				if undo and (name == "track" or not string.find(line, "WHO")) then
					table.insert(others, undo)
				end
			end
		end
		world:removePlayer(people.bob)
		world:run(0.5)
		for _, line in others do
			run(world, people.owner, line)
		end
		run(world, people.owner, "undance me")
		local problem
		for _ = 1, SETTLE do
			problem = nil
			for index, side in sides do
				problem = problem or compareWithout("Bob", baseline[index], look(world, side))
			end
			if not problem then
				break
			end
			world:run(1)
		end
		assert(not problem, problem)
		world:assertNoErrors({ allowWarnings = true })
	end)
end

------------------------------------------------------------------------------------- who may use what

--- The commands as the server knows them, with the scopes of their arguments.
local function registered(world)
	return world:require(world.game.ServerScriptService.Keystone.Server.Registry).GetAll()
end

test("no command works without its permission, or on someone of the same or a higher role", function()
	local world, people, clients = start("R15")
	local other = world:addPlayer({ Name = "Adam", UserId = 40 })
	run(world, people.owner, "setrole ann admin")
	run(world, people.owner, "setrole adam admin")
	place(people)
	other.Character:PivotTo(CFrame.new(50, 3, 0))
	world:run(5)
	local Permissions = world:require(world.game.ServerScriptService.Keystone.Server.Permissions)
	local sides = { world.server, clients[1].side, clients[2].side }
	local baseline = lookAll(world, sides)
	local denied, protected = 0, 0
	for _, command in registered(world) do
		local line = write_line(command)
		if not Permissions.Has(people.bob, command.Permission) then
			local ok, message = run(world, people.bob, line)
			assert(not ok and string.find(message, "There is no command", 1, true), `"{line}": {message}`)
			denied += 1
		end
		local first = command.Args[1]
		local isAimed = first
			and (first.Type == "players" or first.Type == "player")
			and (first.Scope or "manage") == "manage"
		if isAimed and Permissions.Has(people.ann, command.Permission) then
			for _, name in { "adam", "olga" } do
				local aimed = string.gsub(line, "bob", name)
				local ok, message = run(world, people.ann, aimed)
				assert(not ok, `an admin's "{aimed}" answered {message}`)
			end
			protected += 1
		end
	end
	assert(denied > 100 and protected > 60, `{denied} were denied and {protected} protected`)
	local problem = settle(world, sides, baseline)
	assert(not problem, problem)
	world:assertNoErrors({ allowWarnings = true })
end)

------------------------------------------------------------------------------------------- odd input

local ODD = {
	"",
	" ",
	"nan",
	"-nan",
	"inf",
	"-inf",
	"1e308",
	"-1",
	"0",
	"1e-300",
	"0x10",
	"999999999999999999999",
	"#0",
	"#99999999",
	"#nan",
	"radius:nan",
	"radius:inf",
	"newer:-1",
	"%",
	"%nobody",
	"@",
	"-bob",
	",",
	"bob,-bob",
	"%s%d",
	"<b>bold</b>",
	"|",
	"| | |",
	"\255\254",
	"\0",
	string.rep("a", 190),
	"\u{202E}abc",
}

test("odd arguments are refused or used, and never break a command", function()
	local world, people = start("R15")
	local tried = 0
	for _, command in registered(world) do
		if AWAY[command.Name] then
			continue
		end
		local words = { command.Name }
		for index, arg in command.Args do
			for _, odd in ODD do
				local line = `{table.concat(words, " ")} {odd}`
				local request = world.game.ReplicatedStorage.Keystone.Request
				local response = world:invokeRemote(people.owner, request, "run", line)
				for _, result in response.Results or {} do
					assert(
						not string.find(result.Message or "", "Something went wrong", 1, true),
						`"{line}": {result.Message}`
					)
				end
				tried += 1
			end
			-- The next one is reached with a good value for this one.
			local good = string.split(write_line(command), " ")[index + 1]
			if not good then
				break
			end
			table.insert(words, good)
		end
		world:run(0.1)
	end
	assert(tried > 2000, `only {tried} lines were tried`)
	world:run(5)
	world:assertNoErrors({ allowWarnings = true })
end)

---------------------------------------------------------------------------------------- a full server

--- These look for the ground below someone all the time, which takes the harness long.
local CARRIES = { launch = true, rocket = true, bounce = true, conga = true }

test("everything on 40 people at once stays within limits, and ends", function()
	local world, people, clients = start("R15")
	for index = 1, 37 do
		local guest = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
		guest.Character:PivotTo(CFrame.new(index % 8 * 12 - 40, 3, math.floor(index / 8) * 12 + 20))
	end
	place(people)
	for _, line in { "fog 100", "restorelighting" } do
		run(world, people.owner, line)
	end
	world:run(5)
	local catalog =
		world:invokeRemote(people.owner, world.game.ReplicatedStorage.Keystone.Request, "hello").Catalog
	local _, undoOf = plan(catalog)
	local baseline = lookAll(world, { world.server })

	--- Gives everyone everything that a condition picks, looks at it, and takes it back.
	local function giveAll(isWanted: (name: string) -> boolean, inspect: () -> ())
		local undos = {}
		for _, line in CHAOS do
			local name = string.match(line, "^%S+")
			if
				REPLACES[name]
				or name == "clearfx"
				or name == "swap"
				or string.find(name, "jail")
				or not isWanted(name)
			then
				continue
			end
			run(world, people.owner, (string.gsub(line, "WHO", "all")))
			local undo = undoOf(name)
			if undo then
				table.insert(undos, (string.gsub(undo, " bob$", " all")))
			end
		end
		world:run(1)
		inspect()
		for _, line in undos do
			run(world, people.owner, line)
		end
	end

	giveAll(function(name)
		return not CARRIES[name]
	end, function()
		local lights, balls, copies = 0, 0, 0
		clients[1]:run(function()
			for _, instance in world.game.Workspace:GetDescendants() do
				lights += if instance:IsA("Light") then 1 else 0
				copies += if instance.Name == "KeystoneCopy" then 1 else 0
			end
			for _, part in world.game.Workspace.KeystoneDisco:GetChildren() do
				balls += if part.Name == "Ball" then 1 else 0
			end
		end)
		assert(balls > 0 and balls <= 6, `{balls} sets of lights`)
		assert(copies <= 10, `{copies} copies`)
		-- Those of the light command, those of the disco, and those of fireworks.
		assert(lights <= 40 + 6 * 5 + 6 * 2, `{lights} lights`)
		local before = #world.traffic
		world:run(5)
		local perSecond = (#world.traffic - before) / 5
		assert(perSecond < 40, `{perSecond} messages a second`)
	end)
	giveAll(function(name)
		return CARRIES[name] == true
	end, function() end)
	run(world, people.owner, "resetstats all && heal all && jump all")
	world:run(8)
	local problem = settle(world, { world.server }, baseline)
	assert(not problem, problem)
	world:assertNoErrors({ allowWarnings = true })
end)

test("someone who loses their role loses what they were watching with it", function()
	local world, people, clients = start("R15")
	run(world, people.owner, "setrole bob admin")
	place(people)
	world:run(5)
	local sides = { clients[2].side }
	local baseline = lookAll(world, sides)
	for _, line in
		{
			"esp",
			"track ann",
			"inspect ann",
			"trace ann",
			"hitboxes",
			"xray",
			"fov 20",
			"fullbright",
			"view ann",
		}
	do
		local ok, message = run(world, people.bob, line)
		assert(ok, `"{line}": {message}`)
	end
	world:run(2)
	run(world, people.owner, "removerole bob")
	world:run(3)
	local before = #world.traffic
	world:run(5)
	for index = before + 1, #world.traffic do
		local entry = world.traffic[index]
		assert(
			entry.player ~= "Bob" or entry.arguments[1] ~= "effect",
			"Bob still gets something about others"
		)
	end
	local problem = settle(world, sides, baseline)
	assert(not problem, problem)
	world:assertNoErrors({ allowWarnings = true })
end)

Harness.finish()
