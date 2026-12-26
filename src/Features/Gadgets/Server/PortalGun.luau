--!strict
--[[
	The portal gun: a tool that shoots two linked oval portals, one after the other. The request is "portal", with Do as "shoot", where
	the holder aims and Which of the two, or "close" for both.

	Where one can be, and what goes through, is in Server/Portals.
]]

local Workspace = game:GetService("Workspace")

local Aim = require("@Server/Services/Aim")
local Characters = require("@Server/Characters")
local Disguise = require("@Shared/Disguise")
local Games = require("@Features/Games/Server/Games")
local Lift = require("@Server/Services/Lift")
local Network = require("@Server/Network")
local Portals = require("./Portals")
local PowerTools = require("@Server/Services/PowerTools")
local Readings = require("@Server/Services/Readings")
local ToolModel = require("@Server/Services/ToolModel")

local PortalGun = {
	COMMAND = "portalgun",
	--- Seconds until the next portal.
	COOLDOWN = 0.5,
}

--- Studs that one can be away.
local REACH = 220
--- In the whole server: portals at once and per second.
local MOST_SHOTS, SHOTS_PER_SECOND = 10, 5
--- Where the end of the gun is, from the holder's middle.
local MUZZLE = Vector3.new(1.3, 0.7, -3)

local SHELL, DARK, STEEL, GLOW =
	Color3.fromRGB(238, 240, 244),
	Color3.fromRGB(36, 38, 46),
	Color3.fromRGB(150, 158, 170),
	Color3.fromRGB(70, 196, 255)

local mayShoot = PowerTools.NewBudget(MOST_SHOTS, SHOTS_PER_SECOND)

--- A round white shell with a dark back, a glowing core in a glass tube, and three prongs around its mouth. Devices turn the prongs
--- and give the core the colour of the next portal.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Portal Gun",
		ToolTip = "Click a wall or a floor to open a portal, and another one to link them",
		Grip = CFrame.new(0, -0.25, 0.1),
	})
	local metal, plastic, neon = Enum.Material.Metal, Enum.Material.SmoothPlastic, Enum.Material.Neon
	local cylinder, ball = Enum.PartType.Cylinder, Enum.PartType.Ball
	local along = CFrame.Angles(0, math.pi / 2, 0)
	local detail, core = Disguise.Get("KeystoneGun"), Disguise.Get("KeystonePortalCore")
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	)
		model.Add(detail, { Size = size, CFrame = at, Color = color, Material = material, Shape = shape })
	end
	model.Add("Handle", { Size = Vector3.new(0.28, 0.85, 0.36), Color = DARK, Material = plastic })
	-- The back, round like an egg.
	add(Vector3.new(1.16, 1.16, 1.16), CFrame.new(0, 0.7, 0.55), SHELL, plastic, ball)
	add(Vector3.new(1.1, 1.1, 1.1), CFrame.new(0, 0.7, 0.1) * along, SHELL, plastic, cylinder)
	add(Vector3.new(0.1, 1.16, 1.16), CFrame.new(0, 0.7, -0.05) * along, DARK, plastic, cylinder)
	add(Vector3.new(0.9, 0.86, 0.86), CFrame.new(0, 0.7, -0.75) * along, DARK, metal, cylinder)
	add(Vector3.new(0.14, 1.02, 1.02), CFrame.new(0, 0.7, -1.2) * along, SHELL, plastic, cylinder)
	add(Vector3.new(0.3, 0.2, 1), CFrame.new(0, 1.26, 0.2), DARK, plastic)
	add(Vector3.new(0.14, 0.1, 0.42), CFrame.new(0, 0.16, -0.36) * CFrame.Angles(0.3, 0, 0), DARK, plastic)
	-- What glows: the tube, a window in the shell, and a light at the back.
	model.Add(core, {
		Size = Vector3.new(0.7, 0.42, 0.42),
		CFrame = CFrame.new(0, 0.7, -1.5) * along,
		Color = GLOW,
		Material = neon,
		Shape = cylinder,
		Moves = true,
	})
	model.Add(core, {
		Size = Vector3.new(0.5, 0.5, 0.5),
		CFrame = CFrame.new(0, 0.7, -1.9),
		Color = GLOW,
		Material = neon,
		Shape = ball,
		Moves = true,
	})
	for _, side in { -1, 1 } do
		model.Add(core, {
			Size = Vector3.new(0.05, 0.14, 0.62),
			CFrame = CFrame.new(side * 0.56, 0.72, 0.1),
			Color = GLOW,
			Material = neon,
			Moves = true,
		})
	end
	-- The prongs, each with an arm and a bent tip.
	local prong = Disguise.Get("KeystoneProng")
	for index = 1, 3 do
		local turn = CFrame.new(0, 0.7, 0) * CFrame.Angles(0, 0, index * 2 * math.pi / 3 + math.pi / 6)
		model.Add(prong, {
			Size = Vector3.new(0.16, 0.12, 0.9),
			CFrame = turn * CFrame.new(0, 0.56, -1.6),
			Color = STEEL,
			Material = metal,
			Moves = true,
		})
		model.Add(prong, {
			Size = Vector3.new(0.14, 0.1, 0.5),
			CFrame = turn * CFrame.new(0, 0.46, -2.22) * CFrame.Angles(-0.45, 0, 0),
			Color = SHELL,
			Material = plastic,
			Moves = true,
		})
	end
	return model.Tool
end

local function shoot(grant: PowerTools.Grant, parts: Characters.Parts, aim: Aim.Aim, which: number): any
	local player = grant.Player
	if not Lift.IsFree(player) or Games.IsPlaying(player) then
		return PowerTools.Refuse("You can't open portals right now. Try again when nothing holds you.")
	elseif not mayShoot() then
		return PowerTools.Refuse("Too many portals are being opened right now. Try again in a moment.")
	end
	local function isSolid(part: BasePart): boolean
		return part.CanCollide and not Aim.IsBody(part)
	end
	local start = Aim.StartOf(aim, parts.Root)
	local hit = Aim.Cast(start, aim.Direction * REACH, Aim.ParamsWithout(parts.Character), isSolid)
	if not hit then
		return PowerTools.Refuse("Nothing is there. Aim at a wall, a floor or a ceiling.")
	end
	local frame, why = Portals.Place(parts, player, which, hit, aim.Direction)
	if not frame then
		return PowerTools.Refuse(why or "A portal can't be there. Aim somewhere else.")
	end
	local level = aim.Direction * Vector3.new(1, 0, 1)
	local facing = if level.Magnitude > 0.01
		then CFrame.lookAt(Vector3.zero, level)
		else parts.Root.CFrame.Rotation
	local from = parts.Root.Position + facing * (MUZZLE * parts.Character:GetScale())
	if Workspace:Raycast(parts.Root.Position, from - parts.Root.Position, Readings.SolidParams()) then
		from = parts.Root.Position + Vector3.yAxis
	end
	local portal = Portals.Open(player, which, frame, hit.Instance :: BasePart, from)
	if not portal then
		return PowerTools.Refuse(
			"There are too many portals in this server. Try again when others have closed theirs."
		)
	end
	grant.Ready = Workspace:GetServerTimeNow() + PortalGun.COOLDOWN
	return { Ok = true }
end

local tools = PowerTools.Define({
	Effect = "PortalGun",
	Params = { Cooldown = PortalGun.COOLDOWN },
	Command = PortalGun.COMMAND,
	Request = "portal",
	Noun = "portal gun",
	Build = build,
	Given = function(grant)
		Portals.Hold(grant.Player)
	end,
	Taken = function(grant)
		Portals.Close(grant.Player)
		Portals.Release(grant.Player)
	end,
	NeedsCharge = function(payload)
		return payload.Do ~= "close"
	end,
	Use = function(grant, parts, aim, payload)
		if payload.Do == "shoot" and (payload.Which == 1 or payload.Which == 2) then
			return shoot(grant, parts, aim, payload.Which)
		elseif payload.Do == "close" then
			Portals.Close(grant.Player)
			return { Ok = true }
		end
		return PowerTools.Refuse("A portal gun can't do that.")
	end,
})
PortalGun.Give = tools.Give
PortalGun.Take = tools.Take

function Portals.OnClosed(holder, message)
	Network.Push(holder, "effectData", { Name = "PortalGun", Data = { Message = message } })
end

return PortalGun
