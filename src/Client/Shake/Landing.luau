--!strict
--[[
	Lets a player feel the ground when they come down after they were thrown: by the blast of something, a tornado or a
	gravity gun. Commands that bring people down gently aren't meant, nor their own jumps.

	Their own device knows first when they land, so nobody else is asked.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Scope = require(Client.Core.Scope)
local Shake = require(script.Parent)

--- Effects of players after which they fall.
local THROWN = { "Blast", "Whirl", "Devour", "Carry" }
--- Seconds after which somebody who still hasn't landed doesn't matter any more, and in which they have to be in the air at
--- all. Otherwise it would be their own next jump.
local LONGEST, LEAVES = 8, 0.6
--- Studs per second from which on it is felt, above those of a jump, and at which it is as strong as it gets.
local HARD, HARDEST = 58, 150

--- Ends when they land.
local falling: Scope.Scope? = nil

local function watch()
	if falling then
		falling:Destroy()
	end
	local character = (Players.LocalPlayer :: Player).Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	local scope = Scope.new()
	falling = scope
	local speed, isInAir = 0, false
	scope:Delay(LONGEST, function()
		scope:Destroy()
	end)
	scope:Delay(LEAVES, function()
		if not isInAir then
			scope:Destroy()
		end
	end)
	scope:Connect(RunService.Heartbeat, function()
		-- In a car or by their own flight they are carried, and don't fall.
		local isCarried = humanoid.SeatPart ~= nil or EffectRunner.Has("Fly")
		if isCarried or not root:IsDescendantOf(Workspace) or humanoid.Health <= 0 then
			scope:Destroy()
		elseif humanoid.FloorMaterial == Enum.Material.Air then
			isInAir = true
			speed = root.AssemblyLinearVelocity.Magnitude
		elseif isInAir then
			scope:Destroy()
			if speed > HARD then
				Shake.Hit("Landing", {
					Strength = 0.4 + 0.6 * math.min((speed - HARD) / (HARDEST - HARD), 1),
					Way = -Vector3.yAxis,
				})
			end
		end
	end)
end

--- Starts to look out for when this player is thrown. Called once.
return function()
	local player = Players.LocalPlayer :: Player
	for _, name in THROWN do
		player:GetAttributeChangedSignal(EffectRunner.GetAttribute(name)):Connect(function()
			if not EffectRunner.Has(name) and Shake.GetScale() > 0 then
				watch()
			end
		end)
	end
end
