--!strict
--[[
	What everyone sees and hears of hoverboards: the light below them, a trail of light behind, spray over water, and how whoever rides
	one stands: sideways, with bent knees, arms out, and deeper when they land. Whoever rides fast sees lines of air fly by.

	How this player's own moves is known, see Ride/Own. That of others is worked out from how they move.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Air = require("@Features/Gadgets/Client/Effects/Ride/Air")
local Band = require("@Features/Gadgets/Client/Effects/Ride/Band")
local Disguise = require("@Shared/Disguise")
local Joints = require("@Client/Effects/Disaster/Joints")
local Look = require("@Features/Gadgets/Client/Effects/Ride/Look")
local Make = require("@Client/Effects/Wield/Make")
local New = require("@Client/Core/New")
local Own = require("@Features/Gadgets/Client/Effects/Ride/Own")
local Riding = require("@Features/Gadgets/Shared/Hoverboard")
local Scope = require("@Client/Core/Scope")
local Sounds = require("@Client/Sounds")
local Tiers = require("@Client/Effects/Lightning/Tiers")
local Waters = require("@Client/Effects/Surge/Waters")
local Wearers = require("@Features/Gadgets/Client/Effects/Ride/Wearers")

type Board = {
	Thrusters: { BasePart },
	Glows: { ParticleEmitter },
	Lines: { Band.Band },
	Light: PointLight,
	Spray: ParticleEmitter,
	SprayAt: BasePart,
	Joints: { [string]: Joints.Joint },
	--- How deep they stand, 0 to 1, and how fast that changes, like a spring.
	Crouch: number,
	Sinks: number,
	--- How far their arms are out, 0 to 1, and how far they lean.
	Arms: number,
	Lean: number,
	WasUp: boolean,
	Since: number,
	Height: number,
	IsWet: boolean,
	Level: number,
	Phase: number,
	Sound: Sounds.Loop,
}

--- The joints that stand on a board, for both kinds of bodies.
local WANTED = {
	LeftHip = { "LeftHip", "Left Hip" },
	RightHip = { "RightHip", "Right Hip" },
	LeftKnee = { "LeftKnee" },
	RightKnee = { "RightKnee" },
	LeftAnkle = { "LeftAnkle" },
	RightAnkle = { "RightAnkle" },
	LeftShoulder = { "LeftShoulder", "Left Shoulder" },
	RightShoulder = { "RightShoulder", "Right Shoulder" },
	Neck = { "Neck" },
	Waist = { "Waist" },
}
--- How deep they stand at rest, in the air and on a jump, and the spring that takes them there.
local STANDS, FLIES, LANDS = 0.42, 0.75, 9
local STIFF, DAMPED = 130, 15
--- Studs over the ground from which on somebody is in the air, seconds between looks, and studs that it looks down.
local UP, LOOKS, DEEP = 3.2, 0.1, 9
--- Studs per second at which the trail and the air are at their most.
local FAST = Riding.SPEED

return function(_: { [string]: any }): () -> ()
	local scope = Scope.new()
	local root = Make.Base(scope, "KeystoneBoards", Workspace)
	local tier = Tiers.pick().Name
	local player = Players.LocalPlayer
	local air = Air(scope)
	scope:Add(Sounds.Preload({ "BoardGlides", "BoardJumps" }))
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.RespectCanCollide = true
	rays.IgnoreWater = false
	local isRiding = false

	local function look(board: Board, wearer: Wearers.Wearer)
		board.Since = 0
		local first = board.Thrusters[1]
		local from = if first then first.Position else wearer.Root.Position
		rays.FilterDescendantsInstances = { wearer.Character }
		local hit = Workspace:Raycast(from + Vector3.yAxis, Vector3.new(0, -DEEP, 0), rays)
		local level = Waters.LevelAt(from)
		local floor = if hit then hit.Position.Y else -math.huge
		board.IsWet = (hit ~= nil and hit.Material == Enum.Material.Water)
			or (level ~= nil and level > floor and from.Y - level < DEEP)
		board.Level = math.max(floor, if level and board.IsWet then level else -math.huge)
		board.Height = from.Y - board.Level
		board.Joints = Joints.Find(wearer.Character, WANTED, board.Joints)
	end

	--- What a joint does with a body that stands so deep: thighs go forward, shins back, and the feet stay level.
	local function stand(board: Board)
		local joints, deep = board.Joints, board.Crouch
		local bend = math.clamp(deep, 0, 1.3) * 0.75
		local isOld = joints.LeftKnee == nil
		-- Feet apart, along the board.
		local apart = 0.32
		for index, side in { "Left", "Right" } do
			local sign = if index == 1 then -1 else 1
			local thigh = if isOld then bend * 0.35 else bend
			Joints.Write(
				joints[side .. "Hip"],
				CFrame.Angles(0, 0, sign * apart) * CFrame.Angles(thigh, 0, 0),
				false
			)
			Joints.Write(joints[side .. "Knee"], CFrame.Angles(-bend * 1.8, 0, 0), false)
			Joints.Write(
				joints[side .. "Ankle"],
				CFrame.Angles(bend * 0.8, 0, 0) * CFrame.Angles(0, 0, -sign * apart),
				false
			)
			-- Arms out like somebody who keeps their balance, against the lean.
			local sway = math.sin(board.Phase * 1.7 + index * 1.3) * 0.06
			local out = 0.35 + board.Arms * 0.85 + sway + sign * board.Lean * 0.5
			Joints.Write(
				joints[side .. "Shoulder"],
				CFrame.Angles(0, 0, sign * math.clamp(out, 0.15, 1.7)) * CFrame.Angles(0.25, 0, 0),
				false
			)
		end
		-- They look where they go, which is to their side.
		Joints.Write(joints.Waist, CFrame.Angles(-bend * 0.35, -Riding.STANCE * 0.3, 0), false)
		Joints.Write(
			joints.Neck,
			CFrame.Angles(0, -Riding.STANCE * (if joints.Waist then 0.5 else 0.7), 0),
			false
		)
	end

	local boards: { [Board]: Wearers.Wearer } = {}
	scope:Connect(RunService.PreSimulation, function()
		-- After the animations, and before anything is drawn.
		for board, wearer in boards do
			if wearer.Character.Parent then
				stand(board)
			end
		end
	end)

	Wearers(scope, "KeystoneHoverboard", function(own, wearer): Board
		local thrusters: { BasePart } = {}
		local glows: { ParticleEmitter } = {}
		for _, part in wearer.Model:GetChildren() do
			if part:IsA("BasePart") and part.Name == Disguise.Get("KeystoneThruster") then
				table.insert(thrusters, part)
				local below: Attachment = New(own, "Attachment", {
					CFrame = CFrame.fromMatrix(
						Vector3.new(-part.Size.X / 2, 0, 0),
						Vector3.zAxis,
						-Vector3.xAxis
					),
					Parent = part,
				})
				table.insert(
					glows,
					New(own, "ParticleEmitter", {
						Rate = if tier == "low" then 8 else 18,
						Parent = below,
					}, nil, Look.HUMS) :: ParticleEmitter
				)
			end
		end
		local first = wearer.Model:FindFirstChildWhichIsA("BasePart") or wearer.Root
		local lines: { Band.Band } = {}
		-- One along each side of the tail. The first part lies along the way.
		for index, side in { -1, 1 } do
			table.insert(
				lines,
				Band(own, first, {
					At = Vector3.new(side * first.Size.X * 0.42, -0.1, first.Size.Z * 0.72),
					Side = Vector3.xAxis,
					Half = 0.09,
					Grow = 0.4,
					Color = Look.EDGES[index],
					Clear = 0.12,
					Lifetime = 0.55,
					IsLight = true,
					IsPlain = tier == "low",
				})
			)
		end
		local sprayAt = Make.Base(own, "KeystoneSpray", root)
		local board: Board = {
			Thrusters = thrusters,
			Glows = glows,
			Lines = lines,
			Light = New(own, "PointLight", {
				Color = Look.GLOW,
				Range = 9,
				Brightness = 1,
				Parent = first,
			}) :: PointLight,
			SprayAt = sprayAt,
			Spray = New(own, "ParticleEmitter", {
				Color = Look.SPRAY,
				Rate = if tier == "low" then 14 else 34,
				Enabled = false,
				Parent = sprayAt,
			}, nil, Look.BLOWN) :: ParticleEmitter,
			Joints = Joints.Find(wearer.Character, WANTED, {}),
			Crouch = 0,
			Sinks = 0,
			Arms = 0,
			Lean = 0,
			WasUp = false,
			Since = 1,
			Height = 0,
			IsWet = false,
			Level = 0,
			Phase = math.random() * 6,
			Sound = Sounds.Loop("BoardGlides", { Place = first, Volume = 0.3, Fade = 0.3 }),
		}
		boards[board] = wearer
		return board
	end, function(board: Board, wearer, dt)
		board.Since += dt
		board.Phase += dt
		if board.Since > LOOKS then
			look(board, wearer)
		end
		local isOwn = wearer.Player == player
		local ride = if isOwn then Own.Ride else nil
		local isUp = if ride then ride.IsUp else board.Height > UP
		local did: Riding.Trick? = if ride then ride.Did else nil
		if ride then
			ride.Did = nil
		end
		if not isOwn and isUp and not board.WasUp and wearer.Velocity.Y > 12 then
			did = "jump"
		elseif not isOwn and board.WasUp and not isUp then
			did = "land"
		end
		board.WasUp = isUp
		if did == "land" then
			board.Sinks += LANDS
		elseif did then
			board.Sinks -= LANDS * 0.5
			Sounds.Play(
				"BoardJumps",
				{ Place = board.Thrusters[1], Speed = if did == "spin" then 1.25 else 1 }
			)
		end

		-- They bend deeper in the air, and swing back up.
		local goal = if isUp then FLIES else STANDS
		local step = math.min(dt, 1 / 30)
		board.Sinks += ((goal - board.Crouch) * STIFF - board.Sinks * DAMPED) * step
		board.Crouch = math.clamp(board.Crouch + board.Sinks * step, 0, 1.3)
		local flat = wearer.Velocity * Vector3.new(1, 0, 1)
		local share = math.min(flat.Magnitude / FAST, 1)
		local lean = if ride
			then ride.Lean
			else (function()
				-- How far the board leans to its side.
				local first = wearer.Model:FindFirstChildWhichIsA("BasePart")
				return if first then math.asin(math.clamp(first.CFrame.XVector.Y, -1, 1)) else 0
			end)()
		board.Lean += (lean - board.Lean) * math.min(10 * dt, 1)
		local arms = if isUp then 1 else share * 0.5 + math.abs(board.Lean) * 0.7
		board.Arms += (math.min(arms, 1) - board.Arms) * math.min(7 * dt, 1)

		local isSeen = not wearer.IsHidden
		for _, line in board.Lines do
			line.Set(if isSeen and share > 0.18 then share else 0)
		end
		for _, glow in board.Glows do
			glow.Enabled = isSeen
		end
		board.Light.Brightness = if isSeen then 0.9 + 0.12 * math.sin(board.Phase * 3) else 0
		local sprays = isSeen and board.IsWet and not isUp and share > 0.12
		board.Spray.Enabled = sprays
		if sprays then
			local position = wearer.Root.Position
				- (if flat.Magnitude > 1 then flat.Unit * 1.4 else Vector3.zero)
			board.SprayAt.CFrame = CFrame.new(position.X, board.Level + 0.2, position.Z)
			board.Spray.Rate = (if tier == "low" then 16 else 44) * share
		end
		board.Sound.Set({
			Volume = if isSeen then 0.25 + 0.75 * share + (if sprays then 0.4 else 0) else 0,
			Speed = 0.8 + 0.5 * share,
		}, 0.15)
		if isOwn then
			isRiding = true
			air.Set((flat.Magnitude - FAST * 0.55) / (FAST * 0.45), wearer.Velocity)
		end
	end, function(board: Board, wearer)
		boards[board] = nil
		Joints.LetGo(board.Joints)
		board.Sound.Stop(0.25)
		if wearer.Player == player and isRiding then
			isRiding = false
			air.Set(0, Vector3.zero)
		end
	end)
	return function()
		scope:Destroy()
	end
end
