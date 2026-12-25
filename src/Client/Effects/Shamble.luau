--!strict
--[[
	How players hold themselves whom ;zombies has turned: they fall over, get up again, and then stretch out their arms, hang their
	head to a side and sway while they walk. Every device draws that on top of whatever animations the experience has, and nothing of
	a character is changed for good: the joints are the animations' again as soon as it ends.

	Params are { Turned = { { UserId, At } } }, everybody whom it is for and the server time at which they fell. The server sends the
	same again whenever that changes.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Scope = require(Client.Core.Scope)

type Turned = { UserId: number, At: number }
--- A joint, the way that it lies in its part, what the animation did with it, and what was written into it last.
type Joint = { Instance: any, Rest: CFrame, Back: CFrame, Clean: CFrame, Written: CFrame? }
type Body = {
	Character: Model,
	Joints: { [string]: Joint },
	--- When its joints were last looked for. Not all of a character is there at first.
	LookedAt: number,
	Phase: number,
}

--- By what is moved: the names of the joints of both kinds of bodies.
local JOINTS: { [string]: { string } } = {
	Root = { "Root", "RootJoint", "Root Hip" },
	Neck = { "Neck" },
	Left = { "LeftShoulder", "Left Shoulder" },
	Right = { "RightShoulder", "Right Shoulder" },
	Elbow = { "RightElbow" },
}
--- Studs from the camera within which it is drawn, and seconds between two looks for joints.
local WITHIN, LOOKS = 250, 1
--- Seconds after the start at which somebody lies there, until when, and at which they stand again.
local DOWN, LIES, UP = 0.45, 1.1, 2.5
--- How far they go down, in studs, and how far they tip over, in radians.
local LOW, TIPPED = 2.3, 1.42

--- By how much two turns can differ that are the same.
local SAME = 1e-5

--- A step between 0 and 1 that begins and ends softly.
local function smooth(value: number): number
	value = math.clamp(value, 0, 1)
	return value * value * (3 - 2 * value)
end

--- How much of them lies on the ground, from 0 to 1, so many seconds after the start.
local function lying(passed: number): number
	if passed < DOWN then
		local share = math.clamp(passed / DOWN, 0, 1)
		return share * share
	end
	return 1 - smooth((passed - LIES) / (UP - LIES))
end

local function newJoint(instance: any, rest: CFrame): Joint
	return {
		Instance = instance,
		Rest = rest,
		Back = rest:Inverse(),
		Clean = instance.Transform,
		Written = nil,
	}
end

--- The joints of a body. Those that are known already stay the same.
local function find(character: Model, known: { [string]: Joint }): { [string]: Joint }
	local joints: { [string]: Joint } = {}
	for _, part in character:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		for _, child in part:GetChildren() do
			for name, names in JOINTS do
				local joint: any = child
				if joints[name] or not table.find(names, child.Name) then
					continue
				elseif known[name] and known[name].Instance == child then
					joints[name] = known[name]
				elseif child:IsA("Motor6D") then
					joints[name] = newJoint(joint, joint.C0.Rotation)
				elseif child:IsA("AnimationConstraint") and joint.Attachment0 then
					joints[name] = newJoint(joint, joint.Attachment0.CFrame.Rotation)
				end
			end
		end
	end
	return joints
end

--- Puts a joint into a pose by the axes of the body, instead of or on top of what the animation does with it.
local function write(joint: Joint?, pose: CFrame, isOnTop: boolean)
	if joint and joint.Instance.Parent then
		local instance, written = joint.Instance, joint.Written
		-- An animation that isn't worked out in every frame leaves what was written there, which mustn't add up.
		if not written or not instance.Transform:FuzzyEq(written, SAME) then
			joint.Clean = instance.Transform
		end
		local turned = joint.Back * pose * joint.Rest
		local whole = if isOnTop then turned * joint.Clean else turned
		instance.Transform = whole
		joint.Written = whole
	end
end

--- Gives the joints back to the animations.
local function letGo(body: Body)
	for _, joint in body.Joints do
		if
			joint.Written
			and joint.Instance.Parent
			and joint.Instance.Transform:FuzzyEq(joint.Written, SAME)
		then
			joint.Instance.Transform = joint.Clean
		end
		joint.Written = nil
	end
end

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	local list: { Turned } = params.Turned or {}
	local bodies: { [number]: Body } = {}

	local function bodyOf(entry: Turned, now: number): Body?
		local player = Players:GetPlayerByUserId(entry.UserId)
		local character = player and player.Character
		if not character then
			bodies[entry.UserId] = nil
			return nil
		end
		local body = bodies[entry.UserId]
		if not body or body.Character ~= character then
			body = { Character = character, Joints = {}, LookedAt = -math.huge, Phase = entry.UserId % 7 }
			bodies[entry.UserId] = body
		end
		if now - body.LookedAt > LOOKS then
			body.LookedAt = now
			body.Joints = find(character, body.Joints)
		end
		return body
	end

	local function draw(entry: Turned, body: Body, root: BasePart, now: number)
		local joints = body.Joints
		local lies = lying(now - entry.At)
		local speed = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
		local walks = math.min(speed / 12, 1)
		local sway = math.sin(now * (1.6 + 5.4 * walks) + body.Phase)
		local late = math.sin(now * (1.6 + 5.4 * walks) + body.Phase - 0.9)
		local scale = body.Character:GetScale()
		write(
			joints.Root,
			CFrame.new(0, -LOW * scale * lies, 0)
				* CFrame.fromOrientation(-TIPPED * lies - 0.12, 0, (0.03 + 0.07 * walks) * sway),
			true
		)
		write(joints.Neck, CFrame.fromOrientation(0.1 + 0.05 * late, 0.1 * late, -0.34 + 0.06 * sway), true)
		-- While they lie there their arms are next to them.
		local reach = 1 - 0.8 * lies
		write(joints.Left, CFrame.fromOrientation(1.5 * reach + 0.1 * sway, -0.1, -0.05), false)
		write(joints.Right, CFrame.fromOrientation(1.3 * reach - 0.12 * late, 0.12, 0.05), false)
		write(joints.Elbow, CFrame.fromOrientation(0.28, 0, 0), false)
	end

	-- After the animations have been worked out, and before the physics use them.
	scope:Connect(RunService.PreSimulation, function()
		local now = Workspace:GetServerTimeNow()
		local camera = Workspace.CurrentCamera
		for _, entry in list do
			local body = bodyOf(entry, now)
			local root = if body then body.Character:FindFirstChild("HumanoidRootPart") else nil
			local humanoid = if body then body.Character:FindFirstChildOfClass("Humanoid") else nil
			if
				body
				and root
				and root:IsA("BasePart")
				and humanoid
				and humanoid.Health > 0
				and not (camera and (camera.CFrame.Position - root.Position).Magnitude > WITHIN)
			then
				draw(entry, body, root, now)
			end
		end
	end)

	return function()
		scope:Destroy()
		for _, body in bodies do
			letGo(body)
		end
	end, function(data)
		if type(data) == "table" and type(data.Turned) == "table" then
			list = data.Turned
			local isHere: { [number]: boolean } = {}
			for _, entry in list do
				isHere[entry.UserId] = true
			end
			for userId in table.clone(bodies) do
				if not isHere[userId] then
					letGo(bodies[userId])
					bodies[userId] = nil
				end
			end
		end
	end
end
