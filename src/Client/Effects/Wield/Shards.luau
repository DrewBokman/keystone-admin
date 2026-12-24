--!strict
--[[
	Pieces that fly off something and fade: of ice that breaks, or of what a rocket hit. They fall by themselves without any
	physics, only on this device, and touch nothing. With reduced motion there are none.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Look = require(script.Parent.Look)
local Make = require(script.Parent.Make)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)

export type Burst = {
	Count: number,
	--- The box that they start in, and which way they fly, on average as fast as Speed. Without a way in all directions.
	From: CFrame,
	Box: Vector3,
	Way: Vector3?,
	Speed: number,
	Size: NumberRange,
	Color: Color3,
	Material: Enum.Material,
	Clear: number,
	Seconds: number,
	Seed: number,
}

type Shard = {
	Scope: Scope.Scope,
	Part: Part,
	Frame: CFrame,
	Velocity: Vector3,
	Spin: Vector3,
	Floor: number,
	Until: number,
	Fades: number,
	Clear: number,
}

--- The most at the same time, and how much of its speed one keeps when it hits the ground.
local MOST, BOUNCE = 90, 0.35

return function(scope: Scope.Scope, parent: Instance): (burst: Burst) -> ()
	local shards: { Shard } = {}
	local running: RBXScriptConnection? = nil

	local function step(delta: number)
		local now = os.clock()
		local gravity = Vector3.new(0, -Workspace.Gravity * 0.6, 0)
		for index = #shards, 1, -1 do
			local shard = shards[index]
			local left = shard.Until - now
			if left <= 0 or not shard.Part.Parent then
				shard.Scope:Destroy()
				shards[index] = shards[#shards]
				shards[#shards] = nil
				continue
			end
			shard.Velocity += gravity * delta
			local place = shard.Frame.Position + shard.Velocity * delta
			if place.Y < shard.Floor and shard.Velocity.Y < 0 then
				place = Vector3.new(place.X, shard.Floor, place.Z)
				shard.Velocity *= Vector3.new(0.6, -BOUNCE, 0.6)
				shard.Spin *= 0.5
			end
			local spin = shard.Spin * delta
			shard.Frame = CFrame.new(place) * shard.Frame.Rotation * CFrame.Angles(spin.X, spin.Y, spin.Z)
			shard.Part.CFrame = shard.Frame
			shard.Part.Transparency = 1 - (1 - shard.Clear) * math.min(left / shard.Fades, 1)
		end
		if #shards == 0 and running then
			running:Disconnect()
			running = nil
		end
	end
	scope:Add(function()
		if running then
			running:Disconnect()
			running = nil
		end
		table.clear(shards)
	end)

	return function(burst)
		if Motion.Reduced:get() or scope:IsDestroyed() then
			return
		end
		local random = Random.new(burst.Seed)
		local middle = burst.From.Position
		local ground = Workspace:Raycast(middle, Vector3.new(0, -30, 0))
		local floor = if ground then ground.Position.Y + 0.1 else -math.huge
		for _ = 1, math.min(burst.Count, MOST - #shards) do
			local size = random:NextNumber(burst.Size.Min, burst.Size.Max)
			local at = burst.From
				* (
					burst.Box
					* Vector3.new(
						random:NextNumber(-0.5, 0.5),
						random:NextNumber(-0.5, 0.5),
						random:NextNumber(-0.5, 0.5)
					)
				)
			local aside = at - middle
			local out = random:NextUnitVector()
				+ (burst.Way or if aside.Magnitude > 0.01 then aside.Unit else Vector3.yAxis) * 1.4
			local own = scope:Child()
			local seconds = burst.Seconds * random:NextNumber(0.6, 1)
			local shard: Shard = {
				Scope = own,
				Part = Make.Part(own, {
					Name = "Shard",
					Size = Vector3.new(
						size,
						size * random:NextNumber(0.3, 0.8),
						size * random:NextNumber(0.5, 1.3)
					),
					Color = Look.Paler(burst.Color, random:NextNumber(0, 0.12)),
					Material = burst.Material,
					Transparency = burst.Clear,
					Position = at,
					Parent = parent,
				}),
				Frame = CFrame.new(at) * CFrame.Angles(random:NextNumber(0, 6), random:NextNumber(0, 6), 0),
				Velocity = out * burst.Speed * random:NextNumber(0.4, 1),
				Spin = random:NextUnitVector() * random:NextNumber(4, 14),
				Floor = floor,
				Until = os.clock() + seconds,
				Fades = seconds * 0.4,
				Clear = burst.Clear,
			}
			table.insert(shards, shard)
		end
		if #shards > 0 and not running then
			running = RunService.PreRender:Connect(step)
		end
	end
end
