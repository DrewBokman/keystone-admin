--!strict
--[[
	The hoverboard: a tool that somebody stands on while they have it out.

	Their own device rides it, see Client/Effects/Hoverboard, by the rules in Shared/Hoverboard. The server builds the board under
	their feet, and tells the anti-cheat exactly what it can do for as long as it is out: its speed, the height of its jump, and
	that it floats on water where there is some below. Whatever holds or carries them otherwise takes them off it, and they are
	back on it when that is over.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Audience = require("@Server/Services/Audience")
local Characters = require("@Server/Characters")
local Disguise = require("@Shared/Disguise")
local Effects = require("@Server/Effects")
local Footing = require("./Footing")
local Lift = require("@Server/Services/Lift")
local PowerTools = require("@Server/Services/PowerTools")
local Readings = require("@Server/Services/Readings")
local Riding = require("@Features/Gadgets/Shared/Hoverboard")
local ToolModel = require("@Server/Services/ToolModel")
local Waters = require("@Server/Services/Surge/Waters")

type Rider = {
	Grant: PowerTools.Grant,
	Parts: Characters.Parts,
	Board: Model?,
	--- When there was water below them last, and whether the anti-cheat knows that.
	OverWaterAt: number,
	IsOverWater: boolean,
}

local Hoverboard = {
	COMMAND = "hoverboard",
}

local EFFECT = Riding.EFFECT
--- Seconds between looks at who rides, and for which water below somebody counts.
local LOOKS, WET = 0.1, 1.5
--- Studs below the feet in which water carries them, with a jump, and how far above them waves can be.
local DEEP, WAVES = 14, 8

local DECK, RIM, GLOW, DARK, STRIPE =
	Color3.fromRGB(44, 48, 66),
	Color3.fromRGB(232, 236, 244),
	Color3.fromRGB(92, 232, 255),
	Color3.fromRGB(28, 30, 40),
	Color3.fromRGB(255, 92, 158)

local audience = Audience.new("Boards", {})
local riders: { [Player]: Rider } = {}
local looking: RBXScriptConnection? = nil
local lookedAt = 0

--- A board with round ends and raised tips, two discs below it that glow, and a light along its edge. It points along the way
--- that it rides, and whoever stands on it looks to the side.
local function build(parts: Characters.Parts): Model
	local model, add = ToolModel.Worn(Disguise.Get("KeystoneHoverboard"), parts.Root)
	local name = Disguise.Get("KeystoneBoardPart")
	local scale = parts.Character:GetScale()
	local neon, plastic, metal = Enum.Material.Neon, Enum.Material.SmoothPlastic, Enum.Material.Metal
	local cylinder = Enum.PartType.Cylinder
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	local function piece(
		size: Vector3,
		at: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		called: string?
	)
		add(called or name, {
			Size = size * scale,
			CFrame = CFrame.new(at.Position * scale) * at.Rotation,
			Color = color,
			Material = material,
			Shape = shape,
		})
	end
	local thick = Riding.THICK
	add(name, {
		Size = Vector3.new(1.5, thick * 0.6, 3) * scale,
		CFrame = CFrame.new(0, -Readings.StandingHeight(parts) - thick * 0.3 * scale, 0)
			* CFrame.Angles(0, -Riding.STANCE, 0),
		Color = DECK,
		Material = plastic,
	})
	for _, side in { -1, 1 } do
		local tip = CFrame.new(0, 0, side * 1.5)
		piece(Vector3.new(thick * 0.6, 1.5, 1.5), tip * upright, DECK, plastic, cylinder)
		-- The light around the edge, a little larger and lower than the deck.
		piece(
			Vector3.new(thick * 0.3, 1.66, 1.66),
			CFrame.new(0, -0.08, side * 1.5) * upright,
			GLOW,
			neon,
			cylinder
		)
		piece(Vector3.new(0.08, thick * 0.3, 3), CFrame.new(side * 0.79, -0.08, 0), GLOW, neon)
		-- Where the feet stand.
		piece(
			Vector3.new(1.1, 0.04, 0.7),
			CFrame.new(0, thick * 0.3 + 0.01, side * 0.95),
			DARK,
			Enum.Material.Fabric
		)
		-- What carries it.
		piece(Vector3.new(0.2, 1.05, 1.05), CFrame.new(0, -0.2, side * 1.05) * upright, RIM, metal, cylinder)
		piece(
			Vector3.new(0.1, 0.8, 0.8),
			CFrame.new(0, -0.3, side * 1.05) * upright,
			GLOW,
			neon,
			cylinder,
			Disguise.Get("KeystoneThruster")
		)
	end
	piece(Vector3.new(0.16, 0.03, 3.6), CFrame.new(0.42, thick * 0.3 + 0.01, 0), STRIPE, plastic)
	return model
end

local function allows(isOverWater: boolean): Effects.Allows
	return { Limits = Riding.Limits(isOverWater, Workspace.Gravity) :: any }
end

--- Whether somebody is over water that carries the board, and near enough to it.
local function isOverWater(parts: Characters.Parts): boolean
	local feet = parts.Root.Position - Vector3.new(0, Readings.StandingHeight(parts), 0)
	local level = Waters.LevelAt(feet)
	if level and feet.Y - level < DEEP and level - feet.Y < WAVES then
		return true
	end
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = { parts.Character }
	rays.RespectCanCollide = true
	rays.IgnoreWater = false
	local hit = Workspace:Raycast(feet + Vector3.new(0, WAVES, 0), Vector3.new(0, -DEEP - WAVES, 0), rays)
	return hit ~= nil and hit.Material == Enum.Material.Water
end

--- Whether nothing else has somebody who has it out.
local function mayRide(rider: Rider): boolean
	local parts = rider.Parts
	return Characters.Get(rider.Grant.Player) ~= nil
		and parts.Character.Parent ~= nil
		and not parts.Root.Anchored
		and parts.Humanoid.SeatPart == nil
		and Lift.IsFree(rider.Grant.Player)
end

local function getOff(rider: Rider)
	local board, player = rider.Board, rider.Grant.Player
	if board then
		rider.Board = nil
		board:Destroy()
		Effects.Stop(player, EFFECT)
	end
end

local function getOn(rider: Rider)
	local player = rider.Grant.Player
	rider.IsOverWater = false
	Effects.Start(player, EFFECT, function(): () -> ()
		return function() end
	end, false, allows(false))
	local board = build(rider.Parts)
	board.Parent = rider.Parts.Character
	rider.Board = board
end

local function look()
	local now = os.clock()
	if now - lookedAt < LOOKS then
		return
	end
	lookedAt = now
	for player, rider in riders do
		local may = mayRide(rider)
		-- The experience may have taken the board, or ended the effect with all others.
		local rides = rider.Board ~= nil and rider.Board.Parent ~= nil and Effects.Has(player, EFFECT)
		if may and not rides then
			getOff(rider)
			getOn(rider)
		elseif not may and rider.Board then
			getOff(rider)
		end
		if may then
			if isOverWater(rider.Parts) then
				rider.OverWaterAt = now
			end
			local isWet = now - rider.OverWaterAt < WET
			if isWet ~= rider.IsOverWater then
				rider.IsOverWater = isWet
				Effects.SetAllows(player, EFFECT, allows(isWet))
			end
		end
	end
	if not next(riders) and looking then
		looking:Disconnect()
		looking = nil
	end
end

local tools = PowerTools.Define({
	Effect = "Hoverboard",
	Params = {},
	Command = Hoverboard.COMMAND,
	Noun = "hoverboard",
	Build = function()
		return ToolModel.Bare({
			Name = "Hoverboard",
			ToolTip = "Take it out to ride. Jump twice to spin",
			Mark = Disguise.Get("KeystoneBoard"),
		})
	end,
	Given = function(grant)
		audience.Hold(grant.Player)
	end,
	Taken = function(grant)
		audience.Release(grant.Player)
	end,
	TakenOut = function(grant, parts)
		local rider: Rider = { Grant = grant, Parts = parts, OverWaterAt = -math.huge, IsOverWater = false }
		riders[grant.Player] = rider
		Footing.Watch(grant.Player, EFFECT)
		if mayRide(rider) then
			getOn(rider)
		end
		looking = looking or RunService.Heartbeat:Connect(look)
	end,
	PutAway = function(grant)
		local rider = riders[grant.Player]
		riders[grant.Player] = nil
		if rider then
			getOff(rider)
			Footing.LetDown(grant.Player)
		end
		Footing.Forget(grant.Player, EFFECT)
	end,
})
Hoverboard.Give = tools.Give
Hoverboard.Take = tools.Take

return Hoverboard
