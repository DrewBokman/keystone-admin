--!strict
--[[
	Bolts that somebody calls with ;smite or the lightning staff, for both sides: how bright they are at each moment, how
	soon after each other they may come, and how many at once.

	Those that fall together are a volley, whose bolts share every stroke, so the whole volley is one flash however many
	there are. A volley has two strokes, and the next one begins SPACING after it, so on the whole server strokes are at
	least GAP apart. That allows three in any second, which is the most that WCAG 2.3.1 does. With a storm or
	another show at the same time Client/Effects/Lightning/Flashes keeps that limit on each device.
]]

local Lightning = require(script.Parent.LightningTimeline)

--- One bolt, as devices get it.
export type Bolt = {
	--- Where it strikes. For a bolt on somebody only if this device can't see them.
	Position: Vector3,
	--- Which way the ground there faces. Nil over nothing.
	Normal: Vector3?,
	--- For its shape. No two bolts have the same.
	Seed: number,
	--- Whom it follows until it strikes.
	Who: Player?,
	--- Whose staff called it, and when that has charged again.
	Holder: Player?,
	Ready: number?,
}
--- Bolts of one flash. At is the server time of the first stroke. More bolts can come for the same Id.
export type Volley = { Id: number, At: number, Bolts: { Bolt } }

local Timeline = {}

--- Seconds between the two strokes of a volley, and from its first to that of the next one.
Timeline.GAP = 0.4
Timeline.SPACING = 0.8
--- Seconds that the leader takes from the clouds to the ground, before the first stroke.
Timeline.LEADER = Lightning.LEADER
--- Bolts in a volley at most.
Timeline.MOST = 8
--- Studs from the ground to the clouds.
Timeline.HEIGHT = 180
--- How bright the second stroke is.
local SECOND = 0.6

--- A bolt as a flash like those of a storm, which begins with its leader.
function Timeline.flash(at: number, seed: number): Lightning.Flash
	return {
		At = at - Timeline.LEADER,
		Length = Timeline.LEADER + Timeline.GAP + Lightning.GLOW,
		Kind = "near",
		Offset = Vector3.zero,
		Seed = seed,
		Strokes = {
			{ At = Timeline.LEADER, Level = 1 },
			{ At = Timeline.LEADER + Timeline.GAP, Level = SECOND },
		},
	}
end

return Timeline
