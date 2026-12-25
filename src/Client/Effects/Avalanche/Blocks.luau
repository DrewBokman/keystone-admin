--!strict
--[[
	Blocks of hard snow that tumble along in the front and are left lying in it, and before that the crack at the top of the slope
	and the slab that breaks into plates below it.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local FloodTimeline = require(Client.Parent.Shared.FloodTimeline)
local FrontRun = require(Client.Parent.Shared.FrontRun)
local Kit = require(Client.Effects.Disaster.Kit)
local Scope = require(Client.Core.Scope)
local Stage = require(Client.Effects.Flood.Stage)
local Timeline = require(Client.Parent.Shared.AvalancheTimeline)

local smooth = FloodTimeline.smooth
local AWAY = CFrame.new(0, -5000, 0)
--- Blocks by how much a device draws.
local COUNTS: { [string]: number } = { low = 12, medium = 26, high = 46 }
--- Studs behind the front in which they are.
local BEHIND = 46
--- Studs from the camera within which there are none.
local CLOSE = 13
--- Broken snow is no pile of boxes.
local CLASSES = { "WedgePart", "CornerWedgePart", "WedgePart", "CornerWedgePart", "Part" }
--- How deep the middle of one is in the snow, in parts of its height, when it doesn't jump.
local SUNK = 0.15
--- Pieces of the crack, rows and columns of plates, and studs that a row is long.
local PIECES, ROWS, PLATES, LONG = 16, 3, 9, 24
--- Seconds after it sets off in which the plates break up under the cloud, and in which the crack is filled.
local BREAKS, CLOSES = 2.6, 9

type Block = { Behind: number, Z: number, Size: Vector3, Turn: CFrame, Seed: number, Index: number }

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	run: FrontRun.Run,
	isSlope: boolean
): (camera: Camera, dt: number) -> ()
	local surge, Look, frame = stage.Surge, stage.Look, stage.Frame
	local ground = surge.Ground :: (number, number) -> number
	local wide = surge.Wide :: number
	local random = Random.new(surge.Seed + 41)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local function add(name: string, color: Color3, size: Vector3, class: string?): number
		local part: BasePart = Kit.part(scope, class or "Part", {
			Name = name,
			Color = color,
			Material = Enum.Material.Snow,
			CastShadow = stage.Tier.Name == "high",
			CFrame = AWAY,
			Size = size,
			Parent = stage.Base,
		})
		table.insert(stage.Pieces, part)
		table.insert(parts, part)
		table.insert(frames, AWAY)
		return #parts
	end

	local blocks: { Block } = {}
	for index = 1, COUNTS[stage.Tier.Name] do
		-- Many small ones and few large ones.
		local size = surge.Crest * (0.1 + 0.26 * random:NextNumber() ^ 2.5) + 0.8
		local shape =
			Vector3.new(size, size * random:NextNumber(0.55, 0.9), size * random:NextNumber(0.7, 1.2))
		blocks[index] = {
			Behind = random:NextNumber() ^ 1.4 * BEHIND - 1,
			Z = random:NextNumber(-0.85, 0.85) * wide,
			Size = shape,
			Turn = CFrame.Angles(random:NextNumber(0, 6), random:NextNumber(0, 6), random:NextNumber(0, 6)),
			Seed = random:NextNumber(0, 100),
			Index = add(
				"Block",
				Look.BLOCK:Lerp(Look.HOLLOW, random:NextNumber(0, 0.25)),
				shape,
				CLASSES[index % #CLASSES + 1]
			),
		}
	end

	local from = surge.Begins
	local crack: { { Index: number, A: Vector3, B: Vector3 } } = {}
	local plates: { { Index: number, X: number, Z: number, Seed: number, Late: number } } = {}
	if isSlope then
		local function knot(index: number): Vector3
			local z = (index / PIECES * 2 - 1) * 0.86 * wide
			local x = from
				+ 9 * math.noise(z / 40, surge.Seed % 100 + 0.5)
				+ 4 * math.noise(z / 9, surge.Seed % 100 + 0.2)
				+ 20 * (z / wide) ^ 2
			return Vector3.new(x, ground(x, z), z)
		end
		for index = 1, PIECES do
			local a, b = knot(index - 1), knot(index)
			crack[index] = { Index = add("Crack", Look.CRACK, Vector3.one), A = a, B = b }
		end
		for row = 1, ROWS do
			for column = 1, PLATES do
				local across = 1.72 * wide / PLATES
				local z = (column - (PLATES + 1) / 2) * across
				table.insert(plates, {
					Index = add(
						"Plate",
						Look.SNOW,
						Vector3.new(LONG + random:NextNumber(-1, 3), 3.4, across + random:NextNumber(0, 3))
					),
					X = from + (row - 0.4) * LONG + 20 * (z / wide) ^ 2,
					Z = z,
					Seed = random:NextNumber(0, 100),
					-- The lower ones go first and push nobody.
					Late = 0.22 * (ROWS - row) + random:NextNumber(0, 0.25),
				})
			end
		end
	end

	--- A frame on the slope there.
	local function on(x: number, z: number, high: number): CFrame
		local here = ground(x, z)
		local up = Vector3.new(-(ground(x + 4, z) - here) / 4, 1, -(ground(x, z + 4) - here) / 4).Unit
		local along = Vector3.xAxis - up * up.X
		return frame * CFrame.fromMatrix(Vector3.new(x, here, z) + up * high, along.Unit, up)
	end

	return function(_: Camera, _: number)
		local t = stage.T
		local warn = surge.Warn
		local speed = run.Speed(t)
		local rolls = smooth(2, 16, speed)
		for _, block in blocks do
			local x = surge.Front(block.Z, t) - block.Behind * smooth(warn, warn + 4, t)
			local since = surge.Since(x, block.Z, t)
			-- Right in front of the camera one would only see a side of it.
			local isClose = (Vector3.new(x, stage.Eye.Y, block.Z) - stage.Eye).Magnitude < CLOSE
			if since < 0 or t < warn or x < from or isClose then
				frames[block.Index] = AWAY
				continue
			end
			local size = block.Size.Y
			local level = surge.Level(x, block.Z, since, t) - 6 * (1 - stage.Left)
			-- They jump over the ground as they roll, and lie half in the snow in the end.
			local hop = math.abs(math.sin(2.1 * t + block.Seed)) * rolls * size
			local turned = x / (0.7 * size + 1)
			frames[block.Index] = frame
				* CFrame.new(
					x,
					level - SUNK * size + hop,
					block.Z + 3 * math.noise(0.4 * t * rolls, block.Seed)
				)
				* CFrame.Angles(0, 0, -turned)
				* CFrame.Angles(0.6 * math.sin(turned * 0.6 + block.Seed), 0, 0)
				* block.Turn
		end
		if isSlope then
			-- It runs along the slope within half a second, from one side to the other.
			local opens = smooth(Timeline.CRACKS, warn, t) + 2 * smooth(warn, warn + 2, t)
			local left = (1 - smooth(warn + CLOSES - 2, warn + CLOSES, t)) * stage.Left
			for index, piece in crack do
				if t < Timeline.CRACKS + 0.5 * index / PIECES or left <= 0 then
					frames[piece.Index] = AWAY
					continue
				end
				local way = piece.B - piece.A
				local size =
					Vector3.new(way.Magnitude + 0.6, 0.5, math.ceil((0.5 + 2.4 * opens) * left * 4) / 4)
				if parts[piece.Index].Size ~= size then
					parts[piece.Index].Size = size
				end
				local along = way.Unit
				local up = (Vector3.yAxis - along * along.Y).Unit
				frames[piece.Index] = frame
					* CFrame.fromMatrix((piece.A + piece.B) / 2 + Vector3.new(0, 0.15, 0), along, up)
			end
			for _, plate in plates do
				-- Snow is there before anything moves, then it slides, and is torn to pieces under the cloud.
				local slides = math.max(t - warn - plate.Late, 0)
				local broken = smooth(BREAKS - 1.2, BREAKS, slides)
				if broken >= 1 or stage.Left <= 0 then
					frames[plate.Index] = AWAY
					continue
				end
				local x = plate.X + (run.At(math.min(warn + slides, run.Stops)) - from)
				local high = 1.7 * smooth(0, 1, t) * stage.Left - 1.4 - 4 * broken
				local tilt = smooth(0, 1.6, slides)
				frames[plate.Index] = on(
					x,
					plate.Z,
					high + 1.4 * tilt * math.abs(math.sin(4 * slides + plate.Seed))
				) * CFrame.Angles(
					0.35 * tilt * math.sin(3 * slides + plate.Seed),
					0.3 * tilt * math.sin(plate.Seed),
					0.35 * tilt * math.cos(3.4 * slides + plate.Seed)
				)
			end
		end
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end
