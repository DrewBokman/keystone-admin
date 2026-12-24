--!strict
--[[
	The lightning staff: a tool that calls a bolt to where its holder clicks.

	What all tools of Keystone share is in PowerTools: who gave it to whom, and whether a request can be one. Here it is
	decided where exactly the bolt strikes and whom it hurts. The request is "strike".
]]

local Server = script.Parent.Parent
local Aim = require(script.Parent.Aim)
local Characters = require(Server.Characters)
local Copies = require(script.Parent.Copies)
local Disguise = require(Server.Parent.Shared.Disguise)
local PowerTools = require(script.Parent.PowerTools)
local Readings = require(script.Parent.Readings)
local Strikes = require(script.Parent.Strikes)
local ToolModel = require(script.Parent.ToolModel)

type Spot = { Position: Vector3, Normal: Vector3? }

local LightningTool = {
	COMMAND = "lightningtool",
	--- Studs around the place where it strikes in which people are hurt.
	RADIUS = 12,
	--- Seconds after a bolt until the next one can be called.
	COOLDOWN = 1.8,
}

--- Seconds that a bolt may have to wait for others at most.
local LONGEST = 2
--- Studs from the holder to where it strikes, at most.
local REACH = 600
--- Where it strikes when the holder aims at nothing: over the ground so many studs away.
local AHEAD = 150
--- Studs per second that a dancing copy hops up where it strikes.
local HOP = 24
--- Studs below that place, and below somebody who is aimed at, in which ground is looked for.
local DOWN, BELOW = 600, 12

local WOOD, GOLD, GLOW =
	Color3.fromRGB(52, 44, 66), Color3.fromRGB(224, 180, 84), Color3.fromRGB(150, 176, 255)

--- A dark staff with a glowing orb between four prongs. The orb is what devices dim while it charges.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Lightning Staff",
		ToolTip = "Click where lightning should strike",
		Grip = CFrame.new(0, -0.5, 0),
	})
	local function add(name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material): Part
		return model.Add(name, { Size = size, CFrame = at, Color = color, Material = material })
	end

	add("Handle", Vector3.new(0.26, 4.2, 0.26), CFrame.identity, WOOD, Enum.Material.Wood)
	local detail = Disguise.Get("KeystoneStaff")
	for _, height in { -2.05, -0.95, 0.05, 1.95 } do
		add(detail, Vector3.new(0.36, 0.14, 0.36), CFrame.new(0, height, 0), GOLD, Enum.Material.Metal)
	end
	for index = 1, 4 do
		local turn = CFrame.Angles(0, index * math.pi / 2, 0)
		add(
			detail,
			Vector3.new(0.12, 0.6, 0.12),
			CFrame.new(0, 2.2, 0) * turn * CFrame.new(0, 0, 0.34) * CFrame.Angles(math.rad(35), 0, 0),
			GOLD,
			Enum.Material.Metal
		)
		add(
			detail,
			Vector3.new(0.1, 0.56, 0.1),
			CFrame.new(0, 2.68, 0) * turn * CFrame.new(0, 0, 0.42) * CFrame.Angles(math.rad(-20), 0, 0),
			GOLD,
			Enum.Material.Metal
		)
	end
	local orb =
		add(Disguise.Get("KeystoneOrb"), Vector3.one * 0.66, CFrame.new(0, 2.56, 0), GLOW, Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	local light = Instance.new("PointLight")
	light.Name = Disguise.Get("KeystoneLight")
	light.Color, light.Brightness, light.Range = GLOW, 1.2, 9
	light.Parent = orb
	return model.Tool
end

--- Where a ray from somebody's camera ends.
local function findSpot(parts: Characters.Parts, aim: Aim.Aim): Spot
	local params = Aim.ParamsWithout(parts.Character)
	local toCamera = (aim.Origin - parts.Root.Position).Magnitude
	local start = Aim.StartOf(aim, parts.Root)
	local hit = Aim.Cast(aim.Origin, aim.Direction * (toCamera + REACH), params)
	local over, down = aim.Origin + aim.Direction * (toCamera + AHEAD), DOWN
	local copy, along = Copies.Find(
		start,
		aim.Direction,
		if hit then (hit.Position - start):Dot(aim.Direction) else REACH,
		Copies.BODY
	)
	if copy then
		over, down = start + aim.Direction * along, BELOW
	elseif hit then
		if not Aim.IsBody(hit.Instance) then
			return { Position = hit.Position, Normal = hit.Normal }
		end
		over, down = hit.Position, BELOW
	end
	-- Below whoever is aimed at, or below the sky.
	local ground = Aim.Cast(over, Vector3.new(0, -down, 0), Readings.SolidParams())
	return {
		Position = if ground then ground.Position else over,
		Normal = if ground then ground.Normal else nil,
	}
end

--- Hurts whoever is near where a bolt struck, and the dancing copies of people.
local function land(grant: PowerTools.Grant, spot: Spot)
	if grant.Power <= 0 then
		return
	end
	for _, reached in PowerTools.Reach(grant, spot.Position, spot.Normal, LightningTool.RADIUS) do
		reached.Parts.Humanoid:TakeDamage(grant.Power * reached.Share)
	end
	for _, reached in PowerTools.ReachCopies(grant, spot.Position, spot.Normal, LightningTool.RADIUS) do
		local hop = Vector3.new(0, HOP * reached.Share, 0)
		Copies.Hurt(reached.Copy, grant.Power * reached.Share, hop)
	end
end

local staffs = PowerTools.Define({
	Effect = "LightningTool",
	Params = { Cooldown = LightningTool.COOLDOWN },
	Command = LightningTool.COMMAND,
	Request = "strike",
	Noun = "staff",
	Build = build,
	Given = function(grant)
		Strikes.Hold(grant.Player)
	end,
	Taken = function(grant)
		Strikes.Release(grant.Player)
	end,
	Use = function(grant, parts, aim)
		local spot = findSpot(parts, aim)
		if (spot.Position - parts.Root.Position).Magnitude > REACH then
			return PowerTools.Refuse("That is too far away.")
		end
		local at = Strikes.Call({
			{
				Position = spot.Position,
				Normal = spot.Normal,
				Holder = grant.Player,
				Land = function()
					land(grant, spot)
				end,
			},
		}, LONGEST, LightningTool.COOLDOWN)
		if not at then
			return PowerTools.Refuse("There is a lot of lightning already. Try again in a moment.")
		end
		grant.Ready = at + LightningTool.COOLDOWN
		return { Ok = true }
	end,
})
LightningTool.Give = staffs.Give
LightningTool.Take = staffs.Take

return LightningTool
