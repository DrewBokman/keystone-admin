--!strict
--[[
	A fireball: a rock that is large enough to come deep into the air, but not to reach the ground. It crosses the sky for
	a few seconds and lights it up, leaves a long train of smoke, and bursts. What is left of it goes on in glowing pieces.
	The bang is heard a good while later.
]]

local Client = script.Parent.Parent.Parent
local Flashes = require(Client.Effects.Lightning.Flashes)
local Flyer = require(script.Parent.Flyer)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth
--- Studs across the rock itself.
local SIZE = 7
--- Pieces of it, and seconds that each glows.
local PIECES, GLOWS = 6, 1.7

return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	streaks: { Timeline.Streak }
): (t: number, camera: Camera) -> ()
	local flyer: Flyer.Flyer? = nil
	local pieces: { Flyer.Flyer } = {}
	local current: Timeline.Streak? = nil
	local hasBurst = false
	local burst: Attachment = New(scope, "Attachment", { Name = "Burst", Parent = stage.Base })
	local flash = Kit.emitter(scope, {
		Name = "Flash",
		Texture = Kit.GLOW,
		LightEmission = 1,
		LightInfluence = 0,
		-- No brighter, or what is almost nothing at the edges of the texture would show.
		Brightness = 1.3,
		Lifetime = NumberRange.new(0.8),
		Speed = NumberRange.new(0),
		Size = Kit.numbers({ 0, 60, 0.12, 240, 1, 130 }),
		Color = Look.BURST,
		Transparency = Kit.fade({ 0, 0.4, 0.1, 0.95, 0.4, 0.5, 1, 0 }),
		Parent = burst,
	})
	local smoke = Kit.emitter(scope, {
		Name = "Smoke",
		Texture = Kit.PUFF,
		Lifetime = NumberRange.new(6, 9),
		Speed = NumberRange.new(8, 34),
		SpreadAngle = Vector2.new(180, 180),
		RotSpeed = NumberRange.new(-14, 14),
		Drag = 1.6,
		Acceleration = stage.Wind * 0.4,
		Size = Kit.numbers({ 0, 12, 0.15, 28, 1, 54 }, 1, 0.25),
		Color = Look.BURST_SMOKE,
		Transparency = Kit.fade({ 0, 0.6, 0.1, 0.6, 0.5, 0.3, 1, 0 }),
		Parent = burst,
	})

	return function(t)
		local streak = current
		if not streak then
			for _, one in streaks do
				if one.IsBolide and t >= one.At and t < one.At + one.Seconds + GLOWS then
					streak = one
				end
			end
			if not streak then
				return
			end
			current, hasBurst = streak, false
			flyer = flyer or Flyer(scope, stage, false);
			(flyer :: Flyer.Flyer).Start(SIZE)
		end
		local own = flyer :: Flyer.Flyer
		local bolide = streak :: Timeline.Streak
		local since = t - bolide.At
		local way = bolide.To - bolide.From
		if since < bolide.Seconds then
			local part = since / bolide.Seconds
			-- It pulses as it tumbles, and swells towards the burst.
			local bright = smooth(0, 0.35, part)
				* (0.7 + 0.2 * math.noise(bolide.Seed % 977, 9 * since) + 0.3 * part)
			own.Move(
				stage.Origin + bolide.From + way * part,
				CFrame.Angles(3 * since, 2 * since, 0),
				math.min(bright, 1),
				false
			)
			return
		end
		if not hasBurst then
			hasBurst = true
			own.Land()
			burst.Position = bolide.To
			if not Flashes.IsCalm() and Flashes.Claim(stage.At + t) then
				flash:Emit(1)
			end
			smoke:Emit(math.round(6 + 0.6 * stage.Tier.Dust))
			for index = 1, if stage.Tier.Name == "low" then PIECES // 2 else PIECES do
				pieces[index] = pieces[index] or Flyer(scope, stage, false)
				pieces[index].Start(0.8 + 0.5 * (index % 3))
			end
		end
		local after = since - bolide.Seconds
		for index, piece in pieces do
			local random = Random.new(bolide.Seed + index)
			-- The air stops small pieces sooner, and then they fall.
			local speed = way.Magnitude / bolide.Seconds * random:NextNumber(0.35, 0.8)
			local direction = (way.Unit + random:NextUnitVector() * 0.3).Unit
			local gone = 1 - math.exp(-1.1 * after)
			piece.Move(
				stage.Origin + bolide.To + direction * speed * gone - Vector3.new(0, 26 * after * after, 0),
				CFrame.Angles(9 * after, 7 * after, 0),
				(1 - after / GLOWS) ^ 0.7 * random:NextNumber(0.6, 1),
				false
			)
		end
		if after > GLOWS then
			for _, piece in pieces do
				piece.Land()
			end
			current = nil
		end
	end
end
