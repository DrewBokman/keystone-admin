--[[
	Experiences where people have the older kind of body, with six parts: nothing that Keystone makes has another one, and whoever is
	changed is a proper character of that kind meanwhile and the same as before afterwards. See Server/Services/Bodies. That all other
	commands leave nothing behind on them is in Clean.spec, and how they are drawn from afar in Figures.spec.
]]

local BossWorld = require("./BossWorld")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local OldBody = require("./OldBody")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Color3, Enum, Vector3 = Types.CFrame, Types.Color3, Types.Enum, Types.Vector3
local test = Harness.test
local succeed, refuse = ShowWorld.succeed, ShowWorld.refuse
local R6, R15 = Enum.HumanoidRigType.R6, Enum.HumanoidRigType.R15

OldBody.dressForReal()

--- Whom somebody can become: an avatar with another shirt, a red hat and another skin.
local STAR = 77
--- An item for ;hat.
local HAT = 1365767

local NEWER = {}
for _, name in
	{
		"UpperTorso",
		"LowerTorso",
		"LeftUpperArm",
		"LeftLowerArm",
		"LeftHand",
		"RightUpperArm",
		"RightLowerArm",
		"RightHand",
		"LeftUpperLeg",
		"LeftLowerLeg",
		"LeftFoot",
		"RightUpperLeg",
		"RightLowerLeg",
		"RightFoot",
	}
do
	NEWER[name] = true
end

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function near(actual, expected, what)
	local away = if type(actual) == "number"
		then math.abs(actual - expected)
		else (actual - expected).Magnitude
	if not (away <= 0.01) then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function service(world, path)
	return world:require(Harness.find(world.game.ServerScriptService.Keystone, "Server", path))
end

--- What people have in the experience that scripts have put on them, and that Roblox knows nothing of.
local function dressByScript(model)
	local world = model.world
	Instances.childNamed(model, "Torso").proxy.Color = Color3.fromRGB(30, 80, 160)
	Instances.build(world, "CharacterMesh", {
		Name = "Chest",
		BodyPart = Enum.BodyPart.Torso,
		MeshId = 48112070,
	}, model)
	OldBody.wear(world, model, "Quiver", "BodyBackAttachment", Vector3.new(1, 2, 0.6), Vector3.new(0, 0, 0.3))
end

--- A server where everybody has six parts. Options: those of OldBody.use, and those of ShowWorld.start.
local function start(options)
	options = options or {}
	options.build = function(world)
		OldBody.use(world, options)
		world:addUser({ Name = "Star", UserId = STAR })
		world.products[HAT] = { Name = "Fedora", AssetTypeId = Enum.AssetType.Hat.Value }
		if options.setUp then
			options.setUp(world)
		end
	end
	options.cooldowns = { "army", "zombies", "boss" }
	local world, people = ShowWorld.start(options)
	return world, people
end

--- What isn't of the older kind in a tree, or nil.
local function findNewer(root)
	for _, instance in root:GetDescendants() do
		local isNewer = instance:IsA("BasePart") and NEWER[instance.Name]
			or instance:IsA("Humanoid") and instance.RigType == R15
		if isNewer then
			return instance:GetFullName()
		end
	end
	return nil
end

local function assertOld(world, clients, what)
	local found = findNewer(world.game)
	assert(not found, `{what}: the server has {found}`)
	for _, client in clients do
		client:run(function()
			local seen = findNewer(world.game)
			assert(not seen, `{what}: a device has {seen}`)
		end)
	end
end

local function round(value: number): number
	-- Not in the middle between two of them.
	return math.round(value * 100 + 0.25) / 100 + 0
end
local function write(value): string
	if typeof(value) == "Vector3" or Types.typeof(value) == "Vector3" then
		return `{round(value.X)} {round(value.Y)} {round(value.Z)}`
	elseif Types.typeof(value) == "CFrame" then
		local list = table.pack(value:GetComponents())
		for index, number in ipairs(list) do
			list[index] = tostring(round(number))
		end
		return table.concat(list, " ")
	elseif Types.typeof(value) == "Color3" then
		return value:ToHex()
	end
	return tostring(value)
end

local SHOWN = {
	BasePart = { "Size", "Color", "Material", "Transparency" },
	JointInstance = { "C0", "C1" },
	Attachment = { "CFrame" },
	SpecialMesh = { "Scale", "Offset", "MeshId", "TextureId", "MeshType", "VertexColor" },
	Decal = { "Texture", "Transparency", "Color3" },
	Shirt = { "ShirtTemplate", "Color3" },
	Pants = { "PantsTemplate", "Color3" },
	CharacterMesh = { "MeshId", "BodyPart", "BaseTextureId" },
}
local LEFT_OUT = { Humanoid = true, Animator = true, HumanoidDescription = true, Animate = true }

--- Everything that belongs to how somebody looks, in lines, with the place of each part from the root.
local function describe(character)
	local lines = {}
	local root = character.HumanoidRootPart
	for _, instance in character:GetDescendants() do
		if LEFT_OUT[instance.ClassName] then
			continue
		end
		local line =
			`{if instance.Parent == character then "Body" else instance.Parent.Name}.{instance.Name} {instance.ClassName}`
		for class, properties in SHOWN do
			if instance:IsA(class) then
				for _, property in properties do
					line ..= ` {property}={write(instance[property])}`
				end
			end
		end
		if instance:IsA("JointInstance") then
			line ..= ` {instance.Part0.Name}-{instance.Part1.Name}`
			assert(instance.Part0:IsDescendantOf(character), `{line} leads elsewhere`)
			assert(instance.Part1:IsDescendantOf(character), `{line} leads elsewhere`)
		elseif instance:IsA("BasePart") then
			line ..= ` at {write(root.CFrame:ToObjectSpace(instance.CFrame))}`
		end
		table.insert(lines, line)
	end
	table.sort(lines)
	return lines
end

local function same(before, after, what)
	local old, new, found = {}, {}, {}
	for _, line in before do
		old[line] = (old[line] or 0) + 1
	end
	for _, line in after do
		new[line] = (new[line] or 0) + 1
	end
	for line, count in old do
		if new[line] ~= count then
			table.insert(found, `missing: {line}`)
		end
	end
	for line, count in new do
		if old[line] ~= count then
			table.insert(found, `added: {line}`)
		end
	end
	table.sort(found)
	assert(#found == 0, `{what}\n    {table.concat(found, "\n    ", 1, math.min(#found, 8))}`)
end

--- Puts every part to where its joints say, as physics do in the engine and not in the harness.
local function settle(character)
	local at = { [character.HumanoidRootPart] = character.HumanoidRootPart.CFrame }
	for _ = 1, 4 do
		for _, joint in character:GetDescendants() do
			if joint:IsA("JointInstance") or joint:IsA("AnimationConstraint") then
				local first, second = joint.Part0, joint.Part1
				if at[first] and not at[second] then
					at[second] = at[first] * joint.C0 * joint.C1:Inverse()
				elseif at[second] and not at[first] then
					at[first] = at[second] * joint.C1 * joint.C0:Inverse()
				end
			end
		end
	end
	for part, place in at do
		part.CFrame = place
	end
end

--- How far the ends of all joints are outside of the body parts that they join. Shoulders are inside of both parts.
local function assertTight(character, what)
	for _, joint in character:GetDescendants() do
		if joint:IsA("Motor6D") or joint:IsA("AnimationConstraint") then
			for part, frame in { [joint.Part0] = joint.C0, [joint.Part1] = joint.C1 } do
				local place, half = frame.Position, part.Size / 2
				local out = math.max(
					math.abs(place.X) - half.X,
					math.abs(place.Y) - half.Y,
					math.abs(place.Z) - half.Z
				)
				assert(out < 0.01, `{what}: {joint.Name} is {out} studs outside of {part.Name}`)
			end
		end
	end
end

local KINDS = {
	["the usual joints"] = {},
	["newer joints"] = { HasConstraints = true },
	["heads of their own"] = { HasFileHead = true },
}

---------------------------------------------------------------------------------------- what kind there is

test("the kind is that of those who are here, of the StarterCharacter, or of those who were here", function()
	local world, people = start({ Only = "Bob" })
	local Bodies = service(world, "Services.Bodies")
	expect(Bodies.Kind(), R15, "the kind with one of five")
	for _, name in { "owner", "admin", "other" } do
		world:removePlayer(people[name])
	end
	world:run(0.5)
	expect(Bodies.Kind(), R15, "the kind with one of two")
	world:removePlayer(people.mod)
	world:run(0.5)
	expect(Bodies.Kind(), R6, "the kind with one of one")
	world:removePlayer(people.bob)
	world:run(0.5)
	expect(Bodies.Kind(), R6, "the kind when nobody is left")
	local starter = Instances.new(world, "Model").proxy
	starter.Name = "StarterCharacter"
	local humanoid = Instances.new(world, "Humanoid").proxy
	humanoid.RigType = R15
	humanoid.Parent = starter
	starter.Parent = world.game.StarterPlayer
	expect(Bodies.Kind(), R15, "the kind with a StarterCharacter")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------- nothing else anywhere

--- Lines that make bodies or change them, and how each ends.
local LINES = {
	{ "army red blue 12", "stoparmy" },
	{ "army red blue 4 bob", "stoparmy" },
	{ "zombies all 12", "stopgame" },
	{ "clone bob 6", "clearclones" },
	{ "bot bob 6", "clearbots" },
	{ "giant bob", "unsize bob" },
	{ "tiny bob", "unsize bob" },
	{ "size bob 2", "unsize bob" },
	{ "become bob Star", "unbecome bob" },
	{ "width bob 2", "unwidth bob" },
	{ "paper bob", "unpaper bob" },
	{ `hat bob {HAT}`, "unhat bob" },
	{ "boss bob", "stopboss" },
}

for name, kind in KINDS do
	test(`nobody and nothing has more than six parts, with {name}`, function()
		local options = table.clone(kind)
		options.Dress = dressByScript
		local world, people = start(options)
		local clients = { world:bootClient(people.owner), world:bootClient(people.bob) }
		world:run(1)
		for _, entry in LINES do
			local on, off = entry[1], entry[2]
			ShowWorld.put(people.owner, 0, 0)
			ShowWorld.put(people.bob, 12, 0)
			succeed(world, people.owner, on)
			for _ = 1, 12 do
				world:run(0.5)
				assertOld(world, clients, on)
			end
			ShowWorld.run(world, people.owner, off)
			world:run(3)
			assertOld(world, clients, off)
		end
		world:assertNoErrors()
	end)
end

----------------------------------------------------------------------------------------------- copies

test(
	"copies look like people do, also like what a script has put on them, and like nothing of an effect",
	function()
		for name, kind in KINDS do
			local options = table.clone(kind)
			options.Dress = dressByScript
			local world, people = start(options)
			local Copies = service(world, "Services.Copies")
			local character = people.bob.Character
			local before = describe(character)
			local function copy()
				local made
				world:await(function()
					local parts = {
						Character = character,
						Humanoid = character.Humanoid,
						Root = character.HumanoidRootPart,
					}
					made = Copies.Build(parts)
				end)
				world:run(0.5)
				assert(made, "there is no copy")
				for _, part in made.Character:GetChildren() do
					if part:IsA("BasePart") then
						expect(part.CanCollide, false, `{name}: whether {part.Name} collides`)
					end
				end
				return made
			end
			same(before, describe(copy().Character), `{name}: a copy`)
			expect(copy().Humanoid.RigType, R6, "the kind of the copy")

			-- In the middle of a step, frozen, holding something, and with everything that ;clearfx would take off.
			succeed(
				world,
				people.owner,
				`hat bob {HAT} && crown bob && halo bob && cape bob && title bob King`
			)
			succeed(
				world,
				people.owner,
				"color bob yellow && material bob ghost && noface bob && invisible bob && freeze bob && ff bob && hipheight bob 12"
			)
			world:run(1)
			ShowWorld.create(world, "Tool", { Name = "Sword", Parent = character })
			character["Left Arm"].CFrame *= CFrame.Angles(1, 0, 0) + Vector3.new(0, 0, -0.5)
			assert(character.Torso.Transparency == 1, "Bob can be seen")
			local made = copy()
			same(before, describe(made.Character), `{name}: a copy of somebody with effects`)
			expect(made.Humanoid.HipHeight, 0, "how high the copy floats")
			for _, child in made.Character:GetChildren() do
				assert(not child:IsA("Tool") and not child:IsA("Folder"), `{child.Name} came along`)
			end
			expect(character.Archivable, false, "whether Bob can be cloned by others")
			assert(character.Torso.Transparency == 1, "Bob can be seen after it")
			-- A body that isn't whole is described by Roblox instead.
			character.Torso:Destroy()
			local other = copy()
			expect(other.Humanoid.RigType, R6, "the kind without a torso")
			assert(other.Character:FindFirstChild("Torso"), "the copy has no torso")
			world:assertNoErrors()
		end
	end
)

test(
	"armor that a script has joined to somebody comes along, but nothing huge, and soldiers wear uniforms",
	function()
		local world, people = start()
		local character = people.bob.Character
		local function join(name, count)
			local model = ShowWorld.create(world, "Model", { Name = name })
			for index = 1, count do
				local plate = ShowWorld.create(world, "Part", {
					Name = "Plate",
					Size = Vector3.new(2.2, 1, 0.4),
					CFrame = character.Torso.CFrame * CFrame.new(0, 0.3, -0.6 - index / 100),
					Parent = model,
				})
				local weld =
					ShowWorld.create(world, "WeldConstraint", { Part0 = character.Torso, Part1 = plate })
				weld.Parent = plate
				ShowWorld.create(world, "Sparkles", { Parent = plate })
			end
			ShowWorld.create(world, "Script", { Name = "Shine", Parent = model })
			model.Parent = character
		end
		join("Armor", 2)
		join("House", 200)
		local loose = ShowWorld.create(world, "Part", { Name = "Loose", Parent = character })
		-- Somebody moves on.
		ShowWorld.put(people.bob, 200, 40)
		local copy = nil
		world:await(function()
			local parts =
				{ Character = character, Humanoid = character.Humanoid, Root = character.HumanoidRootPart }
			copy = service(world, "Services.Copies").Build(parts)
		end)
		local pieces = 0
		for _, instance in copy.Character:GetDescendants() do
			assert(not instance:IsA("LuaSourceContainer"), "a script came along")
			assert(not instance:IsA("Model"), "a model came along")
			assert(not instance:IsA("Sparkles"), "sparkles came along")
			pieces += if instance.Name == "Piece" then 1 else 0
		end
		expect(pieces, 2, "the number of pieces")
		assert(
			not copy.Character:FindFirstChild("Loose"),
			"something came along that isn't joined to anything"
		)
		assert(loose.Parent == character, "Bob has lost something")
		world:await(function()
			service(world, "Army.Soldier").Dress(copy, Color3.new(1, 0, 0), false)
		end)
		assert(not copy.Character:FindFirstChild("Piece"), "a soldier wears armor over the uniform")
		assert(not copy.Character:FindFirstChildOfClass("Shirt"), "a soldier wears a shirt over the uniform")
		-- Devices color a body after them again when they get it.
		local colors = copy.Character:FindFirstChildOfClass("BodyColors")
		for _, limb in { "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" } do
			local value = colors[`{string.gsub(limb, " ", "")}Color3`]
			near(value.R, copy.Character[limb].Color.R, `the red of the {limb} by the BodyColors`)
		end
		world:assertNoErrors()
	end
)

test("scripts that look for tags and attributes don't take a copy for somebody", function()
	local world, people = start()
	local character = people.bob.Character
	for _, instance in { character, character.Torso, character.Hair, character.Hair.Handle } do
		instance:AddTag("Fighter")
		instance:SetAttribute("Team", "Red")
	end
	local copy = nil
	world:await(function()
		local parts =
			{ Character = character, Humanoid = character.Humanoid, Root = character.HumanoidRootPart }
		copy = service(world, "Services.Copies").Build(parts)
	end)
	local all = copy.Character:GetDescendants()
	table.insert(all, copy.Character)
	for _, instance in all do
		assert(not instance:HasTag("Fighter"), `{instance.Name} of a copy has a tag`)
		expect(instance:GetAttribute("Team"), nil, `the attribute of {instance.Name} of a copy`)
	end
	assert(character:HasTag("Fighter") and character.Torso:HasTag("Fighter"), "Bob has lost his tag")
	expect(character:GetAttribute("Team"), "Red", "the attribute of Bob")

	-- What somebody gets back is their own, with all of that.
	succeed(world, people.owner, "become bob Star")
	world:run(1)
	succeed(world, people.owner, "unbecome bob")
	world:run(1)
	assert(character.Hair:HasTag("Fighter"), "the hair of Bob has lost its tag")
	expect(character.Hair.Handle:GetAttribute("Team"), "Red", "the attribute of the hair of Bob")
	world:assertNoErrors()
end)

test("copies don't have the gadget that somebody wears or rides", function()
	local world, people = start()
	succeed(world, people.owner, "jetpack bob && hoverboard mod")
	world:run(1)
	local mod = people.mod
	mod.Character.Humanoid:EquipTool(mod.Backpack:FindFirstChildOfClass("Tool"))
	world:run(1)
	assert(people.bob.Character:FindFirstChild("KeystoneJetpack"), "Bob has no jetpack")
	assert(mod.Character:FindFirstChild("KeystoneHoverboard"), "Mod has no board")
	succeed(world, people.owner, "clone bob,mod 1")
	world:run(3)
	local count = 0
	for _, instance in world.game.Workspace:GetDescendants() do
		if instance:IsA("Model") and instance.Name == "KeystoneCopy" then
			count += 1
			for _, part in instance:GetDescendants() do
				assert(
					not part.Name:find("Jet") and not part.Name:find("Board") and not part.Name:find("board"),
					part.Name
				)
			end
		end
	end
	expect(count, 2, "the clones")
	world:assertNoErrors()
end)

test("where both kinds can join, copies keep their own and hats fit both", function()
	local world, people = start({ Only = "Bob" })
	local rigs = {}
	succeed(world, people.owner, "clone bob,mod 1")
	world:run(3)
	for _, instance in world.game.Workspace:GetDescendants() do
		if instance:IsA("Humanoid") and instance.Parent.Name == "KeystoneCopy" then
			table.insert(rigs, instance.RigType.Name)
		end
	end
	table.sort(rigs)
	expect(table.concat(rigs, " "), "R15 R6", "the kinds of the clones")
	world.askedKinds = {}
	succeed(world, people.owner, `become bob,mod Star && hat bob,mod {HAT}`)
	world:run(2)
	expect(world.askedKinds.R6, 1, "how often the hat was made for six parts")
	expect(world.askedKinds.R15, 1, "how often the hat was made for fifteen parts")
	world.askedKinds = {}
	succeed(world, people.owner, `hat bob {HAT}`)
	expect(world.askedKinds.R15, nil, "how often the hat was made for nobody")
	expect(people.bob.Character.Humanoid.RigType, R6, "the kind of Bob")
	expect(people.mod.Character.Humanoid.RigType, R15, "the kind of Mod")
	for _, player in { people.bob, people.mod } do
		assert(player.Character:FindFirstChild("KeystoneHat"), `{player.Name} has no hat`)
	end
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------------- become

test("become and unbecome give back what a script has put on somebody, whatever else they have", function()
	for name, kind in KINDS do
		local options = table.clone(kind)
		options.Dress = dressByScript
		local world, people = start(options)
		local owner, bob = people.owner, people.bob
		local character = bob.Character
		local before = describe(character)
		succeed(world, owner, "become bob Star")
		world:run(1)
		expect(bob.Character, character, "the character")
		assert(character:FindFirstChild("Red hat"), "there is no red hat")
		assert(not character:FindFirstChild("Quiver"), "the quiver is still there")
		expect(character.Shirt.ShirtTemplate, "rbxassetid://771", "the shirt")
		expect(character.Humanoid.RigType, R6, "the kind")
		succeed(world, owner, "unbecome bob")
		world:run(1)
		same(before, describe(character), `{name}: after unbecome`)

		-- With effects on top, in any order.
		succeed(
			world,
			owner,
			"color bob yellow && material bob neon && crown bob && giant bob && width bob 2"
		)
		world:run(1)
		succeed(world, owner, "become bob Star")
		world:run(1)
		near(character:GetScale(), 3, "the scale as somebody else")
		assert(character.Torso.Material == Enum.Material.Neon, "somebody else doesn't glow")
		near(character.Torso.Size.X, 12, "the width of the torso as somebody else")
		succeed(world, owner, "unbecome bob")
		world:run(1)
		assert(character.Torso.Material == Enum.Material.Neon, "Bob doesn't glow any more")
		succeed(world, owner, "unmaterial bob && uncolor bob && uncrown bob && unwidth bob && unsize bob")
		world:run(1)
		settle(character)
		same(before, describe(character), `{name}: after everything`)

		-- Twice, and undone.
		succeed(world, owner, "become bob Star")
		succeed(world, owner, "become bob Mod")
		world:run(1)
		expect(character.Shirt.ShirtTemplate, "rbxassetid://201", "the shirt of the second one")
		succeed(world, owner, "unbecome bob")
		world:run(1)
		same(before, describe(character), `{name}: after two others`)
		world:assertNoErrors()
	end
end)

test(
	"somebody gets their own look back when Roblox doesn't answer, and keeps the borrowed one after dying",
	function()
		local world, people = start({ Dress = dressByScript })
		local owner, bob = people.owner, people.bob
		local before = describe(bob.Character)
		succeed(world, owner, "become bob Star")
		world:run(1)
		local humanoid = bob.Character.Humanoid
		humanoid.Health = 0
		world:run(8)
		assert(bob.Character.Humanoid ~= humanoid, "Bob hasn't come back")
		assert(bob.Character:FindFirstChild("Red hat"), "Bob isn't the star any more")
		world.failing["Humanoid.Dressing"] = true
		succeed(world, owner, "unbecome bob")
		world:run(2)
		same(before, describe(bob.Character), "after Roblox didn't answer")
	end
)

test("a size that changes while somebody gets another avatar is right in the end", function()
	-- Roblox takes a moment for an avatar, in which it is built at the usual size.
	for _, only in { "Bob", "Owner" } do
		local world, people = start({ Only = only })
		local owner, bob = people.owner, people.bob
		local character = bob.Character
		for _, name in { "become bob Star", "unbecome bob" } do
			succeed(world, owner, "giant bob")
			world:run(1)
			succeed(world, owner, name)
			succeed(world, owner, "unsize bob")
			world:run(1)
			near(character:GetScale(), 1, `the scale of a giant that ended during {name}`)
			ShowWorld.run(
				world,
				owner,
				if name == "become bob Star" then "unbecome bob" else "become bob Star"
			)
			world:run(1)
			local height = character.HumanoidRootPart.Position.Y
			succeed(world, owner, name)
			succeed(world, owner, "giant bob")
			world:run(1)
			near(character:GetScale(), 3, `the scale of a giant that began during {name}`)
			local root = character.HumanoidRootPart
			near(root.Position.Y - height, root.Size.Y, "how much higher the giant is")
			succeed(world, owner, "unsize bob")
			world:run(1)
			ShowWorld.put(bob, 40, 0)
			ShowWorld.run(world, owner, if name == "become bob Star" then "unsize bob" else "unbecome bob")
			world:run(1)
		end
		near(character:GetScale(), 1, "the scale in the end")
		for _, child in character:GetChildren() do
			if child:IsA("Accessory") and child:FindFirstChild("Handle") then
				assert(child.Handle.Size.Magnitude < 3, `{child.Name} has the size of a giant`)
			end
		end
		world:assertNoErrors()
	end
end)

test("somebody whom only a script has colored gets those colors back", function()
	local world, people = start({
		Dress = function(model)
			dressByScript(model)
			Instances.destroy(Instances.childOfClass(model, "BodyColors"))
		end,
	})
	local before = describe(people.bob.Character)
	succeed(world, people.owner, "become bob Star")
	world:run(1)
	succeed(world, people.owner, "unbecome bob")
	world:run(1)
	settle(people.bob.Character)
	same(before, describe(people.bob.Character), "after unbecome")
	world:assertNoErrors()
end)

test("somebody who lies there limply gets their look back, and copies of them stand upright", function()
	for _, isLoose in { false, true } do
		local world, people = start({ Dress = dressByScript })
		local owner, bob = people.owner, people.bob
		local character = bob.Character
		local before = describe(character)
		local motors = {}
		for _, joint in character:GetDescendants() do
			if joint:IsA("Motor6D") and joint.Name ~= "RootJoint" and joint.Name ~= "Neck" then
				-- Some experiences turn joints off for that, and others take them away. Without a neck people die.
				if isLoose then
					motors[joint] = joint.Parent
					joint.Parent = nil
				else
					joint.Enabled = false
				end
			end
		end
		character["Left Arm"].CFrame *= CFrame.new(2, -1, 0.5)
		local copy = nil
		world:await(function()
			local parts =
				{ Character = character, Humanoid = character.Humanoid, Root = character.HumanoidRootPart }
			copy = service(world, "Services.Copies").Build(parts)
		end)
		expect(copy.Humanoid.RigType, R6, "the kind of the copy")
		for _, limb in OldBody.LIMBS do
			assert(copy.Character:FindFirstChild(limb[1]), `the copy has no {limb[1]}`)
		end
		for _, joint in copy.Character:GetDescendants() do
			assert(not joint:IsA("Motor6D") or joint.Enabled, `{joint.Name} of the copy holds nothing`)
		end
		if not isLoose then
			same(before, describe(copy.Character), "a copy of somebody who lies there")
		end
		succeed(world, owner, "become bob Star")
		world:run(1)
		for joint, parent in motors do
			joint.Parent = parent
		end
		for _, joint in character:GetDescendants() do
			if joint:IsA("Motor6D") then
				joint.Enabled = true
			end
		end
		succeed(world, owner, "unbecome bob")
		world:run(1)
		settle(character)
		same(before, describe(character), "after unbecome")
		world:assertNoErrors()
	end
end)

---------------------------------------------------------------------------------------------- shapes

test("width and paper stretch all of the body and nothing comes apart", function()
	for name, kind in KINDS do
		local options = table.clone(kind)
		options.Dress = dressByScript
		local world, people = start(options)
		local owner, character = people.owner, people.bob.Character
		local before = describe(character)
		succeed(world, owner, "width bob 2", "Set the width of Bob to 2.")
		world:run(0.2)
		settle(character)
		near(character.Torso.Size, Vector3.new(4, 2, 1), "the torso")
		near(character["Left Arm"].Size, Vector3.new(2, 2, 1), "an arm")
		near(character.Head.Size, Vector3.new(2, 1, 1), "the head")
		local root = character.HumanoidRootPart
		near(root.CFrame:PointToObjectSpace(character["Left Arm"].Position), Vector3.new(-3, 0, 0), "the arm")
		near(
			root.CFrame:PointToObjectSpace(character["Right Leg"].Position),
			Vector3.new(1, -2, 0),
			"the leg"
		)
		near(root.CFrame:PointToObjectSpace(character.Head.Position), Vector3.new(0, 1.5, 0), "the head")
		assertTight(character, `{name}: wide`)
		succeed(world, owner, "paper bob")
		world:run(0.2)
		near(character.Torso.Size, Vector3.new(4, 2, 0.1), "the torso of both")
		succeed(world, owner, "width bob 0.5")
		world:run(0.2)
		near(character.Torso.Size, Vector3.new(1, 2, 0.1), "the torso of a thin one")
		assertTight(character, `{name}: thin`)
		succeed(world, owner, "unwidth bob")
		world:run(0.2)
		near(character.Torso.Size, Vector3.new(2, 2, 0.1), "the torso of only paper")

		-- Together with a size, that comes later and goes first or last.
		succeed(world, owner, "giant bob")
		world:run(0.2)
		near(character.Torso.Size, Vector3.new(6, 6, 0.3), "the torso of a flat giant")
		succeed(world, owner, "width bob 2")
		world:run(0.2)
		near(character.Torso.Size, Vector3.new(12, 6, 0.3), "the torso of a wide flat giant")
		settle(character)
		assertTight(character, `{name}: a giant`)
		succeed(world, owner, "unpaper bob && unsize bob")
		world:run(0.2)
		near(character.Torso.Size, Vector3.new(4, 2, 1), "the torso in the end")
		succeed(world, owner, "unwidth bob")
		world:run(0.2)
		settle(character)
		same(before, describe(character), `{name}: after all of it`)
		refuse(world, owner, "unwidth bob", "There is no")

		succeed(world, owner, "width bob 2 && paper bob")
		people.bob.Character.Humanoid.Health = 0
		world:run(8)
		near(people.bob.Character.Torso.Size, Vector3.new(4, 2, 0.1), "the torso in the next life")
		world:assertNoErrors()
	end
end)

test("a head grows up from the neck and takes along what is on it, also what comes later", function()
	for name, kind in KINDS do
		local options = table.clone(kind)
		options.Dress = dressByScript
		local world, people = start(options)
		local owner, character = people.owner, people.bob.Character
		local before = describe(character)
		local usual = character.Head.Mesh.Scale
		--- Where the drawn head ends below and where hair is, from the middle of the part.
		local function look(what, factor, scale)
			settle(character)
			local head, hair = character.Head, character.Hair.Handle
			near(head.Size, Vector3.new(2, 1, 1) * scale, `{name}: the part of the head with {what}`)
			local half = head.Size.Y / 2
			near(head.Mesh.Offset.Y - half * factor, -half, `{name}: the chin with {what}`)
			near(hair.Size, Vector3.new(1.2, 1, 1.2) * factor * scale, `{name}: hair with {what}`)
			near(
				head.CFrame:PointToObjectSpace(hair.Position).Y,
				((0.6 + 0.125) * factor + (factor - 1) / 2) * scale,
				`{name}: the height of hair with {what}`
			)
			near(
				character.Quiver.Handle.Size,
				Vector3.new(1, 2, 0.6) * scale,
				"the quiver, which isn't on it"
			)
			near(character.KeystoneCrown.Band.Size.Y, 1.3 * factor * scale, `{name}: the crown with {what}`)
		end
		succeed(world, owner, "crown bob && bighead bob")
		world:run(0.2)
		look("bighead", 2.5, 1)
		near(character.Head.Mesh.Scale, usual * 2.5, "the mesh")
		succeed(world, owner, "giant bob")
		world:run(0.2)
		look("both", 2.5, 3)
		succeed(world, owner, "headsize bob 0.5")
		world:run(0.2)
		look("half of it", 0.5, 3)
		succeed(world, owner, `unsize bob && hat bob {HAT}`)
		world:run(0.5)
		look("half of it again", 0.5, 1)
		local hat = character:FindFirstChild("KeystoneHat")
		near(hat.Handle.Size.X * 2, 1.2, "a hat that came later")
		succeed(world, owner, "become bob Star && unbecome bob")
		world:run(1)
		look("their own avatar back", 0.5, 1)
		succeed(world, owner, "unheadsize bob && unhat bob && uncrown bob")
		world:run(0.5)
		settle(character)
		same(before, describe(character), `{name}: after all of it`)
		world:assertNoErrors()
	end
end)

test("a giant and a tiny one stand on the ground and are the same as before afterwards", function()
	for name, kind in KINDS do
		local world, people = start(table.clone(kind))
		local owner, character = people.owner, people.bob.Character
		local before = describe(character)
		for line, scale in
			{ ["giant bob"] = 3, ["tiny bob"] = 0.4, ["size bob 0.3"] = 0.3, ["size bob 5"] = 5 }
		do
			ShowWorld.put(people.bob, 20, 0)
			succeed(world, owner, line)
			world:run(0.2)
			near(character.Torso.Size, Vector3.new(2, 2, 1) * scale, `{line}: the torso`)
			settle(character)
			assertTight(character, `{name}: {line}`)
			local foot = character["Left Leg"].Position.Y - character["Left Leg"].Size.Y / 2
			assert(foot > -0.05, `{line}: the feet are {foot} studs high`)
			succeed(world, owner, "unsize bob")
			world:run(0.2)
			settle(character)
			same(before, describe(character), `{name}: after {line}`)
		end
		world:assertNoErrors()
	end
end)

------------------------------------------------------------------------------------------ zombies and giants

test("the eyes of the undead are in the face, whatever kind of mesh the head has", function()
	local sizes = {}
	for name, kind in KINDS do
		local options = table.clone(kind)
		-- A part that has another color than BodyColors say has to keep it.
		options.Dress = dressByScript
		local world, people = start(options)
		local character = people.bob.Character
		local before = describe(character)
		local Undead = world:require(Harness.find(world.root.proxy, "Server", "Undead"))
		world:await(function()
			Undead.Turn(people.bob, 3)
		end)
		world:run(0.5)
		local eyes = 0
		for _, child in character:GetChildren() do
			if child:IsA("Accessory") and child.AccessoryType == Enum.AccessoryType.Eyelash then
				eyes += 1
				local at = character.Head.CFrame:PointToObjectSpace(child.Handle.Position)
				near(math.abs(at.X), 0.2125, `{name}: how far an eye is from the middle`)
				assert(at.Z < -0.5 and at.Y > 0.1, `{name}: an eye is at {at}`)
				sizes[child.Handle.Size.X] = true
			end
		end
		expect(eyes, 2, `{name}: the number of eyes`)
		world:await(function()
			Undead.Return(people.bob)
		end)
		world:run(0.5)
		same(before, describe(character), `{name}: after being one of them`)
		world:assertNoErrors()
	end
	local count = 0
	for _ in sizes do
		count += 1
	end
	expect(count, 1, "the number of sizes of eyes")
end)

----------------------------------------------------------------------------------------------- the giant of ;boss

--- Everything that it does, with the seconds that it takes.
local CLIPS = {
	drop = 8.2,
	climb = 8.2,
	idle = 3,
	leap = 3.2,
	stomp = 2.4,
	sweep = 2.7,
	slam = 2.8,
	throw = 3,
	charge = 1.4,
	walk = 1.8,
	run = 0.7,
	beam = 4,
	call = 3.1,
	roar = 3.2,
	stagger = 5.5,
	fall = 5,
	leave = 2.7,
}
local SIDES = { "Left", "Right" }
local CORNERS = {}
for _, x in { -0.5, 0.5 } do
	for _, y in { -0.5, 0.5 } do
		for _, z in { -0.5, 0.5 } do
			table.insert(CORNERS, Vector3.new(x, y, z))
		end
	end
end

--- The height of the lowest corner of a block.
local function lowest(place, size)
	local low = math.huge
	for _, corner in CORNERS do
		low = math.min(low, (place * (corner * size)).Y)
	end
	return low
end

--- Bodies as large as giants, by name, and what works out their poses. Change gets the older one before it is read.
local function grow(options, change)
	local world = Harness.new({})
	local Body, Timeline = BossWorld.shared(world, "BossBody"), BossWorld.shared(world, "BossTimeline")
	local function read(model)
		if change and model.Name == "Old" then
			change(model, world)
		end
		local by = Timeline.USUAL / Body.Read(model).Height
		for _, instance in model:GetDescendants() do
			if instance:IsA("JointInstance") then
				instance.C0 = instance.C0.Rotation + instance.C0.Position * by
				instance.C1 = instance.C1.Rotation + instance.C1.Position * by
			elseif instance:IsA("Attachment") then
				instance.CFrame = instance.CFrame.Rotation + instance.CFrame.Position * by
			elseif instance:IsA("BasePart") then
				instance.Size *= by
			end
		end
		return Body.Read(model)
	end
	local old = read(OldBody.build(world, "Old", CFrame.identity, nil, options).proxy)
	local new = read(world:buildCharacter("New", CFrame.identity, nil).proxy)
	--- Where all of a body is so many seconds after it began something, from the ground below it, and the pose of that.
	local function at(skeleton, kind, seconds)
		local act =
			{ Id = 1, Kind = kind, At = 0, Place = Vector3.zero, From = 0, Yaw = 0, Pace = 1, Side = 1 }
		if kind == "leap" then
			act.Spots = { Vector3.zero }
		elseif kind == "charge" then
			act.Step, act.Speed, act.Spots = 1, 48, { Vector3.zero, Vector3.new(0.01, 0, 0) }
		elseif kind == "walk" then
			act.Step, act.Speed, act.Spots = 0.85 * skeleton.Leg, 12, { Vector3.zero, Vector3.new(200, 0, 0) }
		elseif kind == "run" then
			-- What a charge is once it has started.
			act.Kind, seconds = "charge", Timeline.HitAt({ Kind = "charge", Pace = 1 }) + 0.01 + seconds
			act.Step, act.Speed, act.Spots = 1.5 * skeleton.Leg, 50, { Vector3.zero, Vector3.new(200, 0, 0) }
		end
		local pose = Body.Pose()
		Timeline.Pose(act, seconds, seconds, skeleton.Leg, 1, nil, pose)
		return Body.Place(skeleton, pose), pose
	end
	return old, new, at, Body, Timeline
end

--- Fails unless a body with six parts is whole and stands on the ground, whatever it does.
local function assertPoses(old, at, name)
	local trunk = old.Sizes.Torso
	for kind, seconds in CLIPS do
		local before = nil
		for step = 0, seconds * 15 do
			local places, pose = at(old, kind, step / 15)
			local when = `{name}: {kind} after {round(step / 15)} seconds`
			for limb in old.Sizes do
				local place = places[limb].Position
				assert(place == place, `{when}: {limb} is nowhere`)
			end
			for _, side in SIDES do
				local leg = `{side} Leg`
				if not old.Sizes[leg] then
					continue
				end
				local size = old.Sizes[leg]
				local lift = pose[`{side}Lift`] * old.Leg
				-- It can be less high than with a knee, but never deeper than the ground.
				local low = lowest(places[leg], size)
				assert(low - lift < 0.3, `{when}: a foot is {low - lift} studs above where it belongs`)
				assert(low > -0.3, `{when}: a foot is {low} studs above the ground`)
				local hip = places.Torso
					* Vector3.new((if side == "Left" then -1 else 1) * trunk.X / 4, -trunk.Y / 2, 0)
				local inside = places[leg]:PointToObjectSpace(hip)
				local gap = math.max(
					math.abs(inside.X) - size.X / 2,
					math.abs(inside.Y) - size.Y / 2,
					math.abs(inside.Z) - size.Z / 2
				)
				assert(gap < 0.1, `{when}: a gap of {gap} studs between a leg and the hip`)
				for _, corner in CORNERS do
					if corner.Y > 0 then
						local out = places.Torso:PointToObjectSpace(places[leg] * (corner * size))
						local far = math.max(math.abs(out.X) - trunk.X / 2, math.abs(out.Z) - trunk.Z / 2)
						assert(far < 1, `{when}: a leg is {far} studs out of the torso`)
					end
				end
				if before and lift < 0.01 then
					local way = (places[leg].Position - before[leg].Position).Magnitude
					assert(way < 6, `{when}: a leg jumps by {way} studs`)
				end
			end
			if old.Sizes["Left Leg"] and old.Sizes["Right Leg"] then
				local left = places["Left Leg"] * Vector3.new(0, -old.Sizes["Left Leg"].Y / 2, 0)
				local right = places["Right Leg"] * Vector3.new(0, -old.Sizes["Right Leg"].Y / 2, 0)
				assert(
					(right - left).Magnitude > trunk.X * 0.35,
					`{when}: the feet are {(right - left).Magnitude} studs from each other`
				)
			end
			local chin = places.Torso:PointToObjectSpace(
				places.Head * Vector3.new(0, -old.Sizes.Head.Y / 2, 0)
			) - Vector3.new(0, trunk.Y / 2, 0)
			assert(chin.Y < 0.3 and chin.Magnitude < 2.2, `{when}: the head is {chin} studs off the neck`)
			local look = places.Head.Rotation:ToObjectSpace(places.Torso.Rotation)
			local _, turned = look:ToAxisAngle()
			assert(
				math.abs(turned) < math.rad(65),
				`{when}: the neck is turned by {math.deg(turned)} degrees`
			)
			before = places
		end
	end
end

test(
	"a giant of six parts stands and walks on straight legs, and holds what it lifts over its head",
	function()
		local old, _, at = grow({})
		--- How far a leg points to its own side and to the front, from -1 to 1.
		local function way(places, side)
			local down = -places[`{side} Leg`].UpVector
			return down.X * (if side == "Left" then -1 else 1), -down.Z
		end
		for _, moment in { { "idle", 3 }, { "walk", 1.8 }, { "run", 0.7 } } do
			local kind, seconds = table.unpack(moment)
			local before, most, least = nil, -1, 1
			for step = 0, seconds * 60 do
				local places = at(old, kind, step / 60)
				local when = `{kind} after {round(step / 60)} seconds`
				for _, side in SIDES do
					local aside, ahead = way(places, side)
					assert(math.abs(aside) < 0.27, `{when}: a leg points {aside} to its side`)
					most, least = math.max(most, ahead), math.min(least, ahead)
					if before then
						local leg = places[`{side} Leg`].UpVector
						local turned = math.deg(leg:Angle(before[`{side} Leg`].UpVector))
						assert(
							turned < (if kind == "run" then 9 else 4),
							`{when}: a leg jumps by {turned} degrees`
						)
					end
				end
				before = places
			end
			if kind ~= "idle" then
				assert(most > 0.3 and least < -0.3, `{kind}: its legs go from {least} to {most}`)
			end
		end
		for _, moment in { { "slam", 1 }, { "throw", 1.6 }, { "leap", 1.5 } } do
			local places = at(old, moment[1], moment[2])
			for _, side in SIDES do
				local fist = places[`{side} Arm`] * Vector3.new(0, -old.Sizes["Left Arm"].Y / 2, 0)
				local up = fist.Y - places.Head.Position.Y
				assert(up > 0, `{moment[1]}: a raised fist is {up} studs over the middle of the head`)
				local behind = places.Torso:PointToObjectSpace(fist).Z
				assert(behind < 0.8, `{moment[1]}: a raised fist is {behind} studs behind it`)
			end
		end
		local places = at(old, "stomp", 1.05)
		local aside, ahead = way(places, "Right")
		assert(ahead > 0.8 and aside < 0.4, `it lifts a leg {ahead} ahead and {aside} to its side`)
	end
)

for name, kind in KINDS do
	test(`a giant of six parts stays whole and on the ground whatever it does, with {name}`, function()
		local old, _, at = grow(kind)
		assert(old.Old, "it isn't one of six parts")
		assertPoses(old, at, name)
	end)
end

test("a giant without an arm or a leg fights on, and without a torso there is none", function()
	for _, limb in { "Left Arm", "Right Leg" } do
		local old, _, at, _, Timeline = grow({}, function(model)
			model[limb]:Destroy()
		end)
		expect(old.Sizes[limb], nil, `the size of a missing {limb}`)
		assertPoses(old, at, `without a {limb}`)
		local places = at(old, "idle", 1)
		for index = 1, #Timeline.OLD_WEAK do
			local weak = Timeline.Weak(index, old, places)
			assert(weak == weak and weak.Y > 1, `weak spot {index} is at {weak}`)
		end
	end
	local world = Harness.new({})
	local Body = BossWorld.shared(world, "BossBody")
	local model = OldBody.build(world, "Old", CFrame.identity, nil, {}).proxy
	model.Torso:Destroy()
	expect(Body.Read(model), nil, "what is read without a torso")
end)

test("both kinds of giants are as tall, and hit the same places at the same time", function()
	local old, new, at = grow({})
	near(old.Height, new.Height, "the height")
	--- The end of an arm or a leg.
	local function tip(skeleton, places, side, limb)
		local name = if skeleton.Old
			then `{side} {limb}`
			else `{side}{if limb == "Arm" then "Hand" else "Foot"}`
		return places[name] * Vector3.new(0, -skeleton.Sizes[name].Y / 2, 0)
	end
	-- When a blow lands, and how far ahead and up the end of the limb may be from that of the other kind.
	for _, blow in
		{
			{ "slam", 1.35, "Left", "Arm", 6 },
			{ "slam", 1.35, "Right", "Arm", 6 },
			{ "leap", 2.1, "Left", "Arm", 6 },
			{ "leap", 2.1, "Right", "Arm", 6 },
			{ "stomp", 1.3, "Right", "Leg", 6 },
		}
	do
		local kind, seconds, side, limb, most = table.unpack(blow)
		local first = tip(old, at(old, kind, seconds), side, limb)
		local second = tip(new, at(new, kind, seconds), side, limb)
		local away = (first - second).Magnitude
		assert(
			away < most,
			`{kind}: the {side} {limb} ends {away} studs from where it does with fifteen parts`
		)
		if limb == "Arm" then
			assert(first.Y < 3.5, `{kind}: a fist is {first.Y} studs above the ground`)
			assert(first.Z < -6, `{kind}: a fist is only {-first.Z} studs ahead`)
		end
	end
	-- It can be hit as well: as wide and as high, so shots from all around find it as often.
	local function count(skeleton, Body, kind, seconds)
		local places = at(skeleton, kind, seconds)
		local hits = 0
		for turn = 0, 315, 45 do
			local from = CFrame.Angles(0, math.rad(turn), 0) * Vector3.new(0, 5, 60)
			for x = -15, 15, 3 do
				for y = 2, 32, 3 do
					local to = CFrame.Angles(0, math.rad(turn), 0) * Vector3.new(x, y, 0)
					local part = Body.Cast(skeleton, places, CFrame.identity, from, (to - from).Unit, 0)
					hits += if part then 1 else 0
				end
			end
		end
		return hits
	end
	local _, _, _, Body = grow({})
	for _, moment in { { "idle", 0 }, { "roar", 1.5 }, { "sweep", 1.42 }, { "stagger", 2 }, { "beam", 3 } } do
		local kind, seconds = table.unpack(moment)
		local first, second = count(old, Body, kind, seconds), count(new, Body, kind, seconds)
		local share = first / second
		assert(share > 0.85 and share < 1.4, `{kind}: {first} shots hit it, and {second} the other kind`)
	end
end)

test("the weak spots of a giant of six parts lie on it, and people around it can hit them", function()
	local old, _, at, Body, Timeline = grow({})
	expect(#Timeline.OLD_WEAK, #Timeline.WEAK, "the number of weak spots")
	for index, weak in Timeline.OLD_WEAK do
		local seen, all = 0, 0
		for _, moment in { { "idle", 0 }, { "roar", 1.5 }, { "beam", 3 }, { "slam", 0.6 }, { "sweep", 0.6 } } do
			local places = at(old, moment[1], moment[2])
			local spot = Timeline.Weak(index, old, places)
			all += 1
			for turn = 0, 330, 30 do
				local from = CFrame.Angles(0, math.rad(turn), 0) * Vector3.new(0, 4.5, 45)
				local way = (spot - from).Unit
				local part, away = Body.Cast(old, places, CFrame.identity, from, way, 0.2)
				if part == weak.Part and (from + way * away - spot).Magnitude < Timeline.WEAK_REACH then
					seen += 1
					break
				end
			end
		end
		expect(seen, all, `how often somebody can hit weak spot {index}`)
	end
end)

--- Where the parts of a character are on a device by its joints, which don't move anything in the harness.
local function framesOf(model, root)
	local frames = { [root.Name] = root.CFrame }
	for _ = 1, 3 do
		for _, joint in model:GetDescendants() do
			if joint:IsA("Motor6D") or joint:IsA("AnimationConstraint") then
				local first, second, start, stop = joint.Part0, joint.Part1, nil, nil
				if joint:IsA("Motor6D") then
					start, stop = joint.C0, joint.C1
				else
					first, second = joint.Attachment0.Parent, joint.Attachment1.Parent
					start, stop = joint.Attachment0.CFrame, joint.Attachment1.CFrame
				end
				if frames[first.Name] then
					frames[second.Name] = frames[first.Name] * start * joint.Transform * stop:Inverse()
				end
			end
		end
	end
	return frames
end

for name, kind in
	{ ["the usual joints"] = {}, ["all that is newer"] = { HasConstraints = true, HasFileHead = true } }
do
	test(`a whole fight has nothing with more than six parts in it, with {name}`, function()
		local options = table.clone(kind)
		options.Dress = dressByScript
		local world, people = start(options)
		local clients = { world:bootClient(people.owner) }
		world:run(1)
		local fight, order = BossWorld.arrive(world, people)
		assertOld(world, clients, "it has arrived")
		for index, player in { people.owner, people.admin, people.other, people.mod, people.bob } do
			ShowWorld.put(player, index * 12 - 30, 120)
		end
		assert(fight.Body.Skeleton.Old, "the giant has more than six parts")
		local rocks = 0
		for _, act in
			{
				{ "stomp" },
				{ "sweep" },
				{ "slam" },
				{ "leap", { Spots = { Vector3.new(0, 0, -30) } } },
				{ "throw", { Spots = { Vector3.new(0, 0, 20) } } },
				{ "beam" },
				{ "call" },
				{ "stagger" },
				{ "roar" },
			}
		do
			order(act[1], act[2])
			assert(
				BossWorld.waitFor(world, 9, function()
					return fight.Act.Kind == act[1]
				end),
				`it never does {act[1]}`
			)
			for _ = 1, 4 do
				world:run(0.35)
				assertOld(world, clients, act[1])
				clients[1]:run(function()
					local model = world.game.Workspace.KeystoneBoss:FindFirstChildOfClass("Model")
					local frames = framesOf(model, model.PrimaryPart)
					local half = fight.Body.Skeleton.Sizes.Head / 2
					for _, rock in world.game.Workspace.KeystoneBoss:GetChildren() do
						if rock.Name == "Rock" and rock.Transparency < 1 then
							local place = frames.Head:PointToObjectSpace(rock.Position)
							local out = math.max(
								math.abs(place.X) - half.X,
								math.abs(place.Y) - half.Y,
								math.abs(place.Z) - half.Z
							)
							assert(out > 1, `a rock that it holds is {out} studs out of its head`)
							rocks += 1
						end
					end
					for _, limb in { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" } do
						local place = (fight.Body.Stand * fight.Body.Places[limb]).Position
						local away = (frames[limb].Position - place).Magnitude
						assert(
							away < 2.5,
							`{limb} is {away} studs from where the server has it during {act[1]}`
						)
					end
				end)
			end
		end
		assert(rocks > 0, "it never held a rock")
		BossWorld.server(world, "Boss").Finish(true)
		for _ = 1, 16 do
			world:run(0.5)
			assertOld(world, clients, "it falls")
		end
		expect(BossWorld.fight(world), nil, "the fight")
		local gone = BossWorld.waitFor(world, 12, function()
			return not world.game.Workspace:FindFirstChild("KeystoneBoss")
		end)
		assert(gone, "a device still draws it")
		world:assertNoErrors()
	end)
end

test(
	"the giant is who they are now, also in what only a script has put on them, and the experience can change it",
	function()
		local world, people = start({ Dress = dressByScript })
		local Copies = service(world, "Services.Copies")
		local told = {}
		Copies.OnBuilt(function(player, body)
			table.insert(told, player)
			ShowWorld.create(world, "Folder", { Name = "Mark", Parent = body })
		end)
		local asked = 0
		local build = Copies.BuildFrom
		Copies.BuildFrom = function(...)
			asked += 1
			return build(...)
		end
		local fight = BossWorld.begin(world, people)
		expect(asked, 0, "how often Roblox was asked for an avatar")
		expect(told[1], people.bob, "whose copy the experience was told of")
		local look = world.game.ReplicatedStorage:FindFirstChild(fight.Body.Look, true)
		assert(look, "there is no look")
		assert(look:FindFirstChild("Quiver"), "it lacks what the experience has put on Bob")
		assert(look:FindFirstChildOfClass("CharacterMesh"), "it lacks the package of Bob")
		assert(look:FindFirstChild("Mark"), "it lacks what the experience has added")
		near(BossWorld.shared(world, "BossBody").Read(look).Height, fight.Params.Size * 30, "its height")
		expect(#look:GetDescendants(), fight.Body.Count, "how many instances devices wait for")
		succeed(world, people.owner, "stopboss")
		world:run(3)
		world:assertNoErrors()
	end
)

test("a size that somebody has already makes no difference to their giant", function()
	local world, people = start()
	succeed(world, people.owner, "size bob 2.5")
	world:run(1)
	local fight = BossWorld.begin(world, people)
	near(fight.Body.Skeleton.Height, fight.Body.Size * 30, "its height")
	world:assertNoErrors()
end)

test("somebody whom a script has made invisible is a giant that everybody sees", function()
	local world, people = start()
	for _, part in people.bob.Character:GetDescendants() do
		if part:IsA("BasePart") or part:IsA("Decal") then
			part.Transparency = 1
		end
	end
	local fight = BossWorld.begin(world, people)
	assert(fight.Body.Skeleton.Old, "it has more than six parts")
	local look = world.game.ReplicatedStorage:FindFirstChild(fight.Body.Look, true)
	for _, limb in { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" } do
		expect(look[limb].Transparency, 0, `how transparent its {limb} is`)
	end
	world:assertNoErrors()
end)

test("a giant of somebody who isn't here has six parts as well", function()
	local world, people = start()
	local fight = BossWorld.begin(world, people, "boss Star")
	assert(fight.Body.Skeleton.Old, "it has more than six parts")
	local look = world.game.ReplicatedStorage:FindFirstChild(fight.Body.Look, true)
	expect(look:FindFirstChildOfClass("Humanoid").RigType, R6, "its kind")
	world:assertNoErrors()
end)

for name, kind in { ["the usual joints"] = {}, ["newer joints"] = { HasConstraints = true } } do
	test(`whoever is down kneels on the ground and stands as before afterwards, with {name}`, function()
		local world, people = start(kind)
		local client = world:bootClient(people.owner)
		world:run(1)
		local fight = BossWorld.arrive(world, people)
		for index, player in { people.owner, people.admin, people.other, people.mod } do
			ShowWorld.put(player, index * 25 - 60, 100)
		end
		ShowWorld.put(people.bob, 0, 60)
		world:run(0.5)
		local bob = BossWorld.fighter(fight, people.bob)
		bob.SafeUntil = 0
		BossWorld.server(world, "Boss.Fighters").Hit(bob, 500, nil, BossWorld.now(world))
		world:run(1.2)
		expect(bob.State, "down", "his state")
		local character = people.bob.Character
		client:run(function()
			local frames = framesOf(character, character.HumanoidRootPart)
			assert(frames.Torso.Position.Y < 2.3, `his torso is {frames.Torso.Position.Y} studs up`)
			for _, side in SIDES do
				local low = lowest(frames[`{side} Leg`], character[`{side} Leg`].Size)
				assert(math.abs(low) < 0.12, `his {side} Leg is {low} studs above the ground`)
			end
		end)
		succeed(world, people.owner, "stopboss")
		world:run(2)
		client:run(function()
			local frames = framesOf(character, character.HumanoidRootPart)
			for _, side in SIDES do
				local up = frames[`{side} Leg`].Position - frames.HumanoidRootPart.Position
				near(
					up,
					Vector3.new(if side == "Left" then -0.5 else 0.5, -2, 0),
					`where his {side} Leg is afterwards`
				)
			end
		end)
		world:assertNoErrors()
	end)
end

Harness.finish()
