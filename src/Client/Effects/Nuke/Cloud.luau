--!strict
--[[
	The fireball, the cap it turns into, the stem and the dust on the ground: where every puff of them is.

	They ride on a vortex ring that climbs, widens and turns. Fire and smoke are the same puffs. Each has a
	colour of its own from its place on the surface, the sun and the fire, which gives the cloud its volume.
]]

local Look = require(script.Parent.Look)
local Puffs = require(script.Parent.Puffs)
local Stage = require(script.Parent.Stage)
local Timeline = require(script.Parent.Parent.Parent.Parent.Shared.NukeTimeline)

local smooth = Timeline.smooth
local TAU = 2 * math.pi

--- How far the axis of the cloud leans downwind in the end.
local LEAN = math.tan(math.rad(4))
--- Radians per second that the stem twists.
local TWIST = math.rad(6)

local Cloud = {}

local function direction(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

--- The middle of the cloud at a height.
function Cloud.axis(stage: Stage.Stage, height: number, t: number): Vector3
	local R = stage.Radius
	local lean = LEAN * smooth(2, 26, t) * math.max(height - 0.6 * R, 0)
	local drift = 0.5 * R * smooth(20, 36, t) * math.min(height / (4 * R), 1)
	return stage.Downwind * (lean + drift) + Vector3.new(0, height, 0)
end

--- Two slow scales of turbulence, in parts of the size given.
function Cloud.wobble(seed: number, t: number, size: number): Vector3
	local slow, fast = t * 0.22, t * 0.6
	return Vector3.new(
		math.noise(seed, slow, 1.5) + 0.4 * math.noise(seed, fast, 11.5),
		math.noise(seed, slow, 4.5) + 0.4 * math.noise(seed, fast, 14.5),
		math.noise(seed, slow, 7.5) + 0.4 * math.noise(seed, fast, 17.5)
	) * size
end

--- Smoke at a place on the surface, lit by the sky and the sun from above.
function Cloud.smoke(stage: Stage.Stage, t: number, normal: Vector3, tone: number, under: number): Color3
	local light = (stage.Light * Vector3.new(1, 0.6, 1)).Unit
	local bright = 0.5 + 0.5 * normal:Dot(light)
	bright = bright * bright * (3 - 2 * bright)
	return Look.scale(Look.shade(t):Lerp(Look.lit(t), bright), tone * (1 - 0.42 * under))
end

--- Opacity of a puff over the whole show. The ones at the edge of the cloud go first.
function Cloud.cover(t: number, offset: number): number
	return 1 - smooth(24.5 + offset, 33.5 + offset, t)
end

local axis, wobble, smoke, cover = Cloud.axis, Cloud.wobble, Cloud.smoke, Cloud.cover

--- 1 for a camera in or right beside the stem, 0 for one that sees it from outside.
function Cloud.inside(stage: Stage.Stage, eye: Vector3): number
	local across = (eye - stage.Origin) * Vector3.new(1, 0, 1)
	return 1 - smooth(1.1 * stage.Radius, 2 * stage.Radius, across.Magnitude)
end

--- How far the surface may have cooled. While the inside is white hot no part of it is quite dark yet, since that
--- would look like a hole.
local function crust(t: number): number
	return 0.36 + 0.64 * smooth(1.8, 6, t)
end

--- Adds all puffs. The order of the random numbers decides what everyone sees, so tiers differ but the devices
--- of one tier don't.
function Cloud.build(stage: Stage.Stage, add: (options: Puffs.Options, pose: Puffs.Pose) -> ())
	local tier, R = stage.Tier, stage.Radius
	local random = Random.new(stage.Seed)

	--- How well a place on the surface holds its heat, 0 to 1. Neighbours are alike, so that the last fire
	--- lies in folds and not in dots.
	local where = random:NextNumber(0, 900)
	local function vein(out: Vector3, start: number): number
		local spot = (out * (2.1 + math.cos(start)) + Vector3.new(0, math.sin(start), 0)) * 0.95
		return smooth(-0.02, 0.26, math.noise(spot.X + where, spot.Y, spot.Z))
	end

	-- The cap. At first its ring has no hole and is the surface of the fireball.
	local fuller = random:NextNumber(0, TAU)
	local crowd = (14 * 6 / (tier.Around * tier.Tube)) ^ 0.4
	-- With few puffs one that strays or stays small tears the cap open.
	local even = math.clamp((crowd - 1) * 2, 0, 0.8)
	for column = 1, tier.Around do
		for row = 1, tier.Tube do
			local around = (column + (row % 2) * 0.5 + random:NextNumber(-0.22, 0.22)) / tier.Around * TAU
			local start = (row + random:NextNumber(-0.25, 0.25)) / tier.Tube * TAU
			local out = direction(around)
			local seed = random:NextNumber(0, 900)
			local wide = random:NextNumber()
			wide = if wide < 0.55 then 0.86 elseif wide < 0.87 then 1.05 else 1.3
			local far = random:NextNumber(0.9, 1.12) * (1 + 0.08 * math.cos(around - fuller))
			local tone = random:NextNumber(0.84, 1.14)
			local hold = vein(out, start)
			local cooling = random:NextNumber(-0.35, 0.45)
			local ending = random:NextNumber(-1.2, 1.6)
			wide += (1.05 - wide) * even
			far += (0.93 - far) * even

			local function place(t: number, lift: number): (Vector3, Vector3, number)
				local ring, tube, flat = Timeline.torus(t, R)
				local angle = start - Timeline.rolled(t)
				local height = Timeline.capHeight(t, R)
				local level = math.cos(angle)
				local normal = out * level + Vector3.new(0, math.sin(angle), 0)
				local loose = 1 + 0.25 * smooth(22, 36, t)
				-- The rim hangs lower than the middle, or it is a tree.
				local hang = 0.16 * tube * smooth(2, 7, t) * math.max(level, 0)
				local position = axis(stage, height - hang, t)
					+ out * ring * far * loose
					+ normal * tube * (0.62 * far + lift) * loose * Vector3.new(1, flat, 1)
					+ wobble(seed, t, 0.3 * tube * smooth(0.4, 3, t))
				return position, normal, tube
			end

			add({ Alive = tier.Alive }, function(t, full)
				local position, normal, tube = place(t, 0)
				if not full then
					return position
				end
				local under = math.max(-normal.Y, 0)
				local inside = math.max(-normal:Dot(out), 0) * smooth(1.5, 4, t)
				local hidden = math.max(under, inside)
				-- The top cools first, and the fire draws back into the folds below.
				local fire = hold * (1 - 0.85 * smooth(-0.2, 0.7, normal.Y) * smooth(1.8, 3.6, t))
				local cooled = crust(t) * smooth(0.4 + cooling, 2.5 + 0.6 * cooling, t) * (0.98 - 0.72 * fire)
				return position,
					normal,
					tube * 1.12 * wide * crowd * (1 - 0.18 * hidden) * (1 + 0.3 * smooth(20, 34, t)),
					cover(t, ending) * (1 - 0.3 * hold * smooth(1, 2, t) * (1 - smooth(6, 9, t))),
					Look.heat(t) * (1 - cooled * (1 - 0.6 * hidden)),
					smoke(stage, t, normal, tone, hidden)
			end)

			if tier.Mist > 0 and (column + row) % tier.Mist == 0 then
				-- Thin smoke over the crisp puffs takes the hardness off their edges.
				add({ Alive = 2, Soft = true, Spare = random:NextNumber(0, 0.5) }, function(t, full)
					local position, normal, tube = place(t, 0.12)
					if not full then
						return position
					end
					local hidden = math.max(-normal.Y, 0)
					return position,
						normal,
						tube * 1.65 * crowd,
						cover(t, ending + 0.8) * smooth(1.2, 3, t),
						Look.heat(t) * 0.35 * hidden,
						smoke(stage, t, normal, 1.05, 0.7 * hidden)
				end)
			end
		end
	end

	-- Smaller billows all over the cap, each lit by its own slope.
	local close = (110 / math.max(tier.Billows, 1)) ^ 0.35
	for index = 1, tier.Billows do
		local around = (index * 0.569840 % 1) * TAU + random:NextNumber(-0.1, 0.1)
		local start = (index * 0.754878 % 1) * TAU + random:NextNumber(-0.2, 0.2)
		local out, seed = direction(around), random:NextNumber(0, 900)
		local far = random:NextNumber(0.92, 1.1) * (1 + 0.08 * math.cos(around - fuller))
		local tilt = random:NextUnitVector() * 0.5
		local small = random:NextNumber()
		local size = 0.42 + 0.4 * small * small
		local tone, cooling = random:NextNumber(0.9, 1.16), random:NextNumber(-0.4, 0.5)
		local ending = random:NextNumber(-2, 0.6)
		local hold, flame = vein(out, start), random:NextNumber(0.6, 1.2)
		add({
			Alive = math.max(tier.Alive - 1, 2),
			Spare = random:NextNumber(0.2, 1),
			Properties = { Speed = NumberRange.new(0.02 * R, 0.08 * R) },
		}, function(t, full)
			local ring, tube, flat = Timeline.torus(t, R)
			local angle = start - Timeline.rolled(t) * 1.06
			local level = math.cos(angle)
			local normal = out * level + Vector3.new(0, math.sin(angle), 0)
			local loose = 1 + 0.3 * smooth(22, 36, t)
			local hang = 0.16 * tube * smooth(2, 7, t) * math.max(level, 0)
			local position = axis(stage, Timeline.capHeight(t, R) - hang, t)
				+ out * ring * far * loose
				+ normal * tube * (0.8 - 0.28 * size) * far * loose * Vector3.new(1, flat, 1)
				+ wobble(seed, t, 0.3 * tube * smooth(0.4, 3, t))
			if not full then
				return position
			end
			local hidden = math.max(-normal.Y, -level * smooth(1.5, 4, t), 0)
			-- First they give the fire folds. They come back as smoke when it is out, because before that
			-- they would look like holes in it.
			local early = 1 - smooth(2.2, 3.5, t)
			local burns = early > 0 and hold > 0.05
			local late = if hold > 0.05 then smooth(3.5, 7, t) else smooth(1.6 + hidden, 5, t)
			local cooled = crust(t)
				* smooth(0.5 + cooling, 2.6 + 0.6 * cooling, t)
				* (0.99 - 0.6 * hold * (1 - smooth(-0.2, 0.7, normal.Y)))
			return position,
				normal,
				tube * size * close * (1 - 0.2 * hidden),
				cover(t, ending) * 0.92 * (if burns then hold * smooth(0.3, 0.9, t) * early else late),
				if burns
					then math.min(Look.heat(t) * flame, 1)
					else Look.heat(t) * (1 - cooled * (1 - 0.65 * hidden)),
				smoke(stage, t, (normal + tilt).Unit, tone, hidden * 0.85)
		end)
	end

	-- What still burns inside the ring, seen between the puffs.
	for index = 1, tier.Embers do
		local around = (index + random:NextNumber(-0.3, 0.3)) / tier.Embers * TAU
		local start = random:NextNumber(0, TAU)
		local out, seed = direction(around), random:NextNumber(0, 900)
		add({ Alive = 2 }, function(t, full)
			local ring, tube = Timeline.torus(t, R)
			local angle = start - Timeline.rolled(t)
			local normal = out * math.cos(angle) + Vector3.new(0, math.sin(angle), 0)
			local position = axis(stage, Timeline.capHeight(t, R), t)
				+ out * ring
				+ normal * tube * 0.56
				+ wobble(seed, t, 0.2 * tube)
			if not full then
				return position
			end
			return position,
				normal,
				tube * 0.9,
				(1 - smooth(9, 15, t)) * (1 - 0.95 * smooth(-0.1, 0.5, normal.Y) * smooth(2, 3.6, t)),
				math.min(Look.heat(t) * 1.25, 1),
				Look.shade(t)
		end)
	end

	-- The crown closes the hole at the top.
	for index = 1, tier.Crown do
		local around = index / tier.Crown * TAU + random:NextNumber(-0.3, 0.3)
		local out = if index == 1 then Vector3.zero else direction(around)
		local seed, tone = random:NextNumber(0, 900), random:NextNumber(0.94, 1.1)
		local normal = (out * 0.45 + Vector3.yAxis).Unit
		local cooling, ending = random:NextNumber(-0.3, 0.4), random:NextNumber(-0.5, 1.5)
		add({ Alive = tier.Alive }, function(t, full)
			local ring, tube, flat = Timeline.torus(t, R)
			local lift = 0.4 + 0.24 * smooth(0.8, 4, t)
			local position = axis(stage, Timeline.capHeight(t, R) + lift * tube * flat, t)
				+ out * (0.34 * tube + 0.45 * ring)
				+ wobble(seed, t, 0.22 * tube)
			if not full then
				return position
			end
			return position,
				normal,
				tube * (if tier.Crown < 5 then 1.7 else 1.3) * (1 + 0.3 * smooth(20, 34, t)),
				cover(t, ending),
				Look.heat(t) * (1 - smooth(0.5 + cooling, 2.3 + cooling, t) * 0.84),
				-- A few large ones would stand out as lighter balls while the fire still burns under them.
				smoke(stage, t, normal, tone, if tier.Crown < 5 then 0.8 * (1 - smooth(6, 12, t)) else 0)
		end)
	end

	-- The stem: dirt that is sucked up once the fireball has left the ground.
	local thick = (32 / (tier.StemLevels * tier.StemAround)) ^ 0.35
	for level = 1, tier.StemLevels do
		for side = 1, tier.StemAround do
			local start = (level + (side % 2) * 0.5) / tier.StemLevels + random:NextNumber(-0.05, 0.05)
			local around = (side + level * 0.37) / tier.StemAround * TAU + random:NextNumber(-0.2, 0.2)
			local seed, tone = random:NextNumber(0, 900), random:NextNumber(0.82, 1.14)
			local wide, ending = random:NextNumber(0.85, 1.2), random:NextNumber(-1, 1)
			add({
				Alive = tier.Alive,
				Properties = {
					Speed = NumberRange.new(0.03 * R, 0.1 * R),
					RotSpeed = NumberRange.new(-20, 20),
				},
			}, function(t, full)
				local place = (start + Timeline.streamed(t)) % 1
				local top = Cloud.stemTop(t, R)
				local height = top * place
				local out = direction(around + TWIST * t)
				local radius = Cloud.stemRadius(t, R, height, top)
				local position = axis(stage, height, t) + out * radius * 0.55 + wobble(seed, t, 0.35 * radius)
				if not full then
					return position
				end
				local edge = smooth(0, 0.07, place) * (1 - smooth(0.9, 1, place))
				local warm = Look.heat(t) * 0.8 * smooth(0.55, 1, place) * (1 - smooth(2.5, 6.5, t))
				local color = Look.dust(t):Lerp(Look.shade(t), 0.25 + 0.6 * smooth(0.35, 1, place))
				local bright = 0.62 + 0.5 * math.max(out:Dot(stage.Light), -0.3)
				return position,
					out,
					radius * 1.75 * wide * thick,
					smooth(1, 2.6, t) * edge * cover(t, ending - 1),
					warm,
					Look.scale(color, bright * tone * 1.1)
			end)
		end
	end

	-- The base surge rolls outwards over the ground in two rows.
	for index = 1, tier.Surge do
		local front = index % 2 == 0
		local around = (index + random:NextNumber(-0.3, 0.3)) / tier.Surge * TAU
		local out, seed = direction(around), random:NextNumber(0, 900)
		local far, tone = random:NextNumber(0.88, 1.1), random:NextNumber(0.85, 1.12)
		-- A few crisp billows among the soft dust.
		local mixed = tier.Billows > 20
		local crisp = mixed and index % 3 == 0
		add({
			Alive = tier.Alive + (if crisp then 0 else 1),
			Soft = not crisp,
			-- The dust all around a camera on the ground is what covers most of the screen.
			Spare = random:NextNumber(if mixed and not crisp then 0.5 else 0, if crisp then 0.6 else 1),
			Properties = {
				Speed = NumberRange.new(0.08 * R, 0.24 * R),
				Squash = NumberSequence.new(-0.35),
				Rotation = NumberRange.new(-25, 25),
				RotSpeed = NumberRange.new(-9, 9),
			},
		}, function(t, full)
			local reach, height = Timeline.surge(t, R)
			local row = if front then 1 else 0.62
			local position = out * reach * row * far
				+ Vector3.new(0, height * (if front then 0.5 else 0.68), 0)
				+ wobble(seed, t, 0.25 * height)
			if not full then
				return position
			end
			local arc = reach * row * TAU / (tier.Surge / 2)
			local bright = 0.98 + 0.24 * math.max(out:Dot(stage.Light), -0.6)
			return position,
				Vector3.zero,
				(math.max(height * 1.5, math.min(arc * 0.95, 2.3 * R)) + 0.2 * R) * (if crisp then 0.4 else 1),
				0.95 * smooth(0.2, 1, t) * (1 - smooth(12, 24, t)),
				0,
				Look.scale(Look.dust(t), bright * tone * (if front then 1.12 else 0.92))
		end)
	end
end

--- Where the stem ends, inside the cap.
function Cloud.stemTop(t: number, R: number): number
	local _, tube = Timeline.torus(t, R)
	return (Timeline.capHeight(t, R) - 0.25 * tube) * smooth(0.7, 2.6, t)
end

--- Radius of the stem at a height. It opens into the cap.
function Cloud.stemRadius(t: number, R: number, height: number, top: number): number
	return Timeline.stemRadius(t, R, height) * (1 + 0.75 * math.exp(-(top - height) / (0.45 * R)))
end

--- Streaks that run up through the stem and join its puffs. Returns what to call every frame.
function Cloud.streaks(stage: Stage.Stage): (t: number) -> ()
	local tier, R = stage.Tier, stage.Radius
	local updates: { (t: number, renew: boolean) -> () } = {}
	for index = 1, tier.Streaks do
		local angle = index / tier.Streaks * TAU
		local foot, head = Instance.new("Attachment"), Instance.new("Attachment")
		local streak = Instance.new("Beam")
		streak.Texture = Look.SOFT
		streak.TextureMode = Enum.TextureMode.Wrap
		streak.TextureLength = 1.5 * R
		streak.FaceCamera = true
		streak.Segments = 8
		streak.LightInfluence = 1
		streak.Attachment0, streak.Attachment1 = foot, head
		streak.Enabled = false
		foot.Parent, head.Parent, streak.Parent = stage.Base, stage.Base, stage.Base
		local last = 0
		table.insert(updates, function(t, renew)
			local shown = math.round(20 * smooth(1.6, 3.4, t) * cover(t, -1.5)) / 20
			if shown ~= last then
				last = shown
				streak.Enabled = shown > 0
				streak.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.12, 1 - shown),
					NumberSequenceKeypoint.new(0.85, 1 - shown),
					NumberSequenceKeypoint.new(1, 1),
				})
			end
			if shown == 0 then
				return
			end
			local _, tube = Timeline.torus(t, R)
			local top = Timeline.capHeight(t, R) - 0.1 * tube
			local out = direction(angle + TWIST * t)
			local high, low = Timeline.stemRadius(t, R, top), Timeline.stemRadius(t, R, 0)
			foot.Position = out * low * 0.35
			head.Position = axis(stage, top, t) + out * high * 0.35
			if renew then
				streak.Width0, streak.Width1 = 2.1 * low, 2.7 * high
				-- As fast as the puffs climb.
				local dt = 0.1
				streak.TextureSpeed = (Timeline.streamed(t + dt) - Timeline.streamed(t))
					/ dt
					* top
					/ (1.5 * R)
				local dust, dark = Look.dust(t), Look.shade(t)
				local bright = 0.8 + 0.25 * out:Dot(stage.Light)
				streak.Color = Look.blend(Look.scale(dust, bright), Look.scale(dust:Lerp(dark, 0.7), bright))
			end
		end)
	end
	local frame = 0
	return function(t)
		frame += 1
		for _, update in updates do
			update(t, frame % 8 == 0)
		end
	end
end

return Cloud
