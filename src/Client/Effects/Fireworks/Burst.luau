--!strict
--[[
	One shell from its mortar until its last spark is gone. Every star follows a formula, so it doesn't matter
	how often a device draws, or when it started to:

		way out   = reach × (1 - e^(-Air × t))
		way down  = Fall / Air × (t - (1 - e^(-Air × t)) / Air)
]]

local Client = script.Parent.Parent.Parent
local Kinds = require(script.Parent.Kinds)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Plan = require(script.Parent.Plan)
local Pool = require(script.Parent.Pool)
local Scope = require(Client.Core.Scope)
local Show = require(Client.Parent.Shared.FireworksShow)
local Stage = require(script.Parent.Stage)

local Burst = {}
Burst.__index = Burst

--- Of the seconds before a burst in which its stars get ready, the part after which all of them are.
local READY_PART = 0.85
--- A star of a crossette throws its four parts that far, in parts of the radius, and the air holds them this much.
local CROSS, CROSS_AIR = 0.3, 2.6
--- Seconds by which the stars of one crossette break apart earlier or later than usual.
local SCATTER = 0.12
--- Turns the wish for a speed that halves so often per second into the Drag of an emitter.
local HALVES = 1 / math.log(2)
--- The golden angle, which spreads points evenly over a ball.
local GOLDEN = math.pi * (3 - math.sqrt(5))
--- How far a fan from the ground opens, as the sine of half its angle.
local FAN = 0.3
--- Stars in an arm of a palm, and how far they are apart, in parts of the way out.
local ARM, ARM_WIDTH = 5, 0.075
--- A second ball in the middle: the part of all stars that are in it, and of the way out that they get.
local CORE, CORE_REACH = 0.3, 0.48
--- The change of a colour runs over the ball from one side to the other in this many seconds.
local WAVE = 0.6
--- Sparks per second behind a shell on its way up.
local TRAIL_SPARKS = 30
--- How wide the trunk of a palm is.
local TRUNK_WIDTH = 2.2
--- By day, the part of the life of a star in which it burns. The rest is its smoke.
local DAY_BURN = 0.5
--- Seconds of the flash at a burst.
local FLASH = 0.28

type Flying = {
	Star: Pool.Star,
	--- How far it gets, and for the parts of a crossette, how far from the others and from when on.
	Reach: Vector3,
	Cross: Vector3?,
	Split: number,
	Palette: Look.Palette,
	Width: number,
	Vary: number,
	--- Seconds after the burst at which it can be seen, goes out, and looks different next.
	From: number,
	Out: number,
	Next: number,
	Delay: number,
	Stage: number,
	IsLit: boolean,
}

--- Where a star flies, and whether it belongs to the ball in the middle.
type Place = { Reach: Vector3, IsCore: boolean }

--- Any vector that is square to one, and a second one square to both.
local function sides(unit: Vector3): (Vector3, Vector3)
	local across = unit:Cross(if math.abs(unit.Y) > 0.9 then Vector3.xAxis else Vector3.yAxis).Unit
	return across, unit:Cross(across).Unit
end

--- Points spread evenly over a ball, but not as evenly as if they were drawn with a compass.
local function ball(count: number, random: Random): { Vector3 }
	local list = {}
	local turn = random:NextNumber(0, 2 * math.pi)
	for index = 1, count do
		local height = math.clamp(1 - 2 * (index - 0.5 + random:NextNumber(-0.4, 0.4)) / count, -1, 1)
		local angle = index * GOLDEN + turn + random:NextNumber(-0.22, 0.22)
		local flat = math.sqrt(1 - height * height)
		list[index] = Vector3.new(flat * math.cos(angle), height, flat * math.sin(angle))
	end
	return list
end

--- The ways of the stars of a kind, as parts of its radius.
local function layOut(
	pattern: string,
	count: number,
	hasCore: boolean,
	random: Random,
	frame: CFrame
): { Place }
	local list: { Place } = {}
	local function place(way: Vector3, isCore: boolean?)
		table.insert(list, { Reach = frame:VectorToWorldSpace(way), IsCore = isCore == true })
	end
	if pattern == "ring" then
		-- Never seen from its edge by those it is for.
		local normal = Vector3.new(random:NextNumber(-0.75, 0.75), random:NextNumber(-0.75, 0.75), 1).Unit
		local right, up = sides(normal)
		for index = 1, count do
			local angle = (index + random:NextNumber(-0.32, 0.32)) / count * 2 * math.pi
			place(
				(right * math.cos(angle) + up * math.sin(angle) + normal * random:NextNumber(-0.04, 0.04))
					* random:NextNumber(0.94, 1.06)
			)
		end
	elseif pattern == "fan" then
		for index = 1, count do
			local angle = index * GOLDEN
			local out = FAN * math.sqrt((index - 0.5) / count)
			place(
				Vector3.new(out * math.cos(angle), math.sqrt(1 - out * out), out * math.sin(angle))
					* random:NextNumber(0.6, 1.05)
			)
		end
	elseif pattern == "arms" then
		local arms = math.max(math.round(count / ARM), 1)
		for index, unit in ball(arms, random) do
			-- Palms open upwards.
			local way = (unit + Vector3.new(0, 0.32, 0)).Unit
			local across, other = sides(way)
			local far = random:NextNumber(0.86, 1.08)
			for star = 1, ARM do
				if #list < count then
					local angle = (star + index * 0.37) / ARM * 2 * math.pi
					local beside = (across * math.cos(angle) + other * math.sin(angle)) * ARM_WIDTH
					place((way + beside * random:NextNumber(0.4, 1.2)) * far * random:NextNumber(0.72, 1.04))
				end
			end
		end
	else
		local inner = if hasCore then math.round(CORE * count) else 0
		for _, unit in ball(count - inner, random) do
			place(unit * random:NextNumber(0.9, 1.06))
		end
		for _, unit in ball(inner, random) do
			place(unit * CORE_REACH * random:NextNumber(0.92, 1.06), true)
		end
	end
	-- So that a shell that is still being got ready is thin, and not half a ball.
	random:Shuffle(list)
	return list
end

--- An emitter for one layer of particles.
local function newEmitter(
	scope: Scope.Scope,
	stage: Stage.Stage,
	kind: Kinds.Kind,
	layer: Kinds.Layer,
	palette: Look.Palette,
	reach: number,
	size: number,
	parent: Instance
): ParticleEmitter
	local day = stage.IsDay
	local calm = if stage.Reduced then Look.CALM else 1
	local own: Color3 = (palette :: any)[layer.Color]
	local speed = reach * kind.Air
	local isFan = kind.Pattern == "fan"
	local properties: { [string]: any } = {
		Texture = Look.GLOW,
		Rate = 0,
		Speed = NumberRange.new(speed * layer.Slowest, speed * layer.Fastest),
		Drag = kind.Air * HALVES,
		Acceleration = Vector3.new(0, -kind.Fall, 0),
		Lifetime = NumberRange.new(layer.Shortest, layer.Longest),
		LightInfluence = 0,
		LightEmission = if day then 0 else 1,
		-- Evenly in every direction, away from the middle.
		Shape = if isFan then Enum.ParticleEmitterShape.Box else Enum.ParticleEmitterShape.Sphere,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		EmissionDirection = Enum.NormalId.Top,
		SpreadAngle = if isFan then Vector2.new(18, 18) else Vector2.zero,
		Parent = parent,
	}
	if layer.Kind == "stars" then
		properties.Color = if layer.Color == "Star"
			then Look.changing(palette.Star, palette.Later, day)
			else Look.burning(own, day)
		-- Drawn out along the way as long as they are fast, and round balls when they hang in the air.
		properties.Orientation = Enum.ParticleOrientation.VelocityParallel
		properties.Squash = Look.keys({ 0, -1.8 }, { 0.2, -0.8 }, { 0.45, -0.1 }, { 1, 0 })
		properties.Size = Look.keys({ 0, size }, { 0.7, size * 0.95, size * 0.1 }, { 1, size * 0.5 })
		properties.Transparency = Look.keys({ 0, 0 }, { 0.82, 0 }, { 1, 1 })
		properties.Brightness = if day then 1 else 6 * calm
	elseif layer.Kind == "streaks" then
		properties.Color = Look.burning(own, day, true)
		properties.Orientation = Enum.ParticleOrientation.VelocityParallel
		properties.Squash = Look.keys({ 0, -2.6 }, { 0.3, -2.4 }, { 0.7, -1.7 }, { 1, -1.2 })
		properties.Size = Look.keys({ 0, size * 0.8 }, { 0.15, size }, { 0.6, size * 0.8 }, { 1, size * 0.5 })
		properties.Transparency = Look.keys({ 0, 0 }, { 0.6, 0.2, 0.1 }, { 1, 1 })
		properties.Brightness = if day then 1 else 5 * calm
	elseif layer.Kind == "sparks" then
		properties.Color = Look.burning(own, day, true)
		properties.Size = Look.keys(
			{ 0, size * 0.8, size * 0.3 },
			{ 0.5, size, size * 0.4 },
			{ 1, size * 0.4 }
		)
		properties.Transparency = Look.keys({ 0, 0.4 }, { 0.3, 0.2, 0.2 }, { 0.7, 0.35, 0.2 }, { 1, 1 })
		properties.Brightness = if day then 1 else 4
	else
		-- Each one shows up three times in a row, for moments that are other ones for each.
		properties.Color = Look.plain(if day then Look.SPARK else Look.POP)
		properties.Size = Look.keys(
			{ 0, 0 },
			{ 0.55, 0 },
			{ 0.57, size, size * 0.4 },
			{ 0.63, 0 },
			{ 0.68, 0 },
			{ 0.7, size, size * 0.4 },
			{ 0.77, 0 },
			{ 0.82, 0 },
			{ 0.84, size * 0.8, size * 0.4 },
			{ 0.93, 0 },
			{ 1, 0 }
		)
		properties.Brightness = if day then 1 else 6
	end
	return New(scope, "ParticleEmitter", properties)
end

--- Gets everything for a shell ready.
function Burst.new(scope: Scope.Scope, stage: Stage.Stage, pool: any, planned: Plan.Planned)
	local shell = planned.Shell
	local kind = Kinds[shell.Kind]
	local own = scope:Child()
	local from, to = stage.Frame * shell.From, stage.Frame * shell.To
	local palette = Look.PALETTES[shell.Palette]
	local isComet = shell.Kind == "comet"
	local isFan = kind.Pattern == "fan"
	local thin = stage.Thickness(if isFan then from else to)
	local self = setmetatable({
		Scope = own,
		Stage = stage,
		Pool = pool,
		Shell = shell,
		Kind = kind,
		Palette = palette,
		From = from,
		To = to,
		--- Seconds that the first part takes, which is all there is of a comet.
		Climb = if isComet then kind.Burn else shell.Rise,
		Rocket = nil :: Pool.Star?,
		Sparks = nil :: ParticleEmitter?,
		Emitters = {} :: { { Emitter: ParticleEmitter, Count: number } },
		Flying = {} :: { Flying },
		--- Its stars that are dressed up already, out of all.
		Places = nil :: { Place }?,
		Dressed = 0,
		Random = Random.new(shell.Seed),
		Wave = Vector3.yAxis,
		Stars = planned.Stars,
		Life = planned.Life,
		Particles = planned.Particles,
		--- What the stars lose that lose sparks, and how many of them there are.
		Shedders = {} :: { [Flying]: ParticleEmitter },
		Shedding = 0,
		--- How clear its particles were before they faded.
		Clear = {} :: { [ParticleEmitter]: NumberSequence },
		HasBurst = false,
		Thin = thin,
		--- With fewer screen points than a star needs, all particles are drawn larger.
		Grown = math.clamp(1.15 * thin, 0.5, 2.2),
		--- Seconds after the burst at which nothing of it is left.
		Lasts = planned.Life,
		--- Whether it has burst, which its show notes here.
		IsSeen = false,
	}, Burst)

	local carrier: Part = New(own, "Part", {
		Name = "Shell",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one,
		Position = if isFan then from else to,
	})
	local missing = if kind.Stars > 0 then 1 - planned.Stars / kind.Stars else 1
	for _, layer in kind.Layers do
		-- Streaks stand in for the stars that this device doesn't have.
		local count = math.round(
			layer.Count * if layer.Kind == "streaks" then missing * planned.Streaks else planned.Particles
		)
		if count > 0 and not (stage.Reduced and layer.Kind ~= "stars" and layer.Kind ~= "streaks") then
			table.insert(self.Emitters, {
				Emitter = newEmitter(
					own,
					stage,
					kind,
					layer,
					palette,
					shell.Size,
					layer.Size * self.Grown * if stage.IsDay then 1.35 else 1,
					carrier
				),
				Count = count,
			})
			self.Lasts = math.max(self.Lasts, layer.Longest)
		end
	end
	if kind.Flash > 0 and not stage.Reduced and not stage.IsDay then
		local size = kind.Flash * shell.Size
		table.insert(self.Emitters, {
			Emitter = New(own, "ParticleEmitter", {
				Texture = Look.GLOW,
				Color = Look.plain(Look.FLASH),
				Size = Look.keys({ 0, size }, { 1, size * 1.5 }),
				Transparency = Look.keys({ 0, 0.25 }, { 0.3, 0.55 }, { 1, 1 }),
				Rate = 0,
				Speed = NumberRange.new(0),
				Lifetime = NumberRange.new(FLASH),
				LightInfluence = 0,
				LightEmission = 1,
				Brightness = 2,
				Parent = carrier,
			}),
			Count = 1,
		})
	end
	local rocket = if self.Climb > 0 then pool:Take() else nil
	if rocket then
		self.Rocket = rocket
		local isTrunk = kind.Trunk == true
		local style = Look.tail(
			if isComet or isTrunk then palette.Star else Look.SPARK,
			if isComet then "comet" elseif isTrunk then "trunk" else "rising",
			stage.IsDay,
			stage.Reduced
		)
		local width = if isComet then kind.Width elseif isTrunk then TRUNK_WIDTH else 1.3
		Pool.Dress(rocket, style, thin * width, self.Random:NextNumber(0.8, 1.2))
		rocket.Trail.Lifetime = if isComet then kind.Tail elseif isTrunk then Plan.TRUNK else Plan.TRAIL
		if not stage.Reduced and planned.Particles > 0.2 then
			local strong = if isComet or isTrunk then 2 else 1
			self.Sparks = New(own, "ParticleEmitter", {
				Texture = Look.GLOW,
				Color = Look.burning(if isComet then palette.Star else Look.SPARK, stage.IsDay, true),
				Size = Look.keys({ 0, 1.3 * self.Grown, 0.4 }, { 1, 0.4 * self.Grown }),
				Transparency = Look.keys({ 0, 0.1 }, { 0.5, 0.35, 0.2 }, { 1, 1 }),
				Rate = TRAIL_SPARKS * strong * math.min(planned.Particles, 1),
				Lifetime = NumberRange.new(0.5, 1.2 * strong),
				Speed = NumberRange.new(0.5, 4),
				SpreadAngle = Vector2.new(180, 180),
				Drag = 1.5,
				Acceleration = Vector3.new(0, -13, 0),
				LightInfluence = 0,
				LightEmission = if stage.IsDay then 0 else 1,
				Brightness = if stage.IsDay then 1 else 3,
				Enabled = false,
				Parent = rocket.Part,
			})
		end
	end
	carrier.Parent = stage.Base
	return self
end

--- Dresses up one star, or for a crossette, the four that it becomes. Returns whether there were enough.
local function dress(self: any, place: Place): boolean
	local shell: Show.Shell, kind: Kinds.Kind, stage: Stage.Stage = self.Shell, self.Kind, self.Stage
	local random: Random = self.Random
	local parts = if kind.Splits then 4 else 1
	local palette: Look.Palette = if place.IsCore and shell.Core
		then Look.PALETTES[shell.Core]
		else self.Palette
	local first = kind.Stages[1]
	local style = Look.tail((palette :: any)[first.Color], first.Tail, stage.IsDay, stage.Reduced)
	-- Burning and tail together never take longer than the plan allows.
	local life: number = self.Life
	local tail = math.min(kind.Tail, 0.45 * life)
	local usual = math.min(kind.Burn * shell.Slow, (life - tail) / (1 + kind.Spread))
	if stage.IsDay then
		tail = life * (1 - DAY_BURN)
		usual = life * DAY_BURN / (1 + kind.Spread)
	end
	local reach = place.Reach * shell.Size
	local across, other = sides(place.Reach.Unit)
	local turn = random:NextNumber(0, math.pi)
	local split = if kind.Splits then kind.Splits + random:NextNumber(-SCATTER, SCATTER) else math.huge
	local delay = WAVE * (0.5 + 0.5 * place.Reach.Unit:Dot(self.Wave))
	for part = 1, parts do
		local star: Pool.Star? = self.Pool:Take()
		if not star then
			return false
		end
		local burn = usual * random:NextNumber(1 - kind.Spread, 1 + kind.Spread)
		local width = self.Thin * kind.Width * random:NextNumber(0.85, 1.15) * if stage.IsDay then 0.8 else 1
		local vary = random:NextNumber(0.7, 1.5)
		Pool.Dress(star, style, width, vary)
		star.Trail.Lifetime = tail
		local angle = turn + (part - 1) * math.pi / 2
		local second = kind.Stages[2]
		table.insert(self.Flying, {
			Star = star,
			Reach = reach,
			Cross = if parts == 1
				then nil
				else (across * math.cos(angle) + other * math.sin(angle)) * shell.Size * CROSS,
			Split = split,
			Palette = palette,
			Width = width,
			Vary = vary,
			From = if part == 1 then 0 else split,
			Out = burn,
			Next = if second then second.At * usual + delay else math.huge,
			Delay = delay,
			Stage = 1,
			IsLit = false,
		})
	end
	local sheds = kind.Sheds
	if sheds and not stage.Reduced and self.Shedding < sheds.Stars * self.Particles then
		self.Shedding += 1
		self.Lasts = math.max(self.Lasts, usual * (1 + kind.Spread) + sheds.Seconds)
		self:Shed(self.Flying[#self.Flying], sheds)
	end
	return true
end

--- Lets a star lose sparks as long as it burns.
function Burst.Shed(self: any, flying: Flying, sheds: Kinds.Shedding)
	local day = self.Stage.IsDay
	local size = sheds.Size * self.Grown
	local emitter = New(self.Scope, "ParticleEmitter", {
		Name = "Sheds",
		Texture = Look.GLOW,
		Color = Look.burning((flying.Palette :: any)[sheds.Color], day, true),
		-- They get bright a moment after the star has passed, and each at another time.
		Size = Look.keys(
			{ 0, size * 0.3 },
			{ 0.3, size, size * 0.5 },
			{ 0.6, size * 0.6, size * 0.5 },
			{ 1, 0 }
		),
		Transparency = Look.keys({ 0, 0.5 }, { 0.3, 0.05 }, { 0.8, 0.3, 0.2 }, { 1, 1 }),
		Rate = sheds.Rate,
		Lifetime = NumberRange.new(0.5 * sheds.Seconds, sheds.Seconds),
		Speed = NumberRange.new(0, 2),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 1,
		Acceleration = Vector3.new(0, -7, 0),
		LightInfluence = 0,
		LightEmission = if day then 0 else 1,
		Brightness = if day then 1 else 7,
		Enabled = false,
		Parent = flying.Star.Part,
	})
	self.Shedders[flying] = emitter
end

--- Switches the sparks that a star loses on or off.
local function shed(self: any, flying: Flying, enabled: boolean)
	local emitter: ParticleEmitter? = self.Shedders[flying]
	if emitter then
		emitter.Enabled = enabled
	end
end

--- Dresses up its stars a few at a time, so that no single frame has to do all of them. Part is how many of them
--- have to be ready now, from 0 to 1.
local function prepare(self: any, part: number)
	local kind: Kinds.Kind = self.Kind
	local places: { Place }? = self.Places
	if not places then
		local random: Random = self.Random
		self.Wave =
			Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 1), random:NextNumber(-0.4, 0.4)).Unit
		places = if kind.Stages[1]
			then layOut(kind.Pattern, self.Stars, self.Shell.Core ~= nil, random, self.Stage.Frame)
			else {}
		self.Places = places
	end
	local list = places :: { Place }
	local ready = math.ceil(#list * math.clamp(part, 0, 1))
	while self.Dressed < ready do
		if not dress(self, list[self.Dressed + 1]) then
			break
		end
		self.Dressed += 1
	end
end

--- The next look of a star that has burned long enough for it.
local function advance(self: any, flying: Flying)
	local stages = (self.Kind :: Kinds.Kind).Stages
	flying.Stage += 1
	local now = stages[flying.Stage]
	Pool.Dress(
		flying.Star,
		Look.tail((flying.Palette :: any)[now.Color], now.Tail, self.Stage.IsDay, self.Stage.Reduced),
		flying.Width,
		flying.Vary
	)
	local after = stages[flying.Stage + 1]
	flying.Next = if after then after.At * flying.Out + flying.Delay else math.huge
end

--- Moves the shell on its way up. T is in seconds since it left the ground.
local function rise(self: any, t: number)
	local rocket: Pool.Star? = self.Rocket
	if not rocket then
		return
	end
	local part = t / self.Climb
	local from: Vector3, to: Vector3 = self.From, self.To
	local up = Show.climb(part)
	-- It leans over to its side more than it climbs in the end, like anything that is thrown.
	local along = up * 0.6 + part * 0.4
	self.Pool:Move(
		rocket,
		Vector3.new(
			from.X + (to.X - from.X) * along,
			from.Y + (to.Y - from.Y) * up,
			from.Z + (to.Z - from.Z) * along
		)
	)
	if not rocket.Trail.Enabled then
		rocket.Part.Position = from
		rocket.Trail.Enabled = true
		if self.Sparks then
			self.Sparks.Enabled = true
		end
	end
end

--- Where the parts of a shell are at a time, in seconds since its burst. Returns whether anything is left of it.
function Burst.Update(self: any, t: number): boolean
	local kind: Kinds.Kind, pool = self.Kind, self.Pool
	local shell: Show.Shell = self.Shell
	local isComet = shell.Kind == "comet"
	local climbing = if isComet then t else t + shell.Rise
	local rocket: Pool.Star? = self.Rocket
	if rocket then
		if climbing < self.Climb then
			if climbing >= 0 then
				rise(self, climbing)
			end
		else
			rocket.Trail.Enabled = false
			if self.Sparks then
				self.Sparks.Enabled = false
			end
			if climbing > self.Climb + rocket.Trail.Lifetime then
				pool:Return(rocket)
				self.Rocket = nil
			end
		end
	end
	if isComet then
		-- The last sparks outlive the tail.
		return t < self.Climb + 2
	end
	if not self.HasBurst and t > -Plan.READY then
		prepare(self, if t >= 0 then 1 else (1 + t / Plan.READY) / READY_PART)
	end
	if t < 0 then
		return true
	end
	if not self.HasBurst then
		self.HasBurst = true
		for _, one in self.Emitters do
			one.Emitter:Emit(one.Count)
		end
	end

	local air = kind.Air
	local gone = 1 - math.exp(-air * t)
	local base: Vector3 = (if kind.Pattern == "fan" then self.From else self.To)
		- Vector3.new(0, kind.Fall / air * (t - gone / air), 0)
	local flyings: { Flying } = self.Flying
	for index = #flyings, 1, -1 do
		local flying = flyings[index]
		local star = flying.Star
		if t < flying.From then
			continue
		elseif t > flying.Out then
			if flying.IsLit then
				flying.IsLit = false
				star.Trail.Enabled = false
				shed(self, flying, false)
			elseif t > flying.Out + star.Trail.Lifetime then
				pool:Return(star)
				flyings[index] = flyings[#flyings]
				flyings[#flyings] = nil
			end
			continue
		end
		if t > flying.Next then
			advance(self, flying)
		end
		local position = base + flying.Reach * gone
		if flying.Cross and t > flying.Split then
			position += flying.Cross * (1 - math.exp(-CROSS_AIR * (t - flying.Split)))
		end
		pool:Move(star, position)
		if not flying.IsLit then
			flying.IsLit = true
			star.Part.Position = position
			star.Trail.Enabled = true
			shed(self, flying, true)
		end
	end
	return #flyings > 0 or self.Rocket ~= nil or t < self.Lasts
end

--- Puts out everything that burns, for a show that is stopped. Its tails are gone within some seconds, and its
--- particles fade along with Fade.
function Burst.Quench(self: any, seconds: number)
	for _, flying: Flying in self.Flying do
		local trail = flying.Star.Trail
		trail.Lifetime = math.min(trail.Lifetime, seconds)
		trail.Enabled = false
	end
	if self.Rocket then
		self.Rocket.Trail.Lifetime = seconds
		self.Rocket.Trail.Enabled = false
	end
	for _, emitter: ParticleEmitter in self:All() do
		emitter.Enabled = false
		self.Clear[emitter] = emitter.Transparency
	end
end

--- Shows only a part of its particles' brightness, from 0 to 1. After Quench.
function Burst.Fade(self: any, part: number)
	for emitter: ParticleEmitter, transparency in self.Clear do
		emitter.Transparency = Look.fade(transparency, part)
	end
end

--- Every emitter that it has.
function Burst.All(self: any): { ParticleEmitter }
	local list = {}
	for _, one in self.Emitters do
		table.insert(list, one.Emitter)
	end
	for _, emitter in self.Shedders do
		table.insert(list, emitter)
	end
	if self.Sparks then
		table.insert(list, self.Sparks)
	end
	return list
end

--- Ends it at once and gives back what it borrowed.
function Burst.Destroy(self: any)
	for _, flying: Flying in self.Flying do
		self.Pool:Return(flying.Star)
	end
	table.clear(self.Flying)
	if self.Rocket then
		self.Pool:Return(self.Rocket)
		self.Rocket = nil
	end
	self.Scope:Destroy()
end

return Burst
