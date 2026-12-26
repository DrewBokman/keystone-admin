--!nocheck
--[[
	Stands in for the server of ;bot in the tests of Features/Bots/Client/Effects/Horde: says where bots are and what
	they do, through the real Features/Bots/Shared/HordeWire and over a real remote, and can lose packets or bring them
	out of order.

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

--- Puts the joints of a newer body where Roblox has them: at the shoulder, the elbow and so on. In the harness all are in the middle
--- of their parts, which nothing but drawing by joints would see.
local function toRealJoints(model)
	for _, motor in model:GetDescendants() do
		if motor:IsA("Motor6D") then
			local part, to = motor.Part1, motor.Part0
			-- At the upper end, where trunk and head have it at the lower one.
			local up = if part.Name == "Head" or part.Name:find("Torso") then -0.5 else 0.5
			local pivot = part.CFrame * CFrame.new(0, part.Size.Y * up, 0)
			motor.C0, motor.C1 = to.CFrame:ToObjectSpace(pivot), part.CFrame:ToObjectSpace(pivot)
		end
	end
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
			-- It has one of these next to it for when it isn't kinematic.
			local ball = Instances.new(world, "BallSocketConstraint").proxy
			ball.Attachment0, ball.Attachment1 = constraint.Attachment0, constraint.Attachment1
			ball.Parent = joint.Parent
			joint:Destroy()
		end
	end
end

--- What an avatar can wear, for HordeSender.Avatar: the part that it hangs on, how large it is, and where it is from there.
local WORN = {
	Hair = { "Head", Vector3.new(1.5, 1, 1.5), Vector3.new(0, 0.35, 0.1), "HairAttachment" },
	Hat = { "Head", Vector3.new(1.7, 1.5, 1.7), Vector3.new(0, 1.2, 0), "HatAttachment" },
	Face = { "Head", Vector3.new(1.2, 0.4, 0.3), Vector3.new(0, 0.1, -0.6), "FaceFrontAttachment" },
	Back = { "UpperTorso", Vector3.new(3.2, 2.2, 0.3), Vector3.new(0, 0.3, 0.7), "BodyBackAttachment" },
	Waist = { "LowerTorso", Vector3.new(0.4, 0.8, 0.4), Vector3.new(1.1, -0.2, 0), "WaistCenterAttachment" },
	Shoulder = { "UpperTorso", Vector3.new(0.6, 0.7, 0.6), Vector3.new(1.2, 1, 0), "RightCollarAttachment" },
	Jacket = { "UpperTorso", Vector3.new(2.3, 1.9, 1.3), Vector3.zero, "BodyFrontAttachment" },
	LeftShoe = { "LeftFoot", Vector3.new(1.1, 0.5, 1.2), Vector3.zero, "LeftFootAttachment" },
	Eyebrow = { "Head", Vector3.new(0.9, 0.2, 0.1), Vector3.new(0, 0.3, -0.6), "FaceCenterAttachment" },
}
--- What of it is made like clothes.
local LAYERED = { Jacket = true, LeftShoe = true, Eyebrow = true }

--- Turns a newer body into an avatar like those that people have, for more.change of Look: other proportions, a head that is a mesh,
--- clothes, all kinds of things worn, and everything that comes with an avatar and isn't seen. Style: Tall and Wide are shares of
--- the usual size, Head that of the head, Worn a list of names of WORN, How the way they are held: "Weld", "Constraint" or
--- "Attachment". Shirt and Pants are templates, Textured puts a picture on the body, Skin, Color of what is worn, and Meshes gives
--- meshes by the name of a part or of what is worn. IsPlain leaves away what sparkles and shines.
function HordeSender.Avatar(world, style)
	local meshes, worn = style.Meshes or {}, style.Worn or { "Hair", "Hat" }
	local tall, wide, big = style.Tall or 1, style.Wide or 1, style.Head or 1
	local skin = style.Skin or Datatypes.Color3.fromRGB(150, 98, 66)
	local function new(class, props, parent)
		local instance = Instances.new(world, class).proxy
		for name, value in props do
			instance[name] = value
		end
		instance.Parent = parent
		return instance
	end
	--- No script can do that, but the avatars come with it.
	local function setMesh(part, id)
		Instances.record(part).props.MeshId = id
	end
	return function(model)
		local root = model.HumanoidRootPart
		-- From the joints, as the places of the parts follow from them.
		for _, motor in model:GetDescendants() do
			if motor:IsA("Motor6D") then
				local function stretched(frame, part)
					local share = if part.Name == "Head"
						then Vector3.one * big
						else Vector3.new(wide, tall, wide)
					return frame.Rotation + frame.Position * share
				end
				motor.C0, motor.C1 = stretched(motor.C0, motor.Part0), stretched(motor.C1, motor.Part1)
			end
		end
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") then
				part.Size *= if part.Name == "Head" then Vector3.one * big else Vector3.new(wide, tall, wide)
				part.Color = skin
				-- What Roblox puts into each part of a body.
				new("Vector3Value", { Name = "OriginalSize", Value = part.Size }, part)
				new("Attachment", { Name = `{part.Name}Attachment` }, part)
				new("WrapTarget", {}, part)
				if meshes[part.Name] then
					setMesh(part, meshes[part.Name])
				end
				if style.Textured and part.Name ~= "Head" and part ~= root then
					part.TextureID = style.Textured
				end
			end
		end
		if meshes.UpperTorso then
			local shape = model:FindFirstChildOfClass("Humanoid"):FindFirstChildOfClass("HumanoidDescription")
			for _, name in { "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
				shape[name] = 7000
			end
		end
		model.Hair:Destroy()
		local places = { HumanoidRootPart = root.CFrame }
		local moved = true
		while moved do
			moved = false
			for _, motor in model:GetDescendants() do
				if motor:IsA("Motor6D") and places[motor.Part0.Name] and not places[motor.Part1.Name] then
					places[motor.Part1.Name] = places[motor.Part0.Name] * motor.C0 * motor.C1:Inverse()
					moved = true
				end
			end
		end
		for name, place in places do
			model[name].CFrame = place
		end
		if style.MeshHead then
			local old = model.Head
			local head =
				new("MeshPart", { Name = "Head", Size = old.Size, Color = skin, CFrame = old.CFrame }, nil)
			head.TextureID = style.MeshHead
			setMesh(head, meshes.Head or "rbxassetid://9100")
			for _, child in old:GetChildren() do
				if not child:IsA("Decal") then
					child.Parent = head
				end
			end
			head.Parent = model
			for _, motor in model:GetDescendants() do
				if motor:IsA("Motor6D") and motor.Part1 == old then
					motor.Part1 = head
				end
			end
			new("FaceControls", {}, head)
			old:Destroy()
		end
		model:FindFirstChildOfClass("Shirt").ShirtTemplate = style.Shirt or ""
		model:FindFirstChildOfClass("Pants").PantsTemplate = style.Pants or ""
		for _, name in worn do
			local to, size, at, attachment = table.unpack(WORN[name])
			local part = model[to]
			local share = if to == "Head" then Vector3.one * big else Vector3.new(wide, tall, wide)
			size, at = size * share, CFrame.new(at * share)
			local accessory = new("Accessory", { Name = name }, model)
			accessory.AccessoryType = Datatypes.Enum.AccessoryType[name]
			local handle = new("MeshPart", { Name = "Handle", Size = size, CFrame = part.CFrame * at }, nil)
			setMesh(handle, meshes[name] or `rbxassetid://{9000 + #name}`)
			handle.Color = (style.Colors or {})[name] or Datatypes.Color3.new(1, 1, 1)
			handle.TextureID = (style.Textures or {})[name] or ""
			local own = new("Attachment", { Name = attachment }, handle)
			local other = part:FindFirstChild(attachment)
				or new("Attachment", { Name = attachment, CFrame = at }, part)
			if style.How == "Constraint" then
				new("RigidConstraint", { Attachment0 = own, Attachment1 = other }, handle)
			elseif style.How ~= "Attachment" then
				new("Weld", { Name = "AccessoryWeld", Part0 = handle, Part1 = part, C1 = at }, handle)
			end
			if LAYERED[name] then
				new("WrapLayer", {}, handle)
			end
			if not style.IsPlain then
				new("ParticleEmitter", {}, handle)
				new("Sound", {}, handle)
				new("PointLight", {}, handle)
			end
			handle.Parent = accessory
		end
		new("Script", { Name = "Animate" }, model)
		new("NumberValue", { Name = "Something" }, model)
	end
end

--- Options: Loss is the share of packets that get lost, Shuffles brings them out of order, Seed is for both.
function HordeSender.new(world, options)
	options = options or {}
	local server = world.root.proxy
	local Wire = world:require(server.Features.Bots.Shared.HordeWire)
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
	--- Gait, HasNoModel for one whose model comes later, by calling the second value that this returns, change(model) for own changes.
	function sender.Look(player, more)
		more = more or {}
		local index = #looks + 1
		local character = player.Character
		character.Archivable = true
		local model = character:Clone()
		character.Archivable = false
		model.Name = Disguise.Draw("Body")
		if not world.options.newJoints then
			toRealJoints(model)
		end
		if more.IsR6 then
			toR6(world, model)
		end
		if more.NoWaist then
			model.UpperTorso.Waist:Destroy()
		end
		if more.change then
			more.change(model)
		end
		if more.HasConstraints then
			toConstraints(world, model)
		end
		model:SetAttribute(Disguise.Get("Size"), #model:GetDescendants())
		local look = {
			Index = index,
			Body = model.Name,
			IsR15 = not more.IsR6,
			Scale = more.Scale or 1,
			Foot = more.Foot or 3 * (more.Scale or 1),
			Tag = more.Tag or "Bot",
			Set = more.Set or SET,
			Gait = more.Gait,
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

--- By part, where everything of a body is from its root, as its joints and what else holds parts together say. That is where Roblox
--- draws it. IsAtRest leaves out what the joints do.
function HordeSender.places(model, isAtRest: boolean?)
	local places = { [model.HumanoidRootPart] = CFrame.identity }
	local ways = {}
	for _, joint in model:GetDescendants() do
		local isWeld = joint:IsA("Weld")
		local isConstraint = joint:IsA("AnimationConstraint") or joint:IsA("RigidConstraint")
		if joint:IsA("Motor6D") or isWeld then
			local turn = if isWeld or isAtRest then CFrame.identity else joint.Transform
			table.insert(ways, { joint.Part0, joint.Part1, joint.C0 * turn * joint.C1:Inverse() })
		elseif isConstraint and joint.Attachment0 and joint.Attachment1 then
			local first, second = joint.Attachment0, joint.Attachment1
			local isMoved = joint:IsA("AnimationConstraint") and not isAtRest
			local turn = if isMoved then joint.Transform else CFrame.identity
			table.insert(ways, { first.Parent, second.Parent, first.CFrame * turn * second.CFrame:Inverse() })
		end
	end
	local moved = true
	while moved do
		moved = false
		for _, way in ways do
			local first, second, between = table.unpack(way)
			if places[first] and not places[second] then
				places[second], moved = places[first] * between, true
			elseif places[second] and not places[first] then
				places[first], moved = places[second] * between:Inverse(), true
			end
		end
	end
	return places
end

--- Has every body with an Animator move in what it plays, on one device. Pose is a function with the id of an animation, how far it
--- is in that from 0 to 1, and the name of a joint, and returns the CFrame of that.
function HordeSender.animate(world, client, pose)
	client:run(function()
		world:service("RunService").PreAnimation:Connect(function(delta)
			local folder = world.game.Workspace:FindFirstChild("KeystoneBots")
			for _, animator in if folder then folder:GetDescendants() else {} do
				if not animator:IsA("Animator") then
					continue
				end
				for _, track in animator:GetPlayingAnimationTracks() do
					local time = track.TimePosition + track.Speed * delta
					track.TimePosition = if track.Looped then time % track.Length else time
					for _, joint in animator.Parent.Parent:GetDescendants() do
						if joint:IsA("Motor6D") or joint:IsA("AnimationConstraint") then
							joint.Transform = pose(
								track.Animation.AnimationId,
								track.TimePosition / track.Length,
								joint.Name
							)
						end
					end
				end
			end
		end)
	end)
end

--- By its model, every body that a device makes for bots, as the modules of the effect know it. From when this is called.
function HordeSender.watch(world, client)
	local bodies = {}
	-- When Keystone hides, the modules have other names.
	local bots = Harness.tree(world).Features:FindFirstChild("Bots")
	local effects = bots and bots:FindFirstChild("Client") and bots.Client:FindFirstChild("Effects")
	if not effects then
		return bodies
	end
	local horde = effects.Horde
	for _, name in { "Puppet", "Full" } do
		if not horde:FindFirstChild(name) then
			continue
		end
		local module = client:require(horde[name])
		local new = module.new
		module.new = function(...)
			local body = new(...)
			bodies[body.Instance] = body
			return body
		end
	end
	return bodies
end

--- Where the root of a body is, one that watch noted. A figure has no part for that, so its first one says it.
function HordeSender.rootOf(body)
	local shape = body.Shape
	return if shape then shape.Parts[1].CFrame * shape.Places[1]:Inverse() else body.Root.CFrame
end

--- Puts the camera of a device somewhere, looking at a place.
function HordeSender.look(world, client, from, at)
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = CFrame.lookAt(from, at)
	end)
end

return HordeSender
