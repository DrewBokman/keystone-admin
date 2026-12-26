--!strict
--[[
	Has people lean into the wind, bow their heads and hold an arm in front of their faces. Only those who are near, are on their
	feet and out in the wind, and only as this device sees them: nothing of it is sent, and it doesn't touch their steps.

	Their joints are turned right after Roblox has worked out the animations of a frame. What it doesn't work out anew stays as
	it was left, so each joint remembers what it was before.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local EffectRunner = require("@Client/EffectRunner")
local Scope = require("@Client/Core/Scope")

--- Studs from the camera up to which people are looked at, and seconds between two looks.
local REACH, LOOKS = 110, 0.4
--- Radians that the body leans and the head bows in the hardest wind, and that the arm is raised in front of the face, with one
--- that has an elbow and one that hasn't.
local LEAN, BOW, ARM, ELBOW, STIFF_ARM = 0.26, 0.3, 1.25, 1.25, 2.15
--- How far the arm turns inwards, and the forearm on it, so the hand is in front of the face and not next to it.
local INWARDS, ACROSS = 0.5, 0.5
--- The part of the way to where they should be that they go per second.
local QUICK = 3
--- Studs into the wind in which a wall gives shelter, and over them a roof.
local WALL, ROOF = 16, 12

type Joint = { Instance: any, Turn: CFrame, Base: CFrame, Written: CFrame }
type Person = {
	Character: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Waist: Joint?,
	Neck: Joint?,
	Shoulder: Joint?,
	Elbow: Joint?,
	--- How much of the wind gets to them, how much they do of it now, and whether they have a hand free.
	Goal: number,
	Now: number,
	HasHand: boolean,
}

--- The joint of a part, whichever kind it is.
local function findJoint(character: Model, partName: string, ...: string): Joint?
	local part = character:FindFirstChild(partName)
	if not part then
		return nil
	end
	for _, name in { ... } do
		local found = part:FindFirstChild(name)
		if not found then
			continue
		end
		local joint, first: CFrame? = found :: any, nil
		if found:IsA("Motor6D") then
			first = found.C0
		elseif found:IsA("AnimationConstraint") then
			first = if joint.Attachment0 then joint.Attachment0.CFrame else nil
		end
		if first then
			return {
				Instance = joint,
				Turn = first.Rotation,
				Base = joint.Transform,
				Written = joint.Transform,
			}
		end
	end
	return nil
end

--- What the joint was in this frame before we turned it.
local function read(joint: Joint): CFrame
	local now = joint.Instance.Transform
	if now ~= joint.Written then
		joint.Base = now
	end
	return joint.Base
end

local function write(joint: Joint, value: CFrame)
	joint.Instance.Transform = value
	joint.Written = joint.Instance.Transform
end

--- Turns what hangs on a joint, as seen from the part that it is on.
local function turn(joint: Joint?, by: CFrame)
	if joint then
		write(joint, joint.Turn:Inverse() * by * joint.Turn * read(joint))
	end
end

--- Puts it part of the way to a turn, whatever the animation does.
local function hold(joint: Joint?, at: CFrame, amount: number)
	if joint then
		write(joint, read(joint):Lerp(joint.Turn:Inverse() * at * joint.Turn, amount))
	end
end

local function newPerson(character: Model): Person?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	return {
		Character = character,
		Humanoid = humanoid,
		Root = root,
		Waist = findJoint(character, "UpperTorso", "Waist")
			or findJoint(character, "HumanoidRootPart", "RootJoint")
			-- Newer joints of older bodies are made by scripts, often in the part that they move.
			or findJoint(character, "Torso", "RootJoint"),
		Neck = findJoint(character, "Head", "Neck") or findJoint(character, "Torso", "Neck"),
		Shoulder = findJoint(character, "RightUpperArm", "RightShoulder")
			or findJoint(character, "Torso", "Right Shoulder")
			or findJoint(character, "Right Arm", "Right Shoulder"),
		Elbow = findJoint(character, "RightLowerArm", "RightElbow"),
		Goal = 0,
		Now = 0,
		HasHand = true,
	}
end

--- Returns what is called every frame with how hard it blows where the camera is.
return function(scope: Scope.Scope, most: number, heading: Vector3): (power: number) -> ()
	local people: { [Model]: Person } = {}
	local power, looked = 0, 0

	local function letGo(person: Person)
		for _, joint in { person.Waist, person.Neck, person.Shoulder, person.Elbow } :: { Joint? } do
			if joint and joint.Instance.Transform == joint.Written then
				joint.Instance.Transform = joint.Base
			end
		end
	end

	local function isInWind(person: Person): boolean
		local humanoid = person.Humanoid
		if
			humanoid.Health <= 0
			or humanoid.SeatPart
			or humanoid.PlatformStand
			or humanoid.FloorMaterial == Enum.Material.Air
		then
			return false
		end
		local params = RaycastParams.new()
		params.RespectCanCollide = true
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { person.Character }
		local place = person.Root.Position
		return Workspace:Raycast(place, -heading * WALL, params) == nil
			and Workspace:Raycast(place, Vector3.yAxis * ROOF, params) == nil
	end

	--- Chooses who is near enough.
	local function look()
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else Vector3.zero
		local near: { { Character: Model, Away: number } } = {}
		-- Somebody who takes a photo of themselves has chosen how they stand.
		local isPosing = EffectRunner.Has("Photo")
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				character
				and root
				and root:IsA("BasePart")
				and not (isPosing and player == Players.LocalPlayer)
			then
				local away = (root.Position - eye).Magnitude
				if away < REACH then
					table.insert(near, { Character = character, Away = away })
				end
			end
		end
		table.sort(near, function(a: { Away: number }, b: { Away: number })
			return a.Away < b.Away
		end)
		local wanted: { [Model]: boolean } = {}
		for index = 1, math.min(most, #near) do
			wanted[near[index].Character] = true
		end
		for character, person in people do
			local isWhole = person.Root.Parent == character and character:IsDescendantOf(Workspace)
			person.Goal = if wanted[character] and isWhole and isInWind(person) then 1 else 0
			person.HasHand = character:FindFirstChildOfClass("Tool") == nil
			if not isWhole or (person.Goal == 0 and person.Now < 0.01) then
				if isWhole then
					letGo(person)
				end
				people[character] = nil
			end
		end
		for character in wanted do
			if not people[character] then
				local person = newPerson(character)
				if person and isInWind(person) then
					people[character] = person
				end
			end
		end
	end

	scope:Connect(RunService.PreSimulation, function(delta: number)
		if power <= 0.02 and next(people) == nil then
			return
		end
		looked += delta
		if looked > LOOKS then
			looked = 0
			look()
		end
		local quick = math.min(QUICK * delta, 1)
		for _, person in people do
			person.Now += (person.Goal * power - person.Now) * quick
			local now = person.Now
			local windward = person.Root.CFrame:VectorToObjectSpace(-heading) * Vector3.new(1, 0, 1)
			if windward.Magnitude < 0.1 then
				continue
			end
			local way = windward.Unit
			-- Their top goes towards where the wind comes from.
			turn(person.Waist, CFrame.fromAxisAngle(-way:Cross(Vector3.yAxis), LEAN * now))
			-- They look down, and the more the wind is in their face the more they cover it.
			local faces = math.clamp(0.35 - way.Z, 0, 1)
			turn(person.Neck, CFrame.Angles(-BOW * now, 0, 0))
			local arm = if person.HasHand then math.clamp(1.5 * now, 0, 1) * faces else 0
			if arm > 0.01 then
				local raise = if person.Elbow then ARM else STIFF_ARM
				hold(person.Shoulder, CFrame.Angles(0, INWARDS, 0) * CFrame.Angles(raise, 0, 0), 0.9 * arm)
				hold(person.Elbow, CFrame.Angles(ELBOW, 0, 0) * CFrame.Angles(0, 0, -ACROSS), 0.9 * arm)
			end
		end
	end)
	scope:Add(function()
		for _, person in people do
			letGo(person)
		end
	end)
	return function(now)
		power = now
	end
end
