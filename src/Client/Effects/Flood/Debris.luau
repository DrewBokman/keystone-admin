--!strict
--[[
	Wreckage that drifts in the water: boards, beams, crates and logs, some of it carried along by the wave. It is only for
	looks and only on this device, so nothing of the game is moved for it. It goes around what stands in its way.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local AWAY = CFrame.new(0, -5000, 0)
--- Studs around the camera in which it is, and seconds between two looks for what is in the way.
local AROUND, LOOKS = 120, 0.4
--- Steps in which it fades when everything dries.
local STEPS = 20

--- Color is a name in the colors of the stage.
type Kind = { Size: Vector3, Material: Enum.Material, Color: string, Deep: number, Shape: Enum.PartType? }
local KINDS: { Kind } = {
	{ Size = Vector3.new(9, 0.4, 1.3), Material = Enum.Material.WoodPlanks, Color = "WOOD", Deep = 0.1 },
	{ Size = Vector3.new(5.5, 0.35, 1), Material = Enum.Material.Wood, Color = "PALEWOOD", Deep = 0.1 },
	{ Size = Vector3.new(12, 1, 1), Material = Enum.Material.Wood, Color = "WOOD", Deep = 0.35 },
	{
		Size = Vector3.new(3.2, 3, 3.2),
		Material = Enum.Material.WoodPlanks,
		Color = "PALEWOOD",
		Deep = 0.9,
	},
	{
		Size = Vector3.new(6, 0.35, 4.5),
		Material = Enum.Material.WoodPlanks,
		Color = "WETWOOD",
		Deep = 0.1,
	},
	{
		Size = Vector3.new(11, 1.5, 1.5),
		Material = Enum.Material.Wood,
		Color = "WETWOOD",
		Deep = 0.5,
		Shape = Enum.PartType.Cylinder,
	},
	{
		Size = Vector3.new(4, 0.2, 5.5),
		Material = Enum.Material.CorrodedMetal,
		Color = "METAL",
		Deep = 0.05,
	},
}

type Piece = {
	Part: BasePart,
	Kind: Kind,
	Place: Vector3?,
	Speed: Vector3,
	Turn: number,
	Spin: number,
	--- What it runs into, as the direction away from that.
	Off: Vector3?,
	NextLook: number,
	Seed: number,
}

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera, dt: number) -> ()
	local surge, frame, Look = stage.Surge, stage.Frame, stage.Look
	local random = Random.new(surge.Seed + 303)
	local long, dries = surge.Long, surge.Over - surge.Gone
	local pieces: { Piece } = {}
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	for index = 1, stage.Tier.Debris do
		local kind = KINDS[(index - 1) % #KINDS + 1]
		local part: BasePart = Kit.part(scope, "Part", {
			Name = "Debris",
			Shape = kind.Shape,
			Size = kind.Size * random:NextNumber(0.75, 1.2),
			Color = (Look[kind.Color] :: Color3):Lerp(Look.WAVE, random:NextNumber(0, 0.45)),
			Material = kind.Material,
			CastShadow = true,
			CFrame = AWAY,
			Parent = stage.Base,
		})
		pieces[index] = {
			Part = part,
			Kind = kind,
			Place = nil,
			Speed = Vector3.zero,
			Turn = random:NextNumber(0, 2 * math.pi),
			Spin = random:NextNumber(-0.5, 0.5),
			Off = nil,
			NextLook = 0,
			Seed = random:NextNumber(0, 500),
		}
		parts[index], frames[index] = part, AWAY
	end
	local params = RaycastParams.new()

	--- A place in the water around the camera, often right behind the wave when that is near.
	local function newPlace(isFirst: boolean): Vector3?
		local eye, t = stage.Eye, stage.T
		local z = eye.Z + random:NextNumber(-0.8, 0.8) * AROUND
		local front = surge.Front(z, t)
		local x
		if math.abs(front - eye.X) < AROUND and random:NextNumber() < 0.75 then
			x = front - long * random:NextNumber(0.35, 1.5)
		elseif isFirst then
			x = eye.X + random:NextNumber(-0.9, 0.9) * AROUND
		else
			-- It comes with the current from where the camera can't see it well.
			local side = if stage.Current < 0 then 1 else -1
			x = eye.X + side * AROUND * random:NextNumber(0.75, 0.98)
		end
		if x > front - 0.35 * long then
			return nil
		end
		return Vector3.new(x, 0, z)
	end

	local X, Y, Z = frame.XVector, frame.YVector, frame.ZVector
	local origin = frame.Position
	local isFirst = true
	local gone = surge.Gone
	local faded = 0
	return function(_, dt)
		local t = stage.T
		dt = math.min(dt, 0.1)
		if t < surge.Warn then
			return
		end
		-- What lies about when the water is gone fades with the mud.
		local fade = Timeline.smooth(gone + 0.45 * dries, gone + dries - 0.2, t)
		fade = math.round(fade * STEPS) / STEPS
		if fade ~= faded then
			faded = fade
			for _, part in parts do
				part.Transparency = fade
			end
		end
		for index, piece in pieces do
			local place = piece.Place
			if
				not place
				or math.abs(place.X - stage.Eye.X) > AROUND
				or math.abs(place.Z - stage.Eye.Z) > AROUND
			then
				place = newPlace(isFirst)
				piece.Place, piece.Off = place, nil
				if place then
					piece.Speed = X
						* 0.8
						* surge.Current(place.X, place.Z, surge.Since(place.X, place.Z, t), t)
				end
			end
			if not place then
				frames[index] = AWAY
				continue
			end
			local y, slope, since = stage.Drawn(place.X, place.Z)
			if y < 0.4 or since < 0 then
				-- There is no water any more, and mud and wreckage are left where they are.
				if y < 0.4 and since > 1 and t > surge.Warn + 3 and frames[index] ~= AWAY then
					continue
				end
				frames[index] = AWAY
				piece.Place = nil
				continue
			end
			local wanted = Vector3.new(
				surge.Current(place.X, place.Z, since, t),
				0,
				2.2 * math.noise(piece.Seed, 0.15 * t)
			)
			if t >= piece.NextLook then
				piece.NextLook = t + LOOKS * random:NextNumber(0.8, 1.3)
				local from = frame * Vector3.new(place.X, y, place.Z)
				local ahead = frame:VectorToWorldSpace(wanted) * 0.8
				ahead += if ahead.Magnitude > 0.1 then ahead.Unit * 5 else Vector3.zero
				local hit = Workspace:Raycast(from, ahead, params)
				piece.Off = if hit then frame:VectorToObjectSpace(hit.Normal) * Kit.LEVEL else nil
			end
			local off = piece.Off
			if off and off.Magnitude > 0.1 then
				-- Along what is in the way, and a little away from it.
				off = off.Unit
				local along = wanted - off * wanted:Dot(off)
				if along.Magnitude < 2 then
					along = Vector3.new(-off.Z, 0, off.X)
						* (if math.sin(piece.Seed) > 0 then 1 else -1)
						* 0.5
						* wanted.Magnitude
				end
				wanted = along + off * 2.5
			end
			piece.Speed = piece.Speed:Lerp(wanted, 1 - math.exp(-2.2 * dt))
			place += piece.Speed * dt
			piece.Place = place
			local rough = surge.Rough(place.X, place.Z, since, t)
			piece.Turn += piece.Spin * rough * dt
			local up = (Y - X * slope).Unit
			local along = X * math.cos(piece.Turn) + Z * math.sin(piece.Turn)
			along = (along - up * along:Dot(up)).Unit
			-- The rush throws it about, and later it only rocks.
			local wild = 0.1 * rough + 0.75 * math.exp(-0.7 * since)
			frames[index] = CFrame.fromMatrix(
				origin
					+ X * place.X
					+ Y * (y - piece.Kind.Deep + 0.25 * rough * math.noise(piece.Seed, 0.9 * t))
					+ Z * place.Z,
				along,
				up
			) * CFrame.Angles(
				1.6 * wild * math.noise(piece.Seed + 9, 0.8 * t),
				0,
				1.4 * wild * math.noise(piece.Seed + 19, 0.7 * t)
			)
		end
		isFirst = false
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
