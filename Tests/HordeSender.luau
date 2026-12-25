--!nocheck
--[[
	Stands in for the server of ;bot in the tests of Client/Effects/Horde: says where bots are and what they do, through the real
	Shared/HordeWire and over a real remote, and can lose packets or bring them out of order.

		local sender = HordeSender.new(world, { Loss = 0.2, Shuffles = true })
		local look = sender.Look(player)
		sender.Put(1, { X = 10, Z = -20, Look = look })
		sender.Start(player)
		sender.Run(1, function(now)
			sender.Put(1, { Z = -20 - now * 14, Pose = sender.Pose.Walks })
		end)
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Vector3 = Datatypes.CFrame, Datatypes.Vector3

local HordeSender = {}

--- Animations for everything that a bot can do.
local SET = {}
for index, name in
	{
		"idle",
		"walk",
		"run",
		"jump",
		"fall",
		"climb",
		"sit",
		"wave",
		"point",
		"cheer",
		"laugh",
		"dance",
		"dance2",
		"dance3",
	}
do
	SET[name] = { `rbxassetid://{1000 + index}` }
end
HordeSender.SET = SET

local TICK = 0.1

--- The joints of the older kind of body, with the axes that Roblox gives them.
local function addR6Joints(world, model)
	local across = CFrame.Angles(-math.pi / 2, 0, math.pi)
	local left, right = CFrame.Angles(0, -math.pi / 2, 0), CFrame.Angles(0, math.pi / 2, 0)
	for _, joint in
		{
			{ "RootJoint", "HumanoidRootPart", "Torso", Vector3.zero, Vector3.zero, across },
			{ "Neck", "Torso", "Head", Vector3.new(0, 1, 0), Vector3.new(0, -0.5, 0), across },
			{ "Left Shoulder", "Torso", "Left Arm", Vector3.new(-1, 0.5, 0), Vector3.new(0.5, 0.5, 0), left },
			{
				"Right Shoulder",
				"Torso",
				"Right Arm",
				Vector3.new(1, 0.5, 0),
				Vector3.new(-0.5, 0.5, 0),
				right,
			},
			{ "Left Hip", "Torso", "Left Leg", Vector3.new(-1, -1, 0), Vector3.new(-0.5, 1, 0), left },
			{ "Right Hip", "Torso", "Right Leg", Vector3.new(1, -1, 0), Vector3.new(0.5, 1, 0), right },
		}
	do
		local name, from, to, at, back, turn = table.unpack(joint)
		local motor = Instances.new(world, "Motor6D").proxy
		motor.Name = name
		motor.Part0, motor.Part1 = model[from], model[to]
		motor.C0, motor.C1 = CFrame.new(at) * turn, CFrame.new(back) * turn
		motor.Parent = model[from]
	end
end

local function toR6(world, model)
	local root = model.HumanoidRootPart
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") and child ~= root and child.Name ~= "Head" then
			child:Destroy()
		end
	end
	model.Head.Size = Vector3.new(2, 1, 1)
	model.Head.CFrame = root.CFrame * CFrame.new(0, 1.5, 0)
	local neck = model.Head:FindFirstChild("Neck")
	if neck then
		neck:Destroy()
	end
	for name, place in
		{
			Torso = { Vector3.new(2, 2, 1), Vector3.zero },
			["Left Arm"] = { Vector3.new(1, 2, 1), Vector3.new(-1.5, 0, 0) },
			["Right Arm"] = { Vector3.new(1, 2, 1), Vector3.new(1.5, 0, 0) },
			["Left Leg"] = { Vector3.new(1, 2, 1), Vector3.new(-0.5, -2, 0) },
			["Right Leg"] = { Vector3.new(1, 2, 1), Vector3.new(0.5, -2, 0) },
		}
	do
		local part = Instances.new(world, "Part").proxy
		part.Name, part.Size, part.CFrame = name, place[1], root.CFrame * CFrame.new(place[2])
		part.Parent = model
	end
	addR6Joints(world, model)
	model.Humanoid.RigType = Datatypes.Enum.HumanoidRigType.R6
	model.Humanoid.HipHeight = 0
end

--- Changes the joints of a body to those that newer avatars have.
local function toConstraints(world, model)
	for _, joint in model:GetDescendants() do
		if joint:IsA("Motor6D") then
			local constraint = Instances.new(world, "AnimationConstraint").proxy
			constraint.Name = joint.Name
			for index, part in { joint.Part0, joint.Part1 } do
				local attachment = Instances.new(world, "Attachment").proxy
				attachment.Name = `{joint.Name}RigAttachment`
				attachment.CFrame = if index == 1 then joint.C0 else joint.C1
				attachment.Parent = part
				constraint[`Attachment{index - 1}`] = attachment
			end
			constraint.Parent = joint.Parent
			joint:Destroy()
		end
	end
end

--- Options: Loss is the share of packets that get lost, Shuffles brings them out of order, Seed is for both.
function HordeSender.new(world, options)
	options = options or {}
	local server = world.root.proxy
	local Wire = world:require(server.Shared.HordeWire)
	local Disguise = world:require(server.Shared.Disguise)
	local Network = world:require(server.Server.Network)
	local Effects = world:require(server.Server.Effects)
	local replicated = Network.GetFolder()
	assert(replicated, "The server hasn't started")
	local random = Datatypes.Random.new(options.Seed or 1)

	local stream = replicated:FindFirstChild(Disguise.Get("Stream"))
	if not stream then
		stream = Instances.new(world, "UnreliableRemoteEvent").proxy
		stream.Name = Disguise.Get("Stream")
		stream.Parent = replicated
	end
	local bodies = Instances.new(world, "Folder").proxy
	bodies.Name = Disguise.Get("Bodies")
	bodies.Parent = replicated

	local looks, bots, order, started = {}, {}, {}, {}
	--- Packets on their way, each with the player and the tick in which it arrives.
	local late = {}

	local sender = {
		Pose = Wire.Pose,
		Wire = Wire,
		Disguise = Disguise,
		Bodies = bodies,
		Looks = looks,
		Bots = bots,
		Epoch = 1,
		TickNow = 65500,
		Bytes = 0,
		Packets = 0,
		Lost = 0,
	}

	local function push(news)
		for player in started do
			Network.Push(player, "effectData", { Name = "Horde", Data = news })
		end
	end

	--- Copies a character into Bodies as the server will, and returns the index. More: Tag, Scale, IsR6, HasConstraints, NoWaist,
	--- HasNoModel for one whose model comes later, by calling the second value that this returns, change(model) for own changes.
	function sender.Look(player, more)
		more = more or {}
		local index = #looks + 1
		local character = player.Character
		character.Archivable = true
		local model = character:Clone()
		character.Archivable = false
		model.Name = Disguise.Draw("Body")
		if more.IsR6 then
			toR6(world, model)
		end
		if more.HasConstraints then
			toConstraints(world, model)
		end
		if more.NoWaist then
			model.UpperTorso.Waist:Destroy()
		end
		if more.change then
			more.change(model)
		end
		model:SetAttribute(Disguise.Get("Size"), #model:GetDescendants())
		local look = {
			Index = index,
			Body = model.Name,
			IsR15 = not more.IsR6,
			Scale = more.Scale or 1,
			Foot = 3 * (more.Scale or 1),
			Tag = more.Tag or "Bot",
			Set = more.Set or SET,
		}
		looks[index] = look
		push({ Look = look })
		local function bring()
			model.Parent = bodies
		end
		if not more.HasNoModel then
			bring()
		end
		return index, bring, model
	end

	--- Puts a bot somewhere. What is missing stays as it was.
	function sender.Put(id, shown)
		local bot = bots[id]
		if not bot then
			bot = { Id = id, X = 0, Y = 0, Z = 0, Facing = 0, Yaw = 0, Pitch = 0, Pose = 0, Look = 1 }
			bots[id] = bot
			table.insert(order, id)
		end
		for name, value in shown do
			assert(bot[name] ~= nil, `A bot has no {name}`)
			bot[name] = value
		end
		return bot
	end

	function sender.Start(player)
		started[player] = true
		Effects.StartOnClient(
			player,
			"Horde",
			{ Epoch = sender.Epoch, Bodies = bodies.Name, Looks = table.clone(looks) },
			true
		)
	end

	--- The packets with all bots, or those that select says yes to.
	function sender.Write(every, select)
		local tiles, chunks = {}, {}
		for _, id in order do
			local bot = bots[id]
			if bot and (not select or select(bot)) then
				local x, z = bot.X // Wire.TILE, bot.Z // Wire.TILE
				local key = `{x} {z}`
				local tile = tiles[key]
				if not tile then
					tile = { X = x, Z = z }
					tiles[key] = tile
					table.insert(tiles, tile)
				end
				table.insert(tile, bot)
			end
		end
		for _, tile in ipairs(tiles) do
			for first = 1, #tile, Wire.CROWD do
				local last = math.min(first + Wire.CROWD - 1, #tile)
				table.insert(chunks, Wire.Chunk(tile.X, tile.Z, every or 1, tile, first, last))
			end
		end
		return Wire.Pack(sender.Epoch, sender.TickNow, chunks)
	end

	--- One tick: tells everybody where all bots are, or those that select says yes to.
	function sender.Tick(every, select)
		sender.TickNow = (sender.TickNow + 1) % 65536
		for player in started do
			for _, packet in sender.Write(every, select) do
				sender.Bytes += buffer.len(packet)
				sender.Packets += 1
				if random:NextNumber() < (options.Loss or 0) then
					sender.Lost += 1
				else
					local waits = if options.Shuffles then random:NextInteger(0, 2) else 0
					table.insert(late, { Player = player, Packet = packet, Waits = waits })
				end
			end
		end
		for index = #late, 1, -1 do
			local packet = late[index]
			if packet.Waits == 0 then
				table.remove(late, index)
				stream:FireClient(packet.Player, packet.Packet)
			else
				packet.Waits -= 1
			end
		end
	end

	--- Ticks ten times a second for a while. Update can put bots elsewhere before each tick, and gets the seconds since the start.
	--- Watch is called after every frame. Every and select are those of Tick, and one with an every waits that long.
	function sender.Run(seconds, update, watch, every, select)
		local frames = math.round(seconds * 60)
		for frame = 0, frames - 1 do
			if frame % (6 * (every or 1)) == 0 then
				if update then
					update(frame / 60)
				end
				sender.Tick(every, select)
			end
			world:step()
			if watch then
				watch((frame + 1) / 60)
			end
		end
	end

	--- Takes bots away for good.
	function sender.Gone(ids)
		for _, id in ids do
			bots[id] = nil
			local place = table.find(order, id)
			if place then
				table.remove(order, place)
			end
		end
		push({ Gone = ids })
	end

	--- All of them are gone, and those that come now have another epoch.
	function sender.Restart(isSilent)
		table.clear(bots)
		table.clear(order)
		sender.Epoch = sender.Epoch % 255 + 1
		if not isSilent then
			push({ Epoch = sender.Epoch })
		end
	end

	--- Puts a body into the world that something on the server holds. Destroying it makes the bot light again.
	function sender.MakeReal(id)
		local bot = bots[id]
		local model = bodies[looks[bot.Look].Body]:Clone()
		model.Name = "Held"
		model:PivotTo(CFrame.new(bot.X, bot.Y + looks[bot.Look].Foot, bot.Z))
		model:SetAttribute(Disguise.Get("Bot"), id)
		model:AddTag(Disguise.Get("KeystoneBody"))
		model.Parent = world.game.Workspace
		return model
	end

	function sender.Stop()
		for player in started do
			Effects.Stop(player, "Horde")
		end
		table.clear(started)
	end

	return sender
end

--- A server on a wide floor with Olga, who has a running device and stands 200 studs up out of everybody's way, and whose camera
--- can be put anywhere. Options are those of Harness.new, and device for those of the device.
function HordeSender.world(options)
	options = options or {}
	options.configure = options.configure or function(config)
		config.Limits.CommandBurst = 100000
	end
	local world = Harness.new(options)
	local Workspace = world.game.Workspace
	Workspace.Baseplate:Destroy()
	local floor = Instances.new(world, "Part").proxy
	floor.Name, floor.Anchored = "Floor", true
	floor.Size, floor.Position = Vector3.new(2000, 2, 2000), Vector3.new(0, -1, 0)
	floor.Parent = Workspace
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	local client = world:bootClient(owner, options.device)
	world:run(1)
	owner.Character.HumanoidRootPart.Anchored = true
	owner.Character:PivotTo(CFrame.new(0, 200, 0))
	world:run(0.2)
	return world, owner, client
end

--- Puts the camera of a device somewhere, looking at a place.
function HordeSender.look(world, client, from, at)
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = CFrame.lookAt(from, at)
	end)
end

return HordeSender
