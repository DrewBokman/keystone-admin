--!strict
--[[
	How somebody kneels who is down: on one knee, with a hand on the ground and their head low. Every device draws that on top of the
	animations of the experience, and gives the joints back as soon as they get up.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Joints = require("@Client/Effects/Disaster/Joints")
local Scope = require("@Client/Core/Scope")
local Stage = require("./Stage")

type Body = { Character: Model, Joints: { [string]: Joints.Joint }, LookedAt: number, Down: number }

local JOINTS: { [string]: { string } } = {
	Root = { "Root", "RootJoint", "Root Hip" },
	Waist = { "Waist" },
	Neck = { "Neck" },
	LeftHip = { "LeftHip", "Left Hip" },
	RightHip = { "RightHip", "Right Hip" },
	LeftKnee = { "LeftKnee" },
	RightKnee = { "RightKnee" },
	LeftArm = { "LeftShoulder", "Left Shoulder" },
	RightArm = { "RightShoulder", "Right Shoulder" },
	Elbow = { "RightElbow" },
}
local turn = CFrame.fromOrientation

--- Studs from the camera within which it is drawn, seconds between two looks for joints, and how fast they go down and up.
local WITHIN, LOOKS, SPEED = 220, 1, 7
--- Studs that the body is lower, as a share of the length of a leg of the usual two studs.
local LOW = 1.05
--- Without knees, one leg lies on the ground behind them, and the other one stands in front of them, partly in their body.
local OLD_LOW, LEANS = 0.95, 0.2
local REST = CFrame.new()
local LIES, STANDS =
	turn(-1.28 + LEANS, 0, 0), turn(LEANS + 0.06, 0, 0) + turn(LEANS, 0, 0) * Vector3.new(0, 0.95, -0.5)

return function(scope: Scope.Scope, getRows: () -> { [number]: Stage.Row }, isOver: () -> boolean)
	local bodies: { [number]: Body } = {}

	local function letGo(id: number)
		local body = bodies[id]
		bodies[id] = nil
		if body then
			Joints.LetGo(body.Joints)
		end
	end
	local function draw(body: Body, now: number)
		local much = body.Down * body.Down * (3 - 2 * body.Down)
		local joints = body.Joints
		local breath = math.sin(now * 2.6) * 0.03
		local scale = body.Character:GetScale()
		local bends = joints.LeftKnee ~= nil
		local low = if bends then LOW else OLD_LOW
		Joints.Write(joints.Root, CFrame.new(0, -low * scale * much, 0) * turn(-LEANS * much, 0, 0), true)
		Joints.Write(joints.Waist, turn((-0.5 + breath) * much, 0.12 * much, 0), true)
		Joints.Write(joints.Neck, turn(-0.35 * much, 0, 0), true)
		if bends then
			Joints.Write(joints.LeftHip, turn(1.75 * much, 0, 0), much > 0.5)
			Joints.Write(joints.LeftKnee, turn(-1.6 * much, 0, 0), much > 0.5)
			Joints.Write(joints.RightHip, turn(0.15 * much, 0, 0), much > 0.5)
			Joints.Write(joints.RightKnee, turn(-1.65 * much, 0, 0), much > 0.5)
		else
			local stands = REST:Lerp(STANDS, much)
			Joints.Write(joints.LeftHip, stands.Rotation + stands.Position * scale, much < 0.5)
			Joints.Write(joints.RightHip, REST:Lerp(LIES, much), much < 0.5)
		end
		Joints.Write(joints.RightArm, turn(0.75 * much, 0, 0.1 * much), much < 0.5)
		Joints.Write(joints.Elbow, turn(0.1 * much, 0, 0), much < 0.5)
		Joints.Write(joints.LeftArm, turn(0.55 * much, 0, -0.12 * much), much < 0.5)
	end

	-- After the animations have been worked out, and before the physics use them.
	scope:Connect(RunService.PreSimulation, function(delta: number)
		local rows = getRows()
		local camera = Workspace.CurrentCamera
		local now = os.clock()
		for id, row in rows do
			-- Nothing holds them anymore when the fight has ended, also when they never got up.
			local isDown = row.State == "down" and not isOver()
			local body = bodies[id]
			if not isDown and not body then
				continue
			end
			local player = Players:GetPlayerByUserId(id)
			local character = player and player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				not character
				or not root
				or not root:IsA("BasePart")
				or camera and (camera.CFrame.Position - root.Position).Magnitude > WITHIN
			then
				letGo(id)
				continue
			end
			if not body or body.Character ~= character then
				letGo(id)
				body = { Character = character, Joints = {}, LookedAt = -math.huge, Down = 0 }
				bodies[id] = body
			end
			if now - body.LookedAt > LOOKS then
				body.LookedAt = now
				body.Joints = Joints.Find(character, JOINTS, body.Joints)
			end
			body.Down = math.clamp(body.Down + (if isDown then SPEED else -SPEED) * delta / 2, 0, 1)
			if body.Down <= 0 then
				letGo(id)
			else
				draw(body, now)
			end
		end
		for id in table.clone(bodies) do
			if not rows[id] then
				letGo(id)
			end
		end
	end)
	scope:Add(function()
		for id in table.clone(bodies) do
			letGo(id)
		end
	end)
end
