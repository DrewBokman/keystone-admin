--!nocheck
--[[
	What the specs of capes share: a server with one player, and a body that walks. The harness has no
	physics and no animations, so the parts of a body are put where those would have them.
]]

local Datatypes = require("./Harness/Datatypes")
local Harness = require("./Harness")

local CFrame, Enum, Vector3 = Datatypes.CFrame, Datatypes.Enum, Datatypes.Vector3

local CapeWorld = {}

local OWNER = 1

--- A server that makes the mesh of capes itself, and Olga with a running device, where animations put joints and
--- bones back in every frame unless options.resetsPoses is false. Options are those of Harness.new, mesh for
--- Config.CapeMesh, and device for the options of the device.
function CapeWorld.start(options)
	options = options or {}
	options.configure = function(config)
		config.Limits.CommandBurst = 100000
		config.CapeMesh = options.mesh or 0
	end
	if options.resetsPoses == nil then
		options.resetsPoses = true
	end
	if options.editableApis == nil then
		options.editableApis = true
	end
	local world = Harness.new(options)
	world:bootServer()
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	local client = world:bootClient(owner, options.device)
	world:run(1)
	return world, owner, client
end

function CapeWorld.command(world, player, text: string)
	local request = world.game.ReplicatedStorage.Keystone.Request
	local response = world:invokeRemote(player, request, "run", text)
	assert(response.Ok, response.Message)
	local last = response.Results[#response.Results]
	assert(last.Ok, `"{text}" failed: {last.Message}`)
end

--- Gives a character the six parts of the older kind of body.
function CapeWorld.toR6(world, character)
	local root = character.HumanoidRootPart
	for _, child in character:GetChildren() do
		if child:IsA("BasePart") and child ~= root and child.Name ~= "Head" then
			child:Destroy()
		end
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
		local part = world:env().Instance.new("Part")
		part.Name, part.Size, part.CanCollide = name, place[1], false
		part.CFrame = root.CFrame * CFrame.new(place[2])
		part.Parent = character
	end
end

--- Puts a body somewhere, with its legs swung by an angle in radians.
function CapeWorld.pose(character, frame, swing: number, velocity)
	local scale = character:GetScale()
	local function put(name: string, place)
		local part = character:FindFirstChild(name)
		if part then
			part.CFrame = place
			part.AssemblyLinearVelocity = velocity or Vector3.zero
		end
	end
	put("HumanoidRootPart", frame)
	put("LowerTorso", frame * CFrame.new(0, -0.8 * scale, 0))
	put("UpperTorso", frame * CFrame.new(0, 0.2 * scale, 0))
	put("Torso", frame)
	put("Head", frame * CFrame.new(0, 1.6 * scale, 0))
	for side, name in { [-1] = "Left", [1] = "Right" } do
		local hip = frame * CFrame.new(0.5 * side * scale, -scale, 0) * CFrame.Angles(swing * side, 0, 0)
		put(`{name} Leg`, hip * CFrame.new(0, -scale, 0))
		put(`{name}UpperLeg`, hip * CFrame.new(0, -0.45 * scale, 0))
		put(`{name}LowerLeg`, hip * CFrame.new(0, -1.35 * scale, 0))
		put(`{name}Foot`, hip * CFrame.new(0, -1.85 * scale, 0))
	end
end

--- Walks a body forwards for some seconds, with a camera that follows from behind, and calls check after each
--- frame. Returns where it got to.
function CapeWorld.walk(world, client, character, from, speed: number, seconds: number, check)
	local scale = character:GetScale()
	local at, phase = from, 0
	for _ = 1, seconds * 60 do
		at *= CFrame.new(0, 0, -speed / 60)
		phase += speed / 60 / scale * 0.55
		local swing = if speed > 0 then math.sin(phase) * math.rad(38) else 0
		CapeWorld.pose(character, at, swing, at.LookVector * speed)
		CapeWorld.look(world, client, at * CFrame.new(0, 2 * scale, 12 * scale))
		world:step()
		if check then
			check()
		end
	end
	return at
end

function CapeWorld.look(world, client, frame)
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = frame
	end)
end

--- Where the device has the bones of a cape, in the world by name, and the mesh, which is nil without one.
function CapeWorld.getBones(client, character)
	return client:run(function()
		local mesh = character.KeystoneCape:FindFirstChild("CapeMesh")
		if not mesh then
			return {}, nil
		end
		local weld = mesh.CapeWeld
		local places = {}
		local function visit(parent, frame)
			for _, bone in parent:GetChildren() do
				if bone:IsA("Bone") then
					local place = frame * bone.CFrame * client:getDrawn(bone)
					places[bone.Name] = place
					visit(bone, place)
				end
			end
		end
		visit(mesh, weld.Part0.CFrame * weld.C0)
		return places, mesh
	end)
end

--- Moves the slider of a player's graphics quality, from 1 to 10, or 0 for automatic.
function CapeWorld.setQuality(world, client, level: number)
	local setting = if level == 0 then "Automatic" else `QualityLevel{level}`
	client:set(world:service("UserGameSettings"), "SavedQualityLevel", Enum.SavedQualitySetting[setting])
end

--- Counts how often the scripts of a device call a function of one of the modules in Features/Capes/Client/Capes from
--- now on.
function CapeWorld.count(world, client, module: string, name: string)
	local loaded = client:require(world.game.ReplicatedStorage.Keystone.Features.Capes.Client.Capes[module])
	local original = loaded[name]
	local counter = { Count = 0 }
	loaded[name] = function(...)
		counter.Count += 1
		return original(...)
	end
	return counter
end

function CapeWorld.expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

function CapeWorld.near(actual: number, expected: number, tolerance: number, what: string)
	assert(math.abs(actual - expected) <= tolerance, `{what} is {actual}, not {expected}`)
end

return CapeWorld
