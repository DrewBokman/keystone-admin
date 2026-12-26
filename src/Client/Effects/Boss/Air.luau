--!strict
--[[
	The picture and the shadow. It gets a little darker while the giant comes, warmer in the last phase, and in the end it loses its
	colors for a moment while everything goes slowly. All of that is in one filter on the camera of this player. The light, the haze
	and the clouds of the experience stay as they are, and Fullbright turns the filter off.

	Before the giant lands, its shadow grows on the ground.
]]

local Client = script.Parent.Parent.Parent
local EffectRunner = require(Client.EffectRunner)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BossTimeline)

local smooth = Timeline.Smooth

return function(scope: Scope.Scope, stage: Stage.Stage): (camera: Camera) -> ()
	-- Only this player sees it there, and commands don't look there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect
	local seenBy: Camera? = nil
	local gloom, rage, pale = 0, 0, 0

	local shadow: BasePart = Kit.part(scope, "Part", {
		Name = "Shadow",
		Transparency = 1,
		Size = Vector3.new(1, 0.05, 1),
		Parent = stage.Base,
	})
	local patch: Decal = New(scope, "Decal", {
		Face = Enum.NormalId.Top,
		Texture = Kit.GLOW,
		Color3 = Look.SHADOW,
		Transparency = 1,
		Parent = shadow,
	})

	return function(camera)
		if seenBy ~= camera then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneBoss", Parent = camera })
		end
		local act = stage.Act
		local t = stage.Now - act.At
		local isComing = (act.Kind == "drop" or act.Kind == "climb") and t < Timeline.ROARS + 1.5
		local function follow(value: number, goal: number, speed: number): number
			return value + (goal - value) * (1 - math.exp(-speed * stage.Delta))
		end
		gloom = follow(gloom, if isComing then 1 elseif stage.IsOver then 0 else 0.3, 2)
		rage = follow(rage, if stage.Phase >= Timeline.PHASES and not stage.IsOver then 1 else 0, 1.5)
		-- Slow and without colors, until it goes on its knees.
		pale = follow(pale, if act.Kind == "fall" and t < 2 then 1 else 0, 7)
		grade.Enabled = not EffectRunner.Has("Fullbright")
		grade.TintColor = Look.WHITE:Lerp(Look.GLOOM, 0.8 * gloom):Lerp(Look.RAGE, 0.7 * rage)
		grade.Brightness = -0.035 * gloom * (1 - stage.Night) - 0.02 * rage
		grade.Contrast = 0.07 * gloom + 0.06 * rage + 0.14 * pale
		grade.Saturation = -0.1 * gloom - 0.75 * pale

		-- What falls has a shadow long before it is there.
		local falls = (act.Kind == "drop" and t < Timeline.LANDS)
			or (act.Kind == "leap" and t < Timeline.HitAt(act))
		if falls then
			local place = if act.Kind == "leap" and act.Spots then act.Spots[1] else act.Place
			local lands = if act.Kind == "leap" then Timeline.HitAt(act) else Timeline.LANDS
			local share = math.clamp(t / lands, 0, 1)
			local across = (10 + 34 * share) * stage.Size
			shadow.Size = Vector3.new(across, 0.05, across)
			shadow.CFrame = CFrame.new(place + Vector3.new(0, 0.1, 0))
			patch.Transparency = 1 - 0.85 * smooth(share * 1.4)
		elseif patch.Transparency < 1 then
			patch.Transparency = 1
		end
	end
end
