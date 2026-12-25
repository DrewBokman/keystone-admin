--!strict
--[[
	Where the ground cracks. A large crack tears through the middle: it begins at one end and runs to the other within
	seconds, in long strands that lie next to each other like steps, as real ones do, with branches that leave at an angle.
	Every device finds the same course from the seed, and lays it over the ground that it has.

	Small ones come up all over the map, wherever somebody is. Each belongs to a square of the map, so they are the same for
	everybody, and only those near the camera are built.
]]

local Client = script.Parent.Parent.Parent
local Crack = require(script.Parent.Crack)
local Dust = require(script.Parent.Dust)
local Kit = require(Client.Effects.Disaster.Kit)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Survey = require(script.Parent.Survey)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)

--- One line of cracks as it is planned: places in studs from where it begins, along its direction and across it, and how
--- wide it is there on each side.
type Plan = { { Along: number, Aside: number, Left: number, Right: number } }
--- A place of a plan that has ground, with its number in the plan.
type Found = { Index: number, Knot: Crack.Knot }

--- Studs of a strand, how far the next one is to the side, in widths, and how much each is turned out of the direction of all.
local STRAND, STEP_ASIDE, TURNED = 140, 1.1, 0.07
--- Studs above and below the last place in which the ground goes on, and places without any after which a crack ends. It goes
--- on behind a house, but not down a cliff.
local UP, DOWN, MOST_HIGHER, MOST_MISSED = 7, 12, 3.6, 9
--- Studs over the ground at which walls are looked for, so that curbs and steps don't count.
local EYE = 2.5
--- Studs around the middle in which every device draws all of its course.
local MIDDLE = 75
--- Studs of a square that can have small cracks, and how many squares around the camera count.
local SQUARE, AROUND = 80, 1
--- Studs of a piece of a branch at most. Longer ones look like boards.
local SHORT = 4.6
--- Small cracks in a square at most.
local SMALL = 3
--- Seconds between wisps of dust out of an open crack.
local WISPS = 0.14
--- A crack in a square is made of so many pieces at most.
local SMALL_PIECES = 11

--- Plans a crack that wriggles along its direction and never strays far from it.
local function plan(random: Random, length: number, wide: number, piece: number, isBranch: boolean): Plan
	local count = math.max(math.round(length / piece), 2)
	local points: Plan = {}
	local along, aside, zig = 0, 0, 1
	for index = 0, count do
		local u = index / count
		-- A branch is widest where it leaves.
		local shape = if isBranch then (1 - u) ^ 0.8 else math.sin(math.pi * u) ^ 0.5
		local here = wide * shape / 2
		table.insert(points, {
			Along = along,
			Aside = aside,
			Left = here * random:NextNumber(0.55, 1.45),
			Right = here * random:NextNumber(0.55, 1.45),
		})
		if random:NextNumber() < 0.7 then
			zig = -zig
		end
		local turn = zig * random:NextNumber(0.12, 0.62) - math.clamp(0.05 * aside, -0.5, 0.5)
		local step = piece * random:NextNumber(0.75, 1.25)
		along += step * math.cos(turn)
		aside += step * math.sin(turn)
	end
	-- Exactly as long as planned.
	for _, point in points do
		point.Along *= length / math.max(along, 1)
	end
	return points
end

return function(scope: Scope.Scope, stage: Stage.Stage, dust: Dust.Dust): (t: number, camera: Camera) -> ()
	local kind, tier = stage.Kind, stage.Tier
	local main = stage.Shocks[1]
	local seconds = main.Seconds
	--- When nothing opens any further.
	local settled = main.Jolts[#main.Jolts].At + 0.6 + kind.Length / Timeline.TEARING
	local cracks: { Crack.Crack } = {}
	type Vent = { Place: Vector3, Color: Color3, Wide: number, At: number }
	--- Where dust is pressed out of the ground, in the order in which it is torn there.
	local vents: { Vent } = {}
	local nextVent, nextWisp = 1, 0
	--- Not from the seed, since nothing that everybody has to see the same follows from it.
	local mine = Random.new()

	local function openAt(t: number, tears: number): number
		local open = if t > settled + 3 then 1 else Timeline.open(t, tears, main.Jolts)
		return open * (1 - Timeline.smooth(stage.Closes, stage.Closes + Timeline.CLOSES, t))
	end

	--- Whether a wall stands between two places on the ground. A crack ends at it and goes on behind it, or the lawn would
	--- stick out of the floor of a house.
	local function isWalled(from: Survey.Ground, to: Survey.Ground): boolean
		local up = Vector3.new(0, EYE, 0)
		local hit = Survey.cast(from.Place + up, to.Place - from.Place)
		return hit ~= nil and math.abs(hit.Normal.Y) < 0.5
	end

	--- Lays a plan over the ground. Returns the parts of it that have ground, without gaps. TearsAt is when it is torn at so
	--- many studs of its length, and first which of its points is known to be on ground. Devices that draw less leave out
	--- every other place far from the middle, so it has the same course there.
	local function lay(
		points: Plan,
		from: Vector3,
		heading: number,
		first: number,
		tearsAt: (along: number) -> number
	): { { Found } }
		local way = Vector3.new(math.cos(heading), 0, math.sin(heading))
		local side = Vector3.new(-way.Z, 0, way.X)
		local grounds: { [number]: Survey.Ground } = {}
		for _, direction in { 1, -1 } do
			local height, missed = from.Y, 0
			local index = if direction == 1 then first else first - 1
			while points[index] and missed <= MOST_MISSED do
				local point = points[index]
				local flat = from + way * point.Along + side * point.Aside
				local ground = Survey.ground(Vector3.new(flat.X, height, flat.Z), UP, DOWN)
				if ground and math.abs(ground.Place.Y - height) <= MOST_HIGHER * (1 + 0.5 * missed) then
					grounds[index] = ground
					height, missed = ground.Place.Y, 0
				else
					missed += 1
				end
				index += direction
			end
		end
		local runs: { { Found } } = {}
		local run: { Found } = {}
		for index, point in points do
			local ground = grounds[index]
			if ground then
				local isFar = ((ground.Place - stage.Origin) * Kit.LEVEL).Magnitude > MIDDLE
				local skip = if isFar then tier.Skip else 1
				local isEnd = index == #points or not grounds[index + 1]
				if #run > 0 and not isEnd and index - run[#run].Index < skip then
					continue
				end
				if #run > 0 and isWalled(run[#run].Knot.Ground, ground) then
					if #run > 1 then
						table.insert(runs, run)
					end
					run = {}
				end
				-- Across the way from the place before to the one after.
				local before, after =
					points[math.max(index - skip, 1)], points[math.min(index + skip, #points)]
				local tangent = way * (after.Along - before.Along) + side * (after.Aside - before.Aside)
				local across = ground.Normal:Cross(tangent)
				table.insert(run, {
					Index = index,
					Knot = {
						Ground = ground,
						Side = if across.Magnitude > 0.01 then -across.Unit else side,
						Left = point.Left,
						Right = point.Right,
						Tears = tearsAt(point.Along),
					},
				})
			end
			if not ground or index == #points then
				if #run > 1 then
					table.insert(runs, run)
				end
				run = {}
			end
		end
		return runs
	end

	local function build(own: Scope.Scope, runs: { { Found } }, seed: number, list: { Crack.Crack })
		for _, run in runs do
			local knots: { Crack.Knot } = {}
			for index, found in run do
				knots[index] = found.Knot
			end
			table.insert(list, Crack(own, stage, knots, seed + 31 * run[1].Index, openAt))
		end
	end

	if kind.Length > 0 then
		local random = Random.new(stage.Seed + 23)
		local piece = math.clamp(1.3 * kind.Wide, 3.6, 8.5)
		local strands = math.max(1, math.round(kind.Length / STRAND))
		local long = kind.Length / strands
		local heading = stage.Heading
		local way = Vector3.new(math.cos(heading), 0, math.sin(heading))
		local side = Vector3.new(-way.Z, 0, way.X)
		local lean = if random:NextNumber() < 0.5 then -1 else 1
		for strand = 1, strands do
			local middle = (strand - (strands + 1) / 2) * long
			local turned = heading + lean * TURNED * if strands > 1 then 1 else 0
			-- They overlap a little, each further to the side than the one before it would get.
			local length = long * if strands > 1 then 1.12 else 1
			local wide = kind.Wide * random:NextNumber(0.85, 1.1)
			local points = plan(random, length, wide, piece, false)
			local begins = middle - length / 2
			local aside = lean * STEP_ASIDE * kind.Wide * (strand - (strands + 1) / 2)
			local here = Vector3.new(math.cos(turned), 0, math.sin(turned))
			local from = stage.Origin + way * middle + side * aside - here * length / 2
			-- The ground is only known in the middle of all, so each begins to look at its place that is closest to that.
			local first, nearest = 1, math.huge
			for index, point in points do
				local away = math.abs(begins + point.Along)
				if away < nearest then
					first, nearest = index, away
				end
			end
			local starts = main.At + Timeline.TEARS
			local runs = lay(points, from, turned, first, function(along)
				return starts + (begins + along + kind.Length / 2) / Timeline.TEARING
			end)
			build(scope, runs, stage.Seed + 101 * strand, cracks)

			for _, run in runs do
				for _, found in run do
					local index, knot = found.Index, found.Knot
					local opening = knot.Left + knot.Right
					if opening > 0.8 then
						table.insert(vents, {
							Place = knot.Ground.Place,
							Color = knot.Ground.Color,
							Wide = opening,
							At = knot.Tears,
						})
					end
					-- By its number, so that the branches are the same even where a device has other ground.
					local own = Random.new(stage.Seed + 977 * strand + 13 * index)
					local which = if own:NextNumber() < 0.5 then -1 else 1
					local turn, reach = own:NextNumber(0.4, 1.15), own:NextNumber(0.25, 1)
					-- Now and then a branch, and elsewhere hairlines that run far into the ground around it.
					local isBranch = index % 4 == 1
					if not isBranch and index % 4 ~= 3 then
						continue
					end
					if
						own:NextNumber() < 0.75 * tier.Side
						and opening > (if isBranch then 0.45 else 0.3) * kind.Wide
					then
						local offspring = plan(
							own,
							(if isBranch then 12 + 5.5 * kind.Wide else 14 + 4 * kind.Wide) * reach,
							if isBranch then 0.42 * opening else own:NextNumber(0.18, 0.5),
							if isBranch then math.min(piece, SHORT) else 5,
							true
						)
						local edge = if which < 0 then knot.Left else knot.Right
						local tears = knot.Tears
						build(
							scope,
							lay(
								offspring,
								knot.Ground.Place + knot.Side * which * edge * 0.6,
								turned + which * turn,
								1,
								function(along)
									return tears + 0.25 + along / Timeline.TEARING * 1.6
								end
							),
							stage.Seed + 977 * strand + 13 * index,
							cracks
						)
					end
				end
			end
		end
		table.sort(vents, function(a: Vent, b: Vent)
			return a.At < b.At
		end)
	end

	-- Small ones, by their squares.
	type Square = { Scope: Scope.Scope, Cracks: { Crack.Crack } }
	local squares: { [string]: Square } = {}
	local lastX, lastZ = math.huge, math.huge
	local chance = kind.Small / 12 * tier.Side
	local function buildSquare(x: number, z: number, height: number): Square
		local own = scope:Child()
		local square: Square = { Scope = own, Cracks = {} }
		local random = Random.new(stage.Seed * 7 + x * 7919 + z * 104729)
		for _ = 1, SMALL do
			if random:NextNumber() > chance then
				continue
			end
			local place =
				Vector3.new((x + random:NextNumber()) * SQUARE, height, (z + random:NextNumber()) * SQUARE)
			local ground = Survey.ground(place, 30, 60)
			if not ground or Survey.isRoof(ground) then
				continue
			end
			local away = ((ground.Place - stage.Origin) * Kit.LEVEL).Magnitude
			-- None across the large one.
			if away < 0.12 * kind.Length then
				continue
			end
			local wide = (0.12 + 0.065 * kind.Wide) * random:NextNumber(0.5, 1.2)
			local length = math.min(16 + 44 * wide, 64) * random:NextNumber(0.6, 1.2)
			local points = plan(random, length, wide, math.max(length / SMALL_PIECES, 2.4), false)
			local tears = main.At + Timeline.delay(away) + random:NextNumber(0.2, 0.5 * seconds)
			build(
				own,
				lay(points, ground.Place, random:NextNumber(0, 2 * math.pi), 1, function(along)
					return tears + along / 60
				end),
				random:NextInteger(1, 100000),
				square.Cracks
			)
		end
		return square
	end

	return function(t, camera)
		local eye = camera.CFrame.Position
		local jumps = nil
		if tier.Jumps > 0 and not stage.Reduced and stage.Roll > 0.02 and t < stage.Still then
			jumps = function(place: Vector3): number
				if (place - eye).Magnitude > tier.Jumps then
					return 0
				end
				local away = ((place - stage.Origin) * Kit.LEVEL).Magnitude
				return Timeline.heave(t - Timeline.delay(away), stage.Jolts)
			end
		end
		for _, crack in cracks do
			crack.Update(t, stage.Left, jumps)
		end
		-- Dust shoots out of it as it tears open. Whoever comes later doesn't see that again.
		while vents[nextVent] and t >= vents[nextVent].At do
			local vent = vents[nextVent]
			nextVent += 1
			if t - vent.At < 0.5 and stage.Left == 1 then
				dust.Vent(vent.Place, vent.Color, vent.Wide, camera)
			end
		end
		if nextVent > #vents and nextVent > 1 and t > nextWisp and t < stage.Closes and stage.Left == 1 then
			nextWisp = t + WISPS / tier.Side
			local vent = vents[mine:NextInteger(1, #vents)]
			dust.Wisp(vent.Place, vent.Color, vent.Wide, camera)
		end
		if kind.Small == 0 then
			return
		end
		local x, z = math.floor(eye.X / SQUARE), math.floor(eye.Z / SQUARE)
		if (x ~= lastX or z ~= lastZ) and eye.Magnitude < 1e5 then
			lastX, lastZ = x, z
			local wanted: { [string]: boolean } = {}
			local below = Survey.cast(eye, Vector3.new(0, -400, 0), true)
			local height = if below then below.Position.Y else stage.Origin.Y
			for i = x - AROUND, x + AROUND do
				for j = z - AROUND, z + AROUND do
					local key = `{i} {j}`
					wanted[key] = true
					if not squares[key] then
						squares[key] = buildSquare(i, j, height)
					end
				end
			end
			for key, square in squares do
				if not wanted[key] then
					square.Scope:Destroy()
					squares[key] = nil
				end
			end
		end
		for _, square in squares do
			for _, crack in square.Cracks do
				crack.Update(t, stage.Left)
			end
		end
	end
end
