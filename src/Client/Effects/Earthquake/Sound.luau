--!strict
--[[
	What is heard of an earthquake. A thud and a growl come with the first waves, before anything moves much. Then it
	rumbles as strongly as the ground shakes, with a deep blow for each large jolt, the ground tearing, houses that groan
	where they stand, and rubble that trickles down after.
]]

local Client = script.Parent.Parent.Parent
local Dust = require(script.Parent.Dust)
local Kit = require(Client.Effects.Disaster.Kit)
local Scope = require(Client.Core.Scope)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.QuakeTimeline)

--- Seconds between changes of the rumble, and in which it is stopped.
local EVERY, STOP = 0.15, 0.8
--- How dull and how quiet it is under a roof. The ground is heard there as well.
local DULL, INSIDE = 0.35, 0.85
--- Jolts weaker than this have no blow of their own, and houses don't groan.
local BLOW, GROANS = 0.3, 0.3
--- Seconds between two houses that groan at least.
local PAUSE = 1.1

return function(live: Scope.Scope, stage: Stage.Stage, dust: Dust.Dust): (t: number, camera: Camera) -> ()
	live:Add(
		Sounds.Preload({ "QuakeThud", "QuakeRumble", "QuakeJolt", "QuakeTear", "QuakeRubble", "QuakeHouse" })
	)
	local rumble: Sounds.Loop? = nil
	live:Add(function()
		if rumble then
			rumble.Stop(STOP)
		end
	end)
	local random = Random.new(stage.Seed + 17)
	local looked, groaned = -math.huge, -math.huge
	local nextJolt, nextShock, hasTorn = 1, 1, false

	return function(t, camera)
		if stage.Left < 1 then
			return
		end
		local eye = camera.CFrame.Position
		local away = ((eye - stage.Origin) * Kit.LEVEL).Magnitude
		if t - looked >= EVERY then
			looked = t
			local much = math.max(0.75 * stage.Tremble, stage.Roll)
			if much > 0.005 or rumble then
				local loop = rumble or Sounds.Loop("QuakeRumble", { Volume = 0, Fade = 0.4 })
				rumble = loop
				loop.Set({
					Volume = math.min(1.5 * much ^ 0.7, 1) * if stage.IsInside then INSIDE else 1,
					-- Deeper the larger it is.
					Speed = 1.02 - 0.2 * stage.Kind.Power * stage.Roll,
					Muffle = if stage.IsInside then DULL else 0,
				}, EVERY)
			end
		end

		local felt, delay = Timeline.felt(stage.Kind, away), Timeline.delay(away)
		-- The first waves of a shock hit like something heavy that was dropped far below.
		while stage.Shocks[nextShock] and t >= stage.Shocks[nextShock].At - stage.Shocks[nextShock].Lead do
			local shock = stage.Shocks[nextShock]
			nextShock += 1
			if t - shock.At + shock.Lead < 0.4 then
				live:Add(Sounds.Play("QuakeThud", {
					Volume = math.clamp(1.3 * shock.Power * felt, 0.1, 1),
					Muffle = if stage.IsInside then DULL else 0,
				}))
			end
		end
		while stage.Jolts[nextJolt] and t >= stage.Jolts[nextJolt].At + delay do
			local jolt = stage.Jolts[nextJolt]
			nextJolt += 1
			local power = jolt.Power * felt
			if t - jolt.At - delay > 0.4 or power < BLOW then
				continue
			end
			live:Add(Sounds.Play("QuakeJolt", {
				Volume = math.min(0.2 + 0.8 * power, 1),
				Speed = 1.05 - 0.25 * power,
				Muffle = if stage.IsInside then DULL else 0,
			}))
			if power > 0.45 and nextJolt % 3 == 0 then
				live:Add(Sounds.Play("QuakeRubble", { Volume = 0.5 + 0.5 * power, Delay = 0.5 }))
			end
			-- One of the walls around, not always the same.
			if power > GROANS and t - groaned > PAUSE then
				local walls: { Dust.Spot } = {}
				for _, spot in dust.Spots do
					if spot.Kind ~= "Ground" then
						table.insert(walls, spot)
					end
				end
				if #walls > 0 then
					groaned = t
					live:Add(Sounds.Play("QuakeHouse", {
						Place = walls[random:NextInteger(1, #walls)].Place,
						Delay = random:NextNumber(0.05, 0.35),
						Volume = 0.5 + 0.5 * power,
					}))
				end
			end
		end
		if not hasTorn and stage.Kind.Length > 0 then
			local tears = stage.Shocks[1].At + Timeline.TEARS
			if t >= tears then
				hasTorn = true
				if t - tears < 0.4 then
					live:Add(Sounds.Play("QuakeTear", {
						Place = stage.Origin,
						Volume = 0.45 + 0.55 * stage.Kind.Power,
						Near = 0.25 * stage.Kind.Length,
						Far = 2.5 * stage.Kind.Length,
						Speed = 1.15 - 0.35 * stage.Kind.Power,
					}))
				end
			end
		end
	end
end
