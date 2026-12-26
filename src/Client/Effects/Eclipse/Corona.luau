--!strict
--[[
	The corona: the air of the sun, which is only seen while the moon covers everything else. It is brightest at the edge, and
	reaches out in rays that are long at the sides and short at the poles. They slowly grow, shrink and sway, so it lives.
	A thin red edge and some flames are seen next to the moon where it has just covered the sun or is about to leave it.
]]

local Client = script.Parent.Parent.Parent
local Canvas = require(script.Parent.Canvas)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Tiers = require(script.Parent.Tiers)
local Timeline = require(Client.Parent.Shared.EclipseTimeline)

local MOON = Timeline.MOON
--- Layers, from the sky to the camera: the glow, the rays, and what is right at the edge of the moon.
local GLOW, RAYS, EDGE = 0, 1, 4
--- Where rays begin, so that nobody sees that under the moon, how long they are at the poles and how much longer at the
--- sides, and how wide at both ends.
local FROM, SHORT, LONGER, WIDE, WIDER = 0.8, 1.1, 3.4, 0.86, 0.12
local MOST_RAYS = Tiers.All.high.Rays
--- How far the long ones are off from level, in radians.
local LEANS = 0.35
--- How quickly they change, and by how much of their length.
local LIVES, CHANGES = 0.09, 0.3
--- The part of a turn that the red edge reaches around from where the sun is about to come out.
local REACH = 2.1
--- A quarter of a circle as a beam bends: this much of the radius.
local BEND = 0.5523

--- Seen along a ray: bright at the edge, and nothing at its end.
local RAY = { 0, 1, 0.2, 0.8, 0.42, 0.4, 0.72, 0.13, 1, 0 }

return function(
	canvas: Canvas.Canvas,
	tier: Tiers.Tier,
	seed: number
): (amount: number, edge: number, side: Vector2, now: number, frame: number) -> ()
	local random = Random.new(seed)
	local inner = canvas.Glow("Corona", GLOW, Look.CORONA)
	local middle = canvas.Glow("Corona", GLOW, Look.CORONA)
	local outer = canvas.Glow("Corona", GLOW, Look.CORONA_FAR)

	-- Fewer ones are wider, so there are no gaps.
	local wide = WIDE * MOST_RAYS / tier.Rays
	type Ray = { From: Attachment, To: Attachment, Beam: Beam, Angle: number, Length: number, Light: number }
	local rays: { Ray } = {}
	for index = 1, tier.Rays do
		local angle = (index + random:NextNumber(-0.35, 0.35)) / tier.Rays * 2 * math.pi
		-- 1 at the sides, and 0 at the poles.
		local side = math.abs(math.cos(angle - LEANS)) ^ 3
		local from, to = canvas.Point(RAYS), canvas.Point(RAYS)
		local beam = canvas.Beam("Ray", from, to, {
			Texture = Kit.GLOW,
			-- All along it shows the middle of the image, which fades to both sides.
			TextureLength = 0.001,
			LightEmission = 1,
			Segments = 8,
			Color = Kit.colors({ 0, Look.CORONA, 1, Look.CORONA_FAR }),
			Transparency = Kit.fade(RAY),
			Enabled = false,
		})
		beam:SetTextureOffset(0.5)
		rays[index] = {
			From = from,
			To = to,
			Beam = beam,
			Angle = angle,
			Length = SHORT + LONGER * side * random:NextNumber(0.45, 1) + random:NextNumber(0, 0.4),
			Light = random:NextNumber(0.5, 1) * (0.6 + 0.4 * side),
		}
	end

	--- The red edge, as quarters of a circle, and flames that stand out of it.
	local arcs: { Beam } = {}
	local corners: { Attachment } = {}
	for index = 1, 4 do
		local angle = index * math.pi / 2
		local point = canvas.Point(EDGE)
		canvas.Put(point, EDGE, math.cos(angle) * (MOON + 0.012), math.sin(angle) * (MOON + 0.012))
		-- Along the circle.
		point.CFrame = CFrame.new(point.Position) * CFrame.Angles(0, 0, angle + math.pi / 2)
		corners[index] = point
	end
	for index = 1, 4 do
		local bend = canvas.Size(EDGE, (MOON + 0.012) * BEND)
		arcs[index] = canvas.Beam("Edge", corners[index], corners[index % 4 + 1], {
			LightEmission = 0.8,
			Segments = 14,
			CurveSize0 = bend,
			CurveSize1 = bend,
			Width0 = canvas.Size(EDGE, 0.07),
			Width1 = canvas.Size(EDGE, 0.07),
			Color = Kit.color(Look.FIRE),
			Enabled = false,
		})
	end
	type Flame = {
		Show: (x: number, y: number, radius: number, light: number) -> (),
		Angle: number,
		Size: number,
	}
	local flames: { Flame } = {}
	for index = 1, tier.Flames do
		flames[index] = {
			Show = canvas.Glow("Flame", EDGE, Look.FIRE),
			Angle = random:NextNumber(0, 2 * math.pi),
			Size = random:NextNumber(0.07, 0.17),
		}
	end

	return function(amount, edge, side, now, frame)
		inner(0, 0, 1.75, 1.6 * amount)
		middle(0, 0, 3.1, 0.35 * amount)
		outer(0, 0, 6.5, 0.3 * amount)
		local isThere = amount > 0.004
		for index, ray in rays do
			ray.Beam.Enabled = isThere
			if not isThere then
				continue
			end
			ray.Beam.Brightness = 1.5 * ray.Light * amount
			if (index + frame) % tier.Turns == 0 then
				local change = 1 + CHANGES * 2 * math.noise(seed, index * 3.7, now * LIVES)
				local angle = ray.Angle + 0.09 * math.noise(seed + 9, index * 2.3, now * LIVES)
				local reach = FROM + ray.Length * change * (0.55 + 0.45 * amount)
				local x, y = math.cos(angle), math.sin(angle)
				canvas.Put(ray.From, RAYS, x * FROM, y * FROM)
				canvas.Put(ray.To, RAYS, x * reach, y * reach)
				ray.Beam.Width0, ray.Beam.Width1 = canvas.Size(RAYS, wide), canvas.Size(RAYS, WIDER)
			end
		end
		for index, arc in arcs do
			-- Of each quarter as much as is near to the side where the sun is.
			local angle = (index + 0.5) * math.pi / 2
			local near = math.clamp(
				1 - math.acos(math.clamp(side.X * math.cos(angle) + side.Y * math.sin(angle), -1, 1)) / REACH,
				0,
				1
			)
			arc.Enabled = edge * near > 0.01
			if arc.Enabled then
				arc.Brightness = 2.6 * edge * near
			end
		end
		for _, flame in flames do
			local x, y = math.cos(flame.Angle), math.sin(flame.Angle)
			local near = 0.35 + 0.65 * math.max(side.X * x + side.Y * y, 0)
			local out = MOON + 0.25 * flame.Size
			flame.Show(x * out, y * out, flame.Size, 1.6 * near * math.max(edge, 0.55 * amount))
		end
	end
end
