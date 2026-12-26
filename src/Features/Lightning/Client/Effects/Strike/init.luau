--!strict
--[[
	Bolts that somebody calls, with ;smite or a lightning staff. The server says where and when, see
	Server/Strikes, and every device draws the same at the same moment.

		Volleys     { StrikeTimeline.Volley }, those that aren't over when this starts. Later ones are sent one by one,
		            also more bolts for one that was sent
		Tier        string?, for tests: "low", "medium" or "high"

	They look like those of a storm that strike close by, and are drawn by the same modules in
	Features/Weather/Client/Effects/Lightning. Since there may be no storm, a dark cloud gathers first where a bolt
	begins. One that is meant for somebody follows them on its way down, and goes through roofs. Only the closest bolt
	of a volley is drawn in full, with light and thunder. The others have fewer bends, and on phones some only leave
	their mark.

	Of several volleys only two are there at a time: the older one fades when the next begins.

	With reduced motion, and while another show flashes, bolts fade in and out slowly, without any light around them.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Clouds = require("@Client/Effects/Lightning/Clouds")
local EffectRunner = require("@Client/EffectRunner")
local Fall = require("@Client/Effects/Lightning/Fall")
local Flashes = require("@Client/Effects/Lightning/Flashes")
local Glow = require("@Client/Effects/Lightning/Glow")
local Impact = require("@Client/Effects/Lightning/Impact")
local Light = require("@Client/Effects/Lightning/Light")
local LightningTimeline = require("@Shared/LightningTimeline")
local Look = require("@Client/Effects/Lightning/Look")
local New = require("@Client/Core/New")
local Pool = require("@Client/Effects/Lightning/Pool")
local Scope = require("@Client/Core/Scope")
local Scorch = require("@Client/Effects/Lightning/Scorch")
local Sky = require("@Client/Effects/Lightning/Sky")
local Staff = require("@self/Staff")
local Thunder = require("@Client/Effects/Lightning/Thunder")
local Tiers = require("@Client/Effects/Lightning/Tiers")
local Timeline = require("@Features/Lightning/Shared/StrikeTimeline")

--- What the beams of one bolt are on. It is used again for others.
type Stage = { Base: Part, Pool: Pool.Pool }

--- A bolt that is drawn.
type Drawn = {
	Stage: Stage,
	Glow: (t: number, dim: number) -> (),
	Light: Light.Light?,
	--- Sparks and steam, and the part they come from.
	Impact: Impact.Impact?,
	Struck: Part?,
	--- Whom it follows, and where they, the stage and the foot were when it was drawn.
	Root: BasePart?,
	RootFrom: Vector3,
	BaseFrom: Vector3,
	Foot: Vector3,
	Moved: Vector3,
	Seed: number,
}

--- A volley on its way.
type Shown = {
	At: number,
	Bolts: { Timeline.Bolt },
	Drawn: { Drawn },
	Scope: Scope.Scope,
	Strokes: { LightningTimeline.Stroke },
	IsCalm: boolean,
	--- Whether it is drawn already, has struck, and makes way for the next one.
	HasBegun: boolean,
	HasStruck: boolean,
	IsFading: boolean,
	Dim: number,
}

--- Seconds before its leader in which a volley is drawn.
local AHEAD = 0.12
--- Seconds after its first stroke from which on a volley isn't drawn any more that the device heard of too late.
local LATE = 0.12
--- Seconds after another show in which its last flash can still count.
local AFTER_SHOW = 1
--- Studs that the clouds are above the camera at least.
local ABOVE = 110
--- Studs from which nobody would see it.
local SEEN = 2000
--- How far a bolt that isn't the closest is simplified, how many of those are drawn, and how many beams each can have.
local OTHERS: { [string]: { Count: number, Step: number, Glow: number, Beams: number } } = {
	low = { Count = 4, Step = 6, Glow = 14, Beams = 10 },
	medium = { Count = 7, Step = 4, Glow = 9, Beams = 16 },
	high = { Count = 7, Step = 2, Glow = 6, Beams = 30 },
}
--- Bolts of a volley that get a cloud, the closest first.
local CLOUDED = 3
--- Beams that are made in one frame for later.
local AT_ONCE = 6
--- Studs below somebody's middle in which a bolt goes on to the ground.
local BELOW = 8
--- Seconds in which a volley fades when it is stopped, or makes way.
local STOP = 0.3
--- How much brighter clouds are lit from within when the sun is up, or they would hardly show.
local BY_DAY = 1.35
--- Ground that is steeper than that gets no mark.
local LEVEL = 0.85
--- Studs above and below a place in which there has to be ground for a mark.
local FIRM = 0.5
--- Seconds until a cloud has gone by itself.
local CLOUD_SECONDS = 3

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local scope = Scope.new()
	--- Goes on for a moment after the end.
	local remains = Scope.new()
	local free: { Stage } = {}
	local shown: { [number]: Shown } = {}
	--- Every bolt that isn't over, by its seed. One can be sent twice to somebody who joins just now.
	local known: { [number]: boolean } = {}
	local hasEnded = false
	local running: RBXScriptConnection? = nil

	local function getTier(): Tiers.Tier
		return Tiers.All[params.Tier] or Tiers.pick()
	end

	--- A part that nobody can see or touch, for beams and particles.
	local function newPart(owner: Scope.Scope, name: string, parent: Instance): Part
		return New(owner, "Part", {
			Name = name,
			Anchored = true,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
			Transparency = 1,
			Size = Vector3.one,
			Parent = parent,
		})
	end
	local function newBase(): Part
		return newPart(remains, "KeystoneStrike", Workspace)
	end
	local function takeStage(): Stage
		local stage = table.remove(free)
		-- Something may have emptied the map.
		if stage and stage.Base:IsDescendantOf(Workspace) then
			return stage
		end
		local base = newBase()
		return { Base = base, Pool = Pool(remains, base) }
	end
	--- What marks and clouds are in.
	local others = newBase()
	local mark = Scorch(remains, others)

	--- Whom a bolt is meant for, if they are here and this device can see them.
	local function findRoot(bolt: Timeline.Bolt): BasePart?
		local character = bolt.Who and bolt.Who.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") and root:IsDescendantOf(Workspace) then root else nil
	end
	--- For rays that pass through somebody.
	local function newRays(without: Instance?): RaycastParams
		local rays = RaycastParams.new()
		rays.RespectCanCollide = true
		rays.FilterType = Enum.RaycastFilterType.Exclude
		rays.FilterDescendantsInstances = { without :: any }
		return rays
	end
	--- Where a bolt ends now, and which way the ground faces there if it is on the ground.
	local function locate(bolt: Timeline.Bolt, root: BasePart?): (Vector3, Vector3?)
		if not root then
			return bolt.Position, bolt.Normal
		end
		local hit = Workspace:Raycast(root.Position, Vector3.yAxis * -BELOW, newRays(root.Parent))
		return if hit then hit.Position else root.Position, if hit then hit.Normal else nil
	end
	--- Whether something at a place stays there, unlike a car, from which a mark would be left hanging in the air.
	local function isFirm(place: Vector3, normal: Vector3): boolean
		local hit = Workspace:Raycast(place + normal * FIRM, normal * -2 * FIRM, newRays(nil))
		return hit ~= nil and (hit.Instance:IsA("Terrain") or (hit.Instance :: BasePart).Anchored)
	end
	--- What is drawn for a bolt that isn't the closest.
	local function getSimple(tier: Tiers.Tier): Tiers.Tier
		local simpler = OTHERS[tier.Name]
		local simple: Tiers.Tier = table.clone(tier)
		simple.Beams, simple.Step, simple.Glow = simpler.Beams, simpler.Step, simpler.Glow
		simple.Branches, simple.Halo, simple.Lumps = 0, 0, 0
		simple.Sparks, simple.Steam = math.ceil(tier.Sparks / 2), 1
		return simple
	end
	--- How far away whoever looks from a place is from a bolt.
	local function getAway(bolt: Timeline.Bolt, eye: Vector3): number
		local root = findRoot(bolt)
		local away = ((if root then root.Position else bolt.Position) - eye).Magnitude
		-- Cheats can put their own character nowhere, which can't be sorted.
		return if away < math.huge then away else math.huge
	end

	--- Lets a dark cloud gather where a bolt will begin.
	local function gather(bolt: Timeline.Bolt, tier: Tiers.Tier)
		local foot = locate(bolt, findRoot(bolt))
		local own = remains:Child()
		own:Delay(CLOUD_SECONDS, function()
			own:Destroy()
		end)
		local place = newPart(own, "Cloud", others)
		place.Size = Look.CLOUD_SIZE
		place.Position = Fall.source(bolt.Seed, foot, foot.Y + Timeline.HEIGHT)
		local cloud: ParticleEmitter =
			New(own, "ParticleEmitter", { Rate = 0, Parent = place }, nil, Look.CLOUD)
		cloud:Emit(2 * tier.Lumps)
	end

	--- Makes everything for one bolt. The closest one gets all there is.
	local function draw(
		volley: Shown,
		bolt: Timeline.Bolt,
		eye: Vector3,
		tier: Tiers.Tier,
		isClosest: boolean
	)
		local stage = takeStage()
		local base, pool = stage.Base, stage.Pool
		local root = findRoot(bolt)
		local foot, normal = locate(bolt, root)
		local flash = Timeline.flash(volley.At, bolt.Seed)
		flash.Strokes = volley.Strokes
		local top = foot.Y + Timeline.HEIGHT
		local high = math.max(top, eye.Y + ABOVE)
		local source = Fall.source(bolt.Seed, foot, top)
		local away = (foot - eye).Magnitude
		pool:Clear()
		base.Position = (source + foot) / 2

		local light: Light.Light? = nil
		local impact: Impact.Impact? = nil
		if isClosest then
			Clouds(pool, {
				Place = Vector3.new(source.X, high + 0.06 * Timeline.HEIGHT, source.Z),
				Eye = eye,
				Seed = bolt.Seed,
				Count = math.ceil(tier.Lumps / 2),
				Spread = 0.6 * Timeline.HEIGHT,
				Light = 0.9 * if Lighting:GetSunDirection().Y > 0 then BY_DAY else 1,
				Limit = tier.Beams,
			})
			if not volley.IsCalm then
				light = Light(volley.Scope, remains, base, {
					Tier = tier,
					From = foot + Vector3.yAxis * 40,
					Eye = eye,
					-- On somebody in the air sparks fly from them.
					Hit = {
						Position = foot,
						Normal = normal or if bolt.Who then Vector3.yAxis else nil,
						Instance = nil,
					},
					Away = away,
					IsIndoors = Sky.isIndoors(),
					Lifts = not EffectRunner.Has("Fullbright"),
					Pool = pool,
				})
			end
		elseif not volley.IsCalm and (normal or bolt.Who) then
			impact = Impact(remains, base, foot, normal or Vector3.yAxis, tier)
		end
		Fall.draw(pool, {
			Seed = bolt.Seed,
			Source = source,
			High = high,
			Foot = foot,
			HasGround = normal ~= nil or bolt.Who ~= nil,
			Tier = tier,
			Leader = Timeline.LEADER,
			Eye = eye,
			Away = away,
			Rain = 0,
		})
		table.insert(volley.Drawn, {
			Stage = stage,
			Glow = Glow.new(pool, flash, volley.IsCalm, false),
			Light = light,
			Impact = impact,
			Struck = if light then light.Struck elseif impact then impact.Place else nil,
			Root = root,
			RootFrom = if root then root.Position else foot,
			BaseFrom = base.Position,
			Foot = foot,
			Moved = Vector3.zero,
			Seed = bolt.Seed,
		})
	end

	--- What a volley leaves where it struck.
	local function strike(volley: Shown)
		for _, bolt in volley.Bolts do
			local root = findRoot(bolt)
			for _, drawn in volley.Drawn do
				if drawn.Seed == bolt.Seed then
					root = drawn.Root
					if drawn.Impact then
						drawn.Impact.Emit()
					end
				end
			end
			-- They may have jumped or left the ground since it was drawn.
			local place, normal = locate(bolt, root)
			if normal and normal.Y > LEVEL and isFirm(place, normal) then
				mark(place, normal, bolt.Seed)
			end
		end
	end

	--- Takes a volley away and keeps its stages for others.
	local function clear(id: number)
		local volley = shown[id]
		shown[id] = nil
		volley.Scope:Destroy()
		for _, bolt in volley.Bolts do
			known[bolt.Seed] = nil
		end
		for _, drawn in volley.Drawn do
			drawn.Stage.Pool:Clear()
			table.insert(free, drawn.Stage)
		end
	end

	--- Shows every volley at this moment.
	local function step(delta: number)
		local now = Workspace:GetServerTimeNow()
		local isLeft = false
		for id, volley in shown do
			isLeft = true
			local t = now - volley.At + Timeline.LEADER
			if not volley.HasBegun or t <= 0 then
				continue
			end
			if hasEnded or volley.IsFading or (not volley.IsCalm and Flashes.IsCalm()) then
				volley.Dim -= delta / STOP
			end
			local last = volley.Strokes[#volley.Strokes].At
			if
				t >= (if volley.IsCalm then LightningTimeline.CALM else last + LightningTimeline.GLOW)
				or volley.Dim <= 0
			then
				clear(id)
				continue
			end
			for _, drawn in volley.Drawn do
				local root = drawn.Root
				if root and not volley.HasStruck and root:IsDescendantOf(Workspace) then
					drawn.Moved = root.Position - drawn.RootFrom
					drawn.Stage.Base.Position = drawn.BaseFrom + drawn.Moved
					if drawn.Struck then
						drawn.Struck.Position = drawn.Foot + drawn.Moved
					end
				end
				drawn.Glow(t, volley.Dim)
				if drawn.Light then
					local flash = Timeline.flash(volley.At, drawn.Seed)
					flash.Strokes = volley.Strokes
					drawn.Light.Update(
						LightningTimeline.area(flash, t) * volley.Dim,
						LightningTimeline.channel(flash, t)
					)
				end
			end
			if not volley.HasStruck and t >= Timeline.LEADER then
				volley.HasStruck = true
				strike(volley)
			end
		end
		if not isLeft and running then
			running:Disconnect()
			running = nil
		end
	end

	--- Draws a volley right before it falls.
	local function begin(id: number, volley: Shown)
		if not Workspace.CurrentCamera then
			clear(id)
			return
		end
		local now = Workspace:GetServerTimeNow()
		local isLate = now > volley.At + LATE
		volley.IsCalm = Flashes.IsCalm(AFTER_SHOW) or isLate or not Flashes.Claim(volley.At)
		local strokes = Timeline.flash(volley.At, 0).Strokes
		if volley.IsCalm or not Flashes.Claim(volley.At + Timeline.GAP) then
			strokes[2] = nil
		end
		volley.Strokes = strokes
		volley.HasBegun = true

		local eye = Sky.getEye(volley.Bolts[1].Position)
		local bolts = table.clone(volley.Bolts)
		local aways: { [Timeline.Bolt]: number } = {}
		for _, bolt in bolts do
			aways[bolt] = getAway(bolt, eye)
		end
		table.sort(bolts, function(a, b)
			return aways[a] < aways[b]
		end)
		local closest = bolts[1]
		local place, normal = locate(closest, findRoot(closest))
		Thunder.play(
			scope,
			aways[closest],
			volley.At - now,
			if normal or closest.Who then place else nil,
			Sky.isIndoors
		)
		if isLate then
			volley.HasStruck = true
			strike(volley)
			clear(id)
			return
		end
		for other, older in shown do
			if other ~= id and older.HasBegun and older.At < volley.At then
				older.IsFading = true
			end
		end

		local tier = getTier()
		local simple = getSimple(tier)
		for index = 1, math.min(#bolts, 1 + OTHERS[tier.Name].Count) do
			if aways[bolts[index]] > SEEN or shown[id] ~= volley then
				break
			end
			draw(volley, bolts[index], eye, if index == 1 then tier else simple, index == 1)
			if Workspace:GetServerTimeNow() < volley.At - Timeline.LEADER then
				-- Not all in one frame.
				task.wait()
			end
		end
	end

	--- Takes in a volley, or more bolts for one that is known.
	local function add(message: Timeline.Volley)
		local now = Workspace:GetServerTimeNow()
		local volley = shown[message.Id]
		local isNew = volley == nil
		local own: Shown = volley
			or {
				At = message.At,
				Bolts = {},
				Drawn = {},
				Scope = remains:Child(),
				Strokes = {},
				IsCalm = false,
				HasBegun = false,
				HasStruck = false,
				IsFading = false,
				Dim = 1,
			}
		local isCalm = Flashes.IsCalm(AFTER_SHOW)
		local earlier = #own.Bolts
		for _, bolt in message.Bolts do
			if known[bolt.Seed] then
				continue
			end
			known[bolt.Seed] = true
			table.insert(own.Bolts, bolt)
			if #own.Bolts <= CLOUDED and now < message.At then
				gather(bolt, getTier())
			end
			if bolt.Holder and bolt.Ready then
				Staff(scope, bolt.Holder, message.At - now, bolt.Ready - now, isCalm)
			end
		end
		if own.HasBegun and not own.HasStruck then
			-- It is on its way down already.
			local tier, eye = getTier(), Sky.getEye(own.Bolts[1].Position)
			for index = earlier + 1, #own.Bolts do
				local bolt = own.Bolts[index]
				if #own.Drawn <= OTHERS[tier.Name].Count and getAway(bolt, eye) <= SEEN then
					draw(own, bolt, eye, getSimple(tier), false)
				end
			end
		end
		if not isNew or #own.Bolts == 0 then
			return
		end
		shown[message.Id] = own
		Flashes.Reserve(message.At, message.At + Timeline.GAP)
		if not running then
			running = RunService.PreRender:Connect(step)
		end
		scope:Delay(math.max(message.At - Timeline.LEADER - AHEAD - now, 0), function()
			begin(message.Id, own)
		end)
	end

	scope:Add(Thunder.preload())
	scope:Add(task.spawn(function()
		-- One bolt is ready from the start.
		local base = newBase()
		local stage: Stage = { Base = base, Pool = Pool(remains, base) }
		while stage.Pool:Grow(AT_ONCE, getTier().Beams) do
			task.wait()
		end
		table.insert(free, stage)
	end))
	for _, volley in table.clone(params.Volleys) do
		add(volley)
	end

	return function()
		hasEnded = true
		scope:Destroy()
		remains:Delay(STOP + 0.2, function()
			if running then
				running:Disconnect()
			end
			remains:Destroy()
		end)
	end,
		add
end
