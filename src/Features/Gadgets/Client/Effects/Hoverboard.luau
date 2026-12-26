--!strict
--[[
	Rides this player's hoverboard while they have it out, see Shared/Hoverboard for how. The board itself is built by the server and
	hangs on the character, so it leans and turns along with that. Client/Effects/Boards draws its light and trail for everybody.

	Jump jumps, and a second time in the air turns around once.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Body = require("@Features/Gadgets/Client/Effects/Ride/Body")
local Follow = require("@Client/Effects/Wield/Follow")
local LocalCharacter = require("@Client/LocalCharacter")
local MoveInput = require("@Client/MoveInput")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Riding = require("@Features/Gadgets/Shared/Hoverboard")
local Scope = require("@Client/Core/Scope")
local Waters = require("@Client/Effects/Surge/Waters")
local Wish = require("@Features/Gadgets/Client/Effects/Ride/Wish")

local UP = { Enum.KeyCode.Space, Enum.KeyCode.ButtonA }
--- Seconds of its way that it looks ahead, so that it rises before a step, and studs at least and at most.
local AHEAD, NEAR, FAR = 0.11, 1.4, 6
--- Studs that something ahead can be higher and still be ridden up.
local STEP = 2.6
--- Studs per second of a fall that is felt when it lands.
local LANDS = 14
--- Slopes steeper than that are walls.
local STEEP = 0.45

return function(_: { [string]: any }): () -> ()
	local scope = Scope.new()
	local current: LocalCharacter.Parts? = nil
	scope:Add(LocalCharacter.Watch(function(own): () -> ()
		current = own
		return function()
			current = nil
		end
	end))

	--- What it floats on: whatever is highest of what is below, just ahead, and the water.
	local function feel(body: Body.Body, own: LocalCharacter.Parts, velocity: Vector3): Riding.Ground?
		local thick = Riding.THICK
		local below = body.Ground(Riding.FEELS + thick, nil, true)
		local flat = velocity * Vector3.new(1, 0, 1)
		local found: Riding.Ground? = if below
			then { Height = below.Height - thick, Normal = below.Normal }
			else nil
		if flat.Magnitude > 4 then
			local way = flat.Unit * math.clamp(flat.Magnitude * AHEAD, NEAR, FAR)
			local ahead = body.Ground(Riding.FEELS + thick, way, true)
			if ahead and ahead.Normal.Y > STEEP and ahead.Height > -STEP then
				local height = ahead.Height - thick
				if found == nil or height < found.Height then
					found = { Height = height, Normal = if found then found.Normal else ahead.Normal }
				end
			end
		end
		local level = Waters.LevelAt(own.Root.Position)
		if level then
			local height = own.Root.Position.Y - body.Standing() - thick - level
			if height < Riding.FEELS and (found == nil or height < found.Height) then
				-- Out of the deep no faster than it can come up.
				found = { Height = math.max(height, -4), Normal = Vector3.yAxis }
			end
		end
		return found
	end

	Follow(scope, "KeystoneBoard", function(held)
		local own = current
		if not own then
			return
		end
		local humanoid, root = own.Humanoid, own.Root
		local body = Body(held, own, "KeystoneHoverboard", { Riding.EFFECT })
		local look = root.CFrame.LookVector
		local ride = Riding.new(Riding.headingOf(look))
		local wasPressed, wasOver, fell = false, true, 0
		local passedAt = Own.PassedAt

		held:Connect(RunService.PreSimulation, function(delta: number)
			local dt = math.min(delta, 0.1)
			if body.IsKept() then
				if body.IsTaken() then
					body.Rest()
				end
				Own.Ride = nil
				ride = Riding.new(Riding.headingOf(root.CFrame.LookVector))
				return
			end
			local velocity = root.AssemblyLinearVelocity
			if Own.PassedAt ~= passedAt then
				passedAt = Own.PassedAt
				Riding.Throw(ride, Own.PassedWith)
				ride.Heading = if (velocity * Vector3.new(1, 0, 1)).Magnitude > 1
					then Riding.headingOf(velocity)
					else ride.Heading
			end
			local isPressed = not MoveInput.IsTaken() and (humanoid.Jump or MoveInput.IsDown(UP))
			local did: Riding.Trick? = nil
			local ground = feel(body, own, velocity)
			if isPressed and not wasPressed then
				velocity, did = Riding.Jump(ride, velocity)
			end
			wasPressed = isPressed
			velocity = Riding.Step(ride, velocity, Wish(humanoid), ground, Workspace.Gravity, dt)
			if ground and not wasOver and fell > LANDS then
				did = "land"
			end
			wasOver = ground ~= nil
			fell = if ground then 0 else -velocity.Y

			-- The board points along its way, and whoever stands on it looks to the side.
			local turned = CFrame.Angles(0, ride.Heading, 0)
				* CFrame.Angles(ride.Pitch, 0, 0)
				* CFrame.Angles(0, 0, ride.Lean)
				* CFrame.Angles(0, ride.Spin + Riding.STANCE, 0)
			body.Move(velocity, turned)
			local state = Own.Ride
			if state then
				state.Lean, state.IsUp, state.Did = ride.Lean, ground == nil, did or state.Did
			else
				Own.Ride = { Lean = ride.Lean, IsUp = ground == nil, Did = did }
			end
		end)
		held:Add(function()
			Own.Ride = nil
		end)
	end)
	return function()
		scope:Destroy()
	end
end
