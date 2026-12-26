--[[
	A server with a fight against the giant of ;boss, for the specs about that. The harness has no physics, so people are put where they
	would be, and what the giant does next can be chosen instead of waited for.
]]

local Harness = require("./Harness")
local ShowWorld = require("./ShowWorld")
local World = require("./Harness/World")

local Types = Harness.types
local CFrame, Vector3 = Types.CFrame, Types.Vector3

local BossWorld = {}

--- Joints where Roblox has them. In the harness all are in the middle of their parts.
local build = World.buildCharacter
function World:buildCharacter(...)
	local record = build(self, ...)
	for _, motor in record.proxy:GetDescendants() do
		if motor:IsA("Motor6D") then
			local part, to = motor.Part1, motor.Part0
			local up = if part.Name == "Head" or part.Name:find("Torso") then -0.5 else 0.5
			local pivot = part.CFrame * CFrame.new(0, part.Size.Y * up, 0)
			motor.C0, motor.C1 = to.CFrame:ToObjectSpace(pivot), part.CFrame:ToObjectSpace(pivot)
		end
	end
	return record
end

function BossWorld.server(world, path)
	local module = world.game.ServerScriptService.Keystone.Server
	for name in string.gmatch(path, "[^.]+") do
		module = module[name]
	end
	return world:require(module)
end

function BossWorld.shared(world, name)
	return world:require(world.root.proxy.Shared[name])
end

--- A server with people on a wide floor, see ShowWorld.start.
function BossWorld.start(options)
	options = options or {}
	options.cooldowns = { "boss" }
	return ShowWorld.start(options)
end

--- The fight that is on, as Services/Boss has it, or nil.
function BossWorld.fight(world)
	return BossWorld.server(world, "Services.Boss").Get()
end

--- Starts a fight and lets the giant arrive. Returns the fight.
function BossWorld.begin(world, people, line)
	ShowWorld.succeed(world, people.owner, line or "boss bob")
	local fight = BossWorld.fight(world)
	assert(fight, "there is no fight")
	return fight
end

--- Seconds of the shared clock.
function BossWorld.now(world)
	return world.game.Workspace:GetServerTimeNow()
end

--- Lets it arrive, and stand there until it is told what to do.
function BossWorld.arrive(world, people, line)
	local fight = BossWorld.begin(world, people, line)
	local Timeline = BossWorld.shared(world, "BossTimeline")
	local queue = {}
	local mind = fight.Mind
	fight.Mind = {
		Next = function(_, view)
			local kind, more = table.unpack(table.remove(queue, 1) or { "idle", { Seconds = 0.2 } })
			local act = mind:Make(view, kind)
			act.Pace = 1
			for name, value in more or {} do
				act[name] = value
			end
			return act
		end,
		Make = function(_, view, kind)
			return mind:Make(view, kind)
		end,
	}
	--- Makes it do something as soon as it is done with what it does.
	local function order(kind, more)
		table.insert(queue, { kind, more })
	end
	world:run(fight.Act.At - BossWorld.now(world) + Timeline.Length(fight.Act) + 0.1)
	return fight, order
end

--- Lets time pass until something is so. Returns the seconds that it took, or nil.
function BossWorld.waitFor(world, seconds, isSo)
	for step = 1, seconds * 20 do
		world:run(0.05)
		if isSo() then
			return step / 20
		end
	end
	return nil
end

--- Somebody who fights, as the fight has them.
function BossWorld.fighter(fight, player)
	return fight.All[player]
end

--- Where somebody would aim their camera to hit a place, as the payload of a request.
function BossWorld.aimAt(player, place)
	local from = player.Character.HumanoidRootPart.Position + Vector3.new(0, 2, 0)
	return { Origin = from, Direction = (place - from).Unit }
end

--- Sends a request to the server as somebody's device would.
function BossWorld.ask(world, player, ...)
	return world:invokeRemote(player, Harness.remotes(world).Request, ...)
end

return BossWorld
