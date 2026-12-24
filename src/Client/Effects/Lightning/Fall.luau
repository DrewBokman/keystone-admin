--!strict
--[[
	A bolt that comes down from the clouds to a place. Everybody sees the same one. Only for those who are so high up that
	their clouds are above it something else leads down to it from there.
]]

local Bolt = require(script.Parent.Bolt)
local Glow = require(script.Parent.Glow)
local Path = require(script.Parent.Path)
local Pool = require(script.Parent.Pool)
local Tiers = require(script.Parent.Tiers)
local Timeline = require(script.Parent.Parent.Parent.Parent.Shared.LightningTimeline)

export type Options = {
	Seed: number,
	--- Where it begins for everybody, see Fall.source, and the height of the clouds for whoever looks.
	Source: Vector3,
	High: number,
	--- Where it ends. Over nothing it goes out in the air before that.
	Foot: Vector3,
	HasGround: boolean,
	Tier: Tiers.Tier,
	--- Seconds that the leader takes.
	Leader: number,
	Eye: Vector3,
	--- Studs from there.
	Away: number,
	--- How much of its foot the rain hides, up to all of it.
	Rain: number,
}

--- What leads from a bolt up to the clouds: studs that aren't worth it, how long a piece is, and how many there are.
local GAP, ABOVE_PIECE, ABOVE_PIECES = 4, 12, NumberRange.new(3, 14)
--- Without ground: the parts of its way in which a bolt fades.
local FADES, GONE = 0.45, 0.85
--- How far to the side a bolt begins, as a part of its height.
local LEAN = NumberRange.new(0.1, 0.4)

local Fall = {}

--- Where a bolt begins that ends at a place, below clouds of that height. It doesn't come down straight.
function Fall.source(seed: number, foot: Vector3, top: number): Vector3
	local random = Random.new(seed)
	local lean = random:NextNumber(0, 2 * math.pi)
	return Vector3.new(foot.X, top, foot.Z)
		+ Vector3.new(math.cos(lean), 0, math.sin(lean))
			* random:NextNumber(LEAN.Min, LEAN.Max)
			* (top - foot.Y)
end

--- Makes its ribbons, for Glow to light.
function Fall.draw(pool: Pool.Pool, options: Options)
	local source, hidden, hasGround = options.Source, options.Rain, options.HasGround
	local rise, pieces = options.High - source.Y, 0
	local above: { Vector3 }? = nil
	if rise > GAP then
		pieces = math.clamp(math.round(rise / ABOVE_PIECE), ABOVE_PIECES.Min, ABOVE_PIECES.Max)
		above = Path.above(options.Seed, source + Vector3.yAxis * rise, source, pieces)
	end
	--- Which part of its way is before the bolt.
	local first = -pieces / Path.PIECES
	Bolt(pool, {
		Channels = Path.bolt(options.Seed, source, options.Foot),
		Above = above,
		Tier = options.Tier,
		Seed = options.Seed,
		Leader = options.Leader,
		Back = Glow.BACK,
		Eye = options.Eye,
		Away = options.Away,
		Along = function(part)
			return Timeline.smooth(first - 0.05, first + 0.14, part)
				* (1 - hidden * Timeline.smooth(0.1, 0.9, part))
				* if hasGround then 1 else 1 - Timeline.smooth(FADES, GONE, part)
		end,
		Thick = 1,
	})
end

return Fall
