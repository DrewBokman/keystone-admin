--!strict
--[[
	Draws the channels of Path.luau: a thin white core, a soft glow around it, and a wide faint one. Each ribbon goes from
	the middle of one piece to the middle of the next and rounds the bend between them.

	The leader draws them piece by piece from the clouds down, dimly and with a brighter tip. The first stroke then runs
	up from the ground and lights everything. Later ones stay in the main channel. At the end each piece goes out
	in its own time, so the channel seems to break into beads.
]]

local Workspace = game:GetService("Workspace")

local Look = require(script.Parent.Look)
local Path = require(script.Parent.Path)
local Pool = require(script.Parent.Pool)
local Tiers = require(script.Parent.Tiers)

export type Options = {
	Channels: { Path.Channel },
	--- Points that lead down to the first channel, see Path.above.
	Above: { Vector3 }?,
	Tier: Tiers.Tier,
	Seed: number,
	--- Seconds that the leader takes to the end of a main channel, and the first stroke back.
	Leader: number,
	Back: number,
	Eye: Vector3,
	--- Studs from there.
	Away: number,
	--- How bright a main channel is after a part of its way, 0 to 1. Less than 0 is what comes before it.
	Along: (part: number) -> number,
	--- How thick everything is compared to a bolt.
	Thick: number,
}

--- Points of the screen that the core is wide at least, its width in studs from near, and the same for its glows. That
--- is on a screen so many points high, and changes with it within limits.
local CORE_POINTS, CORE = 2, 0.42
local GLOW_POINTS, GLOW = 13, 5.5
local HALO_POINTS, HALO = 60, 30
local SCREEN, SMALLER, LARGER = 720, 0.6, 1.5
--- How far a curve reaches towards the bend. At 1 it is nearly a corner, lower it gets rounder.
local CURVE = { [Look.CORE] = 0.96, [Look.GLOW] = 0.7, [Look.HALO] = 0.67 }
--- Share of its width that the end of a branch still has.
local TIP_WIDTH = 0.4
--- Seconds after the last stroke in which a piece of the channel, or of a branch, goes out.
local OUT, BRANCH_OUT = NumberRange.new(0.22, 0.85), NumberRange.new(0.06, 0.3)
--- Studs from the camera below which glows get dimmer, since they would fill the screen, and what is left at the
--- least.
local CLOSE, DIMMEST = 110, 0.3

--- Studs that a point of the screen is wide so far away, for a screen of the usual height.
local function getPoint(away: number): number
	local camera = Workspace.CurrentCamera
	local high = math.max(camera.ViewportSize.Y, 1)
	return 2
		* away
		* math.tan(math.rad(camera.FieldOfView) / 2)
		/ high
		* math.clamp(high / SCREEN, SMALLER, LARGER)
end

--- One layer along a way. Settle gets each ribbon and which part of the way it covers.
local function trace(
	pool: Pool.Pool,
	limit: number,
	look: Look.Ribbon,
	way: Path.Way,
	color: ColorSequence,
	width: (part: number) -> number,
	settle: (ribbon: Pool.Ribbon, part: number, stop: number) -> ()
)
	local points, parts, curve = way.Points, way.Parts, CURVE[look]
	local pieces = #points - 1
	local joint = pool:Joint(points[1], points[2] - points[1])
	local start, from = points[1], parts[1]
	for index = 2, pieces do
		if pool:Left(limit) < 1 then
			return
		end
		local bend, after = points[index], points[index + 1]
		local isLast = index == pieces
		local stop = if isLast then after else (bend + after) / 2
		local to = if isLast then parts[index + 1] else (parts[index] + parts[index + 1]) / 2
		local nextJoint = pool:Joint(stop, after - bend)
		local ribbon = pool:Ribbon(
			look,
			joint,
			nextJoint,
			curve * (bend - start).Magnitude,
			curve * (stop - bend).Magnitude,
			width(from),
			width(to),
			color
		)
		settle(ribbon, (from + to) / 2, to)
		joint, start, from = nextJoint, stop, to
	end
end

--- Beams that trace needs.
local function count(way: Path.Way): number
	return #way.Points - 2
end

--- Puts what leads to a way before it. Its parts are less than 0, and as long as those of the way.
local function lead(way: Path.Way, before: Path.Way?): Path.Way
	if not before then
		return way
	end
	local all: Path.Way = { Points = {}, Parts = {} }
	for index = 1, #before.Points - 1 do
		all.Points[index] = before.Points[index]
		all.Parts[index] = (before.Parts[index] - 1) * (#before.Points - 1) / (#way.Points - 1)
	end
	table.move(way.Points, 1, #way.Points, #all.Points + 1, all.Points)
	table.move(way.Parts, 1, #way.Parts, #all.Parts + 1, all.Parts)
	return all
end

return function(pool: Pool.Pool, options: Options)
	local tier, channels, away = options.Tier, options.Channels, options.Away
	local limit = tier.Beams
	local random = Random.new(options.Seed)
	local studs = getPoint(away)
	local core = math.max(CORE, CORE_POINTS * studs) * options.Thick
	local glow = math.max(GLOW, GLOW_POINTS * studs)
	local halo = math.max(HALO, HALO_POINTS * studs)
	local soft = math.clamp(
		(Path.nearest(channels[1].Points, options.Eye) - options.Eye).Magnitude / CLOSE,
		DIMMEST,
		1
	)

	--- When the return stroke comes by. A branch is lit from where it leaves the main channel.
	local function lag(channel: Path.Channel, part: number): number
		return options.Back * (1 - channel.From + part * (channel.To - channel.From) * channel.Order)
	end

	local function layer(
		channel: Path.Channel,
		look: Look.Ribbon,
		way: Path.Way,
		across: number,
		share: number
	)
		local isMain = channel.Order == 0
		local thick = if isMain then 1 else 0.4 + 0.5 * channel.Level
		trace(pool, limit, look, way, Look.at(look, away), function(part)
			return across * thick * if isMain then 1 else 1 - (1 - TIP_WIDTH) * part
		end, function(ribbon, part, stop)
			local light = if isMain
				then options.Along(part)
				else channel.Level * (1 - Path.DIMS * part) * options.Along(
					channel.From + part * (channel.To - channel.From)
				)
			ribbon.Peak *= light * share
			ribbon.Lag = if isMain then options.Back * (1 - math.max(part, 0)) else lag(channel, part)
			ribbon.Follows = if isMain then "channel" else "branch"
			local range = if isMain then OUT else BRANCH_OUT
			ribbon.Out = random:NextNumber(range.Min, range.Max)
			ribbon.Passed = options.Leader * (channel.From + math.max(stop, 0) * (channel.To - channel.From))
		end)
	end

	--- The part of what comes before the first channel, with as many of its points as a layer has.
	local function before(channel: Path.Channel, step: number): Path.Way?
		return if options.Above and channel == channels[1] then Path.thin(options.Above, step) else nil
	end

	--- The way of each channel that is drawn, for what branches from it.
	local drawn: { [Path.Channel]: Path.Way } = {}
	for _, channel in channels do
		if channel.Order > 0 then
			break
		end
		-- The wide glow is large on the screen, so it changes slowly, and the leader doesn't have it.
		-- What is thin has none.
		if tier.Halo > 0 and options.Thick >= 1 then
			local way = lead(Path.smooth(channel.Points, tier.Halo), before(channel, tier.Halo))
			trace(pool, limit, Look.HALO, way, Look.at(Look.HALO, away), function(part)
				return halo * (1 - 0.35 * math.max(part, 0))
			end, function(ribbon, part)
				ribbon.Peak *= options.Along(part) * soft
			end)
		end
		layer(
			channel,
			Look.GLOW,
			lead(Path.thin(channel.Points, tier.Glow), before(channel, tier.Glow)),
			glow,
			soft
		)
		local way = Path.thin(channel.Points, tier.Step)
		layer(channel, Look.CORE, lead(way, before(channel, tier.Step)), core, 1)
		drawn[channel] = way
	end

	local branches: { Path.Channel } = {}
	for _, channel in channels do
		local parent = channel.Parent and drawn[channel.Parent]
		if not parent or #branches >= tier.Branches then
			continue
		end
		local way = Path.thin(channel.Points, tier.BranchStep)
		-- What it branches from is drawn without some bends, and it would hang in the air next to that.
		way.Points[1] = Path.nearest(parent.Points, way.Points[1])
		-- Half a branch would end like something that was cut off.
		if count(way) <= pool:Left(limit) then
			layer(channel, Look.CORE, way, core, 1)
			drawn[channel] = way
			table.insert(branches, channel)
		end
	end
	-- What is left goes to a glow around the largest branches.
	for index = 1, math.min(#branches, 4) do
		local way = Path.thin(branches[index].Points, 2)
		if count(way) <= pool:Left(limit) then
			layer(branches[index], Look.GLOW, way, glow, 0.8 * soft)
		end
	end
end
