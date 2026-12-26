--!strict
--[[
	Flies this player's character with the jetpack on their back, see Shared/Jetpack for how. Holding jump in the air lights it:
	right away with a second press, or a moment after a jump that is still held. Everything else, such as walking and falling
	without ever having lit it, is left to Roblox. It leaves whoever hangs on a rope alone, and takes them when they have let go.

	Client/Effects/Jets draws the fire for everybody, and is told by Ride/Own how much this one burns.

	Params: Fuel, the seconds that a full tank lasts, or 0 for one that never runs empty.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Body = require("@Features/Gadgets/Client/Effects/Ride/Body")
local FuelBar = require("@Features/Gadgets/Client/Effects/Ride/FuelBar")
local Jetpack = require("@Features/Gadgets/Shared/Jetpack")
local LocalCharacter = require("@Client/LocalCharacter")
local MoveInput = require("@Client/MoveInput")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Scope = require("@Client/Core/Scope")
local State = require("@Client/Core/State")
local Turn = require("@Features/Gadgets/Client/Effects/Ride/Turn")
local Wish = require("@Features/Gadgets/Client/Effects/Ride/Wish")

local LEVEL = Vector3.new(1, 0, 1)
local UP = { Enum.KeyCode.Space, Enum.KeyCode.ButtonA }
--- Studs over the ground from which on somebody is in the air, and at which they have landed.
local AIR, LANDED = 1.2, 0.4
--- Seconds that jump has to be held after a jump from the ground, in the air after a new press, and after the one that let go of a rope.
local HELD, PRESSED, LEAVES = 0.32, 0.06, 0.2
--- Studs per second of a fall that it brakes by itself, and how far down it looks for the ground.
local FALLS, LOOKS = 45, 220
--- Radians that it leans at most.
local LEANS = 0.44
--- Seconds of lying still in the air, such as on an edge that a ray misses, that count as standing.
local STILL = 0.35

return function(params: { [string]: any }): () -> ()
	local scope = Scope.new()
	local most: number = params.Fuel
	--- What is left, from 0 to 1, whether the bar shows it, and whether they have ever flown.
	local left, isFlown = State.value(1), State.value(false)
	local isUsed = State.value(false)
	FuelBar(scope, { Left = left, IsUsed = isUsed, IsFlown = isFlown, IsEndless = most <= 0 })

	scope:Add(LocalCharacter.Watch(function(own): () -> ()
		local mine = Scope.new()
		local humanoid, root = own.Humanoid, own.Root
		local body = Body(mine, own, "KeystoneJetpack", { "Swing" })
		local flight = Jetpack.new(most)
		local turn = Turn.new(root.CFrame)
		local airSince, pressedSince, stillSince = 0, 0, 0
		--- Whether jump was let go of since they left the ground.
		local wasFree = false
		local usedAt = -math.huge

		local function rest()
			body.Rest()
			stillSince = 0
		end
		local function fly(isUp: boolean, ground: Body.Ground?, dt: number)
			local before = root.AssemblyLinearVelocity
			local wish = Wish(humanoid)
			local velocity = Jetpack.Step(
				flight,
				before,
				wish,
				isUp,
				Workspace.Gravity,
				if ground then math.max(ground.Height, 0) else nil,
				dt
			)
			local flat = velocity * LEVEL
			-- Towards where it goes, and a little more towards where they steer.
			local lean = flat / Jetpack.SPEED * 0.7 + wish * 0.3
			lean = if lean.Magnitude > 1 then lean.Unit else lean
			local facing = Turn.Locked() or (if flat.Magnitude > 3 then flat else Vector3.zero)
			body.Move(velocity, turn.Step(facing, lean * LEANS, dt))
		end

		mine:Connect(RunService.PreSimulation, function(delta: number)
			local dt = math.min(delta, 0.1)
			local ground = body.Ground(if body.IsTaken() then LOOKS else AIR)
			local isInAir = ground == nil or ground.Height > AIR
			local flung = Own.EndFling
			local isKept = body.IsKept() or Own.Rope ~= nil
			local isPressed = not isKept
				and not MoveInput.IsTaken()
				and (humanoid.Jump or MoveInput.IsDown(UP))
			airSince = if isInAir then airSince + dt else 0
			wasFree = isInAir and (wasFree or not isPressed)
			pressedSince = if isPressed then pressedSince + dt else 0

			--- Whether they fall so fast that it has to brake now.
			local function mustBrake(): boolean
				local fall = -root.AssemblyLinearVelocity.Y
				if fall <= FALLS then
					return false
				end
				local below = body.Ground(LOOKS)
				ground = below
				return below ~= nil and below.Height < Jetpack.BrakeAt(fall) + 2 * fall * dt + 4
			end
			if
				flung
				and not isKept
				and ((pressedSince > LEAVES and Jetpack.CanStart(flight)) or mustBrake())
			then
				flung()
				flung = nil
			end
			if isKept or flung then
				rest()
				turn = Turn.new(root.CFrame)
			elseif body.IsTaken() then
				fly(isPressed, ground, dt)
				local isStill = root.AssemblyLinearVelocity.Magnitude < 1 and not isPressed
				stillSince = if isStill then stillSince + dt else 0
				local up = root.AssemblyLinearVelocity.Y
				if (ground and ground.Height < LANDED and up < 2 and not isPressed) or stillSince > STILL then
					rest()
				end
			elseif isInAir then
				local isLit = isPressed
					and Jetpack.CanStart(flight)
					and (if wasFree then pressedSince > PRESSED else airSince > HELD)
				if isLit or mustBrake() then
					turn = Turn.new(root.CFrame)
					fly(isLit, ground, dt)
					if isLit then
						isFlown:set(true)
					end
				end
			end
			if not isInAir or isKept then
				Jetpack.Rest(flight, most, dt)
			end

			Own.Burn = flight.Burn
			if most > 0 then
				-- In steps, so that the bar isn't told in every frame.
				left:set(math.ceil(flight.Fuel / most * 100) / 100)
				local now = os.clock()
				if flight.Fuel < most then
					usedAt = now
				end
				isUsed:set(now - usedAt < 1.2)
			end
		end)
		return function()
			Own.Burn = nil
			isUsed:set(false)
			mine:Destroy()
		end
	end))
	return function()
		scope:Destroy()
	end
end
