--[[
	Ways to go for a character, played by hand because the harness has no physics:

		local walk = Walk.new(world, bob, Vector3.new(0, 3, 0))
		walk.go(4, 16, 90)          -- 4 seconds at 16 studs/s, heading 90 degrees
		walk.jump(16, 90)           -- a jump while going on
		walk.lag(0.9, 16, 90)       -- the same, but nothing arrives until it is over
		walk.stand(1)
		walk.leap(Vector3.new(60, 0, 0))
]]
local Harness = require("./Harness")

local Vector3, CFrame, Enum = Harness.types.Vector3, Harness.types.CFrame, Harness.types.Enum
local State = Enum.HumanoidStateType

local FRAME = 1 / 60
--- What arrives from a device: every third frame.
local SENDS = 3

local Walk = {}

--- `step` replaces the way that time passes, for a film that has its own.
function Walk.new(world, player, start, step)
	local position, frames = start, 0
	local walk = {}

	local function pass()
		if step then
			step()
		else
			world:step(FRAME)
		end
	end
	local function send(velocity, heading, state)
		local character = player.Character
		local root = character.HumanoidRootPart
		character:PivotTo(CFrame.new(position) * CFrame.Angles(0, math.rad(-heading), 0))
		root.AssemblyLinearVelocity = velocity
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid:GetState() ~= state then
			humanoid:ChangeState(state)
		end
	end
	--- Goes on for some seconds. Height is a function of the time that says how high it is above the start.
	local function move(seconds, speed, heading, options)
		local direction = CFrame.Angles(0, math.rad(-heading), 0).LookVector
		local base, time = position.Y, 0
		while time < seconds - 1e-4 do
			time += FRAME
			frames += 1
			local up = if options.height then options.height(time) else 0
			local before = position
			position = Vector3.new(
				position.X + direction.X * speed * FRAME,
				base + up,
				position.Z + direction.Z * speed * FRAME
			)
			if not options.isLost and frames % SENDS == 0 then
				send((position - before) / FRAME, heading, options.state or State.Running)
			end
			pass()
		end
		if options.isLost then
			send(direction * speed, heading, State.Running)
		end
	end

	function walk.go(seconds, speed, heading)
		move(seconds, speed, heading, {})
	end
	function walk.jump(speed, heading, height)
		local most, long = height or 7, 0.8
		move(long / 2, speed, heading, {
			state = State.Jumping,
			height = function(time)
				return most * (1 - (1 - time / (long / 2)) ^ 2)
			end,
		})
		move(long / 2, speed, heading, {
			state = State.Freefall,
			height = function(time)
				return -most * math.min(1, time / (long / 2)) ^ 2
			end,
		})
	end
	function walk.lag(seconds, speed, heading)
		move(seconds, speed, heading, { isLost = true })
	end
	function walk.stand(seconds, heading)
		move(seconds, 0, heading or 0, {})
	end
	--- Goes up and hangs in the air, whatever the state says.
	function walk.rise(seconds, studs, speed, heading)
		move(seconds, speed, heading, {
			height = function(time)
				return studs * time / seconds
			end,
		})
	end
	--- Is somewhere else at once.
	function walk.leap(by)
		position += by
		send(Vector3.zero, 0, State.Running)
		pass()
	end
	function walk.getPosition()
		return position
	end
	--- For when the server put them somewhere.
	function walk.setPosition(at)
		position = at
	end
	return walk
end

--- Twenty seconds with something of everything: an honest start, a bad connection, and then cheating. Find is called
--- with the name of a check and its numbers when the anti-cheat would find something, and back when it puts them back.
function Walk.story(walk, find, back)
	walk.go(3, 16, 0)
	walk.jump(16, 0)
	walk.go(1.5, 16, 40)
	walk.lag(0.9, 16, 40)
	walk.go(2, 16, 80)
	walk.stand(0.8, 80)
	walk.go(1.2, 42, 100)
	find("Speed", { 41, 18 })
	walk.go(0.6, 46, 100)
	back()
	walk.stand(0.6, 100)
	walk.go(1.4, 16, 170)
	walk.stand(0.5, 170)
	walk.leap(Vector3.new(34, 0, 22))
	find("Teleport", { 40, 9 })
	walk.stand(0.7, 170)
	walk.rise(1.6, 14, 12, 200)
	find("Hover", { 14 })
	walk.go(2, 14, 220)
end

return Walk
