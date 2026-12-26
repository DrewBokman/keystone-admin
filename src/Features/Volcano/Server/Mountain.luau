--!strict
--[[
	What a volcano does to people: it finds a place for it, holds up whoever is on it, and hurts them where lava is.

	MOVES PLAYERS. The slope that people stand on is only there on their own devices, where characters are simulated, so
	that nothing else on the server ever touches it, and it is the same one that they see. An anti-cheat has to know two
	things. Whoever is on the mountain seems to stand in the air, and is carried up by it with up to CARRY studs per second:
	Keystone's own allows that while they are there, and the speed only while the mountain moves. And whoever ends up inside of it is put on top with Characters.Teleport.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local AntiCheatTypes = require("@Features/AntiCheat/Server/AntiCheat/Types")
local Allowances = require("@Features/AntiCheat/Server/AntiCheat/Movement/Allowances")
local Floors = require("@Features/AntiCheat/Server/AntiCheat/Movement/Floors")
local Blast = require("@Server/Services/Blast")
local Characters = require("@Server/Characters")
local Copies = require("@Server/Services/Copies")
local Ground = require("@Server/Services/Ground")
local Harm = require("@Server/Services/Harm")
local Lift = require("@Server/Services/Lift")
local Readings = require("@Server/Services/Readings")
local Shape = require("@Features/Volcano/Shared/VolcanoShape")
local Timeline = require("@Features/Volcano/Shared/VolcanoTimeline")

--- A bomb and where it lands in the world. While it is on the mountain that is where the grown one is.
export type Landing = { At: number, Seconds: number, Place: Vector3, Size: number, Seed: number }
export type Options = {
	Position: Vector3,
	Kind: Timeline.Kind,
	Seed: number,
	Deadly: boolean,
	Owner: Player,
	--- Level of whoever started it. They may have left or been demoted since.
	Level: number,
}
export type Mountain = {
	--- In the order in which they land.
	Bombs: { Landing },
	--- Does everything that is due so many seconds after the beginning. Call it every TICK seconds. Left is 1, and falls to 0
	--- while it is stopped.
	Step: (self: Mountain, t: number, left: number) -> (),
}

local Mountain = {
	--- Seconds between two steps.
	TICK = 0.25,
}

--- Its foot is on ground that is as level as this, in parts of its height, and at most so many of the places that are
--- looked at may have a roof or no ground.
local UNEVEN, ROOFS, HOLES = 0.09, 0.45, 0.12
--- Studs over the ground from which on something counts as a roof.
local ROOF = 5
--- Rings around the middle that are looked at, in radii of the foot, and places on each.
local RINGS, SIDES = { 0.3, 0.6, 0.95 }, 9
--- Nobody should spawn so close to the middle, in radii of the foot. Further out it is only the last choice.
local SPAWNS = 0.4
--- How many loose parts there may be where it grows. It could push them.
local LOOSE = 3
--- Parts that are looked at for that.
local MOST_PARTS = 600

--- The shape that harm goes by: about the finest that devices draw.
local DETAIL = { Sectors = 25, Rings = 6 }
--- For the anti-cheat: studs per second that somebody on it can be carried with, how far over it a jump gets, and for how
--- many seconds each time.
local CARRY, OVER, ALLOWED = 40, 25, 2
--- Studs that somebody's feet are below the slope before they are put on top of it, how often in a row that is seen
--- first, and how often it is tried. A device that doesn't have the mountain would let them fall every time.
local INSIDE, SEEN, TRIES = 3, 3, 4
--- Steps in a row on top of it after which those tries are forgotten.
local HELD = 12
--- Seconds around the moment at which it begins to grow in which whoever stands where the crater will be is put aside, how
--- far they may be from the middle for that, and how far they are put, in radii of the crater.
local ASIDE, TOO_CLOSE, PUT = NumberRange.new(-1, 4), 1.2, 1.6
--- Part of someone's health that lava takes, how often per second, and how hot it has to be.
local BURNS, EVERY, HOT = 0.2, 0.5, 0.16
--- Studs over lava at which feet touch it.
local TOUCH = 3
--- What a bomb takes from someone right next to it, and studs that it reaches: this, and more for each stud of its size.
local HITS, REACH, REACH_SIZE = 0.4, 5, 3
--- The strongest push of a bomb, where a nuke has 1.
local PUSH = 0.45
--- Studs per second to the side and up with which a clone is thrown off it.
local SHED_OUT, SHED_UP = 60, 45

local function level(vector: Vector3): Vector3
	return vector * Vector3.new(1, 0, 1)
end

--- How good a place is, the lower the better, and the height of its ground. Nil if it can't be there.
local function judge(kind: Timeline.Kind, place: Vector3): (number?, number?)
	local middle = Ground.Find(place)
	if not middle then
		return nil, nil
	end
	local heights: { number } = { middle.Y }
	local holes, all = 0, 1
	for _, ring in RINGS do
		for side = 1, SIDES do
			all += 1
			local angle = (side + ring) / SIDES * 2 * math.pi
			local ground =
				Ground.Find(place + Vector3.new(math.cos(angle), 0, math.sin(angle)) * ring * kind.Radius)
			if ground then
				table.insert(heights, ground.Y)
			else
				holes += 1
			end
		end
	end
	if holes > HOLES * all then
		return nil, nil
	end
	-- Most of it is ground, and roofs are above that.
	table.sort(heights)
	local ground = heights[math.max(1, math.floor(#heights * 0.3))]
	local roofs, slope = 0, 0
	for _, height in heights do
		if height > ground + math.max(ROOF, UNEVEN * kind.Height) then
			roofs += 1
		else
			slope = math.max(slope, math.abs(height - ground))
		end
	end
	if roofs > ROOFS * all or heights[1] < ground - UNEVEN * kind.Height * 2 then
		return nil, nil
	end

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = Readings.SolidParams().FilterDescendantsInstances
	params.MaxParts = MOST_PARTS
	local loose, spawns = 0, 0
	for _, part in Workspace:GetPartBoundsInRadius(Vector3.new(place.X, ground, place.Z), kind.Radius, params) do
		if part:IsA("SpawnLocation") then
			-- Whoever spawns there is put on the slope, but not into the crater.
			if (level(part.Position - place)).Magnitude < SPAWNS * kind.Radius then
				return nil, nil
			end
			spawns = 1
		elseif not part.Anchored and part.CanCollide then
			loose += 1
		end
	end
	if loose > LOOSE then
		return nil, nil
	end
	return spawns + roofs / all + 0.5 * holes / all + slope / kind.Height, ground
end

--- Finds a place for one near somebody that is as good as it gets, with the way they look first. They are outside of its foot
--- if that is possible.
function Mountain.Find(kind: Timeline.Kind, near: Vector3, look: Vector3): Vector3?
	local best, found = math.huge, nil :: Vector3?
	local ahead = math.atan2(look.Z, look.X)
	for index, distance in { 1.35, 1.9, 0.8, 0 } do
		for step = 0, if distance == 0 then 0 else 7 do
			-- To both sides in turn.
			local turn = math.ceil(step / 2) * (if step % 2 == 0 then 1 else -1) * math.pi / 4
			local angle = ahead + turn
			local place = near + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance * kind.Radius
			local score, ground = judge(kind, place)
			if score and ground then
				score += 0.02 * math.abs(turn) + 0.12 * (index - 1)
				if score < best then
					best, found = score, Vector3.new(place.X, ground, place.Z)
				end
			end
		end
	end
	return found
end

function Mountain.new(options: Options): Mountain
	local kind, origin = options.Kind, options.Position
	local shape = Shape.new(kind, options.Seed, DETAIL)
	local streams = Timeline.streams(kind, options.Seed)
	local bombs: { Landing } = {}
	for _, bomb in Timeline.bombs(kind, options.Seed) do
		local out = bomb.Offset.Magnitude
		local place: Vector3? = nil
		local onSlope = shape.At(math.atan2(bomb.Offset.Z, bomb.Offset.X), out)
		local ground = Ground.Find(origin + bomb.Offset)
		if onSlope.Y > 0.5 then
			place = origin + onSlope
			-- A house that sticks out of the mountain.
			if ground and ground.Y > (place :: Vector3).Y then
				place = ground
			end
		else
			place = ground
		end
		if place then
			table.insert(
				bombs,
				{ At = bomb.At, Seconds = bomb.Seconds, Place = place, Size = bomb.Size, Seed = bomb.Seed }
			)
		end
	end

	-- Seen from the ground, everybody on it is as high as the slope.
	local rise = 1.2 * kind.Height + OVER
	local carries: AntiCheatTypes.Limits = { FreeAir = true, Rise = rise, Speed = CARRY }
	local stands: AntiCheatTypes.Limits = { FreeAir = true, Rise = rise }
	local _, sink = Timeline.times(kind)

	local nextBomb = 1
	local burnt: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
	local inside: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
	local tries: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

	local held: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

	local function mayHurt(player: Player, parts: Characters.Parts): boolean
		return options.Deadly
			and Harm.MayDefeat(options.Owner, options.Level, player)
			and not Harm.IsProtected(player, parts)
	end
	local function hurt(player: Player, parts: Characters.Parts, share: number)
		Harm.Hurt(player, parts.Humanoid, parts.Humanoid.MaxHealth * share)
	end

	--- How hot the lava is at a place on the mountain, 0 where there is none.
	local function lavaAt(angle: number, out: number, t: number): number
		if out < kind.Crater * Shape.LAKE_WIDE then
			return Timeline.lake(kind, t)
		end
		local hottest = 0
		for _, stream in streams do
			if out > kind.Crater * 0.85 and out < Timeline.front(kind, stream, t) then
				local at, wide = Timeline.course(kind, stream, out)
				local aside = math.abs((angle - at + math.pi) % (2 * math.pi) - math.pi) * out
				if aside < 0.5 * wide then
					hottest = math.max(hottest, Timeline.heat(kind, stream, out, t))
				end
			end
		end
		return hottest
	end

	local function look(player: Player, parts: Characters.Parts, t: number, sunk: number)
		local offset = parts.Root.Position - origin
		local out = level(offset).Magnitude
		if out ~= out or out > 1.2 * kind.Radius then
			inside[player] = nil
			return
		end
		local angle = math.atan2(offset.Z, offset.X)
		local surface = shape.At(angle, out).Y + sunk
		local standing = Floors.GetStanding(parts.Character, parts.Humanoid, parts.Root)
		local feet = offset.Y - standing
		-- Where the slope is still or again in the ground there is nothing.
		if surface < 0 then
			surface = 0
		end
		if feet > surface + OVER then
			return
		end
		local isFree = Lift.IsFree(player) and not parts.Root.Anchored
		local since = t - Timeline.GROW
		if out < TOO_CLOSE * kind.Crater and since > ASIDE.Min and since < ASIDE.Max and isFree then
			local way = level(offset)
			way = if way.Magnitude > 0.5 then way.Unit else Vector3.xAxis
			local side = way * PUT * kind.Crater
			local ground = Ground.Find(origin + side)
			local height = math.max(
				if ground then ground.Y else origin.Y,
				origin.Y + shape.At(angle, PUT * kind.Crater).Y + sunk
			)
			Characters.Teleport(
				player,
				CFrame.new(origin.X + side.X, height + standing + 1.5, origin.Z + side.Z)
					* parts.Character:GetPivot().Rotation
			)
			return
		end
		if surface > 0 then
			local isMoving = t < Timeline.GROWN or t > sink
			Allowances.Allow(player, "Volcano", if isMoving then carries else stands, "on a volcano", ALLOWED)
		end
		if feet < surface - INSIDE and feet > -INSIDE and isFree then
			inside[player], held[player] = (inside[player] or 0) + 1, 0
			if inside[player] >= SEEN and (tries[player] or 0) < TRIES then
				inside[player] = nil
				tries[player] = (tries[player] or 0) + 1
				local top = Vector3.new(
					parts.Root.Position.X,
					origin.Y + surface + standing + 1.5,
					parts.Root.Position.Z
				)
				Characters.Teleport(player, CFrame.new(top) * parts.Character:GetPivot().Rotation)
			end
			return
		end
		inside[player], held[player] = nil, (held[player] or 0) + 1
		if held[player] > HELD then
			tries[player] = nil
		end
		if
			feet < surface + TOUCH
			and t - (burnt[player] or -math.huge) >= EVERY
			and lavaAt(angle, out, t) > HOT
		then
			burnt[player] = t
			if mayHurt(player, parts) then
				hurt(player, parts, BURNS)
			end
		end
	end

	local function land(bomb: Landing, player: Player, parts: Characters.Parts)
		local reach = REACH + REACH_SIZE * bomb.Size
		local distance = (parts.Root.Position - bomb.Place).Magnitude
		if distance >= reach then
			return
		end
		local strength = 1 - distance / reach
		if mayHurt(player, parts) then
			hurt(player, parts, HITS * strength)
			if parts.Humanoid.Health <= 0 then
				return
			end
		end
		local out, up = Blast.At(parts.Root.Position - bomb.Place, PUSH * strength)
		if out then
			Blast.Push(player, parts, out, up)
		end
	end

	--- The same for a clone, unless whoever made it has a higher role: then it is only pushed.
	local function landOnCopy(bomb: Landing, copy: Copies.Copy)
		local reach = REACH + REACH_SIZE * bomb.Size
		local offset = Copies.PlaceOf(copy) - bomb.Place
		if offset.Magnitude >= reach then
			return
		end
		local strength = 1 - offset.Magnitude / reach
		local isHurt = options.Deadly and options.Level >= copy.Level
		local out, up = Blast.At(offset, PUSH * strength)
		Copies.Hurt(
			copy,
			if isHurt then Copies.MaxHealthOf(copy) * HITS * strength else 0,
			if out then out + Vector3.new(0, up, 0) else nil
		)
	end

	--- Throws a clone off the mountain that comes up under it, as often as it takes: on the server there is nothing for it to
	--- stand on.
	local function shed(copy: Copies.Copy, sunk: number)
		if not Copies.Stands(copy) then
			return
		end
		local offset = Copies.PlaceOf(copy) - origin
		local out = level(offset).Magnitude
		if
			out > kind.Radius
			or offset.Y - copy.Foot > shape.At(math.atan2(offset.Z, offset.X), out).Y + sunk
		then
			return
		end
		local way = if out > 0.5 then level(offset).Unit else Vector3.xAxis
		Copies.Push(copy, way * SHED_OUT + Vector3.yAxis * SHED_UP)
	end

	return {
		Bombs = bombs,
		Step = function(_, t, left)
			local people: { [Player]: Characters.Parts } = {}
			for _, player in Players:GetPlayers() do
				local parts = Characters.Get(player)
				if parts then
					people[player] = parts
				end
			end
			while bombs[nextBomb] and bombs[nextBomb].At <= t do
				-- What was still in the air when somebody stopped it doesn't land.
				if left == 1 then
					for player, parts in people do
						land(bombs[nextBomb], player, parts)
					end
					for _, copy in Copies.GetAll() do
						landOnCopy(bombs[nextBomb], copy)
					end
				end
				nextBomb += 1
			end
			if t < Timeline.GROW + ASIDE.Min then
				return
			end
			local risen = Timeline.risen(kind, t) * left
			local sunk = Timeline.sunk(kind, risen)
			for player, parts in people do
				if parts.Humanoid.Health > 0 then
					look(player, parts, if left == 1 then t else math.huge, sunk)
				end
			end
			for _, copy in Copies.GetAll() do
				shed(copy, sunk)
			end
		end,
	}
end

return Mountain
