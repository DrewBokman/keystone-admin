--!nocheck
--[[
	The SmartCape add-on in a server with players: that it takes over the capes of the cape command, whichever way
	its mesh comes to be, and that nothing of it stays. How the cloth moves is in Solver.spec.luau.
]]

local Datatypes = require("../Harness/Datatypes")
local Harness = require("../Harness")
local Instances = require("../Harness/Instances")
local Support = require("./support")

local CFrame, Vector2, Vector3 = Datatypes.CFrame, Datatypes.Vector2, Datatypes.Vector3
local test = Harness.test
local command, expect, near, start = Support.command, Support.expect, Support.near, Support.start

local BONES = 13

local function getWarnings(world)
	local warnings = {}
	for _, entry in world.errors do
		table.insert(warnings, entry.message)
	end
	return warnings
end

--- Names and classes of everything that a function returns the root of, as one side sees it.
local function list(root): string
	local lines = {}
	for _, instance in root:GetDescendants() do
		table.insert(lines, `{instance:GetFullName()} {instance.ClassName}`)
	end
	table.sort(lines)
	return table.concat(lines, "\n")
end

--- How far the hem of a cape is lifted from hanging down, in degrees, from the bones of its middle column.
local function getLift(client, character): number
	local bones, mesh = Support.getBones(client, character)
	local torso = mesh.CapeWeld.Part0.CFrame
	local top = torso:PointToObjectSpace(bones.KeystoneCape_Top.Position)
	local hem = torso:PointToObjectSpace(bones.KeystoneCape_4_2.Position)
	return math.deg(math.atan2(hem.Z - top.Z, top.Y - hem.Y))
end

for body, change in
	{
		["an R15 body"] = {},
		["an R6 body"] = { isR6 = true },
		["a giant"] = { line = "size me 3" },
		["a tiny body"] = { line = "size me 0.5" },
		["a wide body"] = { line = "width me 1.5" },
	}
do
	test(`a cape fits {body} and stays out of its legs`, function()
		local world, owner, client = start()
		if change.isR6 then
			Support.toR6(world, owner.Character)
		end
		if change.line then
			command(world, owner, change.line)
			world:run(1)
		end
		command(world, owner, "cape me red")
		world:run(0.5)
		local character = owner.Character
		local scale = character:GetScale()
		local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
		local limbs = {}
		for _, name in { "Left Leg", "LeftUpperLeg", "LeftLowerLeg" } do
			for _, other in { name, (string.gsub(name, "Left", "Right")) } do
				table.insert(limbs, character:FindFirstChild(other))
			end
		end
		assert(#limbs >= 2, "the body has no legs")

		local most = 0
		Support.walk(world, client, character, CFrame.new(0, 3 * scale, 0), 16 * scale, 4, function()
			local bones = Support.getBones(client, character)
			for name, place in bones do
				if name == "KeystoneCape_Top" then
					continue
				end
				for _, limb in limbs do
					local half = limb.Size.Y / 2
					local point = limb.CFrame:PointToObjectSpace(place.Position)
					local onAxis = Vector3.new(0, math.clamp(point.Y, -half, half), 0)
					local depth = limb.Size.Z / 2 - (point - onAxis).Magnitude
					assert(depth < 0.01 * scale, `{name} is {depth} deep in {limb.Name}`)
				end
				local onTorso = torso.CFrame:PointToObjectSpace(place.Position)
				assert(onTorso.Z > torso.Size.Z / 2, `{name} is in the back, at {onTorso}`)
			end
			local lift = getLift(client, character)
			most = math.max(most, lift)
		end)
		assert(most > 25 and most < 100, `walking lifts it by {most} degrees`)

		local bones, mesh = Support.getBones(client, character)
		local count = 0
		for _ in bones do
			count += 1
		end
		expect(count, BONES, "the number of bones")
		local shoulders = torso.CFrame:PointToObjectSpace(bones.KeystoneCape_Top.Position)
		near(shoulders.Y, torso.Size.Y / 2, 1e-3, "the height of its top")
		client:run(function()
			near(mesh.Size.Y, 3.2 * scale, 1e-3, "the length of the mesh")
			near(mesh.Size.X / torso.Size.X, 1.12, 0.01, "its width compared to the torso")
			local strip = character.KeystoneCape.Cape
			expect(mesh.Color, strip.Color, "its colour")
			expect(strip.LocalTransparencyModifier, 1, "how invisible the strips are")
		end)
		world:awaitAs(world.server, function()
			expect(character.KeystoneCape:FindFirstChild("CapeMesh"), nil, "the mesh on the server")
		end)
		world:assertNoErrors()
	end)
end

test("the mesh works however it comes to be, and there is always a cape", function()
	local FIRST = "[SmartCape] The mesh"
	for name, case in
		{
			["made by the server"] = { hasMesh = true },
			["uploaded"] = {
				editableApis = false,
				meshes = { [77] = { skinned = true } },
				settings = { Mesh = 77 },
				hasMesh = true,
			},
			["uploaded without bones"] = {
				meshes = { [77] = {} },
				settings = { Mesh = 77 },
				hasMesh = true,
				warning = `{FIRST} 77 can't be used`,
			},
			["with a wrong number"] = {
				editableApis = false,
				settings = { Mesh = 78 },
				warning = `{FIRST} 78 can't be used`,
			},
			["without mesh APIs"] = { editableApis = false, warning = `{FIRST} could not be made` },
			["without storage"] = { storageFull = true, warning = "Roblox answered StorageLimitExceeded" },
			["losing its bones"] = { losesSkinning = "everywhere", warning = "it has no bones" },
			["with nonsense in the settings"] = {
				settings = { Mesh = "77", MostCapes = {} },
				hasMesh = true,
				warning = "Mesh in Settings has to be the whole number of an asset, or 0, not 77. Using 0",
			},
			["with numbers that make no sense"] = {
				settings = { Mesh = -7, MostCapes = 0 / 0 },
				hasMesh = true,
				warning = "MostCapes in Settings has to be a number from 0, not nan. Using 40",
			},
			["without its bones on devices"] = { losesSkinning = "devices" },
		}
	do
		local world, owner, client = start(case)
		world:run(2)
		local warnings = getWarnings(world)
		local text = table.concat(warnings, "\n")
		if case.warning then
			assert(string.find(text, case.warning, 1, true), `{name}: "{case.warning}" is not in "{text}"`)
			assert(#warnings <= 2, `{name}: there are {#warnings} warnings`)
		else
			assert(#warnings == 0, `{name}: {text}`)
		end
		world:clearErrors()
		expect(world.editableMeshes, 0, `{name}: the number of forgotten EditableMeshes`)

		command(world, owner, "cape me")
		world:run(0.5)
		local character = owner.Character
		Support.walk(world, client, character, CFrame.new(0, 3, 0), 16, 2)
		local _, mesh = Support.getBones(client, character)
		expect(mesh ~= nil, case.hasMesh == true, `{name}: whether there is a mesh`)
		client:run(function()
			local folder = character.KeystoneCape
			expect(folder:HasTag("KeystoneCape"), false, `{name}: whether Keystone moves it, too`)
			if not mesh then
				expect(folder.Cape.LocalTransparencyModifier, 0, `{name}: how invisible the strips are`)
				local moved = folder.Cape.CapeJoint.Transform
				local _, y = moved:ToOrientation()
				assert(moved.LookVector.Y < -0.2 and math.abs(y) < 0.3, `{name}: the strips are at {moved}`)
			end
		end)
		command(world, owner, "uncape me")
		world:run(0.5)
		world:assertNoErrors()
	end
end)

test("a mesh whose bones arrive late replaces the strips then", function()
	local world, owner, client = start({ losesSkinning = "devices" })
	command(world, owner, "cape me")
	world:run(0.5)
	local character = owner.Character
	assert(not select(2, Support.getBones(client, character)), "it shows a mesh without bones")
	world.options.losesSkinning = nil
	local mesh = Instances.record(world.game.ReplicatedStorage.Keystone.SmartCape.CapeMesh)
	Instances.notify(mesh, "HasSkinnedMesh", true, false)
	world:run(0.2)
	assert(select(2, Support.getBones(client, character)), "it has no mesh")
	world:assertNoErrors()
end)

test("a mesh that arrives late replaces the strips, and nothing jumps", function()
	local world, owner, client = start({ device = {} })
	command(world, owner, "cape me")
	world:run(0.5)
	local character = owner.Character
	local folder = world.game.ReplicatedStorage.Keystone.SmartCape
	local mesh = folder.CapeMesh
	mesh.Parent = nil
	command(world, owner, "uncape me && cape me")
	world:run(0.5)
	mesh.Parent = folder
	world:run(0.2)
	local _, shown = Support.getBones(client, character)
	assert(shown, "it has no mesh")
	client:run(function()
		local count = 0
		for _, child in character.KeystoneCape:GetChildren() do
			count += if child:IsA("MeshPart") then 1 else 0
		end
		expect(count, 1, "the number of meshes")
	end)
	world:assertNoErrors()
end)

test("with Enabled off nothing is sent, said or changed", function()
	local plain, plainOwner = start({ plain = true })
	local world, owner, client = start({ settings = { Enabled = false } })
	expect(
		list(world.game.ReplicatedStorage.Keystone),
		list(plain.game.ReplicatedStorage.Keystone),
		"what players get"
	)
	command(world, owner, "cape me")
	command(plain, plainOwner, "cape me")
	world:run(1)
	expect(list(owner.Character.KeystoneCape), list(plainOwner.Character.KeystoneCape), "the cape")
	client:run(function()
		expect(owner.Character.KeystoneCape:HasTag("KeystoneCape"), true, "whether Keystone sways it")
	end)
	expect(#world.output, #plain.output, "the number of lines in the output")
	world:assertNoErrors()
end)

test("anything but true turns the add-on off", function()
	local world, owner = start({ settings = { Enabled = "no" } })
	local warnings = getWarnings(world)
	expect(#warnings, 1, "the number of warnings")
	assert(
		string.find(warnings[1], "Enabled in Settings has to be true or false, not no", 1, true),
		warnings[1]
	)
	world:clearErrors()
	expect(world.game.ReplicatedStorage.Keystone:FindFirstChild("SmartCape"), nil, "what players get")
	command(world, owner, "cape me")
	world:run(0.5)
	world:assertNoErrors()
end)

--- How far the first joint or bone below the shoulders is from where it rests, as a picture shows it.
local function getMoved(client, character): number
	return client:run(function()
		local folder = character.KeystoneCape
		local mesh = folder:FindFirstChild("CapeMesh")
		local moved = if mesh
			then client:getDrawn(mesh:FindFirstChild("KeystoneCape_4_2", true))
			else folder.Cape.CapeJoint.Transform
		return moved.Position.Magnitude + math.acos(math.clamp(moved.UpVector.Y, -1, 1))
	end)
end

test("animations that put joints and bones back can't be seen on a cape", function()
	for name, case in
		{
			["a mesh"] = { distance = 12 },
			["a mesh far away"] = { distance = 70 },
			["strips"] = { distance = 12, options = { editableApis = false } },
			["strips far away"] = { distance = 70, options = { editableApis = false } },
		}
	do
		local world, owner, client = start(case.options)
		world:clearErrors()
		command(world, owner, "cape me")
		world:run(0.5)
		local character = owner.Character
		local steps = Support.count(world, client, "Solver", "Advance")
		local function move(from, speed: number, seconds: number, check)
			local at = from
			for _ = 1, seconds * 60 do
				at *= CFrame.new(0, 0, -speed / 60)
				Support.pose(character, at, 0, at.LookVector * speed)
				Support.look(world, client, at * CFrame.new(0, 2, case.distance))
				world:step()
				if check then
					check()
				end
			end
			return at
		end
		local at = move(CFrame.new(0, 3, 0), 16, 1)
		steps.Count = 0
		at = move(at, 16, 1, function()
			local moved = getMoved(client, character)
			assert(moved > 0.3, `{name}: it is reset while walking, {moved}`)
		end)
		assert(
			case.distance < 50 or steps.Count < 40,
			`{name}: {steps.Count} steps are not fewer than frames`
		)
		-- Asleep, and then hanging still with reduced motion.
		move(at, 0, 5)
		steps.Count = 0
		move(at, 0, 1, function()
			local moved = getMoved(client, character)
			assert(moved > 1e-4, `{name}: it is reset while it sleeps, {moved}`)
		end)
		expect(steps.Count, 0, `{name}: the number of steps at rest`)
		client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		move(at, 0, 2)
		move(at, 0, 0.5, function()
			local moved = getMoved(client, character)
			assert(moved > 1e-4, `{name}: it is reset while it hangs, {moved}`)
		end)
		world:assertNoErrors()
	end
end)

--- Raises unless a cape hangs down, from left to right.
local function assertHangs(client, character, name: string)
	local bones, mesh = Support.getBones(client, character)
	local torso = mesh.CapeWeld.Part0.CFrame
	local top = torso:PointToObjectSpace(bones.KeystoneCape_Top.Position)
	for column = 1, 3 do
		local hem = torso:PointToObjectSpace(bones[`KeystoneCape_4_{column}`].Position)
		local lift = math.deg(math.atan2(hem.Z - top.Z, top.Y - hem.Y))
		assert(math.abs(lift) < 13, `{name}: the hem in column {column} is lifted by {lift} degrees`)
	end
end

test("a cape that stops moving hangs down in the end, all of it", function()
	-- Bones that are put back look as if they hung, so nothing does that here.
	do
		local world, owner, client = start({ resetsPoses = false })
		command(world, owner, "cape me")
		world:run(0.5)
		local character = owner.Character
		local at = Support.walk(world, client, character, CFrame.new(0, 3, 0), 24, 2)
		assert(getLift(client, character) > 30, "running doesn't lift it")
		client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		Support.walk(world, client, character, at, 0, 3)
		assertHangs(client, character, "reduced motion while running")
		world:assertNoErrors()
	end

	-- Bob runs, and stops while nobody looks. When he is seen again, someone else's cape counts more.
	for name, isStill in { ["one too many"] = false, ["reduced motion out of sight"] = true } do
		local world, owner, client = start({ resetsPoses = false, settings = { MostCapes = 1 } })
		local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
		world:run(1)
		command(world, owner, "cape bob")
		world:run(0.5)
		local at = Support.walk(world, client, bob.Character, CFrame.new(0, 3, 0), 24, 2)
		assert(getLift(client, bob.Character) > 30, `{name}: running doesn't lift it`)
		Support.look(world, client, at * CFrame.new(0, 2, 40) * CFrame.Angles(0, math.pi, 0))
		world:run(0.3)
		Support.pose(bob.Character, at, 0)
		if isStill then
			client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		else
			command(world, owner, "cape me")
			Support.pose(owner.Character, at * CFrame.new(3, 0, 0), 0)
		end
		world:run(1)
		Support.look(world, client, at * CFrame.new(0, 2, 12))
		world:run(3)
		assertHangs(client, bob.Character, name)
		world:assertNoErrors()
	end
end)

test("a teleport, a long frame and a fall leave the cape in one piece", function()
	local world, owner, client = start()
	command(world, owner, "cape me")
	world:run(0.5)
	local character = owner.Character
	Support.walk(world, client, character, CFrame.new(0, 3, 0), 0, 3)
	local rest = getLift(client, character)
	for index, place in
		{
			CFrame.new(800, 50, -300),
			CFrame.new(800, 50, -330),
			CFrame.new(0, 3, 0) * CFrame.Angles(0, 3, 0),
		}
	do
		Support.pose(character, place, 0)
		Support.look(world, client, place * CFrame.new(0, 2, 12))
		world:step()
		local lift = getLift(client, character)
		near(lift, rest, 6, `the lift right after teleport {index}`)
		Support.walk(world, client, character, place, 0, 0.3)
	end
	Support.walk(world, client, character, CFrame.new(0, 3, 0), 16, 1)
	world:step(2)
	Support.walk(world, client, character, CFrame.new(0, 3, 0), 16, 0.2, function()
		local bones = Support.getBones(client, character)
		for row = 1, 4 do
			local above = if row == 1 then "KeystoneCape_Top" else `KeystoneCape_{row - 1}_2`
			local length = (bones[`KeystoneCape_{row}_2`].Position - bones[above].Position).Magnitude
			near(length, 0.8, 1e-3, `the length of row {row}`)
		end
	end)
	world:assertNoErrors()
end)

test("a cape at rest does no work, and wakes up again", function()
	local world, owner, client = start()
	command(world, owner, "cape me")
	world:run(0.5)
	local character = owner.Character
	local steps = Support.count(world, client, "Solver", "Advance")
	local writes = Support.count(world, client, "Cloth", "Write")
	local at = Support.walk(world, client, character, CFrame.new(0, 3, 0), 16, 1)
	near(steps.Count, 60, 3, "the number of steps in a second of walking")
	world:run(6)
	steps.Count, writes.Count = 0, 0
	world:run(5)
	expect(steps.Count + writes.Count, 0, "the number of steps and writes at rest")
	Support.walk(world, client, character, at, 16, 0.5)
	assert(steps.Count > 25, "it still sleeps")

	-- Turned away, nobody sees it. The camera is close, so it has to be well past.
	world:run(0.2)
	Support.look(world, client, at * CFrame.new(0, 0, 40) * CFrame.Angles(0, math.pi, 0))
	world:run(0.3)
	steps.Count, writes.Count = 0, 0
	character:PivotTo(at * CFrame.new(0, 0, -1))
	world:run(1)
	expect(steps.Count + writes.Count, 0, "the number of steps and writes out of sight")

	-- With reduced motion it sinks down and then rests.
	Support.walk(world, client, character, at, 16, 1)
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	Support.walk(world, client, character, at, 16, 2)
	steps.Count, writes.Count = 0, 0
	Support.walk(world, client, character, at, 16, 1)
	expect(steps.Count + writes.Count, 0, "the number of steps and writes with reduced motion")
	assert(getLift(client, character) < 12, `it hangs at {getLift(client, character)} degrees`)
	world:assertNoErrors()
end)

test("wind moves a cape that stands still", function()
	local world, owner, client = start()
	command(world, owner, "cape me")
	local character = owner.Character
	Support.walk(world, client, character, CFrame.new(0, 3, 0), 0, 6)
	local rest = getLift(client, character)
	world.game.Workspace.GlobalWind = Vector3.new(0, 0, 25)
	Support.walk(world, client, character, CFrame.new(0, 3, 0), 0, 2)
	assert(getLift(client, character) > rest + 15, `it went from {rest} to {getLift(client, character)}`)
	world:assertNoErrors()
end)

test("levels, colours and visibility reach the mesh", function()
	local world, owner, client = start()
	command(world, owner, "cape me blue")
	world:run(0.5)
	local character = owner.Character
	local folder = character.KeystoneCape
	folder.Cape.Color = Datatypes.Color3.new(0, 1, 0)
	folder.Cape.Transparency = 0.5
	world:run(0.2)
	client:run(function()
		local mesh = character.KeystoneCape.CapeMesh
		expect(mesh.Color, Datatypes.Color3.new(0, 1, 0), "the colour")
		expect(mesh.Transparency, 0.5, "the transparency")
	end)
	world:assertNoErrors()
end)

test("respawning, leaving and taking it off leave nothing behind", function()
	local world, owner, client = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(1)
	local function look()
		local seen = client:run(function()
			return list(world.game.Workspace)
		end)
		return seen, world:awaitAs(world.server, function()
			return list(world.game.Workspace)
		end)
	end
	local seen, there = look()
	for _ = 1, 3 do
		command(world, owner, "cape all")
		world:run(0.4)
		command(world, owner, "uncape all")
		world:run(0.4)
	end
	local nowSeen, nowThere = look()
	expect(nowSeen, seen, "what the device has")
	expect(nowThere, there, "what the server has")

	local steps = Support.count(world, client, "Solver", "Advance")
	command(world, owner, "cape bob")
	world:run(0.5)
	world:await(function()
		bob:LoadCharacterAsync()
	end)
	world:run(1)
	assert(select(2, Support.getBones(client, bob.Character)), "it is gone after a respawn")
	command(world, owner, "giant bob")
	world:run(1)
	local _, mesh = Support.getBones(client, bob.Character)
	client:run(function()
		near(mesh.Size.Y, 3.2 * bob.Character:GetScale(), 1e-2, "the length on a giant")
	end)
	world:removePlayer(bob)
	world:run(0.5)
	steps.Count = 0
	world:run(2)
	expect(steps.Count, 0, "the number of steps without a cape")
	assert(not string.find(look(), "CapeMesh"), "a mesh is still there")
	world:assertNoErrors()
end)

test("a cape that streams out and in again is taken over again", function()
	local world, owner, client = start()
	command(world, owner, "cape me")
	world:run(0.5)
	local character = owner.Character
	character.Parent = nil
	world:run(0.3)
	client:run(function()
		expect(character.KeystoneCape:FindFirstChild("CapeMesh"), nil, "the mesh while it is away")
		expect(character.KeystoneCape.Cape.LocalTransparencyModifier, 0, "how invisible the strips are")
	end)
	character.Parent = world.game.Workspace
	world:run(0.3)
	client:run(function()
		assert(character.KeystoneCape:FindFirstChild("CapeMesh"), "it has no mesh")
	end)
	world:assertNoErrors()
end)

test("forty capes take no more work than the device allows", function()
	for name, case in
		{
			strong = { most = 12 * 60 + 20 * 30 + 8 * 15, device = {} },
			touch = {
				most = 4 * 60 + 8 * 30 + 16 * 15,
				device = { platform = "touch", viewport = Vector2.new(844, 390) },
			},
			weak = { most = 4 * 30 + 12 * 15, device = {}, isWeak = true },
		}
	do
		local world, owner, client = start({ device = case.device, maxPlayers = 60 })
		if case.isWeak then
			local settings = client:require(world.game.ReplicatedStorage.Keystone.SmartCape.Client.Levels)
			settings.Strong, settings.Touch = settings.Weak, settings.Weak
		end
		local players = { owner }
		for index = 2, 40 do
			players[index] = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
		end
		world:run(1)
		command(world, owner, "cape all")
		local function place(offset: number)
			for index, player in players do
				local column, row = index % 8, index // 8
				local frame = CFrame.new((column - 4) * 3, 3, -row * 3 - offset)
				Support.pose(player.Character, frame, 0, Vector3.new(0, 0, -16))
			end
		end
		place(0)
		Support.look(world, client, CFrame.new(0, 5, 14))
		world:run(0.5)
		local steps = Support.count(world, client, "Solver", "Advance")
		for index = 1, 60 do
			place(index * 16 / 60 % 4)
			world:step()
		end
		-- Which second an update falls into varies a little.
		assert(steps.Count <= case.most * 1.1, `{name}: {steps.Count} steps, not {case.most}`)
		assert(steps.Count >= case.most * 0.6, `{name}: only {steps.Count} steps of {case.most}`)
		world:assertNoErrors()
	end
end)

test("any mix with other effects ends without a trace", function()
	local world, owner, client = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(1)
	local request = {
		"cape bob",
		"cape bob blue",
		"uncape bob",
		"giant bob",
		"tiny bob",
		"unsize bob",
		"invisible bob",
		"visible bob",
		"paper bob",
		"unpaper bob",
		"width bob 2",
		"unwidth bob",
		"respawn bob",
		"color bob red",
		"uncolor bob",
	}
	local function look(): string
		return client:run(function()
			return list(bob.Character)
		end) .. list(bob.Character)
	end
	local before = look()
	local seed = 3
	for _ = 1, 120 do
		seed = (seed * 16807) % 2147483647
		pcall(command, world, owner, request[seed % #request + 1])
		world:run(0.02 + seed % 7 / 20)
	end
	for _, line in { "uncape bob", "unsize bob", "visible bob", "unpaper bob", "unwidth bob", "uncolor bob" } do
		pcall(command, world, owner, line)
	end
	world:run(3)
	world:assertNoErrors()
	expect(look(), before, "what is on the body")
end)

Harness.finish()
