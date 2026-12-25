--[[
	Character, movement, camera and fun commands, run through the real server. What the effects
	do on a player's own device is in Effects.spec.luau.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Sandbox = require("./Harness/Sandbox")

local Color3, Enum, Vector3 = Datatypes.Color3, Datatypes.Enum, Datatypes.Vector3
local test = Harness.test

local OWNER, MOD, BOB, ANN = 1, 20, 30, 31

type World = any

--- A server with an owner, a moderator and two ordinary players, all spawned.
local function start(options)
	options = options or {}
	options.configure = function(config)
		for _, role in config.Roles do
			if role.Id == "moderator" then
				role.Members.Users = { MOD }
			end
		end
		-- Tests send many commands in no time.
		config.Limits.CommandBurst = 1000
	end
	local world = Harness.new(options)
	if options.setup then
		options.setup(world.game, Sandbox.globals(world, world.server).Instance)
	end
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	local ann = world:addPlayer({ Name = "Ann", UserId = ANN })
	world:run(0.5)
	return world, owner, bob, ann
end

local function run(world: World, player, text: string)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	return last.Ok, last.Message
end

local function succeed(world: World, player, text: string, expected: string?)
	local ok, message = run(world, player, text)
	assert(ok, `"{text}" failed: {message}`)
	if expected then
		assert(message == expected, `"{text}" answered "{message}", not "{expected}"`)
	end
end

local function refuse(world: World, player, text: string, fragment: string)
	local ok, message = run(world, player, text)
	assert(not ok, `"{text}" should have been refused, but answered "{message}"`)
	assert(string.find(message, fragment, 1, true), `"{text}" was refused with "{message}"`)
end

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

--- Respawns a player outside of any command and waits for effects to come back.
local function respawn(world: World, player)
	world:await(function()
		player:LoadCharacterAsync()
	end)
	world:run(0.5)
end

local function humanoidOf(player)
	return player.Character:FindFirstChildOfClass("Humanoid")
end

local function rootOf(player)
	return player.Character.HumanoidRootPart
end

test("every character, movement, camera and fun command registers", function()
	local world, owner = start()
	local names = {}
	for _, name in
		{
			"respawn refresh kill damage heal health god ungod speed jumppower hipheight resetstats",
			"freeze thaw sit jump trip stun unstun size invisible visible forcefield unforcefield",
			"team become unbecome removehats",
			"fly unfly flyspeed noclip clip infinitejump uninfinitejump float unfloat",
			"view unview freecam unfreecam fov resetfov track untrack",
			"explode fire unfire smoke unsmoke sparkles unsparkles spin unspin light unlight emote unemote",
		}
	do
		for word in string.gmatch(name, "%S+") do
			table.insert(names, word)
		end
	end
	local hello = world:invokeRemote(owner, world.game.ReplicatedStorage.Keystone.Request, "hello")
	local known = {}
	for _, command in hello.Catalog.Commands do
		known[command.Name] = true
	end
	for _, name in names do
		assert(known[name], `{name} is missing`)
	end
	world:assertNoErrors()
end)

test("ordinary players can't use them, and staff can't use them upwards", function()
	local world, owner, bob = start()
	local mod = world:addPlayer({ Name = "Mia", UserId = MOD })
	world:run(0.5)
	for _, text in { "fly", "god", "kill Olga", "freecam", "explode Ann", "view Ann" } do
		refuse(world, bob, text, "There is no command")
	end
	for _, text in { "kill Olga", "freeze Olga", "speed Olga 5", "size Olga 0.3", "fly Olga" } do
		refuse(world, mod, text, "is not below your role")
	end
	refuse(world, mod, "explode Bob", "There is no command")
	succeed(world, mod, "view Olga")
	succeed(world, mod, "become Bob Olga")
	expect(humanoidOf(owner).Health, 100, "the owner's health")
	world:assertNoErrors()
end)

test("health commands", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	succeed(world, owner, "damage bob 30", "Took 30 health from Bob.")
	expect(humanoid.Health, 70, "health after damage")
	succeed(world, owner, "heal bob", "Healed Bob.")
	expect(humanoid.Health, 100, "health after healing")
	succeed(world, owner, "health bob 250", "Set the health of Bob to 250.")
	expect(humanoid.MaxHealth, 250, "maximum health")
	expect(humanoid.Health, 250, "health")
	refuse(world, owner, "health bob 0", "can't be lower than 1")
	refuse(world, owner, "damage bob -5", "can't be lower")

	succeed(world, owner, "god bob", "Gave Bob god mode.")
	humanoid:TakeDamage(1e9)
	assert(humanoid.Health > 0, "god mode should stop damage")
	refuse(world, owner, "damage bob 5", "god mode")
	succeed(world, owner, "ungod bob", "Removed god mode from Bob.")
	expect(humanoid.MaxHealth, 250, "maximum health after god mode")
	expect(humanoid.Health, 250, "health after god mode")
	refuse(world, owner, "ungod bob", "There is no god mode to remove from Bob.")

	succeed(world, owner, "god bob && kill bob", "Killed Bob.")
	expect(humanoid.Health, 0, "health after kill")
	refuse(world, owner, "heal bob", "Bob doesn't have a living character")
	world:run(6)
	expect(humanoidOf(bob).MaxHealth, math.huge, "god mode after respawning")
	world:assertNoErrors()
end)

test("people without a character are named, and the others still get it", function()
	local world, owner, bob, ann = start()
	humanoidOf(bob).Health = 0
	world:run(0.1)
	succeed(world, owner, "speed bob,ann 40", "Set the walking speed of Ann to 40.")
	expect(humanoidOf(ann).WalkSpeed, 40, "Ann's speed")
	world:run(0.1)
	local told = false
	for _, entry in world.traffic do
		local payload = entry.arguments[2]
		if entry.player == "Olga" and entry.arguments[1] == "toast" then
			told = told or payload.Text == "Bob doesn't have a living character right now."
		end
	end
	assert(told, "the executor should hear about Bob")
	world:assertNoErrors()
end)

test("speed, jump power and hip height last until resetstats", function()
	local world, owner, bob = start()
	local before = humanoidOf(bob)
	local speed, power, height = before.WalkSpeed, before.JumpPower, before.HipHeight
	before.UseJumpPower = false
	succeed(world, owner, "speed bob 50 && speed bob 60 && jumppower bob 120 && hipheight bob 8")
	expect(before.WalkSpeed, 60, "speed")
	expect(before.JumpPower, 120, "jump power")
	expect(before.UseJumpPower, true, "UseJumpPower")
	expect(before.HipHeight, 8, "hip height")

	respawn(world, bob)
	local after = humanoidOf(bob)
	assert(after ~= before, "there should be a new character")
	expect(after.WalkSpeed, 60, "speed after respawning")
	expect(after.JumpPower, 120, "jump power after respawning")
	expect(after.HipHeight, 8, "hip height after respawning")

	succeed(world, owner, "resetstats bob", "Reset the stats of Bob.")
	expect(after.WalkSpeed, speed, "speed after reset")
	expect(after.JumpPower, power, "jump power after reset")
	expect(after.HipHeight, height, "hip height after reset")
	refuse(world, owner, "resetstats bob", "Nothing was changed for Bob.")
	refuse(world, owner, "speed bob nan", "needs a number")
	refuse(world, owner, "speed bob 1e9", "needs a number")
	refuse(world, owner, "speed bob 9999", "can't be higher than 500")
	world:assertNoErrors()
end)

test("resetstats undoes the size as well, in whichever order things were set", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	local normal = humanoid.HipHeight
	for _, line in { "hipheight bob 10 && size bob 2", "size bob 2 && hipheight bob 10", "size bob 0.5" } do
		succeed(world, owner, `{line} && resetstats bob`)
		assert(math.abs(humanoid.HipHeight - normal) < 1e-3, `{line}: hip height {humanoid.HipHeight}`)
		assert(math.abs(bob.Character:GetScale() - 1) < 1e-3, `{line}: size {bob.Character:GetScale()}`)
	end
	refuse(world, owner, "resetstats bob", "")
	world:assertNoErrors()
end)

test("resetstats leaves alone what the experience has set meanwhile", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	-- Held before a round, and let go while staff had set something else.
	humanoid.WalkSpeed, humanoid.JumpPower, humanoid.HipHeight = 0, 0, 1
	succeed(world, owner, "speed bob 50 && jumppower bob 120 && hipheight bob 8 && size bob 2")
	humanoid.WalkSpeed, humanoid.JumpPower, humanoid.HipHeight = 16, 50, 2.5
	bob.Character:ScaleTo(1.5)
	humanoid.HipHeight = 3
	succeed(world, owner, "resetstats bob", "Reset the stats of Bob.")
	local now =
		`speed {humanoid.WalkSpeed}, power {humanoid.JumpPower}, hip height {humanoid.HipHeight}, size {bob.Character:GetScale()}`
	expect(now, "speed 16, power 50, hip height 3, size 1.5", "what they have")

	-- What it set between two commands is what the second one goes back to.
	succeed(world, owner, "speed bob 50")
	humanoid.WalkSpeed = 20
	succeed(world, owner, "speed bob 60 && resetstats bob")
	expect(humanoid.WalkSpeed, 20, "speed after a second command")
	world:assertNoErrors()
end)

test("resetstats puts the hip height back, whether or not a new size changed it", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	local usual = humanoid.HipHeight
	succeed(world, owner, "hipheight bob 8 && size bob 2")
	assert(math.abs(humanoid.HipHeight - 16) < 0.01, "the size changes it here")
	succeed(world, owner, "resetstats bob")
	assert(math.abs(humanoid.HipHeight - usual) < 0.01, `it is {humanoid.HipHeight}, not {usual}`)

	-- As with a character that keeps its height.
	succeed(world, owner, "hipheight bob 8")
	bob.Character:ScaleTo(2)
	humanoid.HipHeight = 8
	succeed(world, owner, "resetstats bob")
	assert(math.abs(humanoid.HipHeight - usual) < 0.01, `it is {humanoid.HipHeight}, not {usual}`)
	world:assertNoErrors()
end)

test("ungod leaves alone what the experience has set meanwhile", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	succeed(world, owner, "god bob")
	humanoid.MaxHealth = 200
	humanoid.Health = 150
	succeed(world, owner, "ungod bob")
	expect(humanoid.MaxHealth, 200, "maximum health")
	expect(humanoid.Health, 150, "health")
	succeed(world, owner, "god bob")
	humanoid.MaxHealth = 80
	succeed(world, owner, "ungod bob")
	expect(humanoid.MaxHealth, 80, "maximum health")
	assert(humanoid.Health <= 80, `{humanoid.Health} of 80 health`)
	world:assertNoErrors()
end)

test("the end of a spin leaves alone what the experience has set meanwhile", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	humanoid.AutoRotate = false
	succeed(world, owner, "spin bob 2")
	humanoid.AutoRotate = true
	succeed(world, owner, "unspin bob")
	expect(humanoid.AutoRotate, true, "whether they turn by themselves")
	world:assertNoErrors()
end)

test("visible leaves alone what the experience has set meanwhile", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	bob.Character.LeftHand.Transparency = 1
	succeed(world, owner, "invisible bob")
	bob.Character.LeftHand.Transparency = 0.5
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Subject
	succeed(world, owner, "visible bob")
	expect(bob.Character.LeftHand.Transparency, 0.5, "transparency")
	expect(humanoid.DisplayDistanceType, Enum.HumanoidDisplayDistanceType.Subject, "the name display")
	world:assertNoErrors()
end)

test("thawing doesn't let go of those whom the experience holds, unless it did meanwhile", function()
	local world, owner, bob = start()
	local root = rootOf(bob)
	root.Anchored = true
	succeed(world, owner, "freeze bob && freeze bob")
	world:run(0.5)
	succeed(world, owner, "thaw bob")
	expect(root.Anchored, true, "anchored after thawing somebody whom the experience holds")

	-- Its countdown ends while they are frozen.
	succeed(world, owner, "freeze bob")
	world:run(0.3)
	root.Anchored = false
	world:run(0.3)
	expect(root.Anchored, true, "anchored while frozen")
	succeed(world, owner, "thaw bob")
	expect(root.Anchored, false, "anchored after the experience let go and staff did")
	world:run(0.5)
	expect(root.Anchored, false, "anchored a moment later")

	-- A new body is nobody's until the experience holds it as well.
	root.Anchored = true
	succeed(world, owner, "freeze bob")
	respawn(world, bob)
	expect(rootOf(bob).Anchored, true, "the new body while frozen")
	succeed(world, owner, "thaw bob")
	expect(rootOf(bob).Anchored, false, "the new body after thawing")
	world:assertNoErrors()
end)

test("freezing takes people out of vehicles and survives respawning", function()
	local world, owner, bob = start({
		setup = function(game, Instance)
			local seat = Instance.new("Seat")
			seat.Parent = game.Workspace
		end,
	})
	local seat = world.game.Workspace.Seat
	seat:Sit(humanoidOf(bob))
	assert(seat.Occupant, "Bob should be sitting")
	succeed(world, owner, "freeze bob", "Froze Bob.")
	expect(seat.Occupant, nil, "the seat's occupant")
	assert(not seat:FindFirstChild("SeatWeld"), "the seat weld should be gone")
	expect(rootOf(bob).Anchored, true, "anchored")
	expect(seat.Anchored, false, "the seat being anchored")
	respawn(world, bob)
	expect(rootOf(bob).Anchored, true, "anchored after respawning")
	succeed(world, owner, "unfreeze bob", "Removed freeze from Bob.")
	expect(rootOf(bob).Anchored, false, "anchored after thawing")
	respawn(world, bob)
	expect(rootOf(bob).Anchored, false, "anchored after thawing and respawning")
	world:assertNoErrors()
end)

test("a frozen player can't get away, and only Keystone moves them", function()
	local world, owner, bob = start()
	succeed(world, owner, "freeze bob", "Froze Bob.")
	local root = rootOf(bob)
	local at = root.Position
	-- Everything a changed client could get through: the anchor, the place, a turn, a position that isn't one.
	for _, change in
		{
			function()
				root.Anchored = false
			end,
			function()
				root.Anchored = false
				root.CFrame += Vector3.new(0, 200, 0)
			end,
			function()
				root.CFrame *= world:env().CFrame.Angles(0, math.pi, 0)
			end,
			function()
				root.CFrame = world:env().CFrame.new(0 / 0, 0, 0)
			end,
		}
	do
		local look = root.CFrame.LookVector
		change()
		world:run(0.05)
		expect(root.Anchored, true, "anchored")
		assert((root.Position - at).Magnitude < 0.01, `{(root.Position - at).Magnitude} studs away`)
		assert(root.CFrame.LookVector:Dot(look) > 0.99, "turned")
	end
	-- The place is sent again and again, or a device that changed it would keep its own.
	local sent = 0
	root:GetPropertyChangedSignal("CFrame"):Connect(function()
		sent += 1
	end)
	world:run(1)
	assert(sent >= 8 and sent <= 14, `sent {sent} times in a second`)

	-- An arm that was taken off is held as well.
	local arm
	for _, part in bob.Character:GetChildren() do
		if part:IsA("BasePart") and part ~= root then
			arm = part
			break
		end
	end
	if arm then
		for _, joint in bob.Character:GetDescendants() do
			if joint:IsA("JointInstance") and (joint.Part0 == arm or joint.Part1 == arm) then
				joint:Destroy()
			end
		end
		world:run(0.3)
		assert(arm.Anchored or arm.AssemblyRootPart == root.AssemblyRootPart, "the arm is loose")
	end

	-- Staff can still bring them, and they are held there.
	succeed(world, owner, "bring bob")
	local there = root.Position
	assert((there - at).Magnitude > 1, "not brought")
	world:run(0.5)
	assert((root.Position - there).Magnitude < 0.01, "pulled back from where they were brought")
	succeed(world, owner, "unfreeze bob", "Removed freeze from Bob.")
	expect(root.Anchored, false, "after thawing")
	root.CFrame += Vector3.new(20, 0, 0)
	world:run(0.5)
	assert((root.Position - there).Magnitude > 10, "still held after thawing")
	world:assertNoErrors()
end)

test("posture commands", function()
	local world, owner, bob = start()
	local humanoid = humanoidOf(bob)
	succeed(world, owner, "sit bob", "Made Bob sit down.")
	expect(humanoid:GetState(), Enum.HumanoidStateType.Seated, "state")
	succeed(world, owner, "jump bob", "Made Bob jump.")
	expect(humanoid:GetState(), Enum.HumanoidStateType.Jumping, "state")
	succeed(world, owner, "fly bob && stun bob", "Stunned Bob.")
	expect(humanoid.PlatformStand, true, "PlatformStand")
	expect(bob:GetAttribute("Keystone_Fly"), nil, "flight while stunned")
	succeed(world, owner, "unstun bob", "Removed stun from Bob.")
	expect(humanoid.PlatformStand, false, "PlatformStand")
	succeed(world, owner, "trip bob", "Tripped Bob.")
	expect(bob:GetAttribute("Keystone_Trip"), true, "the trip effect")
	world:run(3)
	expect(bob:GetAttribute("Keystone_Trip"), nil, "the trip effect afterwards")
	-- The second fall lasts as long as the first.
	succeed(world, owner, "trip bob")
	world:run(2)
	succeed(world, owner, "trip bob")
	world:run(2)
	expect(bob:GetAttribute("Keystone_Trip"), true, "the trip effect 2 s after falling again")
	world:run(1)
	expect(bob:GetAttribute("Keystone_Trip"), nil, "the trip effect after the second fall")
	world:assertNoErrors()
end)

test("size keeps the feet on the ground and goes back", function()
	local world, owner, bob = start()
	local character = bob.Character
	local feet = character.LeftFoot.Position.Y - character.LeftFoot.Size.Y / 2
	succeed(world, owner, "size bob 5", "Set the size of Bob to 5.")
	expect(character:GetScale(), 5, "scale")
	local now = character.LeftFoot.Position.Y - character.LeftFoot.Size.Y / 2
	assert(now >= feet - 0.6, `the feet went from {feet} to {now}`)
	succeed(world, owner, "size bob 0.5")
	expect(character:GetScale(), 0.5, "scale")
	respawn(world, bob)
	expect(bob.Character:GetScale(), 0.5, "scale after respawning")
	succeed(world, owner, "size bob 1", "Set the size of Bob to 1.")
	expect(bob.Character:GetScale(), 1, "scale after going back")
	refuse(world, owner, "size bob 6", "can't be higher than 5")
	refuse(world, owner, "size bob 0.1", "can't be lower than 0.3")
	world:assertNoErrors()
end)

test("invisibility covers everything and restores what was there", function()
	local world, owner, bob = start({
		setup = function(game, Instance)
			local tool = Instance.new("Tool")
			tool.Name = "Sword"
			local handle = Instance.new("Part")
			handle.Name = "Handle"
			handle.Transparency = 0.25
			handle.Parent = tool
			tool.Parent = game.StarterPack
		end,
	})
	local character = bob.Character
	character.LeftHand.Transparency = 0.5
	local before = {}
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			before[instance] = instance.Transparency
		end
	end
	local shown = humanoidOf(bob).DisplayDistanceType

	succeed(world, owner, "invisible bob", "Made Bob invisible.")
	local sword = bob.Backpack.Sword
	humanoidOf(bob):EquipTool(sword)
	world:run(0.1)
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			expect(instance.Transparency, 1, `the transparency of {instance.Name}`)
		end
	end
	expect(humanoidOf(bob).DisplayDistanceType, Enum.HumanoidDisplayDistanceType.None, "the name display")

	humanoidOf(bob):UnequipTools()
	world:run(0.1)
	expect(sword.Handle.Transparency, 0.25, "the transparency of a tool that was put away")

	succeed(world, owner, "visible bob", "Removed invisibility from Bob.")
	for instance, transparency in before do
		expect(instance.Transparency, transparency, `the transparency of {instance.Name}`)
	end
	expect(humanoidOf(bob).DisplayDistanceType, shown, "the name display")
	world:assertNoErrors()
end)

test("force fields, teams and accessories", function()
	local world, owner, bob = start({
		setup = function(game, Instance)
			local team = Instance.new("Team")
			team.Name = "Red Team"
			team.TeamColor = Datatypes.BrickColor.new("Bright red")
			team.AutoAssignable = false
			team.Parent = game.Teams
		end,
	})
	succeed(world, owner, "ff bob", "Gave Bob a force field.")
	assert(bob.Character:FindFirstChildOfClass("ForceField"), "there should be a force field")
	succeed(world, owner, "unff bob", "Removed force field from Bob.")
	assert(not bob.Character:FindFirstChildOfClass("ForceField"), "the force field should be gone")

	succeed(world, owner, "team bob red", "Moved Bob to Red Team.")
	expect(bob.Team, world.game.Teams["Red Team"], "the team")

	assert(bob.Character:FindFirstChildOfClass("Accessory"), "Bob should start with hair")
	succeed(world, owner, "removehats bob", "Removed the accessories of Bob.")
	assert(not bob.Character:FindFirstChildOfClass("Accessory"), "no accessory should be left")
	world:assertNoErrors()
end)

test("become borrows an avatar and gives the own one back", function()
	local world, owner, bob = start({ users = { { Name = "Carl", UserId = 900 } } })
	local function shirt()
		return humanoidOf(bob):GetAppliedDescription().Shirt
	end
	local own = shirt()
	local carl = world:await(function()
		return world.game.Players:GetHumanoidDescriptionFromUserIdAsync(900).Shirt
	end)
	local anns = world:await(function()
		return world.game.Players:GetHumanoidDescriptionFromUserIdAsync(ANN).Shirt
	end)
	assert(own ~= carl and own ~= anns and carl ~= anns, "the avatars should differ")

	succeed(world, owner, "become bob Carl", "Gave Bob the avatar of Carl.")
	world:run(0.5)
	expect(shirt(), carl, "the shirt")

	succeed(world, owner, "size bob 2 && become bob carl")
	world:run(0.5)
	expect(bob.Character:GetScale(), 2, "the scale after changing avatars")
	succeed(world, owner, "size bob 1")

	-- A second avatar while wearing the first must not make the first one the "own" avatar.
	succeed(world, owner, "become bob ann")
	world:run(0.5)
	expect(shirt(), anns, "the shirt")
	respawn(world, bob)
	expect(shirt(), anns, "the shirt after respawning")
	succeed(world, owner, "unbecome bob", "Removed borrowed avatar from Bob.")
	world:run(0.5)
	expect(shirt(), own, "the shirt after unbecome")
	refuse(world, owner, "become bob nosuchuser", "There is no user")
	world:assertNoErrors()
end)

test("refresh keeps the place and the tools", function()
	local world, owner, bob = start({
		setup = function(game, Instance)
			local tool = Instance.new("Tool")
			tool.Name = "Sword"
			tool.Parent = game.StarterPack
		end,
	})
	local extra = Sandbox.globals(world, world.server).Instance.new("Tool")
	extra.Name = "Map"
	extra.Parent = bob.Backpack
	local sword = bob.Backpack.Sword
	humanoidOf(bob):EquipTool(sword)
	local spot = Datatypes.CFrame.new(120, 30, -40)
	bob.Character:PivotTo(spot)
	local old = bob.Character

	succeed(world, owner, "refresh bob", "Refreshed Bob.")
	world:run(1)
	assert(bob.Character ~= old, "there should be a new character")
	assert((bob.Character:GetPivot().Position - spot.Position).Magnitude < 0.1, "Bob should be where he was")
	expect(#bob.Backpack:GetChildren(), 2, "the number of tools")
	expect(sword.Parent, bob.Backpack, "the sword's place")
	expect(extra.Parent, bob.Backpack, "the map's place")

	-- Two at once must not lose the tools.
	run(world, owner, "refresh bob && refresh bob")
	world:run(1)
	expect(#bob.Backpack:GetChildren(), 2, "the number of tools after refreshing twice")

	succeed(world, owner, "respawn bob", "Respawned Bob.")
	world:run(1)
	expect(#bob.Backpack:GetChildren(), 1, "the number of tools after a respawn")
	world:assertNoErrors()
end)

test("movement effects can only come from the server", function()
	local world, owner, bob = start()
	succeed(world, owner, "fly bob 80", "Gave Bob flight at 80 studs per second.")
	expect(bob:GetAttribute("Keystone_Fly"), true, "the flight attribute")
	respawn(world, bob)
	expect(bob:GetAttribute("Keystone_Fly"), true, "the flight attribute after respawning")
	succeed(world, owner, "flyspeed bob 120", "Set the flying speed of Bob to 120 studs per second.")
	refuse(world, owner, "flyspeed me 120", "Flight isn't on for Olga")
	refuse(world, owner, "fly bob 4000", "can't be higher than 3000")
	succeed(world, owner, "float bob", "Gave Bob float.")
	expect(bob:GetAttribute("Keystone_Fly"), nil, "flight while floating")
	succeed(world, owner, "fly bob")
	expect(bob:GetAttribute("Keystone_Float"), nil, "float while flying")
	succeed(world, owner, "noclip bob && infinitejump bob && clip bob && uninfinitejump bob && unfly bob")
	refuse(world, owner, "unfly bob", "There is no flight to remove from Bob.")
	refuse(world, owner, "unfly", "There is no flight to remove from Olga.")
	world:assertNoErrors()
end)

test("camera commands act on the person using them", function()
	local world, owner, bob = start()
	refuse(world, owner, "view me", "Choose someone else")
	refuse(world, owner, "unview", "You aren't viewing anyone.")
	local Effects = world:require(world.game.ServerScriptService.Keystone.Server.Effects)
	succeed(world, owner, "view bob", "Viewing Bob. Use unview to go back.")
	expect(Effects.Has(owner, "View"), true, "the view effect")
	expect(owner:GetAttribute("Keystone_View"), nil, "what everyone can see of it")
	succeed(world, owner, "freecam")
	expect(Effects.Has(owner, "View"), false, "view during freecam")
	succeed(world, owner, "view bob")
	expect(owner:GetAttribute("Keystone_Freecam"), nil, "freecam during view")

	world:removePlayer(bob)
	world:run(0.1)
	expect(Effects.Has(owner, "View"), false, "view after the player left")
	refuse(world, owner, "unview", "You aren't viewing anyone.")

	succeed(world, owner, "fov 100 && resetfov", "Reset your field of view.")
	refuse(world, owner, "fov 500", "can't be higher than 120")
	refuse(world, owner, "track me", "You can't track yourself")
	succeed(world, owner, "track all", "Tracking Ann, and whoever joins. Use untrack to stop.")
	succeed(world, owner, "untrack", "Stopped tracking.")
	world:assertNoErrors()
end)

test("viewing keeps the area around the player loaded when streaming", function()
	local world, owner, bob = start({
		setup = function(game)
			Instances.record(game.Workspace).props.StreamingEnabled = true
		end,
	})
	succeed(world, owner, "view bob")
	world:run(0.1)
	expect(world:replicationFocuses(owner)[1], rootOf(bob), "the added focus")
	respawn(world, bob)
	expect(#world:replicationFocuses(owner), 1, "the number of focuses after a respawn")
	expect(world:replicationFocuses(owner)[1], rootOf(bob), "the focus after a respawn")
	succeed(world, owner, "unview")
	expect(#world:replicationFocuses(owner), 0, "the number of focuses afterwards")
	world:assertNoErrors()
end)

test("explode only harms its targets", function()
	local world, owner, bob, ann = start()
	ann.Character:PivotTo(bob.Character:GetPivot())
	local explosions = {}
	world.game.Workspace.ChildAdded:Connect(function(child)
		if child:IsA("Explosion") then
			table.insert(explosions, child)
		end
	end)
	succeed(world, owner, "explode bob", "Blew up Bob.")
	world:run(0.1)
	expect(#explosions, 1, "the number of explosions")
	expect(explosions[1].BlastPressure, 0, "the blast pressure")
	expect(explosions[1].DestroyJointRadiusPercent, 0, "the joint radius")
	expect(explosions[1].ExplosionType, Enum.ExplosionType.NoCraters, "the explosion type")
	expect(humanoidOf(bob).Health, 0, "Bob's health")
	expect(humanoidOf(ann).Health, 100, "Ann's health")
	world:assertNoErrors()
end)

test("attached effects come and go", function()
	local world, owner, bob = start()
	for name, class in { fire = "Fire", smoke = "Smoke", sparkles = "Sparkles", light = "PointLight" } do
		succeed(world, owner, `{name} bob && {name} bob`)
		local count = 0
		for _, child in rootOf(bob):GetChildren() do
			count += if child:IsA(class) then 1 else 0
		end
		expect(count, 1, `the number of {class}`)
		succeed(world, owner, `un{name} bob`, `Removed {name} from Bob.`)
		assert(not rootOf(bob):FindFirstChildOfClass(class), `{class} should be gone`)
	end
	succeed(world, owner, "light bob #102030", "Gave Bob a light.")
	expect(rootOf(bob).KeystoneLight.Color, Color3.fromRGB(16, 32, 48), "the light's colour")

	succeed(world, owner, "spin bob 2", "Made Bob spin.")
	local spin = rootOf(bob).KeystoneSpin:FindFirstChildOfClass("AngularVelocity")
	assert(math.abs(spin.AngularVelocity.Y - 4 * math.pi) < 1e-4, `the spin is {spin.AngularVelocity.Y}`)
	expect(spin.Attachment0, rootOf(bob).KeystoneSpin, "the attachment")
	expect(humanoidOf(bob).AutoRotate, false, "AutoRotate")
	succeed(world, owner, "unspin bob", "Removed spin from Bob.")
	expect(humanoidOf(bob).AutoRotate, true, "AutoRotate afterwards")
	assert(not rootOf(bob):FindFirstChild("KeystoneSpin"), "the spin should be gone")
	world:assertNoErrors()
end)

test("emotes end on their own, on request, and give way to new ones", function()
	local world, owner, bob = start()
	local function playing()
		return humanoidOf(bob):FindFirstChildOfClass("Animator"):GetPlayingAnimationTracks()
	end
	succeed(world, owner, "emote bob dance", "Made Bob do the dance emote.")
	world:run(3)
	expect(#playing(), 1, "the number of animations while dancing")
	succeed(world, owner, "emote bob wave")
	expect(#playing(), 1, "the number of animations while waving")
	expect(playing()[1].Animation.AnimationId, "rbxassetid://507770239", "the animation")
	expect(bob:GetAttribute("Keystone_Emote"), true, "the emote while waving")
	world:run(3)
	expect(#playing(), 0, "the number of animations after waving")
	expect(bob:GetAttribute("Keystone_Emote"), nil, "the emote after waving")
	succeed(world, owner, "emote bob dance2 && unemote bob", "Removed emote from Bob.")
	expect(#playing(), 0, "the number of animations after unemote")
	refuse(world, owner, "emote bob backflip", "needs to be one of")
	succeed(world, owner, "emote bob dance")
	bob.Character:PivotTo(bob.Character:GetPivot() + Vector3.new(4, 0, 0))
	world:run(0.5)
	expect(#playing(), 0, "the number of animations after walking away")
	succeed(world, owner, "emote bob dance3")
	respawn(world, bob)
	expect(bob:GetAttribute("Keystone_Emote"), nil, "the emote after a respawn")
	world:assertNoErrors()
end)

Harness.finish()
