--!nocheck
--[[
	Shared/SoundList, Client/Sounds and what uses them. The harness makes no sound: these check which ones play, when,
	where, how loud and how many at once, that a missing one does no harm, and that nothing is left over. How it
	sounds has to be heard in Studio.
]]

local fs = require("@lune/fs")

local Harness = require("./Harness")

local CFrame, Vector3 = Harness.types.CFrame, Harness.types.Vector3
local test = Harness.test

local OWNER, BOB = 1, 30

local function expect(actual, expected, what)
	if actual ~= expected then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function near(actual, expected, tolerance, what)
	if math.abs(actual - expected) > tolerance then
		error(`{what} is {actual}, not {expected}`, 2)
	end
end

local function content(name, list)
	return `rbxassetid://{string.format("%d", list.ByName[name].Files[1].Id)}`
end

--- A server with an owner and Bob, whose device is looked at.
local function start(options)
	options = options or {}
	local world = Harness.new({
		creatorId = OWNER,
		datastores = options.datastores,
		configure = function(config)
			config.Limits.CommandBurst = 1000
			config.Commands.nuke = { Cooldown = 0 }
			if options.configure then
				options.configure(config)
			end
		end,
	})
	world:bootServer()
	for _, id in options.missing or {} do
		world.missingContent[id] = true
	end
	local owner = world:addPlayer({ Name = "Olive", UserId = OWNER })
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	world:run(0.5)
	local client = world:bootClient(bob)
	world:run(1)
	local keystone = world.game.ReplicatedStorage.Keystone
	return {
		world = world,
		owner = owner,
		bob = bob,
		client = client,
		list = client:require(keystone.Shared.SoundList),
		sounds = client:require(keystone.Client.Sounds),
	}
end

local function run(here, player, text)
	local response =
		here.world:invokeRemote(player, here.world.game.ReplicatedStorage.Keystone.Request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
	return last.Message
end

--- The names in the list of sounds by those that they have in this world.
local function readable(here)
	local list = {}
	for _, entry in here.list.List do
		list[Harness.nameOf(here.world, `Keystone{entry.Name}`)] = entry.Name
	end
	return list
end

--- Everything of Keystone that is playing on Bob's device, by name.
local function heard(here)
	local known = readable(here)
	return here.client:run(function()
		local found = {}
		for _, root in { here.world.game.SoundService, here.world.game.Workspace } do
			for _, sound in root:GetDescendants() do
				if sound:IsA("Sound") and sound.Playing and known[sound.Name] then
					local name = known[sound.Name]
					found[name] = found[name] or {}
					table.insert(found[name], sound)
				end
			end
		end
		return found
	end)
end

--- The names of what is playing, in order.
local function names(here)
	local list = {}
	for name, sounds in heard(here) do
		table.insert(list, if #sounds > 1 then `{name} x{#sounds}` else name)
	end
	table.sort(list)
	return table.concat(list, " ")
end

--- How many sounds started on Bob's device within some seconds, by name.
local function starts(here, seconds)
	local seen, number = {}, {}
	for _ = 1, seconds * 20 do
		here.world:run(0.05)
		for name, sounds in heard(here) do
			for _, sound in sounds do
				if not seen[sound] then
					seen[sound] = true
					number[name] = (number[name] or 0) + 1
				end
			end
		end
	end
	return number
end

--- Counts the sounds that exist on Bob's device, without those kept ready.
local function count(here)
	local known = readable(here)
	return here.client:run(function()
		local number = 0
		for _, root in { here.world.game.SoundService, here.world.game.Workspace } do
			for _, sound in root:GetDescendants() do
				if sound:IsA("Sound") and known[sound.Name] then
					number += 1
				end
			end
		end
		return number
	end)
end

local function look(here, position)
	here.client:run(function()
		local camera = here.world.game.Workspace.CurrentCamera
		camera.CameraType = Harness.types.Enum.CameraType.Scriptable
		camera.CFrame = CFrame.new(position)
	end)
end

---------------------------------------------------------------------------------------------- the list

test("every sound has a name of its own, and docs/SOUNDS.md lists it with its ID", function()
	local here = start()
	local guide = fs.readFile("docs/SOUNDS.md")
	local seen = {}
	for _, entry in here.list.List do
		assert(not seen[entry.Name], `{entry.Name} is there twice`)
		seen[entry.Name] = true
		local row = string.match(guide, `\n(| {entry.Name} |[^\n]*)`)
		assert(row, `docs/SOUNDS.md lacks {entry.Name}`)
		for _, file in entry.Files do
			local id = string.format("%d", file.Id)
			assert(file.Id > 0 and file.Id % 1 == 0, `{entry.Name} has a wrong ID`)
			assert(string.find(row, id, 1, true), `docs/SOUNDS.md lacks {id} for {entry.Name}`)
		end
		expect(entry.Near == nil, entry.Far == nil, `whether {entry.Name} has only one distance`)
		assert(entry.Volume > 0 and entry.Volume <= 2, `{entry.Name} is too loud`)
		if entry.Group == "Interface" then
			assert(entry.Volume <= 0.3, `{entry.Name} is too loud for the interface`)
		end
	end
	for name in string.gmatch(guide, "\n| (%u%w+) | [^|]+ | %d") do
		assert(seen[name], `docs/SOUNDS.md has {name}, which doesn't exist`)
	end
end)

---------------------------------------------------------------------------------------------- playing

test("an announcement, a notice, a warning and a poll each have one sound, for those concerned", function()
	local here = start()
	expect(count(here), 0, "the number of sounds at first")
	run(here, here.owner, "announce Hello")
	here.world:run(0.2)
	expect(names(here), "Announcement", "what is heard")
	local sound = heard(here).Announcement[1]
	expect(sound.SoundId, content("Announcement", here.list), "its content")
	expect(sound.SoundGroup, here.world.game.SoundService:FindFirstChild("KeystoneSounds"), "its group")
	assert(
		sound.SoundGroup:FindFirstChildOfClass("CompressorSoundEffect"),
		"nothing holds back what is too loud"
	)
	near(sound.Volume, 0.25, 1e-3, "its volume")
	here.world:run(21)
	expect(count(here), 0, "the number of sounds after it")
	here.world:run(60)
	run(here, here.owner, "message bob Hi")
	here.world:run(0.2)
	expect(names(here), "Message", "what is heard with a notice")
	here.world:run(21)
	run(here, here.owner, "warn bob Too loud")
	here.world:run(0.3)
	expect(names(here), "Warning", "what is heard with a warning")
	here.world:run(60)
	run(here, here.owner, "poll Shall we?")
	here.world:run(0.2)
	expect(names(here), "Poll", "what is heard with a poll")
	here.world:run(5)
	run(here, here.bob, "vote 1")
	here.world:run(1)
	expect(count(here), 0, "the number of sounds after a vote")
	here.world:assertNoErrors()
end)

test("a countdown ticks in its last ten seconds and rings at the end", function()
	local here = start()
	run(here, here.owner, "countdown 12")
	here.world:run(1.5)
	expect(count(here), 0, "the number of sounds in the beginning")
	local ticks, was = 0, nil
	for _ = 1, 110 do
		here.world:run(0.1)
		local tick = heard(here).CountdownTick
		if tick and tick[#tick] ~= was then
			ticks += 1
			was = tick[#tick]
		end
		if heard(here).CountdownEnd then
			break
		end
	end
	expect(ticks, 10, "the number of ticks")
	assert(heard(here).CountdownEnd, "it doesn't ring")
	here.world:run(5)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

test("one command is heard once from the nearest place, later from far away, and not beyond", function()
	local here = start()
	here.owner.Character:PivotTo(CFrame.new(40, 3, 0))
	here.bob.Character:PivotTo(CFrame.new(10, 3, 0))
	look(here, Vector3.new(0, 3, 0))
	run(here, here.owner, "explode all")
	here.world:run(0.2)
	expect(names(here), "Explode", "what is heard")
	local sound = heard(here).Explode[1]
	near(sound.Parent.WorldPosition.X, 10, 1, "where it comes from")
	expect(sound.RollOffMaxDistance, 200, "how far it is heard")
	here.world:run(4)
	expect(count(here), 0, "the number of sounds after it")

	here.world:run(6)
	look(here, Vector3.new(0, 3, 500))
	run(here, here.owner, "explode me")
	here.world:run(1)
	expect(count(here), 0, "the number of sounds from 500 studs away")

	look(here, Vector3.new(0, 0, 0))
	here.client:run(function()
		here.sounds.Play("FireworkBreakBig", { Place = Vector3.new(480, 0, 0), Travels = true })
	end)
	here.world:run(0.3)
	expect(names(here), "", "what is heard before it has arrived")
	here.world:run(0.2)
	expect(names(here), "FireworkBreakBig", "what is heard then")
	here.world:assertNoErrors()
end)

test("the engine of a rocket stops at the top, and invisible people make no sound", function()
	local here = start()
	here.world.soundLengths[content("Rocket", here.list)] = 60
	run(here, here.owner, "rocket bob")
	here.world:run(0.5)
	expect(names(here), "Rocket", "what is heard on the way up")
	expect(heard(here).Rocket[1].Parent.Name, "HumanoidRootPart", "where it comes from")
	here.world:run(12)
	expect(count(here), 0, "the number of sounds after it")
	run(here, here.owner, "jail bob")
	here.world:run(0.3)
	expect(names(here), "Jail", "what is heard in jail")
	here.world:run(5)
	run(here, here.owner, "unjail bob")
	here.world:run(0.3)
	expect(names(here), "Unjail", "what is heard after it")
	here.world:run(5)
	run(here, here.owner, "invisible bob")
	run(here, here.owner, "launch bob")
	here.world:run(0.3)
	expect(count(here), 0, "the number of sounds of somebody invisible")
	here.world:assertNoErrors()
end)

test("a rocket that is cut short is silent, and many of them end with one message", function()
	local here = start()
	here.world.soundLengths[content("Rocket", here.list)] = 60
	run(here, here.owner, "rocket bob")
	here.world:run(0.4)
	expect(names(here), "Rocket", "what is heard on the way up")
	run(here, here.owner, "fly bob")
	here.world:run(0.6)
	expect(here.bob.Character:FindFirstChild("KeystoneRocket"), nil, "the rocket")
	expect(count(here), 0, "the number of sounds without it")
	run(here, here.owner, "unfly bob")
	here.world:run(3)

	for index = 1, 10 do
		here.world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
	end
	here.world:run(1)
	run(here, here.owner, "invisible guest1")
	local before = #here.world.traffic
	run(here, here.owner, "rocket all")
	here.world:run(12)
	local begun, ended, messages = {}, {}, 0
	for index = before + 1, #here.world.traffic do
		local sent = here.world.traffic[index]
		if sent.arguments[1] == "sound" then
			messages += 1
			for _, place in sent.arguments[2].Places do
				begun[place.Name] = true
			end
			for _, player in sent.arguments[2].Ends do
				ended[player.Name] = true
			end
		end
	end
	assert(begun.Bob and ended.Bob and not begun.Guest1 and not ended.Guest1, "somebody invisible is named")
	-- One to begin and one to end for each of 12 people, and a few because they don't all get to the top at once.
	assert(messages <= 12 * 5, `{messages} messages were sent`)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

test("who joins later doesn't hear what is over", function()
	local here = start()
	local late = here.world:addPlayer({ Name = "Late", UserId = 77 })
	here.world:run(0.5)
	run(here, here.owner, "explode late && launch me")
	here.world:run(5)
	here.client = here.world:bootClient(late)
	local number = starts(here, 2)
	expect(next(number), nil, "what they hear")
	here.world:assertNoErrors()
end)

test("only so many play at once: the nearest of a moment, then the latest", function()
	local here = start()
	look(here, Vector3.zero)
	here.world.soundLengths = setmetatable({}, {
		__index = function()
			return 10
		end,
	})
	local function play(name, distance)
		here.client:run(function()
			here.sounds.Play(name, { Place = Vector3.new(distance, 0, 0) })
		end)
	end
	local function places()
		local list = {}
		for _, sound in heard(here).FireworkBreak or {} do
			table.insert(list, tostring(math.round(sound.Parent.WorldPosition.X)))
		end
		table.sort(list)
		return table.concat(list, " ")
	end
	for _, distance in { 100, 50, 300, 200, 60 } do
		play("FireworkBreak", distance)
	end
	here.world:run(0.3)
	expect(places(), "100 50 60", "where the breaks come from")
	here.world:run(1)
	play("FireworkBreak", 390)
	here.world:run(0.3)
	expect(places(), "390 50 60", "where they come from after a later one")
	for _, entry in here.list.List do
		for _ = 1, 3 do
			play(entry.Name, 5)
		end
	end
	here.world:run(0.2)
	local total = 0
	for _, sounds in heard(here) do
		total += #sounds
	end
	expect(total, 12, "the number of sounds of a crowd")
	here.world:run(20)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

test("sounds that are planned don't take the place of each other before they start", function()
	local here = start()
	look(here, Vector3.zero)
	here.client:run(function()
		for index = 0, 5 do
			-- The later ones are nearer.
			local place = Vector3.new(100 - index * 10, 0, 0)
			here.sounds.Play("FireworkThump", { Place = place, Delay = index * 3 })
			here.sounds.Play("FireworkBreak", { Place = place, Delay = 1 + index * 3 })
		end
	end)
	local number = starts(here, 20)
	expect(number.FireworkThump, 6, "the number of thumps")
	expect(number.FireworkBreak, 6, "the number of breaks")
	expect(count(here), 0, "the number of sounds after it")

	-- When they do start together, there are still only so many.
	here.client:run(function()
		for index = 1, 6 do
			here.sounds.Play("FireworkBreak", { Place = Vector3.new(index * 10, 0, 0), Delay = 2 })
		end
	end)
	here.world:run(2.2)
	expect(names(here), "FireworkBreak x3", "what is heard of a volley")
	for _, sound in heard(here).FireworkBreak do
		assert(sound.Parent.WorldPosition.X <= 30, "one that is farther away was kept")
	end
	here.world:assertNoErrors()
end)

test("small sounds never take the place of important ones, but the other way round", function()
	local here = start()
	look(here, Vector3.zero)
	here.world.soundLengths = setmetatable({}, {
		__index = function()
			return 8
		end,
	})
	local function crowd()
		here.client:run(function()
			for _, entry in here.list.List do
				if entry.Group == "Fireworks" then
					for _ = 1, 2 do
						here.sounds.Play(entry.Name, { Place = Vector3.new(20, 0, 0) })
					end
				end
			end
		end)
	end
	here.client:run(function()
		here.sounds.Play("NukeBlast")
		here.sounds.Play("NukeFire")
	end)
	here.world:run(1)
	crowd()
	here.world:run(0.3)
	crowd()
	here.world:run(1)
	crowd()
	here.world:run(0.3)
	assert(heard(here).NukeBlast and heard(here).NukeFire, "fireworks end the bang of the nuke")
	here.client:run(function()
		here.sounds.Play("Warning")
	end)
	here.world:run(0.2)
	assert(heard(here).Warning, "a warning finds no room")
	local total = 0
	for _, sounds in heard(here) do
		total += #sounds
	end
	expect(total, 12, "the number of sounds")
	here.world:assertNoErrors()
end)

test("near and far are measured from where the player hears, not always from their character", function()
	local here = start()
	here.owner.Character:PivotTo(CFrame.new(1000, 3, 0))
	here.world:run(0.2)
	-- As in freecam, with the own character far away.
	look(here, Vector3.new(1000, 5, 10))
	run(here, here.owner, "launch all")
	here.world:run(0.2)
	expect(
		heard(here).Launch[1]:FindFirstAncestorOfClass("Model"),
		here.owner.Character,
		"whose launch is heard"
	)
	here.world:run(12)

	-- As in view.
	here.client:run(function()
		local camera = here.world.game.Workspace.CurrentCamera
		camera.CameraType = Harness.types.Enum.CameraType.Custom
		camera.CameraSubject = here.owner.Character.Humanoid
	end)
	run(here, here.owner, "launch all")
	here.world:run(0.2)
	expect(
		heard(here).Launch[1]:FindFirstAncestorOfClass("Model"),
		here.owner.Character,
		"whose launch in view"
	)
	here.world:run(12)

	-- The game lets them hear from their character.
	here.client:run(function()
		local root = here.bob.Character.HumanoidRootPart
		here.world.game.SoundService:SetListener(Harness.types.Enum.ListenerType.ObjectPosition, root)
	end)
	run(here, here.owner, "launch all")
	here.world:run(0.2)
	expect(heard(here).Launch[1]:FindFirstAncestorOfClass("Model"), here.bob.Character, "whose launch then")
	here.world:assertNoErrors()
end)

test("a sound ends when what it comes from leaves the game", function()
	local here = start()
	here.world.soundLengths[content("FireworkGlitter", here.list)] = 20
	local part = here.client:run(function()
		local made = here.world.game.Workspace.Baseplate:Clone()
		made.Parent = here.world.game.Workspace
		here.sounds.Loop("TornadoRoar", { Place = made })
		here.sounds.Play("FireworkGlitter", { Place = made })
		return made
	end)
	look(here, part.Position)
	here.world:run(1)
	expect(names(here), "FireworkGlitter TornadoRoar", "what is heard")
	here.client:run(function()
		part.Parent = nil
	end)
	here.world:run(0.2)
	here.client:run(function()
		expect(#part:GetChildren(), 0, "the number of sounds left on it")
	end)
	here.world:assertNoErrors()
end)

test("a loop fades in, follows what it is told, overlaps itself and fades out", function()
	local here = start()
	local file = content("TornadoGrit", here.list)
	here.world.soundLengths[file] = 20
	local loop = here.client:run(function()
		return here.sounds.Loop(
			"TornadoGrit",
			{ Place = Vector3.new(5, 0, 0), Near = 10, Far = 90, Fade = 1 }
		)
	end)
	here.world:run(0.5)
	local sound = heard(here).TornadoGrit[1]
	near(sound.Volume, 0.15, 0.02, "its volume halfway")
	here.world:run(1)
	near(sound.Volume, 0.3, 1e-3, "its volume")
	expect(sound.RollOffMaxDistance, 90, "how far it is heard")
	expect(sound:FindFirstChildOfClass("EqualizerSoundEffect"), nil, "a filter that isn't needed")
	here.client:run(function()
		loop.Set({ Volume = 0.5, Muffle = 1, Speed = 0.5 }, 1)
		loop.Move(Vector3.new(7, 0, 0))
	end)
	here.world:run(1.1)
	near(sound.Volume, 0.15, 1e-3, "its new volume")
	-- Told the same in every frame.
	for _ = 1, 10 do
		here.client:run(function()
			loop.Set({ Volume = 1 }, 1)
		end)
		here.world:run(0.05)
	end
	near(sound.Volume, 0.225, 0.02, "its volume halfway when told again and again")
	here.client:run(function()
		loop.Set({ Volume = 0.5 })
	end)
	here.world:run(0.05)
	near(sound.Volume, 0.15, 1e-3, "its volume when it changes at once")
	near(sound.PlaybackSpeed, 0.5, 1e-3, "its new speed")
	near(sound.Parent.Position.X, 7, 1e-3, "its new place")
	near(sound:FindFirstChildOfClass("EqualizerSoundEffect").HighGain, -30, 1e-3, "its high notes")
	here.client:run(function()
		loop.Set({ Speed = 1 })
	end)
	local most, least = 0, math.huge
	for _ = 1, 400 do
		here.world:run(0.1)
		local power, number = 0, 0
		for _, one in heard(here).TornadoGrit or {} do
			power += one.Volume ^ 2
			number += 1
		end
		most = math.max(most, number)
		least = math.min(least, math.sqrt(power))
	end
	expect(most, 2, "the most copies at once")
	near(least, 0.15, 0.01, "how loud it is at the seam")
	here.client:run(function()
		loop.Stop(5)
		loop.Stop(1)
		loop.Stop()
		loop.Set({ Volume = 1 })
	end)
	here.world:run(0.5)
	assert(count(here) > 0, "it ends at once")
	here.world:run(0.7)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

test("what fades out slowly can still be ended sooner, and never later", function()
	local here = start()
	here.world.soundLengths[content("NukeFire", here.list)] = 20
	local stop = here.client:run(function()
		return here.sounds.Play("NukeFire")
	end)
	here.world:run(0.5)
	local sound = heard(here).NukeFire[1]
	local full = sound.Volume
	here.client:run(function()
		stop(4)
	end)
	here.world:run(2)
	near(sound.Volume, full / 2, 0.02, "its volume halfway")
	here.client:run(function()
		stop(1)
		stop(10)
	end)
	here.world:run(0.5)
	near(sound.Volume, full / 4, 0.02, "its volume when it is ended sooner")
	here.world:run(0.6)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- choosing

test("everyone can turn sounds down or off for themselves, and it is remembered", function()
	local here = start()
	local function volume()
		return here.world.game.SoundService.KeystoneSounds.Volume
	end
	expect(here.client:run(volume), 1, "the volume at first")
	expect(run(here, here.bob, "sounds quiet"), "Sounds are quiet for you.", "the reply")
	here.world:run(0.2)
	near(here.client:run(volume), 0.4, 1e-6, "the volume when quiet")
	run(here, here.owner, "rain")
	here.world:run(3)
	expect(names(here), "Rain", "what is heard in the rain")
	expect(run(here, here.bob, "sounds off"), "Sounds are off for you.", "the reply")
	here.world:run(0.2)
	expect(count(here), 0, "the number of sounds when they are off")
	run(here, here.owner, "announce Hello")
	run(here, here.owner, "explode bob")
	here.world:run(1)
	expect(count(here), 0, "the number of sounds when something happens")
	run(here, here.bob, "sounds full")
	here.world:run(3)
	expect(names(here), "Rain", "what is heard once they are on again")
	run(here, here.bob, "sounds off")
	here.world:run(11)
	here.world:assertNoErrors()
	here.world:shutdown()

	local again = start({ datastores = here.world.datastores })
	run(again, again.owner, "announce Hello")
	again.world:run(0.5)
	expect(count(again), 0, "the number of sounds after joining again")
	expect(again.world.game.SoundService:FindFirstChild("KeystoneSounds"), nil, "the group")
	again.world:assertNoErrors()
end)

test("who turned sounds off hears none while that is loading, and it is loaded later if need be", function()
	local here = start()
	run(here, here.bob, "sounds off")
	here.world:run(1)
	here.world:shutdown()

	local world = Harness.new({ creatorId = OWNER, datastores = here.world.datastores })
	world:bootServer()
	world:addPlayer({ Name = "Olive", UserId = OWNER })
	world:run(0.5)
	world.failDataStores = true
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB })
	world:run(0.2)
	local client = world:bootClient(bob)
	world:run(1)
	local session = client:require(world.game.ReplicatedStorage.Keystone.Client.Stores.Session)
	local function volume()
		return session.Catalog:get().Interface.Sounds.Volume
	end
	expect(volume(), 0, "the volume while it is loading")
	world:run(20)
	expect(volume(), 1, "the volume when it couldn't be loaded")
	world.failDataStores = false
	world:run(70)
	expect(volume(), 0, "the volume when it could")
	expect(session.Catalog:get().Interface.Sounds.Level, "off", "the choice")
end)

test("Config turns sounds off or down for everyone, and can replace and leave out single ones", function()
	local here
	for _, change in { { Volume = 0 }, { Enabled = false } } do
		here = start({
			configure = function(config)
				for name, value in change do
					config.Sounds[name] = value
				end
			end,
		})
		local response = here.world:invokeRemote(
			here.bob,
			here.world.game.ReplicatedStorage.Keystone.Request,
			"run",
			"sounds off"
		)
		expect(response.Results[1].Ok, false, "whether there is something to choose")
	end
	local before = #here.world.traffic
	run(here, here.owner, "explode bob")
	here.world:run(0.3)
	for index = before + 1, #here.world.traffic do
		assert(here.world.traffic[index].arguments[1] ~= "sound", "a sound was sent")
	end
	expect(count(here), 0, "the number of sounds")
	here.world:assertNoErrors()

	here = start({
		configure = function(config)
			config.Sounds.Volume = 50
			config.Sounds.Replace = { Announcement = 123456789012, Explode = 0, Nothing = 5, Poll = "loud" }
			config.NukeSiren = 0
		end,
	})
	local lines = {}
	for _, entry in here.world:clearErrors() do
		table.insert(lines, entry.message)
	end
	table.sort(lines)
	expect(#lines, 2, "the number of warnings")
	assert(string.find(lines[1], "Config.Sounds.Replace.Nothing: there is no such sound", 1, true), lines[1])
	assert(string.find(lines[2], "Config.Sounds.Replace.Poll: needs an ID", 1, true), lines[2])
	near(here.world.game.SoundService.KeystoneSounds.Volume, 0.5, 1e-6, "the volume")
	run(here, here.owner, "announce Hello && explode bob")
	here.world:run(0.3)
	expect(names(here), "Announcement", "what is heard")
	expect(heard(here).Announcement[1].SoundId, "rbxassetid://123456789012", "its content")
	run(here, here.owner, "nuke")
	here.world:run(2)
	expect(heard(here).NukeSiren, nil, "a siren that was left out")
	here.world:assertNoErrors()
end)

test("a sound that doesn't load is tried once more later", function()
	local here = start()
	local id = content("Explode", here.list)
	here = start({ missing = { id } })
	look(here, here.bob.Character.HumanoidRootPart.Position)
	run(here, here.owner, "explode me")
	here.world:run(0.3)
	expect(count(here), 0, "the number of sounds")
	here.world.missingContent[id] = nil
	here.world:run(31)
	run(here, here.owner, "explode me")
	here.world:run(0.3)
	expect(names(here), "Explode", "what is heard once it loads")
	here.world:assertNoErrors()
end)

test("sounds that don't load do no harm", function()
	local missing = {}
	do
		local list = start().list
		for _, entry in list.List do
			for _, file in entry.Files do
				table.insert(missing, `rbxassetid://{string.format("%d", file.Id)}`)
			end
		end
	end
	local here = start({ missing = missing })
	run(here, here.owner, "announce Hello && explode bob && storm && countdown 3 && disco 5")
	here.world:run(0.2)
	expect(names(here), "", "what is heard")
	expect(heard(here).Explode, nil, "a sound that is known to be missing")
	here.world:run(5)
	run(here, here.owner, "clearweather")
	here.world:run(3)
	expect(count(here), 0, "the number of sounds after it")
	-- The nuke has what is part of Roblox.
	run(here, here.owner, "nuke bob small")
	here.world:run(5.5)
	local whistle = heard(here).NukeFalling
	assert(whistle and string.find(whistle[1].SoundId, "action_falling", 1, true), "the bomb doesn't whistle")
	here.world:run(5.5)
	local booms = heard(here)
	assert(booms.NukeBlast or booms.NukeBlastFar, "there is no bang")
	for _, sound in booms.NukeBlast or booms.NukeBlastFar do
		assert(string.find(sound.SoundId, "impact_explosion", 1, true), sound.SoundId)
	end
	run(here, here.owner, "stopnuke")
	here.world:run(1)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

---------------------------------------------------------------------------------------------- the world

test("weather fades in and out, is dull under a roof, and a storm has thunder", function()
	local here = start()
	for _, name in { "StormRain", "StormWind", "SnowWind" } do
		here.world.soundLengths[content(name, here.list)] = 28
	end
	look(here, Vector3.new(0, 10, 0))
	run(here, here.owner, "storm")
	here.world:run(0.6)
	local rain = heard(here).StormRain[1]
	assert(rain.Volume < 0.3, `it starts with {rain.Volume}`)
	here.world:run(2)
	near(rain.Volume, 0.6, 1e-3, "the volume of the rain")
	assert(heard(here).StormWind, "there is no wind")

	local roof = here.world.game.Workspace.Baseplate:Clone()
	roof.CFrame = CFrame.new(0, 60, 0)
	roof.Parent = here.world.game.Workspace
	here.world:run(1.5)
	assert(rain.Volume < 0.4, `it is as loud under a roof: {rain.Volume}`)
	assert(rain:FindFirstChildOfClass("EqualizerSoundEffect").HighGain < -10, "it isn't dull under a roof")
	roof:Destroy()
	here.world:run(1.5)
	near(rain.Volume, 0.6, 1e-3, "the volume outside again")

	local hasThundered = false
	for _ = 1, 270 do
		here.world:run(0.1)
		for name in heard(here) do
			hasThundered = hasThundered or string.find(name, "^Thunder") ~= nil
		end
	end
	assert(hasThundered, "it doesn't thunder")
	run(here, here.owner, "snow")
	here.world:run(3)
	expect(names(here), "SnowWind", "what is heard in the snow")
	run(here, here.owner, "clearweather")
	here.world:run(0.5)
	expect(names(here), "SnowWind", "what is heard right after it")
	here.world:run(3)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

test(
	"a nuke has a siren, a whistle, silence, a bang when the front arrives, and nothing for latecomers",
	function()
		local here = start()
		for name, length in { NukeSiren = 29, NukeFalling = 5, NukeBlast = 8, NukeBlastFar = 3, NukeFire = 7 } do
			here.world.soundLengths[content(name, here.list)] = length
		end
		here.world.soundLengths[content("NukeWind", here.list)] = 27
		look(here, Vector3.new(0, 5, 330))
		here.owner.Character:PivotTo(CFrame.new(0, 3, 0))
		run(here, here.owner, "nuke me")
		here.world:run(3.5)
		expect(names(here), "NukeSiren", "what is heard at first")
		near(heard(here).NukeSiren[1].Volume, 0.2, 1e-3, "the volume of the siren")
		here.world:run(2)
		expect(names(here), "NukeFalling NukeSiren", "what is heard while it falls")
		-- 0.25 seconds before the detonation.
		here.world:run(4.25)
		expect(names(here), "", "what is heard just before it")
		-- 330 studs are 1.6 seconds away.
		here.world:run(1.4)
		expect(names(here), "", "what is heard before the front arrives")
		here.world:run(0.9)
		expect(names(here), "NukeBlastFar NukeFire NukeWind", "what is heard then")
		local latecomer = here.world:addPlayer({ Name = "Late", UserId = 77 })
		local late = here.world:bootClient(latecomer)
		here.world:run(1)
		late:run(function()
			for _, sound in here.world.game.SoundService:GetDescendants() do
				assert(not (sound:IsA("Sound") and sound.Playing), `a latecomer hears {sound.Name}`)
			end
		end)
		here.world:run(12)
		expect(count(here), 0, "the number of sounds after it")
		run(here, here.owner, "stopnuke")
		look(here, Vector3.new(0, 5, 150))
		run(here, here.owner, "nuke me")
		here.world:run(11.5)
		expect(names(here), "NukeBlast NukeFire NukeWind", "what is heard near it")
		run(here, here.owner, "stopnuke")
		here.world:run(2.5)
		expect(count(here), 0, "the number of sounds after stopnuke")
		here.world:assertNoErrors()
	end
)

test("music at a party is off unless Config turns it on, and gives way to that of staff", function()
	local here = start()
	run(here, here.owner, "disco 10")
	here.world:run(1.5)
	expect(names(here), "", "what is heard at a disco")
	run(here, here.owner, "party 10")
	here.world:run(0.3)
	expect(names(here), "Confetti", "what is heard at a party")
	here.world:assertNoErrors()

	here = start({
		configure = function(config)
			config.Sounds.PartyMusic = true
		end,
	})
	look(here, Vector3.new(900, 0, 0))
	run(here, here.owner, "disco 60")
	here.world:run(2)
	expect(count(here), 0, "the number of sounds far away, where it isn't even loaded")
	look(here, here.bob.Character.HumanoidRootPart.Position)
	here.world:run(3)
	near(heard(here).DiscoMusic[1].Volume, 0.35, 0.01, "the volume of the music")
	look(here, Vector3.new(900, 0, 0))
	here.world:run(8)
	near(heard(here).DiscoMusic[1].Volume, 0, 0.01, "its volume far away")
	look(here, here.bob.Character.HumanoidRootPart.Position)
	here.world:run(3)
	near(heard(here).DiscoMusic[1].Volume, 0.35, 0.01, "its volume near it again")
	run(here, here.owner, "music 1837")
	here.world:run(1.3)
	near(heard(here).DiscoMusic[1].Volume, 0, 0.01, "its volume while staff play something")
	run(here, here.owner, "undisco && stopmusic")
	here.world:run(2)
	expect(count(here), 0, "the number of sounds after it")
	here.world:assertNoErrors()
end)

Harness.finish()
