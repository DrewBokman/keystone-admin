--!strict
--[[
	Where the giant comes down hard, the ground tears: jagged dark cracks run outwards, wide near its feet and thin at their ends, with
	broken slabs of the ground itself along them. They only lie on top of the ground, on this device, and close again after a while.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BossTimeline)

--- One stretch of a crack, with the slab next to it. Reach is how far along it is, from 0 to 1.
type Piece = {
	Dark: BasePart,
	Slab: BasePart?,
	Frame: CFrame,
	Wide: number,
	Long: number,
	Reach: number,
	Side: number,
	Tilt: number,
	Tall: number,
	IsThere: boolean,
}
type Set = { Pieces: { Piece }, At: number, Step: number }

--- Places that are torn at a time. The oldest one is used again.
local SETS = 3
--- Pieces of one crack.
local PIECES = 5
--- Seconds in which they run to their ends, stay, and close.
local TEARS, STAYS, CLOSES = 0.32, 13, 2.5
--- Steps in which they open, so that nothing is moved that hardly changes.
local STEPS = 24
--- Studs over the ground, so that nothing flickers, and by how much each set is higher.
local LIFT, LAYER = 0.07, 0.015
--- Studs above and below a place in which its ground is looked for. Where that is somewhere else entirely, a crack ends.
local NEAR = 4

local smooth = Timeline.Smooth

return function(scope: Scope.Scope, stage: Stage.Stage): ((place: Vector3, reach: number) -> (), () -> ())
	local random = Random.new(stage.Seed + 11)
	local count = stage.Tier.Tears
	local sets: { Set } = {}
	for index = 1, SETS do
		local pieces: { Piece } = {}
		for number = 1, count * PIECES do
			local function box(name: string): BasePart
				return Kit.part(
					scope,
					"Part",
					{ Name = name, Size = Vector3.one, Transparency = 1, Parent = stage.Base }
				)
			end
			local dark = box("Tear")
			dark.Material = Enum.Material.Fabric
			pieces[number] = {
				Dark = dark,
				-- The ends are too thin for one.
				Slab = if stage.Tier.Name ~= "low" and (number - 1) % PIECES < PIECES - 1
					then box("Slab")
					else nil,
				Frame = CFrame.identity,
				Wide = 0,
				Long = 0,
				Reach = 0,
				Side = 1,
				Tilt = 0,
				Tall = 0,
				IsThere = false,
			}
		end
		sets[index] = { Pieces = pieces, At = -math.huge, Step = 0 }
	end

	local function groundAt(place: Vector3): Vector3?
		local hit =
			Workspace:Raycast(place + Vector3.new(0, NEAR, 0), Vector3.new(0, -2 * NEAR, 0), stage.Rays)
		return if hit then hit.Position else nil
	end

	local turn = 0
	local function add(place: Vector3, reach: number)
		turn = turn % SETS + 1
		local set = sets[turn]
		set.At, set.Step = stage.Now, -1
		local soil, material = Kit.ground(place, Vector3.yAxis)
		local lift = LIFT + LAYER * turn
		for crack = 1, count do
			local heading = (crack + random:NextNumber(-0.3, 0.3)) / count * 2 * math.pi
			local long = reach * random:NextNumber(0.6, 1) / PIECES
			local from: Vector3? = place + Vector3.new(math.cos(heading), 0, math.sin(heading)) * reach * 0.16
			for index = 1, PIECES do
				local piece = set.Pieces[(crack - 1) * PIECES + index]
				-- Jagged: to one side, and back to the other.
				heading += random:NextNumber(0.15, 0.55) * (if (index + crack) % 2 == 0 then 1 else -1)
				local to = from
					and groundAt(from + Vector3.new(math.cos(heading), 0, math.sin(heading)) * long)
				piece.IsThere = from ~= nil and to ~= nil
				if from and to then
					local way = to - from
					local share = (index - 1) / PIECES
					piece.Frame = CFrame.lookAlong((from + to) / 2 + Vector3.new(0, lift, 0), way)
					piece.Wide = 0.066 * reach * (1 - 0.82 * share) * random:NextNumber(0.8, 1.2)
					piece.Long = way.Magnitude + 0.35 * piece.Wide
					piece.Reach = share
					piece.Side = if random:NextNumber() < 0.5 then -1 else 1
					piece.Tilt = random:NextNumber(0.2, 0.5)
					piece.Tall = 1.5 * piece.Wide * random:NextNumber(0.7, 1.3)
					piece.Dark.Color = soil:Lerp(Look.SHADOW, 0.88)
					if piece.Slab then
						piece.Slab.Color = Kit.scale(soil, random:NextNumber(0.75, 1.05))
						piece.Slab.Material = material
					end
				end
				from = to
			end
		end
	end

	local function show(set: Set, open: number)
		for _, piece in set.Pieces do
			-- They run outwards, and close from their ends.
			local own = if piece.IsThere then smooth((open * 1.6 - piece.Reach) / 0.6) else 0
			local clear = if own > 0.01 then 0 else 1
			piece.Dark.Transparency = clear
			if piece.Slab then
				piece.Slab.Transparency = clear
			end
			if clear == 1 then
				continue
			end
			local wide = piece.Wide * own
			piece.Dark.Size = Vector3.new(wide, 0.05, piece.Long)
			piece.Dark.CFrame = piece.Frame
			if piece.Slab then
				-- Its inner edge stands up.
				piece.Slab.Size = Vector3.new(piece.Tall, 0.35, piece.Long * 0.8)
				piece.Slab.CFrame = piece.Frame
					* CFrame.new(piece.Side * (wide / 2 + piece.Tall * 0.42), 0.1 * piece.Tall * own - 0.2, 0)
					* CFrame.Angles(0, 0, -piece.Side * piece.Tilt * own)
			end
		end
	end

	return add,
		function()
			for _, set in sets do
				local t = stage.Now - set.At
				if t > TEARS + STAYS + CLOSES + 1 then
					continue
				end
				local open = smooth(t / TEARS) * (1 - smooth((t - TEARS - STAYS) / CLOSES))
				local step = math.ceil(open * STEPS)
				if step ~= set.Step then
					set.Step = step
					show(set, step / STEPS)
				end
			end
		end
end
