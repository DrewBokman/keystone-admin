--[[
	Fun commands about how characters look, run through the real server. The harness draws and
	simulates nothing, so these check what the engine is told and that all of it is taken back.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")

local Color3, Enum = Datatypes.Color3, Datatypes.Enum
local test = Harness.test

local HAT, SHIRT, PLACE = 1001, 1002, 1003

--- What a command starts, as an attribute and a line to start and to end it.
local LASTING = {
	{ "Rainbow", "rainbow bob", "unrainbow bob" },
	{ "Color", "color bob red", "uncolor bob" },
	{ "Material", "material bob ghost", "unmaterial bob" },
	{ "Trail", "trail bob red", "untrail bob" },
	{ "HeadSize", "headsize bob 2", "unheadsize bob" },
	{ "HeadSize", "bighead bob", "unbighead bob" },
	{ "Width", "width bob 2", "unwidth bob" },
	{ "Paper", "paper bob", "unpaper bob" },
	{ "Size", "giant bob", "ungiant bob" },
	{ "Size", "tiny bob", "untiny bob" },
	{ "Hearts", "hearts bob", "unhearts bob" },
	{ "Bubbles", "bubbles bob", "unbubbles bob" },
	{ "Halo", "halo bob", "unhalo bob" },
	{ "Crown", "crown bob", "uncrown bob" },
	{ "Cape", "cape bob blue", "uncape bob" },
	{ "Balloon", "balloon bob", "unballoon bob" },
	{ "NoFace", "noface bob", "face bob" },
	{ "Title", "title bob King of the hill", "untitle bob" },
	{ "Hat", `hat bob {HAT}`, "unhat bob" },
}

local function start(options)
	options = options or {}
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
	end
	options.products = {
		[HAT] = { Name = "Red Fedora", AssetTypeId = Enum.AssetType.Hat.Value },
		[SHIRT] = { Name = "Plain Shirt", AssetTypeId = Enum.AssetType.Shirt.Value },
		[PLACE] = { Name = "Some Place", AssetTypeId = Enum.AssetType.Place.Value },
	}
	local world = Harness.new(options)
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	local bob = world:addPlayer({ Name = "Bob", UserId = 30 })
	local ann = world:addPlayer({ Name = "Ann", UserId = 31 })
	world:run(0.5)
	return world, owner, bob, ann
end

local function run(world, player, text: string)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

local function succeed(world, player, text: string, expected: string?)
	local ok, message = run(world, player, text)
	assert(ok, `"{text}" failed: {message}`)
	if expected then
		assert(message == expected, `"{text}" answered "{message}", not "{expected}"`)
	end
end

local function refuse(world, player, text: string, fragment: string)
	local ok, message = run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(string.find(message, fragment, 1, true), `"{text}" was refused with "{message}"`)
end

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function near(actual: number, expected: number, what: string)
	assert(math.abs(actual - expected) < 1e-3, `{what} is {actual}, not {expected}`)
end

local function respawn(world, player)
	world:await(function()
		player:LoadCharacterAsync()
	end)
	world:run(0.5)
end

local function humanoidOf(player)
	return player.Character:FindFirstChildOfClass("Humanoid")
end

--- Whether anyone was told something that contains a text.
local function wasTold(world, player: string, fragment: string): boolean
	for _, entry in world.traffic do
		local payload = entry.arguments[2]
		if entry.player == player and entry.arguments[1] == "toast" then
			if string.find(payload.Text, fragment, 1, true) then
				return true
			end
		end
	end
	return false
end

local WATCHED = {
	BasePart = { "Color", "Material", "MaterialVariant", "Reflectance", "Transparency", "Size" },
	MeshPart = { "TextureID" },
	Decal = { "Texture", "Transparency" },
	Shirt = { "ShirtTemplate" },
	Pants = { "PantsTemplate" },
	NumberValue = { "Value" },
	BodyColors = { "HeadColor3", "TorsoColor3", "LeftArmColor3", "RightLegColor3" },
	Humanoid = { "HipHeight", "DisplayDistanceType" },
}

--- Everything about a character that these commands may change, as text.
local function describe(player): string
	local lines = {}
	for _, instance in player.Character:GetDescendants() do
		local line = { instance:GetFullName(), instance.ClassName }
		for class, properties in WATCHED do
			if instance:IsA(class) then
				table.sort(properties)
				for _, property in properties do
					local value = instance[property]
					-- Growing and shrinking leaves the last digits different.
					if Harness.typeof(value) == "Vector3" then
						value = string.format("%.3f %.3f %.3f", value.X, value.Y, value.Z)
					elseif type(value) == "number" then
						value = string.format("%.3f", value)
					end
					table.insert(line, `{property}={tostring(value)}`)
				end
			end
		end
		table.sort(line)
		table.insert(lines, table.concat(line, " "))
	end
	table.sort(lines)
	return table.concat(lines, "\n")
end

--- Gives a character clothes, textures and a surface, as avatars have them.
local function dressUp(world, player)
	local env = world:env()
	local character = player.Character
	character.Shirt.ShirtTemplate = "rbxassetid://11"
	character.Pants.PantsTemplate = "rbxassetid://12"
	character.UpperTorso.TextureID = "rbxassetid://13"
	character.UpperTorso.Color = Color3.fromRGB(10, 20, 30)
	local surface = env.Instance.new("SurfaceAppearance")
	surface.Parent = character.UpperTorso
	return surface
end

local function same(before: string, after: string, what: string)
	if before == after then
		return
	end
	local old = {}
	for line in string.gmatch(before, "[^\n]+") do
		old[line] = true
	end
	for line in string.gmatch(after, "[^\n]+") do
		assert(old[line], `{what} left this behind: {line}`)
	end
	error(`{what} lost something`)
end

test("every lasting effect starts, can be repeated, and leaves no trace", function()
	local world, owner, bob = start()
	dressUp(world, bob)
	local before = describe(bob)
	for _, entry in LASTING do
		local name, on, off = entry[1], entry[2], entry[3]
		succeed(world, owner, on)
		if name == "Title" then
			world:run(61) -- One text a minute
		end
		succeed(world, owner, on)
		world:run(0.3)
		expect(bob:GetAttribute(`Keystone_{name}`), true, `the attribute after "{on}"`)
		assert(describe(bob) ~= before, `"{on}" changed nothing`)
		succeed(world, owner, off)
		world:run(0.3)
		expect(bob:GetAttribute(`Keystone_{name}`), nil, `the attribute after "{off}"`)
		same(before, describe(bob), `"{on}" and "{off}"`)
		refuse(world, owner, off, "There is no")
	end
	world:assertNoErrors()
end)

test("effects come back after a respawn and end with the player", function()
	local world, owner, bob, ann = start()
	for _, entry in LASTING do
		succeed(world, owner, entry[2])
		local without = describe(ann):gsub("Ann", "Bob")
		respawn(world, bob)
		assert(describe(bob) ~= without, `"{entry[2]}" did not survive a respawn`)
		succeed(world, owner, entry[3])
		same(without, describe(bob), `"{entry[3]}" after a respawn`)
	end
	world:run(61)
	for _, entry in LASTING do
		succeed(world, owner, entry[2])
	end
	local parts = #world.game.Workspace:GetDescendants()
	world:removePlayer(bob)
	world:run(1)
	assert(#world.game.Workspace:GetDescendants() < parts)
	for _, instance in world.game.Workspace:GetDescendants() do
		assert(not string.find(instance.Name, "^Keystone"), `{instance:GetFullName()} was left behind`)
	end
	world:assertNoErrors()
end)

test("all effects at once go away in any order", function()
	local orders = {
		function(list)
			return list
		end,
		function(list)
			local reversed = {}
			for index = #list, 1, -1 do
				table.insert(reversed, list[index])
			end
			return reversed
		end,
	}
	for _, order in orders do
		local world, owner, bob = start()
		dressUp(world, bob)
		local before = describe(bob)
		for _, entry in LASTING do
			succeed(world, owner, entry[2])
		end
		for _, entry in order(LASTING) do
			run(world, owner, entry[3])
		end
		world:run(0.3)
		same(before, describe(bob), "ending everything")
		world:assertNoErrors()
	end
end)

test("the latest colour wins, and the one before it shows again", function()
	local world, owner, bob = start()
	local surface = dressUp(world, bob)
	local torso = bob.Character.UpperTorso
	local original = torso.Color
	succeed(world, owner, "color bob #ff0000", "Coloured Bob.")
	expect(torso.Color, Color3.fromRGB(255, 0, 0), "the colour")
	expect(bob.Character.Hair.Handle.Color, Color3.fromRGB(255, 0, 0), "the colour of the hair")
	expect(torso.TextureID, "", "the texture")
	expect(bob.Character.Shirt.ShirtTemplate, "", "the shirt")
	expect(surface.Parent, nil, "the parent of the surface")
	succeed(world, owner, "material bob gold", "Gave Bob a new material.")
	expect(torso.Material, Enum.Material.Metal, "the material")
	succeed(world, owner, "uncolor bob")
	expect(torso.Material, Enum.Material.Metal, "the material without the colour")
	expect(torso.TextureID, "", "the texture with only a material")
	expect(surface.Parent, nil, "the parent of the surface with only a material")
	succeed(world, owner, "color bob #00ff00 && unmaterial bob")
	expect(torso.Color, Color3.fromRGB(0, 255, 0), "the colour after the material")
	expect(torso.Material, Enum.Material.Plastic, "the material afterwards")
	succeed(world, owner, "uncolor bob")
	expect(torso.Color, original, "the colour afterwards")
	expect(surface.Parent, torso, "the parent of the surface afterwards")
	expect(bob.Character.HumanoidRootPart.Transparency, 1, "the transparency of the root")
	world:assertNoErrors()
end)

test("what a script of the experience sets meanwhile stays", function()
	local world, owner, bob = start()
	local torso, scale = bob.Character.UpperTorso, humanoidOf(bob).HeadScale
	succeed(world, owner, "color bob red && material bob wood && headsize bob 2")
	expect(scale.Value, 2, "the head scale")
	torso.Color = Color3.fromRGB(1, 2, 3)
	scale.Value = 1.5
	succeed(world, owner, "unmaterial bob")
	succeed(world, owner, "uncolor bob && unheadsize bob")
	expect(torso.Color, Color3.fromRGB(1, 2, 3), "the colour")
	expect(torso.Material, Enum.Material.Plastic, "the material")
	expect(scale.Value, 1.5, "the head scale afterwards")
	world:assertNoErrors()
end)

test("ghosts and invisible players keep their transparency in any order", function()
	local orders = {
		"material bob ghost && invisible bob && unmaterial bob && visible bob",
		"material bob ghost && invisible bob && visible bob && unmaterial bob",
		"invisible bob && material bob ghost && visible bob && unmaterial bob",
		"invisible bob && material bob ghost && unmaterial bob && visible bob",
		"material bob ghost && invisible bob && material bob glass && visible bob && unmaterial bob",
	}
	for _, line in orders do
		local world, owner, bob = start()
		local before = describe(bob)
		for text in string.gmatch(line, "([^&]+)") do
			succeed(world, owner, string.match(text, "^%s*(.-)%s*$"))
			world:run(0.1)
			local isHidden = bob:GetAttribute("Keystone_Invisible")
			if isHidden then
				expect(bob.Character.Head.Transparency, 1, `the head after "{text}"`)
			elseif bob:GetAttribute("Keystone_Material") then
				assert(bob.Character.Head.Transparency > 0.4, `the head is solid after "{text}"`)
			end
		end
		same(before, describe(bob), line)
		world:assertNoErrors()
	end
end)

test("nothing gives an invisible player away", function()
	local world, owner, bob = start()
	succeed(world, owner, "rainbow bob && invisible bob")
	succeed(world, owner, "hearts bob && bubbles bob && halo bob && crown bob && cape bob && balloon bob")
	succeed(world, owner, `trail bob && title bob Hello && hat bob {HAT}`)
	world:run(0.3)
	for _, instance in bob.Character:GetDescendants() do
		if instance:IsA("BasePart") then
			expect(instance.Transparency, 1, `the transparency of {instance:GetFullName()}`)
		elseif
			instance:IsA("Highlight")
			or instance:IsA("LayerCollector")
			or instance:IsA("Beam")
			or instance:IsA("Trail")
		then
			expect(instance.Enabled, false, `whether {instance:GetFullName()} is on`)
		end
	end
	for _, text in { "clone bob", "confetti bob", "fireworks bob" } do
		refuse(world, owner, text, "Bob is invisible")
	end
	succeed(world, owner, "confetti bob,ann", "Threw confetti over Ann.")
	succeed(world, owner, "visible bob")
	world:run(0.3)
	expect(bob.Character.KeystoneRainbow.Enabled, true, "whether the rainbow is on")
	expect(bob.Character.KeystoneCrown.Band.Transparency, 0, "the transparency of the crown")
	world:assertNoErrors()
end)

test("effects are put on again when the avatar changes", function()
	local world, owner, bob = start()
	succeed(world, owner, `color bob red && crown bob && headsize bob 2 && hat bob {HAT}`)
	local crown, hat = bob.Character.KeystoneCrown, bob.Character.KeystoneHat
	-- What the engine does to a new avatar.
	humanoidOf(bob).HeadScale.Value = 0.9
	succeed(world, owner, "become bob Ann")
	world:run(0.5)
	assert(
		crown.Parent == nil and bob.Character:FindFirstChild("KeystoneCrown"),
		"there should be a new crown"
	)
	assert(hat.Parent == nil and bob.Character:FindFirstChild("KeystoneHat"), "there should be a new hat")
	near(humanoidOf(bob).HeadScale.Value, 1.8, "the head scale")
	expect(bob.Character.Head.Color, Color3.fromRGB(226, 72, 72), "the colour")
	succeed(world, owner, "clearfx bob")
	near(humanoidOf(bob).HeadScale.Value, 0.9, "the head scale afterwards")
	expect(bob:GetAttribute("Keystone_Become"), true, "the borrowed avatar")
	world:assertNoErrors()
end)

test("a rainbow changes slowly, in small steps and never through walls", function()
	local world, owner, bob = start()
	succeed(world, owner, "rainbow all")
	local highlight = bob.Character.KeystoneRainbow
	expect(highlight.DepthMode, Enum.HighlightDepthMode.Occluded, "the depth mode")
	local changes, biggest = 0, 0
	local last = highlight.FillColor
	highlight:GetPropertyChangedSignal("FillColor"):Connect(function()
		local color = highlight.FillColor
		local step =
			math.max(math.abs(color.R - last.R), math.abs(color.G - last.G), math.abs(color.B - last.B))
		biggest = math.max(biggest, step)
		changes += 1
		last = color
	end)
	world:run(8)
	assert(changes > 40 and changes <= 81, `it changed {changes} times in 8 seconds`)
	assert(biggest < 0.15, `one step was {biggest}`)
	succeed(world, owner, "unrainbow all")
	changes = 0
	world:run(1)
	expect(changes, 0, "the number of changes afterwards")
	world:assertNoErrors()
end)

test("many rainbows send no more than a few", function()
	local world, owner = start()
	for index = 1, 37 do
		world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	world:run(0.5)
	succeed(world, owner, "rainbow all")
	local changes = 0
	for _, instance in world.game.Workspace:GetDescendants() do
		if instance.Name == "KeystoneRainbow" then
			instance:GetPropertyChangedSignal("FillColor"):Connect(function()
				changes += 1
			end)
		end
	end
	world:run(8)
	assert(changes > 0 and changes <= 110 * 8, `{changes} changes in 8 seconds`)
	succeed(world, owner, "unrainbow all")
	world:assertNoErrors()
end)

test("crowns, halos and capes fit after a change of the body", function()
	local world, owner, bob = start()
	succeed(world, owner, "crown bob && halo bob && cape bob")
	local character = bob.Character
	local head, torso = character.Head, character.UpperTorso
	-- As the engine does some time after a scale of the body has changed.
	head.Size *= 2
	torso.Size *= Datatypes.Vector3.new(2, 1, 1)
	world:run(0.2)
	near(character.KeystoneCape.Cape.Size.X, torso.Size.X * 0.95, "the width of the cape")
	local band = character.KeystoneCrown.Band
	near(band.Position.Y - head.Position.Y, head.Size.Y / 2 + 0.1, "the height of the crown")
	local top = -math.huge
	for _, child in head:GetChildren() do
		if child.Name == "KeystoneAttachment" then
			top = math.max(top, child.Position.Y)
		end
	end
	near(top, head.Size.Y / 2 + 0.6, "the height of the halo")
	local crowns = 0
	for _, child in character:GetChildren() do
		crowns += if child.Name == "KeystoneCrown" then 1 else 0
	end
	expect(crowns, 1, "the number of crowns")
	succeed(world, owner, "uncrown bob && unhalo bob && uncape bob")
	head.Size /= 2
	world:run(0.2)
	assert(not character:FindFirstChild("KeystoneCrown"), "the crown came back")
	world:assertNoErrors()
end)

test("a crown rests on hair and hats, and on nothing else", function()
	local world, owner, bob = start()
	local head = bob.Character.Head
	local top = head.Size.Y / 2
	bob.Character.Hair:Destroy()
	--- Wears a box whose middle is that far above the head's.
	local function wear(name: string, size, height: number, attachment: string?)
		local accessory = world:env().Instance.new("Accessory")
		accessory.Name = name
		local handle = world:env().Instance.new("Part")
		handle.Name = "Handle"
		handle.Size = size
		handle.CFrame = head.CFrame * Datatypes.CFrame.new(0, height, 0)
		handle.Parent = accessory
		if attachment then
			local point = world:env().Instance.new("Attachment")
			point.Name = attachment
			point.Parent = handle
		end
		accessory.Parent = bob.Character
		world:run(0.2)
		return accessory
	end
	local function getHeight(): number
		return bob.Character.KeystoneCrown.Band.Position.Y - head.Position.Y
	end
	succeed(world, owner, "crown bob")
	local bare = getHeight()
	local wide = Datatypes.Vector3.new(1.6, 1, 1.6)

	local hair = wear("Hair", wide, top)
	near(getHeight() - bare, 0.4, "how much hair lifts the crown")
	hair.Handle.Size *= Datatypes.Vector3.new(1, 1.4, 1)
	world:run(0.2)
	near(getHeight() - bare, 0.6, "how much larger hair lifts it")
	hair:Destroy()
	world:run(0.2)
	near(getHeight(), bare, "the height without hair")

	wear("Halo", Datatypes.Vector3.new(1.6, 0.2, 1.6), top + 0.8)
	wear("Wings", Datatypes.Vector3.new(6, 5, 0.5), 0, "BodyBackAttachment")
	wear("Antenna", Datatypes.Vector3.new(0.3, 2, 0.3), top + 1)
	near(getHeight(), bare, "the height with a halo, wings and an antenna")
	succeed(world, owner, "uncrown bob")
	wear("Hair", wide, top)
	assert(not bob.Character:FindFirstChild("KeystoneCrown"), "the crown came back")
	world:assertNoErrors()
end)

test("a head with a mesh gets its own size back, also as a giant", function()
	local world, owner, bob = start()
	humanoidOf(bob).HeadScale:Destroy()
	local mesh = world:env().Instance.new("SpecialMesh")
	mesh.Scale = Datatypes.Vector3.new(1.25, 1.25, 1.25)
	mesh.Parent = bob.Character.Head
	-- The engine scales meshes together with the character.
	local function resize(line: string, factor: number)
		succeed(world, owner, line)
		mesh.Scale *= factor
		world:run(0.2)
	end
	succeed(world, owner, "crown bob && headsize bob 2")
	world:run(0.2)
	local head = bob.Character.Head
	near(
		bob.Character.KeystoneCrown.Band.Position.Y - head.Position.Y,
		head.Size.Y + 0.1,
		"the height of the crown"
	)
	resize("giant bob", 3)
	near(mesh.Scale.Y, 7.5, "a giant's big head")
	succeed(world, owner, "unheadsize bob")
	near(mesh.Scale.Y, 3.75, "a giant's head")
	succeed(world, owner, "headsize bob 2")
	resize("unsize bob", 1 / 3)
	near(mesh.Scale.Y, 2.5, "the big head")
	succeed(world, owner, "unheadsize bob")
	near(mesh.Scale.Y, 1.25, "the head")
	world:assertNoErrors()
end)

test("body scales, and avatars that have none", function()
	local world, owner, bob, ann = start()
	local humanoid = humanoidOf(bob)
	succeed(world, owner, "width bob 2 && paper bob", "Made Bob flat.")
	expect(humanoid.BodyWidthScale.Value, 2, "the width")
	near(humanoid.BodyDepthScale.Value, 0.1, "the depth")
	succeed(world, owner, "bighead bob", "Gave Bob a big head.")
	expect(humanoid.HeadScale.Value, 2.5, "the head scale")
	succeed(world, owner, "headsize bob 1.5", "Set the head size of Bob to 1.5.")
	expect(humanoid.HeadScale.Value, 1.5, "the head scale after a new one")
	refuse(world, owner, "headsize bob 9", "can't be higher than 4")
	refuse(world, owner, "width bob 0", "can't be lower than 0.3")

	for _, name in { "HeadScale", "BodyWidthScale", "BodyDepthScale" } do
		humanoidOf(ann)[name]:Destroy()
	end
	refuse(world, owner, "paper ann", "The avatar of Ann has a fixed shape.")
	refuse(world, owner, "bighead ann", "The avatar of Ann has a fixed shape.")
	succeed(world, owner, "width bob,ann 1.5", "Set the width of Bob to 1.5.")
	assert(wasTold(world, "Olga", "Ann has a fixed shape"), "the owner should hear about Ann")
	local mesh = world:env().Instance.new("SpecialMesh")
	mesh.Parent = ann.Character.Head
	succeed(world, owner, "headsize ann 2")
	expect(mesh.Scale.Y, 2, "the scale of the mesh")
	succeed(world, owner, "unheadsize ann")
	expect(mesh.Scale.Y, 1, "the scale of the mesh afterwards")
	world:assertNoErrors()
end)

test("giant and tiny are sizes that size and unsize understand", function()
	local world, owner, bob = start()
	succeed(world, owner, "giant bob", "Set the size of Bob to 3.")
	near(bob.Character:GetScale(), 3, "the scale")
	succeed(world, owner, "tiny bob")
	near(bob.Character:GetScale(), 0.4, "the scale")
	succeed(world, owner, "size bob 1")
	near(bob.Character:GetScale(), 1, "the scale")
	refuse(world, owner, "unsize bob", "There is no size change to remove from Bob.")
	succeed(world, owner, "size bob 2 && unsize bob")
	near(bob.Character:GetScale(), 1, "the scale")

	succeed(world, owner, "giant bob && crown bob && balloon bob")
	near(bob.Character.KeystoneCrown.Band.Size.Y, 1.3 * 3, "the width of a giant's crown")
	succeed(world, owner, "unsize bob")
	near(bob.Character.KeystoneCrown.Band.Size.Y, 1.3, "the width of the crown afterwards")
	world:assertNoErrors()
end)

test("what is added never touches, blocks or weighs on anyone", function()
	local world, owner, bob = start()
	succeed(world, owner, "hearts bob && bubbles bob && crown bob && cape bob && balloon bob && halo bob")
	succeed(world, owner, `hat bob {HAT}`)
	local count = 0
	for _, holder in bob.Character:GetChildren() do
		if not string.find(holder.Name, "^Keystone") then
			continue
		end
		for _, part in holder:GetDescendants() do
			count += 1
			if part:IsA("BasePart") then
				assert(not (part.CanCollide or part.CanTouch or part.CanQuery), `{part.Name} is solid`)
				assert(not part.Anchored, `{part.Name} is anchored`)
				local isHeld = part:FindFirstChildOfClass("WeldConstraint") or holder:IsA("Accessory")
				assert(part.Massless or not isHeld, `{part.Name} weighs something`)
			elseif part:IsA("AlignPosition") then
				expect(part.ReactionForceEnabled, false, `whether {part.Parent.Name} pulls`)
			end
		end
	end
	assert(count > 0 and count < 100, `{count} instances were added`)
	world:assertNoErrors()
end)

test("titles are filtered and limited", function()
	local world, owner, bob, ann = start({ filteredWords = { "rude" } })
	succeed(world, owner, "title bob Very rude King", "Gave Bob a title.")
	local label = bob.Character.KeystoneTitle.TextLabel
	assert(not string.find(label.Text, "rude"), `the title is "{label.Text}"`)
	assert(string.find(label.Text, "King"), `the title is "{label.Text}"`)
	expect(label.RichText, false, "rich text")
	refuse(world, owner, "title bob Queen", "one text for others a minute")
	world:run(61)
	succeed(world, owner, "title bob Queen")
	expect(bob.Character.KeystoneTitle.TextLabel.Text, "Queen", "the title")
	refuse(world, owner, `title bob {string.rep("a", 41)}`, "at most 40 characters")
	-- Someone muted could otherwise write above other people's heads.
	succeed(world, owner, "setrole ann admin && mute ann")
	refuse(world, ann, "title bob Hello", "You are muted")
	expect(bob.Character.KeystoneTitle.TextLabel.Text, "Queen", "the title after a mute")
	world:run(61)
	world.failing["TextService"] = true
	refuse(world, owner, "title bob Something", "could not be checked")
	expect(bob.Character.KeystoneTitle.TextLabel.Text, "Queen", "the title after a failure")
	world:assertNoErrors()
end)

test("hats have to be accessories, and failures change nothing", function()
	local world, owner, bob = start()
	succeed(world, owner, `hat bob {HAT}`, "Put Red Fedora on Bob.")
	succeed(world, owner, `hat bob {HAT}`)
	expect(#humanoidOf(bob):GetAccessories(), 2, "the number of accessories")
	refuse(world, owner, `hat bob {SHIRT}`, "Plain Shirt is not a hat")
	refuse(world, owner, `hat bob {PLACE}`, "Some Place is not a hat")
	refuse(world, owner, "hat bob 5", "There is no item with the ID 5")
	refuse(world, owner, "hat bob -5", "can't be lower than 1")
	refuse(world, owner, "hat bob 1.5", "whole number")
	world.failing["Players.CreateHumanoidModelFromDescriptionAsync"] = true
	refuse(world, owner, `hat bob {HAT}`, "Red Fedora could not be loaded")
	expect(#humanoidOf(bob):GetAccessories(), 2, "the number of accessories after failures")
	succeed(world, owner, "unhat bob")
	expect(#humanoidOf(bob):GetAccessories(), 1, "the number of accessories afterwards")
	world:assertNoErrors()
end)

--- The copies in the world.
local function copiesIn(world)
	local copies = {}
	for _, child in world.game.Workspace:GetChildren() do
		if child.Name == "KeystoneCopy" then
			table.insert(copies, child)
		end
	end
	return copies
end

test("copies dance, are harmless, and end in time", function()
	local world, owner, bob = start()
	succeed(world, owner, "clone bob", "Made a dancing copy of Bob.")
	succeed(world, owner, "clone bob")
	expect(#copiesIn(world), 1, "the number of copies")
	local copy = copiesIn(world)[1]
	local distance = (copy.HumanoidRootPart.Position - bob.Character.HumanoidRootPart.Position).Magnitude
	near(distance, 4, "the distance")
	expect(copy.HumanoidRootPart.Anchored, true, "whether the copy is anchored")
	expect(#copy.Humanoid.Animator:GetPlayingAnimationTracks(), 1, "the number of dances")
	for _, instance in copy:GetDescendants() do
		if instance:IsA("BasePart") then
			assert(not (instance.CanCollide or instance.CanTouch or instance.CanQuery), "the copy is solid")
		end
		assert(not instance:IsA("LuaSourceContainer"), "the copy has a script")
	end
	succeed(world, owner, "unclone bob", "Removed copy from Bob.")
	expect(#copiesIn(world), 0, "the number of copies after unclone")

	succeed(world, owner, "clone bob")
	world:run(30)
	succeed(world, owner, "clone bob")
	world:run(40)
	expect(#copiesIn(world), 1, "the number of copies when only the first is over")
	world:run(25)
	expect(#copiesIn(world), 0, "the number of copies after a minute")
	succeed(world, owner, "clone bob")
	respawn(world, bob)
	expect(#copiesIn(world), 0, "the number of copies after a respawn")
	succeed(world, owner, "clone bob")
	world:removePlayer(bob)
	world:run(0.2)
	expect(#copiesIn(world), 0, "the number of copies after leaving")
	world:assertNoErrors()
end)

test("there is a limit to copies, and a failed avatar doesn't use it up", function()
	local world, owner = start({ maxPlayers = 30 })
	for index = 1, 10 do
		world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	world:run(0.5)
	world.failing["Players.CreateHumanoidModelFromDescriptionAsync"] = true
	refuse(world, owner, "clone all", "could not be copied")
	world.failing["Players.CreateHumanoidModelFromDescriptionAsync"] = nil
	world:clearErrors()
	succeed(world, owner, "clone all", "Made a dancing copy of 10 players.")
	expect(#copiesIn(world), 10, "the number of copies")
	assert(wasTold(world, "Olga", "room for 10 more copies"), "the owner should hear about the limit")
	succeed(world, owner, "unclone all && clone all", "Made a dancing copy of 10 players.")
	expect(#copiesIn(world), 10, "the number of copies after replacing them")
	world:assertNoErrors()
end)

--- The volleys of fireworks that were sent to a player, and when they burst.
local function getVolleys(world, player)
	local volleys = {}
	for _, entry in world.traffic do
		local update = entry.arguments[2]
		if
			entry.direction == "client"
			and entry.player == player.Name
			and entry.arguments[1] == "effect"
			and update.Name == "Fireworks"
		then
			table.insert(volleys, update.Params)
		end
	end
	return volleys
end

test("confetti and fireworks clean up after themselves", function()
	local world, owner, bob = start()
	local bursts = 0
	world.game.Workspace.Terrain.ChildAdded:Connect(function(child)
		bursts += if child.Name == "KeystoneBurst" then 1 else 0
	end)
	succeed(world, owner, "confetti bob", "Threw confetti over Bob.")
	world:run(0.1)
	expect(bursts, 1, "the number of bursts")
	local emitters = world.game.Workspace.Terrain.KeystoneBurst:GetChildren()
	expect(#emitters, 5, "the number of colours")
	expect(emitters[1].Enabled, true, "whether confetti comes out")
	world:run(0.3)
	expect(emitters[1].Enabled, false, "whether confetti still comes out")
	world:run(4)
	expect(#world.game.Workspace.Terrain:GetChildren(), 0, "what is left of the confetti")

	local client = world:bootClient(owner)
	world:run(1)
	succeed(world, owner, "fireworks bob", "Set off fireworks above Bob.")
	world:run(0.1)
	-- Leaving doesn't leave anything in the sky.
	world:removePlayer(bob)
	world:run(1.5)
	client:run(function()
		assert(world.game.Workspace:FindFirstChild("KeystoneFireworks"), "there is nothing in the sky")
	end)
	world:run(8)
	expect(#getVolleys(world, owner), 4, "the number of shells")
	client:run(function()
		assert(not world.game.Workspace:FindFirstChild("KeystoneFireworks"), "something is still in the sky")
	end)
	world:assertNoErrors()
end)

test("a shell rises, bursts when the server says, and is drawn with less on weak devices", function()
	--- Particles that a burst gives off, and lights that it needs.
	local function draw(options)
		local world, owner = start()
		local client = world:bootClient(owner, options)
		if options.Reduced then
			client:set(world:service("GuiService"), "ReducedMotionEnabled", true)
		end
		world:run(1)
		client:run(function()
			world.game.Lighting.ClockTime = 0
		end)
		succeed(world, owner, "fireworks me")
		world:run(0.4)
		local sky = client:run(function()
			return world.game.Workspace.KeystoneFireworks
		end)
		local height, sparks, lights = 0, 0, 0
		client:run(function()
			for _, instance in sky:GetDescendants() do
				lights += if instance:IsA("Light") then 1 else 0
				if instance:IsA("ParticleEmitter") then
					sparks += instance.Rate
				end
			end
			height = sky.Shell.Position.Y
		end)
		local volley = getVolleys(world, owner)[1]
		local shell = volley.Shells[1]
		assert(height > shell.From.Y + 3 and height < shell.To.Y, `it is at {height}`)
		assert(shell.To.Y - shell.From.Y >= 25, "it doesn't go high")
		world:run(volley.At - world.game.Workspace:GetServerTimeNow() + 0.1)
		client:run(function()
			near(sky.Shell.Position.Y, shell.To.Y, "where it bursts")
			expect(sky.Shell.Trail.Enabled, false, "whether it still has a tail")
		end)
		world:assertNoErrors()
		return sparks, lights
	end
	local sparks, lights = draw({})
	assert(sparks > 0 and lights == 1, `{sparks} sparks and {lights} lights`)
	local fewer, none = draw({ platform = "touch", viewport = Datatypes.Vector2.new(844, 390) })
	assert(fewer > 0 and fewer < sparks, `a phone has {fewer} sparks`)
	expect(none, 0, "the lights on a phone")
	fewer, none = draw({ Reduced = true })
	expect(fewer + none, 0, "sparks and lights with reduced motion")
end)

test("fireworks never flash more than three times a second, however many there are", function()
	local world, owner = start()
	for _ = 1, 12 do
		run(world, owner, "fireworks all")
		world:run(0.23)
	end
	world:run(8)
	local volleys = getVolleys(world, owner)
	assert(#volleys >= 6, `only {#volleys} volleys`)
	local shells = 0
	for index, volley in volleys do
		shells += #volley.Shells
		if index > 1 then
			-- Each one gets brighter and darker, which are two changes.
			local changes = 2 / (volley.At - volleys[index - 1].At)
			assert(changes <= 3, `there are {changes} changes a second`)
		end
	end
	assert(shells >= 20, `only {shells} shells`)
	world:assertNoErrors()
end)

test("the glows of many shells at night don't add up to one bright flash", function()
	local world, owner = start()
	for index = 1, 10 do
		world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	local client = world:bootClient(owner)
	world:run(1)
	client:run(function()
		world.game.Lighting.ClockTime = 0
	end)
	succeed(world, owner, "fireworks all")
	world:run(0.4)
	client:run(function()
		local shells, glows = 0, 0
		for _, shell in world.game.Workspace.KeystoneFireworks:GetChildren() do
			shells += 1
			for _, emitter in shell:GetChildren() do
				-- Nothing else is that large.
				if emitter:IsA("ParticleEmitter") and emitter.Size.Keypoints[1].Value > 20 then
					glows += 1
				end
			end
		end
		assert(shells >= 10, `there are only {shells} shells`)
		expect(glows, 3, "the number of glows")
	end)
	world:assertNoErrors()
end)

test("fireworks don't follow someone who turns invisible", function()
	local world, owner, bob = start()
	succeed(world, owner, "fireworks bob && invisible bob")
	bob.Character:PivotTo(Datatypes.CFrame.new(500, 3, 0))
	world:run(8)
	local volleys = getVolleys(world, owner)
	expect(#volleys, 4, "the number of shells")
	for _, volley in volleys do
		local shell = volley.Shells[1]
		assert(shell.From.X < 100 and shell.To.X < 100, `one shell goes to {shell.To}`)
	end
	world:assertNoErrors()
end)

test("there is a limit to shows at once", function()
	local world, owner = start()
	for _ = 1, 6 do
		succeed(world, owner, "confetti all")
	end
	succeed(world, owner, "confetti all", "Threw confetti over Olga and Bob.")
	refuse(world, owner, "confetti me", "enough shows")
	world:run(4)
	succeed(world, owner, "confetti me")
	world:assertNoErrors()
end)

test("clearfx ends every fun effect and nothing else", function()
	local world, owner, bob = start()
	dressUp(world, bob)
	local before = describe(bob)
	for _, entry in LASTING do
		succeed(world, owner, entry[2])
	end
	succeed(world, owner, "fire bob && smoke bob && sparkles bob && spin bob && light bob && emote bob dance")
	succeed(world, owner, "clone bob && god bob")
	succeed(world, owner, "clearfx bob", "Ended the fun effects on Bob.")
	world:run(0.3)
	expect(bob:GetAttribute("Keystone_God"), true, "god mode")
	succeed(world, owner, "ungod bob")
	for name in bob:GetAttributes() do
		assert(not string.find(name, "^Keystone_"), `{name} is still there`)
	end
	same(before, describe(bob), "clearfx")
	expect(#copiesIn(world), 0, "the number of copies")
	refuse(world, owner, "clearfx bob", "There are no fun effects on Bob.")
	respawn(world, bob)
	assert(not bob.Character:FindFirstChild("KeystoneCrown"), "the crown came back")
	world:assertNoErrors()
end)

test("only admins have them, and only over people below them", function()
	local world, owner, bob = start()
	for _, entry in LASTING do
		refuse(world, bob, entry[2], "There is no command")
	end
	refuse(world, bob, "clearfx", "There is no command")
	assert(owner)
	world:assertNoErrors()
end)

Harness.finish()
