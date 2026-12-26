--!strict
--[[
	One curtain of light: many rays next to each other along a line that folds, each a beam from its lower edge up. Rays
	are soft at both sides, so together they are one sheet, which is brighter wherever it is folded and
	seen along itself. That is how a real one works, too.

	Everything about it follows from its seed and the time, so it is the same on every device.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Shape = {
	Seed: number,
	Rays: number,
	--- Studs from the camera, how high its lower edge is over it, and how high its rays are.
	Away: number,
	Base: number,
	Height: number,
	--- Where its middle is and how much of the horizon it covers, in radians. 0 is north.
	Middle: number,
	Span: number,
	--- How far it folds, for which 1 is usual.
	Folds: number,
	Colors: { Color3 },
	--- Whether it has no ends but goes all around us.
	IsRing: boolean,
}
export type Curtain = {
	--- Time is that of its movement, in seconds. Only each Turns-th ray moves in one frame, all get brighter and fainter.
	Update: (time: number, light: number, frame: number, turns: number) -> (),
}

--- How much is seen along a ray, from its lower edge to where it is lost among the stars. That edge is as soft as the step from
--- one ray to the next is high where the curtain folds, or one would see stairs.
local FADE = { 0, 0, 0.05, 0.12, 0.11, 0.48, 0.17, 0.8, 0.31, 0.48, 0.55, 0.2, 0.8, 0.06, 1, 0 }
--- A ray is this many times as wide as the way to the next one.
local OVERLAP = 2.2
--- That image is only a third as opaque as others.
local PALE = 2.3
--- Rays lean towards a place over us, as those along the field of the earth do: the part of the way that their upper end is off.
local LEANS = 0.2
local TURN = 2 * math.pi

return function(scope: Scope.Scope, parent: BasePart, shape: Shape): Curtain
	local seed, count = shape.Seed % 1000 + 0.37, shape.Rays
	local random = Random.new(shape.Seed)
	local phase = random:NextNumber(0, TURN)
	local waves = random:NextNumber(1.3, 2.1)
	local drift = random:NextNumber(0.7, 1.2) * if random:NextNumber() < 0.5 then -1 else 1

	local colors = {}
	for index, color in shape.Colors do
		-- Most of its height is of the colors in the middle.
		table.insert(colors, (((index - 1) / (#shape.Colors - 1)) ^ 1.25))
		table.insert(colors, color)
	end
	local color, fade = Kit.colors(colors), Kit.fade(FADE)
	local wide = shape.Away * shape.Span / count * OVERLAP
	local rays: { { From: Attachment, To: Attachment, Beam: Beam } } = {}
	for index = 1, count do
		local from: Attachment = New(scope, "Attachment", { Parent = parent })
		local to: Attachment = New(scope, "Attachment", { Parent = parent })
		local beam: Beam = New(scope, "Beam", {
			Name = "Ray",
			Attachment0 = from,
			Attachment1 = to,
			Width0 = wide,
			Width1 = wide * 1.25,
			Segments = 10,
			FaceCamera = true,
			LightEmission = 1,
			LightInfluence = 0,
			Texture = Kit.SMOKE,
			TextureMode = Enum.TextureMode.Stretch,
			-- All along it shows the middle of the image, which is even and soft at both sides.
			TextureLength = 0.001,
			TextureSpeed = 0,
			Color = color,
			Transparency = fade,
			Enabled = false,
			Parent = parent,
		})
		beam:SetTextureOffset(0.5)
		rays[index] = { From = from, To = to, Beam = beam }
	end

	local function place(index: number, time: number)
		local share = (index - 0.5) / count
		local along = (if shape.IsRing then share * TURN else share * waves * TURN) + phase
		-- A slow large fold, on which quicker small ones run along.
		local slow = math.sin(along + 0.11 * time * drift)
		local quick = math.sin(2.7 * along - 0.23 * time * drift + 1.4 * slow)
		local ripple = math.noise(seed, share * 7 + 0.05 * time * drift, 0.09 * time)
		local folds = shape.Folds
		-- To the side as well, so it turns back on itself.
		local angle = shape.Middle
			+ (share - 0.5) * shape.Span
			+ folds
				* shape.Span
				* (0.045 * math.cos(along + 0.11 * time * drift) + 0.022 * math.cos(
					2.7 * along - 0.23 * time * drift
				))
		local away = shape.Away * (1 + folds * (0.17 * slow + 0.07 * quick + 0.1 * ripple))
		local base = shape.Base * (1 + folds * (0.08 * math.sin(0.6 * along + 0.07 * time) + 0.05 * ripple))
		local height = shape.Height
			* (0.78 + 0.6 * math.noise(seed + 5, share * 11 - 0.12 * time * drift, 0.13 * time))
		local way = Vector3.new(math.sin(angle), 0, -math.cos(angle))
		local ray = rays[index]
		local from, to =
			way * away + Vector3.yAxis * base, way * away * (1 - LEANS) + Vector3.yAxis * (base + height)
		-- Its fade is only even along it when it bends by a third of its way at both ends, straight ahead.
		local turn = CFrame.lookAlong(Vector3.zero, to - from) * CFrame.Angles(0, math.pi / 2, 0)
		ray.From.CFrame, ray.To.CFrame = turn + from, turn + to
		local bend = (to - from).Magnitude / 3
		ray.Beam.CurveSize0, ray.Beam.CurveSize1 = bend, bend
	end

	local isPlaced = false
	return {
		Update = function(time, light, frame, turns)
			local isSeen = light > 0.01
			for index, ray in rays do
				ray.Beam.Enabled = isSeen
				if not isSeen then
					continue
				end
				if not isPlaced or (index + frame) % turns == 0 then
					place(index, time)
				end
				local share = (index - 0.5) / count
				local ends = if shape.IsRing then 1 else math.sin(math.pi * share) ^ 0.7
				-- Bright places that wander along it, and rays that come and go next to each other.
				local slow = 0.62 + 1.1 * math.noise(seed + 2, share * 3.1 - 0.06 * time * drift, 0.05 * time)
				local quick = 0.78 + 1.05 * math.noise(seed + 3, share * 23, 0.3 * time)
				ray.Beam.Brightness = PALE * light * ends * math.max(slow, 0.08) * math.max(quick, 0.12)
			end
			isPlaced = isSeen
		end,
	}
end
