--!strict
--[[
	Shooting stars: those that burn up far above. Each is a thin line of light that gets longer, flares up shortly before its
	end and leaves a faint greenish trace for a moment. All of them fly side by side, so they seem to come from one point.

	A fireball is one of them that is large enough to last. It flies low and slowly, bursts, and its pieces go on for a while.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.MeteorTimeline)

local smooth = Timeline.smooth

type Line = {
	Base: Part,
	Tail: Attachment,
	Head: Attachment,
	Beam: Beam,
	Glow: ParticleEmitter,
	Step: number,
}

--- Seconds that a trace stays.
local TRACE = 1.3
--- How long the line is, as a part of the way.
local LENGTH = 0.55
local STEPS = 16

--- Lights for the sky, used in turn. Asks which streaks there are.
return function(
	scope: Scope.Scope,
	stage: Stage.Stage,
	streaks: { Timeline.Streak }
): (t: number, camera: Camera) -> ()
	local fadings: { NumberSequence } = {}
	for step = 0, STEPS do
		fadings[step] = Kit.fade({ 0, 0, 0.45, 0.3, 0.9, 0.95, 1, 1 }, step / STEPS)
	end

	local function newLine(): Line
		-- Of its own, since attachments of one part should not be too far away from it.
		local base: Part = Kit.part(
			scope,
			"Part",
			{ Name = "Streak", Transparency = 1, Size = Vector3.one, Parent = stage.Base }
		)
		local tail: Attachment = New(scope, "Attachment", { Parent = base })
		local head: Attachment = New(scope, "Attachment", { Parent = base })
		return {
			Base = base,
			Tail = tail,
			Head = head,
			Step = -1,
			Beam = New(scope, "Beam", {
				Name = "Streak",
				Attachment0 = tail,
				Attachment1 = head,
				FaceCamera = true,
				LightEmission = 1,
				LightInfluence = 0,
				Brightness = 3,
				-- Only the middle of it, so that the sides are soft.
				Texture = Kit.GLOW,
				TextureMode = Enum.TextureMode.Stretch,
				TextureLength = 0.001,
				TextureSpeed = 0,
				Segments = 6,
				Color = Look.STREAK,
				Enabled = false,
				Parent = base,
			}),
			Glow = Kit.light(scope, {
				Name = "Head",
				Brightness = 3,
				Color = Look.STREAK_HEAD,
				Parent = head,
			}),
		}
	end

	local used: { [Timeline.Streak]: Line } = {}
	local free: { Line } = {}
	local from = 1
	return function(t)
		-- What is over never comes again, so the search starts behind it.
		while streaks[from] and t > streaks[from].At + 5 do
			from += 1
		end
		for index = from, #streaks do
			local streak = streaks[index]
			local since = t - streak.At
			if since < 0 then
				break
			end
			local line = used[streak]
			if since > streak.Seconds + TRACE or streak.IsBolide then
				if line then
					used[streak] = nil
					line.Beam.Enabled = false
					line.Glow:Clear()
					table.insert(free, line)
				end
				continue
			end
			if not line then
				line = table.remove(free) or newLine()
				if line.Step == -1 then
					line.Beam:SetTextureOffset(0.5)
				end
				used[streak] = line
				line.Step = -2
				line.Base.CFrame = CFrame.lookAt(stage.Origin + streak.From, stage.Origin + streak.To)
				line.Beam.Enabled = true
				line.Beam.Width0, line.Beam.Width1 = 0.15 * streak.Wide, streak.Wide
				-- Light that is only added can't be seen in front of a bright sky.
				line.Beam.LightEmission = 0.35 + 0.65 * stage.Night
				line.Glow.Size = NumberSequence.new(5 * streak.Wide)
				line.Glow:Emit(1)
			end
			local far = (streak.To - streak.From).Magnitude
			local part = math.clamp(since / streak.Seconds, 0, 1)
			local tail = math.max(part - LENGTH, 0)
				+ 0.25 * smooth(streak.Seconds, streak.Seconds + TRACE, since)
			line.Head.Position = Vector3.new(0, 0, -part * far)
			line.Tail.Position = Vector3.new(0, 0, -math.min(tail, 0.98) * far)
			-- It brightens on the way, flares, and dies within a moment.
			local bright = (0.35 + 0.4 * smooth(0, 0.6, part) + 0.25 * smooth(0.72, 0.86, part))
				* smooth(0, 0.12, part)
			local after = 1 - smooth(streak.Seconds - 0.06, streak.Seconds + 0.12, since)
			local trace = 0.34 * (1 - smooth(streak.Seconds, streak.Seconds + TRACE, since))
			-- By day hardly any could be seen in truth. Here the bright ones can.
			local seen = math.min(streak.Bright * (1.15 - 0.05 * stage.Night), 1)
			local step = math.round(math.max(bright * after, trace) * seen * STEPS)
			if step ~= line.Step then
				line.Step = step
				line.Beam.Transparency = fadings[step]
				line.Glow.Transparency = NumberSequence.new(1 - 0.9 * step / STEPS * after)
			end
		end
	end
end
