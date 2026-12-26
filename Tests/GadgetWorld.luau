--!nocheck
--[[
	A place for the portal gun, the grapple hook, the jetpack and the hoverboard, in which the devices of players really run: their
	bodies are moved by the constraints on them, by walking, jumping and falling, as in FloodMap, and the whole anti-cheat watches what
	the server sees of that. It isn't Roblox, so nothing is said about how it feels.

		local map = GadgetWorld.new()
		local bob = map.join("Bob", 30)
		map.arm(bob, "grapple")
		map.live(2, function() ... end)
		map.needClean("swinging")

	There is a floor 2000 studs wide at height 0, a wall at z = -40 that is 80 studs wide and 60 high, a roof 40 studs over the place
	around (100, 0), and a tower of 30 studs at x = -100.
]]

local FloodMap = require("./FloodMap")
local Harness = require("./Harness")
local Instances = require("./Harness/Instances")
local Place = require("./Fixtures/anticheat/Place")
local ShowWorld = require("./ShowWorld")

local Types = Harness.types
local CFrame, Enum, Vector3 = Types.CFrame, Types.Enum, Types.Vector3

local GadgetWorld = { STEP = 1 / 30 }

GadgetWorld.TOOLS = {
	portalgun = "Portal Gun",
	grapple = "Grapple Hook",
	hoverboard = "Hoverboard",
	rocketlauncher = "Rocket Launcher",
	gravitygun = "Gravity Gun",
}
local OWNER, ADMIN = 1, 20

function GadgetWorld.new(options)
	options = options or {}
	local place = Place.new({
		creatorId = OWNER,
		gameId = 99,
		ping = options.ping or 0.1,
		platform = options.platform,
		viewport = options.viewport,
		configure = function(config)
			config.Limits.CommandBurst = 100000
			for _, role in config.Roles do
				if role.Id == "admin" then
					role.Members.Users = { ADMIN }
				end
			end
			for _, name in { "flood", "tornado", "tag" } do
				config.Commands[name] = { Cooldown = 0 }
			end
			if options.configure then
				options.configure(config)
			end
		end,
	})
	place:arm()
	local world = place.world
	local workspace = world.game.Workspace
	workspace.Baseplate:Destroy()
	local map = { place = place, world = world, bodies = {}, people = {} }

	function map.part(name, position, size, more)
		local properties =
			{ Name = name, Anchored = true, Size = size, Position = position, Parent = workspace }
		for key, value in more or {} do
			properties[key] = value
		end
		return ShowWorld.create(world, "Part", properties)
	end
	map.floor = map.part("Floor", Vector3.new(0, -1, 0), Vector3.new(2000, 2, 2000))
	map.wall = map.part("Wall", Vector3.new(0, 30, -41), Vector3.new(80, 60, 2))
	map.roof = map.part("Roof", Vector3.new(100, 41, 0), Vector3.new(50, 2, 50))
	map.tower = map.part("Tower", Vector3.new(-100, 15, 0), Vector3.new(20, 30, 20))

	function map.server(path)
		return place:module(path)
	end

	--- Somebody whose device runs, where they are to stand.
	function map.join(name, id, at)
		local player = place:join(name, { UserId = id, AccountAge = 1000 })
		world:run(0.3)
		player.Character:PivotTo(at or CFrame.new(0, 3, 0))
		local client = world:bootClient(player, { platform = options.platform })
		world:run(0.5)
		local body = FloodMap.body(world, player, client)
		body.Jump = false
		function body.Movers()
			return client:run(function()
				local mover, turner = nil, nil
				for _, one in body.Root():GetDescendants() do
					if one:IsA("LinearVelocity") and one.Enabled then
						local most = one.MaxForce
						mover = {
							Enabled = true,
							VectorVelocity = one.VectorVelocity,
							MaxAxesForce = Vector3.new(most, most, most),
						}
					elseif one:IsA("AlignOrientation") and one.Enabled then
						turner = one
					end
				end
				return mover, turner
			end)
		end
		--- How many constraints have them now.
		function body.Taken()
			return client:run(function()
				local count = 0
				for _, one in body.Root():GetDescendants() do
					count += if one:IsA("LinearVelocity") and one.Enabled then 1 else 0
				end
				return count
			end)
		end
		function body.Look(way)
			client:run(function()
				local root = body.Root()
				local camera = workspace.CurrentCamera
				camera.CFrame =
					CFrame.lookAt(root.Position - way.Unit * 12 + Vector3.new(0, 3, 0), root.Position)
			end)
		end
		function body.Has(effect)
			return map.server("Effects").Has(player, effect)
		end
		table.insert(map.bodies, body)
		map.people[name] = player
		return body
	end

	function map.try(player, text)
		return ShowWorld.run(world, player, text)
	end
	function map.run(player, text, fragment)
		return ShowWorld.succeed(world, player, text, fragment)
	end

	function map.toolOf(player, command)
		for _, container in { player:FindFirstChild("Backpack"), player.Character } do
			local tool = container and container:FindFirstChild(GadgetWorld.TOOLS[command])
			if tool then
				return tool
			end
		end
		return nil
	end

	--- Gives somebody a tool and puts it into their hand.
	function map.arm(body, command, words, by)
		local player = body.Player
		map.run(by or map.owner.Player, `{command} {player.Name}{if words then ` {words}` else ""}`)
		local tool = map.toolOf(player, command)
		assert(tool, "there is no tool")
		player.Character.Humanoid:EquipTool(tool)
		map.live(0.4)
		return tool
	end

	--- A request for a tool, aimed at a place from above and behind somebody.
	function map.use(body, kind, at, extra)
		local from = body.Root().Position + Vector3.new(0, 1.5, 0)
		local payload = { Origin = from, Direction = (at - from).Unit }
		for name, value in extra or {} do
			payload[name] = value
		end
		return world:invokeRemote(body.Player, Harness.remotes(world).Request, kind, payload)
	end

	--- Lets time pass, for whoever moves as well.
	function map.live(seconds, after)
		local step = GadgetWorld.STEP
		for _ = 1, math.ceil(seconds / step - 1e-6) do
			world:step(step)
			for _, body in map.bodies do
				if body.Player.Parent and body.Player.Character then
					FloodMap.simulate(world, body, step)
				end
			end
			for _, copy in workspace:GetChildren() do
				if copy.Name == Harness.nameOf(world, "KeystoneCopy") then
					FloodMap.pull(copy, step)
				end
			end
			if after then
				after(step)
			end
		end
	end

	--- What the anti-cheat had against somebody since the last time.
	function map.incidents()
		local Checks = place:module("AntiCheat.Checks")
		local lines = {}
		for _, incident in place.incidents do
			if Checks.All[incident.Check].Weight ~= 0 or incident.Points then
				table.insert(
					lines,
					`{incident.Check} by {incident.Player.Name} ({table.concat(incident.Numbers, ", ")})`
				)
			end
		end
		table.clear(place.incidents)
		return lines
	end
	function map.needClean(doing)
		local lines = map.incidents()
		assert(#lines == 0, `{doing}: {table.concat(lines, "; ")}`)
		world:assertNoErrors()
	end

	--- What each device was told about an effect.
	function map.news(player, effect)
		local news = {}
		for _, entry in world.traffic do
			if
				entry.direction == "client"
				and entry.player == player.Name
				and entry.arguments[1] == "effectData"
				and entry.arguments[2].Name == effect
			then
				table.insert(news, entry.arguments[2].Data)
			end
		end
		return news
	end

	--- Lets somebody look at a place, with the mouse in the middle of the screen, until they are told otherwise.
	function map.aim(body, at)
		body.Client:run(function()
			local camera = workspace.CurrentCamera
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(body.Root().Position + Vector3.new(0, 2, 0), at)
		end)
		body.Client:hover(body.Client.side.viewport / 2)
	end

	--- Presses the button of the tool in their hand, or lets go of it.
	function map.trigger(body, isDown)
		body.Client:run(function()
			local tool = body.Player.Character:FindFirstChildOfClass("Tool")
			if isDown then
				tool:Activate()
			else
				tool:Deactivate()
			end
		end)
	end

	--- Puts into a part what Roblox puts there when a script uses its Touched.
	function map.watch(part)
		Instances.build(world, "TouchTransmitter", { Name = "TouchInterest" }, Instances.record(part))
	end

	--- Holds jump, or lets go of it.
	function map.jump(body, isDown)
		body.Client:holdJump(isDown)
	end

	map.owner = map.join("Owner", OWNER, CFrame.new(0, 3, 60))
	map.live(options.settle or 5)
	place.incidents = {}
	return map
end

return GadgetWorld
