--!strict
--[[
	Being tumbled: by the wave, or because running water took the feet away. For a moment somebody doesn't decide anything.
	They are rolled over the way that the water runs, dragged under and thrown back up, and are upright again at the end, or lie
	on the ground where the water is shallow.

	Only works out how. Devices turn their own player by it, and the server clones and bots.
]]

local Timeline = require(script.Parent.FloodTimeline)

export type Tumble = {
	Began: number,
	Seconds: number,
	--- How hard, from 0 to 1. It decides how deep they are dragged and how often they turn over.
	Strength: number,
	--- Whether the ground is right below them, so that they roll over it instead of sinking.
	IsShallow: boolean,
	--- How they were turned at the beginning and are at the end, and the way that the water runs.
	From: CFrame,
	To: CFrame,
	Way: Vector3,
	Seed: number,
	--- With less motion the body only rocks. The water does the same with it.
	IsCalm: boolean,
}

local Tumble = {}

local smooth = Timeline.smooth
--- Radians per second that somebody is rolled over, how much of that is a twist, and how far they rock with less motion.
local ROLLS, TWISTS, ROCKS = 7.5, 2.6, 0.5
--- Studs under the surface that the wave drags them.
local DEEP = NumberRange.new(3, 7)
--- The last part of it, in which they come up and find out where up is.
local COMES_UP = 0.3

--- How far it is, from 0 to 1. It is over at 1.
function Tumble.share(tumble: Tumble, now: number): number
	return math.clamp((now - tumble.Began) / tumble.Seconds, 0, 1)
end

--- Upright, looking the way that the water runs, or lying on the ground with the head that way.
function Tumble.settled(way: Vector3, lies: boolean): CFrame
	local flat = way * Vector3.new(1, 0, 1)
	local upright = CFrame.lookAlong(Vector3.zero, if flat.Magnitude > 0.1 then flat.Unit else -Vector3.zAxis)
	return if lies then upright * CFrame.Angles(-math.pi / 2, 0, 0) else upright
end

--- How the body is turned.
function Tumble.rotation(tumble: Tumble, now: number): CFrame
	local share = Tumble.share(tumble, now)
	local t = math.max(now - tumble.Began, 0)
	local axis = tumble.Way:Cross(Vector3.new(0, -1, 0))
	axis = if axis.Magnitude > 0.1 then axis.Unit else Vector3.xAxis
	local rough = math.noise(1.3 * t, tumble.Seed) * math.min(4 * t, 1)
	local turned: CFrame
	if tumble.IsCalm then
		turned = CFrame.fromAxisAngle(axis, ROCKS * math.sin(2 * t) + 0.3 * rough) * tumble.From
	else
		-- Never evenly: the water holds them, lets go and grabs them again.
		local angle = ROLLS
			* (0.55 + 0.45 * tumble.Strength)
			* (t - 0.09 * (math.sin(6 * t + tumble.Seed) - math.sin(tumble.Seed)))
		turned = CFrame.fromAxisAngle(axis, angle)
			* CFrame.fromAxisAngle(tumble.Way, 0.9 * rough)
			* tumble.From
			* CFrame.Angles(0, TWISTS * t * math.sign(math.noise(tumble.Seed, 0.5)), 0)
	end
	return turned:Lerp(tumble.To, smooth(1 - COMES_UP, 1, share)).Rotation
end

--- Studs under the surface that the middle of the body is taken to.
function Tumble.depth(tumble: Tumble, now: number): number
	local share = Tumble.share(tumble, now)
	local deepest = DEEP.Min + (DEEP.Max - DEEP.Min) * tumble.Strength
	local t = now - tumble.Began
	-- Down at once, thrown up to the surface for a moment, down once more, and up in the end.
	local down = smooth(0, 0.18, share) * (1 - smooth(1 - COMES_UP - 0.1, 1, share))
	local thrown = 0.5 + 0.5 * math.cos(4 * math.pi * (share - 0.2))
	local rough = 1 + 0.3 * math.noise(1.7 * t, tumble.Seed + 40)
	return deepest * down * thrown * rough - 0.5 * share
end

return Tumble
