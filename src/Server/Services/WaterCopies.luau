--!strict
--[[
	What a flood, a tsunami or an avalanche does to clones and bots: the same as to people, only that the server moves them. The
	wave knocks them over and tumbles them, the water carries them around houses, they tread water or float on their back, are
	pulled back in the end, lie in the mud, and get up.

	There can be hundreds of them. So each is only looked at when something can have changed: the later, the longer it takes
	until the wave gets there. Those in the water are moved in turns, a few in every step, so with many of them each is moved
	less often but as smoothly, since constraints do the way in between. Whoever has no place in the water is only pushed, again
	and again, and that goes for most bots when there are many, because only so many of them can have a body at once.

	Everything goes through Services/Copies, so a bot whose own legs have it again simply walks on.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Body = require(Server.Parent.Shared.FloodBody)
local Copies = require(script.Parent.Copies)
local Course = require(Server.Parent.Shared.FloodCourse)
local Readings = require(script.Parent.Readings)
local Timeline = require(Server.Parent.Shared.FloodTimeline)
local Surge = require(Server.Parent.Shared.Surge)
local Tumble = require(Server.Parent.Shared.FloodTumble)

export type Options = {
	Surge: Surge.Surge,
	--- Whether it hurts those whose maker doesn't rank above this level.
	Deadly: boolean,
	Level: number,
}
export type Swarm = {
	--- Does what is due so many seconds after the beginning.
	Step: (t: number) -> (),
	--- Lets go of all of them.
	Drop: () -> (),
}

local WaterCopies = {
	--- The most that can be in the water at once.
	MOST = 500,
	--- How many of those are moved, and how many others are looked at, in one step.
	MOVES = 45,
	LOOKS = 160,
}

local LEVEL = Vector3.new(1, 0, 1)
--- Seconds between two looks at one, at least and at most, and which part of the way until the wave comes is waited.
local SOON, LATE, SHARE = 0.1, 2, 0.4
--- Studs that the middle stays away from walls, over the ground while it is under water, and while it lies.
local ROOM, OVER, LYING = 1.3, 1.5, 0.7
--- How quickly the water takes them along, per second.
local GRIP = 2.6
--- Studs of ground that are looked for below them.
local DEPTH = 300
--- Studs per second at most, and how hard they are pulled and turned, per mass.
local FASTEST, PULL, TORQUE = 75, 2500, 1500
--- How far those lean who tread water, and who float on their back, in radians, and the part of them that does that.
local TREADS, BACK, ON_BACK = 0.35, -1.2, 0.35
--- Seconds that they lie in the mud, and that getting up takes.
local LIES, RISES = 0.9, 0.6
--- Studs per second of snow from which on it is still, and seconds in which they dig themselves out then, at least and at most.
local STILL, DIGS = 3, NumberRange.new(3, 9)
--- Studs per second to the sides and up that somebody is pushed whom shallow water knocks over, and seconds until the next time.
local TRIPS, TRIPS_UP, STEADY = 20, 12, 4
--- The same for the wave, for whoever has no place in the water.
local THROWS, THROWS_UP = 42, 24

--- One that is in the water.
type Drifter = {
	Copy: Copies.Copy,
	Attachment: Attachment,
	Pull: AlignPosition,
	Turn: AlignOrientation,
	Release: (eyes: Vector3?) -> (),
	Place: Vector3,
	Velocity: Vector3,
	Way: Course.Way,
	--- When it was moved last.
	At: number,
	Tumble: Tumble.Tumble?,
	Facing: number,
	Lean: number,
	--- When it came to lie, and when it began to get up.
	LayAt: number?,
	RoseAt: number?,
	SlammedAt: number,
	--- When it is out of the snow that has stopped around it.
	DugAt: number?,
}
--- What is known about one that isn't, or not yet.
type Known = { NextAt: number, LastAt: number, IsMet: boolean, SteadyAt: number, Under: number }

local function cast(from: Vector3, way: Vector3): RaycastResult?
	return Workspace:Raycast(from, way, Readings.SolidParams())
end

function WaterCopies.new(options: Options): Swarm
	local surge = options.Surge
	local frame = surge.Frame
	local along = frame.XVector
	local base = frame.Position.Y
	local drifters: { Drifter } = {}
	local known: { [Copies.Copy]: Known } = setmetatable({}, { __mode = "k" }) :: any
	local turn, start = 0, 0

	--- Whether it is snow that has stopped.
	local function isStill(t: number): boolean
		return surge.IsSnow and surge.Speed(t) < STILL
	end

	local function hurt(copy: Copies.Copy, share: number)
		if options.Deadly and options.Level >= copy.Level and share > 0 then
			Copies.Hurt(copy, share * Copies.MaxHealthOf(copy))
		end
	end

	local function drop(index: number)
		local drifter = drifters[index]
		-- The order doesn't matter, and this doesn't move all of the others.
		drifters[index] = drifters[#drifters]
		drifters[#drifters] = nil
		drifter.Attachment:Destroy()
		drifter.Release(nil)
	end

	--- Whether there is room for one more in the water.
	local function hasPlace(copy: Copies.Copy): boolean
		return #drifters < WaterCopies.MOST and Copies.CanHold(copy)
	end

	--- The water has it from now on, tumbling if there is a hit.
	local function take(copy: Copies.Copy, front: Surge.Front, hit: number, t: number)
		local drifter: Drifter
		local release = Copies.Hold(copy, true, function()
			local index = table.find(drifters, drifter)
			if index then
				drop(index)
			end
		end)
		local parts = Copies.PartsOf(copy)
		if not release or not parts then
			return
		end
		local root = parts.Root
		local mass = root.AssemblyMass
		local attachment = Instance.new("Attachment")
		local pull = Instance.new("AlignPosition")
		pull.Mode = Enum.PositionAlignmentMode.OneAttachment
		pull.Attachment0 = attachment
		pull.ApplyAtCenterOfMass = true
		pull.MaxForce = mass * PULL
		pull.MaxVelocity = FASTEST
		pull.Position = root.Position
		pull.Parent = attachment
		local turner = Instance.new("AlignOrientation")
		turner.Mode = Enum.OrientationAlignmentMode.OneAttachment
		turner.Attachment0 = attachment
		turner.MaxTorque = mass * TORQUE
		turner.CFrame = root.CFrame.Rotation
		turner.Parent = attachment
		attachment.Parent = root
		local chance =
			math.noise(root.Position.X * 0.37 + 0.2, root.Position.Z * 0.41 + 0.3, surge.Seed % 100)
		local made: Drifter = {
			Copy = copy,
			Attachment = attachment,
			Pull = pull,
			Turn = turner,
			Release = release,
			Place = root.Position,
			Velocity = along * math.min(Body.SWEPT, surge.Speed(t)) * hit,
			Way = Course.new(),
			At = t,
			Facing = 6 * chance,
			Lean = if chance > 0.5 - ON_BACK then BACK else TREADS,
			SlammedAt = -math.huge,
		}
		drifter = made
		if hit > 0 then
			made.Tumble = {
				Began = t,
				Seconds = Body.tumbles(front, hit),
				Strength = math.clamp(hit, 0, 1),
				IsShallow = false,
				From = root.CFrame.Rotation,
				To = Tumble.settled(along, false),
				Way = along,
				Seed = 50 * chance,
				IsCalm = false,
			}
		end
		table.insert(drifters, made)
	end

	--- Looks at one that stands, walks or is held by something else.
	local function look(copy: Copies.Copy, about: Known, t: number)
		local dt = t - about.LastAt
		about.LastAt = t
		local position = Copies.PlaceOf(copy)
		local place = frame:PointToObjectSpace(position)
		local since = if Course.isCovered(cast, position, Surge.over(surge, place))
			then -1
			else surge.Since(place.X, place.Z, t)
		if since < 0 then
			about.NextAt = t + math.clamp(-since * SHARE, SOON, LATE)
			return
		end
		about.NextAt = t + 0.4
		local isHeld, isFree = Copies.IsHeld(copy), hasPlace(copy)
		local surface = surge.Level(place.X, place.Z, since, t)
		local front = surge.At(place.X, place.Z)
		local feet = place.Y - copy.Foot
		local depth, over = surface - feet, surface - place.Y
		local isFirst = not about.IsMet
		about.IsMet = true
		if isHeld or not isFree then
			-- What something else has, such as ice, only runs out of air. So does whoever can't swim.
			about.Under = if over > Body.HEAD * copy.Scale then about.Under + dt else 0
			if about.Under > Body.AIR then
				hurt(copy, Body.CHOKES * dt)
			end
			if isHeld or not Copies.IsThere(copy) then
				return
			end
		else
			about.Under = 0
		end
		if isFirst and since < 1.5 then
			local ground = if surge.Ground then surge.Ground(place.X, place.Z) else 0
			local hit = Body.reach(front, feet - ground) * Course.lee(cast, position, along)
			if hit > Body.SPRAY then
				if isFree then
					take(copy, front, hit, t)
				else
					Copies.Push(copy, along * THROWS * hit + Vector3.new(0, THROWS_UP * hit, 0))
				end
				hurt(copy, Body.blow(front, hit) * Body.luck(front, 1000 * math.abs(place.Z)))
				return
			end
		end
		-- Snow that lies there takes nobody. They stand in it.
		if over > 0.3 and isFree and not isStill(t) then
			take(copy, front, 0, t)
		elseif depth > Body.KNOCKS and t > about.SteadyAt then
			local stream = along * surge.Stream(place.X, place.Z, since, t)
			if Body.load(depth, stream, Vector3.zero) > Body.TOPPLES and Copies.Stands(copy) then
				about.SteadyAt = t + STEADY
				Copies.Push(copy, stream.Unit * TRIPS + Vector3.new(0, TRIPS_UP, 0))
			end
		end
	end

	--- Moves one that is in the water. Returns false when it can walk again.
	local function move(index: number, drifter: Drifter, t: number): boolean
		local copy = drifter.Copy
		if not Copies.IsThere(copy) then
			return false
		end
		local dt = math.clamp(t - drifter.At, 0.05, 1.2)
		drifter.At = t
		local place = drifter.Place
		local inside = frame:PointToObjectSpace(place)
		local since = surge.Since(inside.X, inside.Z, t)
		local surface = base + if since < 0 then -DEPTH else surge.Level(inside.X, inside.Z, since, t)
		local stream = along * if since < 0 then 0 else surge.Stream(inside.X, inside.Z, since, t)
		local below = cast(place + Vector3.new(0, 0.5, 0), Vector3.new(0, -DEPTH, 0))
		local ground = if below then below.Position.Y else -math.huge
		local depth = surface - ground
		if not below or not Course.hasGround(cast, place, drifter.Velocity, DEPTH) then
			-- The end of the map.
			stream = Vector3.zero
			drifter.Velocity = Vector3.zero
		end

		if below and isStill(t) then
			-- It stands in the snow like everybody else, and is out of it after a while.
			local first = drifter.DugAt
			local dug = first
				or t
					+ DIGS.Min
					+ (DIGS.Max - DIGS.Min) * (math.noise(place.X * 0.31, place.Z * 0.23) + 0.5)
			drifter.DugAt = dug
			drifter.Tumble = nil
			drifter.Velocity = Vector3.zero
			if not first then
				local looks = drifter.Turn.CFrame.LookVector * LEVEL
				looks = if looks.Magnitude > 0.1 then looks else along
				drifter.Facing = math.atan2(-looks.X, -looks.Z)
			end
			drifter.Place = Vector3.new(place.X, ground + copy.Foot, place.Z)
			drifter.Pull.Position = drifter.Place
			drifter.Turn.CFrame = CFrame.Angles(0, drifter.Facing, 0)
				* CFrame.Angles(0.12 * math.sin(7 * t + drifter.Facing), 0.2 * math.sin(4.7 * t), 0)
			return t < dug
		end

		local isOut = depth < Body.HEAD + 0.5 or drifter.RoseAt ~= nil
		if isOut then
			-- It slides as long as the water still pulls.
			stream *= if drifter.RoseAt
				then 0
				else Timeline.smooth(0, Body.TOPPLES, Body.load(depth, stream, Vector3.zero))
		end
		local flow = Course.around(drifter.Way, cast, place, stream, t, ROOM)
		local velocity = drifter.Velocity:Lerp(flow, 1 - math.exp(-GRIP * dt)) * LEVEL
		local ahead = velocity * dt
		if velocity.Magnitude > 0.5 then
			local wall = cast(place, ahead + velocity.Unit * ROOM)
			if wall and wall.Normal.Y < 0.5 then
				local out = wall.Normal * LEVEL
				out = if out.Magnitude > 0.05 then out.Unit else -velocity.Unit
				local into = -velocity:Dot(out)
				if into > 0 then
					if t - drifter.SlammedAt > 0.8 then
						drifter.SlammedAt = t
						hurt(copy, Body.slam(into))
						if not Copies.IsThere(copy) then
							return false
						end
					end
					velocity += out * into
					ahead = velocity.Unit * math.max(wall.Distance - ROOM, 0)
					ahead = if ahead == ahead then ahead else Vector3.zero
				end
			end
		end
		drifter.Velocity = velocity
		place += ahead

		local current = drifter.Tumble
		if current and Tumble.share(current, t) >= 1 then
			drifter.Tumble, current = nil, nil
		end
		local rotation: CFrame
		local up: number
		if isOut then
			local lay = drifter.LayAt or t
			drifter.LayAt = lay
			drifter.Tumble = nil
			local isCalm = velocity.Magnitude < 5 or depth < 0.3
			if not drifter.RoseAt and isCalm and t - lay > LIES then
				drifter.RoseAt = t
			end
			local risen = if drifter.RoseAt then Timeline.smooth(0, RISES, t - drifter.RoseAt + dt) else 0
			local way = if stream.Magnitude > 1 then stream else drifter.Turn.CFrame.LookVector
			local lies = if risen == 0 then Tumble.settled(way, true) else drifter.Turn.CFrame
			rotation = lies:Lerp(Tumble.settled(way, false), risen)
			local lying = LYING * copy.Scale
			-- Where the ground is too far below for that, the water still has it.
			up = if below
				then math.min(ground + lying + (copy.Foot - lying) * risen, place.Y + 2)
				else place.Y
			if drifter.RoseAt and t - drifter.RoseAt > RISES then
				return false
			end
		elseif current then
			rotation = Tumble.rotation(current, t + dt)
			up = math.max(surface - Tumble.depth(current, t + dt), ground + OVER)
		else
			local rough = surge.Rough(inside.X, inside.Z, since, t)
			local wave = rough * Timeline.wave(surge.Swells, inside.X, inside.Z, t + dt, 2)
			drifter.LayAt = nil
			drifter.Facing += 0.5 * dt * math.noise(index * 7.3, 0.2 * t) * rough
			rotation = frame.Rotation
				* CFrame.Angles(0, drifter.Facing, 0)
				* CFrame.Angles(
					-drifter.Lean + 0.2 * math.noise(copy.Foot * index, 0.7 * t),
					0,
					0.3 * math.noise(index, 0.6 * t)
				)
			up = math.max(surface + wave - 0.9 * copy.Scale, ground + OVER)
		end
		place = Vector3.new(place.X, up, place.Z)
		drifter.Place = place
		-- Those that are moved less often take longer to get there.
		drifter.Pull.Responsiveness = math.clamp(2.2 / dt, 4, 18)
		drifter.Turn.Responsiveness = math.clamp(2.5 / dt, 4, 20)
		drifter.Pull.Position = place
		drifter.Turn.CFrame = rotation.Rotation
		return true
	end

	return {
		Step = function(t)
			local all = Copies.GetAll()
			local looks = 0
			-- From where the last step got to, so that everybody has their turn.
			for offset = 1, #all do
				local index = (start + offset) % #all + 1
				local copy = all[index]
				local about = known[copy]
				if not about then
					about = { NextAt = 0, LastAt = t, IsMet = false, SteadyAt = 0, Under = 0 }
					known[copy] = about
				end
				if (about :: Known).NextAt <= t then
					look(copy, about :: Known, t)
					looks += 1
					if looks >= WaterCopies.LOOKS then
						start = index
						break
					end
				end
			end
			for _ = 1, math.min(WaterCopies.MOVES, #drifters) do
				turn = turn % math.max(#drifters, 1) + 1
				local drifter = drifters[turn]
				if drifter and not move(turn, drifter, t) then
					local index = table.find(drifters, drifter)
					if index then
						drop(index)
					end
				end
			end
		end,
		Drop = function()
			while #drifters > 0 do
				drop(#drifters)
			end
		end,
	}
end

return WaterCopies
