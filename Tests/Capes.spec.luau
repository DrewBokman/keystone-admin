--!nocheck
--[[
	The capes of the cape command in a server with players: whichever way their mesh comes to be, in both styles,
	and that nothing of them stays. How the cloth moves is in CapeSolver.spec.luau.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local CapeWorld = require("./CapeWorld")

local CFrame, Enum, Vector2, Vector3 = Datatypes.CFrame, Datatypes.Enum, Datatypes.Vector2, Datatypes.Vector3
local test = Harness.test
local command, expect, near, start = CapeWorld.command, CapeWorld.expect, CapeWorld.near, CapeWorld.start

local BONES = 13

local function getWarnings(world)
	local warnings = {}
	for _, entry in world.errors do
		table.insert(warnings, entry.message)
	end
	return warnings
end

--- How often a device says something that it says once: with hidden names its output is silent, since players can open it.
local function onceOnDevice(world): number
	return if Harness.nameOf(world, "Keystone") == "Keystone" then 1 else 0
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
	local bones, mesh = CapeWorld.getBones(client, character)
	local torso = mesh.CapeWeld.Part0.CFrame
	local top = torso:PointToObjectSpace(bones.KeystoneCape_Top.Position)
	local hem = torso:PointToObjectSpace(bones.KeystoneCape_4_2.Position)
	return math.deg(math.atan2(hem.Z - top.Z, top.Y - hem.Y))
end

--- How far each strip is turned from where the server put it, in degrees, as the device has it. Animations put
--- the joints back in every frame here, so this is never what an earlier frame left.
local function getTurns(client, character)
	return client:run(function()
		local turns = {}
		for index, name in { "Cape", "Cape2", "Cape3" } do
			local moved = character.KeystoneCape[name].CapeJoint.Transform
			turns[index] = math.deg(math.asin(math.clamp(-moved.LookVector.Y, -1, 1)))
		end
		return turns
	end)
end

--- The same from its strips, which hang from joint to joint.
local function getStripLift(client, character): number
	return client:run(function()
		local folder = character.KeystoneCape
		local frame = folder.Cape.CapeJoint.Part0.CFrame
		local top = nil
		for _, name in { "Cape", "Cape2", "Cape3" } do
			local joint = folder[name].CapeJoint
			frame *= joint.C0 * joint.Transform
			top = top or frame.Position
			frame *= joint.C1:Inverse()
		end
		local hem = frame * CFrame.new(0, -folder.Cape3.Size.Y / 2, 0)
		local along = folder.Cape.CapeJoint.Part0.CFrame:VectorToObjectSpace(hem.Position - top)
		return math.deg(math.atan2(along.Z, -along.Y))
	end)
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
			CapeWorld.toR6(world, owner.Character)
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

		-- With the camera close, so that it keeps up with the legs in every frame.
		CapeWorld.walk(world, client, character, CFrame.new(0, 3 * scale, 0), 0, 1)
		local most = 0
		CapeWorld.walk(world, client, character, CFrame.new(0, 3 * scale, 0), 16 * scale, 4, function()
			local bones = CapeWorld.getBones(client, character)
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

		local bones, mesh = CapeWorld.getBones(client, character)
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

local RIGHT_ID = "The right ID is the number in the MeshId of the MeshPart"
local SWITCH = '"Allow Mesh / Image APIs"'
--- The size of assets/Cape.glb.
local CAPE = Vector3.new(2.24, 3.2, 0.2)

for name, case in
	{
		["made by the server"] = { hasMesh = true },
		["uploaded"] = {
			editableApis = false,
			meshes = { [77] = { skinned = true, size = CAPE } },
			mesh = 77,
			hasMesh = true,
		},
		["uploaded in another size"] = {
			editableApis = false,
			meshes = { [77] = { skinned = true, size = CAPE * 0.01 } },
			mesh = 77,
			hasMesh = true,
		},
		["uploaded without bones"] = {
			meshes = { [77] = { size = CAPE } },
			products = { [77] = { AssetTypeId = 4 } },
			mesh = 77,
			hasMesh = true,
			says = { "the mesh 77 can't be used", "it has no bones", "made the mesh itself", RIGHT_ID },
			saysNot = { SWITCH },
		},
		["another mesh"] = {
			meshes = { [77] = { skinned = true, size = Vector3.one } },
			products = { [77] = { AssetTypeId = 4 } },
			mesh = 77,
			hasMesh = true,
			says = { "it is another shape", "It has to be assets/Cape.glb" },
		},
		["with the ID of the model"] = {
			products = { [78] = { AssetTypeId = 10 } },
			mesh = 78,
			hasMesh = true,
			says = { "78 is the ID of a model, not of the mesh in it", RIGHT_ID },
		},
		["with the ID of something else"] = {
			products = { [78] = { AssetTypeId = 40 } },
			mesh = 78,
			hasMesh = true,
			says = { "78 is not the ID of a mesh" },
		},
		["with an ID of nothing, and without mesh APIs"] = {
			editableApis = false,
			mesh = 78,
			says = {
				"78 can't be used",
				"couldn't make the mesh itself",
				"three strips",
				SWITCH,
				"ID-verified",
				RIGHT_ID,
			},
		},
		["without mesh APIs"] = {
			editableApis = false,
			says = { "couldn't make the mesh itself", SWITCH },
			saysNot = { RIGHT_ID },
		},
		["without storage"] = {
			storageFull = true,
			says = { "Roblox answered StorageLimitExceeded" },
			saysNot = { SWITCH },
		},
		["losing its bones"] = {
			losesSkinning = "everywhere",
			says = { "it has no bones" },
			saysNot = { SWITCH },
		},
		["without its bones on devices"] = {
			losesSkinning = "devices",
			says = { "This device can't show the mesh of capes", "it has no bones" },
			isOnDevice = true,
		},
	}
do
	test(`there is always a cape, whatever happens to the mesh: {name}`, function()
		local world, owner, client = start(case)
		world:run(3)
		expect(#world.output, 0, `{name}: the number of lines in the output before the first cape`)
		command(world, owner, "cape me")
		world:run(0.5)
		local character = owner.Character
		CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 16, 2)
		-- What fails is tried three times.
		world:run(if case.says then 8 else 0)
		command(world, owner, "cape me blue")
		world:run(0.5)
		CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 16, 1)

		local warnings = getWarnings(world)
		local isSaid = case.says and (not case.isOnDevice or onceOnDevice(world) == 1)
		expect(#warnings, if isSaid then 1 else 0, `{name}: the number of warnings`)
		for _, words in if isSaid then case.says else {} do
			assert(string.find(warnings[1], words, 1, true), `{name}: "{words}" is not in "{warnings[1]}"`)
		end
		for _, words in case.saysNot or {} do
			assert(not string.find(warnings[1], words, 1, true), `{name}: "{words}" is in "{warnings[1]}"`)
		end
		world:clearErrors()
		expect(world.editableMeshes, 0, `{name}: the number of forgotten EditableMeshes`)

		local _, mesh = CapeWorld.getBones(client, character)
		expect(mesh ~= nil, case.hasMesh == true, `{name}: whether there is a mesh`)
		client:run(function()
			local strip = character.KeystoneCape.Cape
			expect(
				strip.LocalTransparencyModifier,
				if mesh then 1 else 0,
				`{name}: how invisible the strips are`
			)
			if not mesh then
				local moved = strip.CapeJoint.Transform
				local _, y = moved:ToOrientation()
				assert(moved.LookVector.Y < -0.2 and math.abs(y) < 0.3, `{name}: the strips are at {moved}`)
			end
		end)
		command(world, owner, "uncape me")
		world:run(0.5)
		world:assertNoErrors()
	end)
end

test("an ID that can't be one is pointed out when the server starts", function()
	for _, id in { "seven", -7, 1.5, 0 / 0 } do
		local world, owner = start({ mesh = id })
		local warnings = getWarnings(world)
		expect(#warnings, 1, `the number of warnings for {id}`)
		assert(string.find(warnings[1], "Config.CapeMesh: needs an ID", 1, true), warnings[1])
		world:clearErrors()
		command(world, owner, "cape me")
		world:run(1)
		world:assertNoErrors()
	end
end)

test("without capes the server makes no mesh, and one is enough for all", function()
	local world, owner = start()
	local keystone = world.game.ReplicatedStorage.Keystone
	world:run(5)
	assert(not keystone:FindFirstChild("CapeMesh"), "it made one for nobody")
	command(world, owner, "cape me && cape me blue")
	world:run(1)
	local mesh = keystone.CapeMesh
	expect(#mesh:GetChildren(), 0, "what players get along with the mesh")
	command(world, owner, "uncape me && cape me")
	world:run(1)
	assert(keystone.CapeMesh == mesh, "it made another one")
	world:assertNoErrors()
end)

--- The meshes in a cape, how invisible its strips are, and how far its hem is lifted in degrees, as drawn.
local function getLook(client, character)
	local meshes, hidden = 0, 0
	client:run(function()
		for _, child in character.KeystoneCape:GetChildren() do
			meshes += if child:IsA("MeshPart") then 1 else 0
		end
		hidden = character.KeystoneCape.Cape.LocalTransparencyModifier
	end)
	return meshes, hidden, if meshes == 1 then getLift(client, character) else getStripLift(client, character)
end

test("the mesh replaces the strips once the device has it, and nothing jumps", function()
	for name, case in
		{
			["loading"] = { options = { meshSeconds = 2 }, atLeast = 2 },
			["getting its bones late"] = {
				options = { losesSkinning = "devices" },
				atLeast = 1,
				after = function(world)
					world.options.losesSkinning = nil
				end,
			},
		}
	do
		local world, owner, client = start(case.options)
		command(world, owner, "cape me")
		local character = owner.Character
		local at = CFrame.new(0, 3, 0)
		local last, seconds = nil, nil
		local step = 0
		CapeWorld.walk(world, client, character, at, 16, 5, function()
			step += 1
			if step == 60 and case.after then
				case.after(world)
			end
			local meshes, hidden, lift = getLook(client, character)
			expect(hidden, meshes, `{name}: how invisible the strips are`)
			local isSwitch = meshes == 1 and not seconds
			local most = if isSwitch then 2 else 6
			assert(not last or math.abs(lift - last) < most, `{name}: it jumps from {last} to {lift}`)
			last = lift
			seconds = seconds or if isSwitch then step / 60 else nil
		end)
		assert(seconds, `{name}: there is no mesh`)
		assert(
			seconds >= case.atLeast and seconds < case.atLeast + 1,
			`{name}: it is there after {seconds} s`
		)
		world:assertNoErrors()
	end
end)

test(
	"a device that doesn't get the mesh keeps the strips and says so once, and gets it when it can",
	function()
		local upload = { mesh = 77, meshes = { [77] = { skinned = true, size = CAPE } } }
		for name, case in
			{
				["an uploaded one"] = {
					options = upload,
					missing = "rbxassetid://77",
					says = "can't be loaded",
				},
				["one of the server"] = { missing = "opaque", says = "can't be loaded" },
				["one without bones"] = { options = { losesSkinning = "devices" }, says = "it has no bones" },
			}
		do
			local world, owner, client = start(case.options)
			world.missingContent[case.missing or ""] = true
			command(world, owner, "cape me")
			CapeWorld.walk(world, client, owner.Character, CFrame.new(0, 3, 0), 16, 1)
			for _ = 1, 9 do
				world:run(8)
				local meshes, hidden = getLook(client, owner.Character)
				expect(meshes + hidden, 0, `{name}: the meshes, and how invisible the strips are`)
			end
			local warnings = getWarnings(world)
			expect(#warnings, onceOnDevice(world), `{name}: the number of warnings`)
			for _, warning in warnings do
				assert(string.find(warning, "This device can't show the mesh of capes", 1, true), warning)
				assert(string.find(warning, case.says, 1, true), warning)
			end
			world:clearErrors()

			world.missingContent[case.missing or ""] = nil
			world.options.losesSkinning = nil
			world:run(62)
			expect((getLook(client, owner.Character)), 1, `{name}: the number of meshes later`)
			world:assertNoErrors()
		end
	end
)

test("a mesh that takes forever to load leaves the strips to be seen", function()
	local world, owner, client = start({ meshSeconds = 1000 })
	command(world, owner, "cape me")
	for _ = 1, 4 do
		world:run(8)
		local meshes, hidden = getLook(client, owner.Character)
		expect(meshes + hidden, 0, "the meshes, and how invisible the strips are")
	end
	world:assertNoErrors()
end)

test("the server tries again when Roblox refused the mesh for a while", function()
	local meshes = {}
	local world, owner, client = start({ editableApis = false, mesh = 77, meshes = meshes })
	-- Shorter than its three tries.
	command(world, owner, "cape me")
	world:run(1)
	meshes[77] = { skinned = true, size = CAPE }
	world:run(4)
	expect((getLook(client, owner.Character)), 1, "the number of meshes after a moment")
	world:assertNoErrors()

	meshes = {}
	world, owner, client = start({ editableApis = false, mesh = 77, meshes = meshes })
	command(world, owner, "cape me")
	world:run(20)
	expect(#getWarnings(world), 1, "the number of warnings")
	command(world, owner, "cape me blue")
	world:run(50)
	meshes[77] = { skinned = true, size = CAPE }
	expect((getLook(client, owner.Character)), 0, "the number of meshes without another cape")
	command(world, owner, "cape me red")
	world:run(1)
	expect((getLook(client, owner.Character)), 1, "the number of meshes after the next cape")
	expect(#getWarnings(world), 1, "the number of warnings in the end")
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
			["a mesh far away"] = { distance = 110 },
			["strips"] = { distance = 12, options = { editableApis = false } },
			["strips far away"] = { distance = 110, options = { editableApis = false } },
		}
	do
		local world, owner, client = start(case.options)
		command(world, owner, "cape me")
		world:run(6)
		world:clearErrors()
		local character = owner.Character
		local steps = CapeWorld.count(world, client, "Solver", "Advance")
		local function move(from, speed: number, seconds: number, check)
			local at = from
			for _ = 1, seconds * 60 do
				at *= CFrame.new(0, 0, -speed / 60)
				CapeWorld.pose(character, at, 0, at.LookVector * speed)
				CapeWorld.look(world, client, at * CFrame.new(0, 2, case.distance))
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
	local bones, mesh = CapeWorld.getBones(client, character)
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
		local at = CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 24, 2)
		assert(getLift(client, character) > 30, "running doesn't lift it")
		client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		CapeWorld.walk(world, client, character, at, 0, 3)
		assertHangs(client, character, "reduced motion while running")
		world:assertNoErrors()
	end

	-- Bob runs, and stops while nobody looks. When he is seen again, someone else's cape counts more.
	for name, isStill in { ["one too many"] = false, ["reduced motion out of sight"] = true } do
		local world, owner, client = start({ resetsPoses = false })
		client:require(world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Capes.Levels).Computer[3].Most =
			{ 1, 1, 1 }
		local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
		world:run(1)
		command(world, owner, "cape bob")
		world:run(0.5)
		local at = CapeWorld.walk(world, client, bob.Character, CFrame.new(0, 3, 0), 24, 2)
		assert(getLift(client, bob.Character) > 30, `{name}: running doesn't lift it`)
		CapeWorld.look(world, client, at * CFrame.new(0, 2, 40) * CFrame.Angles(0, math.pi, 0))
		world:run(0.3)
		CapeWorld.pose(bob.Character, at, 0)
		if isStill then
			client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		else
			command(world, owner, "cape me")
			CapeWorld.pose(owner.Character, at * CFrame.new(3, 0, 0), 0)
		end
		world:run(1)
		CapeWorld.look(world, client, at * CFrame.new(0, 2, 12))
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
	CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 0, 3)
	local rest = getLift(client, character)
	for index, place in
		{
			CFrame.new(800, 50, -300),
			CFrame.new(800, 50, -330),
			CFrame.new(0, 3, 0) * CFrame.Angles(0, 3, 0),
		}
	do
		CapeWorld.pose(character, place, 0)
		CapeWorld.look(world, client, place * CFrame.new(0, 2, 12))
		world:step()
		local lift = getLift(client, character)
		near(lift, rest, 6, `the lift right after teleport {index}`)
		CapeWorld.walk(world, client, character, place, 0, 0.3)
	end
	CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 16, 1)
	world:step(2)
	CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 16, 0.2, function()
		local bones = CapeWorld.getBones(client, character)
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
	local steps = CapeWorld.count(world, client, "Solver", "Advance")
	local writes = CapeWorld.count(world, client, "Cloth", "Write")
	local at = CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 16, 1)
	near(steps.Count, 60, 3, "the number of steps in a second of walking")
	world:run(6)
	steps.Count, writes.Count = 0, 0
	world:run(5)
	expect(steps.Count + writes.Count, 0, "the number of steps and writes at rest")
	CapeWorld.walk(world, client, character, at, 16, 0.5)
	assert(steps.Count > 25, "it still sleeps")

	-- Turned away, nobody sees it. The camera is close, so it has to be well past.
	world:run(0.2)
	CapeWorld.look(world, client, at * CFrame.new(0, 0, 40) * CFrame.Angles(0, math.pi, 0))
	world:run(0.3)
	steps.Count, writes.Count = 0, 0
	character:PivotTo(at * CFrame.new(0, 0, -1))
	world:run(1)
	expect(steps.Count + writes.Count, 0, "the number of steps and writes out of sight")

	-- With reduced motion it sinks down and then rests.
	CapeWorld.walk(world, client, character, at, 16, 1)
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	CapeWorld.walk(world, client, character, at, 16, 2)
	steps.Count, writes.Count = 0, 0
	CapeWorld.walk(world, client, character, at, 16, 1)
	expect(steps.Count + writes.Count, 0, "the number of steps and writes with reduced motion")
	assert(getLift(client, character) < 12, `it hangs at {getLift(client, character)} degrees`)
	world:assertNoErrors()
end)

test("wind moves a cape that stands still", function()
	local world, owner, client = start()
	command(world, owner, "cape me")
	local character = owner.Character
	CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 0, 6)
	local rest = getLift(client, character)
	world.game.Workspace.GlobalWind = Vector3.new(0, 0, 25)
	CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 0, 2)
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

	local steps = CapeWorld.count(world, client, "Solver", "Advance")
	command(world, owner, "cape bob")
	world:run(0.5)
	world:await(function()
		bob:LoadCharacterAsync()
	end)
	world:run(1)
	assert(select(2, CapeWorld.getBones(client, bob.Character)), "it is gone after a respawn")
	command(world, owner, "giant bob")
	world:run(1)
	local _, mesh = CapeWorld.getBones(client, bob.Character)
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

test(
	"parts that stream out and in while the rest of the cape stays never leave it invisible or double",
	function()
		for _, style in { "smooth", "simple" } do
			for _, gone in { "the strips", "the strips and the mesh", "the mesh", "the torso", "all of them" } do
				local world, owner, client = start()
				local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
				world:run(1)
				command(world, owner, `capes {style}`)
				command(world, owner, "cape bob")
				local character = bob.Character
				local folder, torso = character.KeystoneCape, character.UpperTorso
				CapeWorld.look(world, client, torso.CFrame * CFrame.new(0, 2, 12))
				world:run(1)
				local away = {}
				if gone ~= "the torso" and gone ~= "the mesh" then
					away = { folder.Cape, folder.Cape2, folder.Cape3 }
				end
				if gone == "the torso" or gone == "all of them" then
					table.insert(away, torso)
				end
				local homes = {}
				for _, part in away do
					homes[part] = part.Parent
					part.Parent = nil
				end
				client:run(function()
					-- What only this device has is lost or not, and so is what it changed.
					local mesh = folder:FindFirstChild("CapeMesh")
					if mesh and gone ~= "the strips" and gone ~= "the torso" then
						mesh:Destroy()
					end
					for _, part in away do
						part.LocalTransparencyModifier = 0
					end
				end)
				world:run(1)
				for part, home in homes do
					part.Parent = home
				end
				for step = 1, 60 do
					world:step()
					local meshes, hidden = getLook(client, character)
					local name = `{style}, {gone}, {step} steps later`
					expect(hidden, meshes, `{name}: how invisible the strips are`)
					if step > 10 then
						expect(meshes, if style == "smooth" then 1 else 0, `{name}: the number of meshes`)
					end
				end
				-- It moves again.
				CapeWorld.walk(world, client, character, torso.CFrame, 16, 1)
				local _, _, lift = getLook(client, character)
				assert(
					style == "simple" and lift > 10 or lift > 25,
					`{style}, {gone}: walking lifts it by {lift}`
				)
				world:assertNoErrors()
			end
		end
	end
)

------------------------------------------------------------------------------------------------- styles

--- How many functions the scripts of a device have connected to the events of frames.
local function countConnections(world, client): number
	local count = 0
	for _, signal in Instances.record(world:service("RunService")).signals do
		for _, connection in signal.connections do
			count += if connection.side == client.side then 1 else 0
		end
	end
	return count
end

local function getStyle(world, client): string
	return client
		:require(world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Stores.CapeStyle).Current
		:get()
end

--- Where the middle of the hem is in the space of the torso, as drawn.
local function getHem(client, character)
	local bones, mesh = CapeWorld.getBones(client, character)
	if mesh then
		return mesh.CapeWeld.Part0.CFrame:PointToObjectSpace(bones.KeystoneCape_4_2.Position)
	end
	return client:run(function()
		local folder = character.KeystoneCape
		local frame = CFrame.identity
		for _, name in { "Cape", "Cape2", "Cape3" } do
			local joint = folder[name].CapeJoint
			frame *= joint.C0 * joint.Transform * joint.C1:Inverse()
		end
		return (frame * CFrame.new(0, -folder.Cape3.Size.Y / 2, 0)).Position
	end)
end

for name, motion in
	{
		["standing"] = { speed = Vector3.zero },
		["walking"] = { speed = Vector3.new(0, 0, -16) },
		["walking backwards"] = { speed = Vector3.new(0, 0, 16) },
		["turning"] = { speed = Vector3.new(0, 0, -16), spin = 4 },
		["turning the other way"] = { speed = Vector3.zero, spin = -6 },
		["falling"] = { speed = Vector3.new(0, -100, 0) },
		["turning without a mesh"] = { speed = Vector3.new(0, 0, -16), spin = 4, hasNoMesh = true },
		["falling without a mesh"] = { speed = Vector3.new(0, -100, 0), hasNoMesh = true },
	}
do
	test(`switching while {name} moves the hem no more than a few frames of movement do`, function()
		local world, owner, client = start({ editableApis = not motion.hasNoMesh })
		command(world, owner, "cape me")
		world:run(6)
		world:clearErrors()
		local character = owner.Character
		local request = world.game.ReplicatedStorage.Keystone.Request
		local spin = motion.spin or 0
		local at, last = CFrame.new(0, 500, 0), nil
		local function go(steps: number, when: string?)
			for step = 1, steps do
				at = at * CFrame.new(motion.speed / 60) * CFrame.Angles(0, spin / 60, 0)
				CapeWorld.pose(character, at, 0, at:VectorToWorldSpace(motion.speed))
				character.UpperTorso.AssemblyAngularVelocity = Vector3.new(0, spin, 0)
				CapeWorld.look(world, client, at * CFrame.new(0, 2, 12))
				world:step()
				local hem = getHem(client, character)
				if when then
					local moved = (hem - last).Magnitude
					assert(moved < 0.25, `{when}, step {step}: the hem moves by {moved} studs in a frame`)
				end
				last = hem
			end
		end
		go(150)
		for _, style in { "simple", "smooth", "simple", "smooth" } do
			world:startRemote({}, owner, request, "run", `capes {style}`)
			go(60, `to {style}`)
			expect(getStyle(world, client), style, "the style")
		end
		world:assertNoErrors()
	end)
end

test("switching works both ways, and only on that screen", function()
	for name, options in { ["a mesh"] = {}, ["strips"] = { editableApis = false } } do
		local world, owner, client = start(options)
		local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
		local other = world:bootClient(bob)
		world:run(1)
		command(world, owner, "cape all")
		world:run(6)
		world:clearErrors()
		local character = owner.Character
		local request = world.game.ReplicatedStorage.Keystone.Request
		local at = CapeWorld.walk(world, client, character, CFrame.new(0, 3, 0), 16, 1)
		local meshes = select(1, getLook(client, character))
		expect(meshes, if name == "a mesh" then 1 else 0, `{name}: the number of meshes at first`)
		for _, style in { "simple", "smooth", "simple", "smooth" } do
			world:startRemote({}, owner, request, "run", `capes {style}`)
			at = CapeWorld.walk(world, client, character, at, 16, 0.5, function()
				local count, hidden = getLook(client, character)
				expect(hidden, count, `{name}: how invisible the strips are`)
			end)
			expect(getStyle(world, client), style, `{name}: the style`)
			expect(getStyle(world, other), "smooth", `{name}: the style of someone else`)
			expect((getLook(client, character)), if style == "smooth" then meshes else 0, `{name}: meshes`)
			expect(
				(getLook(client, bob.Character)),
				if style == "smooth" then meshes else 0,
				`{name}: of Bob`
			)
			expect((getLook(other, character)), meshes, `{name}: meshes for someone else`)
		end
		world:assertNoErrors()
	end
end)

test("the style that is off costs nothing, and neither does without capes", function()
	local world, owner, client = start()
	local none = countConnections(world, client)
	command(world, owner, "capes simple")
	expect(countConnections(world, client), none, "connections without a cape")
	command(world, owner, "cape me")
	world:run(0.5)
	local steps = CapeWorld.count(world, client, "Solver", "Advance")
	local made = CapeWorld.count(world, client, "Cloth", "New")
	CapeWorld.walk(world, client, owner.Character, CFrame.new(0, 3, 0), 16, 2)
	expect(steps.Count + made.Count, 0, "what the smooth style did")
	expect(countConnections(world, client), none + 1, "connections of the simple style")
	command(world, owner, "capes smooth")
	world:run(0.5)
	expect(countConnections(world, client), none + 2, "connections of the smooth style")
	command(world, owner, "uncape me")
	world:run(0.5)
	expect(countConnections(world, client), none, "connections after the last cape")
	world:assertNoErrors()
end)

test("a cape that nobody looks at goes back to how the server made it when the style changes", function()
	local world, owner, client = start({ resetsPoses = false })
	command(world, owner, "cape me")
	world:run(0.5)
	command(world, owner, "capes simple")
	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	world:run(3)
	for index, turn in getTurns(client, owner.Character) do
		near(turn, 0, 1e-3, `the turn of strip {index}`)
	end
	world:assertNoErrors()
end)

test("everyone may choose, and finds the choice again on the next visit", function()
	local world = start()
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	world:run(1)
	command(world, bob, "capes si")
	world:run(1)
	local saved = world.datastores["Keystone_v1/global"].capes_30
	expect(saved.value, "simple", "what is saved")
	expect(saved.userIds[1], 30, "whose it is")
	world:removePlayer(bob)
	world:run(1)
	bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local client = world:bootClient(bob)
	world:run(1)
	expect(getStyle(world, client), "simple", "the style on the next visit")
	local ok, problem = pcall(command, world, bob, "capes heavy")
	assert(not ok and string.find(problem, "smooth, simple", 1, true), problem)
	world:assertNoErrors()
end)

test(
	"a choice that couldn't be saved is not said to be, and is saved with the next try or on leaving",
	function()
		local world = start()
		local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
		world:run(1)
		local function say(line: string): string
			local request = world.game.ReplicatedStorage.Keystone.Request
			return world:invokeRemote(bob, request, "run", line).Results[1].Message
		end
		local function getSaved(): string?
			local entry = world.datastores["Keystone_v1/global"].capes_30
			return entry and entry.value
		end
		world.failDataStores = true
		for _ = 1, 2 do
			assert(
				string.find(say("capes simple"), "couldn't be saved", 1, true),
				"it says that it was saved"
			)
		end
		world.failDataStores = false
		expect(say("capes simple"), "Capes are simple for you now.", "the answer when it works again")
		expect(getSaved(), "simple", "what is saved")
		world:run(11)

		world.failDataStores = true
		say("capes smooth")
		world.failDataStores = false
		world:removePlayer(bob)
		world:run(3)
		expect(getSaved(), "smooth", "what is saved on leaving")
		world:clearErrors()
	end
)

--- Moves a body for a while with a speed in its own space, which the harness doesn't work out by itself.
local function move(world, client, character, speed, seconds: number, check)
	local torso = character.UpperTorso
	for _ = 1, seconds * 60 do
		torso.AssemblyLinearVelocity = torso.CFrame:VectorToWorldSpace(speed)
		client:run(function()
			world.game.Workspace.CurrentCamera.CFrame = character.HumanoidRootPart.CFrame
				* CFrame.new(0, 2, 12)
		end)
		world:step()
		if check then
			check()
		end
	end
end

test("the cape of the server is a few light parts that hang on the shoulders and don't collide", function()
	local world, owner = start()
	command(world, owner, "cape me red")
	local character = owner.Character
	local torso, folder = character.UpperTorso, character.KeystoneCape
	expect(#folder:GetChildren(), 3, "the number of parts")
	for _, strip in folder:GetChildren() do
		for _, property in { "CanCollide", "CanQuery", "CanTouch", "CastShadow", "Anchored" } do
			expect(strip[property], false, `{strip.Name}.{property}`)
		end
		expect(strip.Massless, true, "whether it is massless")
		expect(strip.Material, Enum.Material.Fabric, "its material")
		local place = torso.CFrame:ToObjectSpace(strip.CFrame)
		assert(place.Z > torso.Size.Z / 2, `{strip.Name} is in the back`)
	end
	local top = folder.Cape.CFrame:PointToWorldSpace(folder.Cape.CapeJoint.C1.Position)
	local shoulders = torso.CFrame:PointToObjectSpace(top)
	assert(math.abs(shoulders.Y - torso.Size.Y / 2) < 1e-3, `it hangs at {shoulders}`)
	world:assertNoErrors()
end)

test("a simple cape lifts when walking and falling, and comes down again", function()
	local world, owner, client = start()
	command(world, owner, "capes simple && cape me")
	world:run(0.5)
	local character = owner.Character
	move(world, client, character, Vector3.zero, 2)
	assert(math.abs(getTurns(client, character)[1]) < 3, "it is lifted while standing")
	move(world, client, character, Vector3.new(0, 0, -16), 2)
	local walking = getTurns(client, character)[1]
	assert(walking > 20 and walking < 50, `walking lifts it by {walking} degrees`)
	move(world, client, character, Vector3.new(0, -100, 0), 2)
	assert(getTurns(client, character)[1] > walking + 20, "falling doesn't lift it further")
	move(world, client, character, Vector3.new(0, 0, 16), 2)
	assert(getTurns(client, character)[1] < 6, "walking backwards lifts it")

	client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
	move(world, client, character, Vector3.new(0, 0, -16), 2)
	for _, turn in getTurns(client, character) do
		expect(turn, 0, "the turn of a strip with reduced motion")
	end
	command(world, owner, "uncape me")
	world:run(1)
	world:assertNoErrors()
end)

test("a simple cape doesn't tremble after days when its wearer changes speed", function()
	local world, owner, client = start()
	world.scheduler.now += 3 * 24 * 3600
	command(world, owner, "capes simple && cape me")
	world:run(1)
	local character = owner.Character
	local last = nil
	for step = 1, 40 do
		move(world, client, character, Vector3.new(0, 0, -step), 0.05, function()
			local hem = getHem(client, character)
			local moved = if last then (hem - last).Magnitude else 0
			assert(moved < 0.2, `the hem moves by {moved} studs in a frame`)
			last = hem
		end)
	end
	world:assertNoErrors()
end)

test("only the nearest simple capes move, and the strips never jump", function()
	local world, owner, client = start({ maxPlayers = 40 })
	local players = { owner }
	for index = 2, 20 do
		players[index] = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	world:run(1)
	command(world, owner, "capes simple && cape all")
	for index, player in players do
		player.Character:PivotTo(CFrame.new(index * 4, 3, if index == 5 then -200 else 0))
	end
	local last = 0
	move(world, client, owner.Character, Vector3.new(0, 0, -16), 2, function()
		local turn = getTurns(client, owner.Character)[1]
		assert(math.abs(turn - last) < 8, `it jumps from {last} to {turn}`)
		last = turn
	end)
	local moving = 0
	for index, player in players do
		if math.abs(getTurns(client, player.Character)[3]) > 0 then
			moving += 1
			assert(index ~= 5, "one that is far away moves")
		end
	end
	expect(moving, 12, "the number of capes that move")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- graphics quality

local setQuality = CapeWorld.setQuality

--- The step of detail for each graphics quality from 1 to 10.
local STEPS = { 1, 2, 2, 3, 3, 3, 4, 4, 5, 5 }

local function getStep(world, client): number
	return client:require(world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Capes.Detail).GetStep()
end

local TOUCH = { platform = "touch", viewport = Vector2.new(844, 390) }

--- A world in which the first player and as many others as are missing wear capes, once these have settled.
local function startCrowd(count: number, style: string?, device)
	local world, owner, client = start({ maxPlayers = 60, device = device })
	local players = { owner }
	for index = 2, count do
		players[index] = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	world:run(1)
	-- Parts that no cape looks at only cost the harness time.
	for _, player in players do
		for _, part in player.Character:GetChildren() do
			if
				string.find(part.Name, "Arm")
				or string.find(part.Name, "Hand")
				or string.find(part.Name, "Foot")
			then
				part:Destroy()
			end
		end
	end
	world:run(0.1)
	command(world, owner, `{if style then `capes {style} && ` else ""}cape all`)
	world:run(0.5)
	return world, client, players, owner
end

--- Lets a crowd walk away from a camera that follows, in rows of 8 which begin some studs in front of it. Calls
--- check after each frame.
local function walkCrowd(world, client, players, from: number, frames: number, check)
	for frame = 1, frames do
		world.walked = (world.walked or 0) + 16 / 60
		local swing = math.sin(world.walked * 0.55) * 0.66
		for index, player in players do
			local column, row = (index - 1) % 8, (index - 1) // 8
			local at = CFrame.new((column - 3.5) * 3, 3, -world.walked - from - row * 3)
			CapeWorld.pose(player.Character, at, swing, Vector3.new(0, 0, -16))
		end
		CapeWorld.look(world, client, CFrame.new(0, 5, -world.walked))
		world:step()
		if check then
			check(frame)
		end
	end
end

--- Counts updates of cloth, and bones and joints that are written, from now on.
local function countWork(world, client)
	local modules = world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Capes
	local work = { Updates = 0, Written = 0, Legs = 0 }
	local solver, cloths = client:require(modules.Solver), client:require(modules.Cloth)
	local advance, write = solver.Advance, cloths.Write
	function solver.Advance(cloth, ...)
		work.Updates += 1
		work.Legs += if cloth.LegCount > 0 then 1 else 0
		return advance(cloth, ...)
	end
	function cloths.Write(view, cloth)
		work.Written += if not view.Mesh then 3 elseif cloth.Wide or cloth.OffsetShare > 0 then 12 else 4
		return write(view, cloth)
	end
	return work
end

test("the graphics quality is known from 1 to 10, and 0 while it is automatic or can't be read", function()
	local world, _, client = start()
	local device = client:require(world.game.ReplicatedStorage.Keystone.Client.Core.Device)
	expect(device.Quality:get(), 0, "the quality at first")
	for _, level in { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 0, 1, 0 } do
		setQuality(world, client, level)
		expect(device.Quality:get(), level, "the quality")
		expect(getStep(world, client), STEPS[level] or 3, `the step at {level}`)
		expect(device.LowQuality:get(), level == 1, `whether {level} is the lowest`)
	end
	setQuality(world, client, 1)
	client:set(world:service("UserGameSettings"), "SavedQualityLevel", "something new")
	expect(device.Quality:get(), 0, "the quality when it can't be read")
	expect(device.LowQuality:get(), false, "whether that is the lowest")
	world:assertNoErrors()
end)

--- What 40 capes close by cost at each step: updates in a second, and bones and joints written in a frame. The
--- screen shows 60 frames a second.
for name, case in
	{
		computer = {
			updates = {
				4 * 30 + 8 * 15,
				3 * 60 + 9 * 30 + 12 * 15,
				12 * 60 + 20 * 30 + 8 * 15,
				20 * 60 + 20 * 30,
				30 * 60 + 10 * 60,
			},
			written = { 16, 66, 192, 280, 400 },
		},
		touch = {
			device = TOUCH,
			updates = {
				3 * 30 + 7 * 15,
				2 * 60 + 5 * 30 + 11 * 15,
				4 * 60 + 8 * 30 + 16 * 15,
				6 * 60 + 10 * 30 + 16 * 15,
				8 * 60 + 12 * 30 + 16 * 20,
			},
			written = { 13, 45, 80, 108, 141 },
		},
	}
do
	test(`what forty smooth capes cost at each quality: {name}`, function()
		local world, client, players = startCrowd(40, "smooth", case.device)
		setQuality(world, client, 1)
		walkCrowd(world, client, players, 14, 30)
		local work = countWork(world, client)
		for step, quality in { 1, 3, 4, 7, 9 } do
			setQuality(world, client, quality)
			walkCrowd(world, client, players, 14, 35)
			work.Updates, work.Written = 0, 0
			walkCrowd(world, client, players, 14, 60)
			-- Which second an update falls into varies a little.
			near(work.Updates / case.updates[step], 1, 0.06, `updates at {quality} of what is expected`)
			near(work.Written / 60 / case.written[step], 1, 0.08, `writes at {quality} of what is expected`)
		end
		world:assertNoErrors()
	end)
end

test("simple capes follow the quality as well: how many, how often and how far away", function()
	for name, case in
		{
			computer = { count = 32, most = { 4, 8, 12, 20, 30 } },
			touch = { count = 18, most = { 4, 8, 12, 14, 16 }, device = TOUCH },
		}
	do
		local world, client, players = startCrowd(case.count, "simple", case.device)
		for step, quality in { 1, 2, 5, 8, 10 } do
			setQuality(world, client, quality)
			walkCrowd(world, client, players, 14, 80)
			local moving = 0
			for _, player in players do
				moving += if getTurns(client, player.Character)[1] > 10 then 1 else 0
			end
			expect(moving, case.most[step], `{name}: the capes that sway at {quality}`)
		end
		world:assertNoErrors()
	end

	-- One of someone else, at a distance, with the player's own out of the way.
	local world, client, players = startCrowd(2, "simple")
	for step, range in { 40, 50, 60, 90, 120 } do
		setQuality(world, client, ({ 1, 2, 5, 8, 10 })[step])
		for distance, moves in { [range * 0.85] = true, [range * 1.2] = false } do
			for _ = 1, 100 do
				CapeWorld.pose(players[1].Character, CFrame.new(0, 3, 500), 0)
				local at = CFrame.new(0, 3, -distance)
				CapeWorld.pose(players[2].Character, at, 0, Vector3.new(0, 0, -16))
				CapeWorld.look(world, client, CFrame.new(0, 3, 0))
				world:step()
			end
			local turn = getTurns(client, players[2].Character)[1]
			assert(moves == (turn > 10), `at step {step} one {distance} studs away is turned by {turn}`)
		end
	end
	world:assertNoErrors()
end)

test("with a better quality capes farther away move, and more of them stay clear of legs", function()
	local world, client, players = startCrowd(2, "smooth")
	local work = countWork(world, client)
	--- Updates in a second for a cape of someone else, and whether its legs counted.
	local function look(distance: number): (number, boolean)
		local function go(frames: number)
			for _ = 1, frames do
				world.walked = (world.walked or 0) + 16 / 60
				CapeWorld.pose(players[1].Character, CFrame.new(0, 3, 500), 0)
				local at = CFrame.new(0, 3, -distance - world.walked)
				CapeWorld.pose(players[2].Character, at, 0, Vector3.new(0, 0, -16))
				CapeWorld.look(world, client, CFrame.new(0, 3, -world.walked))
				world:step()
			end
		end
		go(30)
		work.Updates, work.Legs = 0, 0
		go(60)
		return work.Updates, work.Legs > 0
	end
	for quality, case in
		{
			[1] = { [30] = { 30, false }, [70] = { 15, false }, [90] = { 0, false } },
			[3] = { [15] = { 60, false }, [80] = { 15, false }, [115] = { 0, false } },
			[5] = { [25] = { 60, true }, [50] = { 30, false }, [120] = { 15, false }, [160] = { 0, false } },
			[7] = { [35] = { 60, true }, [70] = { 30, false }, [150] = { 20, false }, [215] = { 0, false } },
			[10] = { [50] = { 60, true }, [100] = { 60, true }, [200] = { 30, false }, [260] = { 0, false } },
		}
	do
		setQuality(world, client, quality)
		for distance, expected in case do
			world:run(0.2)
			CapeWorld.look(world, client, CFrame.new(0, 500, 0))
			world:run(0.3)
			local updates, hasLegs = look(distance)
			near(updates, expected[1], 2, `updates at quality {quality}, {distance} studs away`)
			expect(hasLegs, expected[2], `whether legs count at {quality}, {distance} studs away`)
		end
	end
	world:assertNoErrors()
end)

--- Where the hems of all capes are, in the space of the torso.
local function getHems(client, players)
	local hems = {}
	for index, player in players do
		hems[index] = getHem(client, player.Character)
	end
	return hems
end

--- Raises when a hem has moved further than allowed since last time. Returns where they are now.
local function compareHems(client, players, last, most: number, when: string)
	local hems = getHems(client, players)
	for index, hem in hems do
		local moved = (hem - last[index]).Magnitude
		assert(moved < most, `{when}: the hem of cape {index} moves by {moved} studs in a frame`)
	end
	return hems
end

for _, count in { 1, 40 } do
	for _, style in { "smooth", "simple" } do
		test(`sliding through all qualities can't be seen on {count} {style} capes`, function()
			local world, client, players = startCrowd(count, style)
			setQuality(world, client, 10)
			walkCrowd(world, client, players, 14, 150)
			local made = CapeWorld.count(world, client, "Solver", "New")
			local shown = CapeWorld.count(world, client, "Cloth", "New")
			local last = getHems(client, players)
			local quality = 10
			local function watch(when: string)
				return function(frame)
					last =
						compareHems(client, players, last, 0.35, `{when}, frame {frame}, quality {quality}`)
				end
			end
			-- Each step for a while, and then one in every frame, there and back.
			for _, level in if count == 1 then { 8, 5, 3, 1, 2, 4, 7, 9 } else { 6, 1, 9 } do
				quality = level
				setQuality(world, client, level)
				walkCrowd(world, client, players, 14, 30, watch("slowly"))
			end
			for index = 1, if count == 1 then 80 else 36 do
				quality = 10 - math.abs(index % 18 - 9)
				setQuality(world, client, quality)
				walkCrowd(world, client, players, 14, 1, watch("quickly"))
			end
			expect(made.Count + shown.Count, 0, "the capes that started over")
			expect(getStyle(world, client), style, "the style")
			world:assertNoErrors()
		end)
	end
end

test("the style follows the quality to the lowest and back until the player chooses", function()
	for _, count in { 1, 20 } do
		local world, client, players, owner = startCrowd(count)
		setQuality(world, client, 6)
		walkCrowd(world, client, players, 14, 120)
		local last = getHems(client, players)
		local made = CapeWorld.count(world, client, "Cloth", "New")
		local function watch(frame)
			for index, player in players do
				local meshes, hidden = getLook(client, player.Character)
				expect(hidden, meshes, `frame {frame}: how invisible the strips of cape {index} are`)
			end
			last = compareHems(client, players, last, 0.35, `frame {frame}`)
		end
		-- Past the lowest, without staying there.
		for _ = 1, 3 do
			for _, quality in { 3, 1, 1, 2, 6 } do
				setQuality(world, client, quality)
				walkCrowd(world, client, players, 14, 3, watch)
			end
		end
		expect(made.Count, 0, "the meshes made by going past the lowest")
		for _ = 1, 2 do
			setQuality(world, client, 1)
			walkCrowd(world, client, players, 14, 60, watch)
			expect(getStyle(world, client), "simple", "the style at the lowest")
			expect((getLook(client, players[count].Character)), 0, "the number of meshes at the lowest")
			setQuality(world, client, 6)
			walkCrowd(world, client, players, 14, 60, watch)
			expect((getLook(client, players[count].Character)), 1, "the number of meshes above it")
		end
		expect(made.Count, count * 2, "the meshes made by staying there twice")

		-- A choice holds at every quality.
		for _, style in { "smooth", "simple" } do
			command(world, owner, `capes {style}`)
			for _, quality in { 1, 5, 10, 0, 1 } do
				setQuality(world, client, quality)
				world:run(0.6)
				expect(getStyle(world, client), style, `the style at {quality}`)
				local meshes = if style == "smooth" then 1 else 0
				expect(
					(getLook(client, players[count].Character)),
					meshes,
					`the number of meshes at {quality}`
				)
			end
		end
		world:assertNoErrors()
	end
end)

test("a cape that is taken off or put on while the style changes is no different", function()
	local world, client, players, owner = startCrowd(20)
	local connections = countConnections(world, client)
	for _, quality in { 1, 6, 1, 6 } do
		setQuality(world, client, quality)
		world:run(0.32)
		command(world, owner, "uncape guest3 && uncape guest12 && cape guest12 blue")
		world:run(1)
		for index, player in players do
			if index ~= 3 then
				local meshes, hidden = getLook(client, player.Character)
				expect(meshes, if quality == 1 then 0 else 1, `meshes of cape {index} at {quality}`)
				expect(hidden, meshes, `how invisible the strips of cape {index} are`)
			end
		end
		command(world, owner, "cape guest3")
	end
	expect(countConnections(world, client), connections, "connections in the end")
	command(world, owner, "uncape all")
	world:run(0.5)
	expect(countConnections(world, client), connections - 2, "connections without capes")
	world:assertNoErrors()
end)

test("with reduced motion capes hang still at every quality", function()
	for _, style in { "smooth", "simple" } do
		local world, client, players = startCrowd(3, style)
		client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		walkCrowd(world, client, players, 14, 120)
		local work = countWork(world, client)
		local last = getHems(client, players)
		for quality = 0, 10 do
			setQuality(world, client, quality)
			walkCrowd(world, client, players, 14, 20)
			last = compareHems(client, players, last, 1e-3, `{style} at {quality}`)
		end
		expect(work.Updates + work.Written, 0, `{style}: the updates and writes`)
		world:assertNoErrors()
	end
end)

test("a faster screen gets more than 60 updates at the highest quality only", function()
	local world, client, players = startCrowd(1, "smooth")
	local work = countWork(world, client)
	for quality, expected in { [6] = 60, [8] = 60, [10] = 120 } do
		setQuality(world, client, quality)
		for frame = 1, 240 do
			if frame == 121 then
				work.Updates = 0
			end
			local at = CFrame.new(0, 3, -frame * 16 / 120)
			CapeWorld.pose(players[1].Character, at, math.sin(frame / 14) * 0.6, Vector3.new(0, 0, -16))
			CapeWorld.look(world, client, at * CFrame.new(0, 2, 12))
			world:step(1 / 120)
		end
		near(work.Updates, expected, 3, `updates in a second at {quality}`)
		local lift = getLift(client, players[1].Character)
		assert(lift > 20 and lift < 60, `at {quality} walking lifts it by {lift} degrees`)
	end
	world:assertNoErrors()
end)

test("capes that take too long become fewer at every quality, and the own one stays as it is", function()
	for _, style in { "smooth", "simple" } do
		local world, client, players = startCrowd(12, style)
		local modules = world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Capes
		-- The clock of the harness stands still within a frame, so every update moves it.
		local cost, spent, own = 3e-4, 0, 0
		local module, name = client:require(modules.Cloth), "Write"
		if style == "simple" then
			module, name = client:require(modules.Simple), nil
		end
		if name then
			local original = module[name]
			module[name] = function(view, ...)
				world.scheduler.now += cost
				spent += cost
				own += if view.Body.Character == players[1].Character then 1 else 0
				return original(view, ...)
			end
		else
			-- Every joint of the first strip that is written counts as one cape.
			local body = client:require(modules.Body)
			local find = body.Find
			body.Find = function(folder)
				local found = find(folder)
				if found then
					local joint = found.Joints[1]
					found.Joints[1] = setmetatable({}, {
						__index = function(_, key)
							return joint[key]
						end,
						__newindex = function(_, key, value)
							world.scheduler.now += cost
							spent += cost
							own += if found.Character == players[1].Character then 1 else 0
							joint[key] = value
						end,
					})
				end
				return found
			end
		end
		for _, quality in { 10, 5, 1 } do
			setQuality(world, client, quality)
			walkCrowd(world, client, players, 14, if quality == 10 then 330 else 150)
			spent, own = 0, 0
			walkCrowd(world, client, players, 14, 60)
			local budget = ({ [10] = 1.5e-3, [5] = 1e-3, [1] = 0.3e-3 })[quality]
			assert(spent / 60 < budget * 1.1, `{style} at {quality}: {spent / 60 * 1000} ms in a frame`)
			assert(spent / 60 > budget * 0.3, `{style} at {quality}: only {spent / 60 * 1000} ms in a frame`)
			assert(own >= 28, `{style} at {quality}: the own cape is updated {own} times in a second`)
		end
		world:assertNoErrors()
	end
end)

test("while the quality is automatic the detail follows how smoothly the game runs with capes", function()
	local world, client, players, owner = startCrowd(1)
	local function run(seconds: number, ...: number)
		local lengths, now, index = { ... }, 0, 0
		while now < seconds do
			index += 1
			local length = lengths[index % #lengths + 1]
			now += length
			world:step(length)
		end
	end
	local uneven = { 1 / 60, 1 / 30, 1 / 30, 1 / 60, 1 / 20 }
	expect(getStep(world, client), 3, "the step at first")
	run(30, 1 / 60)
	expect(getStep(world, client), 4, "the step of a computer that runs smoothly")
	run(15, table.unpack(uneven))
	assert(getStep(world, client) < 3, `it is still {getStep(world, client)} with slow frames`)
	expect(getStyle(world, client), "smooth", "the style, which nobody changed")

	-- What was chosen counts at once, and then the frames don't.
	setQuality(world, client, 10)
	run(10, table.unpack(uneven))
	expect(getStep(world, client), 5, "the step at the highest quality with slow frames")
	setQuality(world, client, 0)
	run(90, 1 / 60)
	assert(getStep(world, client) >= 3, "it never recovers")

	-- In the background Roblox draws less, and without capes nobody looks.
	local step = getStep(world, client)
	world:focusWindow(client, false)
	run(20, 1 / 10)
	world:focusWindow(client, true)
	run(2, 1 / 60)
	expect(getStep(world, client), step, "the step after a while in the background")
	command(world, owner, "uncape me")
	world:run(0.5)
	local noted = CapeWorld.count(world, client, "Pace", "Note")
	run(20, table.unpack(uneven))
	expect(noted.Count, 0, "the frames that were noted without capes")
	expect(getStep(world, client), step, "the step after slow frames without capes")
	expect(players[1], owner, "whose cape it was")
	world:assertNoErrors()
end)

test("a phone that runs smoothly gets no more than what suits it", function()
	local world, client = startCrowd(1, nil, TOUCH)
	for _ = 1, 120 do
		world:run(1, 1 / 60)
	end
	expect(getStep(world, client), 3, "the step after two minutes")
	world:assertNoErrors()
end)

test("changes of the detail while it is automatic can't be seen either", function()
	local world, client, players = startCrowd(12)
	walkCrowd(world, client, players, 14, 120)
	local levels = client:require(world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Capes.Pace)
	local original, target = levels.Note, 3
	levels.Note = function(pace)
		pace.Step = target
	end
	local last = getHems(client, players)
	for _, step in { 2, 1, 2, 3, 4, 1, 4 } do
		target = step
		walkCrowd(world, client, players, 14, 25, function(frame)
			last = compareHems(client, players, last, 0.35, `to step {step}, frame {frame}`)
		end)
		expect(getStep(world, client), step, "the step")
	end
	levels.Note = original
	world:assertNoErrors()
end)

Harness.finish()
