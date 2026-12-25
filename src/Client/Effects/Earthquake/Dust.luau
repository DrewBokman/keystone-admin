--!strict
--[[
	All dust of an earthquake. Every jolt runs over the map as a ring, and knocks dust out of whatever it gets to: out of the
	ground, from under eaves, down walls, and out of the ceiling for whoever is inside. So one sees it coming.

	Places from which it comes are looked for around the camera while it moves, a few in each frame. Dust from the ground
	has the color of the ground, only paler, and what has risen hangs in the air and drifts away for a long time.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Survey = require(script.Parent.Survey)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)

--- A place from which dust comes. Those of walls and ceilings are above the ground that is below them.
export type Spot = {
	Kind: "Ground" | "Wall" | "Ceiling",
	Place: Vector3,
	--- Away from the ground or the wall, or down from a ceiling.
	Normal: Vector3,
	Color: Color3,
	Material: Enum.Material,
	--- Studs from there down to the ground.
	Drop: number,
	--- Which jolt gets there next, and seconds that it takes from the middle.
	Next: number,
	Delay: number,
	Seed: number,
}

export type Dust = {
	--- A burst out of a crack that opens there.
	Vent: (place: Vector3, color: Color3, wide: number, camera: Camera) -> (),
	--- What still comes out of one that is open.
	Wisp: (place: Vector3, color: Color3, wide: number, camera: Camera) -> (),
	Update: (t: number, camera: Camera) -> (),
	--- Called for each place that a jolt gets to, with how strong it is there and which way it goes.
	OnJolt: ((spot: Spot, power: number, way: Vector3, t: number) -> ())?,
	Spots: { Spot },
}

--- One that emits. A change of its colors or sizes would also be seen on what already hangs in the air, so as long as that
--- does, it is only used for more of the same Look.
type Source = {
	Holder: any,
	Emitter: ParticleEmitter,
	Look: string,
	Used: number,
	Free: number,
	--- When what trickles out of it stops.
	Stops: number,
}

type CloudKind = {
	--- Studs of the square that its puffs come out of, or they would all be one ball.
	Wide: number,
	--- Studs of a grown puff, for the weakest and the strongest.
	Small: number,
	Large: number,
	--- How much of it can be seen at the strongest, 0 to 1.
	Thick: number,
	Seconds: NumberRange,
	--- Studs per second and degrees at which it rises, and what slows it down.
	Speed: NumberRange,
	Spread: number,
	Drag: number,
	--- Part of the wind that it gets, and studs per second squared that it rises.
	Drifts: number,
	Lifts: number,
	--- How flat it lies, as a Squash. Then it hardly turns either. Puffs that are as high as they are wide look like balls over
	--- the ground.
	Flat: number,
}
local CLOUDS: { [string]: CloudKind } = {
	--- Knocked out of the ground, low and quickly gone.
	Sheet = {
		Wide = 12,
		Small = 6,
		Large = 15,
		Thick = 0.5,
		Seconds = NumberRange.new(2.4, 5),
		Speed = NumberRange.new(3, 20),
		Spread = 74,
		Drag = 1.6,
		Drifts = 0.4,
		Lifts = 0.35,
		Flat = 0.75,
	},
	--- Hangs over the ground for a long time.
	Haze = {
		Wide = 14,
		Small = 14,
		Large = 25,
		Thick = 0.32,
		Seconds = NumberRange.new(9, 14),
		Speed = NumberRange.new(1, 4),
		Spread = 60,
		Drag = 0.8,
		Drifts = 0.3,
		Lifts = 0.2,
		Flat = 0.55,
	},
	--- Drifts out of a crack long after that.
	Wisp = {
		Wide = 4,
		Small = 7,
		Large = 18,
		Thick = 0.85,
		Seconds = NumberRange.new(5, 9),
		Speed = NumberRange.new(2, 6),
		Spread = 14,
		Drag = 0.5,
		Drifts = 0.5,
		Lifts = 0.5,
		Flat = 0,
	},
	--- Pressed out of a crack that opens.
	Jet = {
		Wide = 3,
		Small = 5,
		Large = 17,
		Thick = 1,
		Seconds = NumberRange.new(2, 5.5),
		Speed = NumberRange.new(12, 58),
		Spread = 18,
		Drag = 2.4,
		Drifts = 0.5,
		Lifts = -1.2,
		Flat = 0,
	},
}
--- Degrees that something flat is turned at most.
local TILTS = 12
--- How tall and narrow it is what falls from a ceiling and down a wall, as a Squash, so that it hangs there like a veil.
local VEIL, SHEET = 1.15, 0.5
--- Steps in which clouds get stronger.
local LEVELS = 4

--- Seconds for which it trickles down a wall or from a ceiling.
local TRICKLES = NumberRange.new(0.3, 1.6)

--- Rays in a frame at most, and studs between two places.
local RAYS, APART = 8, 4
--- Part of the distance in which places are looked for that counts under a roof.
local INSIDE = 0.32
--- Studs around a place in which a wall is looked for, and how high it can be. A lower one is a curb.
local WALL, TALL, LOW = 26, 90, 5
--- Studs over the ground in which something counts as a ceiling.
local CEILING = 40
--- What hangs over the ground there is a tree.
local LEAVES = { [Enum.Material.Grass] = true, [Enum.Material.LeafyGrass] = true }
--- Weaker jolts raise nothing.
local LEAST = 0.06
--- Nothing rises closer to the camera than that, in studs, since one puff would cover the whole screen.
local CLOSE = 9
--- What rises from these, since most of the ground is held by roots, water or ice.
local DUSTY: { [Enum.Material]: number } = {
	[Enum.Material.Grass] = 0.7,
	[Enum.Material.LeafyGrass] = 0.7,
	[Enum.Material.Snow] = 0.8,
	[Enum.Material.Ice] = 0.3,
	[Enum.Material.Glacier] = 0.4,
	[Enum.Material.Mud] = 0.5,
	[Enum.Material.Metal] = 0.5,
	[Enum.Material.Glass] = 0.3,
}

return function(scope: Scope.Scope, stage: Stage.Stage): Dust
	local tier, origin = stage.Tier, stage.Origin
	local random = Random.new(stage.Seed + 71)
	local spots: { Spot } = {}
	local clouds: { Source }, curtains: { Source } = {}, {}

	for index = 1, tier.Clouds do
		local part: Part = Kit.part(scope, "Part", {
			Name = "Cloud",
			Transparency = 1,
			Size = Vector3.one,
			Position = origin,
			Parent = stage.Base,
		})
		clouds[index] = {
			Holder = part,
			Emitter = Kit.emitter(scope, {
				Name = "Dust",
				Texture = Kit.SMOKE,
				Parent = part,
			}),
			Look = "",
			Used = 0,
			Free = 0,
			Stops = 0,
		}
	end
	for index = 1, tier.Curtains do
		local part: Part = Kit.part(scope, "Part", {
			Name = "Curtain",
			Transparency = 1,
			Size = Vector3.one,
			Position = origin,
			Parent = stage.Base,
		})
		curtains[index] = {
			Holder = part,
			Emitter = Kit.emitter(scope, {
				Name = "Curtain",
				Texture = Kit.SMOKE,
				EmissionDirection = Enum.NormalId.Bottom,
				SpreadAngle = Vector2.new(5, 5),
				Rotation = NumberRange.new(-6, 6),
				Parent = part,
			}),
			Look = "",
			Used = 0,
			Free = 0,
			Stops = 0,
		}
	end

	local clock, frame = 0, 0
	--- One that has shown nothing else for so long that it can take a look, with whether it has it already. In a frame each
	--- emits at one place only. Nil if all are busy, since a cloud that is missing is better than one that changes.
	local function take(list: { Source }, look: string, seconds: number): (Source?, boolean)
		local same: Source?, free: Source? = nil, nil
		for _, one in list do
			if one.Used == frame or one.Stops > clock then
				continue
			elseif one.Look == look then
				if not same or one.Used < same.Used then
					same = one
				end
			elseif one.Free <= clock and (not free or one.Free < free.Free) then
				free = one
			end
		end
		local best = same or free
		if best then
			best.Look, best.Used, best.Free = look, frame, clock + seconds
		end
		return best, same ~= nil
	end

	--- Pale dust of something, lit by the sun or the moon.
	local function colors(color: Color3): ColorSequence
		local pale = color:Lerp(Look.DUST, 0.66)
		return Kit.colors({ 0, Kit.scale(pale, 0.92), 0.25, pale, 1, pale:Lerp(Look.HAZE, 0.75) })
	end

	--- Lets a cloud rise. Kind is one of CLOUDS, and strength 0 to 1.
	local function rise(place: Vector3, color: Color3, kind: string, strength: number, count: number)
		local cloud = CLOUDS[kind]
		local level = math.clamp(math.ceil(strength * LEVELS), 1, LEVELS)
		local tint = Look.round(color)
		local source, isSet = take(clouds, `{kind} {level} {tint}`, cloud.Seconds.Max)
		if not source then
			return
		end
		source.Holder.Size = Vector3.new(cloud.Wide, 0.1, cloud.Wide)
		source.Holder.Position = place
		local emitter = source.Emitter
		if not isSet then
			local much = level / LEVELS
			local size = cloud.Small + (cloud.Large - cloud.Small) * much
			emitter.Color = colors(tint)
			emitter.Lifetime = cloud.Seconds
			emitter.Speed = NumberRange.new(cloud.Speed.Min * much, cloud.Speed.Max * much)
			emitter.SpreadAngle = Vector2.new(cloud.Spread, cloud.Spread)
			emitter.Drag = cloud.Drag
			emitter.Acceleration = stage.Wind * cloud.Drifts + Vector3.new(0, cloud.Lifts, 0)
			emitter.LightInfluence = 0.65 + 0.35 * stage.Night
			local turns = if cloud.Flat > 0 then NumberRange.new(-TILTS, TILTS) else NumberRange.new(0, 360)
			emitter.Rotation = turns
			emitter.RotSpeed = if cloud.Flat > 0 then NumberRange.new(-3, 3) else NumberRange.new(-14, 14)
			emitter.Squash = NumberSequence.new(-cloud.Flat)
			emitter.Size = Kit.numbers({ 0, 0.3, 0.12, 0.6, 1, 1 }, size, 0.35)
			emitter.Transparency =
				Kit.fade({ 0, 0, 0.14, 1, 0.4, 0.62, 1, 0 }, cloud.Thick * (0.45 + 0.55 * much))
		end
		emitter:Emit(count)
	end

	local function amount(count: number): number
		local much = count * tier.Puffs * stage.Strain
		-- What is left over counts by chance, or few would become none.
		return math.floor(much + random:NextNumber())
	end

	local dust: Dust = { Spots = spots } :: any

	function dust.Vent(place, color, wide, camera)
		local away = (place - camera.CFrame.Position).Magnitude
		if away < CLOSE or away > 420 then
			return
		end
		local earth = color:Lerp(Look.EARTH, 0.35)
		-- Thrown up out of the ground, and what stays over it.
		rise(place, earth, "Jet", wide / 10, math.max(amount(3), 1))
		if random:NextNumber() < 0.7 then
			rise(place + Vector3.new(0, 1, 0), earth, "Haze", wide / 10, 1)
		end
	end

	function dust.Wisp(place, color, wide, camera)
		local away = (place - camera.CFrame.Position).Magnitude
		if away > 2 * CLOSE and away < 250 and random:NextNumber() < stage.Strain then
			rise(place, color:Lerp(Look.EARTH, 0.35), "Wisp", wide / 10, 1)
		end
	end

	--- What a jolt does at a place.
	local function strike(spot: Spot, power: number, way: Vector3, t: number, eye: Vector3)
		local away = (spot.Place - eye).Magnitude
		if dust.OnJolt then
			dust.OnJolt(spot, power, way, t)
		end
		if spot.Kind == "Ground" then
			local count = amount(1 + 2.4 * power)
			if away < CLOSE or count < 1 or stage.IsInside then
				return
			end
			local dusty = DUSTY[spot.Material] or 1
			-- A low sheet that is knocked out of the ground, and now and then something that stays for a long time.
			if power > 0.4 and away > 30 and random:NextNumber() < 0.18 then
				rise(spot.Place + spot.Normal * 2, spot.Color, "Haze", power * dusty, 1)
			else
				-- One close by would cover the whole screen.
				local near = math.clamp(away / 55, 0.2, 1)
				rise(spot.Place + spot.Normal * 0.4, spot.Color, "Sheet", power * dusty * near, count)
			end
			return
		end
		local isCeiling = spot.Kind == "Ceiling"
		if away < (if isCeiling then 3 else CLOSE) then
			return
		end
		local level = math.clamp(math.ceil(power * LEVELS), 1, LEVELS)
		-- It falls as far as the ground, gets thinner on the way, and there it spreads.
		local falls = math.clamp(math.round(4 * math.sqrt(2 * spot.Drop / 15)) / 4, 0.5, 3.5)
		local tint = Look.round(spot.Color:Lerp(Look.PLASTER, 0.7))
		local source, isSet =
			take(curtains, `{spot.Kind} {level} {falls} {tint}`, 1.15 * falls + TRICKLES.Max)
		if source then
			local wide = if isCeiling then random:NextNumber(0.6, 2.4) else random:NextNumber(4, 10)
			source.Holder.Size = Vector3.new(wide, 0.1, 0.35)
			source.Holder.CFrame = if isCeiling
				then CFrame.new(spot.Place) * CFrame.Angles(0, spot.Seed, 0)
				else CFrame.lookAlong(spot.Place, spot.Normal * Kit.LEVEL)
			local emitter = source.Emitter
			if not isSet then
				local much = level / LEVELS
				emitter.Lifetime = NumberRange.new(0.75 * falls, 1.15 * falls)
				emitter.Speed = NumberRange.new(0.3, 2.5)
				emitter.Acceleration = Vector3.new(0, -13, 0) + stage.Wind * if isCeiling then 0 else 0.25
				emitter.Drag = 0.35
				local size = if isCeiling then 0.5 + 0.55 * much else 1.6 + 2 * much
				emitter.Squash = NumberSequence.new(if isCeiling then VEIL else SHEET)
				emitter.Size = Kit.numbers({ 0, 0.35, 0.3, 1, 1, 2 }, size, 0.35)
				emitter.Color = colors(tint)
				emitter.LightInfluence = 0.7 + 0.3 * stage.Night
				emitter.Transparency =
					Kit.fade({ 0, 0, 0.08, 1, 0.55, 0.6, 1, 0 }, if isCeiling then 0.5 else 0.5 + 0.3 * much)
			end
			-- It pours at first and trickles on, longer after a strong jolt.
			local seconds = TRICKLES.Min + (TRICKLES.Max - TRICKLES.Min) * power * random:NextNumber(0.5, 1)
			local count = (if isCeiling then 22 else 11) * (0.5 + power) * tier.Puffs * stage.Strain
			emitter:Emit(math.max(1, math.floor(0.35 * count)))
			emitter.Rate = count / seconds
			emitter.Enabled = true
			source.Stops = t + seconds
		end
		if not isCeiling and spot.Drop > 4 and away > 14 and random:NextNumber() < 0.7 then
			rise(
				spot.Place - Vector3.new(0, spot.Drop - 0.6, 0) + spot.Normal * 0.8,
				spot.Color:Lerp(Look.PLASTER, 0.4),
				"Sheet",
				power,
				1
			)
		end
	end

	--- Adds what is found around a place on the ground: the ground, and with some luck a wall or a ceiling. Returns the rays
	--- that it took.
	local function look(place: Vector3, up: number, t: number): number
		local ground = Survey.ground(place, up, 60)
		if not ground then
			return 1
		end
		local function add(
			kind: any,
			at: Vector3,
			normal: Vector3,
			color: Color3,
			material: Enum.Material,
			drop: number
		)
			local spot: Spot = {
				Kind = kind,
				Place = at,
				Normal = normal,
				Color = color,
				Material = material,
				Drop = drop,
				Next = 1,
				Delay = Timeline.delay(((at - origin) * Kit.LEVEL).Magnitude),
				Seed = random:NextNumber(0, 6.28),
			}
			-- What has got there before nobody has seen.
			while stage.Jolts[spot.Next] and stage.Jolts[spot.Next].At + spot.Delay < t do
				spot.Next += 1
			end
			table.insert(spots, spot)
		end
		add("Ground", ground.Place, ground.Normal, ground.Color, ground.Material, 0)
		local from = ground.Place + Vector3.new(0, 3, 0)
		local above = Survey.cast(from, Vector3.new(0, CEILING, 0))
		if above and LEAVES[above.Material] then
			return 2
		elseif above then
			add(
				"Ceiling",
				above.Position - Vector3.new(0, 0.1, 0),
				-Vector3.yAxis,
				Survey.color(above),
				above.Material,
				above.Position.Y - ground.Place.Y
			)
			return 2
		end
		-- One way, or else the other.
		local angle = random:NextNumber(0, 2 * math.pi)
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle)) * WALL
		local wall = Survey.cast(from, out) or Survey.cast(from, -out)
		if not wall or math.abs(wall.Normal.Y) > 0.3 then
			return 4
		end
		out = (wall.Normal * Kit.LEVEL).Unit
		-- Up along it: to the eave, or to its upper edge.
		local eave = Survey.cast(wall.Position + out * 0.25, Vector3.new(0, TALL, 0))
		local top: Vector3? = nil
		if eave then
			top = eave.Position
		else
			local upper =
				Survey.cast(wall.Position - out * 0.3 + Vector3.new(0, TALL, 0), Vector3.new(0, -TALL, 0))
			top = if upper then upper.Position else nil
		end
		if top and top.Y - ground.Place.Y > LOW then
			add(
				"Wall",
				Vector3.new(wall.Position.X, top.Y, wall.Position.Z) + out * 0.4,
				out,
				Survey.color(wall),
				wall.Material,
				top.Y - ground.Place.Y
			)
		end
		return 6
	end

	local first = true
	function dust.Update(t, camera)
		clock = t
		frame += 1
		local eye = camera.CFrame.Position
		if eye.Magnitude > 1e5 then
			return
		end
		if t < stage.Closes and stage.Left == 1 then
			-- Whoever is inside sees only that room.
			local reach = tier.Reach * if stage.IsInside then INSIDE else 1
			-- Those that are too far away make room.
			for index = #spots, 1, -1 do
				if ((spots[index].Place - eye) * Kit.LEVEL).Magnitude > 1.25 * reach then
					table.remove(spots, index)
				end
			end
			local ahead = camera.CFrame.LookVector * Kit.LEVEL
			ahead = if ahead.Magnitude > 0.05 then ahead.Unit else Vector3.zero
			local below = Survey.cast(eye, Vector3.new(0, -250, 0), true)
			local height = if below then below.Position.Y else eye.Y - 6
			-- Inside, from below the ceiling.
			local up = if stage.IsInside then math.min(eye.Y - height, 14) else 14
			local rays = 1
			-- Somebody who comes in the middle has them at once.
			local most = if first then 4 * tier.Spots else RAYS
			while #spots < tier.Spots and rays < most do
				-- More of them where the camera looks.
				local angle, away =
					random:NextNumber(0, 2 * math.pi), reach * random:NextNumber(0.02, 1) ^ 0.6
				local offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * away
				local place = eye + (offset + ahead * reach * 0.55) * 0.75
				local isFree = true
				for _, spot in spots do
					if ((spot.Place - place) * Kit.LEVEL).Magnitude < APART then
						isFree = false
						break
					end
				end
				rays += if isFree then look(Vector3.new(place.X, height, place.Z), up, t) else 1
			end
			first = false
		end
		for _, source in curtains do
			if source.Emitter.Enabled and (t >= source.Stops or stage.Left < 1) then
				source.Emitter.Enabled = false
			end
		end
		for _, spot in spots do
			local jolt = stage.Jolts[spot.Next]
			if jolt and t >= jolt.At + spot.Delay then
				spot.Next += 1
				local power = jolt.Power
					* Timeline.felt(stage.Kind, ((spot.Place - origin) * Kit.LEVEL).Magnitude)
				if power > LEAST and stage.Left == 1 then
					strike(spot, power, jolt.Way, t, eye)
				end
			end
		end
	end

	return dust
end
