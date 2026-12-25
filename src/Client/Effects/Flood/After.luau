--!strict
--[[
	What is left when the water has run off: mud and puddles on the ground, and on walls a film of mud up to the line at which
	the water stood. It is placed around the camera while the water runs off, and dries.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
--- Studs around the camera in which it is, and how many of it are placed in one frame.
local AROUND, EACH = 95, 4
--- Every so many is on a wall.
local ON_WALLS = 3
--- Studs that are looked down from over the water, to find the ground.
local DOWN = 60
--- How much of a wall a film hides, and studs that one can be wide. What is wider is a border rather than a wall.
local COVERS, WIDEST = 0.55, 160
--- Cosine up to which something still counts as straight.
local STRAIGHT = 0.995

type Stain = {
	Part: BasePart,
	Decals: { Decal },
	Opacity: number,
	Shown: number,
	IsPlaced: boolean,
	--- Whether it is a film on a wall, which is the part itself.
	IsFilm: boolean,
	Since: number,
}

--- An axis of a block and its size along it.
type Way = { Way: Vector3, Size: number }

--- The axis that points along a direction, one way or the other.
local function along(ways: { Way }, direction: Vector3): Way?
	for _, one in ways do
		if math.abs(one.Way:Dot(direction)) > STRAIGHT then
			return one
		end
	end
	return nil
end

--- The rectangle on the side of an upright block that has been under water up to a height, as its frame and size. Nil for
--- everything that has another shape.
local function sideOf(part: BasePart, normal: Vector3, line: number): (CFrame?, Vector3)
	if not part:IsA("Part") or part.Shape ~= Enum.PartType.Block then
		return nil, Vector3.zero
	end
	local frame, size = part.CFrame, part.Size
	local ways: { Way } = {
		{ Way = frame.XVector, Size = size.X },
		{ Way = frame.YVector, Size = size.Y },
		{ Way = frame.ZVector, Size = size.Z },
	}
	local out, up = along(ways, normal), along(ways, Vector3.yAxis)
	local aside = along(ways, normal:Cross(Vector3.yAxis))
	if not out or not up or not aside then
		return nil, Vector3.zero
	end
	local bottom = part.Position.Y - up.Size / 2
	local top = math.min(part.Position.Y + up.Size / 2, line)
	if top - bottom < 1 or aside.Size < 2 or aside.Size > WIDEST then
		return nil, Vector3.zero
	end
	local middle = part.Position + normal * (out.Size / 2 + 0.03)
	return CFrame.lookAlong(Vector3.new(middle.X, (top + bottom) / 2, middle.Z), normal),
		Vector3.new(aside.Size, top - bottom, 0.05)
end

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local flood, frame = stage.Flood, stage.Frame
	local random = Random.new(flood.Seed + 909)
	local _, ebb, gone = Timeline.times(flood)
	local stains: { Stain } = {}
	local nextStain = 1
	--- Sides of walls that have a film.
	local covered: { [string]: boolean } = {}
	local ids: { [Instance]: number } = {}
	local known = 0

	local params = RaycastParams.new()
	params.RespectCanCollide = true

	local function place(stain: Stain, isWall: boolean)
		local angle, out = random:NextNumber(0, 2 * math.pi), math.sqrt(random:NextNumber(0.02, 1)) * AROUND
		local x, z = stage.Eye.X + math.cos(angle) * out, stage.Eye.Z + math.sin(angle) * out
		if Timeline.since(flood, x, z, stage.T) < 0 then
			return
		end
		if isWall then
			local tall = flood.Height * random:NextNumber(0.75, 0.95)
			local from = frame * Vector3.new(x, 0.5 * tall, z)
			local way = CFrame.Angles(0, random:NextNumber(0, 2 * math.pi), 0).LookVector
			local hit = Workspace:Raycast(from, way * 60, params)
			if hit and math.abs(hit.Normal.Y) < 0.2 and hit.Instance.Anchored then
				local line = frame.Position.Y + flood.Height
				local side, size = sideOf(hit.Instance :: BasePart, hit.Normal, line)
				if side then
					if not ids[hit.Instance] then
						known += 1
						ids[hit.Instance] = known
					end
					local key = `{ids[hit.Instance]} {math.round(hit.Normal.X)} {math.round(hit.Normal.Z)}`
					if not covered[key] then
						covered[key] = true
						stain.Part.Size, stain.Part.CFrame = size, side
						stain.Part.Material, stain.Part.Color = Enum.Material.Ground, Look.MUD
						stain.IsFilm, stain.IsPlaced = true, true
					end
					return
				end
				local wide = random:NextNumber(9, 16)
				stain.Part.Size = Vector3.new(wide, 0.05, tall)
				-- Its top is towards the wall's front, so its length stands upright.
				stain.Part.CFrame = CFrame.fromMatrix(
					hit.Position + hit.Normal * 0.04,
					-hit.Normal:Cross(Vector3.yAxis).Unit,
					hit.Normal
				)
				stain.IsPlaced = true
			end
			return
		end
		local hit = Workspace:Raycast(
			frame * Vector3.new(x, flood.Height, z),
			Vector3.new(0, -DOWN - flood.Height, 0),
			params
		)
		if hit and hit.Normal.Y > 0.7 and hit.Position.Y < frame.Position.Y + flood.Height then
			local wide = random:NextNumber(8, 22)
			stain.Part.Size = Vector3.new(wide * random:NextNumber(1.1, 1.8), 0.05, wide)
			stain.Part.CFrame =
				Kit.upright(hit.Position + hit.Normal * 0.05, hit.Normal, random:NextNumber(0, 6))
			stain.IsPlaced = true
		end
	end

	return function()
		local t = stage.T
		if t < ebb + 0.45 * Timeline.DRAIN then
			return
		end
		if #stains == 0 then
			for index = 1, stage.Tier.Stains do
				local part: BasePart = Kit.part(scope, "Part", {
					Name = "Mud",
					Transparency = 1,
					Parent = stage.Base,
				})
				local decals = {}
				for layer = 1, 2 do
					decals[layer] = New(scope, "Decal", {
						Texture = Kit.SMOKE,
						Face = Enum.NormalId.Top,
						Color3 = if layer == 1 then Look.MUD else Look.WET,
						Transparency = 1,
						Parent = part,
					})
				end
				stains[index] = {
					Part = part,
					Decals = decals,
					Opacity = random:NextNumber(0.75, 1),
					Shown = 1,
					IsPlaced = false,
					IsFilm = false,
					Since = t,
				}
			end
		end
		for _ = 1, EACH do
			local stain = stains[nextStain]
			if not stain.IsPlaced then
				place(stain, nextStain % ON_WALLS == 0)
				stain.Since = t
			end
			nextStain = nextStain % #stains + 1
		end
		local dry = 1 - smooth(gone + 0.25 * Timeline.DRIES, gone + Timeline.DRIES - 0.2, t)
		for _, stain in stains do
			local opacity = if stain.IsPlaced
				then stain.Opacity * dry * stage.Left * smooth(0, 1.5, t - stain.Since)
				else 0
			local shown = math.round((1 - opacity) * 40) / 40
			if shown ~= stain.Shown then
				stain.Shown = shown
				if stain.IsFilm then
					stain.Part.Transparency = 1 - (1 - shown) * COVERS
					continue
				end
				for _, decal in stain.Decals do
					decal.Transparency = shown
				end
			end
		end
	end
end
