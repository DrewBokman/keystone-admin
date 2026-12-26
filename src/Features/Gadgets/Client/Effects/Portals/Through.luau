--!strict
--[[
	What this device would see through a portal: the colour of whatever is on the other side, along the way from the eyes through each
	place of the oval. A few rays in each look are enough, since the picture is as soft as through frosted glass. It moves along with
	the eyes like a real view, and shows terrain, water and sky as well.
]]

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Hole = require("./Hole")
local Holes = require("@Features/Gadgets/Shared/Portals")
local Look = require("./Look")

--- Studs that a ray goes, and studs over which the air takes its share of a colour.
local FAR, HAZE = 220, 260
--- Something this clear is looked through, so often.
local CLEAR, PASSES = 0.6, 3
local DAY, NIGHT, LOW_DAY, LOW_NIGHT = Look.DAY, Look.NIGHT, Look.LOW_DAY, Look.LOW_NIGHT

local Through = {}

--- How light it is outside, 0 to 1.
local function readDay(): number
	local height = Lighting:GetSunDirection().Y
	return math.clamp(height * 3 + 0.35, 0, 1)
end

local function skyAt(way: Vector3, day: number): Color3
	local high, low = NIGHT:Lerp(DAY, day), LOW_NIGHT:Lerp(LOW_DAY, day)
	return low:Lerp(high, math.clamp(way.Y * 2, 0, 1))
end

--- The colour that somebody sees from a place along a way.
local function see(from: Vector3, way: Vector3, rays: RaycastParams, day: number): Color3
	local sky = skyAt(way, day)
	local start, left = from, FAR
	for _ = 1, PASSES do
		local hit = Workspace:Raycast(start, way * left, rays)
		if not hit then
			return sky
		end
		local part = hit.Instance
		if part:IsA("BasePart") and not part:IsA("Terrain") and part.Transparency > CLEAR then
			left -= hit.Distance + 0.2
			start = hit.Position + way * 0.2
			if left <= 1 then
				return sky
			end
			continue
		end
		local color = if part:IsA("Terrain")
			then (if hit.Material == Enum.Material.Water
				then part.WaterColor
				else part:GetMaterialColor(hit.Material))
			else (part :: BasePart).Color
		local isNeon = part:IsA("BasePart") and part.Material == Enum.Material.Neon
		if not isNeon then
			-- The sun is above, so what looks up is lighter.
			local lit = (0.42 + 0.58 * day) * (0.72 + 0.28 * math.max(hit.Normal.Y, 0) + 0.12 * hit.Normal.X)
			color = Look.Lit(color, lit)
		end
		local distance = (hit.Position - from).Magnitude
		return color:Lerp(sky, math.min(distance / HAZE, 0.75))
	end
	return sky
end

--- The colours of the picture of a portal that leads to another, as seen from some eyes.
function Through.Look(hole: Hole.Hole, to: CFrame, eyes: Vector3, rays: RaycastParams): { Color3 }
	local day = readDay()
	local through = Holes.Through(hole.Frame, to)
	local colors: { Color3 } = {}
	for index, at in hole.Spots do
		local spot = hole.Frame:PointToWorldSpace(Vector3.new(at.X, at.Y, 0))
		local way = spot - eyes
		way = if way.Magnitude > 0.05 then way.Unit else -hole.Frame.LookVector
		colors[index] = see(through * spot + to.LookVector * 0.2, through:VectorToWorldSpace(way), rays, day)
	end
	return colors
end

return Through
