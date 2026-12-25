--!strict
--[[
	What an earthquake finds on the map: the ground that cracks run over and that dust rises from, and walls and ceilings
	from which something comes down. It only looks. Characters, loose things and what can't be seen are passed through.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Look = require(script.Parent.Look)

export type Ground = { Place: Vector3, Normal: Vector3, Color: Color3, Material: Enum.Material }

--- Things that a ray passes through at most.
local PASSES = 6
--- Parts clearer than this can't be seen.
local UNSEEN = 0.9
--- Studs that a part has to be wide to count as ground, or the lines on a road would be broken out of it in white.
local WIDE = 3
--- Something steeper is no ground.
local LEVEL = 0.75
--- Seconds for which the list of characters is used again.
local AGAIN = 1

--- Studs below a place in which something else makes it a roof, and how thick ground can be that lies on other ground.
local ROOF, THICK = 60, 4

local Survey = {}

local params: RaycastParams? = nil
local listed = -math.huge

local function getParams(): RaycastParams
	if params and os.clock() - listed < AGAIN then
		return params
	end
	local characters: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	local new = RaycastParams.new()
	new.FilterType = Enum.RaycastFilterType.Exclude
	new.FilterDescendantsInstances = characters
	new.RespectCanCollide = true
	params, listed = new, os.clock()
	return new
end

--- The first thing on a way that is part of the map and can be seen.
function Survey.cast(from: Vector3, way: Vector3, isGround: boolean?): RaycastResult?
	local to = from + way
	local rays = getParams()
	for _ = 1, PASSES do
		local left = to - from
		if left.Magnitude < 0.05 or left:Dot(way) <= 0 then
			return nil
		end
		local hit = Workspace:Raycast(from, left, rays)
		if not hit then
			return nil
		end
		local part = hit.Instance :: BasePart
		if part:IsA("Terrain") then
			return hit
		end
		local isSmall = isGround and math.min(part.Size.X, part.Size.Z) < WIDE
		-- Some maps are welded to a few anchored parts.
		local isFixed = part.Anchored or (isGround and part:IsGrounded())
		if isFixed and part.Transparency < UNSEEN and not isSmall then
			return hit
		end
		from = hit.Position + way.Unit * 0.05
	end
	return nil
end

--- The color of what a ray hit, as it is there.
function Survey.color(hit: RaycastResult): Color3
	local part = hit.Instance
	if part:IsA("Terrain") then
		local isKnown, found = pcall((part :: any).GetMaterialColor, part, hit.Material)
		return if isKnown then found else Look.UNKNOWN
	end
	return (part :: BasePart).Color
end

--- Ground at a place, no more than some studs above or below it. Water has none, and neither has what is too steep.
function Survey.ground(place: Vector3, up: number, down: number): Ground?
	local hit = Survey.cast(place + Vector3.new(0, up, 0), Vector3.new(0, -up - down, 0), true)
	if not hit or hit.Normal.Y < LEVEL or hit.Material == Enum.Material.Water then
		return nil
	end
	return { Place = hit.Position, Normal = hit.Normal, Color = Survey.color(hit), Material = hit.Material }
end

--- Whether a place is on a roof or a bridge, with air and something else below it.
function Survey.isRoof(ground: Ground): boolean
	local below = Survey.cast(ground.Place - Vector3.new(0, 0.1, 0), Vector3.new(0, -ROOF, 0))
	return below ~= nil and ground.Place.Y - below.Position.Y > THICK
end

return Survey
