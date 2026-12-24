--!strict
--[[
	The lightning of a storm: light in the clouds, crawlers along them, and bolts, most of them far away. The weather
	itself is Client/Effects/Weather.

		Seed        number
		At          number, server time at which the storm began
		Middles     { { From, Place } }, see LightningTimeline. The server sends all of them again when there is another
		Tier        string?, for tests: "low", "medium" or "high"

	  LightningTimeline (Shared)  what flashes when and where, and how bright it is at each moment
	  Target                      where a bolt ends, far from people
	  Path, Bolt                  its shape, and the beams that draw it
	  Clouds                      clouds that are lit from within
	  Light                       light on everything else, sparks and steam
	  Thunder                     what is heard, later than it is seen
	  Pool, Look, Tiers           the beams; colours and textures; how much of it a device draws

	Each flash is made ready a moment before it is seen. Something runs in every frame only while there is one.

	With reduced motion, and while a nuke, fireworks or a disco have flashes of their own, nothing flashes at all: now
	and then the clouds glow slowly, or a bolt far away fades in and out. All of it can still be heard.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Bolt = require(script.Bolt)
local Clouds = require(script.Clouds)
local EffectRunner = require(Client.EffectRunner)
local Light = require(script.Light)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Path = require(script.Path)
local Pool = require(script.Pool)
local Scope = require(Client.Core.Scope)
local Target = require(script.Target)
local Thunder = require(script.Thunder)
local Tiers = require(script.Tiers)
local Timeline = require(Client.Parent.Shared.LightningTimeline)

--- Effects that have flashes of their own, each within the limit for the eyes, but not together with these.
local FLASHING = { "Nuke", "Fireworks", "Disco" }
--- Seconds before a flash in which everything for it is made.
local AHEAD = 0.35
--- Studs that the clouds are above the camera at least, however high that is, and above what is struck.
local ABOVE = 110
--- What leads from a bolt up to them: studs that aren't worth it, how long a piece is, and how many there are.
local GAP, ABOVE_PIECE, ABOVE_PIECES = 4, 12, NumberRange.new(3, 14)
--- Beams that are made in one frame while the storm comes up.
local AT_ONCE = 6
--- How much brighter clouds are lit from within when the sun is up, or they would hardly show in a sky that is bright.
local BY_DAY = 1.35
--- Studs above the camera in which a roof counts.
local ROOF = 200
--- Seconds that the return stroke takes from the ground to the clouds. In truth it can't be seen.
local BACK = 0.05
--- Brightness of the leader and of its tip, which are so close that a piece doesn't blink when the tip passes. The same of
--- a crawler while it spreads, and seconds until the tip has gone on.
local LEADER, TIP = 0.14, 0.23
local CRAWL, CRAWL_TIP = 0.4, 0.75
--- How bright a crawler is compared to a bolt.
local CRAWLER = 0.75
--- What is left of that at the ends of its arms.
local CRAWL_END = 0.2
local TIP_SECONDS = 0.05
--- Brightness of what is left of the channel after the last stroke.
local EMBERS = 0.2
--- Studs at which rain hides some of a bolt, and all but this much is hidden at its foot.
local RAIN, SEEN = 1300, 0.3
--- Without ground: the parts of its way in which a bolt fades.
local FADES, GONE = 0.45, 0.85
--- The largest change of a ribbon's brightness that is left out, to do less in a frame.
local SMALLEST = 0.008
--- Seconds in which a flash fades when it is stopped, or when somebody asks for less motion.
local STOP = 0.3
--- How bright it is with reduced motion.
local CALM = 0.42
--- Average seconds per frame that are too slow, and frames that are needed to tell.
local SLOW, FRAMES = 1 / 28, 25
--- Seconds ago in which there can have been a flash whose thunder isn't here yet.
local EARLIER = 8

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local seed: number, middles: { Timeline.Middle } = params.Seed, params.Middles
	local scope = Scope.new()
	--- Goes on for a moment after the end.
	local remains = Scope.new()
	local base: Part = New(remains, "Part", {
		Name = "KeystoneLightning",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one,
		Position = Timeline.middle(middles, Timeline.next(seed, 0)),
		Parent = Workspace,
	})
	local pool = Pool(remains, base)
	local player = Players.LocalPlayer
	--- When it was told to stop, and how much slower than wanted the device was.
	local hasEnded = false
	local slower = 0

	local function clock(): number
		return Workspace:GetServerTimeNow() - params.At
	end
	local function getTier(): Tiers.Tier
		local tier: Tiers.Tier = Tiers.All[params.Tier] or Tiers.pick()
		if slower > 0 and not params.Tier then
			return if tier == Tiers.All.high and slower == 1 then Tiers.All.medium else Tiers.All.low
		end
		return tier
	end
	local function isCalm(): boolean
		for _, name in FLASHING do
			if EffectRunner.IsRunning(name) then
				return true
			end
		end
		return Motion.Reduced:get()
	end
	local function isIndoors(): boolean
		local camera = Workspace.CurrentCamera
		local rays = RaycastParams.new()
		rays.RespectCanCollide = true
		rays.FilterType = Enum.RaycastFilterType.Exclude
		rays.FilterDescendantsInstances = { player.Character :: any }
		return camera ~= nil and Workspace:Raycast(camera.CFrame.Position, Vector3.yAxis * ROOF, rays) ~= nil
	end

	--- Where a flash is for this player, how high its clouds are for everybody, where the player looks from, and how far
	--- away it is.
	local function locate(flash: Timeline.Flash): (Vector3, number, Vector3, number)
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else base.Position
		if not (eye.Magnitude < math.huge) then
			-- Other scripts can put it nowhere for a moment.
			eye = base.Position
		end
		local place = Timeline.place(Timeline.middle(middles, flash), flash, eye)
		local clouds = place.Y + Timeline.height(flash)
		local isInClouds = flash.Kind == "cloud" or flash.Kind == "crawler"
		local above = if isInClouds then math.max(clouds - eye.Y, ABOVE) else math.max(place.Y - eye.Y, 0)
		local aside = ((place - eye) * Vector3.new(1, 0, 1)).Magnitude
		return place, clouds, eye, math.sqrt(aside * aside + above * above)
	end
	--- Plays the thunder of a flash whose first stroke is in so many seconds, or was that long ago.
	local function thunder(flash: Timeline.Flash, seconds: number)
		local place, _, _, away = locate(flash)
		local isBolt = flash.Kind == "near" or flash.Kind == "far"
		Thunder.play(scope, away, seconds, if isBolt then place else nil, isIndoors)
	end

	--- Makes everything for a flash and returns what shows it at a moment, in seconds since it began. Must not be called
	--- while there is another.
	local function prepare(
		scoped: Scope.Scope,
		flash: Timeline.Flash,
		calm: boolean
	): (t: number, dim: number) -> ()
		local tier = getTier()
		local place, clouds, eye, away = locate(flash)
		local kind = flash.Kind
		local random = Random.new(flash.Seed)
		local isBolt = kind == "far" or (kind == "near" and not calm)
		local isCrawler = kind == "crawler" and not calm
		local target = if isBolt then Target.find(place, clouds, kind == "near") else nil
		local leader = flash.Strokes[1].At

		-- Everybody sees the same bolt. Only those who are so high up that their clouds are above it see something else:
		-- where it comes from.
		local top = math.max(clouds, if target then target.Position.Y + ABOVE else -math.huge)
		local own = math.max(top, eye.Y + ABOVE)

		pool:Clear()
		-- What the beams belong to has to be where they are, or Roblox may leave them out.
		base.Position = Vector3.new(place.X, own, place.Z)

		local source = Vector3.new(place.X, own, place.Z)
		if target then
			-- The bolt doesn't come down straight.
			local lean = random:NextNumber(0, 2 * math.pi)
			local foot = target.Position
			source = Vector3.new(foot.X, top, foot.Z)
				+ Vector3.new(math.cos(lean), 0, math.sin(lean))
					* random:NextNumber(0.1, 0.4)
					* (top - foot.Y)
			base.Position = (source + foot) / 2
		end
		-- First what is small in number. The branches get the beams that are left.
		local isInside = not target and not isCrawler
		local high = Timeline.height(flash)
		local isDay = Lighting:GetSunDirection().Y > 0
		Clouds(pool, {
			Place = Vector3.new(source.X, own + high * (if isInside then 0.2 else 0.06), source.Z),
			Eye = eye,
			Seed = flash.Seed,
			Count = if isInside then tier.Lumps else math.ceil(tier.Lumps / 2),
			Spread = high * if isInside then random:NextNumber(0.8, 1.2) elseif isCrawler then 1.2 else 0.6,
			Light = (if isInside then random:NextNumber(0.65, 1) elseif isCrawler then 0.6 else 0.9)
				* (if isDay then BY_DAY else 1),
			Limit = tier.Beams,
		})
		local light: Light.Light? = nil
		if not calm then
			light = Light(scoped, remains, base, {
				Tier = tier,
				From = if target then target.Position + Vector3.yAxis * 40 else source,
				Eye = eye,
				Hit = target,
				Away = away,
				IsIndoors = isIndoors(),
				Lifts = not EffectRunner.Has("Fullbright"),
				Pool = pool,
			})
		end
		if target then
			local rain = math.clamp(away / RAIN, 0, 1) * (1 - SEEN)
			local rise, pieces = own - top, 0
			local above: { Vector3 }? = nil
			if rise > GAP then
				pieces = math.clamp(math.round(rise / ABOVE_PIECE), ABOVE_PIECES.Min, ABOVE_PIECES.Max)
				above = Path.above(flash.Seed, source + Vector3.yAxis * rise, source, pieces)
			end
			--- Which part of its way is before the bolt.
			local first = -pieces / Path.PIECES
			Bolt(pool, {
				Channels = Path.bolt(flash.Seed, source, target.Position),
				Above = above,
				Tier = tier,
				Seed = flash.Seed,
				Leader = leader,
				Back = BACK,
				Eye = eye,
				Away = away,
				Along = function(part)
					return Timeline.smooth(first - 0.05, first + 0.14, part)
						* (1 - rain * Timeline.smooth(0.1, 0.9, part))
						* if target.Normal then 1 else 1 - Timeline.smooth(FADES, GONE, part)
				end,
				Thick = 1,
			})
		elseif isCrawler then
			Bolt(pool, {
				Channels = Path.crawler(flash.Seed, source),
				Tier = tier,
				Seed = flash.Seed,
				Leader = leader,
				Back = BACK,
				Eye = eye,
				Away = away,
				Along = function(part)
					return CRAWLER * (1 - (1 - CRAWL_END) * part) * (1 - Timeline.smooth(0.85, 1.02, part))
				end,
				Thick = 0.7,
			})
		end

		local trail, tip = if isCrawler then CRAWL else LEADER, if isCrawler then CRAWL_TIP else TIP
		local last = flash.Strokes[#flash.Strokes].At
		--- How bright a ribbon is.
		local function level(ribbon: Pool.Ribbon, t: number): number
			if calm then
				return CALM * Timeline.calm(t)
			end
			local lit = t - ribbon.Lag
			if ribbon.Follows == "area" then
				return Timeline.area(flash, lit)
			end
			local isBranch = ribbon.Follows == "branch"
			local now = Timeline.channel(flash, lit, if isBranch then 1 else nil)
			local passed = t - ribbon.Passed
			if passed > 0 and t < leader + BACK + Timeline.RISE then
				now = math.max(now, tip + (trail - tip) * Timeline.smooth(0, TIP_SECONDS, passed))
			end
			-- What is left of a branch is from the first stroke.
			local since = lit - if isBranch then flash.Strokes[1].At else last
			if since > 0 then
				now = math.max(
					now * (1 - Timeline.smooth(0.3, Timeline.GLOW - 0.1, since)),
					EMBERS
						* (1 - Timeline.smooth(0.5 * ribbon.Out, ribbon.Out, since))
						* math.min(since / 0.1, 1)
				)
			end
			return now
		end
		return function(t, dim)
			for _, ribbon in pool.Used do
				local now = level(ribbon, t) * dim
				local isOn = now * math.min(ribbon.Peak, 1) > SMALLEST
				if isOn ~= ribbon.Beam.Enabled then
					ribbon.Beam.Enabled = isOn
				end
				if isOn and math.abs(now - ribbon.Now) > math.max(SMALLEST, 0.02 * ribbon.Now) then
					ribbon.Now = now
					ribbon.Beam.Brightness = ribbon.Peak * now
				end
			end
			if light then
				light.Update(Timeline.area(flash, t) * dim, Timeline.channel(flash, t))
			end
		end
	end

	--- Shows one flash until it is over.
	local function show(flash: Timeline.Flash, calm: boolean)
		local own = remains:Child()
		local update = prepare(own, flash, calm)
		local length = if calm then Timeline.CALM else flash.Length
		local thread = coroutine.running()
		local dim, frames, spent = 1, 0, 0
		own:Connect(RunService.PreRender, function(delta: number)
			local t = clock() - flash.At
			frames, spent = frames + 1, spent + delta
			if hasEnded or (not calm and isCalm()) then
				dim -= delta / STOP
			end
			if t >= length or dim <= 0 then
				own:Destroy()
				pool:Clear()
				if frames > FRAMES and spent / frames > SLOW then
					slower += 1
				end
				if not hasEnded then
					task.spawn(thread)
				end
			elseif t > 0 then
				update(t, dim)
			end
		end)
		coroutine.yield()
	end

	scope:Add(Thunder.preload())
	--- The time from which on flashes are still to come.
	local from = clock()
	for _, flash in Timeline.between(seed, math.max(from - EARLIER, 0), from) do
		if flash.At + flash.Strokes[1].At < from then
			thunder(flash, flash.At + flash.Strokes[1].At - from)
		end
	end
	scope:Add(task.spawn(function()
		-- Nothing flashes for the first seconds.
		while pool:Grow(AT_ONCE, getTier().Beams) do
			task.wait()
		end
	end))
	scope:Add(task.spawn(function()
		while true do
			local wasCalm = isCalm()
			local flash = Timeline.next(seed, from)
			from = flash.At + flash.Length + 0.01
			local wait = flash.At - AHEAD - clock()
			if wait > 0 then
				task.wait(wait)
			end
			local now = clock()
			if not base:IsDescendantOf(Workspace) then
				-- Something has emptied the map.
				return
			elseif now > flash.At + flash.Length - 0.2 then
				-- This device was asleep.
				from = math.max(from, now)
				continue
			end
			local first = flash.At + flash.Strokes[1].At
			if first >= now then
				thunder(flash, first - now)
			end
			-- What another show leaves behind may have flashed a moment ago.
			local calm = isCalm() or wasCalm
			if calm and not Timeline.isCalm(seed, flash) then
				continue
			end
			if Workspace.CurrentCamera then
				show(flash, calm)
				from = math.max(from, clock())
			end
		end
	end))

	return function()
		hasEnded = true
		scope:Destroy()
		remains:Delay(STOP + 0.2, function()
			remains:Destroy()
		end)
	end, function(data: any)
		middles = data
	end
end
