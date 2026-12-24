--!nocheck
--[[
	Keystone without add-ons is complete, and has no trace of them. What the SmartCape add-on needs is tested in
	Tests/SmartCape. The plain cape that everyone has is tested here.
]]

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")

local CFrame, Enum, Vector3 = Datatypes.CFrame, Datatypes.Enum, Datatypes.Vector3
local test = Harness.test

--- What only the SmartCape add-on has. Dex lists the icon of a Bone, so that word alone says nothing.
local TRACES = {
	"SmartCape",
	"SmartBone",
	"KeystoneCape_",
	'Instance.new("Bone")',
	"Bone.Transform",
	"AddBone",
	"HasSkinnedMesh",
}

local function start(options)
	options = options or {}
	if options.resetsPoses == nil then
		options.resetsPoses = true
	end
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
	end
	local world = Harness.new(options)
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	local client = world:bootClient(owner)
	world:run(1)
	return world, owner, client
end

local function command(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
end

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

--- Calls visit with the path of every file in a folder.
local function eachFile(folder: string, visit)
	for _, name in fs.readDir(folder) do
		local path = `{folder}/{name}`
		if fs.isDir(path) then
			eachFile(path, visit)
		else
			visit(path)
		end
	end
end

test("no model of Keystone contains anything of an add-on", function()
	local folders = 0
	for _, project in { "model.project.json", "model.nolumen.project.json", "default.project.json" } do
		local function visit(node)
			for key, value in node do
				if key == "$path" then
					folders += 1
					assert(string.match(value, "^src/") or value == "src", `{project} contains {value}`)
				elseif type(value) == "table" then
					visit(value)
				end
			end
		end
		visit(serde.decode("json", fs.readFile(project)).tree)
	end
	assert(folders >= 3, `only {folders} folders were found`)

	local count = 0
	eachFile("src", function(path)
		count += 1
		local text = fs.readFile(path)
		for _, trace in TRACES do
			assert(not string.find(text, trace, 1, true), `{path} contains {trace}`)
		end
		if string.find(text, "Addons", 1, true) then
			expect(path, "src/Loader.server.luau", "the file that knows of add-ons")
		end
	end)
	assert(count > 100, `only {count} files were read`)
end)

test("without add-ons there is no folder for them, and nothing is said about it", function()
	local world, owner = start()
	for _, root in { world.game.ServerScriptService.Keystone, world.game.ReplicatedStorage.Keystone } do
		assert(not root:FindFirstChild("Addons"), `{root:GetFullName()} has Addons`)
	end
	command(world, owner, "cape me")
	world:run(1)
	for _, instance in world.game:GetDescendants() do
		assert(not instance:IsA("Bone"), `{instance:GetFullName()} is a bone`)
	end
	world:assertNoErrors()
end)

test("an add-on that fails or isn't one leaves Keystone alone", function()
	local world = Harness.new()
	local env = world:env()
	local folder = env.Instance.new("Folder")
	folder.Name = "Addons"
	local keystone = world.game.ServerScriptService.Keystone
	-- A module like any other, without a Start.
	local wrong = keystone.Config:Clone()
	wrong.Name = "Wrong"
	wrong.Parent = folder
	folder.Parent = keystone
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	world:run(1)
	local warnings = world:clearErrors()
	expect(#warnings, 1, "the number of warnings")
	assert(string.find(warnings[1].message, "The add-on Wrong did not start", 1, true), warnings[1].message)
	command(world, owner, "cape me")
end)

test("a folder of add-ons in the wrong place is not run, and pointed out", function()
	for _, place in { "Server", "ServerScriptService" } do
		local world = Harness.new({ creatorId = 1 })
		local home = world.game.ServerScriptService
		local folder = world:env().Instance.new("Folder")
		folder.Name = "Addons"
		folder.Parent = if place == "Server" then home.Keystone.Server else home
		world:bootServer()
		local found = 0
		for _, entry in world.errors do
			if string.find(entry.message, `The folder Addons is in {place}`, 1, true) then
				found += 1
			end
		end
		expect(found, 1, `warnings for {place}`)
	end
end)

test("an add-on that waits doesn't keep Keystone from players", function()
	local world = Harness.new({ addons = { Slow = "Tests/Harness/Fixtures/SlowAddon" } })
	world:bootServer()
	world:run(0.1)
	local keystone = world.game.ReplicatedStorage:FindFirstChild("Keystone")
	assert(keystone, "players get nothing while it waits")
	local warnings = world:clearErrors()
	expect(#warnings, 1, "the number of warnings")
	assert(string.find(warnings[1].message, "The add-on Slow waits in Start", 1, true), warnings[1].message)
	world:run(6)
	assert(keystone:FindFirstChild("Slow"), "what it adds later doesn't arrive")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------- the plain cape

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

test("the plain cape is a few light parts that hang on the shoulders and don't collide", function()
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

test("the plain cape lifts when walking and falling, and comes down again", function()
	local world, owner, client = start()
	command(world, owner, "cape me")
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

test("only the nearest plain capes move, and the strips never jump", function()
	local world, owner, client = start({ maxPlayers = 40 })
	local players = { owner }
	for index = 2, 20 do
		players[index] = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	world:run(1)
	command(world, owner, "cape all")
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

Harness.finish()
