--!strict
--[[
	Takes this player through portals. Their own device does it, since it simulates their character, so there is no moment of standing
	before the wall. The server has announced it to the anti-cheat by then, see Server/Portals, and puts back whoever goes
	through one that they may not.

	They keep their speed and direction, and the camera turns along within a moment. The portal that they came out of lets them in again
	only after they have left it. One whose other side is blocked, or where a body that large doesn't fit, is a wall like any other.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Body = require("@Features/Gadgets/Client/Effects/Ride/Body")
local EffectRunner = require("@Client/EffectRunner")
local Fling = require("@Features/Gadgets/Client/Effects/Ride/Fling")
local Holes = require("@Features/Gadgets/Shared/Portals")
local LocalCharacter = require("@Client/LocalCharacter")
local Motion = require("@Client/Theme/Motion")
local MoveInput = require("@Client/MoveInput")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Scope = require("@Client/Core/Scope")

--- Two that lead to each other, for whoever may go through.
export type Way = { Id: number, From: CFrame, To: CFrame, ToId: number }

--- Effects of Keystone that hold somebody, and those that move them by themselves, which go on doing that on the other side.
local FREE = { Holes.EFFECT, "Ride", "Swing" }
--- Seconds that the camera takes to turn, and a name for its step.
local TURNS, NAME = 0.28, "KeystonePortalTurn"
--- Studs per second from which on they fly out rather than walk.
local FLIES = 26
--- Studs that something else has moved them when that is no way of their own.
local JUMPS = 14
--- Studs from the middle of a hole below them, and seconds until they get there, within which a fall is guided to it. How much of the
--- way to it they make up for per second.
local GUIDED, SOON, GUIDES = 12, 2, 3

--- Whether the camera is being turned.
local isTurning = false

local function stopTurning()
	if isTurning then
		isTurning = false
		RunService:UnbindFromRenderStep(NAME)
	end
end

--- Turns the camera around the player by an angle.
local function turnCamera(scope: Scope.Scope, angle: number)
	local camera = Workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom or MoveInput.IsTaken() then
		return
	end
	local function turn(by: number)
		local focus = camera.Focus.Position
		camera.CFrame = CFrame.new(focus) * CFrame.Angles(0, by, 0) * CFrame.new(-focus) * camera.CFrame
	end
	stopTurning()
	if Motion.Reduced:get() then
		turn(angle)
		return
	end
	local done, since = 0, 0
	isTurning = true
	-- Before Roblox's own step, which goes on from wherever the camera looks.
	RunService:BindToRenderStep(NAME, Enum.RenderPriority.Camera.Value - 1, function(dt: number)
		since += dt
		local share = math.clamp(since / TURNS, 0, 1)
		local eased = 1 - (1 - share) ^ 3
		turn(angle * (eased - done))
		done = eased
		if share >= 1 or scope:IsDestroyed() then
			stopTurning()
		end
	end)
end

--- Where somebody comes out who goes in, or nil when something that stays there is in the way.
local function exitOf(way: Way, walker: Holes.Walker): Holes.Walker?
	local overlap = OverlapParams.new()
	overlap.RespectCanCollide = true
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	local bodies: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(bodies, player.Character)
		end
	end
	overlap.FilterDescendantsInstances = bodies
	local function isFree(place: Vector3): boolean
		local frame, size = Holes.Room(place, walker.Standing)
		for _, part in Workspace:GetPartBoundsInBox(frame, size, overlap) do
			if part.Anchored then
				return false
			end
		end
		return true
	end
	local exit = Holes.Exit(way.From, way.To, walker)
	if isFree(exit.Place) then
		return exit
	end
	-- There may be something at one side only.
	exit.Place = Holes.Spot(way.To, walker.Standing)
	return if isFree(exit.Place) then exit else nil
end

--- How fast somebody goes to the side who falls to a hole in the floor, so that a long fall through it doesn't end beside it. Nil
--- when there is none below them. Not to the one that they came out of, or they would never get away from that.
local function guide(ways: { Way }, from: CFrame?, place: Vector3, velocity: Vector3): Vector3?
	if velocity.Y > -5 then
		return nil
	end
	for _, way in ways do
		local offset = way.From.Position - place
		local level = offset * Vector3.new(1, 0, 1)
		if
			way.From ~= from
			and way.From.LookVector.Y > 0.9
			and offset.Y < 0
			and offset.Y / velocity.Y < SOON
			and level.Magnitude < GUIDED
			-- Not one that they fly over.
			and (level - velocity * Vector3.new(1, 0, 1) * (offset.Y / velocity.Y)).Magnitude < GUIDED
		then
			return level * GUIDES
		end
	end
	return nil
end

return function(scope: Scope.Scope, getWays: () -> { Way }, onPass: (from: number, to: number) -> ())
	scope:Add(stopTurning)
	scope:Add(LocalCharacter.Watch(function(own): () -> ()
		local mine = Scope.new()
		local humanoid, root = own.Humanoid, own.Root
		local body = Body(mine, own, "KeystonePortalWalk", FREE)
		--- The one that they came out of last, and the same until they have left it.
		local out: CFrame?, left: CFrame? = nil, nil
		local fling = Fling(mine, own, FREE, function(velocity)
			return guide(getWays(), out, root.Position, velocity)
		end)
		local last = root.Position

		local function pass(way: Way, walker: Holes.Walker, exit: Holes.Walker)
			left, out = way.To, way.To
			last = exit.Place
			-- Only around Y, whatever they lean.
			local turned = Holes.Turn(walker.Look, exit.Look)
			root.CFrame = CFrame.new(exit.Place) * CFrame.lookAt(Vector3.zero, exit.Look)
			root.AssemblyLinearVelocity = exit.Velocity
			root.AssemblyAngularVelocity = Vector3.zero
			onPass(way.Id, way.ToId)
			turnCamera(scope, turned)
			Own.PassedAt, Own.PassedWith = os.clock(), exit.Velocity.Magnitude
			if EffectRunner.Has("Ride") or EffectRunner.Has("Swing") or (Own.Burn or 0) > 0 then
				-- That goes on with this speed by itself.
				return
			elseif exit.Velocity.Magnitude > FLIES or math.abs(way.To.LookVector.Y) > 0.5 then
				fling.Start(exit.Velocity)
			end
		end

		mine:Connect(RunService.PreSimulation, function(delta: number)
			local place = root.Position
			local isJump = (place - last).Magnitude
				> JUMPS + root.AssemblyLinearVelocity.Magnitude * delta * 2
			last = place
			local ways = getWays()
			if #ways == 0 or isJump or body.IsKept() then
				return
			end
			local standing = body.Standing()
			if left then
				if Holes.IsAt(left, place, standing) then
					return
				end
				left = nil
			end
			local walker: Holes.Walker = {
				Place = place,
				Velocity = root.AssemblyLinearVelocity,
				Look = root.CFrame.LookVector * Vector3.new(1, 0, 1),
				Standing = standing,
			}
			-- Whoever pushes against the wall has no speed any more, but wants to go in.
			local wish = humanoid.MoveDirection
			if walker.Velocity.Magnitude < 4 and wish.Magnitude > 0.1 then
				walker.Velocity = wish * math.max(humanoid.WalkSpeed, 4)
			end
			for _, way in ways do
				if Holes.Enters(way.From, walker, math.min(delta, 0.05) * 1.5) then
					local exit = exitOf(way, walker)
					if exit then
						pass(way, walker, exit)
						return
					end
				end
			end
		end)
		return function()
			mine:Destroy()
		end
	end))
end
