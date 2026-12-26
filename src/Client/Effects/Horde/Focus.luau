--!strict
--[[
	Tells the server where the camera is while that is far from the character of whoever looks: spectating, flying around with it, in a
	film, or before they have a character. The server sends the bots around the character otherwise, and there would be none there.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Net = require(Client.Stores.Net)
local Scope = require(Client.Core.Scope)

--- Studs between camera and character from which on it is told, and below which it is over.
local LEAVES, RETURNS = 90, 60
--- Studs that it moves before that is told again, seconds between two times, and after how many it is told anyway, since the server
--- doesn't believe it for long.
local MOVED, EVERY, AGAIN = 40, 0.5, 4

local function flat(way: Vector3): number
	return math.sqrt(way.X * way.X + way.Z * way.Z)
end

--- Returns what has to be called in every frame with the time, and what says around which place the server sends bots, or nil when
--- nobody knows.
return function(scope: Scope.Scope): ((now: number) -> (), () -> Vector3?)
	local told: Vector3? = nil
	local toldAt = -math.huge
	local isAsking, isOver = false, false
	scope:Add(function()
		isOver = true
	end)

	local function ownPlace(): Vector3?
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	end

	local function tell(place: Vector3?)
		isAsking = true
		if Net.TellView(place) then
			told = place
		end
		isAsking = false
	end

	return function(now)
		local camera = Workspace.CurrentCamera
		if not camera or isAsking or isOver or now - toldAt < EVERY then
			return
		end
		local place, own = camera.CFrame.Position, ownPlace()
		local isAway = not own or flat(place - own) > if told then RETURNS else LEAVES
		if not isAway then
			if told then
				toldAt = now
				task.spawn(tell, nil)
			end
		elseif not told or flat(place - told) > MOVED or now - toldAt >= AGAIN then
			toldAt = now
			task.spawn(tell, place)
		end
	end, function()
		return told or ownPlace()
	end
end
