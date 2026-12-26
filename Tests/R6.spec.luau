--[[
	Experiences where people have the older kind of body, with six parts: nothing that Keystone makes has another one, and whoever is
	changed is a proper character of that kind meanwhile and the same as before afterwards. See Server/Services/Bodies. That all other
	commands leave nothing behind on them is in Clean.spec, and how they are drawn from afar in Figures.spec.
]]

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

--- What isn't of the older kind in a tree, or nil. The giant of ;boss has fifteen parts on purpose, the small ones that it calls don't.
local function findNewer(root)
	for _, instance in root:GetDescendants() do
		local isNewer = instance:IsA("BasePart") and NEWER[instance.Name]
			or instance:IsA("Humanoid") and instance.RigType == R15
		if
			isNewer
			and not instance:FindFirstAncestor("KeystoneGiant")
			and not instance:FindFirstAncestor("KeystoneBoss")
		then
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
	SpecialMesh = { "Scale", "MeshId", "TextureId", "MeshType", "VertexColor" },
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
		world:assertNoErrors()
	end
)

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
		local world, people = start(table.clone(kind))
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

test(
	"the giant of a fight has the avatar that Roblox knows, since what it says about older bodies is blank",
	function()
		local world, people = start({ Dress = dressByScript })
		local asked = {}
		local description = nil
		local Copies = service(world, "Services.Copies")
		local build = Copies.BuildFrom
		Copies.BuildFrom = function(describeIt, rigType, ...)
			return build(function()
				description = describeIt()
				table.insert(asked, rigType)
				return description
			end, rigType, ...)
		end
		succeed(world, people.owner, "boss bob")
		world:run(3)
		expect(asked[1], R15, "the kind of the giant")
		expect(description.Shirt, 301, "the shirt of the giant")
		succeed(world, people.owner, "stopboss")
		world:run(3)
		world:assertNoErrors()
	end
)

Harness.finish()
