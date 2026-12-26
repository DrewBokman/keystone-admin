--[[
	Bolts that somebody calls: ;smite, the lightning staff, Features/Lightning/Server/Strikes and
	Features/Lightning/Client/Effects/Strike. The harness draws nothing, so these check who may call one, where it
	strikes and whom it hurts, that everybody gets the same, how often it can flash, and that nothing is left over. What
	it looks like has to be seen in Studio.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector2, Vector3 = Types.CFrame, Types.Enum, Types.Vector2, Types.Vector3
local test = Harness.test

local OWNER, ADMIN, BOB, EVE, MOD = 1, 20, 30, 31, 32
--- WCAG 2.3.1: so many flashes in any second, and the change of light that counts as one, of the most there is.
local MOST_FLASHES, COUNTS = 3, 0.1
--- What a request is answered that doesn't exist for somebody.
local UNKNOWN = "Not available."

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function near(actual, expected, most, what)
	if (actual - expected).Magnitude > most then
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

--- A server with a wide floor whose top is at height 0, and people on it who are 40 studs apart.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		hidden = options.hidden,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
					role.Members.Groups = options.groups or role.Members.Groups
				elseif role.Id == "moderator" then
					role.Members.Users = { MOD }
				end
			end
		end,
	})
	world.game.Workspace.Baseplate:Destroy()
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(2000, 2, 2000),
		Position = Vector3.new(0, -1, 0),
		Parent = world.game.Workspace,
	})
	world:bootServer()
	world:run(0.5)
	local people = {}
	for index, name in { "owner", "admin", "bob", "eve", "mod" } do
		people[name] = world:addPlayer({
			Name = `{string.upper(string.sub(name, 1, 1))}{string.sub(name, 2)}`,
			UserId = ({ OWNER, ADMIN, BOB, EVE, MOD })[index],
		})
	end
	world:run(1)
	for index, name in { "owner", "admin", "bob", "eve", "mod" } do
		local character = people[name].Character
		character.HumanoidRootPart.Anchored = true
		character:PivotTo(CFrame.new(index * 40 - 80, 3, 0))
	end
	return world, people
end

local function folderOf(world)
	return world.game.ReplicatedStorage:FindFirstChild("Keystone")
		or world:require(world.game.ServerScriptService.Keystone.Server.Network).GetFolder()
end

local function request(world, player, ...)
	return world:invokeRemote(player, folderOf(world):FindFirstChild(Harness.nameOf(world, "Request")), ...)
end

--- Runs a line and returns the answer of its last command.
local function try(world, player, text)
	local response = request(world, player, "run", text)
	return response.Results[#response.Results]
end

local function run(world, player, text)
	local last = try(world, player, text)
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	return last.Message
end

local function humanoid(player)
	return player.Character.Humanoid
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

local function staffOf(player)
	for _, container in { player:FindFirstChild("Backpack"), player.Character } do
		local tool = container:FindFirstChild("Lightning Staff")
		if tool then
			return tool
		end
	end
	return nil
end

--- Gives somebody a staff and puts it into their hand.
local function arm(world, giver, player, words)
	run(world, giver, `lightningtool {player.Name}{if words then ` {words}` else ""}`)
	local tool = staffOf(player)
	assert(tool, "there is no staff")
	humanoid(player):EquipTool(tool)
	world:run(0.1)
	return tool
end

--- What the staff's effect sends for somebody who aims at a place from above themselves.
local function shoot(world, player, place)
	local from = rootOf(player).Position + Vector3.new(0, 20, 0)
	return request(world, player, "strike", { Origin = from, Direction = (place - from).Unit })
end

--- Collects every volley that the server sends to a device.
local function listen(world, client)
	local volleys = {}
	client:run(function()
		folderOf(world)
			:FindFirstChild(Harness.nameOf(world, "Push")).OnClientEvent
			:Connect(function(kind, payload)
				if kind == "effectData" and payload.Name == "Strike" then
					table.insert(volleys, payload.Data)
				end
			end)
	end)
	return volleys
end

local function lookAt(world, client, from, at)
	client:run(function()
		local camera = world.game.Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(from, at)
	end)
end

--- What a device shows of called bolts: what is on, and all that there is.
local function read(world, client)
	local base = Harness.nameOf(world, "KeystoneStrike")
	local layer = Harness.nameOf(world, "KeystoneLightning")
	return client:run(function()
		local seen =
			{ Bases = 0, On = 0, Beams = 0, Marks = {}, Lights = 0, Lift = 0, Lowest = nil, Core = 0 }
		for _, part in world.game.Workspace:GetChildren() do
			if part.Name ~= base then
				continue
			end
			seen.Bases += 1
			for _, instance in part:GetDescendants() do
				if instance:IsA("Decal") then
					table.insert(seen.Marks, instance.Parent.Position)
				elseif instance:IsA("Beam") then
					seen.Beams += 1
					if instance.Enabled then
						seen.On += 1
						if instance.Texture == "" then
							seen.Core = math.max(seen.Core, instance.Brightness)
							local place = instance.Attachment1.WorldPosition
							seen.Lowest = if seen.Lowest and seen.Lowest.Y < place.Y
								then seen.Lowest
								else place
						end
					end
				elseif instance:IsA("PointLight") then
					seen.Lights += 1
				elseif instance:IsA("BasePart") then
					for _, name in { "CanCollide", "CanTouch", "CanQuery", "CastShadow" } do
						expect(instance[name], false, `{instance.Name}.{name}`)
					end
				end
			end
		end
		for _, instance in world.game.Workspace.CurrentCamera:GetChildren() do
			if instance.Name == layer then
				seen.Lift = math.max(seen.Lift, instance.Brightness)
			end
		end
		return seen
	end)
end

--- Counts flashes: every rise and fall by at least so much.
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

--------------------------------------------------------------------------------------------------- smite

test("smite defeats exactly those who are named, when the bolt falls", function()
	local world, people = start()
	people.eve.Character:PivotTo(rootOf(people.bob).CFrame * CFrame.new(2, 0, 0))
	expect(run(world, people.owner, "smite bob"), "Struck down Bob with lightning.", "the answer")
	expect(humanoid(people.bob).Health, 100, "the health before it falls")
	world:run(1.2)
	expect(humanoid(people.bob).Health, 0, "the health after it")
	expect(humanoid(people.eve).Health, 100, "the health of whoever stands next to them")
	expect(try(world, people.owner, "smite bob").Ok, false, "somebody who isn't alive")
	world:assertNoErrors()
end)

test("smite takes as much as it is told, and nothing at 0", function()
	local world, people = start()
	expect(run(world, people.owner, "smite bob 30"), "Struck Bob with lightning for 30 health.", "the answer")
	expect(
		run(world, people.owner, "smite eve 0"),
		"Struck Eve with lightning that harms nobody.",
		"the answer to 0"
	)
	world:run(3)
	expect(humanoid(people.bob).Health, 70, "the health")
	expect(humanoid(people.eve).Health, 100, "the health with 0")
	for _, damage in { "-5", "nan", "inf", "1e9" } do
		expect(try(world, people.owner, `smite bob {damage}`).Ok, false, `the damage {damage}`)
	end
	world:run(3)
	expect(humanoid(people.bob).Health, 70, "the health after what was refused")
	world:assertNoErrors()
end)

test(
	"god mode and force fields keep smite off, also one that comes in time, and the answer says so",
	function()
		local world, people = start()
		local client = world:bootClient(people.owner)
		world:run(1)
		run(world, people.owner, "god bob")
		run(world, people.owner, "forcefield eve")
		local volleys = listen(world, client)
		local response = request(world, people.owner, "run", "smite bob,eve,mod")
		expect(response.Results[1].Message, "Struck down Mod with lightning.", "the answer")
		local notes = {}
		for _, note in client.notifications or {} do
			table.insert(notes, tostring(note))
		end
		world:run(2)
		assert(humanoid(people.bob).Health > 0, "god mode didn't help")
		expect(humanoid(people.eve).Health, 100, "the health in a force field")
		expect(humanoid(people.mod).Health, 0, "the health of the third")
		expect(#volleys[1].Bolts, 3, "the bolts, which fall anyway")
		expect(
			run(world, people.owner, "smite eve"),
			"Struck Eve with lightning that harms nobody.",
			"for them alone"
		)
		run(world, people.owner, "smite admin")
		create(world, "ForceField", { Parent = people.admin.Character })
		world:run(2)
		expect(humanoid(people.admin).Health, 100, "the health with one that came in time")
		world:assertNoErrors()
	end
)

test("only those who may can use the commands, and never upwards", function()
	local world, people = start()
	for _, name in { "bob", "mod" } do
		for _, line in { "smite eve", "lightningtool", "unlightningtool" } do
			expect(try(world, people[name], line).Ok, false, `{line} by {name}`)
		end
	end
	for _, line in { "smite owner", "lightningtool owner", "unlightningtool owner" } do
		expect(try(world, people.admin, line).Ok, false, `{line} by an admin`)
	end
	run(world, people.admin, "smite mod")
	world:run(2)
	expect(humanoid(people.owner).Health, 100, "the owner's health")
	expect(humanoid(people.mod).Health, 0, "the health of somebody below")
	world:assertNoErrors()
end)

test("smite all falls in few flashes, and nothing breaks when people die, respawn or leave before", function()
	local world, people = start()
	local extra = {}
	for index = 1, 35 do
		local player = world:addPlayer({ Name = `Guest{index}`, UserId = 1000 + index })
		extra[index] = player
	end
	world:run(1)
	for index, player in extra do
		rootOf(player).Anchored = true
		player.Character:PivotTo(CFrame.new(index * 12 - 200, 3, 60))
	end
	local client = world:bootClient(people.owner, { platform = "touch", viewport = Vector2.new(800, 360) })
	world:run(1)
	local volleys = listen(world, client)
	run(world, people.owner, "smite others")
	world:run(0.1)
	local bolts, seeds = 0, {}
	for index, volley in volleys do
		assert(#volley.Bolts <= 8, `a flash has {#volley.Bolts} bolts`)
		assert(
			index == 1 or volley.At - volleys[index - 1].At >= 0.799,
			`flashes are {volley.At - volleys[math.max(index - 1, 1)].At} s apart`
		)
		for _, bolt in volley.Bolts do
			bolts += 1
			assert(not seeds[bolt.Seed], "two bolts are the same")
			seeds[bolt.Seed] = true
		end
	end
	expect(bolts, 39, "the bolts")
	expect(#volleys, 5, "the flashes")
	-- They get new characters when they are defeated.
	local first, late = humanoid(extra[1]), humanoid(extra[32])
	-- The last ones, whose bolts fall much later.
	humanoid(extra[35]).Health = 0
	world:await(function()
		extra[34]:LoadCharacter()
	end)
	world:removePlayer(extra[33])
	local most = 0
	for _ = 1, 120 do
		world:step(1 / 20)
		most = math.max(most, read(world, client).On)
	end
	Harness.note(`a phone draws up to {most} beams for 39 bolts`)
	assert(most > 0 and most <= 200, `a phone draws {most} beams`)
	expect(first.Health, 0, "the health of the first")
	expect(late.Health, 0, "the health of one of the last")
	expect(humanoid(extra[34]).Health, 100, "the health of whoever got a new character")
	world:assertNoErrors()
end)

test("a bolt follows whoever it is meant for, also in the air and under a roof", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	lookAt(world, client, Vector3.new(0, 20, 80), Vector3.new(0, 10, 0))
	-- Indoors, and on the move.
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(60, 1, 60),
		Position = Vector3.new(40, 20, 0),
		Parent = world.game.Workspace,
	})
	for _, height in { 3, 60 } do
		run(world, people.owner, "respawn bob")
		world:run(0.5)
		local root = rootOf(people.bob)
		root.Anchored = true
		people.bob.Character:PivotTo(CFrame.new(40, height, 0))
		run(world, people.owner, "smite bob 10")
		local lowest, struckAt = nil, nil
		for _ = 1, 150 do
			if not struckAt then
				people.bob.Character:PivotTo(root.CFrame * CFrame.new(16 / 60, 0, 0))
			end
			world:step(1 / 60)
			local seen = read(world, client)
			if humanoid(people.bob).Health < 100 and not struckAt then
				struckAt = root.Position
			end
			if seen.Core > 1.5 then
				lowest = seen.Lowest
			end
		end
		assert(struckAt and lowest, "nothing was seen")
		local foot = if height < 8 then struckAt - Vector3.new(0, 3, 0) else struckAt
		near(lowest, foot, 1, `where it strikes at a height of {height}`)
	end
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- the staff

test("a staff strikes where its holder aims, hurts who is near, and never the holder", function()
	local world, people = start()
	arm(world, people.owner, people.owner)
	-- Right there, 8 studs away, far away, and the holder next to it.
	local place = Vector3.new(100, 0, 100)
	people.bob.Character:PivotTo(CFrame.new(place + Vector3.new(1, 3, 0)))
	people.eve.Character:PivotTo(CFrame.new(place + Vector3.new(8, 3, 0)))
	people.mod.Character:PivotTo(CFrame.new(place + Vector3.new(30, 3, 0)))
	people.owner.Character:PivotTo(CFrame.new(place + Vector3.new(0, 3, 3)))
	expect(shoot(world, people.owner, place).Ok, true, "the answer")
	world:run(1)
	expect(humanoid(people.bob).Health, 50, "the health in the middle")
	local eve = humanoid(people.eve).Health
	assert(eve > 55 and eve < 85, `the health farther out is {eve}`)
	expect(humanoid(people.mod).Health, 100, "the health far away")
	expect(humanoid(people.owner).Health, 100, "the holder's health")
	world:assertNoErrors()
end)

test("a staff spares those above whoever gave it, the protected, and those behind a wall", function()
	local world, people = start()
	arm(world, people.admin, people.bob, "90")
	local place = Vector3.new(100, 0, 100)
	run(world, people.owner, "god mod")
	for index, name in { "owner", "admin", "eve", "mod" } do
		people[name].Character:PivotTo(CFrame.new(place + Vector3.new(index - 2, 3, 2)))
	end
	expect(shoot(world, people.bob, place).Ok, true, "the answer")
	world:run(1)
	expect(humanoid(people.owner).Health, 100, "the health of somebody above")
	expect(humanoid(people.admin).Health, 100, "the health of who gave it")
	assert(humanoid(people.eve).Health < 20, "somebody below wasn't hurt")
	assert(humanoid(people.mod).Health > 1e6, "god mode didn't help")
	-- And through a floor or a wall.
	run(world, people.owner, "heal eve")
	create(world, "Part", {
		Anchored = true,
		Size = Vector3.new(1, 30, 30),
		Position = place + Vector3.new(3, 15, 0),
		Parent = world.game.Workspace,
	})
	people.eve.Character:PivotTo(CFrame.new(place + Vector3.new(6, 3, 0)))
	world:run(2)
	expect(shoot(world, people.bob, place).Ok, true, "the second answer")
	world:run(1)
	expect(humanoid(people.eve).Health, 100, "the health behind a wall")
	world:assertNoErrors()
end)

test("a staff with 0 is a show, and more than half can be asked for", function()
	local world, people = start()
	local place = rootOf(people.eve).Position - Vector3.new(0, 3, 0)
	arm(world, people.owner, people.owner, "0")
	shoot(world, people.owner, place)
	world:run(3)
	expect(humanoid(people.eve).Health, 100, "the health with 0")
	arm(world, people.owner, people.owner, "200")
	shoot(world, people.owner, place)
	world:run(1)
	expect(humanoid(people.eve).Health, 0, "the health with 200")
	for _, damage in { "-1", "nan", "inf", "1e9" } do
		expect(try(world, people.owner, `lightningtool me {damage}`).Ok, false, `the damage {damage}`)
	end
	world:assertNoErrors()
end)

test("without a staff the request doesn't exist, whatever is in it", function()
	local world, people = start()
	expect(shoot(world, people.bob, Vector3.zero).Message, UNKNOWN, "the answer without one")
	expect(request(world, people.bob, "made up").Message, UNKNOWN, "the answer to what doesn't exist")
	arm(world, people.owner, people.eve)
	expect(shoot(world, people.bob, Vector3.zero).Message, UNKNOWN, "the answer while somebody else has one")
	-- A copy, and the real one in somebody else's hand.
	local tool = staffOf(people.eve)
	expect(try(world, people.owner, "copytools eve bob").Ok, false, "a copy")
	humanoid(people.bob):EquipTool(tool)
	world:run(0.2)
	expect(shoot(world, people.bob, Vector3.zero).Message, UNKNOWN, "the answer with a stolen one")
	expect(shoot(world, people.eve, Vector3.zero).Message, UNKNOWN, "the answer to whom it was stolen from")
	expect(staffOf(people.bob), nil, "the stolen staff")
	world:assertNoErrors()
end)

test("forged requests do nothing", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	local volleys = listen(world, client)
	arm(world, people.owner, people.bob)
	local from = rootOf(people.bob).Position + Vector3.new(0, 20, 0)
	local down = Vector3.new(0, -1, 0)
	local nan, inf = 0 / 0, math.huge
	for index, payload in
		{
			0,
			"strike",
			{},
			{ Origin = from },
			{ Direction = down },
			{ Origin = "here", Direction = down },
			{ Origin = Vector3.new(nan, 0, 0), Direction = down },
			{ Origin = Vector3.new(inf, 0, 0), Direction = down },
			{ Origin = from, Direction = Vector3.new(0, nan, 0) },
			{ Origin = from, Direction = Vector3.new(0, -inf, 0) },
			{ Origin = from, Direction = Vector3.zero },
			{ Origin = from + Vector3.new(5000, 0, 0), Direction = down },
			{ Origin = from + Vector3.new(900, 0, 0), Direction = down },
			{ Origin = CFrame.new(), Direction = down },
		}
	do
		expect(request(world, people.bob, "strike", payload).Ok, false, `request {index}`)
		world:run(0.4)
	end
	expect(request(world, people.bob, "strike").Ok, false, "a request with nothing")
	expect(#volleys, 0, "the bolts")
	-- In the backpack, and while its holder is dead.
	humanoid(people.bob):UnequipTools()
	world:run(0.5)
	expect(shoot(world, people.bob, Vector3.zero).Ok, false, "a staff that isn't held")
	humanoid(people.bob):EquipTool(staffOf(people.bob))
	world:run(0.5)
	expect(shoot(world, people.bob, Vector3.zero).Ok, true, "one that is")
	expect(shoot(world, people.bob, Vector3.zero).Ok, false, "a second one at once")
	world:run(1)
	expect(shoot(world, people.bob, Vector3.zero).Ok, false, "one before it has charged")
	world:run(1.3)
	expect(shoot(world, people.bob, Vector3.zero).Ok, true, "one after that")
	-- As many as somebody can send.
	local count, from = #volleys, world.game.Workspace:GetServerTimeNow()
	while world.game.Workspace:GetServerTimeNow() < from + 10 do
		shoot(world, people.bob, Vector3.zero)
		world:step(1 / 20)
	end
	assert(#volleys - count <= 5, `there are {#volleys - count} bolts in 10 s`)
	humanoid(people.bob).Health = 0
	expect(shoot(world, people.bob, Vector3.zero).Ok, false, "somebody who isn't alive")
	world:assertNoErrors()
end)

test("a staff goes away with the role of whoever gave it, and hurts nobody once they left", function()
	local world, people = start()
	local place = rootOf(people.mod).Position - Vector3.new(0, 3, 0)
	run(world, people.owner, "setrole eve admin")
	arm(world, people.eve, people.bob)
	expect(shoot(world, people.bob, place).Ok, true, "the answer")
	world:run(3)
	expect(humanoid(people.mod).Health, 50, "the health while the role is there")
	-- The role goes while the bolt is on its way.
	expect(shoot(world, people.bob, place).Ok, true, "the second answer")
	run(world, people.owner, "removerole eve")
	world:run(1)
	expect(staffOf(people.bob), nil, "the staff")
	expect(humanoid(people.mod).Health, 50, "the health after the role was lost")
	expect(shoot(world, people.bob, place).Message, UNKNOWN, "the answer after that")
	arm(world, people.owner, people.bob)
	world:removePlayer(people.owner)
	world:run(2)
	expect(shoot(world, people.bob, place).Ok, true, "the answer without who gave it")
	world:run(1)
	expect(humanoid(people.mod).Health, 50, "the health without who gave it")
	world:assertNoErrors()
end)

test("a staff ends cleanly, however it goes", function()
	local world, people = start()
	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	local function checkGone(why)
		world:run(1)
		expect(staffOf(people.bob), nil, `the staff after {why}`)
		assert(not Effects.Has(people.bob, "LightningTool"), `the device still aims after {why}`)
		expect(shoot(world, people.bob, Vector3.zero).Message, UNKNOWN, `the answer after {why}`)
	end
	local before = #world.game.Workspace:GetDescendants()
	arm(world, people.owner, people.bob)
	expect(
		run(world, people.owner, "unlightningtool bob"),
		"Took the lightning staff from Bob.",
		"the answer"
	)
	checkGone("unlightningtool")
	expect(try(world, people.owner, "unlightningtool bob").Ok, false, "taking it twice")
	arm(world, people.owner, people.bob)
	run(world, people.owner, "removetools bob")
	checkGone("removetools")
	arm(world, people.owner, people.bob)
	run(world, people.owner, "respawn bob")
	checkGone("a respawn")
	expect(#world.game.Workspace:GetDescendants(), before, "what is in the world")
	-- Another one replaces the first.
	arm(world, people.owner, people.bob)
	arm(world, people.owner, people.bob, "10")
	local count = 0
	for _, container in { people.bob.Backpack, people.bob.Character } do
		for _, child in container:GetChildren() do
			count += if child:IsA("Tool") then 1 else 0
		end
	end
	expect(count, 1, "the staffs")
	expect(Effects.Has(people.eve, "Strike"), true, "whether devices are ready")
	world:removePlayer(people.bob)
	world:run(40)
	expect(Effects.Has(people.eve, "Strike"), false, "whether devices still are after a while")
	world:assertNoErrors()
end)

test("refresh keeps a staff, and the other tools with it", function()
	local world, people = start()
	arm(world, people.owner, people.bob)
	local sword = create(world, "Tool", { Name = "Sword", Parent = people.bob.Backpack })
	local tool = staffOf(people.bob)
	run(world, people.owner, "refresh bob")
	world:run(1)
	expect(staffOf(people.bob), tool, "the staff after a refresh")
	expect(sword.Parent, people.bob.Backpack, "where another tool is")
	humanoid(people.bob):EquipTool(tool)
	world:run(0.2)
	expect(shoot(world, people.bob, Vector3.zero).Ok, true, "the answer after a refresh")
	-- One that something puts away for good.
	tool.Parent = nil
	expect(shoot(world, people.bob, Vector3.zero).Ok, false, "the answer while it is nowhere")
	world:run(40)
	expect(shoot(world, people.bob, Vector3.zero).Message, UNKNOWN, "the answer long after that")
	world:assertNoErrors()
end)

test("a staff outlasts that whoever gave it comes back, also before their role is known", function()
	local world, people = start({ groups = { { Id = 7, MinRank = 200 } } })
	arm(world, people.admin, people.bob)
	world:removePlayer(people.admin)
	world:run(1)
	world.latency = 3
	local admin = world:addPlayer({ Name = "Admin", UserId = ADMIN })
	world:run(0.5)
	local Permissions = world:require(world.game.ServerScriptService.Keystone.Server.Permissions)
	expect(Permissions.IsKnown(admin), false, "whether the role is known")
	local place = rootOf(people.mod).Position - Vector3.new(0, 3, 0)
	expect(shoot(world, people.bob, place).Ok, true, "the answer meanwhile")
	world:run(1)
	expect(humanoid(people.mod).Health, 100, "the health meanwhile")
	world:run(8)
	expect(Permissions.IsKnown(admin), true, "whether the role is known later")
	expect(shoot(world, people.bob, place).Ok, true, "the answer after that")
	world:run(1)
	expect(humanoid(people.mod).Health, 50, "the health after that")
	world:assertNoErrors()
end)

test("a click, a tap and a trigger go where the player points", function()
	for _, platform in { "desktop", "touch", "gamepad" } do
		local world, people = start()
		local client = world:bootClient(people.owner, { platform = platform })
		world:run(1)
		local volleys = listen(world, client)
		local tool = arm(world, people.owner, people.owner)
		local target = Vector3.new(30, 0, 50)
		lookAt(world, client, Vector3.new(0, 30, 90), if platform == "gamepad" then target else Vector3.zero)
		if platform ~= "gamepad" then
			local point = client:run(function()
				local screen = world.game.Workspace.CurrentCamera:WorldToScreenPoint(target)
				return Vector2.new(screen.X, screen.Y)
			end)
			client:click(point)
		end
		client:run(function()
			tool:Activate()
			-- Far too fast.
			tool:Activate()
		end)
		world:run(1)
		expect(#volleys, 1, `the bolts ({platform})`)
		near(volleys[1].Bolts[1].Position, target, 0.5, `where it strikes ({platform})`)
		-- Taken into the hand again it still sends one request for each click.
		humanoid(people.owner):UnequipTools()
		world:run(0.2)
		humanoid(people.owner):EquipTool(tool)
		world:run(2)
		client:run(function()
			tool:Activate()
		end)
		world:run(0.5)
		expect(#volleys, 2, `the bolts after the second click ({platform})`)
		world:assertNoErrors()
	end
end)

------------------------------------------------------------------------------------- what is seen

test("everybody sees the same bolt at the same moment, also who joins right before it", function()
	local world, people = start()
	local clients = {
		world:bootClient(people.owner),
		world:bootClient(people.bob, { platform = "touch", viewport = Vector2.new(800, 360) }),
	}
	world:run(1)
	local sent = { listen(world, clients[1]), listen(world, clients[2]) }
	arm(world, people.owner, people.owner)
	world:run(1)
	local place = Vector3.new(10, 0, 40)
	shoot(world, people.owner, place)
	local late = world:addPlayer({ Name = "Late", UserId = 77 })
	world:run(0.1)
	table.insert(clients, world:bootClient(late))
	for _, client in clients do
		lookAt(world, client, Vector3.new(0, 20, 120), place)
	end
	expect(sent[1][1].At, sent[2][1].At, "the moment")
	expect(sent[1][1].Bolts[1].Seed, sent[2][1].Bolts[1].Seed, "the shape")
	expect(sent[1][1].Bolts[1].Position, sent[2][1].Bolts[1].Position, "the place")
	near(sent[1][1].Bolts[1].Position, place, 0.01, "the place")
	local bright = {}
	for frame = 1, 60 do
		world:step(1 / 60)
		for index, client in clients do
			local seen = read(world, client)
			if seen.Core > 1.5 and not bright[index] then
				bright[index] = frame
				near(seen.Lowest, place, 0.2, `where device {index} sees it end`)
			end
		end
	end
	for index in clients do
		assert(bright[index], `device {index} saw nothing`)
		assert(math.abs(bright[index] - bright[1]) <= 1, `device {index} saw it at another moment`)
	end
	-- And all of them have a mark there, which fades.
	for index, client in clients do
		local marks = read(world, client).Marks
		expect(#marks, 1, `the marks on device {index}`)
		near(marks[1], place, 0.2, `the mark on device {index}`)
	end
	world:run(12)
	for _, client in clients do
		local seen = read(world, client)
		expect(#seen.Marks, 0, "the marks after a while")
		expect(seen.On, 0, "the beams that are on after a while")
		expect(seen.Lights, 0, "the lights after a while")
	end
	run(world, people.owner, "unlightningtool")
	world:run(40)
	for _, client in clients do
		expect(read(world, client).Bases, 0, "what is left on a device")
	end
	world:assertNoErrors()
end)

test("a bolt that a device hears of late for its flash is still drawn", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	run(world, people.owner, "lightningtool")
	world:run(2)
	lookAt(world, client, Vector3.new(0, 20, 120), Vector3.zero)
	local at = world.game.Workspace:GetServerTimeNow() + 0.7
	local places = { Vector3.new(0, 0, 0), Vector3.new(60, 0, 0) }
	for index, place in places do
		world.game.ReplicatedStorage.Keystone.Push:FireClient(people.eve, "effectData", {
			Name = "Strike",
			Data = {
				Id = 1000,
				At = at,
				Bolts = { { Position = place, Normal = Vector3.yAxis, Seed = index } },
			},
		})
		world:run(0.5)
	end
	world:run(0.1)
	local reached = {}
	client:run(function()
		for _, beam in world.game.Workspace:GetDescendants() do
			if beam:IsA("Beam") and beam.Enabled and beam.Texture == "" then
				for index, place in places do
					local isThere = (beam.Attachment1.WorldPosition - place).Magnitude < 1
					reached[index] = reached[index] or isThere
				end
			end
		end
	end)
	expect(reached[1], true, "whether the first bolt is drawn")
	expect(reached[2], true, "whether the late one is")
	expect(#read(world, client).Marks, 2, "the marks")
	world:assertNoErrors()
end)

test("a mark only lies on ground that stays where it is", function()
	local world, people = start()
	local client = world:bootClient(people.owner)
	world:run(1)
	lookAt(world, client, Vector3.new(0, 20, 80), Vector3.new(0, 10, 0))
	local function marksOf(height, during)
		people.bob.Character:PivotTo(CFrame.new(40, height, 0))
		run(world, people.owner, "smite bob 1")
		for _ = 1, 90 do
			world:step(1 / 60)
			-- On the way down of the bolt.
			if during and #read(world, client).Marks == 0 and humanoid(people.bob).Health == 100 then
				local seen = read(world, client)
				if seen.On > 0 then
					during()
				end
			end
		end
		run(world, people.owner, "heal bob")
		local marks = read(world, client).Marks
		world:run(12)
		return marks
	end
	expect(#marksOf(3), 1, "the marks below somebody who stands")
	local jumped = marksOf(3, function()
		people.bob.Character:PivotTo(CFrame.new(40, 7, 0))
	end)
	expect(#jumped, 1, "the marks below somebody who jumps")
	near(jumped[1], Vector3.new(40, 0, 0), 0.2, "the mark below somebody who jumps")
	expect(#marksOf(3, function()
		people.bob.Character:PivotTo(CFrame.new(40, 40, 0))
	end), 0, "the marks of somebody who flies off")
	-- In a car.
	create(world, "Part", {
		Size = Vector3.new(12, 1, 20),
		Position = Vector3.new(40, 1, 0),
		Parent = world.game.Workspace,
	})
	expect(#marksOf(5), 0, "the marks on something that moves")
	world:assertNoErrors()
end)

test("never more than three flashes in a second, with five staffs, smite and a storm", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	lookAt(world, client, Vector3.new(0, 20, 120), Vector3.new(0, 10, 0))
	run(world, people.owner, "storm")
	local holders = { "owner", "admin", "bob", "eve", "mod" }
	for _, name in holders do
		arm(world, people.owner, people[name], "0")
	end
	local names = { Harness.nameOf(world, "KeystoneStrike"), Harness.nameOf(world, "KeystoneLightning") }
	local began = world.game.Workspace:GetServerTimeNow()
	local lift, core, storm, struck = newCounter(0.003), newCounter(2.6 * COUNTS), 0, 0
	for frame = 1, 60 * 45 do
		-- Everyone clicks as fast as they can, only now and then not at all.
		if frame % 7 == 0 and frame % 1200 < 900 then
			for _, name in holders do
				struck += if shoot(world, people[name], Vector3.new(0, 0, 10)).Ok then 1 else 0
			end
		end
		if frame % 600 == 0 then
			run(world, people.owner, "smite all 0")
		end
		world:step(1 / 60)
		-- Requests take a moment too.
		local now = world.game.Workspace:GetServerTimeNow() - began
		local layers, channel, isStorm = 0, 0, false
		client:run(function()
			for _, instance in world.game.Workspace.CurrentCamera:GetChildren() do
				if instance.Name == names[2] then
					layers += instance.Brightness
				end
			end
			for _, base in world.game.Workspace:GetChildren() do
				if base.Name == names[1] or base.Name == names[2] then
					for _, beam in base:GetChildren() do
						if
							beam:IsA("Beam")
							and beam.Enabled
							and beam.Name == "Ribbon"
							and beam.Texture == ""
						then
							channel = math.max(channel, beam.Brightness)
							isStorm = isStorm or (base.Name == names[2] and beam.Brightness > 1.5)
						end
					end
				end
			end
		end)
		storm += if isStorm then 1 else 0
		lift.Add(now, layers)
		core.Add(now, channel)
	end
	Harness.note(
		`{struck} bolts of staffs in {math.round(world.game.Workspace:GetServerTimeNow() - began)} s, {#lift.Peaks} flashes of the picture, at most {lift.Most()} in a second; `
			.. `{#core.Peaks} of the channel, at most {core.Most()}; {storm} frames of the storm's own bolts`
	)
	assert(struck > 40, `only {struck} bolts were called`)
	assert(#lift.Peaks > 30 and #core.Peaks > 30, "nothing was measured")
	assert(lift.Most() <= MOST_FLASHES, `the picture flashed {lift.Most()} times in a second`)
	assert(core.Most() <= MOST_FLASHES, `bolts flashed {core.Most()} times in a second`)
	world:assertNoErrors()
end)

test("a crawler of the storm is one flash for the eyes, however its arms spread", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	local keystone = world.game.ReplicatedStorage.Keystone
	local Timeline = client:require(keystone.Shared.LightningTimeline)
	local Bolt, Glow, Path =
		client:require(keystone.Client.Effects.Lightning.Bolt),
		client:require(keystone.Client.Effects.Lightning.Glow),
		client:require(keystone.Client.Effects.Lightning.Path)
	local Pool, Tiers =
		client:require(keystone.Client.Effects.Lightning.Pool),
		client:require(keystone.Client.Effects.Lightning.Tiers)
	local New, Scope = client:require(keystone.Client.Core.New), client:require(keystone.Client.Core.Scope)
	local crawlers = {}
	for piece = 0, 200 do
		for _, flash in Timeline.plan(7, piece) do
			if flash.Kind == "crawler" and #crawlers < 12 then
				table.insert(crawlers, flash)
			end
		end
	end
	expect(#crawlers, 12, "the crawlers")
	client:run(function()
		local scope = Scope.new()
		local pool = Pool(scope, New(scope, "Part", { Anchored = true, Parent = world.game.Workspace }))
		local eye = Vector3.new(0, 20, 120)
		for index, flash in crawlers do
			local source = flash.Offset + Vector3.yAxis * Timeline.height(flash)
			pool:Clear()
			-- As the storm draws them.
			Bolt(pool, {
				Channels = Path.crawler(flash.Seed, source),
				Tier = if index % 2 == 0 then Tiers.All.low else Tiers.All.high,
				Seed = flash.Seed,
				Leader = flash.Strokes[1].At,
				Back = Glow.BACK,
				Eye = eye,
				Away = (source - eye).Magnitude,
				Along = function(part)
					return 0.75 * (1 - 0.8 * part)
				end,
				Thick = 0.7,
			})
			local glow = Glow.new(pool, flash, false, true)
			local core = newCounter(2.6 * COUNTS)
			for frame = 0, math.ceil(60 * (flash.Length + 0.2)) do
				glow(frame / 60, 1)
				local channel = 0
				for _, ribbon in pool.Used do
					local beam = ribbon.Beam
					if beam.Enabled and beam.Name == "Ribbon" and beam.Texture == "" then
						channel = math.max(channel, beam.Brightness)
					end
				end
				core.Add(frame / 60, channel)
			end
			expect(#core.Peaks, 1, `the flashes of crawler {index}`)
		end
		scope:Destroy()
	end)
	world:assertNoErrors()
end)

test("a device allows no more than three rises in a second, whatever it is sent", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	local keystone = world.game.ReplicatedStorage.Keystone
	local Flashes = client:require(keystone.Client.Effects.Lightning.Flashes)
	client:run(function()
		local claimed = {}
		for _, at in { 100, 100.4, 100.3, 100.9, 101, 101.05, 101.45, 102.4, 101.8, 102.1 } do
			if Flashes.Claim(at) then
				table.insert(claimed, at)
			end
		end
		table.sort(claimed)
		assert(#claimed >= 5, `only {#claimed} were allowed`)
		for index = 4, #claimed do
			assert(claimed[index] - claimed[index - 3] > 1, `there are four around {claimed[index]}`)
		end
		Flashes.Reserve(200, 200.4)
		for at, isTaken in
			{ [198.9] = false, [199.1] = true, [200.2] = true, [201.3] = true, [201.5] = false }
		do
			expect(Flashes.IsTaken(at), isTaken, `whether {at} is taken`)
		end
	end)
	-- Volleys that no server of Keystone would send.
	run(world, people.owner, "lightningtool")
	world:run(1)
	local push = keystone.Push
	lookAt(world, client, Vector3.new(0, 20, 120), Vector3.zero)
	for index = 1, 20 do
		push:FireClient(people.eve, "effectData", {
			Name = "Strike",
			Data = {
				Id = 1000 + index,
				At = world.game.Workspace:GetServerTimeNow() + 0.5 + index * 0.23,
				Bolts = { { Position = Vector3.zero, Normal = Vector3.yAxis, Seed = index } },
			},
		})
	end
	local lift = newCounter(0.003)
	for frame = 1, 360 do
		world:step(1 / 60)
		lift.Add(frame / 60, read(world, client).Lift)
	end
	assert(#lift.Peaks >= 2, "nothing was measured")
	assert(lift.Most() <= MOST_FLASHES, `it flashed {lift.Most()} times in a second`)
	world:assertNoErrors()
end)

test("with reduced motion or another show a bolt fades in slowly, and lights nothing", function()
	for _, why in { "motion", "disco 60" } do
		local world, people = start()
		local client = world:bootClient(people.eve)
		world:run(1)
		lookAt(world, client, Vector3.new(0, 20, 120), Vector3.new(0, 10, 0))
		if why == "motion" then
			client:set(world.game:GetService("GuiService"), "ReducedMotionEnabled", true)
		else
			run(world, people.owner, why)
		end
		run(world, people.owner, "smite bob,mod 10")
		local last, fastest, most = 0, 0, 0
		for _ = 1, 60 * 5 do
			world:step(1 / 60)
			local seen = read(world, client)
			expect(seen.Lights, 0, `the lights ({why})`)
			expect(seen.Lift, 0, `the light on the picture ({why})`)
			fastest = math.max(fastest, (seen.Core - last) * 60)
			last, most = seen.Core, math.max(most, seen.Core)
		end
		assert(most > 0.3, `nothing can be seen ({why})`)
		assert(fastest < 3, `it gets brighter by {fastest} a second ({why})`)
		expect(humanoid(people.bob).Health, 90, `the health ({why})`)
		world:assertNoErrors()
	end
end)

test("the orb goes dark after a bolt and charges again", function()
	local world, people = start()
	local client = world:bootClient(people.eve)
	world:run(1)
	local tool = arm(world, people.owner, people.owner)
	world:run(1)
	local light = tool.KeystoneOrb.KeystoneLight
	local usual = client:run(function()
		return light.Brightness
	end)
	shoot(world, people.owner, Vector3.new(10, 0, 40))
	local most, least = 0, math.huge
	for _ = 1, 40 do
		world:step(1 / 60)
		client:run(function()
			most, least = math.max(most, light.Brightness), math.min(least, light.Brightness)
		end)
	end
	assert(most > usual * 1.5, `it gets no brighter than {most}`)
	assert(least < usual * 0.3, `it gets no darker than {least}`)
	world:run(3)
	client:run(function()
		near(Vector3.new(light.Brightness, 0, 0), Vector3.new(usual, 0, 0), 0.01, "its light in the end")
	end)
	expect(light.Brightness, usual, "its light on the server")
	world:assertNoErrors()
end)

test("with hidden names it works as well, and nothing says what it is", function()
	local world, people = start({ hidden = true })
	local client = world:bootClient(people.bob)
	world:run(3)
	local tool = arm(world, people.owner, people.bob, "20")
	world:run(2)
	lookAt(world, client, Vector3.new(0, 30, 120), Vector3.zero)
	for _, instance in tool:GetDescendants() do
		assert(not string.find(instance.Name, "Keystone"), `something is called {instance.Name}`)
	end
	client:run(function()
		tool:Activate()
	end)
	local most, marks = 0, 0
	for _ = 1, 90 do
		world:step(1 / 60)
		local seen = read(world, client)
		most, marks = math.max(most, seen.Core), math.max(marks, #seen.Marks)
	end
	assert(most > 1.5, "no bolt can be seen")
	expect(marks, 1, "the marks")
	client:run(function()
		for _, instance in world.game.Workspace:GetDescendants() do
			assert(not string.find(instance.Name, "Keystone"), `something is called {instance.Name}`)
		end
	end)
	-- Without the staff, and the first bolt of a server, which has to bring what draws it.
	local other = start({ hidden = true })
	local others = other.game.Players:GetPlayers()
	local first = other:bootClient(others[4])
	other:run(3)
	lookAt(other, first, Vector3.new(0, 30, 120), Vector3.zero)
	run(other, others[1], "smite bob 10")
	most = 0
	for _ = 1, 120 do
		other:step(1 / 60)
		most = math.max(most, read(other, first).Core)
	end
	assert(most > 1.5, "the first bolt can't be seen")
	world:assertNoErrors()
	other:assertNoErrors()
end)

Harness.finish()
