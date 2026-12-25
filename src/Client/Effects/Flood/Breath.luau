--!strict
--[[
	The breath of this player. Under water it runs out: a small sign shows how much is left, the picture loses its color and
	gets darker near the end, and whoever comes up gasps, coughs and needs some seconds until all of it is back.

	The server counts for itself and decides what it costs, by the same rules, which are in Shared/FloodBody. So this only shows
	it, and where nobody can drown there is no sign.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Body = require(Client.Parent.Shared.FloodBody)
local EffectRunner = require(Client.EffectRunner)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Sign = require(script.Parent.Sign)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)
local Timeline = require(Client.Parent.Shared.FloodTimeline)

local smooth = Timeline.smooth
--- Parts of a breath below which it is told what to do, and below which it gets dark.
local LOW, DARK = 0.45, 0.5
--- What is short of a full breath before the sign appears, so that a splash doesn't show it.
local SHOWS = 0.04
--- Below this part somebody gasps when they come up, and below this one they cough as well.
local GASPS, COUGHS = 0.85, 0.5
--- Seconds after coming up at which they cough.
local COUGH_AT = { 1.3, 2.9 }
--- How much darker and paler the picture gets.
local DIMS, PALES = 0.2, 0.75
--- Times per second that the sign breathes when it is urgent.
local PULSE = 0.9

--- Three bubbles, drawn on 16 pixels.
local function bubbles(scope: Scope.Scope, color: State.State<Color3>): Frame
	local holder: Frame =
		New(scope, "Frame", { Name = "Bubbles", Size = UDim2.fromOffset(16, 16), LayoutOrder = 1 })
	for _, ring in { { X = 0, Y = 6, Size = 10 }, { X = 9, Y = 1, Size = 6 }, { X = 12, Y = 10, Size = 4 } } do
		New(scope, "Frame", {
			Name = "Bubble",
			Position = UDim2.fromOffset(ring.X, ring.Y),
			Size = UDim2.fromOffset(ring.Size, ring.Size),
			Parent = holder,
		}, {
			Shape.corner(scope, "Round"),
			New(scope, "UIStroke", { Color = color, Thickness = 1.5 }),
		})
	end
	return holder
end

export type Breath = {
	--- Every frame: whether their head is under water, and what part of their health they have.
	Step: (isUnder: boolean, health: number, dt: number) -> (),
	--- For a new character, and for whoever isn't in the water's hands any more.
	Fill: () -> (),
}

return function(scope: Scope.Scope, stage: Stage.Stage): Breath
	local air = Body.AIR
	local share = State.value(1)
	local words = State.value("")
	local isShown = State.value(false)
	local isBuilt = false
	local wasUnder = false
	--- Whether there was little left, until all of it is back.
	local wasLow = false
	--- Since when they have been up, and how many times they still cough.
	local upAt, coughs = 0, #COUGH_AT + 1
	--- Only this player sees it there. A new camera gets a new one.
	local lens = scope:Child()
	local grade: ColorCorrectionEffect? = nil
	local seenBy: Camera? = nil

	local function dim(amount: number)
		local camera = Workspace.CurrentCamera
		if amount <= 0 or EffectRunner.Has("Fullbright") or not camera then
			if grade then
				grade.Enabled = false
			end
			return
		end
		if seenBy ~= camera or not grade then
			seenBy = camera
			lens:Clear()
			grade = New(lens, "ColorCorrectionEffect", { Name = "KeystoneBreath", Parent = camera })
		end
		local effect = grade :: ColorCorrectionEffect
		effect.Enabled = true
		effect.Brightness = -DIMS * amount
		effect.Contrast = 0.12 * amount
		effect.Saturation = -PALES * amount
	end

	return {
		Step = function(isUnder, health, dt)
			air = Body.breathe(air, isUnder, dt, health)
			local left = air / Body.AIR
			wasLow = (wasLow and left < 1 - SHOWS) or (isUnder and left < LOW)
			if stage.Deadly and not isBuilt and left < 1 - SHOWS then
				isBuilt = true
				local color = Motion.follow(
					scope,
					State.computed(
						scope,
						{ share, Theme.color("Accent"), Theme.color("Warning"), Theme.color("Danger") },
						function(full, calm, warning, danger): Color3
							return if full < 0.2 then danger elseif full < LOW then warning else calm
						end
					),
					Motion.Hover
				)
				Sign(scope, {
					Name = "Breath",
					Usual = "Air",
					Icon = function(own)
						return bubbles(own, color)
					end,
					Color = color,
					Share = share,
					Words = words,
					IsShown = isShown,
				})
			end
			if isBuilt then
				-- Not in every frame: nobody sees a hundredth of it.
				local step = math.round(left * 100) / 100
				share:set(step)
				words:set(
					if isUnder and left < LOW
						then "Hold jump to swim up"
						elseif not isUnder and wasLow then "Catching your breath"
						else ""
				)
				isShown:set(left < 1 - SHOWS)
			end
			if wasUnder and not isUnder and stage.Left == 1 then
				upAt = stage.T
				coughs = if left < COUGHS then 1 else #COUGH_AT + 1
				if left < GASPS then
					scope:Add(Sounds.Play("FloodGasp", { Volume = 1 - 0.4 * left }))
				end
			elseif not isUnder and COUGH_AT[coughs] and stage.T - upAt > COUGH_AT[coughs] then
				coughs += 1
				scope:Add(Sounds.Play("FloodCough"))
			elseif isUnder then
				coughs = #COUGH_AT + 1
			end
			wasUnder = isUnder
			-- It swells slowly with the last of the air, never quicker than a calm breath.
			local dark = 1 - smooth(0, DARK, left)
			if dark > 0 and not stage.Reduced then
				dark *= 0.88 + 0.12 * math.sin(2 * math.pi * PULSE * stage.T)
			end
			dim(if stage.Deadly then dark * stage.Left else 0)
		end,
		Fill = function()
			air, wasUnder, wasLow, coughs = Body.AIR, false, false, #COUGH_AT + 1
			share:set(1)
			words:set("")
			isShown:set(false)
			dim(0)
		end,
	}
end
