--!nocheck
--[[
	A small map with everything that bots have to cope with, and a way to watch them. Bots are numbers on the server, so
	`map.bodies()` has a stand-in for each one that has a place, with what devices are told of it: HumanoidRootPart.Position and
	CFrame, and Entry.Shown. What devices make of that is in Horde.spec. A real body, while something holds one, is Real.

		local map = BotMap.new({ creatorId = 1 })
		map.run(map.owner, "bot me 3")
		map.live(60, function(bots) ... end)

	Avatars have the joints of new experiences, unless newJoints is false.

	The floor is 160 studs wide and ends in nothing. North is -Z:

		a house with a door in the south and a window that is too small   (-40, -40)
		a long wall with one gap                                          z = 10, gap at x = 20
		stairs to a platform 12 studs high                                (45, -40)
		a ladder to a flat roof                                           (45, 45)
		a pool of lava, a pad that waits for touches                      (-45, 45), (-10, 40)
		two benches                                                       (0, -20), (10, 50)
]]
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3

local BotMap = {}

function BotMap.create(world, className, properties)
	local instance = Instances.new(world, className).proxy
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent or world.game.Workspace
	return instance
end

--- Adds a solid part that stands still.
function BotMap.part(world, name, position, size, more)
	local properties = { Name = name, Anchored = true, Size = size, CFrame = CFrame.new(position) }
	for key, value in more or {} do
		properties[key] = value
	end
	return BotMap.create(
		world,
		properties.ClassName or "Part",
		(function()
			properties.ClassName = nil
			return properties
		end)()
	)
end

--- What Roblox puts into a part whose Touched is used.
function BotMap.waitsForTouch(world, part)
	Instances.build(world, "TouchTransmitter", { Name = "TouchInterest" }, Instances.record(part))
end

local function furnish(world)
	local function part(...)
		return BotMap.part(world, ...)
	end
	-- The house: its door is 6 studs wide.
	part("House", Vector3.new(-40, 6, -52), Vector3.new(30, 12, 1))
	part("House", Vector3.new(-54.5, 6, -40), Vector3.new(1, 12, 24))
	part("House", Vector3.new(-25.5, 6, -40), Vector3.new(1, 12, 24))
	part("House", Vector3.new(-49, 6, -28), Vector3.new(12, 12, 1))
	part("House", Vector3.new(-31, 6, -28), Vector3.new(12, 12, 1))
	part("House", Vector3.new(-40, 10, -28), Vector3.new(6, 4, 1))
	part("Roof", Vector3.new(-40, 12.5, -40), Vector3.new(32, 1, 26))
	part("Table", Vector3.new(-46, 1.5, -46), Vector3.new(5, 3, 4))
	-- The wall with a gap of 8 studs.
	part("Wall", Vector3.new(-32, 5, 10), Vector3.new(96, 10, 1))
	part("Wall", Vector3.new(52, 5, 10), Vector3.new(56, 10, 1))
	-- Stairs with 12 steps up to a platform.
	for index = 1, 12 do
		part("Step", Vector3.new(45, index / 2, -14 - index * 1.5), Vector3.new(10, index, 1.5))
	end
	part("Platform", Vector3.new(45, 11.5, -44), Vector3.new(24, 1, 22))
	part("Pillar", Vector3.new(35, 5.5, -53), Vector3.new(2, 11, 2))
	part("Pillar", Vector3.new(55, 5.5, -53), Vector3.new(2, 11, 2))
	-- A ladder up to a roof.
	part("Shed", Vector3.new(45, 5, 45), Vector3.new(18, 10, 18))
	part("Ladder", Vector3.new(35, 6, 45), Vector3.new(2, 12, 2), { ClassName = "TrussPart" })
	-- Crates that can only be gone around or jumped onto.
	part("Crate", Vector3.new(-5, 2, 25), Vector3.new(4, 4, 4))
	part("Crate", Vector3.new(12, 1.5, -45), Vector3.new(6, 3, 6))
	part("Tree", Vector3.new(-15, 8, -8), Vector3.new(3, 16, 3))
	part("Tree", Vector3.new(18, 8, -25), Vector3.new(3, 16, 3))
	part("Tree", Vector3.new(-30, 8, 28), Vector3.new(3, 16, 3))
	-- What nobody should walk on.
	part("Lava", Vector3.new(-45, 0.1, 45), Vector3.new(24, 0.2, 24))
	BotMap.waitsForTouch(world, part("Shop", Vector3.new(-10, 0.1, 40), Vector3.new(10, 0.2, 10)))
	local seats = {}
	for index, spot in { Vector3.new(0, 1, -20), Vector3.new(4, 1, -20), Vector3.new(10, 1, 50) } do
		seats[index] = part("Bench", spot, Vector3.new(3, 2, 2), { ClassName = "Seat" })
	end
	return seats
end

--- Boots the server with the owner Olga in the middle. Without furniture there is only the floor, with "nothing" not even that.
function BotMap.new(options)
	options = options or {}
	local configure = options.configure
	options.creatorId = 1
	-- As in every new experience.
	if options.newJoints == nil then
		options.newJoints = true
	end
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		if configure then
			configure(config)
		end
	end
	local world = Harness.new(options)
	local map = { world = world, seats = {}, seen = 0 }
	local workspace = world.game.Workspace
	workspace.Baseplate:Destroy()
	workspace:FindFirstChildOfClass("SpawnLocation").CFrame =
		CFrame.new(options.spawn or Vector3.new(-65, 0.5, 0))
	map.floor = BotMap.part(world, "Floor", Vector3.new(0, -2, 0), options.floor or Vector3.new(160, 4, 160))
	if options.furniture ~= false then
		map.seats = furnish(world)
	end
	world:bootServer()
	world:run(0.5)
	map.owner = world:addPlayer({ Name = "Olga", UserId = 1 })
	world:run(0.5)
	local request = Harness.remotes(world).Request

	--- Puts somebody on the ground somewhere, or higher.
	function map.put(player, x, z, y)
		player.Character:PivotTo(CFrame.new(x, y or 3, z))
	end
	map.put(map.owner, 0, 0)

	--- Runs a command and returns whether it worked and what it says.
	function map.run(player, text)
		local response = world:invokeRemote(player, request, "run", text)
		assert(response.Ok, response.Message)
		local last = response.Results[#response.Results]
		return last.Ok, last.Message
	end

	local Services = world.root.proxy.Server.Services
	local Copies = world:require(Services.Copies)
	local Sender = world:require(world.root.proxy.Features.Bots.Server.Bots.Sender)
	-- Which entry of the stream belongs to which copy: it is the last one that was new before that.
	local newest, entries, standins, order = nil, {}, setmetatable({}, { __mode = "k" }), 0
	local put, addLight = Sender.Put, Copies.AddLight
	Sender.Put = function(entry)
		if not entries[entry] then
			entries[entry] = true
			newest = entry
		end
		return put(entry)
	end
	Copies.AddLight = function(...)
		local entry = newest
		local remove, copy = addLight(...)
		order += 1
		local root = setmetatable({}, {
			__index = function(_, key)
				local place, facing = Copies.PlaceOf(copy)
				if key == "Position" then
					return place
				elseif key == "CFrame" then
					return CFrame.new(place) * CFrame.Angles(0, facing, 0)
				end
				error(`the stand-in has no {key}`)
			end,
		})
		standins[copy] = {
			Order = order,
			Copy = copy,
			Entry = entry,
			HumanoidRootPart = root,
		}
		return remove, copy
	end

	--- A stand-in for everyone that has a place, from the oldest on.
	function map.bodies()
		local list = {}
		for _, copy in Copies.GetAll() do
			if standins[copy] then
				table.insert(list, standins[copy])
			end
		end
		table.sort(list, function(a, b)
			return a.Order < b.Order
		end)
		return list
	end

	--- The real bodies in the world, of whoever something holds.
	function map.real()
		local list, name = {}, Harness.nameOf(world, "KeystoneCopy")
		for _, child in workspace:GetChildren() do
			if child.Name == name then
				table.insert(list, child)
			end
		end
		return list
	end

	--- Everything about bots that only the server knows.
	function map.service()
		return world:require(world.root.proxy.Features.Bots.Server.Bots)
	end

	--- Lets time pass, and calls something with the bodies after every step.
	function map.live(seconds, after, step)
		step = step or 1 / 30
		for _ = 1, math.ceil(seconds / step - 1e-6) do
			world:step(step)
			if after then
				after(map.bodies(), step)
			end
		end
	end

	return map
end

return BotMap
