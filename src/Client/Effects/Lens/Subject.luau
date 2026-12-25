--!strict
--[[
	The person that a camera looks at or goes along with, followed smoothly: somebody who jumps or stutters doesn't shake
	the picture.

		local subject = Subject.new(userId)
		subject.Update(delta)              -- each frame, before the others are read
		subject.Head                       -- where to look, or nil as long as they aren't here
		subject.Base                       -- where they are, facing as they did in the beginning

	Turning around doesn't move the camera, which would make people sick. So a flight along with somebody keeps to the side
	of them that it began on.
]]

local Players = game:GetService("Players")

export type Subject = {
	UserId: number,
	Base: CFrame?,
	Head: Vector3?,
	Update: (delta: number) -> (),
	--- Turns the base to where they look now.
	Face: () -> (),
}

--- How quickly it follows. Higher is closer.
local FOLLOWS = 9
--- Studs in one frame from which somebody has teleported, so that the camera goes there at once.
local LEAP = 60
--- Studs from the middle of the body to the eyes of somebody of the usual size.
local EYES = 1.6

local Subject = {}

function Subject.new(userId: number): Subject
	local place: Vector3? = nil
	local eyes = EYES
	local heading = 0
	local isFaced = false

	local function read(): BasePart?
		local player = Players:GetPlayerByUserId(userId)
		local character = player and player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local head = character and character:FindFirstChild("Head")
		if root and root:IsA("BasePart") then
			if head and head:IsA("BasePart") then
				eyes = math.clamp((head.Position - root.Position).Magnitude, 0, 12)
			end
			return root
		end
		return nil
	end

	local subject = { UserId = userId } :: Subject
	function subject.Update(delta)
		local root = read()
		if root then
			local now = root.Position
			if not place or (now - place).Magnitude > LEAP then
				place = now
			else
				place = place:Lerp(now, 1 - math.exp(-FOLLOWS * delta))
			end
			if not isFaced then
				subject.Face()
			end
		end
		if place then
			subject.Base = CFrame.new(place) * CFrame.Angles(0, heading, 0)
			subject.Head = place + Vector3.new(0, eyes, 0)
		end
	end
	function subject.Face()
		local root = read()
		if root then
			local look = root.CFrame.LookVector
			if math.abs(look.X) + math.abs(look.Z) > 0.01 then
				heading = math.atan2(-look.X, -look.Z)
				isFaced = true
			end
		end
	end
	subject.Update(0)
	return subject
end

return Subject
