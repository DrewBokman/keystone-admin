--!strict
--[[
	The blaster that everybody in a fight against the giant of ;boss gets, so that the fight works in every experience. It belongs to
	the fight and is gone with it.

	The device of whoever holds one only says where they aim, as the request "shoot". What that hits is worked out here, from the
	camera and then from the holder, so nobody shoots through a wall or from somewhere else. It hits the giant and its small bots, and
	never a player. Client/Effects/BossBlaster is the holder's half, and Client/Effects/Boss draws the shots of everybody.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Aim = require(Server.Services.Aim)
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local PowerTools = require(Server.Services.PowerTools)
local ToolModel = require(Server.Services.ToolModel)

--- What a shot does, for the device of whoever fired it.
export type Answer = {
	Ok: boolean,
	--- Where it ended.
	At: Vector3,
	--- What it hit: "boss", "weak" or "bot", or nil for a wall or nothing.
	Kind: string?,
	Damage: number?,
}

--- What the fight does with a shot from somebody, whose ray begins at them. Ends is after how many studs something solid is.
export type Shoot = (player: Player, from: Vector3, way: Vector3, ends: number) -> Answer
--- How many studs a ray from somebody's camera goes until it hits something of the fight, or something solid after so many.
export type See = (player: Player, from: Vector3, way: Vector3, ends: number) -> number

local Blaster = {
	--- Seconds between two shots.
	COOLDOWN = 0.22,
	--- Studs that a shot flies. The giant goes for people who are farther away than that, so nobody hits it from where it never comes.
	REACH = 300,
	--- Decide what a shot hits. The fight sets them.
	See = nil :: See?,
	Shoot = nil :: Shoot?,
}

--- Where shots leave from, above the middle of the holder.
local HEAD = Vector3.new(0, 1.4, 0)
--- Studs next to the holder that their camera can look past them. Farther to the side than that it wasn't their camera.
local BESIDE = 30
--- Studs that a shot goes on behind where the camera saw its end.
local ON = 8

local DARK, SHELL, TRIM, GLOW =
	Color3.fromRGB(38, 40, 52),
	Color3.fromRGB(228, 230, 238),
	Color3.fromRGB(255, 176, 46),
	Color3.fromRGB(80, 214, 255)

--- A small round blaster with a bright cell, which devices let flicker when it fires.
local function build(): Tool
	local model = ToolModel.new({
		Name = "Boss Blaster",
		ToolTip = "Hold to fire at the boss. Glowing spots hurt it more",
		Grip = CFrame.new(0, -0.2, 0.1),
	})
	local plastic, metal, neon = Enum.Material.SmoothPlastic, Enum.Material.Metal, Enum.Material.Neon
	local cylinder = Enum.PartType.Cylinder
	local along = CFrame.Angles(0, math.pi / 2, 0)
	model.Add("Handle", { Size = Vector3.new(0.3, 0.85, 0.4), Color = DARK, Material = plastic })
	local detail = Disguise.Get("KeystoneGun")
	local function add(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	)
		return model.Add(
			detail,
			{ Size = size, CFrame = at, Color = color, Material = material, Shape = shape }
		)
	end
	add(Vector3.new(0.52, 0.62, 1.7), CFrame.new(0, 0.66, -0.35), SHELL, plastic)
	add(Vector3.new(0.56, 0.2, 1.3), CFrame.new(0, 1.02, -0.2), DARK, plastic)
	add(Vector3.new(0.2, 0.62, 0.62), CFrame.new(0, 0.7, -1.24) * along, TRIM, plastic, cylinder)
	add(Vector3.new(0.9, 0.42, 0.42), CFrame.new(0, 0.7, -1.7) * along, DARK, metal, cylinder)
	add(Vector3.new(0.18, 0.54, 0.54), CFrame.new(0, 0.7, -2.1) * along, TRIM, plastic, cylinder)
	add(Vector3.new(0.14, 0.1, 0.42), CFrame.new(0, 0.22, -0.34), DARK, plastic)
	add(Vector3.new(0.12, 0.16, 0.5), CFrame.new(0, 1.2, 0.1), TRIM, plastic)
	-- What shines: a cell on both sides and the end of the barrel, where shots leave it.
	for _, side in { -1, 1 } do
		add(Vector3.new(0.1, 0.24, 0.8), CFrame.new(side * 0.27, 0.68, -0.3), GLOW, neon)
	end
	model.Add(Disguise.Get("KeystoneBlaster"), {
		Size = Vector3.new(0.1, 0.34, 0.34),
		CFrame = CFrame.new(0, 0.7, -2.2) * along,
		Color = GLOW,
		Material = neon,
		Shape = cylinder,
		Moves = true,
	})
	return model.Tool
end

--- Studs until something solid is on a way.
local function solidAt(from: Vector3, way: Vector3, length: number, params: RaycastParams): number
	local hit = Aim.Cast(from, way * length, params, function(part)
		return part.CanCollide and Aim.IsSeen(part)
	end)
	return if hit then (hit.Position - from).Magnitude else length
end

local function use(grant: PowerTools.Grant, parts: Characters.Parts, aim: Aim.Aim): any
	local see, shoot = Blaster.See, Blaster.Shoot
	if not see or not shoot then
		return PowerTools.Refuse("The fight is over.")
	end
	local now = Workspace:GetServerTimeNow()
	-- From when the last one was over, so that shots that come early don't add up to more.
	grant.Ready = math.max(grant.Ready, now) + Blaster.COOLDOWN
	local root = parts.Root
	local params = Aim.ParamsWithout(parts.Character)
	local start = Aim.StartOf(aim, root)
	if (start - root.Position).Magnitude > BESIDE then
		return PowerTools.Refuse("That is too far away.")
	end
	-- What the camera points at, and from there back to who fires.
	local seen = see(grant.Player, start, aim.Direction, solidAt(start, aim.Direction, Blaster.REACH, params))
	local from = root.Position + HEAD
	local toward = start + aim.Direction * seen - from
	if toward.Magnitude < 0.5 then
		return PowerTools.Refuse("Aim at something farther away.")
	end
	local way = toward.Unit
	return shoot(
		grant.Player,
		from,
		way,
		solidAt(from, way, math.min(toward.Magnitude + ON, Blaster.REACH), params)
	)
end

--- Who has one, and it.
local armed: { [Player]: Tool } = {}

--- Whether somebody has one.
function Blaster.IsArmed(player: Player): boolean
	return armed[player] ~= nil
end

--- Whether a tool is one of these.
function Blaster.IsOurs(tool: Instance): boolean
	return tool:FindFirstChild(Disguise.Get("KeystoneBlaster")) ~= nil
end

--- Puts it into somebody's hand, unless they hold something else.
function Blaster.TakeOut(player: Player, parts: Characters.Parts)
	local tool = armed[player]
	if tool and not parts.Character:FindFirstChildOfClass("Tool") then
		parts.Humanoid:EquipTool(tool)
	end
end

Blaster.Tools = PowerTools.Define({
	Effect = "BossBlaster",
	Params = { Cooldown = Blaster.COOLDOWN, Reach = Blaster.REACH },
	Request = "shoot",
	Noun = "blaster",
	Build = build,
	Given = function(grant)
		armed[grant.Player] = grant.Tool
	end,
	Taken = function(grant)
		armed[grant.Player] = nil
	end,
	Use = use,
})

return Blaster
