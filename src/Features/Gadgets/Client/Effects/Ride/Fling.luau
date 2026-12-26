--!strict
--[[
	Lets this player fly on as fast as they came, until they land. Roblox would stop whoever falls as if they had only jumped.

		local fling = Fling(scope, own, { "Portal" })
		fling.Start(velocity)

	Guide can say how fast they go to the side while they don't steer, such as towards a hole that they fall to.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Body = require("./Body")
local LocalCharacter = require("@Client/LocalCharacter")
local Own = require("./Own")
local Scope = require("@Client/Core/Scope")
local Swinging = require("@Features/Gadgets/Shared/Grapple")
local Turn = require("./Turn")
local Wish = require("./Wish")

export type Fling = { Start: (velocity: Vector3) -> (), Stop: () -> () }

local LEVEL = Vector3.new(1, 0, 1)
--- Studs over the ground in which they have landed, studs per second upwards that aren't landing, and seconds at most.
local LANDED, RISES, LONGEST = 0.5, 4, 9
--- How far they lean into their way, by how fast that is.
local LEANS = 0.35

return function(
	scope: Scope.Scope,
	own: LocalCharacter.Parts,
	except: { string },
	guide: ((velocity: Vector3) -> Vector3?)?
): Fling
	local body = Body(scope, own, "KeystoneFling", except)
	local turn = Turn.new(own.Root.CFrame)
	local running: RBXScriptConnection? = nil
	local since = 0

	local function stop()
		if running then
			running:Disconnect()
			running = nil
			Own.EndFling = nil
		end
		body.Rest()
	end
	local function move(velocity: Vector3, dt: number)
		local flat = velocity * LEVEL
		local facing = Turn.Locked() or (if flat.Magnitude > 6 then flat else Vector3.zero)
		body.Move(velocity, turn.Step(facing, flat / Swinging.SPEED * LEANS, dt))
	end
	scope:Add(stop)
	return {
		Stop = stop,
		Start = function(velocity)
			since = os.clock()
			turn = Turn.new(own.Root.CFrame)
			move(velocity, 1 / 60)
			Own.EndFling = stop
			running = running
				or RunService.PreSimulation:Connect(function(delta: number)
					local dt = math.min(delta, 0.1)
					local now = own.Root.AssemblyLinearVelocity
					local ground = body.Ground(LANDED)
					local isFlying = os.clock() - since < LONGEST
					if
						body.IsKept()
						or not isFlying
						or (ground and now.Y < RISES and os.clock() - since > 0.1)
					then
						stop()
						return
					end
					local wish = Wish(own.Humanoid)
					local new = Swinging.Fall(now, wish, Workspace.Gravity, dt)
					local guided = if guide and wish.Magnitude < 0.1 then guide(now) else nil
					if guided then
						new = Vector3.new(guided.X, new.Y, guided.Z)
					end
					move(new, dt)
				end)
		end,
	}
end
