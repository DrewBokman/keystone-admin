--!strict
--[[
	The main funnel, and the smaller ones that circle in a strong one. They come and go one after the other, so there
	are not always as many.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.TornadoTimeline)
local Tube = require(script.Parent.Tube)

local smooth = Timeline.smooth
local TAU = 2 * math.pi
--- Only a funnel with a foot this slim needs strands. Others show by their arcs that they turn, and on them strands
--- would be seen as loose threads.
local SLIM = 4
--- From this foot on it is so wide that its edge has to be firm.
local WIDE = 30
--- From this one on it goes over into the cloud lower down.
local WIDEST = 60
--- How solid a slim one is on the ground, and the height from which it is all there. Dust is where it ends.
local THIN_END, WHOLE_FROM = 0.35, 0.05
--- Part of its height over which its lower end dissolves in the air.
local DISSOLVES = 0.22
--- The small ones: height up to which they reach, that from which they are all there, and radians per second around the middle.
local INNER_TOP = 0.8
local INNER_WHOLE_FROM = 0.12
local INNER_CIRCLE = 0.62

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	local kind, tier = stage.Kind, stage.Tier
	local updates: { (camera: Camera) -> () } = {
		Tube.Build(scope, stage, {
			Segments = tier.Body,
			Strands = if kind.Foot < SLIM then tier.Strands else 0,
			Halo = tier.Halo,
			Body = if kind.Foot < WIDE then Tube.SOFT else Tube.FIRM,
			Twist = if kind.Foot < 4 then 2.2 else 1.4,
			Spin = kind.Spin,
			From = 0,
			-- Higher up, the bends of the widest would be seen as lines under the cloud.
			To = if kind.Foot < WIDEST then 0.95 else 0.9,
			-- Wide ones are dark, since little light gets through them.
			Tone = if kind.Foot < WIDE then 1 else 0.78,
			Axis = function(v)
				return Stage.axis(stage, v)
			end,
			Radius = function(v)
				return Stage.radius(stage, v)
			end,
			Solid = function(v)
				local foot = if kind.Foot < SLIM
					then THIN_END + (1 - THIN_END) * smooth(0, WHOLE_FROM, v)
					else 1
				-- While it comes down or lifts, its lower end dissolves.
				local tip = Timeline.tip(kind, stage.T)
				return Timeline.solid(kind, v) * foot * smooth(tip - 0.02, tip + DISSOLVES, v)
			end,
		}),
	}
	local count = math.min(kind.Inner, tier.Inner)
	for index = 1, count do
		local start = index / count * TAU
		local width = 0.75 + 0.5 * ((index * 0.618) % 1)
		local away = 0.8 + 0.35 * ((index * 0.382) % 1)
		--- How far this one is there, 0 to 1.
		local function strength(): number
			local t = stage.T
			return smooth(-0.9, -0.4, math.sin(t * 0.35 + index * 2.1)) * Timeline.power(kind, t)
		end
		table.insert(
			updates,
			Tube.Build(scope, stage, {
				Segments = tier.InnerBody,
				Strands = 0,
				Halo = false,
				Body = Tube.SOFT,
				Twist = 0,
				Spin = 0,
				From = 0,
				To = INNER_TOP,
				-- Not all alike, so that one can be told from another behind it.
				Tone = 0.6 + 0.3 * ((index * 0.618) % 1),
				Axis = function(v)
					local t = stage.T
					local angle = start
						- INNER_CIRCLE * stage.Turned
						+ 0.35 * math.sin(t * 0.23 + index)
						- v * 1.5
						+ 0.5 * math.noise(index * 3.7, v * 2.2 - t * 0.3, 0.5)
					local out = kind.Foot * (1.12 - 0.85 * v) * away
					return Stage.axis(stage, v) + Vector3.new(math.cos(angle), 0, math.sin(angle)) * out
				end,
				Radius = function(v)
					return kind.Foot * (0.13 + 0.46 * v ^ 1.2) * width * strength()
				end,
				-- They go over into the main one, end in the dust, and are faint while they are thin.
				Solid = function(v)
					local foot = THIN_END + (1 - THIN_END) * smooth(0, INNER_WHOLE_FROM, v)
					return 0.95 * foot * smooth(0.1, 0.6, strength()) * (1 - smooth(0.5, 0.78, v))
				end,
			})
		)
	end
	return function(camera)
		for _, update in updates do
			update(camera)
		end
	end
end
