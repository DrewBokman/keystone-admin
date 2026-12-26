--!strict
--[[
	The lightning of a storm: light in the clouds, crawlers along them, and bolts, most of them far away. The weather
	itself is Client/Effects/Weather.

		Seed        number
		At          number, server time at which the storm began
		Middles     { { From, Place } }, see LightningTimeline. The server sends all of them again when there is another
		Tier        string?, for tests: "low", "medium" or "high"

	Other shows are made of the same parts, so all of these but the first are in Client/Effects/Lightning:

	  LightningTimeline (Shared)  what flashes when and where, and how bright it is at each moment
	  Target                      where a bolt ends, far from people
	  Path, Bolt, Fall            its shape, the beams that draw it, and all of it from the clouds to the ground
	  Glow                        how bright each beam is at a moment
	  Clouds                      clouds that are lit from within
	  Light, Impact               light on everything else; sparks and steam
	  Thunder                     what is heard, later than it is seen
	  Pool, Look, Tiers           the beams; colours and textures; how much of it a device draws
	  Flashes                     how often it may flash, together with everything else that does
	  Sky                         where the player looks from

	Features/Lightning/Client/Effects/Strike uses the same for bolts that people call.

	Each flash is made ready a moment before it is seen. Something runs in every frame only while there is one.

	With reduced motion, and while a nuke, fireworks or a disco have flashes of their own, nothing flashes at all: now
	and then the clouds glow slowly, or a bolt far away fades in and out. All of it can still be heard. Around bolts that
	people call the storm stays dark, see Flashes.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Bolt = require("@Client/Effects/Lightning/Bolt")
local Clouds = require("@Client/Effects/Lightning/Clouds")
local EffectRunner = require("@Client/EffectRunner")
local Fall = require("@Client/Effects/Lightning/Fall")
local Flashes = require("@Client/Effects/Lightning/Flashes")
local Glow = require("@Client/Effects/Lightning/Glow")
local Light = require("@Client/Effects/Lightning/Light")
local New = require("@Client/Core/New")
local Path = require("@Client/Effects/Lightning/Path")
local Pool = require("@Client/Effects/Lightning/Pool")
local Scope = require("@Client/Core/Scope")
local Sky = require("@Client/Effects/Lightning/Sky")
local Target = require("@Client/Effects/Lightning/Target")
local Thunder = require("@Client/Effects/Lightning/Thunder")
local Tiers = require("@Client/Effects/Lightning/Tiers")
local Timeline = require("@Shared/LightningTimeline")

--- Seconds before a flash in which everything for it is made.
local AHEAD = 0.35
--- Seconds before a stroke in which it asks whether it may still flash.
local ASKS = 0.05
--- Studs that the clouds are above the camera at least, however high that is, and above what is struck.
local ABOVE = 110
--- Beams that are made in one frame while the storm comes up.
local AT_ONCE = 6
--- How much brighter clouds are lit from within when the sun is up, or they would hardly show in a sky that is bright.
local BY_DAY = 1.35
--- How bright a crawler is compared to a bolt.
local CRAWLER = 0.75
--- What is left of that at the ends of its arms.
local CRAWL_END = 0.2
--- Studs at which rain hides some of a bolt, and all but this much is hidden at its foot.
local RAIN, SEEN = 1300, 0.3
--- Seconds in which a flash fades when it is stopped, or when somebody asks for less motion.
local STOP = 0.3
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

	--- Where a flash is for this player, how high its clouds are for everybody, where the player looks from, and how far
	--- away it is.
	local function locate(flash: Timeline.Flash): (Vector3, number, Vector3, number)
		local eye = Sky.getEye(base.Position)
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
		Thunder.play(scope, away, seconds, if isBolt then place else nil, Sky.isIndoors)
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
			source = Fall.source(flash.Seed, target.Position, top)
			base.Position = (source + target.Position) / 2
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
				IsIndoors = Sky.isIndoors(),
				Lifts = not EffectRunner.Has("Fullbright"),
				Pool = pool,
			})
		end
		if target then
			Fall.draw(pool, {
				Seed = flash.Seed,
				Source = source,
				High = own,
				Foot = target.Position,
				HasGround = target.Normal ~= nil,
				Tier = tier,
				Leader = leader,
				Eye = eye,
				Away = away,
				Rain = math.clamp(away / RAIN, 0, 1) * (1 - SEEN),
			})
		elseif isCrawler then
			Bolt(pool, {
				Channels = Path.crawler(flash.Seed, source),
				Tier = tier,
				Seed = flash.Seed,
				Leader = leader,
				Back = Glow.BACK,
				Eye = eye,
				Away = away,
				Along = function(part)
					return CRAWLER * (1 - (1 - CRAWL_END) * part) * (1 - Timeline.smooth(0.85, 1.02, part))
				end,
				Thick = 0.7,
			})
		end

		local glow = Glow.new(pool, flash, calm, isCrawler)
		return function(t, dim)
			glow(t, dim)
			if light then
				light.Update(Timeline.area(flash, t) * dim, Timeline.channel(flash, t))
			end
		end
	end

	--- Shows one flash until it is over. Strokes that are still to come are taken out of it when something else flashes
	--- then, or has flashed too often right before.
	local function show(flash: Timeline.Flash, calm: boolean)
		local own = remains:Child()
		local update = prepare(own, flash, calm)
		local strokes, begin = flash.Strokes, params.At + flash.At
		local thread = coroutine.running()
		--- Strokes that were allowed. The others are asked for right before they come, when all others are known.
		local seen = 0
		local dim, frames, spent = 1, 0, 0
		own:Connect(RunService.PreRender, function(delta: number)
			local t = clock() - flash.At
			frames, spent = frames + 1, spent + delta
			if hasEnded or (not calm and Flashes.IsCalm()) then
				dim -= delta / STOP
			end
			if not calm then
				while strokes[seen + 1] and strokes[seen + 1].At <= t + ASKS do
					if Flashes.Claim(begin + strokes[seen + 1].At) then
						seen += 1
					else
						table.remove(strokes, seen + 1)
					end
				end
				for index = #strokes, seen + 1, -1 do
					if Flashes.IsTaken(begin + strokes[index].At) then
						table.remove(strokes, index)
					end
				end
			end
			local length = if calm
				then Timeline.CALM
				elseif #strokes == 0 then 0
				else strokes[#strokes].At + Timeline.GLOW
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
			local wasCalm = Flashes.IsCalm()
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
			local calm = Flashes.IsCalm() or wasCalm
			if calm and not Timeline.isCalm(seed, flash) then
				continue
			elseif not calm and Flashes.IsTaken(params.At + first) then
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
